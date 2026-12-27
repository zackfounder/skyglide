import Foundation
import GlideKit

/// Reads a request to log in, sign up or fill in a form word by word, and finds the values in it without any word such as "password": "log in with ana and sunflower", "type ana, tab, sunflower, enter".
/// The other way round from `OneTime`: in such a request every word that is not known to say how, where or what else counts as a value. The first one is the name and stays, unless it is the only one.
/// Where the words alone cannot tell ("type hello, tab, world"), `looks` holds what would be a password if the page in front asks for one.
struct LoginWords {
    typealias Hit = OneTime.Hit
    /// Certain by the words alone.
    private(set) var sure: [Hit] = []
    /// Only when the page in front asks for a password.
    private(set) var looks: [Hit] = []
    /// The same for "fill in the form with ...": only when the form that is meant has a field for a password.
    private(set) var forms: [Hit] = []
    /// Only when the cursor is in a password field.
    private(set) var here: [Hit] = []
    /// Said about a log in, and nobody knows yet what it is. Enough to wait with everything while the user still talks.
    private(set) var isOpen = false
    /// Words that may become a password with what comes next: "use sunflower", and then "as the password".
    private(set) var mayTurn = false
    /// "Type sunflower", and then "in the password field".
    private(set) var mayLand = false
    /// Where the words are data: {"password": "..."}
    private(set) var data: [NSRange] = []

    init(_ t: String) {
        guard t.utf8.count <= 20_000 else { return }
        w = Self.cut(t); ns = t as NSString; joined = ""; joined.reserveCapacity(t.count); starts = []
        for x in w { starts.append(joined.utf16.count); joined += x.key + " " }
        guard !w.isEmpty else { return }
        // {"password": "..."} says it itself, and nothing else in it is a sentence.
        keyed(t); if !sure.isEmpty { return }
        let acts = Self.all(Self.act, joined), isMaking = first(Self.making) != nil
        // "Sign up for the race with Marc and Julie" is about people. A sign up counts like a log in only where its words or the page speak of an account.
        func isJoining(_ m: NSTextCheckingResult) -> Bool { let s = (joined as NSString).substring(with: m.range); return ["sign", "register", "inscri", "registration"].contains { s.hasPrefix($0) || s.contains(" " + $0) } && !s.hasPrefix("sign in") && !s.hasPrefix("signin") && !s.contains("sign me in") }
        let acting = acts.contains { !isJoining($0) } || first(Self.nominal).map { !isJoining($0) } == true || first(Self.formed) != nil || first(Self.arriving) != nil
        if !isMaking || first(Self.reflexive) != nil {
            for m in acts { payload(index(m.range.upperBound), .act, joins: isJoining(m)) }
            for m in Self.all(Self.nominal, joined) { payload(index(m.range.upperBound), .said, joins: isJoining(m)) }
            for m in Self.all(Self.bare, joined) { payload(index(m.range.upperBound), .bare) }
            for m in Self.all(Self.formed, joined) { payload(index(m.range.upperBound), .said) }
            for m in Self.all(Self.entering, joined) { payload(index(m.range.upperBound), .said) }
            for m in Self.all(Self.wifi, joined) { payload(index(m.range.upperBound), .said) }
            for m in Self.all(Self.unlock, joined) { payload(index(m.range.upperBound), .said) }
            for m in Self.all(Self.opening, joined) where w[min(w.count, index(m.range.upperBound))...].prefix(4).contains(where: { $0.raw.contains { !$0.isLetter && $0 != "-" && $0 != "." && $0 != "'" } }) { payload(index(m.range.upperBound), .said, strong: true) }
            for m in Self.all(Self.using, joined) { payload(index(m.range(at: 1).location), .said, until: index(m.range(at: 1).upperBound)) }
            if acting { for m in Self.all(Self.labelled, joined) { payload(index(m.range.upperBound), .said, role: m.range(at: 1).location != NSNotFound ? .secret : .name) } }
        }
        changed(); typed(acting: acting && !isMaking)
        if !isMaking {
            let access = acting || first(Self.access) != nil
            labels(access: access); coded(access: access)
            looks += apartFrom { $0.asked(); $0.opened(); for m in Self.all(Self.meant, $0.joined) { $0.value(at: $0.index(m.range(at: 1).location), plain: true) } }
        }
        if sure.isEmpty { forms += apartFrom { for m in Self.all(Self.filled, $0.joined) { $0.payload($0.index(m.range.upperBound), .said) } } }
        sure = Self.apart(sure); turning()
    }
    /// What these rules find, without calling it certain.
    private mutating func apartFrom(_ rules: (inout LoginWords) -> Void) -> [Hit] {
        let was = sure; sure = []; rules(&self); defer { sure = was }; return sure.filter { h in !was.contains { NSIntersectionRange($0.range, h.range).length > 0 } }
    }
    /// The same word can be found by two rules. The longer finding counts.
    private static func apart(_ a: [Hit]) -> [Hit] {
        a.sorted { $0.range.length > $1.range.length }.reduce(into: []) { out, h in if !out.contains(where: { NSIntersectionRange($0.range, h.range).length > 0 }) { out.append(h) } }
    }
    /// "use iloveotters for the insurance site"
    private static let meant = rx("(?:use|utilise|try|essaie) (\\S+) (?:for|on|pour|sur) (?:\\S+ ){1,4}?(?:site|website|portal|portail|account|compte|login)")

    /// What counts with this page in front.
    func on(_ page: PageAsk) -> [Hit] {
        switch page { case .none: []; case .elsewhere: looks; case .field, .unknown: looks + forms; case .cursor: looks.isEmpty ? here.isEmpty ? forms : here : looks }
    }

    // MARK: Words
    private struct Word { let range: NSRange, raw: String, key: String, quoted: Bool, isMark: Bool }
    private var names: [NSRange] = []
    private var w: [Word] = [], ns: NSString = "", joined = "", starts: [Int] = []
    private func index(_ at: Int) -> Int { starts.firstIndex { $0 >= at } ?? w.count }
    private func first(_ r: NSRegularExpression) -> NSTextCheckingResult? { r.firstMatch(in: joined, range: NSRange(location: 0, length: joined.utf16.count)) }
    private static func all(_ r: NSRegularExpression, _ s: String) -> [NSTextCheckingResult] { r.matches(in: s, range: NSRange(location: 0, length: s.utf16.count)) }
    private static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces) }
    private static let quote = rx0("[\"“”„«»]\\s?([^\"“”„«»\\n]{1,200}?)\\s?[\"“”»«]|`([^`\\n]{1,200})`|(?<![\\p{L}\\p{N}])['‘]([^'‘’\\n]{1,200})['’](?![\\p{L}\\p{N}])")
    private static let chunk = rx0("\\S+")
    private static let marks = CharacterSet(charactersIn: ".,;:?)…")

    /// Words, quotes as one word, and the signs between them as words of their own.
    private static func cut(_ t: String) -> [Word] {
        let ns = t as NSString; var out: [Word] = [], at = 0
        func plain(_ from: Int, _ to: Int) {
            for m in all(chunk, ns.substring(with: NSRange(location: from, length: to - from))) {
                var a = m.range.location + from, b = m.range.upperBound + from
                func sign(_ i: Int) -> Word { let r = NSRange(location: i, length: 1), s = ns.substring(with: r); return Word(range: r, raw: s, key: s == "…" ? "." : s, quoted: false, isMark: true) }
                while a < b - 1, "(,;:".contains(ns.substring(with: NSRange(location: a, length: 1))) { a += 1 }
                var tail: [Word] = []
                while b > a, let u = UnicodeScalar(ns.character(at: b - 1)), marks.contains(u) || b - a == 1 && "/|&-–—→=+".contains(Character(u)) { b -= 1; tail.insert(sign(b), at: 0) }
                if b > a {
                    let raw = ns.substring(with: NSRange(location: a, length: b - a))
                    func word(_ x: Int, _ y: Int) -> Word { let r = NSRange(location: x, length: y - x), s = ns.substring(with: r); return Word(range: r, raw: s, key: fold(s), quoted: false, isMark: false) }
                    // "ana:sunflower" and "ana/sunflower" are two words, an address, a time and a date are one.
                    let seps = raw.filter { ":/|=".contains($0) }.count
                    if seps == 1, let i = raw.firstIndex(where: { ":/|=".contains($0) }), i != raw.startIndex, raw.index(after: i) != raw.endIndex, !isAddress(raw), !raw.allSatisfy({ $0.isNumber || ":/hH".contains($0) }) {
                        let c = a + raw[..<i].utf16.count; out += [word(a, c), sign(c), word(c + 1, b)]
                    } else { out.append(word(a, b)) }
                }
                out += tail
            }
        }
        for m in all(quote, t) {
            let r = (1...3).lazy.map { m.range(at: $0) }.first { $0.location != NSNotFound }!
            if m.range.location > at { plain(at, m.range.location) }
            let s = ns.substring(with: r); out.append(Word(range: r, raw: s, key: fold(s), quoted: true, isMark: false)); at = m.range.upperBound
        }
        if at < ns.length { plain(at, ns.length) }
        return out
    }

    private static func rx0(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    /// Over the folded words, each followed by one space.
    private static func rx(_ p: String) -> NSRegularExpression { rx0("(?<!\\S)(?:\(p))(?= )") }

    // MARK: What the request is
    private static let site = "(?:page|pages|form|forms|formulaire|screen|ecran|button|bouton|link|lien|field|fields|champ|flow|error|errors|erreur|bug|problem|issue|test|tests|code|component|modal|view|api|endpoint|route|sheet|history|items?|log|logs|count|rate|time|attempts?|loop|sound|fails?|failed|echoue|works?|marche)"
    private static let doing = "(?:re ?)?(?:log|sign|logging|signing|logged|signed)(?: (?:me|us|back|myself|him|her))* ?(?:in|on|up|into|onto)|(?:login|logon|signin|signup)(?! \(site) )|authenticate|register(?! (?:for|the|a|an|my) )|get (?:me |us )?(?:in|into)(?= (?:with|using) )|get (?:me |us )?into (?:(?:my|the|our) )?(?:\\S+ ){0,2}?(?:account|portal|site|website|wifi|vault|router|app|email|dashboard|console|workspace|panel|intranet|tableau de bord)|(?:create|make|open|set up|start) (?:me |us )?(?:an?|the|my) (?:new |free )?account|(?:reconnecte|connecte|identifie|authentifie|inscris|loggue|logue|log)[rz]? (?:toi|moi|vous|nous)|(?:me|te|se|vous|nous) (?:reconnecter|connecter|identifier|authentifier|inscrire|loguer|logger)|(?:m'|t'|s')(?:identifier|authentifier|inscrire)|(?:connecter|identifier|authentifier|inscrire)|(?:ouvre|ouvrir|ouvrez)(?: moi)? (?:une|la|ma) session|(?:cree|creer|creez|ouvre|fais|faire)(?: moi)? (?:un|mon|le) (?:nouveau )?compte|(?:connexion|inscription)(?! \(site) )"
    private static let act = rx(doing)
    private static let reflexive = rx("(?:log|sign) me (?:in|into)|(?:connecte|identifie|authentifie|inscris) (?:toi|moi)")
    /// The page is to be built, drawn or written about, not used.
    private static let making = rx("(?:design|draw|build|code|write|make|create|add|fix|test|debug|explain|show me how|how|why|what|search|google|look up|research|dessine|ecris|fais|cree|construis|ajoute|corrige|explique|montre moi comment|comment|pourquoi|cherche)(?: \\S+){0,6}? (?:(?:log ?in|sign ?in|sign ?up|connexion|inscription|registration)(?: \(site))?|(?:log|sign|logging|signing) (?:in|up)|connecter|page de (?:connexion|inscription))")
    private static let nouns = "(?:login|log in|sign in|connexion|credentials|creds|identifiants|login details|log in details|account details|details|access|acces|login info)"
    /// "the login is ana, sunflower"
    private static let nominal = rx("\(nouns) (?:\\S+ )?(?:is|are|est|sont|c'est|ce sont|:|=)|(?:registration|inscription|sign ?up|connexion|login|log in|sign in)(?: (?:form|page|formulaire))? (?:with|avec)")
    /// "credentials marc / juniper"
    private static let bare = rx("(?:credentials|creds|identifiants)(?! (?:is|are|sont|:))")
    private static let fills = "(?:fill|complete|submit|do|finish|remplis|remplir|remplissez|complete[rz]?|termine|valide)"
    private static let formed = rx("\(fills)(?: \\S+){0,4}? (?:login|log in|sign ?in|sign ?up|registration|connexion|inscription|credentials|identifiants)(?: \\S+){0,3}? (?:with|avec|using)")
    /// "fill in the form with ana and sunflower"
    private static let filled = rx("\(fills)(?: \\S+){0,4}? (?:form|fields?|boxes|page|formulaire|champs?|cases|it|them|ca)(?: \\S+){0,2}? (?:with|avec|using)")
    private static let wifi = rx("(?:connect|join|connecte|connecter|connecte toi|rejoins)(?: \\S+){0,2}? (?:wifi|wi fi|network|reseau|hotspot)(?: [^ ,.;]+){0,4}? (?:with|avec|using)")
    private static let unlock = rx("(?:unlock|deverrouille|deverrouiller)\(locked)")
    /// "Open the file with Photoshop" names an app. Only a word of letters and digits can be a password there.
    private static let opening = rx("(?:open|ouvre|ouvrir)\(locked)")
    private static let locked = "(?: \\S+){0,3}? (?:page|site|screen|pdf|file|document|zip|archive|account|profile|session|ecran|fichier|compte|profil|laptop|mac|computer|phone|ipad|tablet|ordi|ordinateur|tel|telephone|vault|coffre|drive|disk|disque)(?: \\S+){0,2}? (?:with|avec|using)"
    /// "use sunflower to log in"
    private static let using = rx("(?:use|using|try|take|enter|type|with|utilise|utiliser|essaie|prends|entre|tape|avec) ((?:[^ .;]+ ){1,6}?)(?:to|and|then|pour|et|puis|afin de)(?: \\S+){0,1}? (?:\(doing))")
    private static let labelled = rx("(?:(pass|pw|psw|secret|passphrase|pin code|key)|(?:user|user ?name|name|nom|utilisateur|pseudo|login|e ?mail)) (?:is|est|c'est|:|=)")

    // MARK: Known words
    private static func set(_ s: String) -> Set<String> { Set(s.split(whereSeparator: \.isWhitespace).map(String.init)) }
    private static let and = set("and et then puis & + plus or ou ensuite tab tabulation / | , ; apres after")
    private static let opens = set("with using avec via by par use utilise prends take essaie essaye try trying")
    private static let links = set("is are est sont : = it's its c'est cest ce was goes va")
    private static let places = set("to into onto on in at from for through within inside au aux sur dans pour depuis chez vers under sous")
    private static let smalls = set("but mais tu you um uh uhm er hmm euh heu ben bah like please pls stp svp now maintenant again encore instead plutot just juste me us moi toi nous vous also aussi so alors donc ok okay here ici there back both twice only first for quickly right directly s'il te plait s il plait")
    private static let articles = set("the a an my our your his her their this that le la les un une des mon ma mes notre nos votre vos ton ta tes son sa ses l' ce cette cet these those")
    private static let names = set("user username users name login email e mail mails identifiant identifiants utilisateur pseudo nom adresse address account compte handle nickname")
    private static let secretNames = set("password passwords pass pwd pw psw passwd passphrase passcode mdp code key secret pin cle passwort")
    /// What stands behind these is `OneTime`'s to judge: it knows "the password is correct" and "mot de passe Netflix".
    private static let judged = set("password passwords pwd passwd passphrase passcode mdp")
    /// How one logs in, and what else stands there without being a value.
    private static let ways = set("""
        account accounts compte comptes profile profil email emails mail phone telephone number numero sms text code codes link lien magic magique qr passkey passkeys password passwords passe mot mots mdp key keys cle token authenticator authentication authentification
        factor factors facteur facteurs two deux one single sign on sso saml oauth ldap touch face id fingerprint empreinte biometrics biometric apple google facebook microsoft github gitlab bitbucket linkedin twitter x slack discord okta auth0 clerk vercel netlify supabase stripe notion figma canva spotify steam epic xbox playstation nintendo twitch reddit amazon yahoo outlook hotmail gmail icloud orcid clever classlink
        proton instagram tiktok snapchat whatsapp telegram pinterest dropbox atlassian jira trello asana shopify wordpress wix adobe zoom teams office samsung sony huawei line kakao naver wechat weibo alipay paypal metamask wallet franceconnect france connect pronote ent openai chatgpt claude anthropic gemini hubspot salesforce heroku cloudflare digitalocean aws azure docker npm
        safari chrome firefox edge arc brave strawberry opera browser navigateur incognito private privee privé browsing navigation window fenetre tab onglet terminal finder app apps application extension vpn ssh bluetooth cable
        saved enregistre enregistres enregistree enregistrees stored existing existant usual habituel same meme other autre another different first second third last next previous premier premiere deuxieme troisieme dernier derniere default main principal new nouveau nouvelle old ancien current actuel already open ouvert remembered suggested
        work personal perso personnel pro professionnel professional school ecole university universite student etudiant company entreprise business team equipe family guest invite admin administrator administrateur owner member anonymous visitor visiteur dad's mom's
        button bouton option method methode provider way maniere screen ecran page form formulaire field fields champ champs box boxes case cases site website details credentials identifiants info information data autofill keychain trousseau manager gestionnaire 1password bitwarden lastpass dashlane
        whichever whatever anything something nothing it them that this those one ones which works everything all none any ca rien tout everyone everywhere partout
        permission permissions success trouble care ease no not without sans don't doesn't isn't can't won't pas ne jamais never still always today tomorrow aujourd'hui demain automatically automatiquement manually manuellement random address adresse
        """)
    /// With one of these a new order begins, or a key is meant.
    private static let verbs = set("""
        open check go click press tap show find list send tell write read export download scroll wait remember look see view get grab fetch start begin continue proceed play pause stop close quit choose select pick change update delete remove add create make copy paste move rename search google buy order book pay join call message reply answer accept decline invite share post upload save sync install run watch listen turn switch set enable disable verify confirm allow approve submit hit finish complete keep stay let leave come take bring give print
        fill help explain summarize summarise compare translate review edit fix build test deploy push merge clean clear empty sort filter count log sign return do don't be if when until while because since unless once before
        ouvre ouvrir clique cliquer appuie montre trouve liste envoie dis va aller verifie regarde lis exporte telecharge defile attends souviens cherche lance joue ferme quitte choisis selectionne change modifie supprime ajoute cree copie colle deplace renomme achete commande reserve paie rejoins appelle reponds accepte refuse invite partage publie enregistre installe active desactive confirme autorise valide valider envoyer soumets continue arrete coupe donne fais faire aide explique resume compare traduis corrige termine garde reste laisse mets-moi rappelle si quand jusqu'a parce puisque
        """)
    /// These put what follows into a field.
    private static let typing = set("type types typing enter put write input insert fill tape taper tapez entre entrer entrez mets mettre mettez ecris ecrire saisis saisir saisissez rentre rentrer")
    private static let glue = set("the a an my our your his her their this that le la les un une des mon ma mes notre votre is are was be of du de que qui who what how i you we they he she je tu il elle on")

    private static func isAddress(_ s: String) -> Bool { s.range(of: "^(?:[a-z]+://.*|(?:[a-z0-9-]+\\.)+[a-z]{2,24}(?:[/:].*)?|localhost.*|/.*|~/.*)$", options: [.regularExpression, .caseInsensitive]) != nil }
    private static func isMail(_ s: String) -> Bool { s.range(of: "^\\S+@\\S+\\.\\p{L}{2,}$", options: .regularExpression) != nil }
    private static func key(_ s: String) -> String { s.trimmingCharacters(in: CharacterSet(charactersIn: "!'\"")) }
    /// "l'identifiant" is the article and the word.
    private static func bareKey(_ s: String) -> String { let k = key(s); for p in ["l'", "d'", "j'", "qu'"] where k.hasPrefix(p) { return String(k.dropFirst(p.count)) }; return k }
    /// Letters and digits or signs in one word, long enough that nobody would say it otherwise.
    private static func isStrong(_ s: String) -> Bool { s.count >= 5 && OneTime.isCoded(s) && s.contains(where: \.isLetter) && !isMail(s) && !isAddress(s) && !OneTime.isAmountOrBrand(s) }
    private static let numbers = set("one two three four five six seven eight nine ten eleven twelve twenty thirty forty fifty sixty seventy eighty ninety hundred zero un deux trois quatre cinq sept huit neuf dix onze douze vingt trente quarante cinquante soixante cent")
    /// "work account" and "two factor app" say how. "Hunter two x nine" is a password as it was heard.
    private static func isWay(_ x: [Word]) -> Bool {
        if x.count == 1 { return isWay(x[0]) }
        if x.contains(where: { isStrong($0.raw) && !isWay($0) }) { return false }
        let counts = x.contains { numbers.contains($0.key) }
        return isWay(x[0]) && !(counts && !ways.contains(x[0].key)) || isWay(x.last!) && !counts
    }
    private static func isWay(_ x: Word) -> Bool {
        let k = bareKey(x.key); if ways.contains(k) || smalls.contains(k) || articles.contains(k) { return true }
        if x.quoted { return k.split(separator: " ").contains { ways.contains(String($0)) || verbs.contains(String($0)) } && !isStrong(x.raw) }
        return isAddress(x.raw) || OneTime.isOrdinary(x.raw) || OneTime.isAmountOrBrand(x.raw) || k.split(separator: " ").count > 1 && k.split(separator: " ").allSatisfy { ways.contains(String($0)) || articles.contains(String($0)) } || k.hasSuffix("'s") && !isStrong(x.raw)
    }

    // MARK: Behind a verb of logging in
    private enum Frame { case act, said, bare }
    private enum Role { case any, name, secret }
    private struct Item { var words: [Word], role: Role; var range: NSRange { NSRange(location: words[0].range.location, length: words.last!.range.upperBound - words[0].range.location) }
        var isStrong: Bool { words.count == 1 && LoginWords.isStrong(words[0].raw) } }

    private mutating func payload(_ from: Int, _ frame: Frame, until: Int? = nil, role first: Role = .any, joins: Bool = false, strong only: Bool = false) {
        let end = until ?? w.count; var i = from, items: [Item] = [], open = frame == .said, way = false, role = first, article = false, inPlace = false, lone = 0, unknown = false
        scan: while i < end {
            let x = w[i], k = x.isMark ? x.key : Self.bareKey(x.key), next = i + 1 < end ? w[i + 1] : nil
            if x.isMark || Self.and.contains(k) {
                if [".", "?", "\n"].contains(k), until == nil {
                    // "Log in. Ana at example dot org. Sunflower." Another sentence of more than a word or so is another matter.
                    let rest = w[(i + 1)...].prefix { !$0.isMark }; guard let one = rest.first else { break scan }
                    if !["it's", "c'est", "its", "with", "avec"].contains(one.key), rest.contains(where: { Self.verbs.contains($0.key) || Self.typing.contains($0.key) || Self.glue.contains($0.key) || Self.places.contains($0.key) && $0.key != "at" }) || rest.count > 7 || Self.isWay(one) { break scan }
                }
                role = role == .secret && k == ":" ? role : k == ":" || k == "=" ? role : .any; article = false; inPlace = inPlace && Self.and.contains(k) && !x.isMark; i += 1; continue
            }
            if !x.quoted {
                if k == "as" || k == "comme" || k == "en" && next?.key == "tant" {
                    i += k == "en" ? 3 : 1; var j = i; while j < end, Self.articles.contains(w[j].key) { j += 1 }
                    // "... sunflower as the password"
                    if j < end, Self.secretNames.contains(w[j].key) || w[j].key == "mot" { if var l = items.popLast() { l.role = .secret; items.append(l) }; i = j + (w[j].key == "mot" ? 3 : 1); continue }
                    if j < end, Self.names.contains(w[j].key) { if var l = items.popLast() { l.role = .name; items.append(l) }; i = j + 1; continue }
                    role = .name; article = false; inPlace = false; continue
                }
                if k == "press" || k == "hit" || k == "appuie" || k == "appuyer", let t = w[(i + 1)...].prefix(3).firstIndex(where: { ["tab", "tabulation"].contains($0.key) }) { i = t + 1; continue }
                if Self.opens.contains(k) { open = true; role = .any; article = false; inPlace = false; i += 1; continue }
                if Self.links.contains(k) { if k != "ce", items.isEmpty || k != "is" { open = open || k.hasSuffix("'s") || k == "its" || k == "c'est" || k == "cest" }; inPlace = false; i += 1; continue }
                // "Ana at example dot com"
                if ["dot", "point", "underscore", "dash", "tiret"].contains(next?.key ?? ""), i + 2 < end, !w[i + 2].isMark { let more = i + 3 < end && ["at", "arobase"].contains(w[i + 3].key); if !more { items.append(Item(words: Array(w[i...(i + 2)]), role: .name)); role = .any; i += 3; continue }; i += 2; continue }
                if let n = next, ["at", "arobase"].contains(n.key), let d = w[min(i + 2, end)..<min(i + 7, end)].firstIndex(where: { ["dot", "point"].contains($0.key) }), d + 1 < end { items.append(Item(words: Array(w[i...(d + 1)]), role: .name)); role = .any; i = d + 2; continue }
                if Self.places.contains(k) || x.raw == "à" || x.raw == "À" { inPlace = true; article = false; role = .any; i += 1; continue }
                if Self.smalls.contains(k) { i += 1; continue }
                if Self.articles.contains(k) { article = true; i += 1; continue }
                if Self.typing.contains(k), until == nil { if frame == .act, items.isEmpty { break scan }; if next == nil || next!.isMark { break scan }; i += 1; continue }
                if Self.verbs.contains(k) { break scan }
                if (k == "mot" || k == "mots") && next?.key == "de" || Self.judged.contains(k) {
                    way = way || !items.isEmpty; i += k.hasPrefix("mot") ? 3 : 1; role = .any; article = false
                    while i < end, Self.isLink(w[i]) || !w[i].isMark && !Self.isEnd(w[i]) && !Self.names.contains(w[i].key) { i += 1 }
                    continue
                }
                if !inPlace, Self.secretNames.contains(k) || Self.names.contains(k) {
                    let j = i + 1 < end && Self.isLink(w[i + 1]) ? i + 2 : i + 1
                    if j < end, !w[j].isMark, !Self.isEnd(w[j]) || j > i + 1 { role = Self.secretNames.contains(k) ? .secret : .name; article = false; i = j; continue }
                    way = way || !items.isEmpty; role = .any; article = false; i += 1; continue
                }
            }
            // What belongs together: up to a sign, a joining word or the next place.
            var j = i, words: [Word] = []
            while j < end, goes(on: j, words) { words.append(w[j]); j += 1; if words[0].quoted { break } }
            i = j
            if Self.isPhrase(words) { break scan }
            if inPlace { if !words.contains(where: { Self.isStrong($0.raw) }) { continue }; inPlace = false }
            if words[0].raw.contains(Shield.gone) { items.append(Item(words: [words[0]], role: .secret)); role = .any; continue }
            if Self.isWay(words) { way = way || !items.isEmpty; article = false
                // "with the account ana@example.com"
                role = .any; continue }
            if article, role == .any, !words.contains(where: { OneTime.isCoded($0.raw) }) { way = way || !items.isEmpty; article = false; continue }
            article = false
            if words.count == 1, Self.isMail(words[0].raw) { items.append(Item(words: words, role: .name)); role = .any; continue }
            if let m = words.first, words.count > 1, Self.isMail(m.raw) { items.append(Item(words: [m], role: .name)); words.removeFirst(); lone += 1 }
            // "ana Hunter2x9": a name and a password. "Hunter 2x9" can be one that was said in two pieces.
            else if words.count == 2, role == .any, Self.isStrong(words[1].raw), words[1].raw.count >= 5, words[0].raw.allSatisfy(\.isLowercase) || frame != .act { items.append(Item(words: [words[0]], role: .name)); words.removeFirst(); lone += 1 }
            unknown = true; items.append(Item(words: words, role: role)); role = .any
        }
        if unknown { isOpen = true }
        guard items.contains(where: { $0.role != .name }) else { return }
        // Without "with" or the like, it takes two values, or one that can be nothing else.
        guard open || lone > 0 || items.count >= 2 || items.contains(where: { $0.role == .secret || $0.isStrong }) else { return }
        if frame == .bare, items.count < 2, lone == 0 { return }
        if first == .name, items.count == 1 { return }
        var f = Self.secrets(items, way: way); names += f.names
        let coded = { (h: Hit) in items.contains { $0.range == h.range && $0.words.contains { Self.isStrong($0.raw) } } }
        if only { f.hits = f.hits.filter(coded) }
        if joins {
            let event = Self.event.firstMatch(in: joined, options: .anchored, range: NSRange(location: from < starts.count ? starts[from] : 0, length: joined.utf16.count - (from < starts.count ? starts[from] : 0))).map { !isWay(at: index($0.range.upperBound)) } == true
            let named = items.contains { $0.role == .secret || $0.role == .name && !event }
            if !named { if !event { looks += f.hits.filter { !coded($0) } }; f.hits = f.hits.filter(coded) }
        }
        sure += f.hits
    }
    /// "sign up for the race", "inscris-moi au tournoi"
    private static let event = rx("(?:for|to|au|aux|a la|a l'|a|pour)(?: (?:the|a|an|my|our|le|la|les|un|une|mon|ma))?")
    private func isWay(at i: Int) -> Bool { i < w.count && Self.isWay(w[i]) }
    /// The word at `j` still belongs to the value. "Soixante et onze" is one number.
    private func goes(on j: Int, _ words: [Word]) -> Bool {
        guard !w[j].isMark else { return false }; if words.isEmpty { return true }
        if w[j].key == "et", j + 1 < w.count, Self.numbers.contains(words.last!.key), Self.numbers.contains(w[j + 1].key) || w[j + 1].key == "onze" { return true }
        return !Self.isEnd(w[j]) && !w[j].quoted
    }
    /// An article or the like inside: part of a sentence. "Chute de neige" and a letter that was spelled out are not.
    private static func isPhrase(_ x: [Word]) -> Bool {
        let whole = x.count > 1 && !isWay(x[0]) && !verbs.contains(x[0].key)
        return x.contains { !$0.quoted && glue.contains(key($0.key)) && !(whole && (["de", "des", "du"].contains($0.key) || $0.raw.count == 1 && $0.raw == $0.raw.uppercased())) }
    }
    private static func isLink(_ x: Word) -> Bool { ["is", "est", "c'est", ":", "=", "it's"].contains(x.key) }
    private static func isEnd(_ x: Word) -> Bool { let k = key(x.key); return and.contains(k) || opens.contains(k) || places.contains(k) || links.contains(k) || x.raw == "à" || ["as", "comme", "please", "pls", "stp", "svp", "again", "instead", "plutot", "now", "maintenant", "twice", "when", "quand", "if", "si", "but", "mais", "merci", "thanks", "enter", "entree", "return", "press", "appuie", "click", "clique", "log", "sign", "connecte"].contains(k) }
    /// The first value is the name, unless it is the only one or can be nothing but a password.
    private static func secrets(_ all: [Item], way: Bool) -> (hits: [Hit], names: [NSRange]) {
        var items = all
        let open = items.indices.filter { items[$0].role == .any }, named = items.contains { $0.role == .name }, secret = items.contains { $0.role == .secret }
        if let f = open.first, items[f].words.count == 1, !items[f].words[0].quoted, secret || open.count > 1 || way && !items[f].isStrong,
           !(items[f].isStrong && !named && !open.dropFirst().contains(where: { items[$0].isStrong })) || secret { if !(named && open.count == 1 && !secret) { items[f].role = .name } }
        return (items.filter { $0.role != .name }.map(hit), items.filter { $0.role == .name }.map(\.range))
    }
    private static func hit(_ i: Item) -> Hit { Hit(range: i.range, unclear: i.words.count > 1, plain: !i.words.contains { OneTime.isCoded($0.raw) }) }

    // MARK: One field after the other
    /// "type ana, tab, sunflower, enter", "ana in the first box and sunflower in the second", "click the password field, type sunflower".
    private mutating func typed(acting: Bool) {
        struct Put { var item: Item, order: Int, into: Role }
        var puts: [Put] = [], i = 0, order = 0, field = Role.any, live = false, cells = false
        func role(_ from: Int) -> (Role, order: Int?, end: Int, isCell: Bool) {
            var j = from, r = Role.any, o: Int?, cell = false
            while j < w.count, j < from + 8, !w[j].isMark, !(j > from && (Self.typing.contains(w[j].key) || ["and", "then", "et", "puis"].contains(w[j].key))) {
                let k = Self.bareKey(w[j].key)
                if Self.secretNames.contains(k) && !["key", "cle", "code"].contains(k) || k == "passe" || k == "lock" && j + 1 < w.count && w[j + 1].key == "screen" { r = .secret } else if r == .any, Self.names.contains(k) { r = .name }
                if ["first", "premier", "premiere", "1st"].contains(k) { o = 0 } else if ["second", "seconde", "other", "next", "last", "deuxieme", "autre", "dernier", "derniere", "suivant", "2nd"].contains(k) { o = 1 }
                if ["cell", "cells", "column", "row", "line", "sheet", "slide", "paragraph", "search", "recherche", "cellule", "colonne", "ligne", "tableau", "chat", "note", "notes", "title", "titre"].contains(k) { cell = true }
                j += 1
            }
            return (r, o, j, cell)
        }
        while i < w.count {
            let x = w[i], k = x.isMark ? x.key : Self.bareKey(x.key), next = i + 1 < w.count ? w[i + 1] : nil
            if x.isMark { if k == "." || k == "?" { live = false }; if k == ":", field == .secret { live = true }; i += 1; continue }
            if !x.quoted {
                if k == "tab" || k == "tabulation" || (k == "next" || k == "other" || k == "suivant") && ["field", "box", "one"].contains(next?.key ?? "") || k == "champ" && next?.key == "suivant" { if live || !puts.isEmpty { order += 1; live = true; field = .any }; i += next.map { ["field", "box", "one", "suivant"].contains($0.key) } == true ? 2 : 1; continue }
                if Self.opens.contains(k), live { i += 1; continue }
                if ["click", "clique", "cliquer", "select", "selectionne", "focus", "go", "va", "move", "jump", "passe"].contains(k) {
                    let r = role(i + 1); if r.0 != .any || r.order != nil { if r.0 != .any { field = r.0 } else if r.order == 1 { order += 1; field = .any }; live = false; i = r.end; continue }
                }
                if ["in", "into", "dans", "on", "sur", "find", "to", "where", "at", "la"].contains(k) {
                    let r = role(i + 1); if r.0 != .any, !live || i == 0 || !Self.typing.contains(w[i - 1].key) || k == "in" && ["the", "my"].contains(next?.key ?? "") { field = r.0; live = false; i += 1; while i < r.end, !Self.typing.contains(w[i].key) { i += 1 }; continue }
                    if r.order == 1, !live { order = max(order + 1, 1); i = r.end; continue }
                    if k == "in", i > 0, Self.typing.contains(w[i - 1].key) { i += 1; continue }
                    if !live { i += 1; continue }
                }
                if Self.secretNames.contains(k), ["field", "box", "input"].contains(next?.key ?? "") { field = .secret; i += 2; live = next != nil; continue }
                if ["press", "hit", "appuie", "appuyer", "submit", "valide", "then", "puis", "and", "et", "um", "uh", "euh"].contains(k) { if !["then", "puis", "and", "et", "um", "uh", "euh"].contains(k) { live = false }; i += 1; continue }
                if ["enter", "entree", "return", "entre"].contains(k), next == nil || next!.isMark || ["and", "et", "then", "puis", "key"].contains(next!.key) { i += 1; continue }
                if Self.typing.contains(k) { live = true; i += 1; if i < w.count, ["in", "down"].contains(w[i].key) { i += 1 }; continue }
                if Self.articles.contains(k), live { i += 1; cells = cells || !(i < w.count && OneTime.isCoded(w[i].raw)); continue }
            }
            var j = i, words: [Word] = []
            while j < w.count, goes(on: j, words) { words.append(w[j]); j += 1; if words[0].quoted { break } }
            // "marc goes in the first box"
            var p = j; while p < w.count, ["goes", "go", "va", "vont"].contains(w[p].key) { p += 1 }
            let into = p < w.count && ["in", "into", "dans", "where", "on", "sur", "at"].contains(w[p].key) ? role(p + 1) : nil
            if live || into?.order != nil || into.map({ $0.0 == .secret && ["in", "into", "dans"].contains(w[p].key) }) == true {
                let isOrder = !x.quoted && Self.verbs.contains(k) || Self.isPhrase(words) || into?.isCell == true
                if isOrder { cells = cells || into?.isCell == true; if !words.isEmpty, live { live = false } }
                else if !(words[0].raw.contains(Shield.gone)), !(Self.isWay(words) && !(order > 0 && !(words.count == 1 && OneTime.isOrdinary(words[0].raw)))) {
                    let r = into?.0 == .name ? Role.name : into?.0 == .secret ? .secret : field, o = into?.order ?? (puts.last.map { $0.order == order && live ? order + (acting ? 1 : 0) : order } ?? order)
                    // "ana Hunter2x9" and an address are never one thing.
                    let isName = r == .name || words.count == 1 && Self.isMail(words[0].raw)
                    puts.append(Put(item: Item(words: words, role: isName ? .name : r), order: o, into: r)); if into != nil { field = .any; live = false }
                }
            }
            if field == .secret, !live { field = .any }
            i = into.map { max(j, $0.end) } ?? j
            if i == j, j < w.count, ["with", "avec"].contains(w[j].key) { i += 1 }
        }
        guard !puts.isEmpty else { return }
        let last = puts[puts.count - 1].item.range.upperBound
        // The sentence may go on with "in the password field".
        if ns.substring(from: last).trimmingCharacters(in: CharacterSet.whitespaces.union(.punctuationCharacters)).isEmpty, !puts.contains(where: { $0.item.words.contains { Self.settings.contains($0.key) } }) { mayLand = true }
        let secret = puts.filter { $0.item.role == .secret }, later = puts.filter { $0.order > 0 && $0.item.role == .any }, named = puts.contains { $0.item.role == .name }
        if !secret.isEmpty { sure += secret.map { Self.hit($0.item) } }
        else if !later.isEmpty {
            let h = later.filter { !($0.item.words.count == 1 && OneTime.isAmountOrBrand($0.item.words[0].raw)) }.map { Self.hit($0.item) }
            if acting, !cells { sure += h } else { looks += h }
        } else if acting, named, let v = puts.first(where: { $0.item.role == .any }), !cells { sure.append(Self.hit(v.item)) }
        else if acting { sure += puts.filter { $0.item.role == .any && $0.item.isStrong }.map { Self.hit($0.item) } }
        here += puts.filter { $0.item.role != .name }.prefix(1).map { Self.hit($0.item) }
        // The cursor is in the password field: what is typed first goes there, whatever it looks like.
        if let f = puts.first, f.item.role == .name { here = [] }
    }

    // MARK: A new password, and one with a sign behind its name
    private mutating func changed() {
        for m in Self.all(Self.change, joined) {
            var i = index(m.range.upperBound)
            for _ in 0..<2 {
                guard i < w.count, !w[i].isMark else { return }
                var j = i, words: [Word] = []; while j < w.count, !w[j].isMark, words.isEmpty || !Self.isEnd(w[j]) && w[j].key != "a" && !w[j].quoted { words.append(w[j]); j += 1; if words[0].quoted { break } }
                let k = Self.bareKey(words[0].key)
                guard words[0].quoted || Self.isStrong(words[0].raw) || words.count == 1 && !Self.isWay(words[0]) && !Self.verbs.contains(k) && !Self.glue.contains(k) && !["expire", "netflix", "stronger", "longer", "later"].contains(k) else { return }
                sure.append(Self.hit(Item(words: words, role: .secret)))
                guard j < w.count, ["to", "a", "into", "par", "with", "by", "en"].contains(w[j].key) else { return }; i = j + 1
            }
        }
    }
    private static let change = rx0("(?<!\\S)(?:change|set|reset|update|make|replace|switch|modifie|reinitialise|remplace|mets|definis|changer)(?: \\S+){0,4}? (?:password|passcode|passphrase|mot de passe|mdp)(?: (?:for|on|of|pour|du|sur) [^ ]+)? (?:to|with|as|from|by|avec|par|en|a|de|:) ")
    /// {"password": "..."} and password=...&
    private static let pair = try! NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}])[\"'“”]?(pass[ _-]?word|passwd|pwd|pass|pw|mdp|mot[ _-]?de[ _-]?passe|passphrase|passcode|secret|pin|api[_-]?key|token)[\"'“”]?\\s*(=|:|=>)\\s*(?:\"([^\"\\n]{1,200})\"|'([^'\\n]{1,200})'|“([^”\\n]{1,200})”|([^\\s\"'“”,;&{}\\[\\]]{2,200}))", options: .caseInsensitive)
    private mutating func keyed(_ t: String) {
        for m in Self.all(Self.pair, t) {
            let whole = ns.substring(with: m.range), r = (3...6).lazy.map { m.range(at: $0) }.first { $0.location != NSNotFound }!, v = ns.substring(with: r)
            // "password: required" in a sentence is `OneTime`'s to judge.
            guard ns.substring(with: m.range(at: 2)) == "=" || "\"'“”".contains(whole.first!), v != Shield.gone, !["string", "null", "true", "false", "nil", "undefined"].contains(v.lowercased()) else { continue }
            sure.append(Hit(range: r, plain: !OneTime.isCoded(v))); data.append(m.range)
        }
    }

    // MARK: Said around it
    private static let arriving = rx("(?:open|go to|find|on|at|ouvre|va sur|trouve|sur)(?: \\S+){0,3}? (?:log ?in|sign ?in|sign ?up|connexion|identification|inscription)")
    /// "Go to the login page and enter marc and pumpkin": two bare words right after it.
    private static let entering = rx("(?:log ?in|sign ?in|connexion|identification)(?: (?:page|screen|form|site|ecran|formulaire))?(?: ,)? (?:and|then|and then|et|puis|et puis) (?:enter|put in|put|type|use|entre|mets|tape|utilise)")
    /// Words about getting in somewhere.
    private static let access = rx("unlock|username|user name|identifiant|utilisateur|wifi|wi fi|hotspot|vault|coffre|lock screen|deverrouille|deverrouiller")
    /// What a code or a key is for.
    private static let lock = rx("(?:phone|iphone|ipad|laptop|computer|alarm|safe|door|garage|gate|padlock|locker|router|tel|telephone|portable|ordi|ordinateur|alarme|porte|portail|cadenas)")
    /// "the key is ...", "the pin for the garage app is ...", "le secret c'est ...", "and the other thing is ..."
    private static let label = rx("(secret(?: part| word| phrase)?|pin(?: code| number)?|(?<!postal |zip |area |error |promo |status |country |source |discount |booking |dress |qr |bar |product )code(?: word)?|key(?:word| phrase)?|passkey|combination|combo|cle|(?:other|second) (?:thing|one|part|bit|word)|rest|reste|autre|answer|reponse)((?: (?!is |est |c'est |: |= |\\. |, )\\S+){0,6}?) (?:is|est|c'est|:|=|write|put|type|enter|ecris|mets|tape)")
    private mutating func value(at from: Int, plain: Bool, digits: Bool = false) {
        var i = from; while i < w.count, w[i].key == ":" || ["just", "it's", "c'est", "um", "uh", "euh", "in"].contains(w[i].key) { i += 1 }
        var j = i, words: [Word] = []; while j < w.count, goes(on: j, words) { words.append(w[j]); j += 1; if words[0].quoted { break } }
        guard !words.isEmpty, !words[0].raw.contains(Shield.gone) else { return }
        let r = Item(words: words, role: .secret).range; guard !names.contains(where: { NSIntersectionRange($0, r).length > 0 }) else { return }
        let spoken = words.count >= 3 && words.allSatisfy { Self.numbers.contains($0.key) || $0.raw.allSatisfy(\.isNumber) }, number = words.count <= 2 && words.allSatisfy { $0.raw.allSatisfy(\.isNumber) } && words.reduce(0) { $0 + $1.raw.count } >= 4
        if digits && (spoken || number) || words.contains(where: { Self.isStrong($0.raw) }) || plain && words.count <= 4 && !Self.isPhrase(words) && !Self.isWay(words) && !Self.verbs.contains(words[0].key) && !number { sure.append(Self.hit(Item(words: words, role: .secret))) }
    }
    private mutating func labels(access: Bool) {
        let form = Self.fillsIn.firstMatch(in: joined, range: NSRange(location: 0, length: joined.utf16.count)) != nil
        for m in Self.all(Self.label, joined) {
            let l = (joined as NSString).substring(with: m.range(at: 1)), loose = ["other", "second", "rest", "reste", "autre", "answer", "reponse"].contains { l.hasPrefix($0) }
            let isPin = l.hasPrefix("pin"), isSecret = l.hasPrefix("secret"), opens = !Self.all(Self.lock, (joined as NSString).substring(with: m.range) + " ").isEmpty
            guard access || isPin || isSecret || !loose && opens else { continue }
            value(at: index(m.range.upperBound), plain: access || isSecret && form, digits: !loose)
        }
        for m in Self.all(Self.direct, joined) { value(at: index(m.range.upperBound), plain: false, digits: true) }
        if access { for m in Self.all(Self.entry, joined) { value(at: index(m.range.upperBound), plain: true, digits: true) } }
        for m in Self.all(Self.reset, joined) { value(at: index(m.range.upperBound), plain: true) }
    }
    private static let fillsIn = rx("\(fills)(?: \\S+){0,3}? (?:form|formulaire)")
    private static let reset = rx("(?:reset|change|update)(?: \\S+){0,3}? (?:login|log in)(?: \\S+){0,3}? , (?:set|make|change) it to")
    private mutating func opened() {
        for m in Self.all(Self.opener, joined) {
            let a = index(m.range(at: 1).location), words = Array(w[a..<index(m.range(at: 1).upperBound)]).filter { !$0.isMark && !["um", "uh", "so", "and", "euh", "alors"].contains($0.key) }
            if !words.isEmpty, !Self.isPhrase(words), !Self.isWay(words), !Self.verbs.contains(words[0].key) { sure.append(Self.hit(Item(words: words, role: .secret))) }
        }
    }
    /// "zoom host key 660218", "secret Qu1llfeather"
    private static let direct = rx("(?:host key|meeting key|secret|pin code|access code|entry code|door code|code secret|code pin|code d'acces)")
    /// "to unlock the vault put in ember willow", "pour entrer c'est soleil couchant", "my new one should be ..."
    private static let entry = rx("(?:unlock|open the vault|get in|get into|log in|deverrouiller|entrer|ouvrir)(?: \\S+){0,3}? (?:put in|type in|type|enter|c'est|it's|tape|mets)|(?:new|nouveau|nouvelle)(?: one)? (?:should be|will be|is|sera|est|c'est)")
    /// "juniper is the one for the parents portal", "dragon biscuit gets you in"
    private static let opener = rx("((?:[^ .,;:]+ ){1,3}?)(?:gets? (?:you|me|us) in(?:to)?|(?:is|are) what (?:gets|lets) (?:you|me|us) in(?:to)?|is the one for (?:the|my)(?: \\S+){0,2}? (?:portal|site|website|login|account|wifi|vault)|c'est ce (?:quil|qu'il|que) (?:\\S+ ){0,2}?pour (?:ouvrir|entrer|se connecter|deverrouiller))")
    /// "when it asks, type sunflower". It may ask for something else: "when it asks for my name".
    private static let asking = rx("(?:when|where|once|if|quand|lorsque) (?:it|they|he|il|ca|on|asked|prompted)(?: (?:te|me|you))?(?: (?:asks?|prompts?|wants?|demande|demandent|needs?))?(?: (?:you|me|it|le|for it))?(?! (?:for|to|if|about|pour|si|mon|ma|le|la) )")
    private static let asksIt = rx("(?:asks?|prompts?|wants?|demande|demandent|asked|prompted)(?: (?:you|me))?(?! (?:for|to|if|about|pour|si|which|what|mon|ma|le|la|un|une) )")
    private mutating func asked() {
        guard first(Self.asking) != nil, first(Self.asksIt) != nil else { return }
        for i in w.indices where !w[i].isMark && (Self.typing.contains(w[i].key) || ["use", "utilise", "give", "say", "donne"].contains(w[i].key)) && !(["enter", "entree"].contains(w[i].key) && i > 0 && ["hit", "press"].contains(w[i - 1].key)) { value(at: i + 1, plain: true, digits: true) }
    }
    /// In words about getting in somewhere, a word of letters and digits behind "with", "try", "is" and the like is no name of a thing.
    private static let before = set("with avec use using utilise try essaie essaye enter type put tape mets write ecris it is c'est est to from by par sera be not first key secret code : / = , - then puis and et or ou take prends")
    private static let naming = set("as comme username user identifiant utilisateur login name nom pseudo account compte email mail")
    private mutating func coded(access: Bool) {
        for i in w.indices where !w[i].isMark && !w[i].quoted && Self.isStrong(w[i].raw) && w[i].raw.count >= 6 && !w[i].raw.contains(Shield.gone) && !w[i].raw.contains("&") {
            let x = w[i].raw, prev = i > 0 ? w[i - 1].key : "", over = i > 1 ? w[i - 2].key : ""
            guard x.range(of: "\\.\\p{L}[\\p{L}0-9]{1,4}$", options: .regularExpression) == nil, !Self.naming.contains(prev), !(["is", "est", ":", "=", "c'est"].contains(prev) && Self.naming.contains(over)), !names.contains(where: { NSIntersectionRange($0, w[i].range).length > 0 }) else { continue }
            // "sam.orwick / thunderpants9"
            let pair = prev == "/" && i > 1 && !w[i - 2].isMark && !Self.isWay(w[i - 2])
            if pair || access && (Self.before.contains(prev) || i == 0) { sure.append(Hit(range: w[i].range)) }
        }
    }

    /// "Mets un minuteur de 10 minutes", "put the volume at 40": set, not typed.
    private static let settings = set("minuteur minuterie timer alarm alarme reveil reminder rappel volume son luminosite brightness musique music")

    // MARK: Not finished yet
    private static let begun = rx0("^(?:(?:ok|okay|so|um|uh|euh|alors|please) )*(?:use|using|try|with|take|utilise|utiliser|essaie|prends|avec) ")
    private mutating func turning() {
        guard w.count <= 8 else { return }
        if let m = Self.begun.firstMatch(in: joined, range: NSRange(location: 0, length: joined.utf16.count)) {
            let rest = w[index(m.range.upperBound)...].filter { !$0.isMark }
            if (1...4).contains(rest.count), !rest.contains(where: { Self.isWay($0) }) { mayTurn = true }
        }
        // Nothing but a word or a quote, perhaps with "is my" behind it.
        var some = w.filter { !$0.isMark }; while let l = some.last, some.count > 1, ["is", "the", "my", "est", "le", "mon", "as", "comme", "c'est", "for", "pour"].contains(l.key) { some.removeLast() }
        if (1...3).contains(some.count), !some.contains(where: { !$0.quoted && (Self.isWay($0) || Self.verbs.contains($0.key) || Self.typing.contains($0.key)) }) { mayTurn = true }
    }
}
