import Foundation

/// How the user wants one big task done. Written in the window that a double tap on Option opens.
public struct BigTask: Sendable, Equatable {
    /// `auto` lets Skyglide choose, step by step. The others say who does the thinking.
    public enum Brain: String, Sendable, CaseIterable, Codable { case auto, quick, balanced, best }
    public var brain = Brain.auto
    /// Works in an app of its own while the user goes on.
    public var behind = false
    public init(brain: Brain = .auto, behind: Bool = false) { self.brain = brain; self.behind = behind }

    /// Kept beside the request, by its id, since a request is copied and cleaned on its way. Says nothing about what is allowed.
    public final class Shelf: @unchecked Sendable {
        private let lock = NSLock(); private var all: [(UUID, BigTask)] = [], byWords: [Int: BigTask] = [:]
        public init() {}
        public func put(_ t: BigTask, for id: UUID) { lock.withLock { all.append((id, t)); if all.count > 20 { all.removeFirst() } } }
        /// Remembers which words it was asked with, without keeping them, so that an answer to a question goes on in the same way.
        public func said(_ words: String, _ t: BigTask) { lock.withLock { if byWords.count > 50 { byWords = [:] }; byWords[words.hashValue] = t } }
        public func from(_ words: [String]) -> BigTask? { lock.withLock { words.lazy.compactMap { self.byWords[$0.hashValue] }.last } }
        public func of(_ id: UUID) -> BigTask? { lock.withLock { all.last { $0.0 == id }?.1 } }
    }
    public static let shelf = Shelf()

    // MARK: Numbered steps
    private static func number(_ line: Substring) -> (n: Int, rest: Substring)? {
        let t = line.drop { $0 == " " }, d = t.prefix { $0.isASCII && $0.isNumber }
        guard let n = Int(d), n < 1000, let mark = t.dropFirst(d.count).first, mark == "." || mark == ")" else { return nil }
        let rest = t.dropFirst(d.count + 1); return rest.isEmpty || rest.first == " " ? (n, rest.drop { $0 == " " }) : nil
    }
    /// At least two numbered lines: the user has written the steps down.
    public static func hasSteps(_ s: String) -> Bool { s.split(separator: "\n").filter { number($0).map { !$0.rest.isEmpty } ?? false }.count > 1 }
    /// Every line with words gets its number. Lines that have one get the right one.
    public static func numbered(_ s: String) -> String {
        let lines = s.split(separator: "\n", omittingEmptySubsequences: true).map { number($0)?.rest ?? $0.drop { $0 == " " } }.filter { !$0.isEmpty }
        return lines.isEmpty ? "1. " : lines.enumerated().map { "\($0 + 1). \($1)" }.joined(separator: "\n")
    }
    /// Return at the end of a numbered line begins the next one, and Return on an empty number ends the list. Nil: leave the text as it is.
    public static func afterReturn(_ old: String, _ new: String) -> String? {
        guard new == old + "\n", let last = old.split(separator: "\n", omittingEmptySubsequences: false).last, let (n, rest) = number(last) else { return nil }
        return rest.isEmpty ? String(old.dropLast(last.count)) : new + "\(n + 1). "
    }
}
