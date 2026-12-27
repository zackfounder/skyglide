import Foundation
import GlideKit

/// "Fill in the club form with Lina Moreau and 4B, then submit it": the user asked for exactly this form to be submitted, and everything in it is what they said.
/// Then no question is put and no model is asked. Whatever the code cannot be sure of keeps its card: money, something deleted, a message to a person, something other people will read, terms to accept, a file, a value nobody said.
enum AskedForm {
    private static let buttons: Set<String> = ["submit", "submit form", "submit the form", "submit answers", "soumettre", "soumettre le formulaire", "valider", "valider le formulaire"]
    private static let submits: Set<String> = ["submit", "submits", "soumets", "soumettre", "soumettez", "valide", "valider", "validez"], sends: Set<String> = ["send", "envoie", "envoyer", "envoyez"], forms: Set<String> = ["form", "formulaire", "survey", "questionnaire", "sondage"]
    /// A form that goes to a person, is read by others, or binds the user. The word lists for buttons do not know these.
    private static let doubts = ["contact", "message", "messages", "comment", "comments", "commentaire", "commentaires", "review", "reviews", "avis", "public", "publicly", "publique", "publiquement", "visible", "everyone", "tout le monde", "post", "posts", "terms", "conditions", "agreement", "agree", "accept", "accepte", "acceptez", "consent", "consens",
                                 "by submitting", "by clicking", "en soumettant", "en validant", "en cliquant", "donation", "don", "dons", "fee", "fees", "frais", "price", "prix", "payment", "paiement", "order", "commande", "booking", "reservation", "subscription", "abonnement", "invoice", "facture", "petition", "signature", "contract", "contrat", "vote", "candidature", "complaint", "plainte", "support", "recipient", "destinataire",
                                 "application", "apply", "job", "question", "questions", "feedback", "enquiry", "inquiry", "request", "quote", "teacher", "candidat", "candidate", "devis", "demande", "reclamation", "retour", "retours"]
    private static let choosing: Set<String> = ["choose", "select", "choisir", "choisissez", "selectionner", "selectionnez"]

    /// "Submit it", "then submit", "puis valide", "press Submit": told as an order. "So I can submit it", "I'll submit it myself" and "ready to submit" are none, and neither is an order for later.
    static func isOrdered(_ said: [String]) -> Bool {
        let later: Set<String> = ["later", "tomorrow", "tonight", "after", "once", "when", "unless", "wait", "ready", "myself", "ourselves", "demain", "tard", "apres", "lorsque", "quand", "attends", "attendez", "pret", "prete", "soir", "tantot"]
        let fillers: Set<String> = ["please", "now", "also", "just", "finally", "then", "and", "can", "could", "you", "ensuite", "maintenant", "enfin", "puis", "et", "s", "il", "te", "vous", "plait", "stp", "svp", "peux", "tu", "pouvez"], presses: Set<String> = ["press", "click", "tap", "hit", "appuie", "appuyez", "clique", "cliquez"]
        let me: Set<String> = ["i", "ill", "me", "we", "je", "j", "moi", "nous", "on"]
        guard !said.contains(where: { !Set(Fold($0).tokens).isDisjoint(with: later) }) else { return false }
        let clauses = said.flatMap { $0.replacingOccurrences(of: "[,;:!?\n]|\\.(?=\\s|$)|\\b(and|then|but|so|et|puis|mais|pour)\\b", with: "\n", options: [.regularExpression, .caseInsensitive]).components(separatedBy: "\n") }
        let about = clauses.map { Array(Fold($0).tokens.drop { fillers.contains($0) }) }.filter { !Set($0).isDisjoint(with: submits) || !Set($0).isDisjoint(with: sends) && !Set($0).isDisjoint(with: forms) }
        // Every place that speaks of it has to be an order: one that is not takes the others back.
        return !about.isEmpty && about.allSatisfy { t in Set(t).isDisjoint(with: me) && t.first.map { submits.contains($0) || sends.contains($0) || presses.contains($0) } ?? false }
    }
    /// Nothing is missing from the view. A page that still loads, or parts that were not listed, could hide a ticked box or a second button.
    static func isWhole(_ s: Snapshot) -> Bool {
        !s.text.split(separator: "\n").contains { l in l == "page still loading" || l == "page loading state unknown" || l.hasSuffix(" not listed") && l.contains(" more element") || l == "more elements not listed" }
    }

    static func covers(_ a: Action, _ c: RiskCategory, _ why: [String], _ snap: Snapshot?, _ r: Request, typed: [String]) -> Bool {
        guard c == .submit, why.isEmpty, case .press(let id) = a, let snap, let e = snap.elements.first(where: { $0.id == id }), e.isWeb, e.axRole == "AXButton" else { return false }
        let s = Surface(app: snap.app, snap: snap), f = Fold(e.label, label: true), said = [r.text] + r.before, words = said.joined(separator: "\n")
        guard s.browser, !s.shop, !s.paying, !s.store, !s.account, !s.composing, !s.chat, !s.social, !s.mail, !f.deceptive, buttons.contains(f.text) else { return false }
        // Two forms on one page: nobody knows which one was meant.
        guard snap.elements.filter({ $0.axRole == "AXButton" && buttons.contains(Fold($0.label, label: true).text) }).count == 1 else { return false }
        guard !said.contains(where: { !Set(Fold($0).tokens).isDisjoint(with: AskedRecord.holding) }), Intent.said(r, about: submits.union(sends), { !$0.isDisjoint(with: submits) || !$0.isDisjoint(with: sends) && !$0.isDisjoint(with: forms) }), isOrdered(said), isWhole(snap) else { return false }
        // Everything that stands in the form or was written for it is the user's own words.
        let filled = s.filled
        guard !filled.isEmpty || !typed.isEmpty, filled.allSatisfy({ $0.isWeb && AskedRecord.holds(words, $0.value ?? "") }), typed.allSatisfy({ AskedRecord.holds(words, $0) }) else { return false }
        for x in snap.elements where x.isWeb {
            if x.isOn == true, !Gate.named(x.label, by: r) { return false }                     // a ticked box nobody spoke of
            if ["AXPopUpButton", "AXDateTimeArea"].contains(x.axRole), let v = x.value, !v.isEmpty, Set(Fold(v).tokens).isDisjoint(with: choosing), !AskedRecord.holds(words, v) { return false }
        }
        guard Secrets.hits(Surface.price, ([snap.window, snap.text, snap.page] + snap.elements.map { $0.label + " " + ($0.value ?? "") }).joined(separator: "\n")).isEmpty, CardBuilder.attachments(snap).isEmpty else { return false }
        let near = Set(Surface.near(e, in: snap).map(\.id))
        func doubtful(_ t: String) -> Bool { let f = Fold(t); return f.deceptive || f.hasAny(doubts) || (Vocabulary.find(f, in: Vocabulary.strong).map { $0.0 != .submit } ?? false) }
        if doubtful(snap.window) || doubtful(snap.address) { return false }
        // The links at the edge of a page lead somewhere else. Those beside the button may belong to it.
        return !snap.elements.contains { x in x.id != e.id && !Surface.isAddressBar(x) && (x.axRole != "AXLink" || near.contains(x.id)) && (x.isWeb || x.isFromPicture) && (doubtful(x.label) || !Surface.editable.contains(x.axRole) && doubtful(x.value ?? "")) }
    }
}

/// "New issue", "Nouveau ticket": opens an empty form, and nothing is made until that form is sent. Only for things that are made in a form, never for a key, a payment or an order.
enum EmptyForm {
    private static let things: Set<String> = ["issue", "ticket", "task", "bug", "bug report", "milestone", "label", "project", "record", "event", "tache", "projet", "jalon", "enregistrement", "evenement"]
    static func opens(_ e: ScreenElement, _ f: Fold, _ s: Surface) -> Bool {
        guard !f.deceptive, !f.foreign, e.isWeb, s.browser, ["AXButton", "AXLink"].contains(e.axRole), let first = f.tokens.first, ["new", "nouveau", "nouvel", "nouvelle"].contains(first), things.contains(f.tokens.dropFirst().joined(separator: " ")) else { return false }
        return s.filled.isEmpty && !s.shop && !s.paying && !s.store && !s.account && !s.composing && !s.chat && !s.social && !s.settings && !s.terminal
    }
}
