import Foundation
import GlideKit

/// Finds a password that the user gave along with a request, such as "log in with username ana and password 3hI", and takes it out of the words.
/// Pure text work on this Mac. It would rather leave a sentence alone than take a word out of it that is no password, but where the end of a password is not clear it takes all of it out and says so.
enum OneTime {
    struct Found: Equatable {
        enum Trouble: Equatable { case unclear, two }
        /// The request with `Shield.gone` where the password stood.
        let text: String
        /// Nil when there is trouble.
        let value: String?
        /// The words name more than one field for the same password: "into both fields", "and confirm it".
        let both: Bool
        /// The very same word also stands there as the name: "username admin, password admin". That one stays, and says nothing about the password.
        let isName: Bool
        let trouble: Trouble?
        /// Without quotes, digits or signs. Only then can it also be the name of something saved, as in "mot de passe netflix".
        let isPlain: Bool
    }

    /// `question`: what Skyglide asked right before, if anything.
    /// `page`: whether what is in front asks for a password, for words that do not say so themselves.
    static func read(_ t: String, question: String = "", page: PageAsk = .none) -> Found? {
        guard t.utf8.count <= 20_000 else { return nil }
        var hits = spots(t)
        if hits.isEmpty, page != .none { let h = joined(LoginWords(t).on(page), []); if !h.isEmpty { return found(t, h) } }
        if hits.isEmpty, asksForOne(question), let h = answer(t) { hits = [h] } else { guard !hits.isEmpty, isForAField(t, hits) || !LoginWords(t).sure.isEmpty && Set(Fold(t).tokens).isDisjoint(with: written) else { return nil } }
        return found(t, hits)
    }
    /// Something in these words may be a password, whatever they are about. Used while the user still talks, when leaving out costs nothing.
    /// The user is still talking and a password may be on its way or already there: "log in as ana with Hunter2x9", and only then "as the password".
    /// A verb of logging in or filling in and a word that looks like one is enough. Numbers of up to three digits, times and dates beside a verb of filling in are not: "set the volume to 50".
    static func mayBecomeOne(_ t: String, more: Bool = true, page: PageAsk? = nil) -> Bool {
        guard t.utf8.count <= 20_000 else { return true }
        let l = LoginWords(t); if l.isOpen || more && l.mayTurn || !(page.map(l.on) ?? l.looks + l.forms).isEmpty { return true }
        if more, l.mayLand, page != PageAsk.none { return true }
        let logs = first(login, t) != nil; if logs, !pairs(t, loose: true).isEmpty { return true }
        // Any talk of a password, and any word of letters and digits, can turn out to be about one.
        if first(rxNoun, t) != nil || first(turning, t) != nil { return true }
        if t.split(whereSeparator: { $0.isWhitespace || "\"“”«»,;()/|".contains($0) }).contains(where: { let w = String($0); return w.count >= 6 && w.contains(where: \.isNumber) && w.contains(where: \.isLetter) && !isAmount(w) && !isAddress(w) && !isBrand(w) }) { return true }
        guard logs || !Set(Fold(t).tokens).isDisjoint(with: filling) else { return false }
        return t.split(whereSeparator: { $0.isWhitespace || "\"“”«»,;()".contains($0) }).contains { w in
            let w = w.trimmingCharacters(in: CharacterSet(charactersIn: ".:?'’")); return isCoded(w) && w != Shield.gone && !isOrdinary(w) && !isBrand(w) && !isAddress(w) && (logs || !isAmount(w))
        }
    }
    private static let turning = rx("(?:^|\\s)(?:with|use|using|avec|utilise)\\s+\\S+\\s+(?:as|comme)(?:\\s+(?:the|my|le|mon|mot|mot de))?\\s*$")
    /// The words alone cannot tell: "type hello, tab, world". Then it takes a look at the page.
    static func needsLook(_ t: String) -> Bool { guard t.utf8.count <= 20_000, !t.contains(Shield.gone), spots(t).isEmpty else { return false }; let l = LoginWords(t); return !l.looks.isEmpty || !l.forms.isEmpty || !l.here.isEmpty }
    static func mayLand(_ t: String) -> Bool { LoginWords(t).mayLand }
    private static func joined(_ a: [Hit], _ b: [Hit]) -> [Hit] {
        var out = b
        for h in a {
            guard let i = out.firstIndex(where: { NSIntersectionRange($0.range, h.range).length > 0 }) else { out.append(h); continue }
            // The longer of two readings, so that no piece stays behind.
            if h.range.length > out[i].range.length, NSUnionRange(out[i].range, h.range) == h.range { out[i] = h; out = out.enumerated().filter { $0.offset == i || NSIntersectionRange($0.element.range, h.range).length == 0 }.map(\.element) }
        }
        return out.sorted { $0.range.location < $1.range.location }
    }
    static func isAmountOrBrand(_ w: String) -> Bool { isAmount(w) || isBrand(w) }
    static func mayHold(_ t: String, question: String = "") -> Bool { !spots(t).isEmpty || asksForOne(question) && answer(t) != nil }
    /// Skyglide asked for a password, so a bare word may be one.
    static func asksForOne(_ q: String) -> Bool { !q.isEmpty && first(asking, q) != nil }

    // MARK: Places
    struct Hit { var range: NSRange, unclear = false, plain = false }
    private static let q = "[\"“”„«»]\\s?([^\"“”„«»\\n]{1,200}?)\\s?[\"“”»«]|(?<![\\p{L}\\p{N}])['‘]([^'‘’\\n]{1,200})['’](?![\\p{L}\\p{N}])|`([^`\\n]{1,200})`"
    private static let word = "(?:pass[ -]?words?|pass[ -]?codes?|pass[ -]?phrases?|passwd|pwd|mots?\\s+de\\s+passe|mdp)"
    private static let noun = "(?<![\\p{L}\\p{N}_-])\(word)(?![\\p{L}\\p{N}_])"
    private static let whose = "(?:\\s+(?:for|of|on|pour|de|du|sur)\\s+[^\\s:=,;\"“«]+(?:\\s+(?:account|compte))?)?"
    private static let link = "(?:[\"'’]?\\s*(?:[:=]|->|→|\\x{2013}|\\x{2014})\\s*|\\s+-\\s+|['’]s\\s+|\\s+(?:is|est|will be|should be|must be|sera)\\s*:?\\s+|\\s*,?\\s+(?:c['’]est|it['’]?s|it is)\\s*:?\\s+)"
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
    /// password "Q3", password for Netflix is "Q3", password to "Q3"
    private static let quoted = rx("\(noun)(?:\(whose)\(link)|\\s*,?\\s*(?:to|as|with|à|en|par)?\\s*)(?:\(q))")
    /// And one more right behind it: "passwords "a" and "b""
    private static let another = rx("^\\s*(?:,|/|and|or|et|ou|&)\\s*(?:then\\s+|puis\\s+)?(?:\(q))")
    private static let linked = rx("\(noun)\(whose)\(link)(?=[^\\s\"“«'‘`])")
    private static let given = rx("\(noun)\\s*(?:(\\s(?:to|as|à)\\s+)|(,\\s*|\\s(?:of|en|par|de|under|sous)\\s+)|\\s)\\s*(?=[^\\s\"“«'‘`:=])")
    /// "use hunter2 as the password", ""Q3" for the password"
    private static let ahead = rx("(?:\(q)|(?<!\\S)([^\\s\"“”«»]{2,200}))\\s+(as|for|comme|pour)\\s+(?:(?:the|my|a|our|both|le|la|mon|un|les|deux)\\s+){0,2}\(word)(?![\\p{L}\\p{N}_])")
    /// "mot de passe Netflix soleil42", "my password for the shop is ..." with a name in between. Only for words with a digit.
    private static let named = rx("\(noun)\\s+(?:[\\p{L}'’]+\\s+){1,3}(?:[:=]\\s*)?([^\\s\"“”«»]{5,200})")
    /// "password for the shop on the corner is ...", "it wants my password again, type ..."
    private static let later = rx("\(noun)[^.\\n\"]{1,60}?(?:\\s(?:is|est|c['’]est|being|type|enter|use|put|tape|mets|entre|saisis|utilise)|[:=])\\s+([^\\s\"“”«»]{5,200})")
    /// Beside a log in: "... and Q3xyz in the second", "the code is Q3xyz".
    private static let second = rx("(?<!\\S)([^\\s\"“”«»]{5,200})\\s+(?:in|into|dans)\\s+(?:the|le|la|l['’])\\s*(?:second|other|last|next|deuxième|seconde?|autre|dernier)|(?:code|secret|key|pass|pin|clé)\\s*(?:is|est|c['’]est|[:=])\\s*([^\\s\"“”«»]{5,200})")
    private static func trimmed(_ ns: NSString, _ r: NSRange) -> NSRange { var r = r; while r.length > 1, ".,;:?)".contains(ns.substring(with: NSRange(location: r.upperBound - 1, length: 1))) { r.length -= 1 }; return r }
    /// Letters and digits in one word, and nothing one would say otherwise.
    private static func isStrong(_ w: String) -> Bool { w.count >= 5 && w.contains(where: \.isNumber) && w.contains(where: \.isLetter) && !isAmount(w) && !isBrand(w) && !isAddress(w) && w != Shield.gone }
    /// "hunter2 is my password", "soleil42 c'est le mot de passe"
    private static let before = rx("(?:\(q)|(?<!\\S)([^\\s\"“”«»]{2,200}))\\s*,?\\s+(?:is|was|est|c['’]est|it['’]?s)\\s+(?:(?:the|my|our|a|le|mon|notre|ton|new|nouveau)\\s+){0,2}\(word)(?![\\p{L}\\p{N}_])")
    /// "type Q3 into both password fields"
    private static let into = rx("\\b(?:enter|type|put|fill|use|insert|write|tape|entre|mets|saisis|écris|ecris)[zr]?\\s+(?:in\\s+)?((?:the|le|la|les|un|une|a|an)\\s+)?(?:\(q)|([^\\s\"“”«»]{2,200}))\\s+(?:in|into|in to|on|under|where|at|dans|sur|sous|à|là où)\\s+(?:[\\p{L}]+\\s+){0,4}?\(word)(?![\\p{L}\\p{N}_])")
    /// "fill the password field with Q3", "in the password box type Q3", "remplis le mot de passe avec Q3"
    private static let box = rx("\(noun)(\\s+(?:fields?|box(?:es)?|inputs?))?\\s*[,:=]?\\s*(?:(?:with|avec|to|and|type|enter|put|write|tape|mets|saisis|écris)\\s+){0,2}(?:\(q)|(?=[^\\s\"“«'‘`:=,]))")
    /// "user: ana, pass: Q3". These short forms count only with a sign behind them.
    private static let shortly = rx("(?<![\\p{L}\\p{N}_-])(?:with|my|and|the|avec|mon|et|le)\\s+(?:pass|pw|psw)\\s+(?=[^\\s\"“«'‘`])")
    private static let brief = rx("(?<![\\p{L}\\p{N}_-])(?:pass|pw|psw)\\s*[:=]\\s*(?:\(q)|(?=[^\\s\"“«'‘`]))")
    /// Then the quotes name something on the screen: the password "Show" button.
    private static let part = rx("^[\"“”»«'’`]?\\s*(?:button|link|field|box|tab|label|checkbox|option|menu|icon|bouton|lien|champ|onglet|case)(?![\\p{L}\\p{N}])")
    private static let asking = rx("(?:what|which|give|tell|type|enter|need|say|quel|donne|dites|dis|entre|écri|tape|besoin|faut).{0,40}\(noun)")
    private static func first(_ r: NSRegularExpression, _ t: String) -> NSTextCheckingResult? { r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) }
    /// The one group that took part, from number `from` on.
    private static func group(_ m: NSTextCheckingResult, _ r: Range<Int>) -> NSRange? { r.lazy.map { m.range(at: $0) }.first { $0.location != NSNotFound } }

    static func spots(_ t: String) -> [Hit] {
        let l = LoginWords(t), ns = t as NSString
        // What is written as data was read as data. The sentence around it is judged without it.
        let rest = NSMutableString(string: t); for d in l.data { rest.replaceCharacters(in: d, with: String(repeating: " ", count: d.length)) }
        return joined(l.sure.filter { !ns.substring(with: $0.range).contains(Shield.gone) }, withNoun(rest as String)).map { h in
            // "ana:sunflower" is a name and a password.
            guard let s = l.sure.first(where: { $0.range.length < h.range.length && $0.range.upperBound == h.range.upperBound && $0.range.location > h.range.location }), ":/|".contains(ns.substring(with: NSRange(location: s.range.location - 1, length: 1))) else { return h }
            // "password a:b;c,d1" is one password with a sign in it.
            if first(anyNoun, t) != nil || first(brief, t) != nil { return h }
            return s
        }
    }
    private static let anyNoun = rx(noun)
    private static func withNoun(_ t: String) -> [Hit] {
        let ns = t as NSString, all = NSRange(location: 0, length: ns.length)
        var two = first(login, t) != nil || first(alone, t) != nil ? pairs(t, loose: false) : []
        if first(login, t) != nil { for m in second.matches(in: t, range: all) { let r = trimmed(ns, group(m, 1..<3)!); if isStrong(ns.substring(with: r)), !two.contains(where: { NSIntersectionRange($0.range, r).length > 0 }) { two.append(Hit(range: r)) } } }
        guard first(rxNoun, t) != nil || first(brief, t) != nil || first(shortly, t) != nil else { return two }
        var out: [Hit] = []
        func add(_ h: Hit) { if ns.substring(with: h.range) != Shield.gone, !out.contains(where: { NSIntersectionRange($0.range, h.range).length > 0 }) { out.append(h) } }
        func isLabel(_ r: NSRange) -> Bool { let f = Fold(ns.substring(with: r)); return f.tokens.isEmpty ? ns.substring(with: r).trimmingCharacters(in: .whitespaces).isEmpty : f.tokens.count <= 3 && f.tokens.allSatisfy { stop.contains($0) || nounWords.contains($0) } }
        for m in quoted.matches(in: t, range: all) {
            guard let r = group(m, 1..<4), !isLabel(r), first(part, ns.substring(from: r.upperBound)) == nil else { continue }
            add(Hit(range: r))
            var end = m.range.upperBound
            while let n = another.firstMatch(in: ns.substring(from: end), range: NSRange(location: 0, length: ns.length - end)), let g = group(n, 1..<4) { add(Hit(range: NSRange(location: g.location + end, length: g.length))); end += n.range.upperBound }
        }
        for m in linked.matches(in: t, range: all) { if let h = run(ns, m.range.upperBound, linked: true) { add(h) } }
        for m in brief.matches(in: t, range: all) { if let r = group(m, 1..<4) { if !isLabel(r) { add(Hit(range: r)) } } else if let h = run(ns, m.range.upperBound, linked: true) { add(h) } }
        for m in shortly.matches(in: t, range: all) { if let h = run(ns, m.range.upperBound, linked: false), !h.plain { add(h) } }
        for m in given.matches(in: t, range: all) {
            if let h = run(ns, m.range.upperBound, linked: false), !h.plain || m.range(at: 2).location == NSNotFound {
                // A plain word counts only where a password would be named: "username ana and password sunflower", not "open the password manager".
                if !h.plain && !h.unclear || isNamedThere(ns, m.range, loose: m.range(at: 1).location != NSNotFound) { add(h) }
            }
        }
        for m in named.matches(in: t, range: all) {
            let r = trimmed(ns, m.range(at: 1)); if isStrong(ns.substring(with: r)) { add(Hit(range: r)) }
        }
        for m in later.matches(in: t, range: all) { let r = m.range(at: 1), n = trimmed(ns, r); if isStrong(ns.substring(with: n)) { add(Hit(range: n)) } }
        for m in ahead.matches(in: t, range: all) {
            if let r = group(m, 1..<4) { if !isLabel(r) { add(Hit(range: r)) } }
            else { let r = m.range(at: 4), w = ns.substring(with: r), as_ = ns.substring(with: m.range(at: 5)).lowercased()
                // A plain word only in "with sunflower as the password", and not in "use Chrome for my passwords".
                if !isOrdinary(w), !isBrand(w), isCoded(w) || ["as", "comme"].contains(as_) && first(carries, ns.substring(to: r.location)) != nil { add(Hit(range: r, plain: !isCoded(w))) } }
        }
        for m in before.matches(in: t, range: all) {
            if let r = group(m, 1..<4) { if !isLabel(r) { add(Hit(range: r)) } }
            else { let r = m.range(at: 4), w = ns.substring(with: r); if isCoded(w), !isOrdinary(w), !isBrand(w) { add(Hit(range: r)) } }
        }
        for m in into.matches(in: t, range: all) {
            if let r = group(m, 2..<5) { if !isLabel(r) { add(Hit(range: r)) } }
            else { let r = m.range(at: 5), w = ns.substring(with: r); if !isOrdinary(w), w != Shield.gone, isCoded(w) || m.range(at: 1).location == NSNotFound { add(Hit(range: r, plain: !isCoded(w))) } }
        }
        for m in box.matches(in: t, range: all) {
            if let r = group(m, 2..<5) { if !isLabel(r), first(part, ns.substring(from: r.upperBound)) == nil { add(Hit(range: r)) } }
            else if let h = run(ns, m.range.upperBound, linked: false), !h.plain || m.range(at: 1).location != NSNotFound && ns.substring(with: m.range).range(of: "\\s(?:with|avec|type|enter)\\s+$", options: [.regularExpression, .caseInsensitive]) != nil { add(h) }
        }
        two.forEach(add)
        return out.sorted { $0.range.location < $1.range.location }
    }
    private static let carries = rx("(?:^|\\s)(?:with|use|using|type|enter|put|avec|utilise|utilisez|mets|entre|tape)\\s+$")

    // MARK: A log in with two values and no word for either
    private static let login = rx("(?<![\\p{L}\\p{N}])(?:(?:log|sign)(?:ging|ing)?[ -]*(?:(?:me|us|back)\\s+)*(?:in|on)|log ?in|sign ?up|connect|connecte[rz]?|connexion|identifie[rz]?|authentifie[rz]?|authenticate|session|(?:in)?to my account|dans mon compte)(?![\\p{L}\\p{N}])")
    /// "with ana / 3hI", "as ana with 3hI", "ana@example.com and 3hI". Groups: what leads in, the name, what stands between, then the value.
    private static let pair = rx("(?:^|(?<=[\\s(:,]))((?:(?:with|as|using|use|avec|en tant que|comme|utilise|login|log ?in|sign ?in|connexion|it['’]?s|c['’]est|is|are|est|sont|put|type|enter|entre|mets|tape|saisis|details|credentials|identifiants)\\s*:?\\s+){0,3})(?:(?:the|my|mes|les|le|mon|la|l['’])\\s*)?(?:(?:user ?name|user|e-?mail|account|credentials|identifiants?|utilisateur|compte)\\s*:?\\s+)?[\"“«'‘]?\\s?([^\\s\"“”«»'‘’/|,;:()]{1,80})\\s?[\"”»'’]?(\\s*[/|,;:]\\s*(?:(?:and|et|then|puis|with|avec)\\s+){0,2}|\\s+(?:(?:and|et|with|avec|using|then|puis|&|plus)\\s+){0,2})(?:(?:the|my|le|mon|comme|as)\\s+)?(?:(?:code ?word|code|secret|pin|key)\\s*:?\\s+)?(?:\(q)|([^\\s\"“”«»]{2,200}))")
    /// Behind it the sentence ends or goes on. Otherwise it is a thing with a number: "with ana and Q3 results".
    private static let ends = rx("^[\"”»'’]?\\s*(?:$|[.,;:!?)\\n])")
    private static func pairs(_ t: String, loose: Bool) -> [Hit] {
        let ns = t as NSString; var out: [Hit] = [], at = 0
        while at < ns.length, let m = pair.firstMatch(in: t, options: [.withTransparentBounds, .withoutAnchoringBounds], range: NSRange(location: at, length: ns.length - at)) {
            // The name may itself be what leads in: "credentials are ana and ...".
            let n = m.range(at: 2); at = n.location > at && n.location > m.range.location ? n.location : max(at + 1, n.upperBound)
            let lead = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces), name = ns.substring(with: m.range(at: 2)), sep = ns.substring(with: m.range(at: 3)), isMail = name.contains("@")
            guard !isOrdinary(name) || isMail, name != Shield.gone, !verbs.contains(plain(name)), !entering.contains(plain(name)) else { continue }
            let tight = sep.trimmingCharacters(in: .whitespacesAndNewlines), slash = ["/", "|", ":"].contains(tight), bare = tight.isEmpty, starts = ns.substring(to: m.range.location).trimmingCharacters(in: .whitespacesAndNewlines).last.map { ",:(;".contains($0) } ?? true
            // An address such as github.com/ana/app2, or the port behind localhost.
            if slash, sep.count == 1, lead.isEmpty && !starts || isAddress(name) && !isMail { continue }
            if !slash, lead.isEmpty, !starts, !isMail { continue }
            if bare, !isMail, first(directly, lead) == nil && !["details", "credentials", "identifiants"].contains(where: lead.lowercased().hasSuffix) && !(starts && sep.contains("\n")) { continue }
            var r: NSRange, isQuoted = true
            if let g = group(m, 4..<7) { r = g } else { r = m.range(at: 7); isQuoted = false; while r.length > 1, ".,;:?)".contains(ns.substring(with: NSRange(location: r.upperBound - 1, length: 1))) { r.length -= 1 } }
            let w = ns.substring(with: r), rest = ns.substring(from: r.upperBound)
            guard w != Shield.gone, isQuoted || !isOrdinary(w), !isBrand(w), !isBrand(name) || !slash, !isAddress(w), !isAmount(w) else { continue }
            let next = Fold(String(rest.prefix(40))).tokens.first ?? "", isEnd = first(ends, rest) != nil || goesOn.contains(next), hasSign = w.contains(where: \.isNumber) || w.contains { !$0.isLetter && !"-'’./".contains($0) }
            if isQuoted { let f = Fold(w).tokens; if f.count <= 3 && f.allSatisfy({ stop.contains($0) || verbs.contains($0) }) || !isEnd { continue } }
            else if !(slash || loose || isCoded(w) && (hasSign || isEnd)) { continue }
            else if !isEnd, !loose, !(hasSign && w.count >= 6 && w.contains(where: \.isLetter)) { continue }
            out.append(Hit(range: r, plain: !isCoded(w))); at = r.upperBound
        }
        return out
    }
    /// Nothing but "ana@example.com / Q3xyz".
    private static let alone = rx("^\\s*[^\\s@/|:;,]+@[^\\s@/|:;,]+\\.\\p{L}{2,}\\s*[\\s/|:;,]\\s*\\S+\\s*$")
    private static let directly = rx("^(?:login|log ?in|sign ?in|connexion)")
    /// Ways to log in and names with a capital inside, none of them a password.
    private static func isBrand(_ w: String) -> Bool { let f = Fold(w).tokens.joined(); return brands.contains(f) }
    private static let brands: Set<String> = ["github", "gitlab", "linkedin", "youtube", "icloud", "paypal", "openai", "chatgpt", "tiktok", "whatsapp", "wordpress", "hubspot", "facebook", "twitter", "x", "google", "apple", "microsoft", "slack", "discord", "okta", "vercel", "netlify", "stripe", "notion", "figma", "sso", "saml", "phone", "sms", "face", "touch", "faceid", "touchid", "passkey", "qr", "telephone", "1password", "lastpass", "dashlane", "keepass", "bitwarden", "protonpass", "iphone", "ipad", "macbook", "airpods", "macos", "ios", "wifi", "javascript", "typescript", "mongodb", "mysql", "graphql", "oauth", "oauth2", "2fa", "mfa"]
    private static let verbs: Set<String> = ["open", "check", "go", "click", "press", "tap", "show", "find", "list", "send", "tell", "write", "read", "export", "download", "scroll", "wait", "remember", "ouvre", "clique", "appuie", "montre", "trouve", "liste", "envoie", "dis", "telecharge", "va", "verifie", "enter", "type", "fill", "mets", "tape", "saisis"]
    private static let address = rx("^(?:[a-z]+://.*|\\S+@\\S+\\.\\p{L}{2,}|(?:[a-z0-9-]+\\.)+[a-z]{2,24}(?:[/:].*)?|localhost.*|/.*)$")
    private static func isAddress(_ w: String) -> Bool { first(address, w) != nil }
    /// A small number, a time, a date, a price or a size.
    private static let amount = rx("^[$€£+#-]?(?:[0-9]{1,3}|v?[0-9]{1,4}(?:[.,/:h-][0-9]{1,4}){1,2}|[0-9]{1,4}\\s?(?:am|pm|h|min|s|st|nd|rd|th|e|er|ème|x|px|pt|k|kg|km|cm|mm|gb|mb|%|€|\\$|£))[%€$£]?$")
    private static func isAmount(_ w: String) -> Bool { first(amount, w) != nil }
    private static let rxNoun = rx(noun)

    /// The word or words that begin here, up to where the sentence goes on.
    private static func run(_ ns: NSString, _ from: Int, linked: Bool) -> Hit? {
        var at = from, words: [(NSRange, String, closed: Bool)] = []
        let blank = CharacterSet.whitespacesAndNewlines
        while at < ns.length, words.count < 12 {
            while at < ns.length, let u = UnicodeScalar(ns.character(at: at)), blank.contains(u) { at += 1 }
            guard at < ns.length else { break }
            var end = at; while end < ns.length, !(UnicodeScalar(ns.character(at: end)).map(blank.contains) ?? false) { end += 1 }
            var last = end; while last > at + 1, let u = UnicodeScalar(ns.character(at: last - 1)), ".,;:?)…".unicodeScalars.contains(u) { last -= 1 }
            let w = ns.substring(with: NSRange(location: at, length: last - at))
            if !words.isEmpty, goesOn.contains(plain(w)) || w.hasPrefix("(") { break }
            words.append((NSRange(location: at, length: last - at), w, last < end)); at = end
            if last < end { break }
        }
        guard let one = words.first, one.1 != Shield.gone, !(one.1.hasPrefix("[") && one.1.hasSuffix("]")) else { return nil }
        let coded = isCoded(one.1)
        if words.count == 1 { return isOrdinary(one.1) ? nil : Hit(range: one.0, plain: !coded) }
        // Several words in a row: a phrase used as a password, or only a sentence about one.
        if linked, !coded, words.count >= 4, isOrdinary(one.1), !words.dropFirst().contains(where: { isOrdinary($0.1) }) { return Hit(range: NSRange(location: one.0.location, length: words.last!.0.upperBound - one.0.location), unclear: true, plain: true) }
        if counts.contains(plain(words[1].1)) || !coded && words.contains(where: { isOrdinary($0.1) }) || coded && isOrdinary(one.1) { return nil }
        // "username ana and password blue horse": only beside a user name.
        guard coded || linked || words.count <= 5 && first(identity, ns as String) != nil else { return nil }
        let whole = NSRange(location: one.0.location, length: words.last!.0.upperBound - one.0.location)
        return Hit(range: whole, unclear: true, plain: !coded)
    }
    /// What stands before "password": "with", "and", a comma, a verb of filling in, or nothing at all.
    private static func isNamedThere(_ ns: NSString, _ m: NSRange, loose: Bool) -> Bool {
        let head = ns.substring(to: m.location), whole = ns as String, isFrench = ns.substring(with: m).lowercased().contains("m") && ns.substring(with: m).lowercased().hasPrefix("m")
        // "Mon mot de passe Netflix" names the site. Only beside a user name is the word behind it the password.
        if isFrench, first(identity, whole) == nil { return false }
        let trimmed = head.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || ",;/:".contains(trimmed.last!) { return true }
        let before = Fold(String(trimmed.suffix(60))).tokens.reversed().drop { ["the", "my", "a", "an", "this", "le", "la", "mon", "ma", "un", "ce", "of", "new"].contains($0) }
        return before.first.map { leads.contains($0) || loose && ["change", "set", "reset", "mets", "change", "met", "it"].contains($0) } ?? true
    }
    private static let leads: Set<String> = ["with", "and", "use", "using", "enter", "type", "put", "fill", "in", "then", "avec", "et", "utilise", "utilisant", "entre", "entrez", "tape", "tapez", "saisis", "saisissez", "puis", "mets"]

    /// Letters mixed with digits or signs, or capitals inside.
    static func isCoded(_ w: String) -> Bool {
        guard w.count >= 2 else { return false }
        if w.contains(where: \.isNumber) { return true }
        if w.contains(where: { !$0.isLetter && !"-'’./".contains($0) }) { return true }
        return w.contains(where: \.isLowercase) && w.dropFirst().contains(where: \.isUppercase)
    }
    private static func plain(_ w: String) -> String { parts(w).joined(separator: " ") }
    /// Plain letters need no folding, and nearly every word is made of those.
    private static func parts(_ w: String) -> [String] { !w.isEmpty && w.utf8.allSatisfy { 97...122 ~= $0 | 32 && $0 > 64 } ? [w.lowercased()] : Fold(w).tokens }
    static func isOrdinary(_ w: String) -> Bool {
        let f = parts(w); guard let one = f.first else { return !isCoded(w) || w.count < 4 }
        // "manager's", "can't", "sign-in", "and/or"
        if !w.contains(where: \.isNumber), f.count > 1, w.allSatisfy({ $0.isLetter || "-'’/".contains($0) }) { return stop.contains(one) || goesOn.contains(one) || stop.contains(f.last!) }
        return f.count == 1 && (stop.contains(one) || goesOn.contains(one) || nounWords.contains(one)) || f.isEmpty
    }
    private static let nounWords: Set<String> = ["password", "passwords", "passcode", "passphrase", "mot", "mots", "passe", "mdp", "pwd"]
    /// Where a sentence goes on after a password.
    private static let goesOn: Set<String> = ["of", "de", "is", "est", "could", "can", "would", "you", "tu", "vous", "under", "sous", "using", "via", "through", "within", "utilisant", "and", "then", "into", "in", "on", "to", "at", "for", "with", "please", "now", "thanks", "thank", "so", "but", "as", "both", "twice", "or", "press", "click", "hit", "submit", "tap", "confirm", "repeat", "username", "user", "login", "log", "sign", "when", "if", "from", "again", "also", "here", "there", "i",
        "et", "puis", "dans", "sur", "a", "au", "aux", "pour", "avec", "stp", "svp", "s il", "merci", "maintenant", "ensuite", "mais", "ou", "deux", "appuie", "clique", "valide", "connecte", "identifiant", "ici", "quand", "si", "depuis"]
    private static let counts: Set<String> = ["times", "time", "fois", "characters", "character", "digits", "digit", "letters", "signs", "minutes", "days", "hours", "caracteres", "chiffres", "lettres", "minutes", "jours", "percent"]
    /// Words that stand behind "password" or "password is" in sentences that give none away.
    private static let stop: Set<String> = Set("""
        manager managers reset resets field fields box boxes form forms generator generators protection protected protect policy policies hint hints page pages window windows prompt prompts screen screens entry input inputs label button buttons
        link links email emails mail setting settings section sections app apps option options change changes changed changer recovery recover strength rules rule requirement requirements list lists vault file files document database table column row rows
        authentication authenticator auth autofill autocomplete checker check validation verification security safety hash hashes hashing hygiene tips tip leak leaks breach breaches notes note book books game games article articles history problem problems issue issues error errors question questions
        placeholder visibility toggle icon eye confirmation field's step part area dialog popup menu tab sheet cell name names value values text texts word words string it its this that these those them something anything nothing someone somebody everything everyone what which who whom whose where why how
        the my your his her our their me you we they he she is are was were be been being has have had do does did will would can could should may might must not no never none without only just even still already always yet too very more most less least same other another different new old current previous last first next
        correct incorrect wrong right valid invalid visible hidden shown empty blank full missing lost forgotten forgot unknown known expired weak strong short long longer random secure insecure safe unsafe good bad better best required needed optional important stored saved set kept written used unused filled entered typed accepted rejected working broken ready fine ok okay case
        behind under over near by of off out up down before after until while because since than like about above below between through during inside outside there's that's
        asked entered myself yourself itself later soon every each single day days today time times really maybe curseur souris care cursor focus mouse caret anything stuff thing things data info information details credentials characters letters numbers sharing sharer less-free login logins sign-in signin signup account accounts access key keys 2fa mfa otp sso id ids
        apple google microsoft icloud keychain bitwarden lastpass dashlane
        oublie oublies perdu perdue actuel actuelle temporaire enregistre enregistres sauvegarde sauvegardes gestionnaire gestionnaires champ champs page fenetre bouton lien reinitialisation reinitialiser generateur protege protection politique incorrect correct faux fausse vrai bon mauvais visible cache affiche vide obligatoire requis requise expire
        expiree faible fort forte long court trop tres pas plus deja toujours jamais encore le la les l un une des de du d que qui quoi dont ce cet cette ces mon ma mes ton ta tes son sa ses notre votre leur leurs il elle on nous vous ils elles est sont etait sera doit peut chez derriere sous entre par sans aussi important importante ancien ancienne nouveau nouvelle chiffre
        texte rien quelque chose ca cela tout tous toutes maitre principal compte comptes application applications site sites wifi unique usage securise
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    // MARK: What the sentence is about
    private static let identity = rx("(?<![\\p{L}\\p{N}])(?:user ?names?|user|login|log-in|e-?mail(?: address)?|account(?: name)?|identifiants?|(?:nom d['’])?utilisateur|pseudo|adresse(?: mail| e-?mail)?|compte)(?![\\p{L}\\p{N}])")
    private static let entering: Set<String> = ["log", "login", "logging", "logs", "sign", "signin", "signup", "connect", "unlock", "authenticate", "register", "connecte", "connecter", "connectez", "connexion", "identifie", "identifier", "identifiez", "deverrouille", "deverrouiller", "authentifie", "inscris", "inscrire"]
    private static let filling: Set<String> = ["enter", "type", "fill", "put", "use", "using", "insert", "input", "set", "change", "submit", "confirm", "paste", "try", "entre", "entrer", "entrez", "remplis", "remplir", "remplissez", "mets", "mettre", "mettez", "tape", "taper", "tapez", "saisis", "saisir", "saisissez", "utilise", "utiliser", "utilisez", "changer", "confirme", "confirmer", "essaie", "colle", "coller"]
    /// Then the words are to be written down or talked about, not put into a password field.
    private static let paper: Set<String> = ["note", "notes", "reminder", "remind", "message", "sms", "whatsapp", "send", "reply", "write", "tell", "document", "doc", "translate", "sentence", "paragraph", "rappel", "rappelle", "envoie", "envoyer", "reponds", "ecris", "ecrire", "dis", "traduis", "phrase", "paragraphe"]
    private static let written: Set<String> = ["note", "notes", "reminder", "remind", "message", "sms", "whatsapp", "send", "reply", "tell", "translate", "sentence", "paragraph", "rappel", "rappelle", "envoie", "envoyer", "reponds", "dis", "traduis", "phrase", "paragraphe", "remember", "souviens", "retiens"]
    /// These count behind the password as well: "the wifi password is hunter2, remember it".
    private static let keep: Set<String> = ["remember", "souviens", "retiens"]
    private static func isForAField(_ t: String, _ hits: [Hit]) -> Bool {
        let w = Set(Fold(t).tokens)
        // A user name, a form or a verb of filling in decides, whatever else is asked for in the same breath: "... and send the form".
        if !w.isDisjoint(with: entering) || first(login, t) != nil || first(field, t) != nil { return true }
        if !w.isDisjoint(with: filling), !isDictated(t, hits) { return true }
        // Without any of these, words for a note or a message are what the user wants written down.
        // They have to come first: "my password is hunter2, open my notes" is no note.
        let head = Set(Fold((t as NSString).substring(to: hits.map(\.range.location).min() ?? 0)).tokens)
        return head.isDisjoint(with: paper) && w.isDisjoint(with: keep)
    }
    private static let field = rx("(?<![\\p{L}\\p{N}])(?:user ?names?|user|identifiants?|(?:nom d['’])?utilisateur|pseudo|forms?|formulaires?|fields?|champs?|boxe?s?|\\S+@\\S+\\.\\p{L}{2,})(?![\\p{L}\\p{N}])")
    /// "Write a note: use the password hunter2" and "put the password hunter2 in my notes": the password is part of the text that is asked for.
    private static let dictated = rx("^\\s*(?:please\\s+)?(?:write|send|add|make|create|text|écris|ecris|envoie|ajoute|crée|cree)(?![\\p{L}])[^:]{0,60}(?:note|message|reminder|sms|e-?mail|mail|rappel)[^:]{0,40}:")
    private static let noted = rx("(?:in|into|to|on|dans|sur|à)\\s+(?:(?:a|an|the|my|this|un|une|la|le|mon|ma|mes)\\s+)?(?:new\\s+|nouvelle\\s+)?(?:notes?|message|reminders?|rappels?)\\s*[.!?]?\\s*$")
    private static func isDictated(_ t: String, _ hits: [Hit]) -> Bool { if let m = first(dictated, t), hits.allSatisfy({ $0.range.location >= m.range.upperBound }) { return true }; return first(noted, t) != nil }
    private static func isTwice(_ t: String) -> Bool {
        let f = Fold(t); return !Set(f.tokens).isDisjoint(with: ["both", "two", "twice", "repeat", "retype", "confirm", "confirmation", "again", "each", "confirme", "confirmer", "confirmez", "repete", "repeter", "chaque"]) || f.hasAny(["les deux", "deux fois", "all password fields", "tous les champs"])
    }

    // MARK: A bare answer
    private static let bare = rx("^\\s*(?:(?:it['’]?s|it is|that['’]?s|use|c['’]est|utilise)\\s+)?(?:\(q)|(\\S+))\\s*$")
    private static let replies: Set<String> = ["yes", "no", "yep", "nope", "ok", "okay", "sure", "cancel", "stop", "skip", "later", "continue", "done", "wait", "nevermind", "none", "leave", "back", "undo", "retry", "help", "why", "what", "oui", "non", "annule", "arrete", "continuer", "apres", "attends", "laisse", "rien", "pourquoi", "quoi", "fait", "passe"]
    private static func answer(_ t: String) -> Hit? {
        guard let m = first(bare, t) else { return nil }
        if let r = group(m, 1..<4) { return Hit(range: r) }
        var r = m.range(at: 4); let ns = t as NSString
        while r.length > 1, ".,;".contains(ns.substring(with: NSRange(location: r.upperBound - 1, length: 1))) { r.length -= 1 }
        let w = ns.substring(with: r), f = Fold(w)
        guard w != Shield.gone, r.length > 1, !(f.tokens.count == 1 && replies.contains(f.tokens[0])), w.range(of: "^\\S+@\\S+\\.\\S+$|^(?:[a-z0-9-]+\\.)+[a-z]{2,}$", options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
        return Hit(range: r, plain: !isCoded(w))
    }

    // MARK: Taking it out
    private static func found(_ t: String, _ hits: [Hit]) -> Found {
        let ns = t as NSString, values = hits.map { ns.substring(with: $0.range) }, distinct = Set(values), unclear = hits.contains(where: \.unclear)
        var cuts = hits.map(\.range), isName = false
        // Wherever else it stands. As the name of the user it stays, or nobody could fill that in.
        for v in distinct {
            let edge = { (c: Character?) -> Bool in c.map { $0.isLetter || $0.isNumber } ?? false }
            let p = (edge(v.first) ? "(?<![\\p{L}\\p{N}])" : "") + NSRegularExpression.escapedPattern(for: v) + (edge(v.last) ? "(?![\\p{L}\\p{N}])" : ""), r = try! NSRegularExpression(pattern: p)
            for m in r.matches(in: t, range: NSRange(location: 0, length: ns.length)) where !cuts.contains(where: { NSIntersectionRange($0, m.range).length > 0 }) {
                if first(nameBefore, ns.substring(to: m.range.location)) != nil { isName = true } else { cuts.append(m.range) }
            }
        }
        let out = NSMutableString(string: t); for c in cuts.sorted(by: { $0.location > $1.location }) { out.replaceCharacters(in: c, with: Shield.gone) }
        let trouble: Found.Trouble? = distinct.count > 1 ? .two : unclear ? .unclear : nil
        return Found(text: out as String, value: trouble == nil ? values[0] : nil, both: isTwice(out as String), isName: isName, trouble: trouble, isPlain: hits.allSatisfy(\.plain))
    }
    private static let nameBefore = rx("(?:user ?name|user|login|e-?mail(?: address)?|account|identifiant|utilisateur|pseudo|compte|(?:log|sign) ?in as|connecte-toi en tant que)\\s*(?:is|est|:|=|as)?\\s*[\"“«'‘]?\\s?$")

    /// "Don't log in with ..." asks for the opposite. "... and don't save it" does not.
    static func isNo(_ t: String) -> Bool { first(no, t) != nil }
    private static let no = rx("(?<![\\p{L}])(?:do not|don['’]?t|never)\\s+(?:ever\\s+)?(?:log|sign|enter|type|fill|put|connect|use\\s+(?:the\\s+|my\\s+|this\\s+)?\(word))(?![\\p{L}])|(?<![\\p{L}])n(?:e\\s+|['’])(?:(?:te|me|vous|le|la|l['’])\\s*)*(?:connecte|connectez|entre|entrez|tape|tapez|mets|mettez|saisis|saisissez|remplis|remplissez|utilise|utilisez)\\s+(?:pas|jamais)")

    // MARK: Sites named in the request
    /// Whole addresses such as "vercel.com", without those in an e-mail address.
    static func sites(_ t: String) -> Set<String> {
        Set(domains.matches(in: t, range: NSRange(t.startIndex..., in: t)).compactMap { Range($0.range(at: 1), in: t).map { t[$0].lowercased() } })
            .union(here.matches(in: t, range: NSRange(t.startIndex..., in: t)).compactMap { Range($0.range, in: t).map { t[$0].lowercased() } })
    }
    private static let domains = rx("(?<![\\p{L}\\p{N}@._-])((?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\\.)+[a-z]{2,24})(?![\\p{L}\\p{N}@_-]|\\.[\\p{L}\\p{N}])")
    private static let here = rx("(?<![\\p{L}\\p{N}@._-])(?:localhost|127\\.0\\.0\\.1)(?::[0-9]{1,5})?(?![\\p{L}\\p{N}.:-])")
    /// Every word but those of an e-mail address.
    static func words(_ t: String) -> Set<String> { Set(Fold(t.replacingOccurrences(of: "\\S+@\\S+", with: " ", options: .regularExpression)).tokens) }
}
