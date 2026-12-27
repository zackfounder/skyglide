import Foundation

/// The one rule for what may stay after a task: today's tasks, finished pages, the progress of a long task. Ask it again each time something is written down.
/// `isUnkept` is the mark of work that was under way in private or sensitive mode, used a saved password, or came from a chat. Whoever keeps something passes that mark on
/// to all that grows out of the work: "make it shorter" is still about the private letter when private mode is long off.
public struct KeepRule: Sendable {
    /// False while private or sensitive mode is on.
    public var isOpen: @Sendable () -> Bool
    /// By bundle ID.
    public var isBlocked: @Sendable (String) -> Bool
    public var holdsSecret: @Sendable (String) -> Bool
    public init(isOpen: @escaping @Sendable () -> Bool = { true }, isBlocked: @escaping @Sendable (String) -> Bool = { _ in false }, holdsSecret: @escaping @Sendable (String) -> Bool = { _ in false }) {
        self.isOpen = isOpen; self.isBlocked = isBlocked; self.holdsSecret = holdsSecret
    }
    /// `words`: all that would be written down. `apps`: what it was made from.
    public func allows(isUnkept: Bool, apps: [String] = [], words: String = "") -> Bool { !isUnkept && isOpen() && !apps.contains(where: isBlocked) && !holdsSecret(words) }
}
