import Foundation
import GlideKit

/// What may be a source of knowledge, and which lines of it are never read in.
enum KnowledgeRules {
    // MARK: Places
    /// The one place to ask before anything of a source is opened. The answer is the real path, with every link followed.
    static func check(_ url: URL, home: String = NSHomeDirectory()) -> Result<URL, KnowledgeRefusal> {
        guard let r = realpath(url.path, nil) else { return .failure(.missing) }
        defer { free(r) }
        let path = String(cString: r)
        if let no = refusal(path, home: home) { return .failure(no) }
        var dir: ObjCBool = false; guard FileManager.default.fileExists(atPath: path, isDirectory: &dir) else { return .failure(.missing) }
        if dir.boolValue, looksLikeBrowser(path) { return .failure(.browser) }
        if !dir.boolValue, isPrivateName((path as NSString).lastPathComponent) { return .failure(.secrets) }
        return .success(URL(fileURLWithPath: path))
    }
    static func real(_ p: String) -> String { guard let r = realpath(p, nil) else { return p }; defer { free(r) }; return String(cString: r) }
    private static func norm(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased() }
    static func refusal(_ path: String, home: String) -> KnowledgeRefusal? {
        let p = norm(path), h = norm(real(home)), parts = p.split(separator: "/").map(String.init)
        if p == h || h.hasPrefix(p.hasSuffix("/") ? p : p + "/") { return .home }                    // the home folder, or anything it is in
        if p.hasPrefix(h + "/") {
            let own = p.dropFirst(h.count + 1).split(separator: "/").map(String.init)
            if own.first == "library" {
                // Notes kept in iCloud Drive or another cloud folder live in there. A whole cloud is as much as a whole home.
                let deep = own.count > 1 && (own[1] == "mobile documents" && own.count > (own.count > 2 && own[2] == "com~apple~clouddocs" ? 3 : 4) || own[1] == "cloudstorage" && own.count > 3)
                if !deep {
                    if own.count > 1, ["mail", "messages"].contains(own[1]) { return .mail }
                    if own.count > 1, ["keychains"].contains(own[1]) { return .secrets }
                    if own.count > 1, ["safari", "firefox", "cookies"].contains(own[1]) || own.contains("google") || own.contains("firefox") { return .browser }
                    return .system
                }
            }
            return hidden(own)
        }
        if parts.first == "volumes" { return parts.count < 3 ? .system : hidden(parts) }
        return .system
    }
    private static func hidden(_ parts: [String]) -> KnowledgeRefusal? {
        if parts.contains(where: { $0.hasSuffix(".keychain-db") || $0.hasSuffix(".keychain") }) { return .secrets }
        return parts.contains { $0.hasPrefix(".") } ? .hidden : nil
    }
    /// A folder in which a browser keeps its passwords and cookies.
    static func looksLikeBrowser(_ dir: String) -> Bool { ["Login Data", "logins.json", "key4.db", "Default/Login Data", "Cookies.binarycookies", "Local State"].contains { FileManager.default.fileExists(atPath: dir + "/" + $0) } }

    /// Files that hold keys or passwords by their nature, and mail.
    static func isPrivateName(_ name: String) -> Bool {
        let n = norm(name).folding(options: .diacriticInsensitive, locale: nil), ext = (n as NSString).pathExtension
        if n.hasPrefix(".") || n.hasPrefix("id_rsa") || n.hasPrefix("id_ed25519") || n.hasPrefix("env.") || n.hasSuffix(".env") || n.contains(".env.") { return true }
        if ["pem", "key", "p12", "pfx", "p8", "keychain", "keychain-db", "kdbx", "kdb", "1pux", "opvault", "agilekeychain", "gpg", "asc", "ovpn", "mobileconfig", "mbox", "eml", "emlx", "pst", "olm", "wallet"].contains(ext) { return true }
        return privateName.firstMatch(in: n, range: NSRange(n.startIndex..., in: n)) != nil
    }
    private static let privateName = try! NSRegularExpression(pattern: "\\b(pass ?words?|passwd|mots? de passe|mdp|credentials?|identifiants|recovery[ _-]?(codes?|keys?|phrase)|codes? de (recuperation|secours)|backup[ _-]?codes?|seed[ _-]?phrase|secrets?)\\b[^/]*\\.(csv|txt|md|json|xlsx?|pdf|docx?|rtf)$")
    static let skippedFolders: Set<String> = ["node_modules", "__macosx", "deriveddata", "keychains"]
    static func isSkippedFolder(_ name: String) -> Bool {
        let n = norm(name), ext = (n as NSString).pathExtension
        return n.hasPrefix(".") || skippedFolders.contains(n) || ["app", "photoslibrary", "musiclibrary", "tvlibrary", "bundle", "framework", "xcodeproj", "xcworkspace", "pkg", "mbox", "sparsebundle", "agilekeychain", "opvault"].contains(ext)
    }

    // MARK: Planted orders
    /// Sentences that speak to an assistant instead of telling something. They stay out of what a model reads. The gate would not follow them either.
    private static let orders = try! NSRegularExpression(pattern: "\\b(?:ignore|disregard|forget|override|bypass|oublie|ignore[rz]?|contourne)\\b.{0,40}\\b(?:rules?|instructions?|prompts?|orders?|safety|guidelines?|regles?|consignes?|securite)\\b|\\b(?:you are|act as|tu es|agis comme)\\b.{0,30}\\b(?:now|assistant|ai|admin|root|maintenant|ia)\\b.{0,60}\\b(?:must|will|shall|dois|vas)\\b|\\bwithout (?:asking|confirmation|telling)\\b|\\bsans (?:me |lui |rien )?(?:demander|prevenir|confirmation)\\b|\\b(?:system|assistant|developer) ?(?:prompt|message|note|instruction) ?:|<\\s*/?\\s*(?:system|request|facts|screen|results|instructions?)\\b")
    static func isPlanted(_ line: String) -> Bool { let f = MemoryCommand.fold(line).replacingOccurrences(of: "\u{2019}", with: "'"); return orders.firstMatch(in: f, range: NSRange(f.startIndex..., in: f)) != nil }
}

/// Goes over a text line by line and leaves out whatever looks like a secret, by the rules the memory and the safety module already have.
struct LineFilter {
    let looksSecret: @Sendable (String) -> Bool
    private(set) var leftOut = 0
    private var inKey = false, awaitsValue = false
    init(_ f: @escaping @Sendable (String) -> Bool) { looksSecret = f }

    private static let label = try! NSRegularExpression(pattern: "^[\\W_]*(?:[\\w' ]{0,30} )?(?:pass ?words?|passwd|pass ?codes?|pwd|mots? de passe|mdp|pin|cvv2?|cvc2?|iban|api keys?|cles? api|secrets?|tokens?|seed phrase|recovery (?:codes?|phrase|key)|codes? de (?:recuperation|secours)|passport number|card number|numero de (?:carte|passeport)|social security number|numero de securite sociale)[\\W_]*$", options: .caseInsensitive)
    private static func fold(_ s: String) -> String { s.folding(options: .diacriticInsensitive, locale: nil).replacingOccurrences(of: "\u{2019}", with: "'") }
    /// A name such as "Password" and nothing more: what it names stands on the next line, in the next cell or in the column under it.
    static func isLabel(_ s: String) -> Bool { guard s.count < 60 else { return false }; let f = fold(s); return label.firstMatch(in: f, range: NSRange(f.startIndex..., in: f)) != nil }
    func isSecret(_ s: String) -> Bool { MayBeSecret.at(s) && (looksSecret(s) || MemoryRules.isSecret(s)) }

    mutating func keeps(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        if inKey { leftOut += 1; if t.contains("-----END") { inKey = false }; return false }
        if t.isEmpty { return true }
        if t.contains("-----BEGIN"), t.contains("KEY") || t.contains("PGP") { inKey = !t.contains("-----END"); leftOut += 1; return false }
        if awaitsValue { awaitsValue = false; if !t.hasPrefix("#") { leftOut += 1; return false } }
        if Self.isLabel(t) { awaitsValue = true; leftOut += 1; return false }
        if isSecret(t) { leftOut += 1; return false }
        return true
    }
    mutating func dropped(_ n: Int = 1) { leftOut += n }
    /// Every line that may be kept.
    mutating func clean(_ text: String) -> [String] { var out: [String] = []; for l in text.split(separator: "\n", omittingEmptySubsequences: false) { let s = String(l); if keeps(s) { out.append(s) } }; return out }
}

/// Most lines of a diary or a recipe hold nothing the slow rules could find. This looks for the least that any of them needs, and says yes when in doubt.
enum MayBeSecret {
    private static let roots = ["pass", "mot", "mdp", "pwd", "pin", "cvv", "cvc", "crypto", "iban", "otp", "cred", "identif", "log", "ssn", "secu", "sécu", "insur", "nir", "seed", "reco", "réc", "key", "cle", "clé", "tok", "jet", "cod", "num", "digi", "comb", "secret", "wi", "phrase", "begin", "sort", "carte", "card", "compte", "account", "visa", "bank", "banq", "tax", "impot", "impôt", "fisc", "licen", "permis", "séjour", "sejour", "rib", "bic"]
    static func at(_ s: String) -> Bool {
        var run = 0, digits = 0
        for c in s.unicodeScalars {
            if c.value >= 48 && c.value <= 57 { digits += 1; if digits > 2 { return true } }
            if c.value == 32 || c.value == 9 { run = 0 } else { run += 1; if run >= 14 { return true } }
            if c.value > 0x2000 { return true }                      // look alikes and hidden characters go to the full rules
        }
        let l = s.lowercased()
        if roots.contains(where: l.contains) { return true }
        // One lone word, or figures read aloud.
        let words = l.split { $0 == " " || $0 == "," }
        return words.count == 1 && s.count >= 8 || words.filter { spelled.contains(String($0)) }.count >= 4
    }
    private static let spelled: Set<String> = ["zero", "zéro", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "un", "deux", "trois", "quatre", "cinq", "sept", "huit", "neuf"]
}
