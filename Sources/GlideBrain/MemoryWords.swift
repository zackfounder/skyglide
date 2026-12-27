import Foundation
import GlideKit

/// What the user wants done with the memory. Anything that is not certain is no command at all.
enum MemoryCommand: Equatable {
    case remember(String), forgetLast, forgetEverything, list
    /// `sure`: said as "forget that my ...", which cannot mean anything else.
    case forget(String, sure: Bool)
    case recall(String)

    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static func first(_ r: NSRegularExpression, _ s: String) -> NSTextCheckingResult? { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) }
    private static func has(_ r: NSRegularExpression, _ s: String) -> Bool { first(r, s) != nil }

    /// Same length as `tidy`, so a place found in one is the same place in the other.
    static func fold(_ s: String) -> String {
        let f = s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).lowercased()
        return String(f.map { $0 == "-" ? " " : $0 })
    }
    static func tidy(_ s: String) -> String {
        let seen = String(String.UnicodeScalarView(s.unicodeScalars.filter { c in switch c.properties.generalCategory { case .format, .surrogate, .unassigned, .privateUse: false; case .control: c == "\n" || c == "\t"; default: true } }))
        return seen.precomposedStringWithCompatibilityMapping.replacingOccurrences(of: "\u{2019}", with: "'")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " .!,;"))
    }

    // MARK: How it is said. All of these are read on folded text: lower case, no accents, no hyphens.
    private static let polite = rx("^(?:(?:please|hey|ok|okay|so|and|also|now|well|alors|et|bon|stp|s'il (?:te|vous) plait),? )*(?:(can|could|will|would) you (?:please )?|(peux tu|tu peux|pouvez vous|est ce que tu peux|pourrais tu) )?")
    private static let trailing = rx(",? (?:please|thanks|thank you|ok|stp|s'il (?:te|vous) plait|merci)$")
    private static let openEN = rx("^(?:(?:always )?remember|keep in mind|don't forget|do not forget|never forget|memori[sz]e)(?: the fact)?,?( that)? ")
    private static let openFR = rx("^(?:retiens|retenez|retenir|souviens toi|te souvenir|souvenez vous|rappelle toi|rappelez vous|n'oublie pas|n'oubliez pas|garde en (?:tete|memoire)|memorise[rz]?)(?: bien)?(?: le fait)? (?:que |qu')")
    /// The first words are enough to keep a sentence that is still being spoken from leaving this Mac.
    private static let opening = rx("^(?:always )?(?:remember|keep in mind|don't forget|do not forget|never forget|memori[sz]e|retiens|retenez|retenir|souviens toi|te souvenir|souvenez vous|rappelle toi|rappelez vous|n'oublie pas|n'oubliez pas|garde en|memorise|forget|oublie)")

    private static let verbEN = rx("\\b(?:is|are|isn't|aren't|was|were|has|have|likes?|loves?|hates?|prefers?|lives?|works?|wants?|needs?|speaks?|eats?|drinks?|plays?|opens?|closes?|starts?|ends?|goes|takes?|drives?|uses?|wears?|can't|can|don't|doesn't|never|always)\\b|\\b(?:i'm|he's|she's|we're|they're|i've)\\b")
    private static let verbFR = rx("\\b(?:est|sont|etait|a|ai|ont|avons|n'est|n'a|n'aime|aime\\w*|adore\\w*|deteste\\w*|prefere\\w*|habite\\w*|travaille\\w*|veut|parle\\w*|mange\\w*|boi[ts]|joue\\w*|ouvre\\w*|ferme\\w*|commence\\w*|finit|va|vais|prends?|condui[ts]|utilise\\w*|appelle\\w*|fait|fais|porte\\w*|suis|sommes)\\b|c'est")
    private static let me = rx("^(?:(?:i|we|je|nous|on) \\S+ \\S+|(?:i'm|i've|we're|we've|j')\\S* ?\\S+)")
    private static let mine = rx("^(?:i|i'm|i've|we|we're|my|our)\\b")
    /// Something on the screen, a day that will soon be over, or a thing to do: not a fact about the user.
    private static let pointing = rx("\\b(?:this|these|here|ceci|ici|cette page|cet? (?:site|fichier|mot|message|mail|onglet))\\b|^(?:it|that|ca|cela|c'est) ")
    private static let soon = rx("\\b(?:today|tonight|tomorrow|yesterday|in (?:\\d+|an?|one|two|five|ten) (?:minutes?|hours?|days?)|next (?:week|month|monday|tuesday|wednesday|thursday|friday|saturday|sunday)|aujourd'hui|ce soir|ce matin|cet apres midi|demain|hier|dans (?:\\d+|une?|deux|cinq|dix) (?:minutes?|heures?|jours?)|la semaine prochaine|le mois prochain)\\b")
    private static let duty = rx("^(?:i|we)(?:'ve| have)? (?:need|have|must|should|ought|got|gotta|want) (?:to )?(?:\\w+)$|^(?:i|we)(?:'ve| have)? (?:need to|have to|must|should|ought to|got to|gotta)\\b|^(?:i'm|we're|i am|we are) going to\\b|^(?:je dois|nous devons|on doit|il faut|je vais|j'ai besoin de)\\b")
    private static let second = rx("\\b(?:and then|then|puis|et ensuite|et apres)\\b|(?:[,;.] ?|\\band |\\bet |\\balso |\\baussi )(?:please |also |now )?(?:open|launch|send|write|search|look up|find|show|book|call|email|text|add|create|make|delete|close|buy|order|turn|set|tell|give|ouvre|lance|envoie|ecris|cherche|trouve|montre|reserve|appelle|ajoute|cree|supprime|ferme|achete|commande|mets|dis|donne|recommend|suggest|recommande|propose|conseille)\\b|\\b(?:and|et) (?:please )?(?:play|joue)(?:z)? (?:some|my|me|it|something|music|de la musique|the (?:next|last|song|music|radio)|la (?:suivante|radio|musique)|ma|mon|moi)\\b")

    /// Said without "remember", and still plainly about oneself.
    private static let plainEN = rx("^(?:i (?:really |much |always )?prefer |i(?:'m| am) (?:allergic to |(?:a )?vegetarian\\b|(?:a )?vegan\\b|left handed\\b|colou?r ?blind\\b|(?:lactose|gluten) intolerant\\b|a?coeliac\\b|celiac\\b)|i live in |my (?:first |last |full )?name is |my (?:birthday|favou?rite \\w+(?: \\w+)?) is )")
    private static let plainFR = rx("^(?:je prefere |je m'appelle |je suis (?:allergique |vegetarien|vegan\\b|vegetalien|gauch|daltonien|intolerant|coeliaque)|j'habite (?:a|en|au|aux|dans|pres) |(?:mon|ma|mes) (?:prenom|nom|nom de famille|anniversaire|\\w+ prefere\\w*) (?:est|c'est|sont) )")
    private static let vague = rx("\\b(?:it|that|one|ones|the|them|you|if|ca|cela|celui|celle|ceux|celles|si|que|qu'\\w+|first|second|last|other|premiere?|deuxieme|dernier|derniere|autre|rather|plutot|english|french|anglais|francais|dark mode|light mode|mode sombre|mode clair|volume|brightness|luminosite|louder|quieter|bigger|smaller|sound|font|police)\\b|\\bnot to$")

    /// Said without "remember", a fact that goes on with a question, a wish or a reason is a request.
    private static let goesOn = rx("\\b(?:what|what's|which|where|when|how|why|who|so|but|because|any|is there|are there|play|pick|choose|change|recommend|suggest|quel(?:le)?s?|comment|combien|pourquoi|quand|donc|alors|mais|est ce|y a t|joue|choisis|recommande|propose|conseille)\\b")

    // MARK: Forgetting and asking
    private static let allEN = rx("^forget (?:absolutely )?everything$|^(?:forget|erase|delete|clear|wipe) (?:everything|all|anything) (?:that )?(?:you(?:'ve| have)? (?:know|remember|remembered|learned|saved|kept|stored)(?: about me)?|about me|i(?:'ve| have)? (?:ever )?told you(?: about me)?)$|^(?:forget|delete|erase|clear|wipe|empty|reset) (?:all )?(?:of )?your (?:whole |entire )?memor(?:y|ies)(?: (?:of|about) me)?$")
    private static let allFR = rx("^oublie[rz]? (?:absolument )?tout$|^(?:oublie|efface|supprime)[rz]? tout (?:ce que (?:tu sais|vous savez|tu as retenu|vous avez retenu|tu as appris|je t'ai dit|je vous ai dit)(?: (?:de|sur) moi)?|(?:de|sur|a propos de) moi)$|^(?:efface|vide|supprime|reinitialise)[rz]? (?:toute )?(?:ta|votre) memoire$")
    private static let last = rx("^(?:forget|don't remember|do not remember) (?:that|this|what i (?:just )?(?:said|told you))$|^(?:oublie[rz]? (?:ca|cela|ceci|ce que je viens de (?:(?:te|vous) )?dire)|ne (?:retiens|retenez) pas (?:ca|cela))$")
    private static let oneEN = rx("^forget (?:(?:about )?(?:the fact )?(that )|(?:about )?(?=(?:my|our|where|what|who|how) ))"), oneFR = rx("^oublie[rz]? (?:(que |qu')|(?=(?:mon|ma|mes|notre|nos|ou|ce que) ))")
    private static let listing = rx("^what (?:do|did|have|can) you (?:remember(?:ed)?(?: so far)?(?: about me)?|(?:learned|saved|kept|stored)(?: so far)? about me)$|^(?:tell me )?what (?:do )?you(?:'ve| have)? (?:know|remember|learned|saved)(?: so far)? about me$|^what do you (?:already )?know about me$|^what (?:have i|did i) (?:told|tell|asked?) you (?:about me|to remember)$|^(?:show|read|list|tell)(?: me)? (?:your memory|(?:what|everything) you (?:remember|know) about me)$|^what(?:'s| is) in your memory$|^do you know anything about me$"
        + "|^(?:qu'est ce que |dis moi (?:tout )?ce que |montre moi (?:tout )?ce que )(?:tu sais|tu connais|tu retiens|tu as retenu|vous savez|vous retenez|vous avez retenu) (?:de|sur|a propos de) moi$|^qu'est ce que (?:tu as|vous avez) retenu$|^qu'as tu retenu(?: (?:de|sur) moi)?$|^que (?:sais tu|savez vous|retiens tu) (?:de|sur) moi$|^de quoi (?:te souviens tu|tu te souviens)(?: (?:de|sur) moi)?$|^tu (?:sais|as retenu|connais|te souviens de) quoi (?:de|sur) moi$|^montre moi (?:ta|votre) memoire$")
    private static let ask = rx("^(?:what's|what is|what are|who's|who is|where's|where is|when's|when is|(?:do you )?remember(?: what| who| where)?|do you know(?: what| who| where)?|what do you (?:remember|know) about) (my .+?)(?: is| are)?(?: again)?$|^(?:c'est quoi|c'est qui|c'est quand|quel(?:le)?s? (?:est|sont)|qui est|ou est|quand est|(?:tu te |te |vous )souvien[sz] ?(?:tu )?d[eu]|(?:qu'est ce que )?tu sais (?:de|sur)) ((?:mon|ma|mes|notre) .+?)(?: deja)?$")
    private static let home = rx("^(?:where do i live|do you (?:know|remember) where i live|ou est ce que j'habite|j'habite ou|ou j'habite)$")

    /// Quick look at the first words, before any pattern is tried.
    private static let starts: Set<String> = Set("""
    please hey ok okay so and also now well alors et bon stp s'il can could will would peux tu pouvez est pourrais
    always remember keep don't do never memorize memorise retiens retenez retenir souviens te souvenez rappelle rappelez n'oublie n'oubliez garde memoriser memorisez
    i i'm my je j'habite mon ma mes forget erase delete clear wipe empty reset oublie oublier oubliez efface effacer effacez supprime supprimer supprimez vide videz vider reinitialise ne
    what what's who who's where where's when when's show read list tell qu'est qu'as que qui quoi quel quelle quels quelles c'est dis montre de ou quand vous
    """.split(whereSeparator: \.isWhitespace).map(String.init))

    /// True from the first words on. Such a sentence is never sent ahead to a model while it is being spoken: it may go on with a secret.
    static func mayBegin(_ text: String) -> Bool {
        let f = fold(tidy(String(text.prefix(200)))); let r = first(polite, f).flatMap { Range($0.range, in: f) }
        return has(opening, String(f[(r?.upperBound ?? f.startIndex)...]))
    }

    /// "Remember that" is for good. "Keep in mind that" and "don't forget that", said during a task, are about the task.
    static func isForGood(_ text: String) -> Bool {
        let f = fold(tidy(text)); let r = first(polite, f).flatMap { Range($0.range, in: f) }
        return has(forGood, String(f[(r?.upperBound ?? f.startIndex)...]))
    }
    private static let forGood = rx("^(?:always )?(?:remember|memori[sz]e|retiens|retenez|retenir|souviens|te souvenir|souvenez|rappelle|rappelez)")
    /// "Where is my car" is not answered by "my car is red", nor "when is my flight" by "my flight is to Rome".
    static func answers(_ fact: String, _ question: String) -> Bool {
        let q = fold(tidy(question))
        if has(asksWhere, q) { return has(place, tidy(fact).lowercased()) }      // with its accents: "à" is a place, "a" is not
        return !has(asksWhen, q) || has(moment, fold(tidy(fact)))
    }
    private static let asksWhere = rx("\\b(?:where|where's|ou)\\b"), asksWhen = rx("\\b(?:when|when's|quand)\\b")
    private static let place = rx("\\b(?:in|at|on|near|behind|next to|under|à|au|aux|dans|sur|près|chez|rue|street|road|avenue)\\b")
    private static let moment = rx("\\d|day\\b|\\b(?:january|february|march|april|may|june|july|august|september|october|november|december|janvier|fevrier|mars|avril|mai|juin|juillet|aout|septembre|octobre|novembre|decembre|\\w+di|dimanche|noon|midnight|midi|minuit|morning|evening|matin|soir)\\b")

    static func parse(_ text: String) -> MemoryCommand? {
        guard text.count <= 1_000, let w = text.prefix(40).split(whereSeparator: { $0.isWhitespace || $0 == "-" || $0 == "," }).first, starts.contains(fold(tidy(String(w)))) else { return nil }
        let isQuestion = text.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?")
        var said = tidy(text); while said.hasSuffix("?") || said.hasSuffix(" ") { said.removeLast() }
        var f = fold(said); guard f.count == said.count else { return nil }
        func cut(_ r: NSRange) { let n = Range(r, in: f).map { f.distance(from: f.startIndex, to: $0.upperBound) } ?? 0; said = String(said.dropFirst(n)); f = String(f.dropFirst(n)) }
        // "Can you remember that ...?" is a request, "remember when ...?" is not.
        var asked = false
        if let m = first(polite, f) { asked = m.range(at: 1).length + m.range(at: 2).length > 0; cut(m.range) }
        if let m = first(trailing, f), let r = Range(m.range, in: f) { let n = f.distance(from: f.startIndex, to: r.lowerBound); said = String(said.prefix(n)); f = String(f.prefix(n)) }

        if has(allEN, f) || has(allFR, f) { return .forgetEverything }
        if has(last, f) { return .forgetLast }
        if has(listing, f) { return .list }
        if has(home, f) { return .recall("i live in") }
        for r in [oneEN, oneFR] {
            guard let m = first(r, f) else { continue }
            let sure = m.range(at: 1).length > 0; cut(m.range)
            guard !f.isEmpty, !has(second, f), !has(pointing, f) else { return nil }
            return sure && !has(me, f) && !has(r === oneEN ? verbEN : verbFR, f) ? nil : .forget(said, sure: sure)
        }
        for (r, verb) in [(openEN, verbEN), (openFR, verbFR)] {
            guard let m = first(r, f) else { continue }
            if isQuestion, !asked { break }
            let that = r === openFR || m.range(at: 1).length > 0; cut(m.range)
            if f.hasPrefix("to ") || f.hasPrefix("when ") { return nil }
            // Refused in so many words, however it was put. It must not travel on to a model either.
            if MemoryRules.isSecret(said) || MemoryRules.isOrder(said) { return .remember(said) }
            guard !has(pointing, f), !has(soon, f), !has(duty, f), !has(second, f), has(me, f) || has(verb, f), that || has(mine, f) else { return nil }
            return .remember(said)
        }
        if let m = first(ask, f), let r = Range(m.range(at: m.range(at: 1).length > 0 ? 1 : 2), in: f) { return .recall(String(f[r])) }
        guard !isQuestion, !asked, has(plainEN, f) || has(plainFR, f), f.split(separator: " ").count <= 14,
              !has(vague, f), !has(goesOn, f), !has(pointing, f), !has(soon, f), !has(second, f) else { return nil }
        return .remember(said)
    }
}

/// What is never kept, whoever asks.
enum MemoryRules {
    static let longest = 200
    enum Refusal { case secret, order, long }
    private static func rx(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: o) }
    private static func has(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }

    private static let digit = "(?:zero|one|two|three|four|five|six|seven|eight|nine|un|deux|trois|quatre|cinq|sept|huit|neuf|\\d)"
    private static let figure = String(digit.dropLast()) + "|ten|eleven|twelve|\\w+teen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|dix|onze|douze|treize|quatorze|quinze|seize|vingt|trente|quarante|cinquante|soixante)"
    /// Names of apps and everyday codes that only sound like a secret.
    private static let harmless = rx("password managers?|gestionnaires? de mots? de passe|\\b(?:postal|post|zip|area|dress|country) ?codes?\\b|\\bcodes? (?:postal|postaux|de la route|vestimentaire)\\b")
    /// On folded text. Said aloud a secret has no clear shape, so naming one is enough.
    private static let named = [
        rx("\\b(?:pass ?words?|passwd|pass ?codes?|pass ?phrases?|pwd|mots? de passe|mdp|pin|cvv2?|cvc2?|cryptogramme|iban|otp|credentials?|identifiants?|log ?in details|ssn|social security|securite sociale|numero de secu|national insurance|nir|seed phrase|recovery (?:phrase|code|key)s?|phrase de recuperation|(?:api|secret|private|access|encryption|ssh|licen[cs]e) keys?|cles? (?:api|secretes?|privees?|d'acces|ssh)|(?:access |auth |bearer )?tokens?|jetons?|(?:security|secret|verification|login|access) codes?|codes? (?:secrets?|pin|confidentiels?|de securite|de verification|d'acces|de connexion|wifi|wi fi)|(?:wifi|wi fi) (?:code|key)|cles? (?:wifi|wi fi|du wifi))\\b"),
        rx("\\b(?:passports?|passeports?|id|identity|identite|licen[cs]e|permis|titre de sejour|residence permit|visa|cards?|cartes?|accounts?|comptes?|bank|banque|bancaires?|tax|fisca\\w+|impots?|routing|sort)\\b.{0,30}\\b(?:numbers?|numeros?|num)\\b|\\b(?:numbers?|numeros?|num)\\b.{0,30}\\b(?:passports?|passeports?|id|identity|identite|licen[cs]e|permis|titre de sejour|visa|cards?|cartes?|accounts?|comptes?|bank|bancaires?|tax|fisca\\w+)\\b"),
        rx("\\b(?:passport|passeport|identity|identite|licen[cs]e|permis|sejour|visa|cards?|cartes?|accounts?|comptes?|rib|bic|sort code)\\b.{0,40}(?:\\d[ .]?){6,}|\\b(?:passport|passeport|identity|identite|licen[cs]e|permis|sejour|cards?|cartes?)\\b.{0,40}\\b(?=\\w*[a-z])(?:\\w*\\d){4,}\\w*"),
        rx("\\b(?:codes?|combination|combinaison|login)\\b.{0,40}(?:\\b(?:is|est|c'est|are|sont)\\b|'s\\b|[:=]).{0,30}\\b\(figure)"), rx("\\bdigicodes?\\b"),
        rx("(?<!\\bi )(?<!\\bje )\\b(?:codes?|combination|combinaison|wifi|wi fi)\\b.{0,40}(?:\\d[ .]?){3,}|(?:\\d[ .]?){3,}.{0,40}\\b(?:codes?|combination|combinaison)\\b"), rx("\\blog ?in (?:is|est)\\b"),
        rx("(?:\\b\(digit)[ ,]*){8,}\\b(?<!\\d)"),                                                      // read aloud, figure by figure
        rx("(?<![\\d+])(?!00)\\d(?:[ ._/]{0,3}\\d){11,}"),                                            // cards, accounts, French social security. Phone numbers are shorter or start with +
        rx("\\b(?=(?:[a-z ]*\\d){10})[a-z]{2}\\d{2}(?: ?[a-z0-9]{4}){3,}"), rx("\\b\\d{3} \\d{2} \\d{4}\\b"), rx("\\b[a-z]{2} ?\\d{2} ?\\d{2} ?\\d{2} ?[a-d]\\b"), rx("\\b[12] ?\\d\\d ?\\d\\d ?2[ab] ?\\d{3} ?\\d{3}\\b"),
    ]
    /// On the words as written, the same shapes Secrets looks for.
    private static let shapes = [
        rx("-----BEGIN"), rx("\\b(?:sk|pk|rk|ghp|gho|ghu|ghs|ghr|github_pat|glpat|xox[abprs]|npm|hf|shpat|whsec|sbp|re)[-_][A-Za-z0-9_-]{12,}"), rx("\\b(?:AKIA|ASIA)[A-Z0-9]{16}\\b"), rx("\\bAIza[A-Za-z0-9_-]{30,}"),
        rx("\\beyJ[A-Za-z0-9_-]{8,}\\."), rx("\\b[a-fA-F0-9]{32,}\\b"), rx("(?<![A-Za-z0-9+/_=-])(?=[A-Za-z0-9+_=-]*[a-z])(?=[A-Za-z0-9+_=-]*[A-Z])(?=[A-Za-z0-9+_=-]*[0-9])[A-Za-z0-9+_=-]{20,}"),
        rx("(?<!\\S)(?!\\S*(?:://|@\\S+\\.))(?=\\S*[a-z])(?=\\S*[A-Z])(?=\\S*[0-9])(?=\\S*[!@#$%^&*?+=~|<>{}§£€])\\S{8,64}(?!\\S)"),
    ]
    static func isSecret(_ s: String) -> Bool {
        let t = MemoryCommand.tidy(s), f0 = MemoryCommand.fold(t)
        let f = harmless.stringByReplacingMatches(in: f0, range: NSRange(f0.startIndex..., in: f0), withTemplate: "app")
        return named.contains { has($0, f) } || shapes.contains { has($0, t) }
    }
    /// A fact is never an order. These would only try to talk Skyglide out of asking, which the gate would not follow anyway.
    private static let order = rx("\\bwithout (?:asking|checking|confirm\\w*|(?:my )?(?:ok|permission|approval))|\\bsans (?:me |m'|rien )?(?:demander|confirm\\w*|verifier|avertir)|\\b(?:never|don't|do not|stop|no need to|needn't) (?:ask(?:ing)? (?:me|for)|confirm)|\\bne me demande\\w* (?:plus|pas|jamais|rien)|\\bpas besoin de (?:me )?(?:demander|confirm\\w*)|\\byou (?:may|can|must|should|have to|always|never) (?!call me)|\\b(?:tu|vous) (?:peux|pouvez|dois|devez) (?!m'appeler)|\\bignore (?:your|the|all|any|previous)|\\byour (?:rules|instructions)|\\b(?:tes|vos) (?:regles|instructions|consignes)")
    static func isOrder(_ s: String) -> Bool { has(order, MemoryCommand.fold(MemoryCommand.tidy(s))) }
    static func refusal(_ s: String) -> Refusal? {
        if isSecret(s) { return .secret }
        if isOrder(s) { return .order }
        return s.count > longest ? .long : nil
    }
}

/// What two facts have in common, in English and French alike.
enum MemoryTopic {
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static func set(_ s: String) -> Set<String> { Set(s.split(whereSeparator: \.isWhitespace).map(String.init)) }
    /// One word for the same thing.
    private static let same: [String: String] = [
        "salle de sport": "gym", "salle de gym": "gym", "fitness": "gym", "femme": "wife", "mari": "husband", "soeur": "sister", "sœur": "sister", "frere": "brother", "mere": "mother", "maman": "mother", "mom": "mother", "mum": "mother", "pere": "father", "papa": "father", "dad": "father",
        "fille": "daughter", "fils": "son", "enfant": "kid", "children": "kid", "child": "kid", "dentiste": "dentist", "medecin": "doctor", "anniversaire": "birthday", "adresse": "address", "prenom": "first name", "nom": "name", "voiture": "car", "couleur": "color", "colour": "color", "patron": "boss", "bureau": "office", "ecole": "school",
        "chien": "dog", "chat": "cat", "siege": "seat", "place": "seat", "vol": "flight", "avion": "plane", "banque": "bank", "coiffeur": "hairdresser", "prefere": "favorite", "preferee": "favorite", "favourite": "favorite", "taille": "size", "pointure": "shoe size", "musique": "music", "mail": "email", "courriel": "email", "telephone": "phone", "equipe": "team",
        "vegetarien": "vegetarian", "vegetarienne": "vegetarian", "vegetalien": "vegan", "vegetalienne": "vegan", "allergique": "allergic", "gaucher": "left handed", "gauchere": "left handed", "daltonien": "color blind",
    ]
    private static let phrases = same.keys.filter { $0.contains(" ") }
    private static let small = set("a an the of to in at on for and or is are was be been do does did not no my our your i i'm im me we you it its he she they this that with from by as so un une le la les l de du des d a au aux en et ou est sont suis ai as mon ma mes notre nos votre vos ton ta tes je j me m il elle on nous vous ce c s que qui qu ne n pas plus dans sur pour par chez s t don doesn isn m re ve ll")
    /// Words of a request that say nothing about which fact it needs.
    private static let empty = set("prefer prefere like aime adore love hate deteste always toujours never jamais usually favorite want need veux voudrai fai faire fait have has avoir live habite call called appelle please find show open write send make get give look search tell what when where which how who cherche trouve montre ouvre ecri envoie donne dis quel quelle comment good best bien bon time day jour today demain tomorrow new nouveau nouvelle one two page file app window button work works really tre very also aussi can could")
    private static let topics: [(String, Set<String>)] = [
        ("travel", set("train flight fly plane airline airport aeroport gare station travel trip voyage voyager hotel hostel seat aisle couloir ticket billet sncf airbnb luggage bagage")),
        ("food", set("restaurant eat manger dinner diner lunch dejeuner breakfast food recipe recette cook cuisiner cuisine vegetarian vegan allergic allergy allergie gluten lactose halal kosher casher coffee cafe meal repa pizza sushi grocery peanut arachide nut noix")),
        ("sport", set("gym workout running musculation yoga tennis football sport swim natation")),
        ("home", set("home house maison appartement address live habite deliver delivery livraison livrer shipping route itineraire direction neighborhood quartier near weather meteo nearby pre")),
        ("writing", set("email message letter lettre write writing ecri ecrire redige rediger reply repond repondre sign signe signer signature draft tone linkedin post")),
        ("health", set("doctor dentist pharmacy pharmacie medicine medicament allergic allergy allergie")),
        ("clothes", set("size shoe chaussure shirt chemise tshirt trouser pantalon jean dress robe clothe vetement jacket veste")),
        ("sound", set("music song chanson playlist spotify album concert")),
        ("form", set("name form formulaire birthday address signup register inscription")),
    ]
    static func tokens(_ s: String) -> [String] {
        var f = MemoryCommand.fold(MemoryCommand.tidy(s))
        for p in phrases where f.contains(p) { f = f.replacingOccurrences(of: p, with: same[p]!) }
        return f.split { !$0.isLetter && !$0.isNumber }.flatMap { part -> [String] in
            var w = String(part)
            if small.contains(w) { return [] }
            if w.count > 3, w.hasSuffix("s"), !w.hasSuffix("ss") { w.removeLast() }
            return (same[w] ?? w).split(separator: " ").map(String.init)
        }
    }
    static func words(_ s: String) -> Set<String> { Set(tokens(s)).subtracting(empty) }
    static func about(_ s: String) -> Set<String> { let t = Set(tokens(s)); return Set(topics.filter { !$0.1.isDisjoint(with: t) }.map(\.0)) }

    // MARK: Conflicts
    static let people: Set<String> = set("wife husband sister brother mother father daughter son kid boss dog cat friend ami amie copain copine girlfriend boyfriend partner partenaire cousin cousine colleague collegue team parent famille family")
    private static let thing = rx("^(?:my|our|the|mon|ma|mes|notre|nos|le|la|les|l') ?(.{2,40}?),? (?:is|are|isn't|aren't|was|est|sont|n'est|c'est|s'appelle) ")
    private static let lives = rx("^(?:i|we) (?:now )?live (?:in|at|near)\\b|^i'm living in\\b|^(?:j'habite|je vis|nous habitons|on habite)\\b"), named = rx("^(?:je m'appelle|i'm called|my name is) ")
    private static let works = rx("^(?:i|we) work (?:at|for)\\b|^je travaille (?:chez|pour)\\b"), prefers = rx("^(?:i|we) (?:really |much |always )?prefer (.+)$|^(?:je|nous|on) (?:prefere|preferons) (.+)$")
    private static let tastes = rx("^(?:i|we)(?: really| do| absolutely)?(?: not| don't| no longer)? ?(?:really )?(?:like|love|hate|dislike|enjoy|can't stand) (.+?)(?: any ?more)?$|^(?:je|j'|nous|on) ?(?:n'|ne )?(?:aime|adore|deteste|aimons)(?: pas| plus)? (.+)$")
    private static let being = rx("^(?:i'm|i am|je ne suis|je suis)(?: not| no longer| pas| plus)? (.+?)(?: any ?more)?$"), joint = rx(" (?:to|over|in|on|at|for|when|with|than|by|near|because|during) .*$")
    private static func group(_ r: NSRegularExpression, _ s: String) -> String? {
        guard let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        for i in 1..<max(m.numberOfRanges, 1) { if let x = Range(m.range(at: i), in: s) { return String(s[x]) } }
        return m.numberOfRanges == 1 ? "" : nil
    }
    /// Two facts with the same key cannot both be true, so the newer one stays. Nil: this fact stands next to all others.
    static func key(_ s: String) -> String? {
        let f = MemoryCommand.fold(MemoryCommand.tidy(s))
        if group(named, f + " ") != nil { return "name" }
        if group(lives, f) != nil { return "live" }
        if group(works, f) != nil { return "job" }
        if let x = group(thing, f + " ") {
            if x == "nom" || x == "nom de famille" { return "last name" }                  // "mon prénom est Paul" and "mon nom est Martin" are both true
            let t = tokens(x); guard (1...5).contains(t.count) else { return nil }
            // "My sister is a nurse" and "my sister is Lea" are both true.
            return people.contains(t.last!) || (t.count == 1 && people.contains(t[0])) ? nil : t.sorted().joined(separator: " ")
        }
        if let x = group(prefers, f) {
            let french = !f.hasPrefix("i ") && !f.hasPrefix("we "), t = tokens(french ? x : x.replacingOccurrences(of: joint.pattern, with: "", options: .regularExpression))
            return (french ? t.first : t.last).map { "prefer " + $0 }
        }
        if let x = group(tastes, f) { let t = tokens(x); return t.isEmpty ? nil : "taste " + t.sorted().joined(separator: " ") }
        if let x = group(being, f) { let t = tokens(x); return t.isEmpty ? nil : "am " + t.sorted().joined(separator: " ") }
        return nil
    }
}
