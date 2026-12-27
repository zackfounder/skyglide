import Foundation
import GlideKit

/// "Set the TTL of api to 5 minutes": the user's own words already say what the Save button at the end will do, so it needs no question and no second opinion.
/// Holds only for words the user said or typed now, for a record in a table of a web page, and when nothing on the page speaks of money, an account or sending. In every other case the usual rules decide.
enum AskedRecord {
    private static let saves: Set<String> = ["save", "add", "save record", "add record", "add a record", "save changes", "save variable", "add variable", "add domain", "add sitemap", "save settings", "save rule", "update", "update record", "apply changes",
                                             "enregistrer", "ajouter", "enregistrer les modifications", "ajouter un enregistrement", "ajouter l enregistrement", "ajouter un domaine", "ajouter le domaine", "ajouter la variable", "mettre a jour"]
    private static let erases: Set<String> = ["delete", "remove", "delete record", "remove record", "delete this record", "supprimer", "supprimer l enregistrement", "retirer"]
    private static let changing: Set<String> = ["add", "set", "change", "point", "make", "put", "create", "update", "edit", "replace", "move", "turn", "switch", "protect", "allow", "ajoute", "ajouter", "mets", "mettre", "change", "changer", "pointe", "pointer", "fais", "cree", "creer", "modifie", "modifier", "remplace", "remplacer", "deplace", "active", "desactive", "regle"]
    /// What tells a record to go. "Leave" and "clear" are not among them: they can mean the opposite, or everything.
    private static let removing: Set<String> = ["delete", "remove", "erase", "rid", "supprime", "supprimer", "supprimez", "efface", "effacer", "effacez", "enleve", "enlever", "enlevez", "retire", "retirer", "retirez"]
    /// A question, a wait or a change of mind is no order, whatever else is said.
    static let holding = Intent.no.union(["how", "why", "what", "should", "would", "if", "ask", "before", "until", "stop", "cancel", "nevermind", "instead", "draft", "comment", "pourquoi", "si", "demande", "demander", "demandez", "avant", "jusqu", "arrete", "arreter", "annule", "annuler", "attends", "plutot", "brouillon"])
    /// One record is named so that it stays.
    private static let sparing: Set<String> = ["keep", "keeps", "except", "excluding", "leave", "spare", "other", "others", "rest", "garde", "garder", "gardez", "conserve", "conserver", "sauf", "excepte", "hormis", "laisse", "laisser", "laissez", "autre", "autres", "reste"]
    /// Stands among what was written when Skyglide pasted something: nobody knows what it was, and no request holds it.
    static let pasted = "something\npasted"
    private static let types: Set<String> = ["a", "aaaa", "cname", "mx", "txt", "caa", "srv", "ns"]

    /// `typed` is what Skyglide has written for this request, as the gate let it through.
    static func covers(_ a: Action, _ c: RiskCategory, _ snap: Snapshot?, _ r: Request, typed: [String]) -> Bool {
        guard case .press(let id) = a, [.submit, .delete, .unknown].contains(c), let snap, let e = snap.elements.first(where: { $0.id == id }), e.isWeb, ["AXButton", "AXMenuItem"].contains(e.axRole) else { return false }
        let s = Surface(app: snap.app, snap: snap), f = Fold(e.label, label: true), said = ([r.text] + r.before)
        guard s.browser, !s.shop, !s.paying, !s.store, !s.account, !s.composing, !s.chat, !s.social, !s.mail, !f.deceptive, !said.contains(where: { !Set(Fold($0).tokens).isDisjoint(with: holding) }) else { return false }
        if erases.contains(f.text) { return c == .delete && deletes(e, snap, said) }
        guard saves.contains(f.text), said.contains(where: { !Set(Fold($0).tokens).isDisjoint(with: changing) }) else { return false }
        // Any risky word near it: money, sending, terms to accept, or "this overwrites every record". Only another button that deletes is just a choice.
        func risky(_ t: String) -> RiskCategory? { Vocabulary.find(Fold(t), in: Vocabulary.strong)?.0 }
        if risky(snap.window) != nil || Surface.near(e, in: snap).contains(where: { n in risky(n.said).map { $0 != .delete || !["AXButton", "AXLink", "AXMenuItem"].contains(n.axRole) } ?? false }) { return false }
        let filled = s.filled.filter(\.isWeb), words = said.joined(separator: "\n")
        // The page belongs to a domain or a project the user named, not to one with a similar name.
        let zones = names(snap.window), mentioned = names(words), path = names(snap.address.drop { $0 != "/" }.description)
        func meant(_ z: String) -> Bool { mentioned.contains { $0 == z || $0.hasSuffix("." + z) } }
        guard zones.isEmpty || zones.contains(where: meant), path.allSatisfy(meant), !similar(snap.window, words) else { return false }
        // "Add record" above a table only opens an empty form.
        guard !filled.isEmpty || !typed.isEmpty else { return c != .submit && f.tokens.count > 1 && ["add", "ajouter"].contains(f.tokens[0]) }
        // A new record, or one that an earlier request began: every value in the form must have been said, not only what was written now. A short number, such as a TTL, is what forms come with.
        if !r.before.isEmpty || !Set(Fold(words).tokens).isDisjoint(with: ["add", "create", "ajoute", "ajouter", "ajoutez", "cree", "creer", "creez"]),
           filled.contains(where: { let v = ($0.value ?? "").trimmingCharacters(in: .whitespaces); return !(v.count <= 5 && v.allSatisfy(\.isNumber)) && v.lowercased() != "auto" && !holds(words, v, zone: snap) }) { return false }
        // The view may be from before the typing, so what counts is everything written for this request: all of it must be the user's own words. And the record in the form must be the one they named.
        let named = filled.filter { ["name", "host", "hostname", "subdomain", "nom", "hote", "sous domaine"].contains(Fold($0.label).text) }
        return typed.allSatisfy { holds(words, $0, zone: snap) } && (typed.isEmpty ? !named.isEmpty : true) && named.allSatisfy { holds(words, $0.value ?? "", zone: snap) } && (!named.isEmpty || isRecord(snap))
    }
    /// What a field holds after this step, as a whole: "10" added to "198.51.100.1" is an address nobody said.
    static func written(_ a: Action, _ snap: Snapshot?) -> String? {
        func now(_ id: Int) -> String { snap?.elements.first { $0.id == id }?.value ?? "" }
        switch a {
        case .setText(_, let t): return t
        case .appendText(let id, let t): return now(id) + t
        case .replaceText(let id, let old, let new): return old.isEmpty ? new : now(id).replacingOccurrences(of: old, with: new)
        case .key(let k): return RiskAssessor.parse(k).map { $0.key == "v" && $0.mods.contains("cmd") } ?? false ? pasted : nil
        case .menu(let p): return p.last.map { Fold($0).hasAny(["paste", "coller"]) } ?? false ? pasted : nil
        case .point(let t): return t.kind == .drag ? pasted : nil      // text can be dropped into a field
        default: return nil
        }
    }
    /// A form for a record or a variable that has not been filled in yet in this view: it has an empty field for the name.
    private static func isRecord(_ snap: Snapshot) -> Bool { snap.elements.contains { $0.isWeb && Surface.editable.contains($0.axRole) && ["name", "host", "hostname", "subdomain", "nom", "hote", "sous domaine"].contains(Fold($0.label).text) } }
    /// "atelier-old settings" when the user said "atelier".
    private static func similar(_ window: String, _ words: String) -> Bool {
        window.lowercased().split { !($0.isLetter || $0.isNumber || "-_".contains($0)) }.contains { w in
            guard let cut = w.firstIndex(where: { "-_".contains($0) }), cut > w.startIndex else { return false }
            return !holds(words, String(w)) && w.indices.filter { "-_".contains(w[$0]) }.contains { holds(words, String(w[..<$0])) }
        }
    }

    /// The value stands in the words as a whole, not as a part of a longer one: "10" is not in "203.0.113.10". "@" is the domain itself.
    static func holds(_ words: String, _ raw: String, zone: Snapshot? = nil) -> Bool {
        let v = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(); guard !v.isEmpty else { return false }
        let w = words.lowercased().replacingOccurrences(of: "’", with: "'")
        func whole(_ v: String) -> Bool {
            var from = w.startIndex
            while let x = w.range(of: v.replacingOccurrences(of: "’", with: "'"), range: from..<w.endIndex) {
                func inside(_ c: Character) -> Bool { c.isLetter || c.isNumber || "-_/@:=".contains(c) }
                let before = x.lowerBound > w.startIndex ? w[w.index(before: x.lowerBound)] : " ", after = x.upperBound < w.endIndex ? w[x.upperBound] : " ", next = x.upperBound < w.endIndex && w.index(after: x.upperBound) < w.endIndex ? w[w.index(after: x.upperBound)] : " "
                if !inside(before), before != ".", after == ":" || !inside(after), !(".:".contains(after) && inside(next)) { return true }
                from = w.index(after: x.lowerBound)
            }
            return false
        }
        if whole(v) { return true }
        // "shop" in a field that adds the domain by itself, for the shop.lumen.test the user said. And "@" for lumen.test.
        guard let zone, v.range(of: "^(@|[a-z0-9_-]+(\\.[a-z0-9_-]+)*)$", options: .regularExpression) != nil else { return false }
        return names(zone.window + " " + zone.address).contains { z in whole(v == "@" ? z : v + "." + z) }
    }
    /// Names with a dot in them, such as api.lumen.test.
    static func names(_ t: String) -> Set<String> {
        Set(Secrets.hits(Secrets.regex("(?<![A-Za-z0-9_.@-])[A-Za-z0-9_][A-Za-z0-9_-]*(\\.[A-Za-z0-9_-]+)*\\.[A-Za-z]{2,}(?![A-Za-z0-9_-]|[A-Za-z0-9._-]*@)"), t).map { $0.lowercased() })
    }

    /// Only the record that the user named, by its whole name, and only where the page itself names exactly that one: in the question it asks, or in the row of the button.
    private static func deletes(_ e: ScreenElement, _ snap: Snapshot, _ said: [String]) -> Bool {
        guard !said.contains(where: { !Set(Fold($0).tokens).isDisjoint(with: sparing) }) else { return false }
        // Only the part of the sentence that says to delete: in "delete a, then change b" nothing says that b goes.
        let orders = said.flatMap { $0.replacingOccurrences(of: "[,;:!?\n]|\\.(?=\\s|$)|\\b(and|then|but|et|puis|mais)\\b", with: "\n", options: [.regularExpression, .caseInsensitive]).components(separatedBy: "\n") }.filter { !Set(Fold($0).tokens).isDisjoint(with: removing) }.joined(separator: "\n"); guard !orders.isEmpty else { return false }
        let texts = snap.elements.filter { $0.isWeb && $0.id != e.id && ["AXStaticText", "AXHeading"].contains($0.axRole) }
        let asking = texts.map(\.said).filter { $0.contains("?") && !Set(Fold($0).tokens).isDisjoint(with: Intent.verbs[.delete]!) && $0.count < 200 }
        let told: [String]
        if asking.count == 1 { told = [String(asking[0].prefix { $0 != "?" })] }
        else if asking.isEmpty, let r = e.frame { told = texts.filter { t in t.frame.map { abs($0.midY - r.midY) < 8 } ?? false }.map(\.said) }
        else { return false }
        let line = told.joined(separator: " "), t = Set(Fold(asking.first ?? line).tokens)
        // Only a record goes. A domain, a project or a data base is always asked about.
        guard t.isDisjoint(with: ["domain", "domaine", "project", "projet", "database", "zone", "account", "compte", "repository", "depot", "site", "website", "team", "all", "tout", "tous", "every"]) else { return false }
        let kind = types.intersection(line.lowercased().split { !$0.isLetter }.map(String.init)), zones = names(snap.window + " " + snap.address)
        guard kind.count == 1, let type = kind.first else { return false }
        let asked = types.subtracting(["a"]).intersection(Fold(orders).tokens), records = names(line).filter { n in zones.contains { n.hasSuffix("." + $0) } }
        guard records.count == 1, let name = records.first, names(orders).subtracting(zones).isSubset(of: [name]), asked.isEmpty || asked == [type] else { return false }
        guard asked == [type] || texts.filter({ $0.said.lowercased() == name }).count <= 1 else { return false }      // two records of that name, and nobody said which
        if holds(orders, name) { return true }
        // "the TXT record old-check", with the domain named elsewhere.
        return zones.contains { z in name.hasSuffix("." + z) && holds(said.joined(separator: "\n"), z) && holds(orders, String(name.dropLast(z.count + 1))) }
    }
}
