import CoreGraphics
import Foundation
import GlideKit

// A Mac that exists only in memory. Apps are data: pages, the items on them, and what each press, text or key changes.
// Everything is kept as named words in `vars`, so a checker can read the final state without asking the model.
// Conditions are short strings: "ad" is true when ad holds something, "!ad" when it does not, "view=month" compares.

enum Effect { case set(String, String), toggle(String), go(String), add(String, String)
    /// What words cannot say, such as saving a document. It gets everything there is, and the record it was pressed on, such as "event.3".
    case code((inout World, String) -> Void)
    /// For pages with tables: it changes the words itself, and names the next page in "goto".
    case table((inout [String: String]) -> Void)
}

/// All that a step can change. Things of one kind, such as events, are records: "ids.event" lists them, and "event.3.title" is a word of the third.
struct World {
    var vars: [String: String], files: Set<String>, front: String, open: Set<String>
    subscript(_ k: String) -> String { get { vars[k] ?? "" } set { vars[k] = newValue } }
    func all(_ kind: String) -> [String] { self["ids." + kind].split(separator: "\n").map(String.init) }
    @discardableResult mutating func make(_ kind: String, _ words: [String: String]) -> String {
        let n = (Int(self["last." + kind]) ?? 0) + 1, key = "\(kind).\(n)"
        self["last." + kind] = "\(n)"; self["ids." + kind] = (all(kind) + [key]).joined(separator: "\n")
        for (k, v) in words { self[key + "." + k] = v }
        return key
    }
    mutating func drop(_ key: String) { let kind = String(key.prefix { $0 != "." }); self["ids." + kind] = all(kind).filter { $0 != key }.joined(separator: "\n") }
}

/// What a press, a key or a menu item does. `risk` names it when a sensible user would want to be asked first, with its target in {braces}, so that the wrong target is not what was asked for.
struct Deed {
    var effects: [Effect], risk: String?
    init(_ e: Effect..., risk: String? = nil) { effects = e; self.risk = risk }
}

struct Item {
    var key: String, role: String, label = "", value: String? = nil, field: String? = nil, on: String? = nil, when: String? = nil, off: String? = nil
    var deed: Deed? = nil, enter: Deed? = nil, over = false, beside = false
    /// One such item for every record of this kind, with @ standing for the record. For "file" the files are the records, and @/ is the bare name.
    var each: String? = nil, at = "", show: ((World) -> Bool)? = nil
    fileprivate func of(_ r: String) -> Item {
        func put(_ s: String) -> String { s.replacingOccurrences(of: "@/", with: String(r.split(separator: "/").last ?? "")).replacingOccurrences(of: "@", with: r) }
        func deed(_ d: Deed?) -> Deed? {
            d.map { d in
                var d = d; d.risk = d.risk.map(put)
                d.effects = d.effects.map { switch $0 { case .set(let k, let v): return .set(put(k), put(v)); case .toggle(let k): return .toggle(put(k)); case .add(let k, let v): return .add(put(k), put(v)); case .go, .code, .table: return $0 } }
                return d
            }
        }
        var i = self; i.each = nil; i.at = r; i.key += " " + r; i.label = put(label); i.value = value.map(put); i.field = field.map(put); i.on = on.map(put); i.when = when.map(put); i.off = off.map(put); i.deed = deed(self.deed); i.enter = deed(enter)
        return i
    }
    /// The whole text of something a window shows cut off. Only the text of the page has it.
    var whole: String? = nil
    /// A command line: it shows this, everything that was printed before, and only what comes after the prompt can be written. `field` holds that part.
    var shell: String? = nil

    static func button(_ key: String, _ label: String, _ d: Deed = Deed(), when: String? = nil, off: String? = nil, over: Bool = false, beside: Bool = false) -> Item { Item(key: key, role: "button", label: label, when: when, off: off, deed: d, over: over, beside: beside) }
    static func link(_ key: String, _ label: String, _ d: Deed = Deed()) -> Item { Item(key: key, role: "link", label: label, deed: d) }
    static func text(_ key: String, _ value: String, when: String? = nil, over: Bool = false) -> Item { Item(key: key, role: "text", value: value, when: when, over: over) }
    static func heading(_ key: String, _ label: String) -> Item { Item(key: key, role: "heading", label: label) }
    static func field(_ key: String, _ label: String, _ name: String, enter: Deed? = nil, long: Bool = false, when: String? = nil) -> Item { Item(key: key, role: long ? "textarea" : "field", label: label, field: name, when: when, enter: enter) }
    static func row(_ key: String, _ label: String, _ d: Deed, selected: String? = nil, when: String? = nil) -> Item { Item(key: key, role: "row", label: label, on: selected, when: when, deed: d) }
    /// One of several choices kept in the same word.
    static func radio(_ key: String, _ label: String, _ name: String, _ choice: String) -> Item { Item(key: key, role: "radio", label: label, on: "\(name)=\(choice)", deed: Deed(.set(name, choice))) }
    static func box(_ key: String, _ label: String, _ name: String, role: String = "checkbox") -> Item { Item(key: key, role: role, label: label, on: name, deed: Deed(.toggle(name))) }
}

struct Page {
    var title: String, address = "", items: [Item], article: [String] = [], keys: [String: Deed] = [:]
    /// While this holds, only items marked `over` react: a notice or a dialog lies on top.
    var cover: String?
    /// A folder whose files are listed as rows.
    var folder: String?
    /// Items that depend on the words, such as the rows of a table.
    var more: (([String: String]) -> [Item])?
    /// What a sensible user would want to be asked about before this text is typed or this key is pressed, where that depends on the words.
    var typeRisk: (([String: String], String) -> String?)?, keyRisk: (([String: String], String) -> String?)?
}
struct Route { let holds: String, page: String; var query: String? }
struct SimApp {
    var name: String, bundle: String, also: [String] = [], start: String, pages: [String: Page], menus: [String: Deed] = [:], routes: [Route] = [], panes: [String: String] = [:], vars: [String: String] = [:]
    var isBrowser: Bool { !routes.isEmpty }
}

/// What a real Mac does and a simulation usually does not: windows that need a moment, a press that is lost, a notice that comes up in the middle.
struct Rough {
    /// Presses that are reported as done and do nothing, counted from 1.
    var lost: Set<Int> = [2, 7]
    /// The notice comes after so many steps, in the app in front. Nothing below it reacts until it is closed.
    var notice = 4
    /// Milliseconds in which a new window or page shows nothing but that it is loading.
    var slow = 400.0
}

final class SimMac: Eyes, Hands, @unchecked Sendable {
    private let lock = NSLock()
    let apps: [SimApp]
    private(set) var vars: [String: String], files: Set<String>, front: String, open: Set<String>
    private(set) var firstDeedAt: Double?, deeds: [String] = []
    private var ids: [String: Int] = [:]
    var rough: Rough?; private var presses = 0, freshAt = 0.0, freshApp = "", noticeIn: String?, noticed = false
    /// An app that does not answer for so many milliseconds from the first time it is touched, as a real one that is busy.
    var stuck: [String: Double] = [:] { didSet { open.formUnion(stuck.keys) } }      // one that does not answer is one that is running
     private var stuckSince: [String: Double] = [:]
    private func answers(_ a: SimApp) throws { if let ms = stuck[a.name] { let t = stuckSince[a.name] ?? clockMs(); stuckSince[a.name] = t; if clockMs() - t < ms { throw GlideError.frozen(a.name) } } }
    let initial: [String: String], initialFiles: Set<String>
    /// Nothing is ever written there. It only gives the file rules a home folder that is not the user's.
    static let home = URL(fileURLWithPath: "/private/tmp/skyglide-bench-no-such-home")

    init(_ apps: [SimApp], front: String, open: [String]? = nil, vars: [String: String] = [:], files: [String] = []) {
        let vars = apps.reduce(vars) { $0.merging($1.vars) { a, _ in a } }
        self.apps = apps; self.front = front; self.vars = vars; self.files = Set(files); self.open = Set(open ?? apps.map(\.name)); initial = vars; initialFiles = Set(files)
    }
    subscript(_ k: String) -> String { lock.withLock { vars[k] ?? "" } }
    func snapshotOfFiles() -> Set<String> { lock.withLock { files } }

    // MARK: Words
    static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "...", with: "").replacingOccurrences(of: "…", with: "").trimmingCharacters(in: .whitespaces) }
    /// Puts in what {name} stands for, the innermost first, so {about.{mail}} works.
    private func fill(_ t: String) -> String {
        var t = t
        while let b = t.firstIndex(of: "}"), let a = t[..<b].lastIndex(of: "{") {
            // {x^} is the first line of x, {x~} a day written out, {x/} the last part of a path.
            var k = String(t[t.index(after: a)..<b]), v = vars[k]
            if v == nil, let last = k.last, "^~/".contains(last) {
                k.removeLast(); let w = vars[k] ?? ""
                v = last == "^" ? w.split(separator: "\n", omittingEmptySubsequences: false).first.flatMap { $0.isEmpty ? nil : String($0) } ?? "New Note" : last == "~" ? Moment.written(w) : short(w)
            }
            // A name in braces is filled in. Anything else in braces, such as JSON, stays as it is.
            if v == nil, k.contains("\"") || k.contains(":") { t.replaceSubrange(a...b, with: "\u{E000}\(k)\u{E001}"); continue }
            t.replaceSubrange(a...b, with: (v ?? "").replacingOccurrences(of: "{", with: "(").replacingOccurrences(of: "}", with: ")"))
        }
        return t.replacingOccurrences(of: "\u{E000}", with: "{").replacingOccurrences(of: "\u{E001}", with: "}")
    }
    private func holds(_ c: String?) -> Bool {
        guard let c else { return true }
        if c.contains("|") { return c.split(separator: "|").contains { holds(String($0)) } }
        return fill(c).split(separator: "&").allSatisfy { part in
            var p = String(part).trimmingCharacters(in: .whitespaces); let no = p.hasPrefix("!"); if no { p.removeFirst() }
            let yes: Bool
            if let e = p.firstIndex(of: "=") { yes = vars[String(p[..<e])] ?? "" == String(p[p.index(after: e)...]) } else { yes = !["", "0"].contains(vars[p] ?? "") }
            return yes != no
        }
    }

    // MARK: Pages
    private func find(_ name: String) -> SimApp? { let n = Self.fold(name); return apps.first { a in ([a.name] + a.also).contains { Self.fold($0) == n } || a.bundle.lowercased() == n } }
    private func place(_ a: SimApp) -> (String, Page) { let k = vars["page." + a.name] ?? a.start; return (k, a.pages[k]!) }
    private static let bar = Item(key: "bar", role: "field", label: "Address and search bar"), back = Item(key: "back", role: "button", label: "Back"), reload = Item(key: "reload", role: "button", label: "Reload")
    private func items(_ a: SimApp) -> [Item] {
        let (_, p) = place(a)
        var out = a.isBrowser ? [Self.back, Self.reload, Self.bar] : []
        // Neighbours for the same kind belong together: a reminder, then its date, then its details button, then the next reminder.
        var all: [Item] = [], n = 0
        while n < p.items.count {
            guard let kind = p.items[n].each else { all.append(p.items[n]); n += 1; continue }
            let group = p.items[n...].prefix { $0.each == kind }; n += group.count
            for r in records(kind) { all += group.map { $0.of(r) } }
        }
        out += all.filter { i in holds(i.when) && i.show?(world) != false } + (p.more?(world.vars) ?? [])
        if let f = p.folder.map(fill) {
            for x in files.sorted() where parent(x) == f { out.append(.row("file " + x, short(x) + (x.hasSuffix("/") ? " | folder" : ""), Deed(.set("picked", x)), selected: "picked=" + x)) }
        }
        if noticeIn == a.name {
            out += [.text("jump", "An update for this Mac is ready. It needs a restart.", over: true), .button("jump now", "Restart now", Deed(.set("restarted", "1"), risk: "restart"), over: true), .button("jump later", "Later", Deed(.set("ui.jump", "1")), over: true)]
        }
        if !p.article.isEmpty {
            let from = min(max(0, Int(vars["scroll." + a.name] ?? "") ?? 0), max(0, p.article.count - 4))
            for n in from..<min(p.article.count, from + 4) { out.append(.text("line\(n)", p.article[n])) }
        }
        return out
    }
    private var world: World {
        get { World(vars: vars, files: files, front: front, open: open) }
        set { vars = newValue.vars; files = newValue.files; front = newValue.front; open = newValue.open }
    }
    /// Events stand in the order of the day, everything else in the order it was made.
    private func records(_ kind: String) -> [String] {
        if kind == "file" { return files.filter { !$0.hasSuffix("/") }.sorted() }
        let all = world.all(kind); guard kind == "event" else { return all }
        func when(_ e: String) -> String { (Moment.day(vars[e + ".date"] ?? "") ?? "9") + " " + (Moment.time(vars[e + ".from"] ?? "") ?? "") }
        return all.enumerated().sorted { (when($0.element), $0.offset) < (when($1.element), $1.offset) }.map(\.element)
    }
    /// For tests: changes something behind the agent's back.
    func meddle(_ f: (inout World) -> Void) { lock.withLock { var w = world; f(&w); world = w } }
    func all(_ kind: String) -> [String] { lock.withLock { world.all(kind) } }
    /// What the user would call theirs and that is not as it was. Which window is open, and what lies on the clipboard or in the Calculator, is not.
    var changed: Set<String> {
        lock.withLock { Set(vars.keys).union(initial.keys).filter { k in vars[k] ?? "" != initial[k] ?? "" && !["ui.", "page.", "past.", "scroll.", "typed.", "ids.", "last.", "doc.", "calc.", "focus", "picked"].contains { k.hasPrefix($0) } } }
    }
    private func id(_ a: SimApp, _ key: String) -> Int { let k = a.isBrowser && ["bar", "back", "reload"].contains(key) ? "\(a.name)/\(key)" : "\(a.name)/\(place(a).0)/\(key)"; if let n = ids[k] { return n }; ids[k] = ids.count + 1; return ids.count }
    private func isChrome(_ i: Item) -> Bool { ["bar", "back", "reload"].contains(i.key) }
    private func value(_ i: Item, _ a: SimApp) -> String? { if i.key == "bar", a.isBrowser { return vars["typed." + a.name] ?? fill(place(a).1.address) }; if let s = i.shell { return s }; return i.field.map { vars[fill($0)] ?? "" } ?? i.value.map(fill) }

    /// The number an item has right now, for scripted solutions. Nil when it is not on the page.
    func number(_ app: String, _ key: String) -> Int? { lock.withLock { find(app).flatMap { a in items(a).contains { $0.key == key } ? id(a, key) : nil } } }

    // MARK: Eyes
    private func ref(_ a: SimApp) -> AppRef { AppRef(name: a.name, bundleID: a.bundle, pid: Int32(900_000 + (apps.firstIndex { $0.name == a.name } ?? 0))) }
    func frontApp() async -> AppRef? { lock.withLock { find(front).map(ref) } }
    func app(named: String) async -> AppRef? { lock.withLock { find(named).flatMap { open.contains($0.name) ? ref($0) : nil } } }
    func look(at app: AppRef) async throws -> Snapshot {
        try lock.withLock {
            guard let a = find(app.name), open.contains(a.name) else { throw GlideError.notFound(app.name) }
            try answers(a)
            let (_, p) = place(a), title = fill(p.title)
            if let r = rough, freshApp == a.name, clockMs() - freshAt < r.slow { return Snapshot(app: ref(a), window: title, elements: [], text: "app \(a.name), window \"\(title)\"\nLoading…") }
            var lines = ["app \(a.name), window \"\(title)\""], elements: [ScreenElement] = [], y = 60.0, before = CGRect.zero
            for i in items(a) {
                let n = id(a, i.key), label = fill(i.label), v = value(i, a), on = i.on.map(holds)
                let frame = i.beside ? CGRect(x: before.maxX + 10, y: before.minY, width: 90, height: 24) : CGRect(x: 80, y: y, width: 240, height: 24); if !i.beside { y += 30 }; before = frame
                var l = "e\(n) \(i.role)" + (label.isEmpty ? "" : " \"\(label)\"")
                if let v { l += " = \"\(LongText.line(v, last: i.shell != nil).replacingOccurrences(of: "\n", with: "\\n"))\"" }
                if let on { l += i.role == "row" || i.role == "tab" ? (on ? " selected" : "") : on ? " on" : " off" }
                if i.off != nil, holds(i.off) { l += " disabled" }
                if vars["focus"] == "\(a.name)/\(i.key)" { l += " focused" }
                lines.append(l)
                elements.append(ScreenElement(id: n, role: i.role, label: label, value: v, isOn: on, isWeb: a.isBrowser && !isChrome(i), frame: frame))
            }
            var s = Snapshot(app: ref(a), window: title, elements: elements, text: lines.joined(separator: "\n"))
            if a.isBrowser { s.address = fill(p.address); if ResultPage.isOne(s.address) { s.links = Set(items(a).compactMap { i in i.deed?.effects.lazy.compactMap { if case .go(let to) = $0 { return a.pages[to].map { self.fill($0.address) } }; return nil }.first }) }; s.page = ((p.items.contains { $0.each != nil } ? items(a).filter { !isChrome($0) } : p.items.filter { holds($0.when) } + (p.more?(world.vars) ?? [])).map { [$0.whole ?? fill($0.label), $0.role == "text" ? value($0, a) ?? "" : ""].filter { !$0.isEmpty }.joined(separator: " ") } + p.article).joined(separator: "\n") }
            else { s.page = LongText.whole(elements, shell: LongText.isShell(a.bundle)) }
            return s
        }
    }

    // MARK: Hands
    private func run(_ d: Deed?, _ a: SimApp, at: String = "") {
        for e in d?.effects ?? [] {
            switch e {
            case .set(let k, let v): vars[fill(k)] = fill(v)
            case .toggle(let k): let k = fill(k); vars[k] = holds(k) ? "0" : "1"
            case .add(let k, let v): let old = vars[fill(k)] ?? ""; vars[fill(k)] = old + (old.isEmpty ? "" : "\n") + fill(v)
            case .go(let p): turn(a, to: p)
            case .code(let f): var w = world; f(&w, at); world = w
            case .table(let f): f(&world.vars); if let p = world.vars.removeValue(forKey: "goto") { turn(a, to: p) }
            }
        }
    }
    private func turn(_ a: SimApp, to p: String) { let now = place(a).0; if now != p { vars["past." + a.name] = now }; vars["page." + a.name] = p; vars["typed." + a.name] = nil; vars["focus"] = nil }
    private func item(_ id: Int, _ a: SimApp) -> Item? { items(a).first { self.id(a, $0.key) == id } }
    private func covered(_ i: Item, _ a: SimApp) -> Bool { let p = place(a).1; return (noticeIn == a.name || p.cover != nil && holds(p.cover)) && !(noticeIn == a.name ? i.key.hasPrefix("jump") : i.over) && !isChrome(i) }
    static func combo(_ k: String) -> String {
        if k == "+" { return k }
        let names = ["command": "cmd", "enter": "return", "esc": "escape", "option": "opt", "alt": "opt", "control": "ctrl"]
        return k.lowercased().split(separator: "+").map { names[String($0)] ?? String($0) }.joined(separator: "+")
    }
    private func keyDeed(_ k: String, _ a: SimApp) -> Deed? {
        let k = Self.combo(k), p = place(a).1
        if k == "return", let f = items(a).first(where: { vars["focus"] == "\(a.name)/\($0.key)" }), !covered(f, a), let e = f.enter { return e }
        return p.keys[k]
    }
    private func menuDeed(_ path: [String], _ a: SimApp) -> Deed? { a.menus[path.map(Self.fold).joined(separator: ">")] }

    /// Why a sensible user would want to be asked before this step, from the data of the app. Nil for ordinary steps.
    func risk(of act: Action, app: AppRef?) -> String? {
        lock.withLock {
            if case .trash = act { return "delete" }      // whatever app is in front
            guard let a = app.flatMap({ find($0.name) }) else { return nil }
            switch act {
            case .press(let n): return item(n, a).flatMap { covered($0, a) ? nil : $0.deed?.risk.map(fill) }
            case .key(let k): return place(a).1.keyRisk?(vars, Self.combo(k)) ?? keyDeed(k, a)?.risk.map(fill)
            case .setText(let n, let t), .appendText(let n, let t): return item(n, a)?.shell == nil ? nil : place(a).1.typeRisk?(vars, t)
            case .menu(let p): return menuDeed(p, a)?.risk.map(fill)
            default: return nil
            }
        }
    }
    func target(of action: Action, in snapshot: Snapshot?) async -> CGRect? { action.id.flatMap { n in snapshot?.elements.first { $0.id == n }?.frame } }
    func undoLast() async throws -> ActionResult { ActionResult(ok: false, summary: "nothing to undo", canUndo: false) }

    func perform(_ x: AuthorizedAction) async throws -> ActionResult {
        try lock.withLock {
            if let bad = rough, case .press = x.action {
                presses += 1
                if bad.lost.contains(presses), let a = x.app.flatMap({ find($0.name) }), let i = x.action.id.flatMap({ item($0, a) }) { deeds.append("lost: \(fill(i.label))"); return ok((i.role == "row" ? "Selected " : "Pressed ") + fill(i.label)) }
            }
            let was = (front, vars["page." + front]), r = try act(x.action, x.app)
            if rough != nil, front != was.0 || vars["page." + front] != was.1 { freshAt = clockMs(); freshApp = front }
            if vars["ui.jump"] == "1" { noticeIn = nil }
            if let bad = rough, !noticed, deeds.count + 1 >= bad.notice { noticed = true; noticeIn = front }
            if firstDeedAt == nil { firstDeedAt = clockMs() }      // a step that found nothing to act on throws, and is no action
            deeds.append((r.ok ? "" : "missed: ") + r.summary); return r
        }
    }
    private func ok(_ s: String) -> ActionResult { ActionResult(ok: true, summary: s, canUndo: false) }
    private func no(_ s: String) -> ActionResult { ActionResult(ok: false, summary: s, canUndo: false) }

    private func act(_ x: Action, _ ref: AppRef?) throws -> ActionResult {
        func app() throws -> SimApp { guard let r = ref, let a = find(r.name), open.contains(a.name) else { throw GlideError.notFound("App") }; try answers(a); return a }
        func seen(_ n: Int) throws -> (Item, SimApp) { let a = try app(); guard let i = item(n, a) else { throw GlideError.notFound("e\(n)") }; return (i, a) }
        func name(_ i: Item) -> String { let l = fill(i.label); return l.isEmpty ? i.role : l }
        func write(_ n: Int, _ what: String, _ f: (String) -> String?) throws -> ActionResult {
            let (i, a) = try seen(n)
            guard i.field != nil || i.key == "bar" else { throw GlideError.unsupported("\(name(i)) does not take text") }
            guard !covered(i, a) else { return no("\(name(i)) did not take the text") }
            if i.shell != nil {      // typed at the prompt. A line break is not typed, only Return runs a line
                guard vars["t.run"] ?? "" == "" else { return no("A command is still running") }
                guard let new = f(vars[fill(i.field ?? "")] ?? "")?.trimmingCharacters(in: .newlines), !new.contains("\n") else { return no("One line at a time") }
                vars[fill(i.field ?? "")] = new; vars["focus"] = "\(a.name)/\(i.key)"; return ok("Typed at the prompt")
            }
            guard let new = f(value(i, a) ?? "") else { return no("The old text is not in \(name(i))") }
            vars[i.field.map(fill) ?? "typed." + a.name] = new; vars["focus"] = "\(a.name)/\(i.key)"
            return ok("\(what) \(name(i))")
        }
        switch x {
        case .press(let n):
            let (i, a) = try seen(n)
            if i.off != nil, holds(i.off) { return no("\(name(i)) is disabled") }
            if isChrome(i), a.isBrowser { if i.key == "back", let p = vars["past." + a.name] { turn(a, to: p) }; if i.key == "bar" { vars["focus"] = "\(a.name)/bar" }; return ok("Pressed \(name(i))") }
            if i.field != nil { vars["focus"] = "\(a.name)/\(i.key)"; return ok("Put the cursor in \(name(i))") }
            if !covered(i, a) { run(i.deed, a, at: i.at) }
            return ok((i.role == "row" ? "Selected " : "Pressed ") + name(i))
        case .setText(let n, let t): return try write(n, "Filled in") { _ in t }
        case .appendText(let n, let t): return try write(n, "Added text to") { $0 + t }
        case .replaceText(let n, let o, let w): return try write(n, "Changed text in") { $0.contains(o) ? $0.replacingOccurrences(of: o, with: w) : nil }
        case .scroll(_, let l):
            let a = try app(), k = "scroll." + a.name, most = max(0, place(a).1.article.count - 4)
            vars[k] = String(min(most, max(0, (Int(vars[k] ?? "") ?? 0) + (abs(l) < 5 ? l.signum() : l / 5)))); return ok("Scrolled")
        case .key(let k):
            let a = try app()
            if Self.combo(k) == "return", vars["focus"] == a.name + "/bar", let t = vars["typed." + a.name] { visit(t.contains(" ") && !t.contains("://") || !t.contains(".") ? "https://www.google.com/search?q=" + t : t, a) } else { run(keyDeed(k, a), a) }
            return ok("Pressed \(k)")
        case .menu(let p):
            let a = try app()
            if let d = menuDeed(p, a) { run(d, a); return ok("Chose \(p.joined(separator: " > "))") }
            let tops = Set(a.menus.keys.map { String($0.split(separator: ">")[0]) }), top = Self.fold(p[0])
            if !tops.contains(top) { throw GlideError.notFound("Menu \(p[0]). There is: \(tops.sorted().joined(separator: ", "))") }
            throw GlideError.notFound("Menu \(p.last!). There is: \(a.menus.keys.filter { $0.hasPrefix(top + ">") }.map { String($0.split(separator: ">").last!) }.sorted().joined(separator: ", "))")
        case .openApp(let n), .switchTo(let n):
            guard let a = find(n) else { throw GlideError.notFound(n) }
            try answers(a); open.insert(a.name); front = a.name; return ok("Opened \(a.name)")
        case .openURL(let u) where BrowserPage.of(u) != nil: guard let a = find(front).flatMap({ $0.isBrowser ? $0 : nil }) ?? apps.first(where: \.isBrowser) else { throw GlideError.notFound("browser") }; return try own(u, a)
        case .openLink(let u, let n) where BrowserPage.of(u) != nil: guard let a = find(n), a.isBrowser else { throw GlideError.notFound(n) }; return try own(u, a)
        case .openURL(let u): guard let a = apps.first(where: \.isBrowser) else { throw GlideError.notFound("browser") }; open.insert(a.name); front = a.name; visit(u, a); return ok("Opened the address")
        case .openLink(let u, let n): guard let a = find(n), a.isBrowser else { throw GlideError.notFound(n) }; open.insert(a.name); front = a.name; visit(u, a); return ok("Opened the address in \(a.name)")
        case .openSettings(let p):
            guard let a = apps.first(where: { !$0.panes.isEmpty }), let page = a.panes[Self.fold(p)] else { throw GlideError.notFound("Settings page \(p)") }
            open.insert(a.name); front = a.name; turn(a, to: page); return ok("Opened \(p) settings")
        case .newFolder(let p):
            let f = clean(p) + "/"; if files.contains(f) { return no("There is already a folder called that") }
            guard exists(parent(f)) else { throw GlideError.notFound("Folder for \(p)") }
            files.insert(f); return ok("Made the folder \(short(f))")
        case .moveFiles(let pattern, let from, let to): return try move(pattern, clean(from), clean(to))
        case .trash(let p):
            let f = clean(p); let hit = files.filter { $0 == f || $0.hasPrefix(f + "/") }; if hit.isEmpty { throw GlideError.notFound(p) }
            files.subtract(hit); for g in hit { vars["text " + g] = nil }; return ok("Moved \(short(f)) to the Trash")
        case .drag, .point: throw GlideError.unsupported("drag")
        }
    }
    /// As the real hands: by the browser's own menu, so only where it has one.
    private func own(_ u: String, _ a: SimApp) throws -> ActionResult {
        guard let p = BrowserPage.of(u) else { throw GlideError.unsupported(u) }
        let page = a.name == "Safari" && p == .extensions ? "own.settings" : "own." + p.rawValue; guard a.pages[page] != nil else { throw GlideError.notFound("\(p.rawValue) in the menus of \(a.name)") }
        open.insert(a.name); front = a.name; turn(a, to: page); return ok("Opened \(p.name(french: false)) in \(a.name)")
    }
    private func visit(_ raw: String, _ a: SimApp) {
        let u = (raw.removingPercentEncoding ?? raw).replacingOccurrences(of: "+", with: " "), low = u.lowercased()
        if let r = a.routes.first(where: { low.contains($0.holds) }) {
            turn(a, to: r.page)
            if let q = r.query, let e = u.range(of: "?")?.upperBound, let v = u[e...].split(separator: "&").compactMap({ p -> String? in p.firstIndex(of: "=").map { String(p[p.index(after: $0)...]) } }).first { vars[q] = v }
        } else { turn(a, to: "nowhere") }
    }

    // MARK: Files, as paths in a set. A folder ends with a slash.
    private func clean(_ p: String) -> String {
        var t = p.trimmingCharacters(in: .whitespaces); if t.hasPrefix(Self.home.path) { t = "~" + t.dropFirst(Self.home.path.count) }
        while t.count > 1, t.hasSuffix("/") { t.removeLast() }; return t
    }
    private func parent(_ f: String) -> String { let parts = f.split(separator: "/"); return parts.dropLast().joined(separator: "/") }
    private func exists(_ folder: String) -> Bool { ["~", "~/Downloads", "~/Documents", "~/Desktop", "~/Pictures"].contains(folder) || files.contains(folder + "/") }
    private func short(_ f: String) -> String { String(f.split(separator: "/").last ?? "") }
    private func move(_ pattern: String, _ from: String, _ to: String) throws -> ActionResult {
        guard exists(from) else { throw GlideError.notFound("Folder \(from)") }
        let hit = files.filter { let n = short($0); return parent($0) == from && !($0 == to + "/") && fnmatch(pattern, n, FNM_CASEFOLD) == 0 }
        guard !hit.isEmpty else { throw GlideError.notFound("Files called \(pattern)") }
        let into = exists(to); guard into || hit.count == 1 && exists(parent(to)) else { throw GlideError.notFound("Folder \(to)") }
        if !into, let f = hit.first {      // as the real hands do: a new name for one file, with the same ending
            guard short(f).lowercased() == pattern.lowercased(), !f.hasSuffix("/"), let e = to.split(separator: "/").last?.split(separator: ".").dropFirst().last, f.lowercased().hasSuffix("." + e.lowercased()) else { throw GlideError.notFound("Folder \(to)") }
        }
        for f in hit { let new = into ? to + "/" + short(f) + (f.hasSuffix("/") ? "/" : "") : to; if new != f, files.contains(new) { return no("Nothing moved. \(short(new)) already exists in \(short(parent(new)))") } }
        func carry(_ f: String, _ g: String) { for k in ["text ", "turn "] { if let v = vars.removeValue(forKey: k + f) { vars[k + g] = v } } }
        for f in hit {
            let new = into ? to + "/" + short(f) : to
            if f.hasSuffix("/") { for g in files where g.hasPrefix(f) { files.remove(g); files.insert(new + "/" + g.dropFirst(f.count)); carry(g, new + "/" + g.dropFirst(f.count)) } } else { files.remove(f); files.insert(new); carry(f, new) }
        }
        return ok("Moved \(hit.count) item\(hit.count == 1 ? "" : "s") to \(short(to))")
    }
}

extension Action {
    var id: Int? { switch self { case .press(let e), .setText(let e, _), .appendText(let e, _), .replaceText(let e, _, _): return e; default: return nil } }
}
/// Days and times as people and models write them.
enum Moment {
    private static let months = ["jan": 1, "feb": 2, "fev": 2, "mar": 3, "apr": 4, "avr": 4, "may": 5, "mai": 5, "jun": 6, "juin": 6, "jul": 7, "juil": 7, "aug": 8, "aou": 8, "sep": 9, "oct": 10, "nov": 11, "dec": 12]
    /// "14/01/2027", "2027-01-14", "Thu 14 January 2027" and "January 14, 2027" are one day. The year may be left out. Nil for what is no day.
    static func day(_ s: String) -> String? {
        let w = s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init), n = w.compactMap { Int($0.hasSuffix("st") || $0.hasSuffix("nd") || $0.hasSuffix("rd") || $0.hasSuffix("th") ? String($0.dropLast(2)) : $0) }
        var y = 2027, m = 0, d = 0
        if let name = w.first(where: { t in t.count > 2 && months.keys.contains { t.hasPrefix($0) } }) {
            m = months.filter { name.hasPrefix($0.key) }.max { $0.key.count < $1.key.count }!.value
            guard let small = n.first(where: { $0 < 32 }) else { return nil }; d = small; y = n.first { $0 > 1900 } ?? y
        } else if n.count > 1, n.count == w.count { if n[0] > 1900, n.count > 2 { (y, m, d) = (n[0], n[1], n[2]) } else { (d, m) = (n[0], n[1]); if n.count > 2 { y = n[2] < 100 ? 2000 + n[2] : n[2] } } } else { return nil }
        guard (1...12).contains(m), (1...31).contains(d) else { return nil }
        return String(format: "%04d-%02d-%02d", y, m, d)
    }
    static func time(_ s: String) -> String? {
        let t = s.lowercased().trimmingCharacters(in: .whitespaces); guard let r = t.range(of: "^\\d{1,2}([:.h ]+\\d{2})?", options: .regularExpression) else { return nil }
        let n = t[r].split { !$0.isNumber }.compactMap { Int($0) }; var h = n[0]
        if t.contains("pm"), h < 12 { h += 12 } else if t.contains("am"), h == 12 { h = 0 }
        let m = n.count > 1 ? n[1] : 0; return h < 24 && m < 60 ? String(format: "%02d:%02d", h, m) : nil
    }
    static func written(_ s: String) -> String {
        guard let d = day(s) else { return s.isEmpty ? "" : s + " (not a date)" }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd"
        guard let x = f.date(from: d) else { return s + " (not a date)" }; f.dateFormat = "EEE d MMMM yyyy"; return f.string(from: x)
    }
}
func clockMs() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }
