import Foundation

/// A page of web search results: where the links go is public, the words beside them may have been planted.
public enum ResultPage {
    private static let hosts: Set<String> = ["google.com", "google.fr", "bing.com", "duckduckgo.com", "ecosia.org", "qwant.com"]
    /// `address` is host and path, as a snapshot has it.
    public static func isOne(_ address: String) -> Bool {
        let p = address.lowercased().split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard let h = p.first else { return false }
        let host = h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
        return hosts.contains(host) && (p.count == 1 ? host == "duckduckgo.com" || host == "qwant.com" : p.count == 2 && p[1] == "search")
    }
}
