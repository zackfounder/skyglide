import Foundation
import GlideKit

/// What is left of a long task when the app ends in the middle of it: what the user asked for, the plan, and what was done. Enough to go on when the user says "go on".
/// No texts of documents, no typed texts, no words that a screen said. Private and sensitive mode write nothing.
public struct Unfinished: Codable, Equatable, Sendable {
    public struct Part: Codable, Equatable, Sendable { public var id: String, what: String, check: String, state: String }
    public var at: Date, wants: [String], parts: [Part], done: [String]
    public init(at: Date, wants: [String], parts: [Part], done: [String]) { self.at = at; self.wants = wants; self.parts = parts; self.done = done.suffix(200).map(Self.plain) }
    /// A step without what the screen answered to it: "Typed 4 letters into Body. It now says ..." ends before "It now says".
    static func plain(_ l: String) -> String { String((l.range(of: ". It now says").map { String(l[..<$0.lowerBound]) } ?? l).prefix(200)) }
    /// Older than this it is no longer gone on with.
    public static let lasts = 6 * 3600.0
    public var isFresh: Bool { let a = Date().timeIntervalSince(at); return a >= 0 && a < Self.lasts }
    /// Every text in it, for the one who looks for passwords before it is written.
    public var words: String { (wants + done + parts.flatMap { [$0.what, $0.check] }).joined(separator: "\n") }
}
/// Keeps at most one unfinished task. Nil means that there is none any more.
public protocol ProgressKeeping: AnyObject, Sendable {
    func save(_ u: Unfinished?)
    func last() -> Unfinished?
}

/// One small file that only the user's own account can open. It is gone as soon as the task has ended well.
public final class ProgressFile: ProgressKeeping, @unchecked Sendable {
    private let file: URL, secret: @Sendable (String) -> Bool, q = DispatchQueue(label: "glide.progress", qos: .utility)
    public init(file: URL, secret: @escaping @Sendable (String) -> Bool) { self.file = file; self.secret = secret; q.async { [self] in _ = load() } }
    public func save(_ u: Unfinished?) { q.async { [self] in
        guard let u, !secret(u.words), let d = try? JSONEncoder().encode(u) else { try? FileManager.default.removeItem(at: file); return }
        let fm = FileManager.default; try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Made with its rights from the start, then put in place in one step, so a crash leaves the old one or the new one.
        let new = file.appendingPathExtension("new"); try? fm.removeItem(at: new)
        guard fm.createFile(atPath: new.path, contents: d, attributes: [.posixPermissions: 0o600]) else { return }
        var v = URLResourceValues(); v.isExcludedFromBackup = true; var n = new; try? n.setResourceValues(v)
        if rename(new.path, file.path) != 0 { try? fm.removeItem(at: new) } else { expire(at: u.at) }
    } }
    public func last() -> Unfinished? { q.sync { load() } }
    /// Too old, or not readable: gone, whether anybody asks for it or not.
    private func load() -> Unfinished? {
        guard let d = try? Data(contentsOf: file) else { return nil }
        guard let u = try? JSONDecoder().decode(Unfinished.self, from: d), Date().timeIntervalSince(u.at) < lasts, u.isFresh else { try? FileManager.default.removeItem(at: file); return nil }
        expire(at: u.at); return u
    }
    private var clock: DispatchWorkItem?
    private func expire(at: Date) {
        clock?.cancel(); let w = DispatchWorkItem { [weak self] in _ = self?.load() }; clock = w
        q.asyncAfter(wallDeadline: .now() + max(0, lasts - Date().timeIntervalSince(at)) + 0.05, execute: w)
    }
    var lasts = Unfinished.lasts
    /// For the tests: everything asked for so far has reached the disk.
    func settle() { q.sync {} }
}
