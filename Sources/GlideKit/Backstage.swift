import Foundation

/// A task that works behind the user's back, on request: "in the background, …". While it runs, the task has an app of its own, which need not be the one in front.
/// Nothing comes to the front, the real mouse is never used, and no key is sent to an app the user is working in at that moment.
/// It never widens what is allowed: the gate asks and refuses as always.
public final class Backstage: @unchecked Sendable {
    public static let shared = Backstage()
    private let lock = NSLock(); private var turn: UUID?, app: AppRef?
    public init() {}

    public var isOn: Bool { lock.withLock { turn != nil } }
    /// The app the task works in. Nil when no such task runs.
    public var at: AppRef? { lock.withLock { turn == nil ? nil : app } }
    public func begin(_ id: UUID, in front: AppRef?) { lock.withLock { turn = id; app = front } }
    public func move(to new: AppRef) { lock.withLock { if turn != nil { app = new } } }
    /// Only the task that began it ends it: an old one may finish after a new one has begun.
    public func end(_ id: UUID) { lock.withLock { if turn == id { turn = nil; app = nil } } }

    /// The request without the words that ask for it, or nil when it does not ask. "Change the background" and "a tree in the background" are about a picture.
    public static func read(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let how = "(?:in the background|en arri[eè]re[- ]plan|en t[aâ]che de fond|en fond|while i (?:keep|go on|continue|carry on|am|'m|’m)?\\s*(?:on )?(?:work|using|use|do)(?:ing)?(?: (?:on )?(?:my (?:mac|computer)|something else|other things))?|pendant que je (?:travaille|continue|fais autre chose)|without (?:taking|using) (?:over )?my (?:screen|mouse)|sans prendre (?:mon [eé]cran|ma souris))"
        func cut(_ p: String) -> String? {
            guard let r = t.range(of: p, options: [.regularExpression, .caseInsensitive]) else { return nil }
            var s = t; s.removeSubrange(r); s = s.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",:;")))
            return s.count > 2 ? s : nil
        }
        if let s = cut("^(?:please |glide,? |skyglide,? )*(?:work |run |go )?" + how + "(?:\\s*[,:]\\s*|\\s+(?!of\\b|is\\b|de\\b|du\\b|est\\b))") { return s }
        // At the end it can also be the place of something in a picture.
        if t.range(of: "\\b(draw|paint|put|add|place|picture|photo|image|poster|logo|scene|illustration|slide|dessine|mets|ajoute|place|affiche|sc[eè]ne)\\b", options: [.regularExpression, .caseInsensitive]) != nil,
           t.range(of: "(do|run|work on|keep) (it|this|that) in the background[.!]?$|(fais|lance)[- ](le|la|ça|ca) en (arri[eè]re[- ]plan|fond)[.!]?$|(while i|pendant que je)", options: [.regularExpression, .caseInsensitive]) == nil { return nil }
        return cut("[,;.]?\\s*(?:and |et )?(?:(?:do|run|keep) (?:it|this|that) |(?:fais|lance)[- ](?:le|la|ça|ca) )?" + how + "\\s*[.!]?$")
    }
}
