import GlideKit

/// The two things a step from Claude changes for the gate. Both are narrow, and everything else stays as strict as before.
enum HandedRules {
    /// A step from Claude is not the user's own words, so no second opinion clears a question about sending, deleting, installing or an account.
    static func mayClear(_ c: RiskCategory) -> Bool { Handed.now.map { !$0.careful && !RiskAssessor.grave.contains(c) } ?? true }
    /// The one text and the one place: Skyglide's own report, alone in the box of a Claude session. In a terminal the question about commands stays.
    static func isReport(_ a: Action, _ s: Snapshot?, _ r: Request) -> Bool {
        guard let report = Handed.now?.report, !report.isEmpty, r.origin.isUsers, !r.handsFree, let s else { return false }
        guard Surface.starts(s.app, ["com.anthropic.claudefordesktop"]) || Surface.isBrowser(s.app) && Surface.host(of: s) == "claude.ai" else { return false }
        let written = Surface(app: s.app, snap: s).filled
        guard written.count == 1, (written[0].value ?? "").trimmingCharacters(in: .whitespacesAndNewlines) == report else { return false }
        switch a {
        case .key(let k): return k == "return"
        case .press(let id):
            guard let e = s.elements.first(where: { $0.id == id }), e.axRole == "AXButton" else { return false }
            let f = Fold(e.label, label: true); return !f.deceptive && ["send", "send message", "envoyer", "envoyer le message"].contains(f.text)
        default: return false
        }
    }
    /// A public DNS record looks like a key and may be written. Anything with the shape of a real key, a card or a password still may not.
    static func isRecord(_ new: String) -> Bool {
        guard let h = Handed.now, h.records.contains(new) else { return false }
        let s = Secrets.clean(new); return s == new.precomposedStringWithCompatibilityMapping && !Secrets.keys.contains { !Secrets.hits($0, s).isEmpty } && Secrets.hits(Secrets.named, s).isEmpty
    }
}
