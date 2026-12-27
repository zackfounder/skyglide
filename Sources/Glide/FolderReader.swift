import Foundation
import GlideBrain
import GlideSafety

/// The files a long task asks for, read without opening a window for each. The policy decides what may be read, and a text with a password or a key in it stays here.
final class FolderReader: PaperReading, @unchecked Sendable {
    private let policy: ReadPolicy, secret: @Sendable (String) -> Bool, blocked: @Sendable () -> Bool
    /// `blocked`: the user has shut Skyglide out of the Finder, so it does not go round it either.
    init(policy: ReadPolicy = ReadPolicy(), secret: @escaping @Sendable (String) -> Bool, blocked: @escaping @Sendable () -> Bool) { self.policy = policy; self.secret = secret; self.blocked = blocked }
    func read(_ path: String, limit: Int, asked: String) async -> [Paper] {
        guard !blocked() else { return [Paper(path, .unread, "the user does not want Skyglide in the Finder")] }
        let many = (path as NSString).lastPathComponent.contains { "*?[".contains($0) }
        return await Task.detached(priority: .userInitiated) { [policy, secret] in
            policy.find(path).prefix(limit).map { shown, no -> Paper in
                switch no ?? policy.read(shown) {
                case .text(let raw):
                    if let why = ReadPolicy.leftOut(shown, asked: asked, many: many) { return Paper(shown, .unread, why) }
                    let t = ReadPolicy.hidden(raw); return secret(t) ? Paper(shown, .unread, "it holds what looks like a password or a key") : Paper(shown, .text, t)
                case .names(let n): return Paper(shown, .folder, n.joined(separator: ", "))
                case .no(let why): return Paper(shown, .unread, why)
                }
            }
        }.value
    }
}
