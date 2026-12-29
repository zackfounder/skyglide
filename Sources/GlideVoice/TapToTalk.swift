import Foundation

/// A tap on the talk key, or a press in which only the name was said: listening goes on without the key and ends by itself.
/// Only decides. The time is handed in, so it can be tested.
public struct TapToTalk: Sendable {
    public enum Next: Equatable, Sendable { case wait, finish, cancel }
    /// A press this short without a word in it was a tap.
    public static let tap = 1.2
    /// Seconds without a word before it closes, silence after the last word that ends the request, and the longest request.
    static let patience = 6.0, pause = 1.3, most = 60.0

    /// Whether listening goes on when the key goes up.
    /// - Parameters: heard: everything so far, the name included. words: the request in it, without the name.
    public static func goesOn(held: TimeInterval, heard: String, words: String) -> Bool { words.isEmpty && (held < tap || !heard.isEmpty) }

    private let began: TimeInterval
    private var words = "", changed: TimeInterval
    public init(at now: TimeInterval) { began = now; changed = now }
    public var hasWords: Bool { !words.isEmpty }
    public mutating func next(_ said: String, at now: TimeInterval) -> Next {
        if said != words { words = said; changed = now }
        if now - began > Self.most { return words.isEmpty ? .cancel : .finish }
        if words.isEmpty { return now - changed > Self.patience ? .cancel : .wait }
        return now - changed > Self.pause ? .finish : .wait
    }
}
/// What the present press has heard, readable from the thread of the key.
public final class HeardSoFar: @unchecked Sendable {
    private let lock = NSLock(); private var all = "", cut = "", may = false
    public init() {}
    /// - Parameter mayGoOn: false while a line is being typed or a card waits, where a tap means something else.
    public func begin(mayGoOn: Bool) { lock.withLock { all = ""; cut = ""; may = mayGoOn } }
    public func set(_ heard: String, words: String) { lock.withLock { all = heard; cut = words } }
    public func goesOn(held: TimeInterval) -> Bool { lock.withLock { may && TapToTalk.goesOn(held: held, heard: all, words: cut) } }
}
