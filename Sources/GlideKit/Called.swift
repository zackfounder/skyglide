import Foundation

/// How a request without the talk key began. The less it was a call, the more its words have to show that they are for Skyglide.
public enum Called: String, Sendable, Equatable {
    /// "Hey Glide", said to nobody else.
    case hey
    /// "Glide" alone, which is also a word and sounds like others.
    case name
    /// No name, right after a request.
    case onward
    /// No name, after a question of Skyglide.
    case answer
}
