import Foundation
import GlideBrain
import GlideSafety

/// Reads the files of the simulated Mac as `FolderReader` reads the real ones: texts and PDF, names of folders, and the same reasons for no.
final class SimPapers: PaperReading, @unchecked Sendable {
    private let mac: SimMac; init(_ m: SimMac) { mac = m }
    func read(_ path: String, limit: Int, asked: String) async -> [Paper] {
        var p = path; if p.hasPrefix(SimMac.home.path) { p = "~" + p.dropFirst(SimMac.home.path.count) }; while p.count > 1, p.hasSuffix("/") { p.removeLast() }
        let files = mac.snapshotOfFiles(), last = String(p.split(separator: "/").last ?? ""), dir = Desk.parent(p)
        func inside(_ d: String) -> [String] { files.filter { Desk.parent($0) == d }.sorted() }
        func one(_ f: String, _ many: Bool) -> Paper {
            guard files.contains(f) else { return Paper(f, .unread, "no such file") }
            guard f.hasSuffix(".txt") || f.hasSuffix(".pdf") else { return Paper(f, .unread, "not a text, look at it in its app") }
            if let why = ReadPolicy.leftOut(f, asked: asked, many: many) { return Paper(f, .unread, why) }
            let t = ReadPolicy.hidden(mac["text " + f]); return t.isEmpty ? Paper(f, .unread, "it holds no text, it may be a scan") : Paper(f, .text, t)
        }
        if last.contains(where: { "*?[".contains($0) }) { let hit = inside(dir).filter { !$0.hasSuffix("/") && fnmatch(last, String($0.split(separator: "/").last!), 0) == 0 }; return hit.isEmpty ? [Paper(p, .unread, "no such file")] : hit.prefix(limit).map { one($0, true) } }
        if files.contains(p + "/") || ["~", "~/Desktop", "~/Documents", "~/Downloads", "~/Pictures"].contains(p) { return [Paper(p, .folder, inside(p).map { $0.split(separator: "/").last! + ($0.hasSuffix("/") ? "/" : "") }.joined(separator: ", "))] }
        return [one(p, false)]
    }
}
