import GlideKit

/// Every word of the Knowledge page. Claude is named as a place notes can come from and go to, never as if this were its own page.
enum KnowledgeCopy: CaseIterable {
    case title, notes, about, why, privateNow, add, drop, dropWhy, paste, claude, remove, sure, keep, stop, goOn, back
    case leftOutOne, leftOut, sensitive, sensitiveOpen, readOnceOne, readOnce, pastedOne, pasted, reading, starting, stopped, missing, failed, unreadOne, unread, note, count, pickTitle, pickButton
    case claudeTitle, claudeWhy, stepChats, stepChatsWhy, stepMemory, stepMemoryWhy, stepAdd, stepAddWhy, claudeNote
    case pasteTitle, pasteWhy, pasteName, pasteNameHint, pasteText, pasteSave
    case aboutWhy, name, email, phone, address, languages, work, people, preferences, other, peopleHint, preferencesHint, otherHint, languagesHint, workHint, addLine, delete, secret, order, long, disk

    func callAsFunction(_ l: Language) -> String { l == .en ? pair.en : pair.fr }
    var pair: (en: String, fr: String) { switch self {
        case .title: ("Knowledge", "Connaissances")
        case .notes: ("Notes", "Notes")
        case .about: ("About me", "Sur moi")
        case .why: ("Only what you add here. It stays on this Mac. When a request needs it, the few passages that fit are sent to Claude.", "Seulement ce que vous ajoutez ici. Tout reste sur ce Mac. Quand une demande en a besoin, les quelques passages utiles sont envoyés à Claude.")
        case .privateNow: ("Private mode is on. Nothing here is used or added until you turn it off.", "Le mode privé est activé. Rien ici n’est utilisé ni ajouté tant qu’il l’est.")
        case .add: ("Add a folder or file", "Ajouter des fichiers")
        case .drop: ("Drop a folder or a file here", "Déposez un dossier ou un fichier ici")
        case .dropWhy: ("Notes from Obsidian or Notion, text, PDF, Word, CSV, or your Claude export. Your files are only read.", "Notes d’Obsidian ou de Notion, texte, PDF, Word, CSV ou votre export Claude. Vos fichiers sont seulement lus.")
        case .paste: ("Paste text", "Coller du texte")
        case .claude: ("From your Claude", "Depuis votre Claude")
        case .remove: ("Remove", "Retirer")
        case .sure: ("Remove it?", "Le retirer\u{202F}?")
        case .keep: ("Keep", "Garder")
        case .stop: ("Stop", "Arrêter")
        case .goOn: ("Go on", "Reprendre")
        case .back: ("Back", "Retour")
        case .leftOutOne: ("1 line looks like a password, a card or an ID number and was left out.", "1 ligne ressemble à un mot de passe, une carte ou un numéro d’identité et n’a pas été lue.")
        case .leftOut: ("%@ lines look like passwords, cards or ID numbers and were left out.", "%@ lignes ressemblent à des mots de passe, des cartes ou des numéros et sont laissées de côté.")
        case .sensitive: ("Passwords belong in sensitive mode.", "Les mots de passe vont dans le mode sensible.")
        case .sensitiveOpen: ("Sensitive mode", "Mode sensible")
        case .readOnceOne: ("%@, read once", "%@, lue une fois")
        case .readOnce: ("%@, read once", "%@, lues une fois")
        case .pastedOne: ("%@, pasted", "%@, collée")
        case .pasted: ("%@, pasted", "%@, collées")
        case .reading: ("Reading %@", "Lecture %@")
        case .starting: ("Reading", "Lecture")
        case .stopped: ("Stopped, %@ so far", "Arrêté, %@ pour l’instant")
        case .missing: ("Not found right now. What was read is kept.", "Introuvable pour le moment. Ce qui a été lu est gardé.")
        case .failed: ("Could not be read.", "Impossible à lire.")
        case .unreadOne: ("1 file not read", "1 fichier non lu")
        case .unread: ("%@ files not read", "%@ fichiers non lus")
        case .note: ("1 note", "1 note")
        case .count: ("%@ notes", "%@ notes")
        case .pickTitle: ("Choose what to add. It is only read.", "Choisissez quoi ajouter. Ce sera seulement lu.")
        case .pickButton: ("Add", "Ajouter")
        case .claudeTitle: ("From your Claude", "Depuis votre Claude")
        case .claudeWhy: ("You download it yourself, then add the file. Skyglide never signs in for you.", "Vous le téléchargez vous-même, puis vous ajoutez le fichier. Skyglide ne se connecte jamais à votre place.")
        case .stepChats: ("Your chats", "Vos conversations")
        case .stepChatsWhy: ("On claude.ai open Settings, Privacy, then Export data. A link comes by email and works for 24 hours.", "Sur claude.ai, ouvrez les réglages, Confidentialité, puis exportez vos données. Un lien arrive par mail et marche 24 heures.")
        case .stepMemory: ("Your memory", "Votre mémoire")
        case .stepMemoryWhy: ("In Settings, Your Claude, choose Export next to Export memory. Or copy the text and paste it here.", "Dans les réglages, Votre Claude, choisissez Exporter à côté de l’export de la mémoire. Ou copiez le texte et collez-le ici.")
        case .stepAdd: ("Add the file", "Ajouter le fichier")
        case .stepAddWhy: ("The ZIP is fine as it is. If there are several, add each one.", "Le fichier ZIP convient tel quel. S’il y en a plusieurs, ajoutez-les tous.")
        case .claudeNote: ("Names of the menus can change. With a team account, the owner must allow exports.", "Les noms des menus peuvent changer. Avec un compte d’équipe, le propriétaire doit autoriser les exports.")
        case .pasteTitle: ("Paste text", "Coller du texte")
        case .pasteWhy: ("For example the memory you copied out of Claude.", "Par exemple la mémoire copiée depuis Claude.")
        case .pasteName: ("Name", "Nom")
        case .pasteNameHint: ("Memory from Claude", "Mémoire de Claude")
        case .pasteText: ("Text", "Texte")
        case .pasteSave: ("Add", "Ajouter")
        case .aboutWhy: ("For forms, letters and questions about you. What fits a request is sent to Claude with it.", "Pour les formulaires, les lettres et les questions sur vous. Ce qui sert à une demande est envoyé à Claude avec elle.")
        case .name: ("Name", "Nom")
        case .email: ("Email", "Mail")
        case .phone: ("Phone", "Téléphone")
        case .address: ("Address", "Adresse")
        case .languages: ("Languages", "Langues")
        case .work: ("School or work", "École ou travail")
        case .people: ("People", "Personnes")
        case .preferences: ("Preferences", "Préférences")
        case .other: ("Anything else", "Autre chose")
        case .peopleHint: ("For example: Lea is my sister", "Par exemple\u{202F}: Léa est ma sœur")
        case .preferencesHint: ("For example: I like short emails", "Par exemple\u{202F}: j’aime les mails courts")
        case .otherHint: ("For example: I am learning the cello", "Par exemple\u{202F}: j’apprends le violoncelle")
        case .languagesHint: ("For example: English, French", "Par exemple\u{202F}: français, anglais")
        case .workHint: ("What you do, and where", "Ce que vous faites, et où")
        case .addLine: ("Add", "Ajouter")
        case .delete: ("Delete", "Supprimer")
        case .secret: ("This looks like a password or a number to protect, so it is not kept here.", "Cela ressemble à un mot de passe ou à un numéro à protéger, donc ce n’est pas gardé ici.")
        case .order: ("Only facts about you go here, not rules for Skyglide.", "Ici, seulement des informations sur vous, pas des règles pour Skyglide.")
        case .long: ("One short sentence at a time works best.", "Une phrase courte à la fois, c’est l’idéal.")
        case .disk: ("It could not be saved. Please try again.", "Impossible d’enregistrer. Réessayez.")
    } }
    static func of(_ k: AboutKind) -> KnowledgeCopy { switch k { case .name: .name; case .email: .email; case .phone: .phone; case .address: .address; case .languages: .languages; case .work: .work; case .people: .people; case .preferences: .preferences; case .other: .other } }
    static func hint(_ k: AboutKind) -> KnowledgeCopy? { switch k { case .people: .peopleHint; case .preferences: .preferencesHint; case .other: .otherHint; case .languages: .languagesHint; case .work: .workHint; default: nil } }
    static func of(_ r: AboutRefusal, _ l: Language) -> String { switch r { case .secret: secret(l) + " " + sensitive(l); case .order: order(l); case .long: long(l); case .disk: disk(l); case .privateMode: privateNow(l) } }
}
