import Foundation
import GlideKit

/// Rules for a request that began with the name and no key held. A video, a call or someone else in the room can say the name too,
/// so the words alone never cover a step that sends, posts, submits, or changes settings or files. The user says yes to each on a card.
extension RiskAssessor {
    /// Steps that are fine when the user holds the key, and still change a file or a setting.
    func handsFree(_ action: Action, app: AppRef?, snap: Snapshot?) -> Assessment {
        switch action {
        case .newFolder, .moveFiles: return .ask(.files, [])
        case .trash: return .ask(.delete, [])
        default: break
        }
        guard let app else { return .safe }
        let finder = app.bundleID.lowercased() == "com.apple.finder", target = action.element.flatMap { id in snap?.elements.first { $0.id == id } }
        switch action {
        case .key(let raw):
            guard let k = RiskAssessor.parse(raw) else { return .safe }
            if k.mods.contains("cmd"), k.key == "s" { return .ask(.files, []) }
            // Return renames, the others paste, duplicate, undo a move or make a folder.
            if finder, k.key == "return" || k.mods.contains("cmd") && (["v", "d", "z", "l"].contains(k.key) || k.key == "n" && k.mods.count > 1) { return .ask(.files, []) }
        case .setText, .appendText, .replaceText:
            if finder, let target, !Surface.isSearch(target) { return .ask(.files, []) }
        case .menu(let path):
            let f = Fold(path.last ?? "")
            if f.hasAny(["save", "enregistrer", "sauvegarder", "export", "exporter", "rename", "renommer", "duplicate", "dupliquer"]) { return .ask(.files, []) }
            if let top = path.first.map({ Fold($0).text }), ["file", "fichier"].contains(top), path.dropFirst().contains(where: { p in ["move to", "deplacer vers", "revert to", "revenir a"].contains { Fold(p).has($0) } }) { return .ask(.files, []) }
            if finder, let top = path.first.map({ Fold($0).text }), ["file", "fichier", "edit", "edition"].contains(top), !["new finder window", "nouvelle fenetre finder", "new tab", "nouvel onglet", "copy", "copier", "select all", "tout selectionner"].contains(f.text) { return .ask(.files, []) }
        case .press:
            guard let e = target else { return .safe }
            if finder, Fold(e.label).hasAny(["new folder", "nouveau dossier", "rename", "renommer", "duplicate", "dupliquer", "paste", "coller"]) { return .ask(.files, []) }
            if Fold(e.label).hasAny(["save", "enregistrer", "sauvegarder"]), !Surface.editable.contains(e.axRole), !RiskAssessor.rows.contains(e.axRole) { return .ask(.files, []) }
            let toggle = RiskAssessor.toggles.contains(e.axRole) || e.isOn != nil || ["AXPopUpButton", "AXSlider", "AXIncrementor"].contains(e.axRole)
            if toggle, Fold(snap?.window ?? "").hasAny(["settings", "preferences", "reglages", "parametres", "options"]) { return .ask(.settings, []) }
        default: break
        }
        return .safe
    }
}
extension Gate {
    /// The usual ways past the card hold only for a button nothing speaks against, in a place where nothing can be sent, bought or changed.
    static func mustAsk(_ c: RiskCategory, _ s: Snapshot?, _ app: AppRef?, _ r: Request) -> Bool {
        guard r.handsFree else { return false }
        guard c == .unknown, let app = app ?? s?.app else { return true }
        let p = Surface(app: app, snap: s)
        return p.composing || p.mail || p.chat || p.social || p.shop || p.store || p.account || p.settings || p.terminal || !p.filled.isEmpty || app.bundleID.lowercased() == "com.apple.finder"
    }
}
