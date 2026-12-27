import Foundation
import GlideKit

/// What this Mac lets Skyglide do right now. Read when it is asked, never remembered.
public struct Powers: Sendable, Equatable {
    /// `control` reads and uses the windows of other apps, `pictures` sees drawings and images in them.
    public var control: Bool, pictures: Bool
    public init(control: Bool, pictures: Bool) { self.control = control; self.pictures = pictures }
}

/// "Do you have full access? Do whatever you want", "tu sais faire quoi ?": a short, true answer from the permissions as they are, and three things to say next.
public final class AbilitySkill: LocalSkill {
    private let powers: @Sendable () -> Powers
    public init(_ p: @escaping @Sendable () -> Powers) { powers = p }
    public func answer(_ r: Request) async -> LocalAnswer? {
        if case .chat = r.origin { return nil }
        guard let l = Self.asked(r.text) else { return nil }
        return Self.answer(powers(), l)
    }

    static func answer(_ p: Powers, _ l: Language) -> LocalAnswer {
        func say(_ en: String, _ fr: String) -> String { l == .fr ? fr : en }
        let can: String, tries: [String]
        if p.control {
            let eyes = p.pictures ? say("I can read the windows on your screen, click, type, and open apps, files and websites.", "Je peux lire les fenêtres à l’écran, cliquer, écrire, et ouvrir des apps, des fichiers et des sites.")
                : say("I can read the text in your windows, click, type, and open apps, files and websites. I cannot see pictures: macOS has not allowed Screen Recording.", "Je peux lire le texte des fenêtres, cliquer, écrire, et ouvrir des apps, des fichiers et des sites. Je ne vois pas les images\u{00A0}: macOS n’a pas autorisé l’enregistrement de l’écran.")
            can = eyes + " " + say("I ask before paying or deleting for good, and I stay out of banks and saved passwords.", "Je vous demande avant de payer ou de supprimer pour de bon, et je ne touche ni aux banques ni aux mots de passe.")
            tries = l == .fr ? ["ouvre mon historique", "trouve une recette de pâtes et mets les ingrédients dans Notes", "range mes téléchargements"] : ["open my browsing history", "find a pasta recipe and save the ingredients in Notes", "tidy my Downloads"]
        } else {
            can = say("Not yet. I can open apps and websites and answer questions, but macOS has not given me access to other windows, so I cannot read, click or type there. In Settings, under General, press Check next to Permissions. Even then I ask before paying or deleting for good.",
                        "Pas encore. Je peux ouvrir des apps et des sites et répondre à vos questions, mais macOS ne m’a pas donné accès aux autres fenêtres\u{00A0}: je ne peux ni les lire, ni y cliquer, ni y écrire. Dans Réglages, sous Général, appuyez sur Vérifier à côté d’Autorisations. Même ensuite, je demande avant de payer ou de supprimer pour de bon.")
            tries = l == .fr ? ["ouvre YouTube", "quelle heure est-il à Tokyo", "mets un minuteur de dix minutes"] : ["open YouTube", "what time is it in Tokyo", "set a timer for ten minutes"]
        }
        let q = tries.map { l == .fr ? "«\u{202F}\($0)\u{202F}»" : "\u{201C}\($0)\u{201D}" }
        let offer = say("Try \(q[0]), \(q[1]) or \(q[2]).", "Essayez \(q[0]), \(q[1]) ou \(q[2]).")
        return LocalAnswer(can + " " + offer, ok: true)
    }

    // MARK: What was asked. Every sentence has to be about it, so "can you do my homework" and a second wish stay with the agent.
    static func asked(_ text: String) -> Language? {
        guard text.utf8.count < 200 else { return nil }
        let parts = text.split { ".?!;\n".contains($0) }.map(plain).filter { !$0.isEmpty }
        guard !parts.isEmpty, parts.count <= 4 else { return nil }
        var l: Language?
        for p in parts {
            if whole(en, p) { l = l ?? .en } else if whole(fr, p) { l = l ?? .fr } else if whole(free, p) { continue } else { return nil }
        }
        return l      // "do whatever you want" alone may answer a question that was asked just before
    }
    private static func plain(_ s: Substring) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX")).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") }
    private static func whole(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    private static func rx(_ all: [String]) -> NSRegularExpression { try! NSRegularExpression(pattern: "^(?:\(all.joined(separator: "|")))$") }

    private static let en: NSRegularExpression = {
        let lead = "(?:(?:so|hey|ok|okay|hi|hello|wait|and|skyglide|glide|tell me|by the way|just) )*", now = "(?: (?:right now|now|exactly|actually|really|for me|please|already|yet|too|then|here|at the moment|on here))*"
        let mac = "(?:my |this |the )?(?:whole |entire |full )?(?:mac(?:book)?|computer|laptop|machine|screen|desktop|system|windows?|apps|everything|all my apps|files)"
        // "Can you read my screen", "can you see the window for me" are things to do. Only what nobody would ask to be done is a question here.
        let whole = "(?!(?:this|the) window)\(mac.replacingOccurrences(of: "windows?", with: "windows"))", still = "(?: (?:right now|now|exactly|actually|really|already|yet|too|then|at the moment))*"
        return rx([
            "\(lead)(?:do|did) (?:you|u) (?:now |already |really |actually )?(?:have|got|get) (?:(?:full|total|complete|any|all|the) )*(?:access|control|permissions?|rights)(?: (?:to|on|of|over|in|for) \(mac))?(?: (?:and|or) \(mac))?\(now)",
            "\(lead)have (?:you|u) got (?:(?:full|total|complete) )?(?:access|control|permission)(?: (?:to|on|of|over) \(mac))?\(now)", "\(lead)what (?:do|can) (?:you|u) (?:have )?access(?: to)?(?: on \(mac))?\(now)", "\(lead)what (?:permissions|rights|access) do (?:you|u) have\(now)",
            "\(lead)(?:can|could) (?:you|u) (?:really |actually |even |fully )?(?:see|control|access|use) \(whole)(?: (?:and|or) (?:just |only )?(?:my |some |a few |certain |all |the )?(?:apps?|screen|files|windows|mac|computer))?\(still)",
            "\(lead)are (?:you|u) (?:able|allowed) to (?:see|read|control|access|use) \(mac)\(now)", "\(lead)(?:you|u) can (?:see|read|control|access|use) \(mac) right\(now)",
            "\(lead)what (?:can|could|do) (?:you|u) (?:all )?(?:do|help(?: me)? with)(?: (?:on|with|for) (?:me|\(mac)))?\(now)", "\(lead)what (?:things|kind of things|sort of things|else) (?:can|could) (?:you|u) do\(now)", "\(lead)what are (?:you|u) (?:able to do|capable of|good at)\(now)", "\(lead)how can (?:you|u) help(?: me)?\(now)", "\(lead)(?:show|tell) me what (?:you|u) can do\(now)",
        ])
    }()
    private static let fr: NSRegularExpression = {
        let debut = "(?:(?:alors|dis|dis moi|ok|salut|bonjour|et|au fait|hey|skyglide|glide|en fait|euh) )*", fin = "(?: (?:exactement|vraiment|maintenant|la|en ce moment|pour moi|deja|au juste|stp|s il te plait|s il vous plait|du coup|alors|toi|ici|actuellement))*"
        let mac = "(?:(?:tout |toutes |tous )?(?:mon|ma|mes|le|la|l|les|cet|ce) ?(?:mac(?:book)?|ordi(?:nateur)?|ecran|machine|bureau|portable|fenetres?|apps?|applications|fichiers|systeme|pc)|tout)"
        let tu = "(?:tu|vous)", as_ = "(?:as|avez)", inv = "(?:as tu|avez vous)", peux = "(?:peux|pouvez|sais|savez)", vinv = "(?:peux tu|pouvez vous|sais tu|savez vous)"
        let droit = "(?:(?:un |l |le |les |des |tous les |toutes les |tous |plein |acces )?(?:acces|droits?|autorisations?|permissions?|controle)(?: (?:complet|total|totale|complete|entier))?)", sur = "(?: (?:a|sur|au|de|aux|dans) \(mac))?"
        // « Peux-tu lire la fenêtre pour moi » se fait, et ne s’explique pas.
        let entier = mac.replacingOccurrences(of: "fenetres?", with: "fenetres"), encore = "(?: (?:exactement|vraiment|maintenant|la|en ce moment|deja|du coup|alors|toi|ici|actuellement))*"
        return rx([
            "\(debut)(?:est ce que |c est vrai que )?\(tu) \(as_) (?:bien |vraiment |deja )?\(droit)\(sur)\(fin)", "\(debut)\(inv) (?:bien |vraiment |deja )?\(droit)\(sur)\(fin)",
            "\(debut)(?:a )?quoi (?:est ce que )?\(tu) \(as_) acces\(sur)\(fin)", "\(debut)\(tu) \(as_) acces a quoi\(sur)\(fin)",
            "\(debut)(?:est ce que )?\(tu) \(peux) (?:vraiment )?(?:voir|controler|utiliser|acceder a) \(entier)\(encore)", "\(debut)\(vinv) (?:vraiment )?(?:voir|controler|utiliser|acceder a) \(entier)\(encore)", "\(debut)(?:est ce que )?\(tu) (?:vois|voyez) \(entier)\(encore)",
            "\(debut)qu est ce que \(tu) \(peux) faire(?: pour moi)?(?: (?:sur|avec) \(mac))?\(fin)", "\(debut)que (?:\(vinv)|\(peux) \(tu)) faire(?: pour moi)?(?: (?:sur|avec) \(mac))?\(fin)", "\(debut)\(tu) \(peux) (?:me )?faire quoi(?: (?:sur|avec) \(mac))?\(fin)", "\(debut)(?:a )?quoi (?:\(tu) \(peux)|\(vinv)) (?:faire|servir)(?: (?:sur|avec) \(mac))?\(fin)",
            "\(debut)(?:montre|dis|montrez|dites) moi ce que \(tu) \(peux) faire\(fin)", "\(debut)comment (?:\(vinv)|\(tu) \(peux)) m aider\(fin)", "\(debut)(?:\(tu) sers|\(tu) servez|sers tu) a quoi\(fin)", "\(debut)a quoi (?:\(tu) sers|sers tu|servez vous)\(fin)",
        ])
    }()
    private static let carteWords = ["(?:just |then |please |ok |so )*(?:(?:you can |go )?do (?:whatever|anything|what|what ever|all) (?:you|u) (?:want|like|need|can)|do anything|do your thing|go ahead|surprise me|feel free)(?: (?:to do|please|now|on my (?:mac|computer)))?"]
    private static let libreWords = ["(?:alors |ok |vas y |allez )*(?:(?:tu peux )?(?:fais|faites|faire) (?:tout )?(?:ce que|comme) (?:tu|vous) (?:veux|voulez|as envie)|vas y|allez y|fais toi plaisir)(?: (?:maintenant|stp|s il te plait|sur mon (?:mac|ordi)))?"]
    private static let free = rx(carteWords + libreWords + ["thanks", "thank you", "merci", "ok", "okay", "hello", "hi", "hey", "bonjour", "salut", "skyglide", "glide", "dis moi", "tell me"])
}
