import AppKit
import Foundation
import GlideKit

/// The clipboard, as far as the safety checks need it: is there a password or key on it, and did it change. No test touches the real one.
public protocol Clipboard: Sendable {
    /// Goes up with every change.
    var count: Int { get }
    var content: ClipContent { get }
    func clear()
}
public enum ClipContent: Sendable, Equatable {
    /// Nothing, or no text: a picture, a file.
    case none
    /// The plain text, and what else could be pasted, such as the same with its formats.
    case text(String, more: [String])
    /// There is text, and macOS does not let Skyglide read it.
    case closed
}
public struct SystemClipboard: Clipboard {
    private let board: @Sendable () -> NSPasteboard
    public init() { board = { .general } }
    /// For a test: a clipboard of its own, with a name nobody else uses.
    init(named n: String) { board = { NSPasteboard(name: .init(n)) } }
    public var count: Int { board().changeCount }
    public var content: ClipContent {
        let b = board(), kinds = Set((b.pasteboardItems ?? []).flatMap(\.types) + (b.types ?? []))
        let words: [NSPasteboard.PasteboardType] = [.string, .html, .rtf, .tabularText], there = words.filter(kinds.contains)
        guard !there.isEmpty else { return .none }
        // More than one thing can lie on it, and each could be pasted.
        let plain = (b.pasteboardItems ?? []).compactMap { $0.string(forType: .string) }.joined(separator: "\n"), text = plain.isEmpty ? b.string(forType: .string) ?? "" : plain, more = there.filter { $0 != .string }.compactMap { b.string(forType: $0) }
        return text.isEmpty && more.isEmpty ? .closed : .text(text, more: more)
    }
    public func clear() { board().clearContents() }
}

/// A page can put a value on the clipboard by its own button, whatever that button is called. So a paste is judged by what lies there, not by how it got there.
extension Gate {
    /// A password or key lies on the clipboard, or nobody can tell. Always false while there is nothing to hide.
    func clipIsSecret() -> Bool {
        guard shield.isUp else { return false }
        guard let clips else { return true }
        switch clips.content {
        case .none: return false
        case .closed: return true
        case .text(let t, let more): return shield.holds(t) || !Shield.keys(in: t).isEmpty || more.contains(where: shield.knows)
        }
    }
    /// The number of the clipboard before a step that could copy something, or nil when nothing need be watched. In a window nobody knows, only a password or key counts.
    func clipBefore(_ a: AuthorizedAction) -> (count: Int, hides: Bool)? {
        guard shield.isUp, let clips else { return nil }
        switch a.action { case .press, .point, .key, .menu, .drag: break; default: return nil }
        return (clips.count, a.snapshot.map(shield.hides) ?? false)
    }
    /// What a step put on the clipboard goes, when it came from a window that hides something, or is itself a password or key. True when it was emptied.
    @discardableResult func tidyClip(_ was: (count: Int, hides: Bool)) -> Bool {
        guard let clips, clips.count != was.count, clips.content != .none, was.hides || clipIsSecret() else { return false }
        clips.clear(); return true
    }
}
