import Foundation
import GlideKit

/// A private, local list of what Skyglide did. Never what was typed, read or seen.
public final class ActionLog: @unchecked Sendable {
    public struct Entry: Codable, Sendable, Equatable { public var at: Date, request: String, kind: String, app: String, label: String, result: String }
    private let queue = DispatchQueue(label: "glide.log"), file: URL?, maxBytes: Int, keep: Int
    public init(file: URL? = nil, maxBytes: Int = 1_000_000, keep: Int = 3) { self.file = file; self.maxBytes = maxBytes; self.keep = keep }

    public func write(_ e: Entry) {
        guard let file else { return }
        queue.sync {
            let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = [.sortedKeys]
            guard var d = try? enc.encode(e) else { return }
            d.append(10)
            let fm = FileManager.default
            try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if let n = (try? fm.attributesOfItem(atPath: file.path))?[.size] as? Int, n + d.count > maxBytes {
                try? fm.removeItem(atPath: file.path + ".\(keep)")
                for i in stride(from: keep - 1, to: 0, by: -1) { try? fm.moveItem(atPath: file.path + ".\(i)", toPath: file.path + ".\(i + 1)") }
                try? fm.moveItem(atPath: file.path, toPath: file.path + ".1")
            }
            let fd = open(file.path, O_WRONLY | O_APPEND | O_CREAT | O_NOFOLLOW, 0o600)
            guard fd >= 0 else { return }
            fchmod(fd, 0o600); _ = d.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, d.count) }; close(fd)
        }
    }
    /// A short button name. Anything that could be content is dropped.
    static func short(_ label: String) -> String {
        if Secrets.find(in: label) != nil || Shield.shared.holds(label) { return "[hidden]" }
        let words = Fold.visible(label).split(whereSeparator: \.isWhitespace).map { w in w.contains("@") || w.filter(\.isNumber).count >= 3 || w.contains("/") || w.contains(where: { "€$£".contains($0) }) ? "[hidden]" : String(w) }
        let s = words.joined(separator: " "); return s.count > 24 ? String(s.prefix(23)) + "…" : s
    }
    /// Lines from other modules are free text, so only known words get through.
    static let words: Set<String> = ["start", "started", "done", "step", "steps", "failed", "fail", "ok", "retry", "undo", "undone", "stopped", "stop", "timeout", "asked", "approved", "refused", "blocked", "pressed", "press", "set", "text", "typed", "opened", "open", "moved", "created", "trashed", "scrolled", "key", "menu", "app", "url", "model", "fast", "strong", "turn", "plan", "check", "checked", "look", "looked", "request", "routine", "chat", "voice", "limit", "error", "cost", "eur", "usd", "ms", "seconds", "not", "found", "changed", "unchanged", "of", "in", "for", "and", "with", "session", "restart", "restarted", "cancelled", "interrupted", "resumed", "instant", "lane"]
    static func scrub(_ line: String) -> String {
        var out: [String] = []
        for t in Fold(String(line.prefix(400))).tokens { let w = words.contains(t) || (t.count <= 3 && t.allSatisfy(\.isNumber)) ? t : "·"; if w != "·" || out.last != "·" { out.append(w) } }
        return String(out.joined(separator: " ").prefix(120))
    }
}
