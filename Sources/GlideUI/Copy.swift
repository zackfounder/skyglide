import Foundation
import GlideKit

/// Every fixed sentence in the interface, in both languages. The tests walk all cases.
enum Copy: CaseIterable {
    // Pill
    case listening, thinking, acting, approval, done, help, typing, listeningEmpty, gettingReady, oneMoment, stop, stopAgain, undo, close, typeHere, typeSend, scrollHint
    // Menu
    case sheetFull, editUndo, editRedo, editCut, editCopy, editPaste, editAll
    case menuPage, menuType, menuBig, menuAnswer, menuUndo, menuStop, menuPrivate, menuWake, menuSettings, menuSetup, menuQuit
    // Setup
    case setupWindow, setupTitle, setupIntro, access, accessWhy, mic, micWhy, speech, speechWhy, screen, screenWhy, optional
    case allow, allowed, openSettings, turnedOff, notYet, tryTitle, trySay, tryLocked, tryHeard, tryType, tryPhrase, finish
    // Settings
    case settingsWindow, general, voice, apps, privacy, routines
    case brain, brainWhy, brainClaude, brainNone, language, languageWhy, look, lookSystem, lookLight, lookDark, openAtLogin, openAtLoginWhy, pointer, pointerWhy, permissions, permissionsWhy, check
    case spoken, spokenWhy, talkKey, talkKeyWhy, callName, callNameWhy, wake, wakeWhy, keyRightOption, keyRightCommand, keyFn
    case myVoice, myVoiceWhy, learn, learnAgain, speak, speakWhy
    case day, brief, briefWhy, briefNow, calendar, calendarWhy, mail, mailWhy
    case otherApps, ruleAllow, ruleAsk, ruleBlock, addApp, remove, alwaysBlocked, askNote
    case privateMode, privateWhy, cost, costWhy, log, logWhy, logEmpty, logFile, tasks, tasksWhy, tasksNone, tasksShow, tasksHide, forget, menuPages, menuForgetPages
    case routinesWhy, routineAdd, routineName, routineText, routineWhen, onRequest, everyDay, at, routineEmpty, runNow, edit, save, cancel, delete, on
    case routineNamePlaceholder, routineTextPlaceholder, routineStepsWhy, routineSure, keepIt

    var pair: (en: String, fr: String) {
        switch self {
        case .listening: ("Listening", "J’écoute")
        case .thinking: ("Thinking", "Je réfléchis")
        case .acting: ("Working", "En cours")
        case .approval: ("Needs your OK", "Votre accord")
        case .done: ("Done", "Terminé")
        case .help: ("Needs your help", "Besoin d’aide")
        case .typing: ("Type", "Écrire")
        case .listeningEmpty: ("Go ahead", "Allez-y")
        case .gettingReady: ("Getting ready", "Préparation")
        case .oneMoment: ("One moment", "Un instant")
        case .editUndo: ("Undo", "Annuler"); case .editRedo: ("Redo", "Rétablir"); case .editCut: ("Cut", "Couper"); case .editCopy: ("Copy", "Copier"); case .editPaste: ("Paste", "Coller"); case .editAll: ("Select All", "Tout sélectionner")
        case .stop: ("Stop", "Arrêter")
        case .stopAgain: ("Again", "Encore")
        case .undo: ("Undo", "Annuler")
        case .close: ("Close", "Fermer")
        case .typeHere: ("What should I do?", "Que dois-je faire\u{202F}?")
        case .typeSend: ("Press return to send", "Appuyez sur retour pour envoyer")
        case .scrollHint: ("Scroll to read it all", "Défilez pour tout lire")

        case .sheetFull: ("Open as a page", "Ouvrir en page")
        case .menuPage: ("Show the last page", "Revoir la dernière page")
        case .menuType: ("Type a request", "Écrire une demande")
        case .menuBig: ("Write a big task", "Écrire une grande tâche")
        case .menuAnswer: ("Answer Skyglide", "Répondre à Skyglide")
        case .menuUndo: ("Undo the last action", "Annuler la dernière action")
        case .menuStop: ("Stop", "Arrêter")
        case .menuPrivate: ("Private mode", "Mode privé")
        case .menuWake: ("Listen for “Hey Skyglide”", "Écouter «\u{202F}Hey Skyglide\u{202F}»")
        case .menuSettings: ("Settings", "Réglages")
        case .menuSetup: ("Check permissions", "Vérifier les autorisations")
        case .menuQuit: ("Quit Skyglide", "Quitter Skyglide")

        case .setupWindow: ("Set up Skyglide", "Configurer Skyglide")
        case .setupTitle: ("Let’s get Skyglide working", "Préparons Skyglide")
        case .setupIntro: ("Your Mac asks before an app can see, hear or click. You can take any of these back later in System Settings.",
                           "Votre Mac demande avant qu’une app puisse voir, écouter ou cliquer. Vous pouvez tout retirer plus tard dans Réglages Système.")
        case .access: ("Accessibility", "Accessibilité")
        case .accessWhy: ("So Skyglide can read the front window and press buttons for you.", "Pour lire la fenêtre active et appuyer sur les boutons à votre place.")
        case .mic: ("Microphone", "Micro")
        case .micWhy: ("So Skyglide can hear you while you hold the talk key. “Hey Skyglide” stays off until you turn it on.", "Pour vous entendre quand vous tenez la touche. «\u{202F}Hey Skyglide\u{202F}» reste éteint tant que vous ne l’activez pas.")
        case .speech: ("Speech", "Reconnaissance vocale")
        case .speechWhy: ("So your Mac can turn what you say into text.", "Pour que votre Mac transforme vos paroles en texte.")
        case .screen: ("Screen Recording", "Enregistrement de l’écran")
        case .screenWhy: ("So Skyglide can look at windows whose text is not enough. During a task, a picture can be sent to the AI model.", "Pour regarder une fenêtre sans texte utile. Pendant une tâche, son image peut être envoyée au modèle d’IA.")
        case .optional: ("Optional", "Facultatif")
        case .allow: ("Allow", "Autoriser")
        case .allowed: ("Allowed", "Autorisé")
        case .openSettings: ("Open Settings", "Ouvrir Réglages")
        case .turnedOff: ("Turned off", "Refusé")
        case .notYet: ("Not yet", "Pas encore")
        case .tryTitle: ("Try one thing", "Faites un essai")
        case .trySay: ("Hold %@ and say “Open Notes”.", "Tenez %@ et dites «\u{202F}Ouvre Notes\u{202F}».")
        case .tryLocked: ("This opens once the first three are allowed.", "Disponible quand les trois premières sont autorisées.")
        case .tryHeard: ("That worked. Skyglide lives in the menu bar now.", "Ça marche. Skyglide est maintenant dans la barre des menus.")
        case .tryType: ("Try without speaking", "Essayer sans parler")
        case .tryPhrase: ("Open Notes", "Ouvre Notes")
        case .finish: ("Start using Skyglide", "Commencer")

        case .settingsWindow: ("Skyglide settings", "Réglages de Skyglide")
        case .general: ("General", "Général")
        case .voice: ("Voice", "Voix")
        case .apps: ("Apps", "Apps")
        case .privacy: ("Privacy", "Confidentialité")
        case .routines: ("Routines", "Routines")
        case .language: ("Language", "Langue")
        case .languageWhy: ("For menus, messages and this window.", "Pour les menus, les messages et cette fenêtre.")
        case .look: ("Appearance", "Apparence")
        case .lookSystem: ("Same as Mac", "Comme le Mac")
        case .lookLight: ("Light", "Clair")
        case .lookDark: ("Dark", "Sombre")
        case .openAtLogin: ("Open when you log in", "Ouvrir à la connexion")
        case .brain: ("Thinks with", "Réfléchit avec")
        case .brainWhy: ("Claude does the most. An open model from Ollama stays on this Mac, but is slower and makes more mistakes.", "Claude sait faire le plus. Un modèle ouvert d’Ollama reste sur ce Mac, mais il est plus lent et se trompe plus souvent.")
        case .brainClaude: ("Claude", "Claude")
        case .brainNone: ("Open Ollama to see your open models", "Ouvrez Ollama pour voir vos modèles ouverts")
        case .openAtLoginWhy: ("Skyglide waits in the menu bar.", "Skyglide attend dans la barre des menus.")
        case .pointer: ("Show where Skyglide clicks", "Montrer où Skyglide clique")
        case .pointerWhy: ("A thin line goes to the button first. Your own pointer moves only to drag, point at something or click in a picture, and then goes back.", "Un trait fin va d’abord au bouton. Votre pointeur ne bouge que pour glisser, survoler ou cliquer dans une image, puis il revient.")
        case .permissions: ("Permissions", "Autorisations")
        case .permissionsWhy: ("What your Mac lets Skyglide see and hear.", "Ce que votre Mac laisse Skyglide voir et entendre.")
        case .check: ("Check", "Vérifier")
        case .spoken: ("Spoken language", "Langue parlée")
        case .spokenWhy: ("Skyglide listens for one language at a time.", "Skyglide écoute une langue à la fois.")
        case .talkKey: ("Talk key", "Touche pour parler")
        case .talkKeyWhy: ("Tap it and talk, or hold it while you speak.", "Touchez-la et parlez, ou tenez-la en parlant.")
        case .myVoice: ("Only my voice", "Ma voix seulement")
        case .myVoiceWhy: ("Its name ignores voices it has not learned. When it is sure of yours, it asks less about files, settings and forms you name. A convenience, not a lock.", "Son nom ignore les voix qu’il n’a pas apprises. Quand il est sûr de la vôtre, il demande moins pour les fichiers, réglages et formulaires que vous nommez. Un confort, pas un verrou.")
        case .learn: ("Learn my voice", "Apprendre ma voix")
        case .learnAgain: ("Learn again", "Réapprendre")
        case .speak: ("Read answers aloud", "Lire les réponses à voix haute")
        case .speakWhy: ("With a voice of this Mac. Off unless you want it.", "Avec une voix de ce Mac. Désactivé si vous n’en voulez pas.")
        case .day: ("My day", "Ma journée")
        case .brief: ("Morning brief", "Brief du matin")
        case .briefWhy: ("One quiet line each day, with the full page a click away.", "Une ligne discrète chaque jour, la page complète à un clic.")
        case .briefNow: ("Show it now", "L’afficher maintenant")
        case .calendar: ("Calendar", "Calendrier")
        case .calendarWhy: ("Reads the calendars of this Mac and adds what you ask for. macOS asks you once.", "Lit les calendriers de ce Mac et ajoute ce que vous demandez. macOS vous le demande une fois.")
        case .mail: ("Unread mail count", "Nombre de mails non lus")
        case .mailWhy: ("Only the number, from Apple Mail. Never who wrote or what.", "Seulement le nombre, depuis Mail. Jamais qui a écrit ni quoi.")
        case .callName: ("Its name", "Son nom")
        case .callNameWhy: ("What you call it when you talk to it. The name alone works too, without “Hey”: “Glide, open Notes”.", "Le nom que vous lui donnez à l’oral. Le nom seul suffit aussi, sans « Hey » : « Glide, ouvre Notes ».")
        case .wake: ("Listen for “Hey %@”", "Écouter «\u{202F}Hey %@\u{202F}»")
        case .wakeWhy: ("The microphone stays on, the sound stays on this Mac, and macOS shows its orange dot. Paused in private mode and during calls.",
                        "Le micro reste allumé, le son reste sur ce Mac, et macOS affiche son point orange. En pause en mode privé et pendant les appels.")
        case .keyRightOption: ("Right Option", "Option droite")
        case .keyRightCommand: ("Right Command", "Commande droite")
        case .keyFn: ("Globe", "Globe")
        case .askNote: ("Skyglide does what you ask straight away: asking is the yes. Paying is always checked with you, and so is anything risky you did not ask for. Your chats also ask before using a new app.", "Skyglide fait ce que vous demandez sans attendre\u{202F}: le demander, c’est dire oui. Payer est toujours vérifié avec vous, comme tout ce qui est risqué et que vous n’avez pas demandé. Vos chats demandent aussi avant une nouvelle app.")
        case .otherApps: ("Every other app", "Toutes les autres apps")
        case .ruleAllow: ("Allow", "Autoriser")
        case .ruleAsk: ("Ask", "Demander")
        case .ruleBlock: ("Block", "Bloquer")
        case .addApp: ("Add an app", "Ajouter une app")
        case .remove: ("Remove", "Retirer")
        case .alwaysBlocked: ("Always blocked", "Toujours bloquée")
        case .privateMode: ("Private mode", "Mode privé")
        case .privateWhy: ("Your voice becomes text on this Mac only. Nothing is sent before you let go of the key; otherwise your first words and the front window’s text go to Claude while you talk. Your request and text from your screen still go to Claude.",
                           "Votre voix devient du texte sur ce Mac seulement. Rien n’est envoyé avant que vous relâchiez la touche\u{202F}; sinon, vos premiers mots et le texte de la fenêtre active vont à Claude pendant que vous parlez. Votre demande et le texte de l’écran sont toujours envoyés à Claude.")
        case .cost: ("Spent today", "Dépensé aujourd’hui")
        case .costWhy: ("An estimate. Your plan covers it. There is no daily limit.", "Une estimation. Votre abonnement la couvre. Il n’y a pas de limite par jour.")
        case .log: ("What Skyglide did", "Ce que Skyglide a fait")
        case .tasks: ("Today’s tasks", "Tâches du jour")
        case .tasksWhy: ("The last 10, so “do the same for London” works. Gone at midnight and when Skyglide closes.", "Les 10 dernières, pour comprendre «\u{202F}fais pareil pour Londres\u{202F}». Effacées à minuit et à la fermeture.")
        case .tasksNone: ("None right now. Private and sensitive mode keep none.", "Aucune pour l’instant. Les modes privé et sensible n’en gardent aucune.")
        case .tasksShow: ("Show", "Afficher")
        case .tasksHide: ("Hide", "Masquer")
        case .forget: ("Forget", "Oublier")
        case .menuPages: ("Earlier pages", "Pages précédentes")
        case .menuForgetPages: ("Forget all", "Tout oublier")
        case .logWhy: ("Kept on this Mac only.", "Gardé sur ce Mac seulement.")
        case .logEmpty: ("Nothing yet today.", "Rien pour l’instant.")
        case .logFile: ("Show the file", "Voir le fichier")
        case .routinesWhy: ("Things you ask for often. Say the name, or pick a time.", "Ce que vous demandez souvent. Dites le nom, ou choisissez une heure.")
        case .routineAdd: ("Add a routine", "Ajouter une routine")
        case .routineName: ("Name", "Nom")
        case .routineText: ("What to do", "Que faire")
        case .routineWhen: ("When", "Quand")
        case .onRequest: ("When I ask", "Sur demande")
        case .everyDay: ("Every day", "Chaque jour")
        case .at: ("at", "à")
        case .routineEmpty: ("No routines yet.", "Aucune routine pour l’instant.")
        case .runNow: ("Run now", "Lancer")
        case .edit: ("Edit", "Modifier")
        case .save: ("Save", "Enregistrer")
        case .cancel: ("Cancel", "Annuler")
        case .delete: ("Delete", "Supprimer")
        case .on: ("On", "Activée")
        case .routineStepsWhy: ("Repeats the steps of the first time. With other words, they are worked out anew.", "Répète les étapes de la première fois. Avec d’autres mots, elles sont trouvées à nouveau.")
        case .routineSure: ("Delete this routine for good?", "Supprimer définitivement cette routine\u{202F}?")
        case .keepIt: ("Keep it", "Garder")
        case .routineNamePlaceholder: ("Morning mail", "Courrier du matin")
        case .routineTextPlaceholder: ("Open Mail and read me the subjects from today", "Ouvre Mail et lis-moi les objets du jour")
        }
    }
    func callAsFunction(_ l: Language) -> String { l == .en ? pair.en : pair.fr }
}

enum Say {
    static func step(_ n: Int, of total: Int?, _ l: Language) -> String {
        guard let total, total >= n else { return l == .en ? "Step \(n)" : "Étape \(n)" }
        return l == .en ? "\(n) of \(total)" : "\(n) sur \(total)"
    }
    /// Costs are tiny, so below a cent we say so instead of showing zero.
    static func euros(_ eur: Double, _ l: Language) -> String {
        if eur > 0, eur < 0.01 { return l == .en ? "Less than €0.01" : "Moins de 0,01\u{00A0}€" }
        let n = eur.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: l == .en ? "en_US" : "fr_FR")))
        return l == .en ? "€\(n)" : "\(n)\u{00A0}€"
    }
    /// Claude's prices are in dollars, and so is the bill of someone who pays with their own key.
    static func cost(_ usd: Double, _ l: Language, own: Bool = Edition.current.isPublic) -> String {
        guard own else { return euros(usd, l) }
        if usd > 0, usd < 0.01 { return l == .en ? "Less than $0.01" : "Moins de 0,01\u{00A0}$" }
        let n = usd.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: l == .en ? "en_US" : "fr_FR")))
        return l == .en ? "$\(n)" : "\(n)\u{00A0}$"
    }
    static func time(_ minutes: Int, _ l: Language) -> String {
        l == .en ? String(format: "%d:%02d %@", (minutes / 60 + 11) % 12 + 1, minutes % 60, minutes < 720 ? "AM" : "PM") : String(format: "%d:%02d", minutes / 60, minutes % 60)
    }
}

/// Characters that can hide or reorder text are shown by name, so an approval row can never read differently from what will be sent.
func revealed(_ s: String) -> String {
    let hidden: Set<UInt32> = [0x00AD, 0x061C, 0x200B, 0x200E, 0x200F, 0x2060, 0xFEFF]
    guard s.unicodeScalars.contains(where: { hidden.contains($0.value) || (0x202A...0x202E).contains($0.value) || (0x2066...0x2069).contains($0.value) }) else { return s }
    return s.unicodeScalars.map { u in
        hidden.contains(u.value) || (0x202A...0x202E).contains(u.value) || (0x2066...0x2069).contains(u.value) ? String(format: "[U+%04X]", u.value) : String(u)
    }.joined()
}
