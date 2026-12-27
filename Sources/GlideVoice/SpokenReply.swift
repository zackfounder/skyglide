import Foundation

/// What was said while a card waits for a yes. Only a plain yes or no is one: "no, send it to Paul" is a new request.
public enum SpokenReply: Sendable, Equatable {
    case yes, no
    private static let sure = #"yes|yeah|yep|yup|ok|okay|sure|oui|ouais|d'accord|bien sur"#, go = #"please|sure|go ahead|go|do it|do that|send it|send|confirm|confirm it|i confirm|that's fine|it's fine|s'il (te|vous) plait|vas[- ]y|allez[- ]y|envoie[- ]?(le|la|les)?|envoyez[- ]?(le|la|les)?|fais[- ]le|faites[- ]le|confirme|confirmez|je confirme|c'est bon"#
    private static let not = #"no|nope|non|nan"#, leave = #"thanks|thank you|don't|don't send it|don't do it|do not|do not send it|cancel|cancel it|leave it|never mind|merci|surtout pas|pas maintenant|n'envoie pas|n'envoyez pas|ne l'envoie pas|ne l'envoyez pas|ne le fais pas|ne le faites pas|laisse|laissez|annule|annulez"#
    private static let agree = try! NSRegularExpression(pattern: "^((\\b(\(sure))\\b ?)+(\(go))?|(\(go)))( (please|\(go)))?$"), decline = try! NSRegularExpression(pattern: "^((\\b(\(not))\\b ?)+(\(leave))?|(\(leave)))$")
    public init?(_ text: String) {
        let t = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US")).lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "[.,;:!?\u{2026}]", with: " ", options: .regularExpression).split(separator: " ").joined(separator: " ")
        func fits(_ r: NSRegularExpression) -> Bool { r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil }
        if fits(Self.decline) { self = .no } else if fits(Self.agree) { self = .yes } else { return nil }
    }
}

/// The parts of one spoken request. Pressing the talk key again before the first text has arrived adds to it, and a mere tap takes nothing away.
public struct SpokenParts: Sendable {
    public enum Said: Sendable, Equatable { case wait, nothing, request(String) }
    private var parts: [(id: Int, text: String?)] = []
    public init() {}
    public var isEmpty: Bool { parts.isEmpty }
    public mutating func begin(_ id: Int) { parts.append((id, nil)) }
    /// Everything said so far, once no part is still being read or spoken. A part that was forgotten in between says nothing any more.
    public mutating func ended(_ id: Int, _ text: String) -> Said {
        guard let i = parts.firstIndex(where: { $0.id == id }) else { return .wait }
        parts[i].text = text
        guard parts.allSatisfy({ $0.text != nil }) else { return .wait }
        let all = parts.compactMap(\.text).filter { !$0.isEmpty }.joined(separator: " "); parts = []
        return all.isEmpty ? .nothing : .request(all)
    }
    public mutating func forget() { parts = [] }
}
