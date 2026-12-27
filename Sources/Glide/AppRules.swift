import Foundation
import GlideSafety
import GlideUI

/// What the rules in Settings mean before a request has ended. The gate judges every single step anyway, and while the user talks it refuses whatever would need a card.
enum AppRules {
    static func apply(_ v: GlideSettings.Values, before old: GlideSettings.Values? = nil, to p: AppPolicy) {
        p.otherApps = rule(v.otherApps); p.names = Dictionary(v.apps.map { ($0.bundleID, $0.name) }, uniquingKeysWith: { a, _ in a })
        for a in old?.apps ?? [] where !v.apps.contains(where: { $0.bundleID == a.bundleID }) { try? p.set(nil, for: a.bundleID) }
        for a in v.apps where old?.apps.first(where: { $0.bundleID == a.bundleID })?.rule != a.rule { try? p.set(rule(a.rule), for: a.bundleID) }
    }
    private static func rule(_ r: GlideUI.AppRule) -> GlideSafety.AppRule { switch r { case .allow: .allow; case .ask: .ask; case .block: .block } }

    /// Always. "Ask" for every other app is only about chats, and an app with a rule of its own is refused step by step in the gate until the sentence has ended.
    static func mayStartEarly(_ p: AppPolicy) -> Bool { true }
    /// An answer may begin before the end unless the words name an app that asks first.
    static func mayAnswerEarly(_ text: String, _ p: AppPolicy) -> Bool {
        let said = " " + plain(text) + " "
        return !p.all.contains { k, r in r == .ask && !k.hasPrefix("site:") && [p.names[k] ?? "", k.split(separator: ".").last.map(String.init) ?? ""].contains { let n = plain($0); return !n.isEmpty && said.contains(" " + n + " ") } }
    }
    static func maySettings(_ p: AppPolicy) -> Bool { p.override(for: "com.apple.systempreferences").map { $0 == .allow } ?? (p.otherApps != .block) }
    private static func plain(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") }
}
