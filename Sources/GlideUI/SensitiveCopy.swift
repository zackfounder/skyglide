import GlideKit

/// Fixed sentences of sensitive mode: its window, its menu item and its row in Settings.
enum SensitiveCopy: CaseIterable {
    case title, why, whyOff, add, name, nameHint, value, valueHint, kind, password, key, places, placesHint, placesWhy, save, saving, cancel, unlock, unlockWhy, empty, nowhere
    case show, hide, delete, deleteAll, deleteAllSure, deleteSure, keep, end, menuOn, menuOff, older, olderUse, damaged, unknown, missing, noEnclave, open, row, rowWhy, sign
    var pair: (en: String, fr: String) { switch self {
        case .title: ("Passwords and keys", "Mots de passe et clés")
        case .why: ("Encrypted on this Mac. Claude is only given the names. Skyglide puts them in place when you ask.", "Chiffrés sur ce Mac. Claude ne reçoit que les noms. Skyglide les met en place quand vous le demandez.")
        case .whyOff: ("Sensitive mode is off, so nothing here can be used.", "Le mode sensible est désactivé, rien ici ne peut servir.")
        case .add: ("Add", "Ajouter")
        case .name: ("Name", "Nom")
        case .nameHint: ("Vercel password", "Mot de passe Vercel")
        case .value: ("Password or key", "Mot de passe ou clé")
        case .valueHint: ("Type or paste it here only", "Écrivez-le ou collez-le ici seulement")
        case .kind: ("Kind", "Type")
        case .password: ("Password", "Mot de passe")
        case .key: ("Key", "Clé")
        case .places: ("Where it may be used", "Où il peut servir")
        case .placesHint: ("vercel.com", "vercel.com")
        case .placesWhy: ("The exact address, more than one with commas. Leave it empty and I ask the first time.", "L’adresse exacte, plusieurs avec des virgules. Laissez vide et je demanderai la première fois.")
        case .save: ("Save", "Enregistrer")
        case .saving: ("Confirm it’s you", "Confirmez que c’est vous")
        case .cancel: ("Cancel", "Annuler")
        case .unlock: ("Turn on", "Activer")
        case .unlockWhy: ("Turn on sensitive mode to see the names and use them.", "Activez le mode sensible pour voir les noms et les utiliser.")
        case .empty: ("Nothing saved yet.", "Rien d’enregistré pour l’instant.")
        case .nowhere: ("Asks before its first use", "Demande avant la première utilisation")
        case .show: ("Show", "Voir")
        case .hide: ("Hide", "Masquer")
        case .delete: ("Delete", "Supprimer")
        case .deleteAll: ("Delete all", "Tout supprimer")
        case .deleteAllSure: ("Delete every saved password and key? They can’t be brought back.", "Supprimer tous les mots de passe et clés ? Ils ne pourront pas être récupérés.")
        case .deleteSure: ("Delete “%@”? It can’t be brought back.", "Supprimer « %@ » ? Il ne pourra pas être récupéré.")
        case .keep: ("Keep", "Garder")
        case .end: ("Turn off now", "Désactiver")
        case .menuOn: ("Turn on sensitive mode…", "Activer le mode sensible…")
        case .menuOff: ("Turn off sensitive mode", "Désactiver le mode sensible")
        case .older: ("This is an older copy of your vault. Something you deleted may be back, and something you added may be missing.", "C’est une ancienne copie de votre coffre. Un élément supprimé peut être revenu, un élément ajouté peut manquer.")
        case .olderUse: ("Use this copy", "Utiliser cette copie")
        case .damaged: ("Your vault was changed by something else, or comes from another Mac. It can’t be opened.", "Votre coffre a été modifié par autre chose ou vient d’un autre Mac. Il ne peut pas être ouvert.")
        case .unknown: ("Skyglide does not know this vault. Its settings were restored or lost, or the vault comes from another Mac. It stays closed. Put back the settings that belong to it, or delete it and save your passwords again.", "Skyglide ne connaît pas ce coffre. Ses réglages ont été restaurés ou perdus, ou le coffre vient d’un autre Mac. Il reste fermé. Remettez les réglages qui vont avec, ou supprimez-le et enregistrez de nouveau vos mots de passe.")
        case .missing: ("Your vault file is gone from this Mac. What was in it can’t be brought back from here.", "Le fichier de votre coffre a disparu de ce Mac. Son contenu ne peut pas être récupéré ici.")
        case .noEnclave: ("This Mac has no Secure Enclave, so Skyglide keeps no passwords here.", "Ce Mac n’a pas de Secure Enclave, Skyglide n’y garde donc pas de mots de passe.")
        case .open: ("Open", "Ouvrir")
        case .row: ("Passwords and keys", "Mots de passe et clés")
        case .rowWhy: ("Kept encrypted on this Mac, for when you ask Skyglide to log in or add a key.", "Gardés chiffrés sur ce Mac, pour quand vous demandez de vous connecter ou d’ajouter une clé.")
        case .sign: ("sensitive mode on", "mode sensible activé")
    } }
    func callAsFunction(_ l: Language) -> String { l == .fr ? pair.fr : pair.en }
    func callAsFunction(_ l: Language, _ s: String) -> String { self(l).replacingOccurrences(of: "%@", with: s) }
}
