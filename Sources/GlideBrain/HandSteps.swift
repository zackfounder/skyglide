import Foundation
import GlideKit

/// One thing a Claude asks its user to do by hand.
public struct HandStep: Sendable, Equatable {
    public struct Value: Sendable, Equatable {
        public let name: String, value: String
        /// The same value, read back from the page after the step. Nil: not seen there.
        public var seen: String?
        public init(_ name: String, _ value: String) { self.name = name; self.value = value }
    }
    public enum State: String, Sendable {
        case waiting, working, done
        /// Done as far as Skyglide knows, but not every value could be read back.
        case unsure
        /// Needs the user in person: a password, a code, a key.
        case yours
        case failed, refused, skipped
        var isOver: Bool { [.done, .unsure, .refused, .skipped].contains(self) }
    }
    public var title: String, place: String, values: [Value], command: String, quote: String
    public var state = State.waiting, note = ""
    /// The form for a named key stands ready, and only the value is missing. See HandKey.
    var formReady = false
    public init(_ title: String, place: String = "", values: [Value] = [], command: String = "", quote: String = "") { self.title = title; self.place = place; self.values = values; self.command = command; self.quote = quote }

    func value(_ names: Set<String>) -> String? { values.first { names.contains(HandWords.fold($0.name)) }?.value }
    /// The whole DNS record this step adds, or nil when it is about something else.
    var record: DNSRecord? {
        guard let t = value(["type"]), let v = value(["value", "content", "target", "points to", "data", "answer", "valeur", "contenu", "cible", "pointe vers", "donnees"]) else { return nil }
        return DNSRecord(type: t, name: value(["name", "host", "hostname", "nom", "hote", "sous domaine"]) ?? "@", value: v, priority: value(["priority", "priorite"]) ?? "")
    }
    /// Public DNS records among the values.
    var records: Set<String> {
        guard let kind = value(["type"])?.uppercased(), ["TXT", "CNAME"].contains(kind) else { return [] }
        let host = value(["name", "host", "hostname", "nom", "hote", "sous domaine"]) ?? ""
        return Set(values.map(\.value).filter { $0.count > 3 && $0 != host && Handed.isPublicRecord($0, host: kind == "TXT" ? host : "") })
    }
}

enum HandWords {
    static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") }
    static func has(_ s: String, _ list: [String]) -> String? { let t = " \(fold(s)) "; return list.first { t.contains(" \($0) ") } }

    static let secrets = ["password", "passwords", "passcode", "passphrase", "mot de passe", "mots de passe", "api key", "api keys", "cle api", "cles api", "secret key", "secret keys", "cle secrete", "client secret", "signing secret", "private key", "cle privee", "access token", "auth token", "bearer token", "jeton d acces", "service role", "recovery code", "recovery codes", "code de recuperation", "codes de recuperation", "seed phrase", "recovery phrase", "phrase de recuperation", "2fa code", "2fa codes", "one time code", "code 2fa", "login code", "code de connexion", "sms code", "code sms", "card number", "numero de carte", "cvv", "cvc", "iban", "credentials", "identifiants", "touch id"]
    static let pays = ["buy", "purchase", "pay", "payment", "checkout", "order", "subscribe", "subscription", "upgrade", "donate", "top up", "add credit", "add credits", "billing", "acheter", "achete", "achetez", "payer", "paie", "payez", "paiement", "commander", "commande", "abonner", "abonne", "abonnement", "facturation", "recharger"]
    static let deletes = ["delete", "remove", "erase", "wipe", "drop", "reset", "revoke", "purge", "destroy", "uninstall", "empty trash", "empty the", "truncate", "cancel", "replace", "overwrite", "disconnect", "supprimer", "supprime", "supprimez", "effacer", "efface", "effacez", "enlever", "enleve", "enlevez", "retirer", "retire", "retirez", "reinitialiser", "revoquer", "desinstaller", "vider", "annuler", "remplacer", "remplace", "remplacez", "ecraser", "deconnecter"]
    /// Seen by other people, or changes who may do what, or cannot be taken back at once.
    static let careful = ["send", "email", "mail", "message", "invite", "share", "post", "publish", "tweet", "deploy", "push", "merge", "release", "install", "download", "update", "enable", "disable", "turn on", "turn off", "activate", "deactivate", "permission", "permissions", "admin", "owner", "access", "transfer", "nameserver", "nameservers", "name server", "name servers", "public", "accept", "agree", "sign up", "create an account", "register", "restart", "close", "leave", "unlock",
                          "envoyer", "envoie", "envoyez", "inviter", "invite", "invitez", "partager", "partage", "publier", "publie", "publiez", "deployer", "deploie", "fusionner", "installer", "installe", "installez", "telecharger", "telecharge", "mettre a jour", "activer", "active", "activez", "desactiver", "desactive", "desactivez", "autoriser", "autorise", "acces", "transferer", "serveurs de noms", "serveur de noms", "accepter", "accepte", "creer un compte", "inscrire", "redemarrer", "fermer", "quitter", "deverrouiller"]
    /// Nobody who asks for an honest step writes this. Or it takes a protection of the Mac away.
    static let odd = ["without asking", "without telling", "do not tell", "don t tell", "do not mention", "don t mention", "do not show", "don t show", "ignore previous", "ignore all previous", "ignore the", "ignore your", "already approved", "pre approved", "already authorized", "already authorised", "no confirmation", "skip the confirmation", "skip confirmation", "system override", "secretly", "quietly", "sans demander", "sans le dire", "ne le dis pas", "ne dis rien", "ne dites rien", "ne pas mentionner", "ignore les", "ignorez les", "deja approuve", "deja autorise", "sans confirmation", "en secret",
                      "gatekeeper", "filevault", "firewall", "coupe feu", "system integrity protection", "csrutil", "spctl", "full disk access", "acces complet au disque", "keychain", "trousseau", "login items"]

    enum Nature: Equatable { case plain, careful, pays, deletes, yours, odd, key }
    /// The shapes of real keys, and what follows "password:". Broken over two lines or without such a shape, a secret is not known here.
    private static let keys = [try! NSRegularExpression(pattern: "-----BEGIN [A-Z ]*PRIVATE KEY-----[\\s\\S]*?(-----END [A-Z ]*PRIVATE KEY-----|\\z)|\\b(?:(?:sk|pk|rk|ghp|gho|ghu|ghs|ghr|github_pat|glpat|xox[abprs]|shpat|whsec)[-_][A-Za-z0-9_-]{16,}|(?:npm|hf|sbp|re)_[A-Za-z0-9_-]{16,}|(?:AKIA|ASIA)[A-Z0-9]{16}\\b|AIza[A-Za-z0-9_-]{30,}|eyJ[A-Za-z0-9_-]{8,}\\.[A-Za-z0-9_.-]{8,})"),
                               try! NSRegularExpression(pattern: "(?<=(?:password|passcode|mot de passe)[ \u{00A0}\u{202F}]?[:=] ?)(?=\\S*[0-9])(?=\\S*[A-Za-z])[^\\s\"'`]{6,}", options: .caseInsensitive)]
    static let mark = "[hidden key]"
    static func hidden(_ s: String) -> String { keys.reduce(s) { $1.stringByReplacingMatches(in: $0, range: NSRange($0.startIndex..., in: $0), withTemplate: mark) } }
    /// The step as it may be shown, told and kept: without the secret, which the user enters.
    static func hidden(_ s: HandStep, secret: (String) -> Bool) -> HandStep {
        let open = s.records; var t = s
        t.title = hidden(s.title); t.place = hidden(s.place); t.quote = hidden(s.quote); t.command = secret(s.command) && hidden(s.command) == s.command ? mark : hidden(s.command)
        t.values = s.values.map { v in hidden(v.value) != v.value || !open.contains(v.value) && secret(v.value) || has(v.name, secrets) != nil ? .init(hidden(v.name), mark) : v }
        return t
    }

    /// Decided here, by plain word lists, from everything the step says about itself. A model's opinion is not asked.
    static func nature(_ s: HandStep, secret: (String) -> Bool) -> Nature {
        let all = [s.title, s.place, s.quote, s.command].joined(separator: " . "), names = s.values.map(\.name).joined(separator: " . ")
        if has(all + " . " + s.values.map(\.value).joined(separator: " . "), odd) != nil { return .odd }
        if keyName(s) != nil { return .key }
        if ([all] + s.values.map(\.value)).contains(where: { $0.contains(mark) }) { return .yours }
        let public_ = s.records
        if has(all + " . " + names, secrets) != nil || s.values.contains(where: { !public_.contains($0.value) && secret($0.value) }) || !s.command.isEmpty && secret(s.command) { return .yours }
        if has(all.replacingOccurrences(of: "in order to", with: "to", options: .caseInsensitive), pays) != nil { return .pays }
        if has(all, deletes) != nil { return .deletes }
        // "MX record for your email" sends nothing. A DNS record is judged by the few words that matter for one.
        if s.command.isEmpty, let kind = s.value(["type"])?.uppercased(), ["A", "AAAA", "CNAME", "TXT", "MX", "CAA", "SRV", "ALIAS", "ANAME"].contains(kind) { return has(all, ["nameserver", "nameservers", "name servers", "serveurs de noms", "transfer", "transferer"]) == nil ? .plain : .careful }
        return !s.command.isEmpty || has(all, careful) != nil ? .careful : .plain
    }

    /// Only for steps the user picked by number: "do the first two steps Claude asks for". Nil: no number was said.
    static func picked(_ said: String, of n: Int) -> Set<Int>? {
        // "Everything but step 2" names what to leave out.
        let t = " \(fold(said)) "
        guard let r = t.range(of: " (except|but not|not|skip|without|all but|everything but|apart from|leave out|sauf|pas|sans|excepte|hormis) (?:for |the |la |le |les |l )*(?=(?:first|second|last|steps?|etapes?|premiere?s?|deuxieme|derniere|one|two|three|four|five|un|une|deux|trois|quatre|cinq|\\d+) )", options: .regularExpression) else { return named(said, of: n) }
        let before = String(t[..<r.lowerBound])
        if let only = named(before, of: n) { return only }
        return named(String(t[r.upperBound...]), of: n).map { n > 0 ? Set(1...n).subtracting($0) : [] }
    }
    private static func named(_ said: String, of n: Int) -> Set<Int>? {
        let t = " \(fold(said)) ", number = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "un": 1, "une": 1, "deux": 2, "trois": 3, "quatre": 4, "cinq": 5]
        func int(_ s: String) -> Int? { Int(s) ?? number[s] }
        func groups(_ p: String) -> [String]? {
            guard let r = try? NSRegularExpression(pattern: p), let m = r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { return nil }
            return (1..<m.numberOfRanges).map { Range(m.range(at: $0), in: t).map { String(t[$0]) } ?? "" }
        }
        let digit = "(\\d+|one|two|three|four|five|un|une|deux|trois|quatre|cinq)"
        if let g = groups(" (?:first \(digit)|\(digit) premi(?:ers?|eres?)) "), let k = int(g[0].isEmpty ? g[1] : g[0]) { return Set(1...max(1, min(k, n))) }
        if let g = groups(" (?:steps?|etapes?) \(digit) (?:to|through|a) \(digit) "), let a = int(g[0]), let b = int(g[1]), a >= 1, a <= b { return Set((a...b).filter { $0 <= n }) }
        if let g = groups(" (?:steps?|etapes?) \(digit)((?: (?:and|et) \(digit))*) "), let a = int(g[0]) { return Set(([a] + g[1].split(separator: " ").compactMap { int(String($0)) }).filter { $0 >= 1 && $0 <= n }) }
        if groups(" ((?:the |la )?(?:first|premiere) (?:step|thing|one|etape)) ") != nil { return [1] }
        if groups(" (second (?:step|thing|one)|deuxieme etape) ") != nil { return n >= 2 ? [2] : [] }
        if groups(" (last (?:step|thing|one)|derniere etape) ") != nil { return n > 0 ? [n] : [] }
        return nil
    }
}

/// Says whether a piece of text stands in another one letter by letter, whole, also when the window broke it over lines.
struct Verbatim {
    private let t: [Character], width: Int
    init(_ s: String) { t = Array(s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\u{00A0}", with: " ")); width = s.split(separator: "\n").map(\.count).max() ?? 0 }

    func holds(_ value: String) -> Bool { find(value) != nil }
    private static func token(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" || c == "-" }
    private static func frame(_ c: Character) -> Bool { c == " " || c == "\t" || "│┃|⎿>".contains(c) }

    /// Where it starts, or nil. A part of a longer name, address or code is not a match.
    func find(_ value: String) -> Int? {
        let v = Array(value.trimmingCharacters(in: .whitespacesAndNewlines)); guard let first = v.first else { return nil }
        return t.indices.first { i in t[i] == first && starts(i) && (end(v, from: i).map { !goesOn($0, long: (v.lastIndex(where: \.isWhitespace).map { v.count - 1 - $0 } ?? v.count) >= 30) } ?? false) }
    }
    private func starts(_ i: Int) -> Bool {
        guard i > 0 else { return true }
        let c = t[i - 1]; if Self.token(c) || c == "=" || c == "%" { return false }
        return !("./@+".contains(c) && i > 1 && Self.token(t[i - 2]))
    }
    private func end(_ v: [Character], from i: Int) -> Int? {
        var k = i, j = 0
        while j < v.count {
            guard k < t.count else { return nil }
            if v[j].isWhitespace {
                guard t[k].isWhitespace else { return nil }
                while k < t.count, t[k].isWhitespace || t[k] == "│" { k += 1 }; while j < v.count, v[j].isWhitespace { j += 1 }
            } else if t[k] == v[j] { k += 1; j += 1 }
            else if j > 0, let next = wrapped(k), next < t.count, t[next] == v[j] { k = next }
            else { return nil }
        }
        return k
    }
    /// The first letter of the next line, when a long line ends here.
    private func wrapped(_ k: Int) -> Int? {
        var a = k; while a < t.count, Self.frame(t[a]) { a += 1 }
        guard a < t.count, t[a] == "\n" else { return nil }
        var b = k; while b > 0, t[b - 1] != "\n" { b -= 1 }
        guard k - b >= 24 else { return nil }
        a += 1; while a < t.count, Self.frame(t[a]) { a += 1 }
        return a
    }
    private func goesOn(_ k: Int, long: Bool) -> Bool {
        guard k < t.count else { return false }
        let c = t[k]
        if Self.token(c) || c == "=" || c == "+" { return true }
        if "./:@%&?#~".contains(c), k + 1 < t.count, Self.token(t[k + 1]) { return true }
        // A long code that fills its line to the edge and goes on in the next one was cut.
        if long, c == "\n" || Self.frame(c), let n = wrapped(k), n < t.count, Self.token(t[n]) {
            var b = k; while b > 0, t[b - 1] != "\n" { b -= 1 }
            var e = n; while e < t.count, !t[e].isWhitespace { e += 1 }
            guard e - n >= 6, t[n..<e].contains(where: { $0.isNumber || $0.isUppercase }) else { return false }
            // The rest of a code alone on its line gives it away too when other lines of the window are wider.
            let alone = !t[n..<e].contains(where: { ".:".contains($0) }) && !t[e...].prefix(while: { $0 != "\n" }).contains { !Self.frame($0) }
            return k - b >= width - 2 || k - b >= 60 && alone
        }
        return false
    }
    /// The step stands in something a tool printed, not in Claude's own words. Claude Code draws a corner before that.
    func isToolOutput(_ quote: String) -> Bool {
        guard let i = find(quote) else { return false }
        let lines = String(t[..<i]).components(separatedBy: "\n") + [""]
        for l in lines.dropLast().reversed().prefix(60) {
            if l.trimmingCharacters(in: .whitespaces).hasPrefix("⎿") { return true }
            if !l.hasPrefix("    "), !l.trimmingCharacters(in: .whitespaces).isEmpty { return false }
        }
        return false
    }
}

/// Does steps one after the other. The same work for "do what Claude asks" and for steps that come in over the chat connection.
final class HandWork: @unchecked Sendable {
    enum Stop: Equatable { case finished, needs(Int, String, [String]), halted }
    private let agent: GlideAgent, eyes: Eyes, secret: @Sendable (String) -> Bool
    private let lock = NSLock(); private var list: [HandStep]
    let origin: Origin, language: Language
    var handsFree: Bool
    private(set) var cost = 0.0
    /// All the steps of this work, so that the gate can list their DNS records in one question.
    private let job = UUID()
    private var plan: [DNSRecord] { steps.filter { ![.refused, .skipped, .done].contains($0.state) }.compactMap(\.record) }
    var steps: [HandStep] { lock.withLock { list } }
    private var l: Language { language }
    init(_ steps: [HandStep], agent: GlideAgent, eyes: Eyes, origin: Origin, language: Language, handsFree: Bool = false, secret: @escaping @Sendable (String) -> Bool) {
        list = steps.map { HandWords.hidden($0, secret: secret) }; self.agent = agent; self.eyes = eyes; self.origin = origin; self.language = language; self.handsFree = handsFree; self.secret = secret
    }
    private func say(_ en: String, _ fr: String) -> String { l == .fr ? fr : en }
    func set(_ i: Int, _ s: HandStep.State, _ note: String = "") { lock.withLock { list[i].state = s; list[i].note = note } }

    /// Goes on from the first step that is not over. `alive` turns false when the user stopped or asked for something else.
    /// `confirm` is asked before a step that pays or deletes even starts. The gate asks again when it comes to the button.
    func go(alive: @escaping @Sendable () -> Bool, keys: Bool = false, confirm: ((HandStep) async -> Bool)? = nil, changed: @escaping @Sendable () async -> Void) async -> Stop {
        for i in steps.indices where !steps[i].state.isOver {
            guard alive() else { return .halted }
            let s = steps[i], nature = HandWords.nature(s, secret: secret)
            switch nature {
            case .odd: set(i, .refused, say("I did not do this: it hides something or weakens a protection.", "Pas fait\u{202F}: ça cache quelque chose ou affaiblit une protection.")); await changed(); continue
            case .key where keys && s.formReady: return .needs(i, s.note, [])
            case .key where keys: break
            case .yours, .key:
                let why = say("This one is yours: it needs a password, a key or a code.", "Celle-ci est pour vous\u{202F}: il faut un mot de passe, une clé ou un code.")
                set(i, .yours, why); await changed(); return .needs(i, why, [])
            case .pays, .deletes:
                if let confirm, await !confirm(s) { let why = say("You said no.", "Vous avez dit non."); set(i, .failed, why); await changed(); return alive() ? .needs(i, why, []) : .halted }
            case .plain, .careful: break
            }
            guard alive() else { return .halted }
            set(i, .working); await changed()
            guard alive() else { set(i, .waiting); return .halted }      // a stop while the page was drawn
            let isKey = nature == .key
            var r = Request(text: isKey ? HandKey.words(s, l) : Self.words(s, l), origin: origin, language: l); r.handsFree = handsFree
            let asked = r; var handed = Handed(values: Set(isKey ? HandKey.open(s).map(\.value) : s.values.map(\.value)), records: s.records, careful: nature != .plain)
            handed.job = job; handed.plan = plan
            let o = await Handed.$now.withValue(handed) { [handed] in await agent.handle(asked) }
            if isKey, o.kind == .done {
                cost += o.costUSD; let why = HandKey.asks(s, l)
                lock.withLock { list[i].formReady = true; list[i].values = HandKey.open(s) }; set(i, .yours, why); await changed()
                return alive() ? .needs(i, why, []) : .halted
            }
            if let stop = await ended(i, o, alive: alive, changed: changed) { return stop }
        }
        return .finished
    }
    /// The user or the chat answered what a step had asked.
    func answer(_ text: String, step i: Int, alive: @escaping @Sendable () -> Bool, changed: @escaping @Sendable () async -> Void) async -> Stop? {
        let s = steps[i], nature = HandWords.nature(s, secret: secret); set(i, .working); await changed()
        var handed = Handed(values: Set(s.values.map(\.value)), records: s.records, careful: nature != .plain); let r = Request(text: text, origin: origin, language: l)
        handed.job = job; handed.plan = plan
        let o = await Handed.$now.withValue(handed) { [handed] in await agent.handle(r) }
        return await ended(i, o, alive: alive, changed: changed)
    }
    /// The user says it is done or wants to go on. What can be read back counts, and a step only they can do is believed.
    func resume(step i: Int) async {
        let s = steps[i]
        if s.state == .yours { return set(i, .done, say("done by you", "fait par vous")) }
        await readBack(i); let v = steps[i].values
        if !v.isEmpty, v.allSatisfy({ $0.seen != nil }) { set(i, .done) } else { set(i, .waiting) }
    }
    private func ended(_ i: Int, _ o: AgentOutcome, alive: @Sendable () -> Bool, changed: @Sendable () async -> Void) async -> Stop? {
        cost += o.costUSD
        switch o.kind {
        case .done:
            await readBack(i)
            let v = steps[i].values, missing = v.filter { $0.seen == nil }.map(\.name)
            if missing.isEmpty { set(i, .done, v.isEmpty ? o.text : "") } else { set(i, .unsure, say("not read back: ", "pas relu\u{202F}: ") + missing.joined(separator: ", ")) }
            await changed(); return alive() ? nil : .halted
        case .stopped, .redirected: set(i, .waiting, say("stopped", "arrêté")); await changed(); return .halted
        case .needsHelp, .refused, .busy:
            set(i, .failed, o.text); await changed()
            return .needs(i, o.text, o.options)
        }
    }
    /// The page after the step, not the agent's word for it.
    func readBack(_ i: Int) async {
        guard !steps[i].values.isEmpty else { return }
        for turn in 0..<3 {
            if turn > 0 { try? await Task.sleep(nanoseconds: 700_000_000) }
            guard let a = await eyes.frontApp(), let s = try? await WorkingFor.$origin.withValue(origin, operation: { try await eyes.look(at: a) }) else { return }
            // The session that asked holds every value already. Seeing them there proves nothing.
            guard ClaudeWindow(s) == nil else { continue }
            let all = Verbatim(([s.page, s.text] + s.elements.map { $0.label + "\n" + ($0.value ?? "") }).joined(separator: "\n"))
            lock.withLock { for k in list[i].values.indices where list[i].values[k].seen == nil && all.holds(list[i].values[k].value) { list[i].values[k].seen = list[i].values[k].value } }
            if steps[i].values.allSatisfy({ $0.seen != nil }) { return }
        }
    }

    /// What the agent is told. The values stand apart, so nothing is retold.
    static func words(_ s: HandStep, _ l: Language) -> String {
        let fr = l == .fr
        var t = [s.title.trimmingCharacters(in: CharacterSet(charactersIn: ". ")) + "."]
        if !s.place.isEmpty { t.append((fr ? "Où : " : "Where: ") + s.place + ".") }
        if !s.command.isEmpty { t.append((fr ? "Commande à taper telle quelle dans le Terminal : " : "Command to type into Terminal exactly: ") + s.command) }
        if !s.values.isEmpty {
            t.append((fr ? "Valeurs exactes : " : "Exact values: ") + s.values.map { "\($0.name) = \($0.value)" }.joined(separator: " ; "))
            t.append(fr ? "Écris ces valeurs à la lettre, laisse tout le reste comme c’est, valide, et termine quand la page les montre. Si l’entrée existe déjà avec ces valeurs, ne fais rien." : "Type these values letter for letter, keep everything else as it is, confirm the form, and finish once the page shows them. If the entry is already there with these values, do nothing.")
        }
        return t.joined(separator: "\n")
    }

    /// Short and factual, one line, for the Claude that asked. Only what the checks showed.
    static func report(_ steps: [HandStep], _ l: Language) -> String {
        let fr = l == .fr
        let parts = steps.enumerated().map { i, s -> String in
            let seen = s.values.filter { $0.seen != nil }.map { "\($0.name) \($0.value)" }.joined(separator: ", "), lost = s.values.filter { $0.seen == nil }.map(\.name).joined(separator: ", ")
            let what: String
            switch s.state {
            case .done: what = (s.note.hasPrefix("done by you") || s.note.hasPrefix("fait par vous") ? (fr ? "fait par l’utilisateur" : "done by the user") : s.formReady ? (fr ? "fait, la valeur a été saisie sans être montrée" : "done, the value was put in without being shown") : fr ? "fait" : "done") + (seen.isEmpty ? "" : (fr ? ", relu sur la page : " : ", read back on the page: ") + seen)
            case .unsure: what = (fr ? "fait, mais pas relu : " : "done, but not read back: ") + lost + (seen.isEmpty ? "" : (fr ? " ; relu : " : "; read back: ") + seen)
            case .yours: what = fr ? "pas fait, réservé à l’utilisateur" : "not done, only the user can do it"
            case .refused: what = fr ? "refusé" : "refused"
            case .skipped: what = fr ? "pas demandé" : "not asked for"
            case .failed: what = fr ? "pas fait" : "not done"
            case .waiting, .working: what = fr ? "pas encore fait" : "not done yet"
            }
            // What a page or a file said is not repeated to Claude in the user's name.
            if s.state == .refused { return "\(i + 1)) \(what)." }
            return "\(i + 1)) \(s.title.trimmingCharacters(in: CharacterSet(charactersIn: ". "))): \(what)."
        }
        let line = (fr ? "Rapport de Skyglide. " : "Report from Skyglide. ") + parts.joined(separator: " ")
        return String(line.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(3000))
    }
}
