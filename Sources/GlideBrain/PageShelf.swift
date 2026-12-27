import Foundation
import GlideKit

/// The last 30 pages, on this Mac only and readable by this user only. One file each, in the order they were made.
/// A page is kept only when its maker says what it was made from, and nothing forbids it from its first word to its last.
public final class PageShelf: PageKeeping, @unchecked Sendable {
    public static let most = 30
    static let biggest = 4_000_000
    /// What a page is found by. The blocks stay on disk until it is asked for.
    public struct Title: Sendable, Equatable, Identifiable { public let id: UUID, text: String, language: Language, at: Date; let words: Set<String>, more: Set<String>, kinds: Set<PageKind>, apps: [String] }

    private let folder: URL, q = DispatchQueue(label: "glide.pages", qos: .utility), lock = NSLock()
    private var all: [Title] = [], now: KeptPage?, isRefused = false, isDone = false, own: (title: String, keep: Bool)?
    /// The apps the page that is being made comes from. Nil: it must not be kept, as in private or sensitive mode.
    public var source: @Sendable () -> [String]? = { nil }
    public var rule = KeepRule()

    public static var defaultFolder: URL { Edition.current.data.appendingPathComponent("Pages") }
    public init(folder: URL = PageShelf.defaultFolder) { self.folder = folder; q.async { self.read() } }

    // MARK: What the page window says
    /// The page with this title is drawn by a skill of this Mac, with no task behind it. Any other page has to say what it is made from.
    public func next(_ title: String, keep: Bool) { lock.withLock { own = (title, keep) } }
    /// That page has begun, or never will.
    public func begun() { lock.withLock { own = nil } }
    private func from() -> [String]? { rule.isOpen() ? source() : nil }
    public func began(_ title: String, _ l: Language) {
        let mine = lock.withLock { () -> Bool? in guard let o = own, o.title == title else { return nil }; own = nil; return o.keep }, apps = mine.map { $0 && rule.isOpen() ? [String]() : nil } ?? from()
        lock.withLock { now = KeptPage(asked: title, language: l, apps: apps ?? []); isDone = false; isRefused = apps == nil; isOwn = mine != nil }
    }
    private var isOwn = false
    public func drew(_ b: String) {
        let done = lock.withLock { () -> Bool in
            guard !isRefused, now != nil else { return false }
            // A design is sent again whole with every change, so only the newest is the page.
            if PageKind.isDesign(b) { now?.blocks.removeAll(where: PageKind.isDesign) }
            now?.blocks.append(b); return isDone
        }
        if done { save() }
    }
    public func finished(_ note: String?) { lock.withLock { now?.note = note; isDone = true }; save() }
    private func save() {
        let own = lock.withLock { isOwn }, apps = own ? (rule.isOpen() ? [] : nil) : from()
        guard let p = lock.withLock({ () -> KeptPage? in
            guard !isRefused, var p = now, !p.blocks.isEmpty else { return nil }
            guard let apps else { isRefused = true; return nil }      // the mode was switched on meanwhile: what is on disk stays as it was before
            p.apps = Array(Set(p.apps + apps)).sorted(); now = p; return p
        }) else { return }
        let text = p.asked + "\n" + p.blocks.joined(separator: "\n")
        guard text.utf8.count < Self.biggest, rule.allows(isUnkept: false, apps: p.apps, words: text) else { lock.withLock { isRefused = true }; remove([p.id]); return }
        let t = Self.title(p)
        lock.withLock { if let i = all.firstIndex(where: { $0.id == p.id }) { all[i] = t } else { all.append(t); all.sort { $0.at < $1.at } } }
        q.async { [self] in
            guard lock.withLock({ all.contains { $0.id == p.id } }) else { return }      // forgotten before it was written
            let fm = FileManager.default; try? fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            guard let d = try? JSONEncoder().encode(p) else { return }
            // The file is private before anything is in it.
            let f = file(p.id), tmp = f.appendingPathExtension("new"); try? fm.removeItem(at: tmp)
            guard fm.createFile(atPath: tmp.path, contents: d, attributes: [.posixPermissions: 0o600]), rename(tmp.path, f.path) == 0 else { try? fm.removeItem(at: tmp); return }
        }
        let old = lock.withLock { all.dropLast(Self.most).map(\.id) }; remove(old)
    }

    // MARK: Finding and forgetting
    /// Newest first.
    public var titles: [Title] { lock.withLock { all.reversed() } }
    /// Waits for what is still being read from the disk or written to it.
    public func settled() async { await withCheckedContinuation { c in q.async { c.resume() } } }
    public func page(_ id: UUID) async -> KeptPage? { await withCheckedContinuation { c in q.async { [self] in c.resume(returning: (try? Data(contentsOf: file(id))).flatMap { try? JSONDecoder().decode(KeptPage.self, from: $0) }) } } }
    public func forgetAll() {
        lock.withLock { all = []; now = nil; isRefused = true }
        q.async { [self] in try? FileManager.default.removeItem(at: folder); lock.withLock { all = [] } }
    }
    /// An app was blocked: the pages made from it go.
    public func check() { remove(lock.withLock { all }.filter { $0.apps.contains(where: rule.isBlocked) }.map(\.id)) }
    private func remove(_ ids: [UUID]) {
        guard !ids.isEmpty else { return }
        lock.withLock { all.removeAll { ids.contains($0.id) } }
        q.async { [self] in for i in ids { try? FileManager.default.removeItem(at: file(i)) } }
    }
    private func file(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".json") }
    private func read() {
        let names = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let got = names.filter { $0.pathExtension == "json" }.compactMap { (try? Data(contentsOf: $0)).flatMap { try? JSONDecoder().decode(KeptPage.self, from: $0) } }.map(Self.title)
        lock.withLock { all = (got.filter { g in !all.contains { $0.id == g.id } } + all).sorted { $0.at < $1.at } }
        let old = lock.withLock { all.dropLast(Self.most).map(\.id) }; remove(old)
    }
    /// Its own title when it has one. Headings and names of columns help to find it, and count for less.
    static func title(_ p: KeptPage) -> Title {
        var name = "", main = p.asked, more = "", kinds = Set<PageKind>()
        for b in p.blocks {
            guard let o = (try? JSONSerialization.jsonObject(with: Data(b.utf8))) as? [String: Any], let t = o["t"] as? String else { continue }
            if let k = PageKind.drawn[t] { kinds.insert(k) }
            func text(_ k: String) -> String { o[k] as? String ?? "" }
            if t == "title" { if name.isEmpty { name = text("text") }; main += " " + text("text") + " " + text("sub") } else if t == "heading" { more += " " + text("text") } else { more += " " + text("title") }
        }
        if name.isEmpty { name = p.asked }
        for w in PageFind.fold(p.asked) { if let k = PageKind.said[w] { kinds.insert(k) } }
        return Title(id: p.id, text: name, language: p.language, at: p.at, words: Set(PageFind.fold(main)), more: Set(PageFind.fold(more)), kinds: kinds, apps: p.apps)
    }
}

/// What people call a page by how it looks.
enum PageKind: Hashable, Sendable {
    case table, chart, design, scene, diagram, report, slides
    static let drawn: [String: PageKind] = ["table": .table, "grid": .table, "chart": .chart, "design": .design, "scene": .scene, "flow": .diagram]
    static let said: [String: PageKind] = {
        var m: [String: PageKind] = [:]
        for (k, w) in [(PageKind.table, "table tables tableau tableaux comparison comparisons comparatif comparaison"), (.chart, "chart charts graph graphs graphique graphiques courbe courbes"), (.design, "poster posters flyer flyers logo logos logotype invitation invitations design affiche affiches carte banner banners banniere prospectus brochure certificate certificat"),
                       (.scene, "3d"), (.diagram, "diagram diagrams schema schemas infographic infographie"), (.report, "report reports rapport rapports"), (.slides, "slide slides slideshow slideshows deck decks presentation presentations diaporama diaporamas diapo diapos diapositive diapositives")] { for x in w.split(separator: " ") { m[String(x)] = k } }
        return m
    }()
    static func isDesign(_ block: String) -> Bool { block.contains("\"t\":\"design\"") }
}
