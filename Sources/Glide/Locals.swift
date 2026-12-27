import Foundation
import GlideKit

/// What Skyglide answers by itself: timers, the brief, the day, volume and the like. The first skill that is certain takes the request.
final class Locals: @unchecked Sendable {
    private let skills: [LocalSkill]
    init(_ s: [LocalSkill]) { skills = s }
    /// Orders from a Claude chat, and anything said together with a second step, go to the agent.
    func answer(_ r: Request) async -> (LocalAnswer, LocalSkill)? {
        if case .chat = r.origin { return nil }
        for s in skills { if let a = await s.answer(r) { return (a, s) } }
        return nil
    }
}
