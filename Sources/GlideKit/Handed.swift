import Foundation

/// Work that a Claude asked for and that is being done for the user. Set around one step by Skyglide's own code, read by the safety gate.
/// The words of such a step came from a screen or a chat, so they never count as the user's own.
public struct Handed: Sendable, Equatable {
    @TaskLocal public static var now: Handed?

    /// What the step writes, compared letter by letter with what the session or the chat said.
    public let values: Set<String>
    /// Those of them that are DNS records anybody may read, such as a DKIM key. They look like secrets and are not.
    public let records: Set<String>
    /// The step names something that must be asked, so no second opinion may clear a question about it.
    public let careful: Bool
    /// Skyglide's own report, on its way into the Claude session that asked for the work. Nothing else is covered by it.
    public let report: String?
    /// The DNS records of all the steps that belong together, so that one question can list them all. `job` is the same for each of those steps.
    public var job: UUID?, plan: [DNSRecord] = []
    public init(values: Set<String> = [], records: Set<String> = [], careful: Bool = false, report: String? = nil) { self.values = values; self.records = records; self.careful = careful; self.report = report }

    private static let open = try! NSRegularExpression(pattern: "^\"?(v=(spf1|dkim1|dmarc1|bimi1|stsv1|tlsrptv1)\\b|k=rsa; ?p=|p=mi[gi]|ms=ms[0-9]|vc-domain-verify=|[a-z0-9-]{2,30}[-_](site[-_]|domain[-_])?verif[a-z]*(-code)?[=:])", options: .caseInsensitive)
    /// What a TXT record holds is public by nature. `host` is the record's name: verification names start with an underscore.
    public static func isPublicRecord(_ v: String, host: String = "") -> Bool {
        host.hasPrefix("_") && !v.contains(where: \.isWhitespace) || open.firstMatch(in: v, range: NSRange(v.startIndex..., in: v)) != nil
    }
}

/// One line of a DNS table, as it is written there.
public struct DNSRecord: Sendable, Hashable {
    public static let types: Set<String> = ["A", "AAAA", "CNAME", "MX", "TXT", "CAA", "SRV", "NS"]
    public let type: String, name: String, value: String, priority: String
    /// Nil when it is not a whole record.
    public init?(type: String, name: String, value: String, priority: String = "") {
        func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        let t = trim(type).uppercased(), n = trim(name), v = trim(value)
        guard Self.types.contains(t), !n.isEmpty, !v.isEmpty, !n.contains(where: \.isWhitespace), !v.hasSuffix("…"), !v.hasSuffix("...") else { return nil }
        self.type = t; self.name = n; self.value = v; self.priority = trim(priority)
    }
}
