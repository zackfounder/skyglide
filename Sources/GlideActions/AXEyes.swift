import AppKit
import ApplicationServices
import GlideKit

/// Reads one window of one app as short text. Element frames are in global screen points with the origin at the top left,
/// the same space as CGEvent. `ScreenElement.role` is the short word used in the text ("button", "field").
public final class AXEyes: Eyes, @unchecked Sendable {
    let store = ElementStore()
    let isBlocked: @Sendable (String) -> Bool
    private let maxElements: Int
    private let queue = DispatchQueue(label: "glide.eyes", qos: .userInitiated)
    private var webReady: Set<pid_t> = []                     // queue only
    /// How much one look may read. The patient one is used only when the quick one ran out and misses a word the task is looking for.
    var quick = (nodes: 1500, seconds: 0.35), patient = (nodes: 4000, seconds: 0.8)
    private var second = SecondLook()                         // queue only
    let wake = Wake()                                         // for Wake.swift

    /// - Parameter isBlocked: takes a bundle id. Asked before any accessibility call to that app, here and in AXHands.
    public init(maxElements: Int = 120, isBlocked: @escaping @Sendable (String) -> Bool) {
        self.maxElements = maxElements; self.isBlocked = isBlocked
    }

    // MARK: Apps
    public func frontApp() async -> AppRef? { Backstage.shared.at ?? NSWorkspace.shared.frontmostApplication.flatMap(Self.ref) }

    public func app(named name: String) async -> AppRef? { Self.running(name).flatMap(Self.ref) }

    static func ref(_ r: NSRunningApplication) -> AppRef? {
        AppRef(name: r.localizedName ?? r.bundleURL?.deletingPathExtension().lastPathComponent ?? "", bundleID: r.bundleIdentifier ?? "", pid: r.processIdentifier)
    }
    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).trimmingCharacters(in: .whitespaces)
    }
    /// Exact names win. A partial name counts only if it fits one app.
    static func running(_ name: String) -> NSRunningApplication? {
        let want = fold(name); guard !want.isEmpty else { return nil }
        let all = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }
        // The name on screen and the file name first, then the names in the other language.
        let ways: [(NSRunningApplication) -> Bool] = [
            { r in [r.localizedName, r.bundleIdentifier, r.bundleURL?.deletingPathExtension().lastPathComponent].contains { $0.map(fold) == want } },
            { r in r.bundleURL.map { AppNames.all($0).contains(want) } ?? false },
        ]
        for policy in [NSApplication.ActivationPolicy.regular, .accessory] {
            let some = all.filter { $0.activationPolicy == policy }
            for way in ways { if let hit = some.first(where: way) { return hit } }
        }
        let near = all.filter { $0.activationPolicy == .regular && fold($0.localizedName ?? "").contains(want) }
        return near.count == 1 ? near[0] : nil
    }

    /// The pid decides, not the caller's bundle id. Reads no accessibility data.
    func verify(_ app: AppRef) throws {
        if isBlocked(app.bundleID) { throw GlideError.blockedApp(app.name) }
        // macOS now and then knows nothing of a living app for less than a millisecond. Ask again before calling it gone.
        var found = NSRunningApplication(processIdentifier: app.pid), tries = 0
        while found == nil, tries < 10, kill(app.pid, 0) == 0 { usleep(2_000); tries += 1; found = NSRunningApplication(processIdentifier: app.pid) }
        guard let r = found, !r.isTerminated else { throw GlideError.notFound(app.name) }
        let real = r.bundleIdentifier ?? ""
        if isBlocked(real) { throw GlideError.blockedApp(app.name) }
        guard real == app.bundleID else { throw GlideError.notFound(app.name) }        // the pid now belongs to another app
        guard app.pid == getpid() || AXIsProcessTrusted() else { throw GlideError.noPermission("Accessibility") }
    }

    // MARK: Looking
    public func look(at app: AppRef) async throws -> Snapshot { try await surveyed(at: app).0 }
    /// The same, with how much of the window it explains. Nil when there is no window.
    func surveyed(at app: AppRef) async throws -> (Snapshot, Survey?) {
        let focus = Self.words(WorkingFor.focus)              // read here, because it does not follow onto the queue
        return try await withCheckedThrowingContinuation { c in queue.async { c.resume(with: Result { try self.lookNow(app, focus) }) } }
    }

    private func lookNow(_ app: AppRef, _ focus: Set<String>) throws -> (Snapshot, Survey?) {
        try verify(app)
        let began = reflexNow(), heard = AXNews.shared.count(app.pid), told = wake.before(app.pid)
        // Without a window, or when a look fails, there is nothing left to compare with. An old glance would call every moment new.
        var saw = false; defer { if !saw { wake.drop(app.pid) } }
        let ax = AX.app(app.pid)
        guard let window = AX.window(of: ax) else {
            if AX.isFrozen(app.pid) { throw GlideError.frozen(app.name) }
            return (Snapshot(app: app, window: "", elements: [], text: "app \(Clean.label(app.name)), no window"), nil)
        }
        func fresh(_ l: (nodes: Int, seconds: Double)) -> Walker { Walker(maxNodes: l.nodes, budget: l.seconds) }
        // Where only the patient look found a word a moment ago, start with it, or the found control would come and go.
        let key = focus.isEmpty ? "" : "\(app.pid) \(AX.string(window, kAXTitleAttribute) ?? "") \(focus.sorted())", patientFirst = second.helps(key)
        var walker = fresh(patientFirst ? patient : quick), root = walker.walk(window)
        // Web content builds its tree only once somebody asks, then takes a moment. The wait is paid once per process.
        if !walker.sawFilledWebArea, !webReady.contains(app.pid) {
            let chromium = Self.isChromium(app.pid)
            if chromium { _ = AX.set(ax, "AXManualAccessibility", kCFBooleanTrue) }
            let end = Date().addingTimeInterval(chromium ? 0.8 : 0.3)
            while !walker.sawFilledWebArea, chromium || walker.sawBlank, Date() < end { usleep(40_000); walker = fresh(quick); root = walker.walk(window) }
        }
        webReady.insert(app.pid)
        guard var root else { throw GlideError.notFound("\(app.name) window") }

        var all = walker.entries(root), secrets = walker.secretValues
        // Words are compared only where something may be left out.
        var hits = all.count > maxElements || walker.ranOut || patientFirst ? all.map { $0.fits(focus) } : []
        let seen = Set(hits.joined())
        if patientFirst { second.keep(seen) }
        else if walker.ranOut, second.isDue(key, focus: focus, seen: seen) {
            var again = fresh(patient), gained: Set<String> = []
            if let r = again.walk(window) {
                let more = again.entries(r), h = more.map { $0.fits(focus) }
                gained = Set(h.joined()).subtracting(seen); secrets += again.secretValues
                // Without a new word the quick reading stands, so two looks at a still window say the same.
                if !gained.isEmpty { walker = again; root = r; all = more; hits = h }
            }
            second.note(key, gained: gained, seen: seen)
        }
        let chosen = Self.choose(all, limit: maxElements, hits: hits), left = all.count - chosen.count

        let ids = store.register(chosen, pid: app.pid), title = Clean.label(root.raw.title)
        var lines = ["app \(Clean.label(app.name)), window \"\(title)\""], elements: [ScreenElement] = []
        let shell = LongText.isShell(app.bundleID)
        for (id, e) in zip(ids, chosen) {
            lines.append("e\(id) \(e.line(newest: shell && e.name == "textarea"))")
            elements.append(ScreenElement(id: id, role: e.name, label: e.label, value: e.value, isOn: e.isOn, isWeb: e.web, frame: e.frame))
        }
        if let l = Self.leftOut(left, cutShort: walker.ranOut) { lines.append(l) }
        let area = Self.mainWebArea(root)
        // A line of its own that no page can forge: everything read from a page is on a line that starts with an id.
        let loaded = area.map { AX.isLoaded($0.element) }
        if let loaded { switch loaded { case false?: lines.append("page still loading"); case nil: lines.append("page loading state unknown"); default: break } }
        var s = Snapshot(app: app, window: title, elements: elements, text: lines.joined(separator: "\n"))
        if let area { s.address = BrowserPage.own(area.url) ?? Self.address(area.url) }
        if ResultPage.isOne(s.address) { s.links = Set(chosen.filter { $0.web && $0.name == "link" }.prefix(80).map { Self.address(AX.url($0.element)) }.filter { !$0.isEmpty }) }
        // Reading all of a long page is not free: once for a page that is filled or waited for, and while waiting the words from right before this look do.
        let waits = wake.isOn(app.pid), before = told.flatMap { t in area.flatMap { CFEqual($0.element, t.area) ? t.text : nil } }
        let words = Wake.words(filled: walker.sawFilledWebArea, waits: waits, before: before) { area.map { AX.wholeText($0.element) } ?? "" }
        if waits { wake.saw(Glance(pid: app.pid, heard: heard, window: window, root: root, area: area?.element, text: words, began: began)); saw = true }
        if walker.sawFilledWebArea, area != nil { s.page = secrets.reduce(words) { $0.replacingOccurrences(of: $1, with: "[hidden]") } }
        else { s.page = secrets.reduce(LongText.whole(elements, shell: shell)) { $0.replacingOccurrences(of: $1, with: "[hidden]") } }
        return (s, Survey(root, all, area: area?.frame, holdsSecret: walker.sawSecret, cutShort: walker.ranOut, loading: loaded == .some(false)))
    }

    /// The best entries in screen order, then room for up to a quarter more that share a word with the task, even out of sight.
    /// They are added and never take a place: the safety rules read the same list, and must not lose a field or a warning to them.
    static func choose(_ all: [Entry], limit: Int, hits: [Set<String>]) -> [Entry] {
        guard all.count > limit else { return all }
        // The address bar tells the safety rules which site this is, so a crowded page cannot push it out.
        let page = all.contains { $0.web }
        // Sixty open tabs must not push the page out of the list. The open one and its neighbours stay.
        let tabs = page ? all.indices.filter { !all[$0].web && all[$0].name == "tab" } : [], open = tabs.firstIndex { all[$0].tail.contains(" selected") } ?? 0
        let far = Set(tabs.enumerated().filter { abs($0.offset - open) > 6 }.map { $0.element })
        let score = all.indices.map { i in let e = all[i]; return e.score + (page && !e.web && (["field", "textarea"].contains(e.name) || e.label.hasPrefix("Address bar security ")) ? 1000 : 0) - (far.contains(i) ? 35 : 0) }
        var picked = Set(all.indices.sorted { score[$0] != score[$1] ? score[$0] > score[$1] : $0 < $1 }.prefix(limit))
        // The rarer the word, the more it says. One that many controls carry counts only while none of them is listed.
        let seen = hits.joined().reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }, shown = Set(picked.flatMap { hits[$0] })
        let rarity = hits.indices.compactMap { i in picked.contains(i) ? nil : hits[i].filter { seen[$0]! <= max(1, limit / 3) || !shown.contains($0) }.map { seen[$0]! }.min().map { (i, $0) } }
        picked.formUnion(rarity.sorted { $0.1 != $1.1 ? $0.1 < $1.1 : score[$0.0] != score[$1.0] ? score[$0.0] > score[$1.0] : $0.0 < $1.0 }.prefix(max(1, limit / 4)).map { $0.0 })
        return picked.sorted().map { all[$0] }
    }
    /// How many are missing. A reading that was cut short ends elsewhere each time, so it gives a round number: a still window must read the same twice.
    static func leftOut(_ left: Int, cutShort: Bool) -> String? {
        if cutShort { return (left >= 100 ? "at least \(left / 100 * 100) " : "") + "more elements not listed" }
        return left > 0 ? "\(left) more element\(left == 1 ? "" : "s") not listed" : nil
    }
    /// Folded words, without a plural ending.
    static func words<S: Sequence>(_ s: S) -> Set<String> where S.Element == String {
        var out: Set<String> = []
        for text in s { for w in fold(text).split(whereSeparator: { !$0.isLetter && !$0.isNumber }) { out.insert(String(w.count > 3 && (w.last == "s" || w.last == "x") ? w.dropLast() : w)) } }
        return out
    }
    /// Host and path of a web page. What follows can hold searches and keys, so can a ";" inside the path, and a name before the host can hold a password. None of it is kept.
    static func address(_ url: String?) -> String {
        guard let c = url.flatMap({ URLComponents(string: $0) }), ["http", "https"].contains(c.scheme?.lowercased()), let host = c.encodedHost, !host.isEmpty else { return "" }
        let path = c.percentEncodedPath.replacingOccurrences(of: "(;|%3B)[^/]*", with: "", options: [.regularExpression, .caseInsensitive])
        return String((host + (path == "/" ? "" : path)).prefix(300))
    }

    private static func mainWebArea(_ root: Node) -> (element: AXUIElement, url: String?, frame: CGRect)? {
        var best: (element: AXUIElement, url: String?, frame: CGRect, size: CGFloat)?, line = [root]
        while let n = line.popLast() {
            // The address is asked for once: it tells a page from a browser's own tabs, and is kept for the page.
            let url = n.raw.role == "AXWebArea" ? AX.url(n.element) : nil
            if n.raw.role == "AXWebArea", url?.lowercased().hasPrefix("strawberry:") != true || !AX.isBrowserUI(n.element) {
                let f = n.raw.frame ?? .zero, size = f.width * f.height
                if size >= best?.size ?? 0 { best = (n.element, url, f, size) }
            } else { line += n.children }
        }
        return best.map { ($0.element, $0.url, $0.frame) }
    }
    /// Chromium and Electron ship this ICU file inside their framework. Nothing else does.
    static func isChromium(_ pid: pid_t) -> Bool {
        guard let b = NSRunningApplication(processIdentifier: pid)?.bundleURL else { return false }
        let dir = b.appendingPathComponent("Contents/Frameworks"), fm = FileManager.default
        return ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).contains {
            $0.hasSuffix("Framework.framework") && fm.fileExists(atPath: dir.appendingPathComponent("\($0)/Resources/icudtl.dat").path)
        }
    }

    // MARK: Diff
    /// Only what changed: `+` new, `~` changed, `-` gone. Another app or window gives the full new text.
    public static func diff(from old: Snapshot, to new: Snapshot) -> String {
        guard old.app.pid == new.app.pid, old.window == new.window else { return new.text }
        func split(_ s: Snapshot) -> [(id: Substring, line: Substring)] {
            s.text.split(separator: "\n").dropFirst().filter { $0.hasPrefix("e") }.map { ($0.prefix { $0 != " " }, $0) }
        }
        let a = split(old), b = split(new)
        let was = Dictionary(a.map { ($0.id, $0.line) }, uniquingKeysWith: { x, _ in x }), now = Set(b.map(\.id))
        var out = a.filter { !now.contains($0.id) }.map { "- \($0.line)" }
        for (id, line) in b {
            if let before = was[id] { if before != line { out.append("~ \(line)") } } else { out.append("+ \(line)") }
        }
        return out.isEmpty ? "no change" : out.joined(separator: "\n")
    }
}

/// When a longer reading is worth its time, and whether the last one was.
struct SecondLook {
    private var key = "", gained: Set<String> = [], again = Date.distantPast
    func helps(_ k: String) -> Bool { !k.isEmpty && k == key && !gained.isEmpty }
    /// Due while a word is missing. A miss is believed for a while, so waiting for a slow page does not pay for it at every look.
    func isDue(_ k: String, focus: Set<String>, seen: Set<String>, now: Date = Date()) -> Bool { !k.isEmpty && !focus.isSubset(of: seen) && (k != key || now >= again) }
    mutating func note(_ k: String, gained g: Set<String>, seen: Set<String>, now: Date = Date()) { key = k; gained = g; again = now.addingTimeInterval(seen.isEmpty ? 2 : 10) }
    mutating func keep(_ seen: Set<String>) { gained.formIntersection(seen) }
}
