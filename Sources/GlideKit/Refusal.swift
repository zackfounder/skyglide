import Foundation

/// Why something was not done, as a person wants to hear it: first what happened, then what to do or say instead.
public struct Refusal: Sendable, Equatable {
    public let title, next: String

    /// The first sentence is what happened. The rest says what to do.
    public init(_ why: String) {
        let s = why.trimmingCharacters(in: .whitespacesAndNewlines)
        let end = s.range(of: "(?<=[.?])\\s+(?=[\\p{Lu}\u{201C}«])", options: .regularExpression)
        let first = end.map { String(s[..<$0.lowerBound]) } ?? s
        title = first.hasSuffix(".") && !first.hasSuffix("..") ? String(first.dropLast()) : first
        next = end.map { String(s[$0.upperBound...]) } ?? ""
    }

    private static let between: Character = "\u{1E}"
    /// Both languages in one text, for the checks that do not know who is asking. The gate picks one.
    public static func both(_ en: String, _ fr: String) -> String { en + String(between) + fr }
    public static func pick(_ s: String, _ l: Language) -> String {
        let p = s.split(separator: between, maxSplits: 1); return p.count == 2 ? String(p[l == .fr ? 1 : 0]) : s
    }
    /// A made-up address that holds a long code. The link stays refused, the rest of the task goes on.
    public static func isCodedLink(_ why: String) -> Bool { why.hasPrefix("That link contains something") || why.hasPrefix("Ce lien contient quelque chose") }
}
