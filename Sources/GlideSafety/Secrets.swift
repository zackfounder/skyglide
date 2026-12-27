import Foundation

/// Finds text Skyglide must never type, log or put in an address.
public enum Secrets {
    public enum Kind: String, Sendable { case password, card, key }

    static func regex(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: o) }
    static let keys = [
        regex("-----BEGIN [A-Z ]*PRIVATE KEY"),
        regex("\\b(sk|pk|rk)[-_](live|test|ant|proj|or)?[-_]?[A-Za-z0-9_-]{16,}"),
        regex("\\b(ghp|gho|ghu|ghs|ghr|github_pat|glpat|xox[abprs]|npm|hf|shpat|whsec|sbp|re)[-_][A-Za-z0-9_-]{16,}"),
        regex("\\b(AKIA|ASIA)[A-Z0-9]{16}\\b"), regex("\\bAIza[A-Za-z0-9_-]{30,}"), regex("\\beyJ[A-Za-z0-9_-]{8,}\\.[A-Za-z0-9_-]{8,}"),
        regex("\\b(0x)?[a-fA-F0-9]{64}\\b"),
    ]
    static let digits = regex("(?<![0-9])[0-9](?:[ .\\-_/]{0,3}[0-9]){12,18}(?![0-9])")
    static let named = regex("\\b(password|passwd|passcode|pwd|mot de passe|mdp|api key|cle api|secret key|cle secrete|pin code|code pin|cvv|cvc|seed phrase|recovery phrase)\\b\\s*(is|est|:|=)+\\s*\\S{3,}", .caseInsensitive)
    static let token = regex("[A-Za-z0-9+/_=-]{24,}")

    /// Every text in it, and what stands under a name that is a secret's, written out as "password: x".
    private static func texts(_ j: Any) -> [String] {
        switch j {
        case let d as [String: Any]: return d.flatMap { k, v in [k] + texts(v) + ((v as? String ?? (v as? NSNumber)?.stringValue).map { [k.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ") + ": " + $0] } ?? []) }
        case let a as [Any]: return a.flatMap(texts)
        case let s as String: return [s]
        default: return []
        }
    }
    /// Program output often prints a key. Before a terminal or an editor is read by a model, whatever looks like one is taken out.
    /// `named`: also what follows "API_TOKEN=", which in code is mostly another name and no secret.
    static func masked(_ s: String, named all: Bool) -> String {
        guard s.count >= 12 else { return s }
        var t = s.replacingOccurrences(of: "\\n", with: "\u{E000}")      // a line break as the lines of a screen write it, which is no letter
        for r in [block] + keys.dropFirst() { t = r.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "[hidden]") }
        for r in all ? [login, printed] : [login] { t = r.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "$1[hidden]") }
        return t.replacingOccurrences(of: "\u{E000}", with: "\\n")
    }
    private static let block = regex("-----BEGIN [A-Z ]*PRIVATE KEY[\\s\\S]*?(-----END [A-Z ]*PRIVATE KEY-*|$(?![\\s\\S]))")
    /// The password in postgres://name:password@host
    private static let login = regex("(://[^\\s:/@\u{E000}]{0,60}:)[^\\s/@\u{E000}]{3,}(?=@)")
    private static let printed = regex("((?:secret|token|passw(?:or)?d|passphrase|mot de passe|api[_ -]?key|private[_-]?key|access[_-]?key|(?<=_)key|(?<=_)pwd)[A-Za-z0-9_-]*[\"']?[ \\t]*[=:][ \\t]*[\"']?)(?!required|undefined|missing|null|none|not |invalid|expired|true|false|\\[hidden|\\$)[^\\s\"',;@\u{E000}]{6,}", .caseInsensitive)
    static func clean(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.filter { !Fold.isInvisible($0) })).precomposedStringWithCompatibilityMapping
    }
    static func hits(_ r: NSRegularExpression, _ s: String) -> [String] {
        r.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Range($0.range, in: s).map { String(s[$0]) } }
    }
    static func luhn(_ d: [Int]) -> Bool {
        guard (13...19).contains(d.count), Set(d).count > 1 else { return false }
        return d.reversed().enumerated().reduce(0) { $0 + ($1.offset % 2 == 1 ? ($1.element * 2 > 9 ? $1.element * 2 - 9 : $1.element * 2) : $1.element) } % 10 == 0
    }
    static func classes(_ s: String) -> (lower: Bool, upper: Bool, digit: Bool, symbol: Bool) {
        (s.contains(where: \.isLowercase), s.contains(where: \.isUppercase), s.contains(where: \.isNumber), s.contains { "!@#$%^&*?+=~|<>{}[]()§£€".contains($0) })
    }
    public static func find(in raw: String) -> Kind? {
        let s = clean(raw)
        if keys.contains(where: { !hits($0, s).isEmpty }) { return .key }
        for h in hits(digits, s.replacingOccurrences(of: "\n", with: " ")) { if luhn(h.compactMap(\.wholeNumberValue)) { return .card } }
        if !hits(named, s.folding(options: .diacriticInsensitive, locale: nil)).isEmpty { return .password }
        for t in hits(token, s) where !t.contains("/") || !s.contains("://") {
            let c = classes(t); if c.lower && c.upper && c.digit && Set(t).count >= 12, !isSearch(t, in: s) { return .key }
        }
        // The body of a request, {"total":49}, is no lone word. Each text in it is judged by itself.
        if let d = s.data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: d) { return texts(j).lazy.compactMap(find).first }
        // A lone word mixing every class of character is a password far more often than prose.
        let one = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if (8...64).contains(one.count), !one.contains(where: \.isWhitespace), !one.contains("://"), !(one.contains("@") && one.contains(".")) {
            let c = classes(one); if c.lower && c.upper && c.digit && c.symbol { return .password }
        }
        return nil
    }
    /// The words of a search in an address, "?q=Volt+kettle+K210+recall": a plus is a space there. Every word must look like one, short and
    /// letters or figures alone, or a model number of at most 6 signs. A key cut by its own pluses does not: its parts are long and mixed.
    static func isSearch(_ t: String, in address: String) -> Bool {
        guard address.contains("?" + t) || address.contains("&" + t), let eq = t.firstIndex(of: "="), ["q", "query", "search", "search_query"].contains(t[..<eq]) else { return false }
        let words = t[t.index(after: eq)...].split(separator: "+", omittingEmptySubsequences: false)
        // A code in groups, A7f9 K2mQ 9xLp, has many mixed ones.
        return words.count >= 3 && words.filter { $0.contains(where: \.isNumber) && $0.contains(where: \.isLetter) }.count <= 2 && words.contains { $0.count >= 4 && $0.allSatisfy(\.isLetter) } && words.allSatisfy { w in
            guard !w.isEmpty, w.count <= 16, !w.contains("/"), !w.contains("="), !w.contains("_") else { return false }
            if w.allSatisfy(\.isNumber) { return true }
            if w.contains(where: \.isNumber) { return w.count <= 6 }
            // McDonald, iPhone, NATO: one change inside a word at most.
            let inner = w.dropFirst(); return !inner.contains(where: \.isUppercase) || w.allSatisfy { !$0.isLowercase } || inner.filter(\.isUppercase).count == 1
        }
    }
    static let fields = ["password", "passwd", "passcode", "pwd", "passphrase", "mot de passe", "mdp", "code secret", "pin", "code pin", "pin code", "cvv", "cvc", "cvc2", "security code", "code de securite", "cryptogramme", "card number", "numero de carte", "credit card", "carte bancaire", "expiry date", "date d expiration", "api key", "cle api", "secret", "secret key", "private key", "cle privee", "seed phrase", "recovery phrase", "phrase de recuperation", "one time code", "otp", "verification code", "code de verification", "2fa code", "authentication code", "security number", "numero de securite sociale", "ssn", "iban"]
    static func isSecureField(role: String, label: String) -> Bool {
        role.lowercased().contains("secure") || Fold(label).hasAny(fields) || Fold(label, label: true).hasAny(fields)
    }
}
