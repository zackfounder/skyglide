import Foundation
import GlideKit

/// A request that began with the name asks before every setting, file and form, since anybody in the room can say the name.
/// When the user has switched on "only my voice" and this request was spoken by that voice, a step they named and can take back is treated like one with the key held.
/// Sending, paying, deleting, publishing, installing, accounts and commands keep their card, and so does everything that was not named.
enum OwnVoice {
    /// The request as the rules may read it for this one step.
    static func reading(_ r: Request, _ a: Action, _ snap: Snapshot?, typed: [String], assess: (Request) -> Assessment) -> Request {
        guard r.handsFree, r.ownVoice, r.origin == .voice, Handed.now == nil else { return r }
        if case .trash = a { return r }
        guard case .ask(let free, _) = assess(r), [.files, .settings, .submit, .unknown].contains(free) else { return r }
        var key = r; key.handsFree = false
        switch assess(key) {
        case .safe where [.files, .settings].contains(free): return named(a, snap, r) ? key : r
        case .ask(let c, let why) where [.files, .settings].contains(c) && why.isEmpty: return named(a, snap, r) ? key : r
        case .ask(let c, let why): return AskedForm.covers(a, c, why, snap, key, typed: typed) || c != .delete && AskedRecord.covers(a, c, snap, key, typed: typed) ? key : r
        default: return r
        }
    }

    private static let verbs: [Set<String>] = [["save", "enregistre", "enregistrer", "enregistrez", "sauvegarde", "sauvegarder", "sauvegardez"], ["rename", "renomme", "renommer", "renommez"], ["duplicate", "duplique", "dupliquer", "dupliquez"], ["export", "exporte", "exporter", "exportez"], ["folder", "dossier"], ["paste", "coller", "colle", "collez"]]
    private static let moves: Set<String> = ["move", "put", "sort", "tidy", "deplace", "deplacer", "deplacez", "mets", "mettre", "mettez", "range", "ranger", "rangez"]
    private static let folders: [String: Set<String>] = ["documents": ["document", "documents"], "desktop": ["desktop", "bureau"], "downloads": ["downloads", "download", "telechargements"], "pictures": ["pictures", "images"], "movies": ["movies", "videos"], "music": ["music", "musique"]]

    static func named(_ a: Action, _ snap: Snapshot?, _ r: Request) -> Bool {
        func said(_ want: Set<String>) -> Bool { !want.isEmpty && Intent.said(r, about: want) { $0.isSuperset(of: want) } }
        func verb(_ label: String) -> Bool { let t = Set(Fold(label).tokens); return verbs.contains { v in !t.isDisjoint(with: v) && Intent.said(r, about: v) { !$0.isDisjoint(with: v) } } }
        func folder(_ path: String) -> Bool {
            let n = Fold((path as NSString).lastPathComponent), known = folders[n.text] ?? []
            return known.isEmpty ? said(Set(n.tokens)) : Intent.said(r, about: known) { !$0.isDisjoint(with: known) }
        }
        switch a {
        case .newFolder(let p): return folder(p)
        case .moveFiles(let p, _, let to):
            let parts = Set(Fold(p).tokens)
            // "Move my screenshots": the pattern is "Screenshot*.png". A star alone needs "all" or "everything".
            let all: Set<String> = ["all", "everything", "tout", "tous", "toutes"], stems = parts.filter { $0.count > 2 && !(p.contains("*") && parts.count > 1 && ["png", "jpg", "jpeg", "heic", "mov"].contains($0)) }
            let files = Intent.said(r, about: moves) { w in !w.isDisjoint(with: moves) && (stems.isEmpty ? !w.isDisjoint(with: all) : p.contains("*") ? stems.allSatisfy { s in w.contains { $0.hasPrefix(s) } } : w.isSuperset(of: parts)) }
            return files && folder(to)
        case .press(let id): guard let e = snap?.elements.first(where: { $0.id == id }) else { return false }; return !Fold(e.label).deceptive && (Gate.named(e.label, by: r) || verb(e.label))
        case .menu(let p): return p.last.map { !Fold($0).deceptive && (Gate.named($0, by: r) || verb($0)) } ?? false
        case .key(let k):
            guard let c = RiskAssessor.parse(k) else { return false }
            if c.key == "s", c.mods == ["cmd"] { return verb("save") }
            return c.key == "return" && c.mods.isEmpty && (verb("rename") || verb("folder"))
        case .setText(_, let t), .appendText(_, let t), .replaceText(_, _, let t): return AskedRecord.holds(([r.text] + r.before).joined(separator: "\n"), t)
        default: return false
        }
    }
}
