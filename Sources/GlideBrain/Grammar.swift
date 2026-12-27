import Foundation
import GlideKit

/// Turns streamed text into whole lines as soon as each newline arrives.
struct LineSplitter {
    private var rest = ""
    mutating func push(_ t: String) -> [String] {
        rest += t
        guard rest.contains(where: \.isNewline) else { return [] }
        var parts = rest.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        rest = parts.removeLast()
        return parts
    }
    mutating func flush() -> String? { defer { rest = "" }; return rest.isEmpty ? nil : rest }
}

/// One line of the model's reply.
enum Step: Equatable {
    case act(Action), when(String), secret(String, SecretTarget), saveSecret(String, Int), copy(Int, Int), keep(Int, String), put(Int, String), ink(CGPoint, Int), taps([Aim], String), sweep(String), see, point(Pointing.Kind, [Aim], String), show(Int, String), showMenu([String], String), sketch(ScreenStroke.Shape, [Int], String), look(String), wait(Double), read(String), note(String), ask(String), page(String), text(String), list(String, String), reflex(String), listen, world(String), done(String), cannot(String), deferToPlanner, invalid(String)

    /// "play2048.co" is an address too. Only a plain site name gets https; anything else is left for the safety check to judge.
    static func address(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: CharacterSet(charactersIn: " <>\"'")).replacingOccurrences(of: " ", with: "%20")
        return t.range(of: "^[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)*\\.[A-Za-z]{2,}([/?#].*)?$", options: .regularExpression) != nil ? "https://" + t : t
    }
    /// Nil for blank lines and code fences.
    static func parse(_ raw: String) -> Step? {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty || line.hasPrefix("```") { return nil }
        let f = fields(line)
        let verb = f[0].lowercased().trimmingCharacters(in: .whitespaces)
        func arg(_ i: Int) -> String { i < f.count ? unescape(f[i]).trimmingCharacters(in: .whitespaces) : "" }
        func rest(_ i: Int) -> String { i < f.count ? unescape(f[i...].joined(separator: "|")) : "" }   // free text keeps its own bars and spaces
        func id(_ i: Int) -> Int? {
            guard i < f.count else { return nil }
            var s = f[i].trimmingCharacters(in: CharacterSet(charactersIn: " \"'[]"))
            if s.first == "e" || s.first == "E" { s.removeFirst() }
            return Int(s)
        }
        let bad = Step.invalid(String(line.prefix(80)))
        func need(_ s: String, _ make: (String) -> Step) -> Step { s.isEmpty ? bad : make(s) }
        switch verb {
        case "press": return id(1).map { .act(.press(element: $0)) } ?? bad
        case "set": return f.count > 2 ? id(1).map { .act(.setText(element: $0, rest(2))) } ?? bad : bad
        case "append": return f.count > 2 ? id(1).map { .act(.appendText(element: $0, rest(2))) } ?? bad : bad
        case "replace": return f.count > 3 && !f[2].isEmpty ? id(1).map { .act(.replaceText(element: $0, old: unescape(f[2]), new: rest(3))) } ?? bad : bad
        case "scroll":
            guard let n = Int(arg(2)), n != 0, abs(n) <= 500 || abs(n) == 1000 else { return bad }
            return .act(.scroll(element: id(1), lines: n))
        case "key": return need(arg(1)) { k in
            var k = k.lowercased()      // "ArrowUp" and "up arrow" are what web pages and people call it
            for d in ["up", "down", "left", "right"] { for n in ["arrow" + d, "arrow " + d, "arrow_" + d, d + " arrow", d + "arrow"] { k = k.replacingOccurrences(of: n, with: d) } }
            return .act(.key(k))
        }
        case "menu":
            let path = f.dropFirst().map { unescape($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return path.count > 1 ? .act(.menu(path)) : bad
        case "open": return need(arg(1)) { .act(.openApp($0)) }
        case "switch": return need(arg(1)) { .act(.switchTo($0)) }
        case "url":
            if f.count == 3, !arg(1).isEmpty, !arg(2).isEmpty { return .act(.openLink(Self.address(arg(1)), app: arg(2))) }
            return need(rest(1).trimmingCharacters(in: .whitespaces)) { .act(.openURL(Self.address($0))) }
        case "pane": return need(arg(1)) { .act(.openSettings($0)) }
        case "move": return f.count == 4 && !arg(1).isEmpty && !arg(2).isEmpty && !arg(3).isEmpty ? .act(.moveFiles(pattern: arg(1), from: arg(2), to: arg(3))) : bad
        case "newfolder": return need(arg(1)) { .act(.newFolder(path: $0)) }
        case "trash": return need(arg(1)) { .act(.trash(path: $0)) }
        case "show":
            let path = arg(1).components(separatedBy: " > ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if path.count > 1 { return .showMenu(path, ShowMe.label(rest(2))) }
            return id(1).map { .show($0, ShowMe.label(rest(2))) } ?? bad
        case "ring", "underline", "aside":      // free strokes, on controls named by their ID
            let ids = arg(1).split(separator: ",").map { Int($0.trimmingCharacters(in: CharacterSet(charactersIn: " eE[]"))) }
            return ids.isEmpty || ids.contains(nil) || ids.count > 12 ? bad : .sketch(.init(rawValue: verb)!, ids.compactMap { $0 }, ShowMe.label(rest(2)))
        case "arrow": if let a = id(1), let b = id(2), a != b { return .sketch(.arrow, [a, b], ShowMe.label(rest(3))) }; return bad
        case "see": return .see
        case "select": return id(1).map { .point(.tap3, [.element($0)], ShowMe.label(rest(2))) } ?? bad
        case "copy": if let a = id(1), let b = id(2), a != b { return .copy(a, b) }; return bad
        case "keep", "put":      // f.count == 3: a name is one short word, so a value written out here is no action
            guard let n = id(1), f.count == 3, arg(2).range(of: "^[\\p{L}\\p{N}_ .-]{1,40}$", options: .regularExpression) != nil else { return bad }
            return verb == "keep" ? .keep(n, arg(2).lowercased()) : .put(n, arg(2).lowercased())
        case "secret":      // a name and a field, never a value
            guard f.count == 3, !arg(1).isEmpty else { return bad }
            return arg(2).lowercased() == "password" ? .secret(arg(1), .password) : id(2).map { .secret(arg(1), .element($0)) } ?? bad
        case "savesecret": return f.count == 3 && !arg(1).isEmpty ? id(2).map { .saveSecret(arg(1), $0) } ?? bad : bad
        case "colour", "color": if f.count > 2, case .pixel(let p)? = Places.parse(f[1]), let to = id(2) { return .ink(p, to) }; return bad
        case "taps":        // places first, the last part may be words
            let way = f.dropFirst().map(Places.parse).prefix { $0 != nil }.compactMap { $0 }
            return way.count < 2 || way.count > 24 || way.count < f.count - 2 ? bad : .taps(way, ShowMe.label(rest(1 + way.count)))
        case "sweep": return need(arg(1)) { .sweep($0) }
        case "tap", "tap2", "tap3", "hover":
            guard f.count > 1, let a = Places.parse(f[1]) else { return bad }
            if verb == "tap", let n = a.element { return .act(.press(element: n)) }
            return .point(Pointing.Kind(rawValue: verb)!, [a], ShowMe.label(rest(2)))
        case "drag":
            let way = f.dropFirst().prefix(12).map(Places.parse).prefix { $0 != nil }.compactMap { $0 }
            return way.count < 2 ? bad : .point(.drag, way, ShowMe.label(rest(1 + way.count)))
        case "when": return need(arg(1)) { .when($0) }
        case "look": return .look(arg(1))
        case "wait": return .wait(min(600, max(0, Double(arg(1).filter { $0.isNumber || $0 == "." }) ?? 0)))
        case "read": return .read(rest(1).trimmingCharacters(in: .whitespaces))
        case "note": return need(rest(1).trimmingCharacters(in: .whitespaces)) { .note($0) }
        case "ask": return need(rest(1)) { .ask($0) }
        case "page": return .page(rest(1).trimmingCharacters(in: .whitespaces))
        case "text": return .text(rest(1).trimmingCharacters(in: .whitespaces))
        case "list": return .list(arg(1), rest(2).trimmingCharacters(in: .whitespaces))
        case "world": return need(rest(1).trimmingCharacters(in: .whitespaces)) { .world($0) }
        case "reflex": return need(rest(1).trimmingCharacters(in: .whitespaces)) { .reflex($0) }
        case "listen": return .listen
        case "done": return .done(rest(1).trimmingCharacters(in: .whitespaces))
        case "cannot": return need(rest(1).trimmingCharacters(in: .whitespaces)) { .cannot($0) }
        case "defer": return .deferToPlanner
        default: return bad
        }
    }

    /// Splits on bars, but not on an escaped bar.
    static func fields(_ s: String) -> [String] {
        var out = [""], esc = false
        for c in s {
            if esc { out[out.count - 1].append(c); esc = false; continue }
            if c == "\\" { esc = true; out[out.count - 1].append(c); continue }
            if c == "|" { out.append("") } else { out[out.count - 1].append(c) }
        }
        return out
    }
    static func unescape(_ s: String) -> String {
        var out = "", esc = false
        for c in s {
            if esc {
                esc = false
                switch c { case "n": out += "\n"; case "t": out += "\t"; case "|", "\\": out.append(c); default: out += "\\"; out.append(c) }
            } else if c == "\\" { esc = true } else { out.append(c) }
        }
        return esc ? out + "\\" : out
    }
}

extension Action {
    var element: Int? {
        switch self {
        case .press(let e), .setText(let e, _), .appendText(let e, _), .replaceText(let e, _, _): return e
        case .scroll(let e, _): return e
        default: return nil
        }
    }
    func with(element n: Int) -> Action {
        switch self {
        case .press: return .press(element: n)
        case .setText(_, let t): return .setText(element: n, t)
        case .appendText(_, let t): return .appendText(element: n, t)
        case .replaceText(_, let o, let w): return .replaceText(element: n, old: o, new: w)
        case .scroll(_, let l): return .scroll(element: n, lines: l)
        default: return self
        }
    }
    /// The fast model may start only these before the planner has spoken. Nothing here changes the user's data or takes focus.
    var isSafeStart: Bool {
        switch self { case .openApp, .openSettings, .scroll: return true; default: return false }
    }
    /// Actions after which the old screen no longer describes what is in front.
    var changesApp: Bool { switch self { case .openApp, .switchTo, .openURL, .openLink, .openSettings: return true; default: return false } }

    func describe(_ snap: Snapshot?, _ l: Language) -> String {
        let fr = l == .fr
        func name(_ id: Int) -> String {
            guard let e = snap?.elements.first(where: { $0.id == id }) else { return fr ? "un élément" : "an item" }
            return e.label.isEmpty ? e.role : "\u{201C}\(e.label.prefix(40))\u{201D}"
        }
        switch self {
        case .press(let e): return fr ? "Appuyer sur \(name(e))" : "Press \(name(e))"
        case .setText(let e, _): return fr ? "Remplir \(name(e))" : "Fill in \(name(e))"
        case .appendText(let e, _): return fr ? "Ajouter du texte dans \(name(e))" : "Add text to \(name(e))"
        case .replaceText(let e, _, _): return fr ? "Modifier le texte de \(name(e))" : "Change text in \(name(e))"
        case .scroll: return fr ? "Faire défiler" : "Scroll"
        case .drag(_, _, let w): return fr ? "Jouer \(w)" : "Play \(w)"
        case .point(let t):
            let w = t.what.isEmpty ? (fr ? "cet endroit" : "this place") : "\u{201C}\(t.what.prefix(40))\u{201D}"
            switch t.kind {
            case .tap: return fr ? "Cliquer sur \(w)" : "Click \(w)"
            case .tap3: return fr ? "Sélectionner \(w)" : "Select \(w)"
            case .tap2: return fr ? "Double-cliquer sur \(w)" : "Double click \(w)"
            case .drag: return fr ? "Faire glisser \(w)" : "Drag \(w)"
            case .hover: return fr ? "Survoler \(w)" : "Point at \(w)"
            }
        case .key(let k): return fr ? "Touches \(k)" : "Press \(k)"
        case .menu(let p): return "Menu " + p.joined(separator: " > ")
        case .openApp(let a): return fr ? "Ouvrir \(a)" : "Open \(a)"
        case .switchTo(let a): return fr ? "Passer à \(a)" : "Switch to \(a)"
        case .openURL(let u) where BrowserPage.of(u) != nil: return (fr ? "Ouvrir " : "Open ") + BrowserPage.of(u)!.name(french: fr)
        case .openLink(let u, let app) where BrowserPage.of(u) != nil: return (fr ? "Ouvrir " : "Open ") + BrowserPage.of(u)!.name(french: fr) + (fr ? " dans " : " in ") + app
        case .openURL(let u): return (fr ? "Ouvrir " : "Open ") + (URL(string: u)?.host ?? String(u.prefix(50)))
        case .openLink(let u, let app): return (fr ? "Ouvrir " : "Open ") + (URL(string: u)?.host ?? String(u.prefix(50))) + (fr ? " dans " : " in ") + app
        case .openSettings(let p): return fr ? "Ouvrir le réglage \(p)" : "Open \(p) settings"
        case .moveFiles(let p, _, let to): return fr ? "Déplacer \(p) vers \(to)" : "Move \(p) to \(to)"
        case .newFolder(let p): return fr ? "Créer le dossier \((p as NSString).lastPathComponent)" : "Make folder \((p as NSString).lastPathComponent)"
        case .trash(let p): return fr ? "Mettre \((p as NSString).lastPathComponent) à la corbeille" : "Move \((p as NSString).lastPathComponent) to the Trash"
        }
    }
}
