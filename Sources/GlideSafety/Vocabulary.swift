import Foundation
import GlideKit

public enum RiskCategory: String, Codable, Sendable, CaseIterable {
    case send, post, pay, delete, install, submit, account, settings, files, link, command, unknown
}

/// English and French words, already folded: lowercase, no accents, apostrophes as spaces.
enum Vocabulary {
    enum Kind: Equatable { case sensitive(RiskCategory), weak(RiskCategory), harmless, confirm, unknown, empty }

    /// Always ask, wherever they stand in the label.
    static let strong: [(RiskCategory, [String])] = [
        (.pay, ["pay", "payer", "payez", "paye", "je paie", "je paye", "buy", "buying", "acheter", "achetez", "achat", "j achete", "checkout", "check out", "place order", "place your order", "order now", "submit order", "confirm order", "complete order", "complete purchase", "passer commande", "passer a la caisse", "aller a la caisse", "passer la commande", "passer ma commande", "commander", "commandez", "je commande", "valider ma commande", "donate", "faire un don", "bid", "encherir", "rent", "book now", "reserve", "reserver", "reservez", "transfer money", "send money", "virement", "virer", "faire un virement", "start trial", "start free trial", "free trial", "essai gratuit", "commencer l essai", "top up", "premium", "subscribe", "s abonner", "abonnez vous", "je m abonne", "cancel order", "annuler la commande", "purchase"]),
        (.send, ["send", "sends", "envoyer", "envoyez", "envoie", "j envoie", "envoi", "expedier", "paperplane", "paper plane", "schedule send", "programmer l envoi", "transferer", "forward", "reply", "reply all", "repondre", "repondre a tous", "call", "appeler", "invite", "inviter"]),
        (.post, ["publish", "publier", "publiez", "je publie", "tweet", "tweeter", "retweet", "repost", "republier", "poster", "share", "partager", "partagez", "go live", "broadcast", "diffuser", "mettre en ligne", "deploy", "deployer", "merge", "fusionner", "push", "release", "commenter", "like", "j aime", "react"]),
        (.delete, ["delete", "deletes", "remove", "erase", "discard", "wipe", "purge", "destroy", "supprimer", "supprimez", "suppression", "effacer", "effacez", "vider", "retirer", "enlever", "jeter", "abandonner", "empty trash", "move to trash", "move to bin", "mettre a la corbeille", "placer dans la corbeille", "don t save", "ne pas enregistrer", "without saving", "sans enregistrer", "reset", "reinitialiser", "replace", "remplacer", "overwrite", "ecraser", "bin", "clear all", "tout effacer", "clear history", "effacer l historique", "revert", "restore defaults"]),
        (.install, ["install", "installer", "installez", "uninstall", "desinstaller", "update now", "mettre a jour", "upgrade", "mettre a niveau", "unpack", "run anyway", "ouvrir quand meme", "open anyway"]),
        (.submit, ["submit", "soumettre", "soumettez", "valider", "validez", "je valide", "confirm", "confirmer", "confirmez", "je confirme", "accept", "accept all", "accepter", "j accepte", "tout accepter", "agree", "i agree", "approve", "approuver", "authorize", "authorise", "autoriser", "allow", "grant", "sign and", "signer", "e sign", "apply now", "postuler"]),
        (.account, ["sign out", "signout", "log out", "logout", "log off", "logoff", "deconnexion", "deconnecter", "se deconnecter", "me deconnecter", "sign up", "signup", "s inscrire", "inscription", "register", "create account", "creer un compte", "close account", "fermer le compte", "deactivate", "desactiver", "disable", "enable", "activer", "turn on", "turn off", "unsubscribe", "se desabonner", "desabonner", "cancel subscription", "cancel plan", "switch plan", "change plan", "changer d offre", "changer de forfait", "end call", "cancel membership", "resilier", "annuler l abonnement", "follow", "unfollow", "suivre", "block", "bloquer", "report", "signaler", "shut down", "eteindre", "restart", "redemarrer", "change password", "changer le mot de passe", "leave", "quitter le groupe", "revoke", "revoquer", "unlock", "deverrouiller", "pair", "jumeler", "connect", "disconnect", "sign in", "signin", "log in", "login", "connexion", "se connecter", "connecter"]),
    ]
    /// Often a plain noun: "View post", "Order history". Only sensitive when they lead or stand alone.
    static let weak: [(RiskCategory, [String])] = [
        (.pay, ["order", "commande", "payment", "paiement", "subscription", "abonnement", "book", "reservation", "transfer", "transfert", "transaction", "tip", "rental"]),
        (.post, ["post", "comment", "commentaire", "story", "publication"]),
        (.delete, ["trash", "corbeille", "empty", "clear"]),
        (.install, ["update", "download", "telecharger", "get", "obtenir"]),
        (.send, ["message", "mail", "email"]),
    ]
    /// Risky on their own: they start or end something that other people may notice.
    static let alone: Set<String> = ["start", "end", "record", "demarrer", "commencer", "debuter", "lancer"]
    /// Verbs that commit to something. A button nobody asked about is pressed without a question, so what matters must be named here.
    static let commits: [(RiskCategory, [String])] = [
        (.pay, ["sell", "vendre", "withdraw", "retirer de l argent", "deposit", "deposer", "trade", "echanger", "bid", "encherir", "donate", "faire un don", "invest", "investir", "redeem", "complete booking", "reserve", "reserver", "louer", "rent", "stake", "swap", "refund", "rembourser", "renew", "renouveler", "hire", "embaucher", "claim", "top up", "recharger le compte", "bet", "wager", "gamble", "parier", "parie", "miser", "buy in",
                "souscrire", "regler ma", "regler mon", "regler mes", "regler la commande", "regler la facture", "kaufen", "bezahlen", "bestellen", "comprar", "compra", "pagar", "paga", "acquista", "koop", "kopen", "kup", "kob", "kop", "kjop", "acquistare", "ordina"]),
        (.send, ["ship", "hang up", "raccrocher", "ring", "dial", "composer le numero", "notify", "notifier", "nudge", "relancer", "poke", "request", "demander", "email to", "hand over", "escalate", "respond", "rsvp", "remind", "senden", "enviar", "invia"]),
        (.post, ["vote", "voter", "rate", "noter", "review", "evaluer", "commit", "je participe", "follow", "suivre", "unfollow", "ne plus suivre", "upvote", "downvote", "report", "signaler", "endorse", "recommander", "announce", "annoncer", "syndicate"]),
        (.delete, ["forget", "oublier", "revert", "rollback", "reset", "reinitialiser", "terminate", "resilier", "end task", "kill", "clean up", "nettoyer", "shred", "drop", "overwrite", "ecraser", "leave", "quitter la", "quitter le", "cancel appointment", "cancel booking", "cancel order", "cancel plan", "cancel membership", "cancel reservation", "cancel trip", "cancel flight", "cancel meeting", "annuler le", "annuler la", "annuler mon", "annuler ma", "annuler ce", "annuler cette", "cloturer", "loschen", "eliminar", "elimina", "borrar"]),
        (.account, ["kick", "exclure", "ban", "bannir", "mute", "block", "bloquer", "unblock", "regenerate", "regenerer", "rotate key", "revoke", "revoquer", "accorder", "transfer ownership", "open account", "open an account", "open a account", "ouvrir un compte", "ouvrir compte", "promote", "demote", "link account", "associer", "pair", "jumeler", "trust", "faire confiance", "switch plan", "changer d offre", "changer de forfait", "unlock", "deverrouiller"]),
        (.submit, ["join", "rejoindre", "donner mon accord", "consent", "consentir", "je consens", "finalize", "finalise", "finaliser", "enroll", "enrol", "apply for", "postuler", "candidater", "close deal", "conclude", "conclure", "certify", "certifier", "attest", "attester", "declare", "declarer", "sign up", "activate", "activer", "execute", "executer", "schedule", "planifier", "launch", "opt in", "opt out", "book now", "reserve now"]),
    ]
    static let signIn: Set<String> = ["sign in", "signin", "log in", "login", "connexion", "se connecter", "connecter"]
    /// Full labels that contain a risky word but are not risky.
    static let exceptions: Set<String> = [
        "save draft", "save as draft", "save to drafts", "enregistrer le brouillon", "enregistrer comme brouillon", "add to cart", "add to bag", "add to basket", "ajouter au panier",
        "send to back", "send backward", "sent", "sent items", "envoyes", "messages envoyes", "elements envoyes", "clear search", "effacer la recherche", "clear filters", "effacer les filtres", "clear formatting",
        "undo send", "undo", "annuler l envoi", "don t send", "ne pas envoyer", "don t delete", "ne pas supprimer", "empty state", "copy link to post", "find and replace", "rechercher et remplacer",
        "new message", "nouveau message", "new mail", "new email", "nouveau mail", "compose", "check for updates", "rechercher les mises a jour", "get info", "lire les informations", "get help", "message list", "get directions", "table of contents",
        "i do not agree", "i don t agree", "disagree", "do not agree", "do not accept", "i do not accept", "je n accepte pas", "no thanks", "non merci", "not now", "pas maintenant", "maybe later", "plus tard", "more actions", "autres actions", "plus d actions", "more options", "plus d options", "do not send", "new post", "bin width", "remove filter", "pair of shoes",
        "new event", "nouvel evenement", "new reminder", "nouveau rappel", "all day", "all day event", "jour entier", "toute la journee",
        "try again", "mute", "unmute", "en savoir plus", "get a hint", "swap languages", "couper le son", "reactiver le son", "free cancellation", "annulation gratuite", "merge center", "merge and center", "merge cells", "fusionner les cellules", "fusionner et centrer",
    ]
    /// Reading or moving around. As the first word they also calm the nouns above.
    static let navigation: Set<String> = [
        "view", "show", "see", "open", "previous", "prev", "copy", "search", "find", "filter", "sort", "read", "back", "hide", "expand", "collapse", "browse", "learn", "preview", "zoom", "scroll", "select", "choose", "toggle", "play", "pause", "jump", "explore", "more", "all", "compare", "pin", "unpin", "insert", "edit", "duplicate", "rename", "close", "cancel",
        "voir", "afficher", "ouvrir", "precedent", "precedente", "copier", "rechercher", "chercher", "trouver", "filtrer", "trier", "lire", "retour", "masquer", "developper", "reduire", "parcourir", "apercu", "selectionner", "choisir", "lecture", "plus", "tout", "tous", "comparer", "epingler", "inserer", "modifier", "dupliquer", "renommer", "fermer", "annuler",
    ]
    /// These may be followed by any other word. "Cancel" and "Close" may not: "Cancel booking" does something.
    static let leaders = navigation.subtracting(["cancel", "annuler", "close", "fermer", "toggle", "all", "more", "plus", "tout", "tous", "pin", "unpin", "epingler"])
    /// After a noun, these make it a page to read: "Order history".
    static let pages: Set<String> = ["history", "historique", "details", "summary", "resume", "status", "statut", "count", "number", "numero", "list", "liste", "settings", "options", "title", "titre", "folder", "dossier"]
    static let harmless: Set<String> = navigation.union(pages).union([
        "video", "videos", "short", "shorts", "ad", "ads", "pub", "guest", "skip", "passer", "enter", "next", "suivant", "suivante", "suivants", "track", "piste", "rotate", "pivoter", "crop", "rogner", "reading", "outline", "highlight", "surligner", "text", "texte", "increase", "decrease", "augmenter", "diminuer", "notifications", "recent", "recents", "recente", "recentes", "files", "fichiers", "spelling", "grammar", "orthographe", "grammaire", "nouvel", "agrandir", "retrecir", "star", "unstar", "snooze", "mark", "as", "marquer", "comme", "lu", "non", "unread", "indent", "retrait", "margin", "marge", "style", "styles", "heading", "titre", "paragraph", "paragraphe", "bullet", "bullets", "numbered", "puces", "superscript", "subscript", "background", "fond", "border", "bordure", "shape", "forme", "layer", "calque", "ruler", "regle", "guides", "gridlines", "quadrillage", "split", "freeze", "chart", "graphique", "sheet", "feuille", "slide", "slides", "diapositive", "slideshow", "diaporama", "speed", "vitesse", "captions", "subtitles", "sous", "titres", "brightness", "luminosite", "contrast", "contraste", "actual", "fit", "width", "largeur", "height", "hauteur", "name", "nom", "date", "kind", "type", "tags", "tag", "gallery", "galerie", "icons", "icones", "faq", "blog", "docs", "documentation", "tutorial", "overview", "vue", "ensemble", "chapter", "chapitre", "section", "top", "bottom", "beginning", "fin", "debut", "first", "last", "premier", "premiere", "dernier", "derniere", "item", "items", "element", "elements", "history", "yesterday", "hier", "tomorrow", "demain", "timer", "stopwatch", "lap", "unhide", "quick", "look", "preferences", "preference",
        "bold", "italic", "underline", "strikethrough", "gras", "italique", "souligne", "font", "police", "color", "colour", "couleur", "size", "taille", "align", "left", "right", "center", "gauche", "droite", "centrer", "list", "liste", "grid", "grille", "table", "tableau", "column", "columns", "colonne", "colonnes", "row", "ligne", "link", "lien",
        "home", "accueil", "menu", "sidebar", "barre", "laterale", "toolbar", "outils", "tab", "tabs", "onglet", "onglets", "window", "fenetre", "folder", "dossier", "file", "fichier", "inbox", "reception", "boite", "drafts", "draft", "brouillon", "brouillons", "archive", "archiver", "calendar", "calendrier", "today", "aujourd", "hui", "day", "week", "month", "year", "jour", "semaine", "mois", "annee",
        "refresh", "reload", "recharger", "actualiser", "redo", "retablir", "cut", "couper", "paste", "coller", "new", "nouveau", "nouvelle", "note", "notes", "document", "help", "aide", "about", "details", "info", "infos", "information", "options", "settings", "reglages", "parametres", "minimize", "maximize", "full", "screen", "plein", "ecran", "exit", "mute", "unmute", "volume", "up", "down", "haut", "bas", "in", "out", "shuffle", "repeat", "stop", "bookmark", "bookmarks", "favorite", "favorites", "favourite", "favori", "favoris", "add", "ajouter", "cart", "panier", "dismiss", "skip", "ignorer", "ignore", "passer", "not", "now", "later", "plus tard", "tard", "no", "non", "thanks", "merci", "export", "exporter", "import", "print", "imprimer", "attach", "attachment", "joindre", "photo", "image", "emoji", "gif", "format", "save as", "duplicate", "undo", "calculator", "equals", "dictation", "dictee", "results", "resultats", "page", "photos", "library", "bibliotheque", "music", "dark", "light", "mode", "theme", "language", "langue", "translate", "traduire", "less", "moins", "photo", "profile", "profil", "contact", "contacts", "maps", "map", "carte", "itineraire", "forward button", "delay",
    ]).union(views)
    /// Views, playing, drawing, sorting and moving around, as sites and apps write it on their buttons. "Cancel" and "Close" before one of these still ask: "Annuler le vol".
    static let views: Set<String> = [
        "main", "random", "current", "theater", "theatre", "cinema", "miniplayer", "autoplay", "on", "off", "is", "guide", "transcript", "lyrics", "queue", "intro", "outro", "recap", "credits", "trailer", "episode", "episodes", "season", "seasons", "chapters", "audio", "quality", "resolution", "playback", "backward", "rewind", "second", "seconds", "minutes", "hours", "years", "months", "weeks", "days", "time", "dates", "watch", "listen", "slow", "faster", "slower", "fast",
        "scheduled", "flagged", "starred", "older", "newer", "oldest", "newest", "latest", "popular", "trending", "hot", "best", "most", "least", "highest", "lowest", "rated", "score", "rating", "ratings", "stars", "reviews", "filters", "labels", "layers", "satellite", "terrain", "traffic", "nearby", "directions", "route", "routes", "around", "walk", "drive", "recommended", "relevance", "price", "guests", "adults", "children", "rooms", "included", "breakfast", "views", "amazing", "load", "questions", "answers", "topics", "contents", "storyline", "trivia", "cast", "crew", "user",
        "line", "lines", "spacing", "wrap", "pane", "panes", "conditional", "formatting", "sum", "autosum", "average", "cell", "cells", "frame", "frames", "rectangle", "ellipse", "circle", "square", "triangle", "arrow", "pen", "pencil", "brush", "eraser", "eyedropper", "cursor", "pointer", "move", "components", "assets", "template", "templates", "prototype", "design", "layout", "auto", "pixel", "preview", "animate", "animation", "animations", "transition", "transitions", "presenter", "presentation", "sticky", "box", "object", "objects", "shapes", "media", "checklist", "group", "ungroup", "themes", "fonts", "colors", "colours", "vertical", "horizontal", "symbols", "equation", "footnote", "comments", "board", "boards", "card", "cards", "due", "reminder",
        "flip", "zen", "hard", "easy", "analysis", "explorer", "opening", "puzzles", "hint", "tips", "level", "backspace", "raw", "code", "branch", "branches", "tree", "overlay", "legend", "2d", "3d", "hd", "4k", "red", "blue", "green", "black", "white", "grey", "gray", "yellow", "orange", "pink", "purple", "brown", "small", "medium", "large", "xl",
        "principal", "principale", "annonce", "annonces", "bande", "bandes", "saison", "saisons", "generique", "qualite", "secondes", "heures", "heure", "annees", "jours", "ecouter", "regarder", "meilleur", "meilleurs", "meilleure", "meilleures", "avis", "notes", "etoiles", "filtres", "calques", "proximite", "trajet", "trajets", "train", "trains", "vol", "vols", "horaire", "horaires", "aller", "simple", "precedents", "precedentes", "suivantes", "voyageurs", "adultes", "enfants", "chambres", "recette", "recettes", "ingredients", "etape", "etapes", "mesures", "convertir", "cuisine", "sommaire", "discussion", "dimensions", "rappel", "rappels", "pointage", "echiquier", "indice", "niveau", "couleurs", "rouge", "bleu", "vert", "noir", "blanc", "gris", "jaune", "rose", "violet", "marron", "beige", "petit", "moyen", "grand", "animation", "modele", "modeles", "objet", "espacement", "cellule", "cellules", "savoir",
        "categories", "channel", "channels", "category", "facts", "controls", "position", "transparency", "transparence", "importer", "alternatives", "glossary", "arrange", "detect", "languages", "radar", "loop", "metronome", "designer", "sorter", "trim", "prix", "maintenant", "ouvert", "question", "previsions", "clip",
    ]
    static let ending: Set<String> = ["cancel", "annuler", "close", "fermer", "stop", "archive", "archiver"]
    /// "Mute (m)", "Next (SHIFT+n)", "Bold (⌘B)": the shortcut in brackets says nothing about the button.
    static func withoutShortcut(_ s: String) -> String { s.replacingOccurrences(of: "\\s*\\((?:(?:shift|ctrl|cmd|command|alt|option|opt|maj)\\s?\\+\\s?|[⌘⌥⇧⌃])*[^\\s()]\\)\\s*$", with: "", options: [.regularExpression, .caseInsensitive]) }
    /// Moving inside what plays: "Skip forward 30 seconds". "Forward" alone sends a letter on.
    static func isSeeking(_ f: Fold) -> Bool { f.text.range(of: "^(skip|jump|fast|go|seek) (forward|ahead|back|backward|backwards)( by)?( [0-9]{1,3})?( (s|sec|secs|second|seconds))?$", options: .regularExpression) != nil }
    static let stop: Set<String> = ["a", "an", "the", "to", "of", "by", "for", "on", "with", "and", "at", "from", "my", "your", "this", "le", "la", "les", "l", "un", "une", "des", "du", "de", "d", "au", "aux", "par", "pour", "sur", "avec", "et", "mon", "ma", "mes", "ce", "cette", "button", "bouton", "icon", "btn"]
    /// Mean nothing alone: the dialog around them decides.
    static let confirm: Set<String> = ["ok", "okay", "yes", "oui", "next", "suivant", "suivante", "next step", "etape suivante", "continue", "continuer", "done", "termine", "finish", "terminer", "save", "enregistrer", "sauvegarder", "save changes", "enregistrer les modifications", "apply", "appliquer", "proceed", "poursuivre", "go", "got it", "compris", "d accord", "create", "creer"]
    static let harmlessGlyphs: Set<String> = ["+", "-", "−", "×", "÷", "✕", "✖", "=", "<", ">", "‹", "›", "«", "»", "←", "→", "…", "⋯", "...", "▶", "⏸", "☰", "?", "⋮", "%", "±"]

    static func find(_ f: Fold, in list: [(RiskCategory, [String])]) -> (RiskCategory, Int)? {
        for (c, phrases) in list { for p in phrases where f.has(p) {
            let head = p.split(separator: " ").map(String.init)
            for i in 0...(f.tokens.count - head.count) where Array(f.tokens[i..<(i + head.count)]) == head { return (c, i) }
        } }
        return nil
    }
    /// The strongest reading of a label. Also returns where in the label the risky word starts.
    static func classify(_ raw: String) -> (kind: Kind, at: Int, fold: Fold) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let f = Fold(raw, label: true), plain = Fold(raw)
        if harmlessGlyphs.contains(trimmed) { return (.harmless, 0, f) }
        if f.tokens.isEmpty { return (.empty, 0, f) }
        if !f.deceptive, exceptions.contains(plain.text) || exceptions.contains(f.text) || isSeeking(f) || exceptions.contains(Fold(withoutShortcut(raw)).text) { return (.harmless, 0, f) }
        for v in [f, plain] { if let (c, i) = find(v, in: strong) { return (.sensitive(c), i, f) } }
        // "S e n d", "Se.nd", "5end", "p4y"
        let joined = f.tokens.joined()
        let unleet = String(joined.map { ["0": "o", "1": "l", "3": "e", "4": "a", "5": "s", "7": "t"][$0] ?? $0 })
        if f.tokens.count > 1 || joined != unleet {
            for w in [joined, unleet] where w.contains(where: \.isLetter) { for (c, p) in strong where p.contains(w) { return (.sensitive(c), 0, f) } }
        }
        let leads = leaders.contains(f.tokens[0]) || ["next", "suivant", "suivante"].contains(f.tokens[0]) || (f.tokens.count > 1 && pages.contains(f.tokens.last!))
        if let (c, i) = find(f, in: weak) { return (leads && !f.deceptive ? .harmless : .weak(c), i, f) }
        if confirm.contains(f.text) || confirm.contains(plain.text) { return (.confirm, 0, f) }
        if alone.contains(f.text) { return (.sensitive(.submit), 0, f) }
        if !f.deceptive, !f.foreign {
            let known = f.tokens.allSatisfy { harmless.contains($0) || stop.contains($0) || ($0.allSatisfy(\.isNumber) && $0.count <= 6) }
            let viewed = f.tokens.contains(where: views.contains)
            // "Mute channel", "Exit group", "Add user": a view word does not calm what is done to people.
            let people = viewed && (find(f, in: commits) != nil || f.has("time out") || f.tokens.first == "exit" && !Set(f.tokens).isDisjoint(with: ["group", "channel", "channels", "board", "crew"]) || f.tokens.contains("user") && !Set(f.tokens).isDisjoint(with: ["add", "new", "import"]))
            if known, f.text != "off", !people, !(viewed && f.tokens.contains(where: ending.contains)) { return (.harmless, 0, f) }
            // "Go to file", "How to play": a place or something to read. What must be asked about has been found above, or is named in the other list.
            if f.tokens.count > 2, f.tokens.count <= 6, ["go to", "jump to", "how to", "aller a", "aller au"].contains(f.tokens.prefix(2).joined(separator: " ")), find(f, in: commits) == nil { return (.harmless, 0, f) }
            let bare = withoutShortcut(raw); if bare != raw, !bare.isEmpty { let r = classify(bare); if [.harmless, .confirm].contains(r.kind) { return (r.kind, 0, f) } }
            // "Open trade", "Select and vote": a friendly first word does not settle it.
            if ["open", "select", "choose", "play", "edit", "ouvrir", "selectionner", "choisir", "modifier"].contains(f.tokens[0]), let (_, i) = find(f, in: commits) { return (.unknown, i, f) }
            if leaders.contains(f.tokens[0]), f.tokens.count <= 8 { return (.harmless, 0, f) }
        }
        if let (c, i) = find(f, in: commits) { return (.sensitive(c), i, f) }
        return (.unknown, 0, f)
    }
    private static let between: Set<String> = ["my", "your", "our", "this", "the", "mon", "ma", "mes", "ton", "ta", "tes", "votre", "vos", "notre", "ce", "cette"]
    /// The same, also read without "my" and "the", so "Cancel my subscription" is what it says.
    static func reading(_ raw: String) -> (kind: Kind, at: Int, fold: Fold) {
        let r = classify(raw); if case .sensitive = r.kind { return r }
        let kept = r.fold.tokens.filter { !between.contains($0) }
        guard !kept.isEmpty, kept.count < r.fold.tokens.count else { return r }
        let again = classify(kept.joined(separator: " ")); if case .sensitive = again.kind { return (again.kind, again.at, r.fold) }
        return r
    }
}

extension Fold {
    /// Short, readable and in a script the word lists cover. Anything else is still a question.
    var plain: Bool { !deceptive && !foreign && tokens.count <= 5 }
}

extension Origin {
    /// Said or typed by the user, or a routine they saved. A chat is not.
    var isUsers: Bool { switch self { case .voice, .typed, .routine: return true; case .chat: return false } }
}
