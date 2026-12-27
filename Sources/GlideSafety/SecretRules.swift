import Foundation
import GlideKit
import Security

/// Reads who signed a running app. Behind a protocol, so tests need no real one.
public protocol Signatures: Sendable {
    /// The requirement macOS itself uses to tell this app from any other, only when its signature is whole right now.
    func requirement(of pid: Int32) -> String?
    func satisfies(_ requirement: String, pid: Int32) -> Bool
}
public struct CodeSignatures: Signatures {
    public init() {}
    private func code(_ pid: Int32) -> SecCode? { var c: SecCode?; return SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid: pid] as CFDictionary, [], &c) == errSecSuccess ? c : nil }
    public func requirement(of pid: Int32) -> String? {
        guard let c = code(pid), SecCodeCheckValidity(c, [], nil) == errSecSuccess else { return nil }
        var s: SecStaticCode?, r: SecRequirement?, t: CFString?
        guard SecCodeCopyStaticCode(c, [], &s) == errSecSuccess, let s, SecCodeCopyDesignatedRequirement(s, [], &r) == errSecSuccess, let r, SecRequirementCopyString(r, [], &t) == errSecSuccess, let t = t as String?, satisfies(t, pid: pid) else { return nil }
        return t
    }
    public func satisfies(_ requirement: String, pid: Int32) -> Bool {
        var r: SecRequirement?
        guard let c = code(pid), SecRequirementCreateWithString(requirement as CFString, [], &r) == errSecSuccess, let r else { return false }
        return SecCodeCheckValidity(c, [], r) == errSecSuccess
    }
}

/// A sentence in the language of the request.
func pick(_ l: Language, _ en: String, _ fr: String) -> String { l == .fr ? fr : en }

/// What may be stored, where it may go and which words ask for it. Nothing here looks at a screen or a model's words to say yes.
public enum SecretRules {
    // MARK: Storing
    static let nameShape = "^[\\p{L}\\p{N}][\\p{L}\\p{N} _.'’-]{0,39}$"
    static let cards = ["card", "carte", "cb", "visa", "mastercard", "amex", "american express", "cvv", "cvc", "cvc2", "cryptogramme", "iban", "rib", "bic", "compte bancaire", "bank account", "account number", "numero de compte"], banks = ["bank", "banks", "banque", "banques", "banking", "bancaire", "bnp", "paribas", "hsbc", "barclays", "natwest", "santander", "lydia", "sumeria"]
    static let coins = ["wallet", "seed", "seed phrase", "recovery phrase", "phrase de recuperation", "mnemonic", "mnemonique", "bitcoin", "ethereum", "solana", "crypto", "metamask", "phantom", "ledger", "trezor", "portefeuille", "private key hex", "xprv", "wif"]
    static let codes = ["otp", "otpauth", "one time", "usage unique", "2fa", "totp", "passcode", "authenticator", "backup code", "backup codes", "recovery code", "recovery codes", "recovery key", "verification code", "security code", "code de securite", "code de verification", "code de validation", "code de confirmation", "code de recuperation", "codes de recuperation", "code de secours", "codes de secours", "sms code", "code sms", "pin", "code pin", "pin code"]
    /// Opens everything else, so it belongs in no second place.
    static let masters = ["master password", "master key", "mot de passe maitre", "mot de passe principal", "mots de passe maitre"]
    /// Names of banks, wallets and password managers. The plain words among them name ordinary things too.
    static let vaults = Array(AppPolicy.vaultNames.subtracting(["passwords", "mots de passe", "cartes"]))
    static let people = ["mom", "mum", "mother", "dad", "father", "brother", "sister", "friend", "wife", "husband", "boss", "colleague", "coworker", "girlfriend", "boyfriend", "his", "her", "their", "maman", "papa", "mere", "pere", "frere", "soeur", "ami", "amie", "copain", "copine", "mari", "femme", "collegue", "patron"]

    /// Why this may not be stored, or nil. Kind, and never with the value in it.
    public static func refusal(name: String, value: SecretBytes, _ l: Language) -> String? {
        if let r = refusal(name: name, l) { return r }
        if let r = refusal(value: value, l) { return r }
        // Shorter ones could not be hidden reliably wherever they turn up.
        if (value.text() ?? "").filter({ !$0.isWhitespace }).count < 8 { return pick(l, "This is shorter than 8 characters. I could not hide it safely everywhere, so I don’t keep it.", "C’est plus court que 8 caractères. Je ne pourrais pas le masquer partout, donc je ne le garde pas.") }
        return nil
    }
    /// What no value may look like, neither one to keep nor one to use once.
    static func refusal(value: SecretBytes, _ l: Language) -> String? {
        guard value.count <= 4096, let t = value.text() else { return pick(l, "This is too long to keep here.", "C’est trop long pour être gardé ici.") }
        let solid = t.filter { !$0.isWhitespace }
        if hasCard(t) || isIBAN(solid) { return card(l) }
        if t.lowercased().contains("otpauth") { return code(l) }
        if isPhrase(t) || isWalletKey(solid) { return coin(l) }
        // Nothing tells such an API key from the private key of a wallet, so it says why.
        if solid.range(of: "^[0-9a-fA-F]{64}$", options: .regularExpression) != nil { return pick(l, "64 signs from 0 to 9 and A to F are also what the private key of a wallet looks like, and I can’t tell the two apart. So I don’t keep this one, even if it is an ordinary API key.", "64 signes de 0 à 9 et de A à F, c’est aussi la forme de la clé privée d’un portefeuille, et je ne peux pas les distinguer. Je ne garde donc pas celle-ci, même si c’est une clé d’API ordinaire.") }
        if areCodes(t) { return code(l) }
        if solid.count <= 8, !solid.isEmpty, solid.allSatisfy(\.isNumber) { return code(l) }
        return nil
    }
    static func refusal(name: String, _ l: Language) -> String? {
        let f = Fold(name)
        guard name.range(of: nameShape, options: .regularExpression) != nil, !f.tokens.isEmpty, !f.deceptive, name.lowercased() != "password" else { return pick(l, "Give it a short name with letters and numbers, such as “Vercel password”.", "Donnez-lui un nom court avec des lettres et des chiffres, comme « mot de passe Vercel ».") }
        if Shield.looksLikeKey(name) { return pick(l, "That looks like the key itself. Give it a name instead.", "Cela ressemble à la clé elle-même. Donnez-lui plutôt un nom.") }
        if f.hasAny(masters) { return pick(l, "I don’t keep a master password. It opens everything else, so it is safest in your head or on paper.", "Je ne garde pas de mot de passe principal. Il ouvre tout le reste : votre mémoire ou le papier sont plus sûrs.") }
        if f.hasAny(cards) || f.hasAny(banks) { return card(l) }
        if f.hasAny(coins) { return coin(l) }
        if f.hasAny(codes) { return code(l) }
        if f.hasAny(vaults) { return pick(l, "I stay out of banks, wallets and password managers, so I don’t keep this.", "Je ne touche pas aux banques, aux portefeuilles ni aux gestionnaires de mots de passe, donc je ne garde pas cela.") }
        if f.hasAny(people) { return pick(l, "I only keep your own passwords. Someone else’s belong to them.", "Je ne garde que vos propres mots de passe. Ceux des autres leur appartiennent.") }
        return nil
    }
    private static func card(_ l: Language) -> String { pick(l, "I don’t keep cards or bank details. Your bank’s app or Apple Pay is the right place.", "Je ne garde ni cartes ni données bancaires. L’app de votre banque ou Apple Pay est faite pour cela.") }
    private static func coin(_ l: Language) -> String { pick(l, "I don’t keep recovery phrases or wallet keys. They are safest on paper.", "Je ne garde ni phrases de récupération ni clés de portefeuille. Le papier est plus sûr.") }
    private static func code(_ l: Language) -> String { pick(l, "I don’t keep PINs or one time codes. They only work because nobody stores them.", "Je ne garde ni codes PIN ni codes à usage unique. Ils ne protègent que si personne ne les garde.") }
    static func isCard(_ s: String) -> Bool { let d = s.filter { $0 != "-" && $0 != "." }; return d.allSatisfy { ("0"..."9").contains($0) } && Secrets.luhn(d.compactMap(\.wholeNumberValue)) }
    /// A card number at the start of a word, also with its date and code beside it or among other words.
    static func hasCard(_ t: String) -> Bool {
        if isCard(t.filter { !$0.isWhitespace }) { return true }
        // One word with letters in it is a key: some have long numbers inside that pass the sum of a card by chance.
        guard t.contains(where: \.isWhitespace) || !t.contains(where: \.isLetter) else { return false }
        if Secrets.find(in: t) == .card { return true }
        for r in Secrets.hits(numbers, t) {
            let g = r.split { !$0.isNumber }.map { $0.compactMap(\.wholeNumberValue) }
            for i in g.indices { var d: [Int] = []; for x in g[i...] { d += x; if d.count > 19 { break }; if Secrets.luhn(d) { return true } } }
        }
        return false
    }
    private static let numbers = Secrets.regex("(?<![A-Za-z0-9])[3-6][0-9]{3,18}(?:[ .\\-/]{1,3}[0-9]{1,6}){0,12}(?![0-9A-Za-z])")
    /// 12 to 24 plain words, whatever capitals, commas or numbers stand around them.
    static func isPhrase(_ t: String) -> Bool {
        guard t.allSatisfy({ $0.isLetter || $0.isNumber || $0.isWhitespace || ".,;:()-|/#•*\"'".contains($0) }) else { return false }
        let all = t.split { !$0.isLetter && !$0.isNumber }, words = all.filter { $0.allSatisfy(\.isLetter) }, rest = all.filter { !$0.allSatisfy(\.isLetter) }
        guard [12, 15, 18, 20, 21, 24, 25, 33].contains(words.count), words.allSatisfy({ (3...8).contains($0.count) }) else { return false }
        // The only numbers are those that count the words.
        return rest.isEmpty || rest.count == words.count && rest.enumerated().allSatisfy { Int($0.element) == $0.offset + 1 }
    }
    /// Kinds of private keys of wallets that their shape gives away.
    static func isWalletKey(_ s: String) -> Bool { s.range(of: "^(?:0x[0-9a-fA-F]{64}|[5KL][1-9A-HJ-NP-Za-km-z]{50,51}|[a-zA-Z]prv[1-9A-HJ-NP-Za-km-z]{90,}|nsec1[a-z0-9]{50,}|6P[1-9A-HJ-NP-Za-km-z]{56}|[1-9A-HJ-NP-Za-km-z]{87,88})$", options: .regularExpression) != nil }
    /// Several short codes of the same shape, as sites give them out to get back into an account.
    static func areCodes(_ t: String) -> Bool {
        let all = t.split { $0.isWhitespace || ",;".contains($0) }.filter { !($0.hasSuffix(".") || $0.hasSuffix(")")) }.map { $0.filter { $0 != "-" } }
        guard all.count >= 4, let n = all.first?.count, (4...12).contains(n) else { return false }
        return all.allSatisfy { $0.count == n && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } } && all.contains { $0.contains(where: \.isNumber) }
    }
    static func isIBAN(_ s: String) -> Bool {
        let u = s.uppercased(); guard u.range(of: "^[A-Z]{2}[0-9]{2}[A-Z0-9]{11,30}$", options: .regularExpression) != nil else { return false }
        return (u.dropFirst(4) + u.prefix(4)).reduce(0) { r, c in let v = Int(String(c), radix: 36)!; return (v > 9 ? r * 100 + v : r * 10 + v) % 97 } == 1
    }

    // MARK: Asking
    static let using: Set<String> = ["log", "login", "sign", "signin", "connect", "fill", "put", "enter", "use", "add", "type", "set", "insert", "paste", "unlock", "connecte", "connecter", "connectez", "connexion", "identifie", "remplis", "remplir", "remplissez", "mets", "mettre", "mettez", "entre", "entrer", "entrez", "saisis", "saisir", "utilise", "utiliser", "utilisez", "ajoute", "ajouter", "ajoutez", "colle", "coller", "tape", "taper"]
    static let saving: Set<String> = ["save", "keep", "store", "remember", "take", "put", "enregistre", "enregistrer", "enregistrez", "garde", "garder", "gardez", "sauvegarde", "sauvegarder", "stocke", "stocker", "retiens", "mets"]
    static let things: Set<String> = ["key", "keys", "token", "secret", "password", "credential", "credentials", "cle", "cles", "jeton", "passe", "mdp"]
    private static let plain: Set<String> = ["key", "api", "password", "passe", "mot", "de", "mdp", "cle", "du", "la", "le", "my", "mon", "ma", "the", "token", "jeton", "secret", "login", "account", "compte", "for", "pour", "of"]
    static func telling(_ name: String) -> Set<String> { Set(Fold(name).tokens).subtracting(plain) }
    /// "vercel" of "app.vercel.com": what people call a site.
    static func label(_ p: SecretPlace) -> Set<String> {
        switch p {
        case .host(let h): let s = h.split(separator: ".").map(String.init), n = s.count > 2 && s[s.count - 2].count <= 3 && s.last!.count == 2 ? 3 : 2; return s.count >= n ? [s[s.count - n]] : []
        case .app(_, let n, _): return Set(Fold(n).tokens)
        }
    }
    /// The words are the user's own, said or typed now: not a routine, a chat, a Claude session or the open microphone.
    static func isOwn(_ r: Request) -> Bool { switch r.origin { case .voice, .typed: return !r.handsFree && Handed.now == nil; default: return false } }
    /// The user's own newest words ask to use this very value.
    static func asks(_ r: Request, for e: SecretItem, among all: [SecretItem], at place: SecretPlace) -> Bool {
        func close(_ e: SecretItem, _ w: Set<String>) -> Bool {
            !telling(e.name).isDisjoint(with: w) || e.places.contains { !label($0).isEmpty && label($0).isSubset(of: w) } || !label(place).isEmpty && label(place).isSubset(of: w) && e.places.contains(place)
        }
        return Intent.said(r, about: telling(e.name).union(using).union(things)) { w in
            guard !w.isDisjoint(with: using) else { return false }
            // A key can go into a field that shows it, so "add a project on Vercel" is not enough: the words have to speak of a key.
            if e.kind == .key, w.isDisjoint(with: things.union(["api", "variable", "variables", "env", "environment", "environnement"])) { return false }
            let n = telling(e.name)
            if !n.isEmpty, n.isSubset(of: w) { return true }
            // Said less exactly, but only one can be meant.
            return close(e, w) && all.filter { close($0, w) }.count == 1
        }
    }
    /// "Copy", and also "Show and copy", "Click to copy" or "Cliquer pour copier".
    static func saysCopy(_ t: String, orShare: Bool = true) -> Bool { [Fold(t), Fold(t, label: true)].contains { f in !copying.isDisjoint(with: f.tokens) || orShare && !sharing.isDisjoint(with: f.tokens) || f.hasAny(["presse papier", "presse papiers"]) } }
    private static let copying: Set<String> = ["copy", "copies", "copied", "copying", "copier", "copie", "copiez", "copiee", "clipboard"]
    private static let sharing: Set<String> = ["cut", "duplicate", "couper", "coupe", "coupez", "dupliquer", "share", "partager", "partagez", "partage", "export", "exporter", "exportez"]
    /// The step puts in what lies on the clipboard.
    static func pastes(_ a: Action, _ s: Snapshot?) -> Bool {
        func says(_ t: String) -> Bool { [Fold(t), Fold(t, label: true)].contains { f in !pasting.isDisjoint(with: f.tokens) || f.hasAny(["from clipboard", "from the clipboard", "du presse papier", "du presse papiers", "le presse papier", "le presse papiers"]) } }
        switch a {
        case .key(let k): return RiskAssessor.parse(k).map { $0.mods.contains("cmd") && $0.key == "v" || $0.mods.contains("shift") && $0.key == "insert" } ?? false
        case .menu(let p): return p.last.map(says) ?? false
        case .press(let id): return s?.elements.first { $0.id == id }.map { says($0.said) } ?? false
        case .point(let t): return t.kind != .drag && t.ends.contains { $0.words.contains(where: says) }
        default: return false
        }
    }
    private static let pasting: Set<String> = ["paste", "pastes", "pasting", "coller", "colle", "collez"]
    /// The step takes text out of a window: Copy, Cut, Share, or dragging something that is hidden.
    static func carries(_ a: Action, _ s: Snapshot?) -> Bool {
        func says(_ t: String) -> Bool { saysCopy(t) }
        switch a {
        // Control K cuts a line in every text field of the Mac, for Control Y.
        case .key(let k): return RiskAssessor.parse(k).map { $0.mods.contains("cmd") && ["c", "x"].contains($0.key) || $0.mods == ["ctrl"] && $0.key == "k" } ?? false
        case .menu(let p): return p.last.map(says) ?? false
        case .press(let id): return s?.elements.first { $0.id == id }.map { says($0.said) } ?? false
        case .point(let t): return t.kind == .drag ? t.ends.first?.words.contains { $0.contains(Shield.gone) } ?? false : t.ends.contains { $0.words.contains(where: says) }
        default: return false
        }
    }
    /// The model tries to write what it only knows as hidden.
    /// What a step would write into a field for a password.
    static func intoSecret(_ a: Action, _ s: Snapshot?) -> String? {
        switch a { case .setText(let e, let t), .appendText(let e, let t), .replaceText(let e, _, let t): s?.elements.first { $0.id == e }.flatMap { Secrets.isSecureField(role: $0.axRole, label: $0.label) ? t : nil }; default: nil }
    }
    static func writesGone(_ a: Action) -> Bool { switch a { case .setText(_, let t), .appendText(_, let t), .replaceText(_, _, let t): t.contains(Shield.gone); default: false } }
    static func asksToSave(_ r: Request) -> Bool { Intent.said(r, about: saving.union(things)) { !$0.isDisjoint(with: saving) && !$0.isDisjoint(with: things) } }
    static func speaksOf(_ r: Request) -> Bool { !Set(([r.text] + r.before).flatMap { Fold($0).tokens }).isDisjoint(with: things.union(["login", "log", "sign", "connecte", "connexion"])) }

    // MARK: Places
    /// The browsers whose word about their own address was checked, each by its maker's signature.
    static let browsers = [
        "com.apple.Safari": "identifier \"com.apple.Safari\" and anchor apple",
        "com.google.Chrome": "identifier \"com.google.Chrome\" and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = EQHXZ8M8AV",
        "com.mirror-browser": "identifier \"com.mirror-browser\" and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = Z895KMMM67",
    ]
    static let talking = ["mail.google.com", "outlook.live.com", "outlook.office.com", "mail.proton.me", "mail.yahoo.com", "web.whatsapp.com", "app.slack.com", "discord.com", "web.telegram.org", "messenger.com", "teams.microsoft.com", "chatgpt.com", "claude.ai", "gemini.google.com", "x.com", "twitter.com", "linkedin.com", "facebook.com", "instagram.com", "reddit.com", "threads.net", "bsky.app", "tiktok.com", "youtube.com", "pastebin.com"]
    /// What a stored password or key is never put into. The names a password or an API key itself goes by are left out of the common list.
    static let neverFields = Secrets.fields.filter { !["password", "passwd", "pwd", "passphrase", "mot de passe", "mdp", "api key", "cle api", "secret", "secret key", "private key", "cle privee"].contains($0) } + ["one time password", "usage unique", "one time", "code de validation", "code de confirmation", "confirmation code", "validation code", "login code", "sms code", "code sms", "recovery code", "recovery codes", "recovery key", "backup code", "backup codes", "code de recuperation", "code de secours", "mnemonic", "2fa", "totp", "master password", "mot de passe maitre", "mot de passe principal", "cvv", "cvc", "cvc2", "card number", "numero de carte", "card", "carte", "iban", "pin", "code pin", "pin code", "otp", "one time code", "verification code", "code de verification", "security code", "code de securite", "authentication code", "seed phrase", "recovery phrase", "phrase de recuperation"]
    static let openFields = ["search", "rechercher", "recherche", "comment", "commentaire", "message", "reply", "repondre", "chat", "post", "title", "titre", "description", "note", "notes", "bio", "feedback", "prompt", "ask", "subject", "objet", "address and search bar"]

    enum Judged: Equatable { case yes(SecretPlace), no(String) }
    /// The place a field is at, by what the browser or macOS says, or why it is no place for a stored value.
    /// `once`: for a password the user gave for this one request. It may also go into a page from this very Mac, and into a page inside an app, because the user was looking at that very app: the caller checks that.
    static func place(_ s: SecretSpot, policy: AppPolicy, signatures: Signatures, once: Bool = false, _ l: Language) -> Judged {
        func site(_ u: String) -> String? { SecretPlace.host(of: u) ?? (once ? SecretPlace.local(u) : nil) }
        if policy.rule(for: s.app) == .block { return .no(pick(l, "\(s.app.name) is blocked, so I don’t touch it.", "\(s.app.name) est bloqué, je n’y touche pas.")) }
        if Surface.isBrowser(s.app) {
            guard let r = browsers.first(where: { $0.key.caseInsensitiveCompare(s.app.bundleID) == .orderedSame })?.value, signatures.satisfies(r, pid: s.app.pid) else {
                return .no(pick(l, "I can only be sure of the page’s address in Safari, Chrome and Strawberry. Please fill this in yourself.", "Je ne suis sûr de l’adresse de la page que dans Safari, Chrome et Strawberry. Remplissez ce champ vous-même.")) }
            guard s.isWeb, let first = s.pages.first else { return .no(pick(l, "This field belongs to the browser, not to a page. I don’t put a password or key there.", "Ce champ est au navigateur, pas à une page. Je n’y mets ni mot de passe ni clé.")) }
            guard let host = site(first) else { return .no(pick(l, "This page has no plain https address, so I don’t fill anything in here.", "Cette page n’a pas une adresse https simple, je n’y remplis rien.")) }
            guard s.pages.allSatisfy({ site($0) == host }) else { return .no(pick(l, "This field belongs to another site inside the page. Please fill it in yourself if you trust it.", "Ce champ vient d’un autre site inséré dans la page. Remplissez-le vous-même si vous lui faites confiance.")) }
            if policy.blocksHost(host) { return .no(pick(l, "\(host) is a bank or a password manager. I stay out of those.", "\(host) est une banque ou un gestionnaire de mots de passe. Je n’y touche pas.")) }
            return .yes(.host(host))
        }
        // An app that shows web pages inside does not say reliably which one.
        guard !s.isWeb || once else { return .no(pick(l, "This is a page inside \(s.app.name). I only fill pages in a browser.", "C’est une page dans \(s.app.name). Je ne remplis que les pages d’un navigateur.")) }
        if Surface.starts(s.app, Surface.terminals + Surface.chatApps + Surface.mailApps) { return .no(pick(l, "Anything put into \(s.app.name) can be shown or sent on. Please do this part yourself.", "Ce qui est mis dans \(s.app.name) peut être affiché ou envoyé. Faites cette partie vous-même.")) }
        guard let sign = signatures.requirement(of: s.app.pid) else { return .no(pick(l, "\(s.app.name) has no valid signature, so I can’t be sure what it is.", "\(s.app.name) n’a pas de signature valide, je ne peux pas être sûr de ce que c’est.")) }
        if s.isWeb {
            guard let first = s.pages.first, let host = site(first), s.pages.allSatisfy({ site($0) == host }) else { return .no(pick(l, "This page has no plain https address, or belongs to several sites, so I don’t fill anything in here.", "Cette page n’a pas une adresse https simple, ou vient de plusieurs sites, je n’y remplis rien.")) }
            if policy.blocksHost(host) { return .no(pick(l, "\(host) is a bank or a password manager. I stay out of those.", "\(host) est une banque ou un gestionnaire de mots de passe. Je n’y touche pas.")) }
            return .yes(.host(host))
        }
        return .yes(.app(bundleID: s.app.bundleID, name: s.app.name, signature: sign))
    }
    /// Why the field itself is wrong for this kind of value, or nil.
    static func wrongField(_ s: SecretSpot, _ kind: SecretKind, _ place: SecretPlace, _ l: Language) -> String? {
        let f = Fold(s.label)
        guard Surface.editable.contains(s.role) || s.role == "AXSecureTextField" else { return pick(l, "That is not a field to write in.", "Ce n’est pas un champ où écrire.") }
        if f.hasAny(neverFields) { return pick(l, "I don’t fill in cards, PINs or one time codes. Please do that part yourself.", "Je ne remplis ni cartes, ni codes PIN, ni codes à usage unique. Faites cette partie vous-même.") }
        if s.isSecure { return nil }
        if kind == .password { return pick(l, "This field would show your password in plain sight, so I left it empty.", "Ce champ afficherait votre mot de passe en clair, je l’ai laissé vide.") }
        var open = s.role == "AXSearchField" || f.hasAny(openFields)
        if case .host(let h) = place, talking.contains(where: { h == $0 || h.hasSuffix("." + $0) }) { open = true }
        return open ? pick(l, "What is written in this field can be searched, posted or sent. I don’t put a key there.", "Ce qui est écrit dans ce champ peut être recherché, publié ou envoyé. Je n’y mets pas de clé.") : nil
    }
}
