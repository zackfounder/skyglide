import Foundation
import GlideKit

/// A chat does the thinking and Skyglide only looks, presses and types. No model of Skyglide's own is asked, so no key is needed.
/// Every step still goes through the safety check as a step of a chat.
enum ByHand {
    static let limit = 10
    /// Apps a chat may never press in: its own window, where the user answers its questions, and Skyglide.
    static func isOffLimits(_ a: AppRef) -> Bool { let b = a.bundleID.lowercased(); return b.hasPrefix("com.anthropic.") || b.hasPrefix("app.skyglide.") || b.hasPrefix("local.glide.") }

    enum Read { case steps([Action]), wrong(String) }
    static func read(_ any: Any?) -> Read {
        guard let list = any as? [[String: Any]], (1...limit).contains(list.count) else { return .wrong("Give 1 to \(limit) actions.") }
        var out: [Action] = []
        for (i, m) in list.enumerated() {
            func no(_ why: String) -> Read { .wrong("Action \(i + 1): \(why) Nothing was done.") }
            let does = m["do"] as? String ?? "", text = m["text"] as? String, id = (m["id"] as? Int) ?? (m["id"] as? String).flatMap { Int($0.drop { $0 == "e" }) }
            guard (text ?? "").count <= 10_000 else { return no("the text is too long.") }
            switch does {
            case "press": guard let id else { return no("press needs the \"id\" of an item.") }; out.append(.press(element: id))
            case "type": guard let id, let text else { return no("type needs \"id\" and \"text\".") }; out.append(.setText(element: id, text))
            case "add": guard let id, let text else { return no("add needs \"id\" and \"text\".") }; out.append(.appendText(element: id, text))
            case "key": guard let text, !text.isEmpty, text.count < 40 else { return no("key needs \"text\", such as return or cmd+n.") }; out.append(.key(text))
            case "scroll": out.append(.scroll(element: id, lines: max(-60, min(60, m["lines"] as? Int ?? 15))))
            case "menu":
                let path = (text ?? "").split(separator: ">").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                guard path.count > 1 else { return no("menu needs \"text\" such as File > New.") }; out.append(.menu(path))
            case "open_app": guard let text, !text.isEmpty else { return no("open_app needs the app's name as \"text\".") }; out.append(.openApp(text))
            case "open_url":
                guard let text, let u = URLComponents(string: Step.address(text)), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), let s = u.string else { return no("open_url needs a web address as \"text\".") }
                out.append(.openURL(s))
            default: return no("\"do\" must be press, type, add, key, scroll, menu, open_app or open_url.")
            }
        }
        return .steps(out)
    }
    static func written(_ a: Action) -> String? { switch a { case .setText(_, let t), .appendText(_, let t), .openURL(let t): t; default: nil } }
    static func opens(_ a: Action) -> Bool { switch a { case .openApp, .openURL: true; default: false } }

    /// The item the chat meant, on the screen as it is now. Nil when that is not certain, so a list that moved never gets the wrong row pressed.
    static func same(_ id: Int, of old: Snapshot, in now: Snapshot) -> Int? {
        guard old.app == now.app, let e = old.elements.first(where: { $0.id == id }) else { return nil }
        func host(_ s: Snapshot) -> String? { URLComponents(string: s.address)?.host }
        guard host(old) == host(now) else { return nil }
        func like(_ o: ScreenElement) -> Bool { o.role == e.role && o.label == e.label && o.isWeb == e.isWeb }
        let before = old.elements.filter(like), after = now.elements.filter(like)
        if before.count == 1, after.count == 1, !e.label.isEmpty { return after[0].id }
        // Twins are told apart by their place, and only while there are as many as before.
        guard before.count == after.count, let f = e.frame else { return nil }
        let there = after.filter { o in o.frame.map { abs($0.minX - f.minX) < 3 && abs($0.minY - f.minY) < 3 && abs($0.width - f.width) < 3 } ?? false }
        return there.count == 1 ? there[0].id : nil
    }
    static func moved(_ a: Action, to id: Int) -> Action { switch a {
        case .press: .press(element: id); case .setText(_, let t): .setText(element: id, t); case .appendText(_, let t): .appendText(element: id, t)
        case .scroll(_, let n): .scroll(element: id, lines: n); default: a } }

    struct Ending { var state = "done", did: [String] = [], message = "", now: Snapshot? }
}
