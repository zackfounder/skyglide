import Foundation
import GlideKit
import PDFKit

/// Which files may be read without opening them, for a long task: documents in the user's own folders, and nothing else.
/// Reading changes nothing, so it asks nothing. What looks like a password, a key or a bank paper by its name is left out, and hidden, system and library folders are never opened.
public struct ReadPolicy: Sendable {
    public enum Answer: Equatable, Sendable { case text(String), names([String]), no(String) }
    let files: FilePolicy
    static let kinds: Set<String> = ["txt", "md", "markdown", "csv", "tsv", "rtf", "docx", "pdf"], largest = 20_000_000, names = 400
    public init(files: FilePolicy = FilePolicy()) { self.files = files }

    private static let secret = try! NSRegularExpression(pattern: "passwor[dt]|passphrase|passkey|mots? de passe|\\bmdp\\b|secret|credential|identifiants|recovery|r[ée]cup[ée]ration|seed|wallet|portefeuille|private.?key|cl[ée]s? (priv|api|de)|api.?key|token|2fa|otp|one.?time|usage unique|\\biban\\b|carte bancaire|credit.?card|\\bcvv\\b|\\bpins?\\b", options: .caseInsensitive)
    static func isPrivate(_ name: String) -> Bool { let n = name.precomposedStringWithCanonicalMapping.replacingOccurrences(of: "[_.-]", with: " ", options: .regularExpression); return secret.firstMatch(in: n, range: NSRange(n.startIndex..., in: n)) != nil }

    /// Papers about the user's money. Not secret as such, so one of them may be read when the user's own words speak of that kind.
    private static let money = [("bank", "banks?|banques?|bancaires?|releves?|statements?|ribs?|virements?"), ("tax", "tax|taxes|impots?|imposition|fiscal|fiscale|fiscaux|w ?2|1040"), ("pay", "pay ?slips?|pay ?stubs?|payroll|salar(?:y|ies)|salaires?|(?:bulletins?|fiches?) (?:de )?(?:paie|paye|salaire)|paies?")]
        .map { ($0.0, try! NSRegularExpression(pattern: "(?<![a-z])(?:" + $0.1 + ")(?![a-z])")) }
    private static func about(_ s: String) -> Set<String> {
        let t = s.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased().replacingOccurrences(of: "[_.\\s-]+", with: " ", options: .regularExpression)
        return Set(money.filter { $0.1.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil }.map(\.0))
    }
    /// Why this one stays unread, or nil. `asked`: the user's own words. `many`: it came with a pattern, and nobody named it.
    public static func leftOut(_ path: String, asked: String, many: Bool) -> String? {
        let kinds = about(path); guard !kinds.isEmpty else { return nil }
        if many { return "left out, by its name it is a bank, tax or pay paper" }
        // "Not my bank statements" speaks of them too, and means the opposite.
        let meant = asked.components(separatedBy: CharacterSet(charactersIn: ".,;:!?\n")).filter { $0.range(of: "\\b(?:not|never|no|except|without|leave|ignore|skip|ne|pas|jamais|sans|sauf)\\b|n['\u{2019}]t\\b|\\bn['\u{2019}]", options: [.regularExpression, .caseInsensitive]) == nil }.reduce(into: Set<String>()) { $0.formUnion(about($1)) }
        return kinds.isSubset(of: meant) ? nil : "left out, by its name it is a bank, tax or pay paper, and the request does not speak of one"
    }
    private static let iban = try! NSRegularExpression(pattern: "(?<![A-Za-z0-9])[A-Z]{2}[0-9]{2}(?:[ -]?[A-Z0-9]{4}){2,7}(?:[ -]?[A-Z0-9]{1,4})?(?![A-Za-z0-9])", options: .caseInsensitive)
    /// Account and card numbers never leave, whoever asked for the paper.
    public static func hidden(_ text: String) -> String {
        var t = text
        for r in iban.matches(in: t, range: NSRange(t.startIndex..., in: t)).reversed() { if let x = Range(r.range, in: t), isIBAN(String(t[x])) { t.replaceSubrange(x, with: "[account number hidden]") } }
        for r in Secrets.digits.matches(in: t, range: NSRange(t.startIndex..., in: t)).reversed() { if let x = Range(r.range, in: t), Secrets.luhn(t[x].compactMap(\.wholeNumberValue)) { t.replaceSubrange(x, with: "[card number hidden]") } }
        return t
    }
    /// Two letters of a country, then the check that every IBAN passes. When spaces took a word too many with it, the shorter ones are tried.
    private static func isIBAN(_ s: String) -> Bool {
        let c = s.uppercased().filter { $0.isLetter || $0.isNumber }
        return (15...max(15, min(34, c.count))).contains { n in
            guard c.count >= n else { return false }; let p = c.prefix(n), t = p.dropFirst(4) + p.prefix(4)
            return t.reduce(0) { m, ch in let v = Int(String(ch), radix: 36) ?? 0; return (m * (v > 9 ? 100 : 10) + v) % 97 } == 1
        }
    }

    /// The files that a path stands for. A pattern may only be its last part.
    public func find(_ raw: String) -> [(shown: String, answer: Answer?)] {
        let last = (raw as NSString).lastPathComponent
        guard last.contains(where: { "*?[".contains($0) }) else { return [(raw, nil)] }
        let dir = (raw as NSString).deletingLastPathComponent
        guard let r = files.resolve(dir), r.zone == .normal || r.zone == .root else { return [(raw, .no("not one of your own folders"))] }
        let hit = files.matches(last, in: r.path); return hit.isEmpty ? [(raw, .no("no such file"))] : hit.prefix(Self.names).map { (dir + "/" + $0, nil) }
    }
    public func read(_ raw: String) -> Answer {
        guard let r = files.resolve(raw), r.zone == .normal || r.zone == .root else { return .no("not one of your own folders") }
        var isDir: ObjCBool = false; guard FileManager.default.fileExists(atPath: r.path, isDirectory: &isDir) else { return .no("no such file") }
        if isDir.boolValue {
            guard (r.path as NSString).pathExtension.isEmpty || !["app", "bundle", "photoslibrary"].contains((r.path as NSString).pathExtension.lowercased()) else { return .no("not a folder of files") }
            let all = ((try? FileManager.default.contentsOfDirectory(atPath: r.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
            return .names(all.prefix(Self.names).map { n in var d: ObjCBool = false; return FileManager.default.fileExists(atPath: r.path + "/" + n, isDirectory: &d) && d.boolValue ? n + "/" : n } + (all.count > Self.names ? ["(\(all.count - Self.names) more)"] : []))
        }
        // The real name counts, not the one of a link to it, and every folder above it.
        guard !raw.split(separator: "/").contains(where: { Self.isPrivate(String($0)) }), !r.path.dropFirst(files.home.count).split(separator: "/").contains(where: { Self.isPrivate(String($0)) }) else { return .no("its name says it is private, so it was not opened") }
        let url = URL(fileURLWithPath: r.path), kind = url.pathExtension.lowercased()
        guard Self.kinds.contains(kind) else { return .no("not a text, look at it in its app") }
        guard let v = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .ubiquitousItemDownloadingStatusKey]), v.isRegularFile == true, let n = v.fileSize, n <= Self.largest else { return .no("too large to read at once") }
        if let s = v.ubiquitousItemDownloadingStatus, s == .notDownloaded { return .no("it is only in iCloud, open it in its app") }
        let text: String?
        switch kind {
        case "pdf": text = PDFDocument(url: url).flatMap { $0.isLocked ? nil : $0.string }
        case "rtf", "docx": text = try? NSAttributedString(url: url, options: [.documentType: kind == "rtf" ? NSAttributedString.DocumentType.rtf : .officeOpenXML], documentAttributes: nil).string
        default: text = (try? Data(contentsOf: url)).flatMap { String(data: $0, encoding: .utf8) ?? String(data: $0, encoding: .windowsCP1252) }
        }
        guard let t = text?.trimmingCharacters(in: .whitespacesAndNewlines) else { return .no("it could not be read, open it in its app") }
        return t.isEmpty ? .no("it holds no text, it may be a scan") : .text(t)
    }
}
