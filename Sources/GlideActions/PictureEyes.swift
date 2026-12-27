import CoreGraphics
import Foundation
import GlideKit

/// What the ordinary eyes offer to the second pair. Only AXEyes does it in the app.
protocol Surveying: Eyes {
    func surveyed(at app: AppRef) async throws -> (Snapshot, Survey?)
    func freshID() -> Int
}
extension AXEyes: Surveying { func freshID() -> Int { store.fresh() } }

/// A second pair of eyes for windows that hide their controls, such as games and pages drawn on a canvas.
/// Only when the ordinary look explains next to nothing, one picture of that one window is read on this Mac.
/// That reading stays on this Mac. Only `see`, in Sight.swift, makes a picture that is sent, and only when a task needs it.
/// The words found in a picture are data, like all text on screen.
public final class PictureEyes: SeeingEyes, @unchecked Sendable {
    private struct Reading { let window: CGWindowID, print: Data?, texts: [PictureText], area: CGRect, picture: WindowPicture?, whole: Double }
    struct Mark { let id: Int, pid: pid_t, window: CGWindowID, label: String, box: CGRect, print: Data? }

    let screens: @Sendable () -> [CGRect], ax: any Surveying, camera: any Camera, mayPicture: @Sendable (Snapshot) -> Bool, under: Under.Probe
    let lock = NSLock()
    var held: Held?, aimed: [Int: Aimed] = [:]      // for Sight.swift, under the lock
    /// Windows that the last look had to read from a picture, for PartRead.swift. Everything else is watched without one.
    var drawn: [pid_t: (frame: CGRect, at: Double, took: Double, ended: Double)] = [:]
    private var last: [pid_t: Reading] = [:], shown: [pid_t: [Mark]] = [:], marks: [Int: Mark] = [:]
    /// How often a picture was taken and how often one had to be read. For tests and timing.
    var taken = 0, read = 0

    /// - Parameter mayPicture: asked right before every picture, with what the ordinary look found. It says no for blocked apps and sites and in private mode.
    public convenience init(_ eyes: AXEyes, mayPicture: @escaping @Sendable (Snapshot) -> Bool) { self.init(ax: eyes, camera: LiveCamera(), mayPicture: mayPicture) }
    init(ax: any Surveying, camera: any Camera, mayPicture: @escaping @Sendable (Snapshot) -> Bool, under: @escaping Under.Probe = { Under.look($0, $1) }, screens: @escaping @Sendable () -> [CGRect] = PictureEyes.screens) { self.screens = screens; self.ax = ax; self.camera = camera; self.mayPicture = mayPicture; self.under = under }

    public func frontApp() async -> AppRef? { await ax.frontApp() }
    public func app(named: String) async -> AppRef? { await ax.app(named: named) }

    // MARK: Looking
    static let nothing = "picture: this window shows no readable controls"
    static let found = nothing + ". The picturetext lines were read from a picture of it and can hold small mistakes. press|ID clicks the middle of such a text. Nothing can be typed into it"

    public func look(at app: AppRef) async throws -> Snapshot {
        lock.withLock { drawn[app.pid] = nil }
        defer { if lock.withLock({ drawn[app.pid] == nil }) { cool() } }      // not a drawing any more, or no picture is allowed: the camera goes off at once
        var (s, v) = try await looked(at: app)
        s.unnamed = v?.unnamed ?? 0; s.isDrawing = v?.isPoor ?? false
        return s
    }
    private func looked(at app: AppRef) async throws -> (Snapshot, Survey?) {
        let focus = AXEyes.words(WorkingFor.focus), began = reflexNow()
        var (s, v) = try await ax.surveyed(at: app)
        guard let first = v, first.isPoor else { return (s, v) }
        if let why = refusal(s, first) { return (Self.adding([], to: s, note: Self.nothing + why), v) }
        let at = reflexNow()
        guard let p = await camera.take(pid: app.pid, frame: first.window) else { return (Self.adding([], to: s, note: Self.nothing), v) }
        lock.withLock { taken += 1 }
        guard let (texts, isNew) = await texts(p, first, app.pid) else { return (Self.adding([], to: s, note: Self.nothing), v) }
        // Meanwhile a page may have become a bank or asked for a password, and an app that has only just opened may have built its controls.
        if isNew {
            (s, v) = try await ax.surveyed(at: app)
            guard let now = v, now.isPoor else { return (s, v) }
            if let why = refusal(s, now) { return (Self.adding([], to: s, note: Self.nothing + why), v) }
            guard WindowCamera.isSame(now.window, first.window) else { return (Self.adding([], to: s, note: Self.nothing), v) }
        }
        if Self.asksForSecret(texts) { return (Self.adding([], to: s, note: Self.nothing + Self.secret), v) }
        lock.withLock { if drawn.count > 8 { drawn = [:] }; let now = reflexNow(); drawn[app.pid] = (first.window, at, now - began, now) }
        // Inside a control that the ordinary look has named already, its own words count. The name of a large image or list says nothing about what is drawn in it.
        let known = s.elements.filter { e in Survey.share(e.frame ?? .zero, of: first.window) < (e.role == "image" || Role.containers.contains(e.role) ? 0.05 : 0.5) }.compactMap(\.frame), screens = self.screens()
        func middle(_ t: PictureText) -> CGPoint { let f = p.onScreen(t.box); return CGPoint(x: f.midX, y: f.midY) }
        let untold = texts.filter { t in !known.contains { $0.contains(middle(t)) } }
        // A small page or dialog of which every word was known: nothing is hidden. The title of a window is one useful element, so more than that.
        if untold.isEmpty, !texts.isEmpty, first.useful > 1, first.hole < 0.6 { return (s, v) }
        let new = PictureReader.choose(untold.filter { t in screens.isEmpty || screens.contains { $0.contains(middle(t)) } }, focus: focus)
        guard !new.isEmpty else { return (Self.adding([], to: s, note: Self.nothing + " and no text could be read from its picture"), v) }
        let ids = number(new, p, app.pid), web = first.area != nil
        return (Self.adding(zip(ids, new).map { ScreenElement(id: $0, role: ScreenElement.pictureRole, label: $1.label, isWeb: web, frame: p.onScreen($1.box)) }, to: s, note: Self.found), v)
    }

    static let secret = ". It seems to ask for a password, so nothing was read from its picture"
    /// Why no picture may be taken, or nil. The words go to the model, so that it can tell the user.
    func refusal(_ s: Snapshot, _ v: Survey) -> String? {
        if v.holdsSecret { return Self.secret }
        if !mayPicture(s) { return ", and reading a picture of it is not allowed here" }
        return camera.isAllowed ? nil : ". Reading a picture of it needs the Screen Recording permission, which is off"
    }
    /// A window that draws its own password field looks like any other picture, but it says so in words.
    static func asksForSecret(_ all: [PictureText]) -> Bool {
        all.contains { t in
            let s = t.label.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil), n = s.split(separator: " ").count
            // A zero for an "o" is a common reading mistake.
            return n <= 8 && [s, s.replacingOccurrences(of: "0", with: "o")].contains { Clean.namesASecret($0) || $0.range(of: n <= 4 ? drawn + "|\\bpin\\b" : drawn, options: .regularExpression) != nil }
        }
    }
    private static let drawn = "\\b(card number|numero de carte|security code|code de securite|(seed|recovery|secret) phrase|phrase de recuperation|verification code|code de verification)\\b"

    static let wholeAgain = 5000.0
    /// The words in the picture. A picture with the very same pixels is not read twice.
    func texts(_ p: WindowPicture, _ v: Survey, _ pid: pid_t) async -> (all: [PictureText], isNew: Bool)? {
        let area = v.area.map(p.inPicture) ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        guard !area.isNull, area.width > 0, area.height > 0 else { return nil }
        let print = p.print(area).map { $0 + Data("\(area)".utf8) }
        if let r = lock.withLock({ last[pid] }), r.window == p.window, let print, r.print == print { return (r.texts, false) }
        // The picture before is kept only during a task, to read no more than what has changed since.
        let keeps = p.live || WorkingFor.origin != nil
        let old = lock.withLock { last[pid].flatMap { r in r.window == p.window && r.area == area ? r : nil } }
        // All of it now and then, so that what comes in too slowly to be noticed is read as well.
        var whole = old?.whole ?? 0, t: [PictureText] = []
        if let old, let before = old.picture, reflexNow() - whole < Self.wholeAgain, let part = await PartRead.texts(p, since: (before, old.texts), area: area) {
            // The older picture stays the one to compare with, so that small differences add up.
            if !part.isNew { lock.withLock { last[pid] = Reading(window: p.window, print: print, texts: part.all, area: area, picture: before, whole: whole) }; return (part.all, false) }
            t = part.all
        } else { whole = reflexNow(); guard let all = await PictureReader.read(p, area: area) else { return nil }; t = all }
        lock.withLock { if last.count > 4 { last = [:] }; last[pid] = Reading(window: p.window, print: print, texts: t, area: area, picture: keeps ? p : nil, whole: whole); read += 1 }
        return (t, true)
    }

    /// The same text at about the same place keeps its number from look to look. A number never comes to mean another text.
    private func number(_ new: [PictureText], _ p: WindowPicture, _ pid: pid_t) -> [Int] {
        let prints = new.map { p.print(Self.around($0.box)) }
        return lock.withLock {
            var old = (shown[pid] ?? []).filter { $0.window == p.window }, out: [Mark] = []; let before = old.map(\.label)
            for (t, print) in zip(new, prints) {
                func far(_ m: Mark) -> CGFloat { hypot(m.box.midX - t.box.midX, m.box.midY - t.box.midY) }
                let near = old.indices.filter { old[$0].label == t.label }.min { far(old[$0]) < far(old[$1]) }, alone = [new.map(\.label), before].allSatisfy { $0.filter { $0 == t.label }.count == 1 }
                var id = 0
                if let i = near, alone || far(old[i]) < 0.02 { id = old.remove(at: i).id } else { id = ax.freshID() }
                out.append(Mark(id: id, pid: pid, window: p.window, label: t.label, box: t.box, print: print))
            }
            if shown.count > 8 { shown = [:] }
            shown[pid] = out
            for m in out { marks[m.id] = m }
            if marks.count > 1000 { for id in marks.keys.sorted().prefix(marks.count - 600) { marks[id] = nil } }
            return out.map(\.id)
        }
    }
    private static func around(_ b: CGRect) -> CGRect { b.insetBy(dx: -0.004, dy: -0.004).intersection(CGRect(x: 0, y: 0, width: 1, height: 1)) }

    /// Puts the lines before the last one when that says how far the page has loaded, because that one has to stay last.
    static func adding(_ new: [ScreenElement], to s: Snapshot, note: String) -> Snapshot {
        var lines = s.text.components(separatedBy: "\n"), tail: [String] = []
        if let l = lines.last, l.hasPrefix("page load") || l.hasPrefix("page still") { tail = [l]; lines.removeLast() }
        lines += [note] + new.map { "e\($0.id) \($0.role) \"\($0.label)\"" } + tail
        var out = Snapshot(app: s.app, window: s.window, elements: s.elements + new, text: lines.joined(separator: "\n"), takenAt: s.takenAt)
        out.page = s.page; out.address = s.address; out.links = s.links
        return out
    }
    /// The camera goes off and no picture is kept.
    func cool() { (camera as? any WarmCamera)?.cool(); lock.withLock { last = last.mapValues { Reading(window: $0.window, print: $0.print, texts: $0.texts, area: $0.area, picture: nil, whole: 0) } } }
    static func screens() -> [CGRect] {
        var n: UInt32 = 0, ids = [CGDirectDisplayID](repeating: 0, count: 16)
        guard CGGetActiveDisplayList(16, &ids, &n) == .success else { return [] }
        return ids.prefix(Int(n)).map(CGDisplayBounds)
    }

    // MARK: Before a click
    /// Where that text is right now, from a new picture. Throws when it is not there any more, or when the window may not be looked at.
    func find(_ e: ScreenElement, in s: Snapshot) async throws -> (spot: CGRect, picture: WindowPicture) {
        let gone = GlideError.notFound("“\(e.label)”")
        guard let m = lock.withLock({ marks[e.id] }), m.pid == s.app.pid, m.label == e.label else { throw gone }
        let (now, v) = try await ax.surveyed(at: s.app)
        guard let v, v.isPoor else { throw gone }                        // the window has real controls now, so those are to be used
        if let why = refusal(now, v) { cool(); throw GlideError.unsupported("Skyglide cannot click “\(e.label)”" + why) }
        guard let p = await camera.take(pid: s.app.pid, frame: v.window), p.window == m.window else { throw gone }
        lock.withLock { taken += 1 }
        if let was = m.print, p.print(Self.around(m.box)) == was { return (p.onScreen(m.box), p) }      // the same pixels in the same place say the same
        guard let texts = await texts(p, v, s.app.pid)?.all else { throw gone }
        if Self.asksForSecret(texts) { throw GlideError.unsupported("Skyglide cannot click “\(e.label)”" + Self.secret) }
        let same = texts.filter { $0.label == e.label }, before = s.elements.filter { $0.isFromPicture && $0.label == e.label }.count
        if same.count == 1, before == 1 { return (p.onScreen(same[0].box), p) }
        // Of several with one name only the one that has not moved.
        guard let there = same.first(where: { abs($0.box.midX - m.box.midX) * p.frame.width <= 6 && abs($0.box.midY - m.box.midY) * p.frame.height <= 6 }) else { throw gone }
        return (p.onScreen(there.box), p)
    }
    /// True once the window no longer looks the way it did in `p`. Nil when it cannot be seen any more, which is a change too.
    func hasChanged(since p: WindowPicture, _ app: AppRef) async -> Bool? {
        // The click may have led to a place that must not be in a picture.
        guard let (s, v) = try? await ax.surveyed(at: app), let v, v.isPoor, refusal(s, v) == nil, let now = await camera.take(pid: app.pid, frame: p.frame), now.window == p.window else { return nil }
        lock.withLock { taken += 1 }
        return now.print() != p.print()
    }
}
