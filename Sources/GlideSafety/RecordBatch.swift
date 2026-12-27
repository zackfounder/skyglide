import Foundation
import GlideKit

/// Several DNS records for one request: one card lists them all, and its yes covers exactly those, on that site, for that request.
/// A record that was not on the card, or one with another letter in it, asks again. Changing or deleting a record that exists is never covered.
struct RecordBatch {
    let site: String, records: [DNSRecord], at: Date
    private let keys: Set<String>
    static let most = 10, lasts: TimeInterval = 900

    private static let saves: Set<String> = ["save", "add", "save record", "add record", "create record", "enregistrer", "ajouter", "ajouter un enregistrement", "ajouter l enregistrement", "creer l enregistrement"]
    private static let changing: Set<String> = ["edit", "editing", "update", "updating", "modify", "change", "modifier", "modification", "changer", "replace", "remplacer"]
    /// The one new record that this Save would add, or nil when the form holds anything else.
    static func form(_ a: Action, _ snap: Snapshot?) -> (record: DNSRecord, site: String, zones: Set<String>)? {
        guard case .press(let id) = a, let snap, let e = snap.elements.first(where: { $0.id == id }), e.isWeb, e.axRole == "AXButton" else { return nil }
        let s = Surface(app: snap.app, snap: snap), f = Fold(e.label, label: true)
        guard s.browser, !f.deceptive, saves.contains(f.text), !s.shop, !s.paying, !s.store, !s.account, !s.composing, !s.chat, !s.social, !s.mail else { return nil }
        let site = s.host ?? String(snap.address.prefix { $0 != "/" }); guard !site.isEmpty else { return nil }
        // "Edit a record": what stands there now would be lost, and the card does not say so.
        for x in snap.elements where x.isWeb && x.id != id && ["AXHeading", "AXStaticText"].contains(x.axRole) { if x.said.count < 80, Fold(x.said).tokens.first.map(changing.contains) ?? false { return nil } }
        if !Set(Fold(snap.window).tokens).isDisjoint(with: changing) || Surface.near(e, in: snap).contains(where: { n in Vocabulary.find(Fold(n.said), in: Vocabulary.strong).map { [.pay, .send, .post, .install].contains($0.0) } ?? false }) { return nil }
        var type = "", name = "", value = "", priority = ""
        for x in snap.elements where x.isWeb {
            let v = (x.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines), l = Fold(x.label).text
            if x.axRole == "AXPopUpButton" { if DNSRecord.types.contains(v.uppercased()) { if !type.isEmpty { return nil }; type = v } else if !v.isEmpty, !["ttl", "duree de vie"].contains(l) { return nil }; continue }
            guard Surface.editable.contains(x.axRole), !Surface.isSearch(x), !v.isEmpty else { continue }
            switch l {
            case "name", "host", "hostname", "subdomain", "nom", "hote", "sous domaine": if !name.isEmpty { return nil }; name = v
            case "priority", "priorite": priority = v
            case "ttl": break
            case "value", "content", "target", "points to", "data", "answer", "mail server", "ipv4 address", "ipv6 address", "address", "valeur", "contenu", "cible", "pointe vers", "donnees", "adresse ipv4", "adresse ipv6", "serveur de messagerie": if !value.isEmpty { return nil }; value = v
            default: return nil                                 // something is filled in that the card would not name
            }
        }
        return DNSRecord(type: type, name: name, value: value, priority: priority).map { ($0, site, zones(snap)) }
    }
    static func zones(_ s: Snapshot) -> Set<String> { AskedRecord.names(s.window).union(AskedRecord.names(String(s.address.drop { $0 != "/" }))) }
    /// The whole records in a table of a page, read in the order of the page. A value that is cut off is left out.
    static func rows(_ s: Snapshot) -> [DNSRecord] {
        guard Surface.isBrowser(s.app) else { return [] }
        let t = s.elements.filter { $0.isWeb && ["AXStaticText", "AXCell"].contains($0.axRole) && !$0.said.trimmingCharacters(in: .whitespaces).isEmpty }
        var out: [DNSRecord] = []
        for i in t.indices where DNSRecord.types.contains(t[i].said) && i + 2 < t.count {
            if let a = t[i].frame, let b = t[i + 1].frame, let c = t[i + 2].frame, abs(a.midY - b.midY) > 14 || abs(a.minY - c.minY) > 24 { continue }
            var v = t[i + 2].said, p = ""
            if let m = v.range(of: "^(priority|priorité)? ?[0-9]{1,5},? ", options: [.regularExpression, .caseInsensitive]), t[i].said == "MX" { p = v[m].filter(\.isNumber); v.removeSubrange(m) }
            if let r = DNSRecord(type: t[i].said, name: t[i + 1].said, value: v, priority: p), !out.contains(r) { out.append(r) }
        }
        return out
    }
    /// "send", "send.lumen.test" and "@" in every way they can be meant on a page about these domains.
    private static func keys(_ r: DNSRecord, _ zones: Set<String>) -> Set<String> {
        let n = r.name.lowercased().hasSuffix(".") ? String(r.name.lowercased().dropLast()) : r.name.lowercased()
        let names = zones.contains { n == $0 || n.hasSuffix("." + $0) } ? [n] : n == "@" ? Array(zones) : zones.map { n + "." + $0 }
        return Set(names.map { [r.type, $0, r.value, r.priority].joined(separator: "\n") })
    }

    /// Nil when there is only one, or when the record in the form is none of those that are known.
    init?(_ form: (record: DNSRecord, site: String, zones: Set<String>), known: [DNSRecord], there: [DNSRecord], at: Date) {
        let zones = form.zones, mine = Self.keys(form.record, zones); guard !mine.isEmpty else { return nil }
        let has = Set(there.flatMap { Self.keys($0, zones) })
        var all: [DNSRecord] = [], taken = Set<String>()
        for r in known {
            // One for another domain does not belong on this page.
            let n = r.name.lowercased(), k = Self.keys(r, zones)
            if n.split(separator: ".").count > 1, !zones.contains(where: { n == $0 || n.hasSuffix("." + $0) }), AskedRecord.names(n).contains(n), !n.hasPrefix("_"), !n.contains("._") { continue }
            if k.isEmpty || !k.isDisjoint(with: has) || !k.isDisjoint(with: taken) { continue }
            all.append(r); taken.formUnion(k)
        }
        guard (2...Self.most).contains(all.count), !mine.isDisjoint(with: taken) else { return nil }
        site = form.site; records = all; keys = taken; self.at = at
    }
    func covers(_ form: (record: DNSRecord, site: String, zones: Set<String>), now: Date) -> Bool {
        let k = Self.keys(form.record, form.zones); return form.site == site && now.timeIntervalSince(at) <= Self.lasts && !k.isEmpty && k.isSubset(of: keys)
    }
    func card(_ c: ApprovalCard, fr: Bool) -> ApprovalCard {
        let keep = c.rows.filter { ["App", "Site", "Window", "Fenêtre", "Routine", "Asked by", "Demandé par"].contains($0.label) }
        let list = records.enumerated().map { i, r in ApprovalCard.Row((fr ? "Enregistrement " : "Record ") + "\(i + 1)", Fold.visible([r.type, r.name, r.priority.isEmpty ? nil : (fr ? "priorité " : "priority ") + r.priority, r.value].compactMap { $0 }.joined(separator: "  "))) }
        return ApprovalCard(title: fr ? "Ajouter ces \(records.count) enregistrements DNS ?" : "Add these \(records.count) DNS records?", rows: keep + list, warning: c.warning, confirm: fr ? "Tous les ajouter" : "Add them all", refuse: c.refuse)
    }
}
