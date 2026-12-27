/// What a public web task shows and how it graded itself.
public struct WebState: Codable, Sendable, Equatable {
    public var ready = false, task = "", done = false, reward = 0.0, reason = "", trouble = ""
    /// When the page was first touched, and when it was graded, on the clock of `nowMs`.
    public var first: Double?, at: Double?
    public init() {}
}
