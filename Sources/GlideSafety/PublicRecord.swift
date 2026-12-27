import Foundation
import GlideKit

/// Long codes that are published on purpose: the public half of a mail signing key, a proof of ownership in a DNS record, a public SSH key.
/// They look like keys, so the rule for secrets would refuse them. Only these exact shapes pass, only as the whole text of a field, and anything that also looks like a private key or a service token stays refused.
enum PublicRecord {
    /// How the public keys of a mail signature begin: RSA with 1024, 2048 or 4096 bits. A private key begins differently.
    private static let rsa = ["MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQ", "MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEA", "MIICIjANBgkqhkiG9w0BAQEFAAOCAg8AMIICCgKCAgEA"]
    private static let ssh = Secrets.regex("^(ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI[A-Za-z0-9+/]{43}|ssh-rsa AAAAB3NzaC1yc2EAAAADAQAB[A-Za-z0-9+/]{100,1500}={0,2})( [A-Za-z0-9._@-]{1,60})?$")
    private static let proof = Secrets.regex("^[a-z][a-z0-9]*(-[a-z0-9]+){0,4}-(verification|verify|validation)=[A-Za-z0-9_-]{8,120}$")

    static func isPublic(_ raw: String) -> Bool {
        let s = Secrets.clean(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count <= 2_000, !s.contains("\n"), !Fold(raw).deceptive, !Secrets.keys.contains(where: { !Secrets.hits($0, s).isEmpty }) else { return false }
        if !Secrets.hits(proof, s).isEmpty { return Set(s.prefix { $0 != "=" }.split(separator: "-").map(String.init)).isDisjoint(with: ["key", "secret", "token", "password", "api", "private", "recovery", "backup", "login", "otp", "account", "email", "mail", "sms", "phone", "session", "auth", "code", "user", "signin", "pin", "mfa", "2fa", "seed", "wallet", "bank", "reset", "credential"]) }
        if !Secrets.hits(ssh, s).isEmpty { return s.split(separator: " ").count < 3 || Secrets.find(in: String(s.split(separator: " ")[2])) == nil }
        return isMailKey(s)
    }
    /// "v=DKIM1; k=rsa; p=…", also when it is cut into quoted pieces of 255 characters, as some places want it.
    private static func isMailKey(_ s: String) -> Bool {
        guard s.filter({ $0 == "\"" }).count % 2 == 0 else { return false }
        let tags = s.replacingOccurrences(of: "\"\\s*\"", with: "", options: .regularExpression).replacingOccurrences(of: "\"", with: "").split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard tags.first == "v=DKIM1", tags.count <= 8 else { return false }
        var kind = "rsa", key = ""
        for t in tags.dropFirst() {
            guard let i = t.firstIndex(of: "=") else { return false }
            let name = t[..<i].trimmingCharacters(in: .whitespaces), v = t[t.index(after: i)...].filter { !$0.isWhitespace }
            switch name {
            case "k": kind = v
            case "p": guard key.isEmpty else { return false }; key = v
            case "h", "s", "t", "g": guard v.count <= 20 else { return false }
            default: return false      // "n=" holds free text, where anything could hide
            }
        }
        guard key.range(of: "^[A-Za-z0-9+/]+={0,2}$", options: .regularExpression) != nil else { return false }
        return kind == "ed25519" ? key.count == 44 && key.hasSuffix("=") : kind == "rsa" && key.count <= 800 && rsa.contains { key.hasPrefix($0) }
    }
}
