/// How one round of a small game went, as the game itself counted it.
public struct PlayState: Codable, Sendable, Equatable {
    public var ready = false, started = false, done = false, trouble = ""
    /// 1 only when the round was played as the page asks. `good` and `bad` are presses, `missed` is what was let go by.
    public var reward = 0.0, good = 0, bad = 0, missed = 0, rounds = 0
    /// Milliseconds from the moment the page changed to the press it felt, on the page's own clock.
    public var reactions: [Double] = []
    public init() {}
}
