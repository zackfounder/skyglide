import Foundation
import GlideKit

/// A few short facts from ~/context-os that share words with the request. Used only by the maker's own copy, and only when that folder is there.
/// Read only: this type has no code that writes.
/// Only the files listed here are ever opened. Mail, meetings, logs, connections, customer and people files are not on the list.
public final class ContextOSSource: ContextSource, @unchecked Sendable {
    private let root: URL, lock = NSLock()
    private var cache: [Fact] = [], stamps: [String: Date] = [:]
    struct Fact { let text: String, words: Set<String> }

    private let owner: String
    /// The owner's own page carries the first name of whoever uses this Mac.
    var markdown: [String] { ["src/dossier.md"] + (owner.isEmpty ? [] : ["src/page-\(owner).md"]) + ["Agentic OS/Decisions.md"] }
    static let hiddenSections = ["people", "behind the scenes", "linkedin", "sources", "stripe", "database", "infrastructure", "gaps", "timeline", "rules for me"]
    static let maxFacts = 5, maxFact = 220, ceiling = 1_200

    public static var home: URL { URL(fileURLWithPath: NSHomeDirectory() + "/context-os") }
    public init(root: URL = home, owner: String = NSFullUserName()) { self.root = root; self.owner = Self.fold(String(owner.split(separator: " ").first ?? "")).filter { $0.isLetter || $0 == "-" } }
    /// The source to use: this one when its folder exists and the copy is the maker's own, else nothing.
    public static func ifPresent(root: URL = home, edition: Edition = .current) -> ContextSource {
        var dir: ObjCBool = false
        return !edition.isPublic && FileManager.default.fileExists(atPath: root.path, isDirectory: &dir) && dir.boolValue ? ContextOSSource(root: root) : NoContext()
    }

    /// `limit` is the most characters to return, never above 1200.
    public func facts(for request: String, limit: Int) async -> String {
        let want = Self.words(request).subtracting([owner]); guard !want.isEmpty, limit > 0 else { return "" }
        let all = load(); guard !all.isEmpty else { return "" }
        var rarity: [String: Double] = [:]
        for w in want { let n = all.filter { $0.words.contains(w) }.count; if n > 0 { rarity[w] = log(Double(all.count + 1) / Double(n)) } }
        let ranked = all.enumerated().compactMap { i, f -> (Double, Int, Fact)? in
            let hits = want.intersection(f.words)
            let score = hits.reduce(0) { $0 + (rarity[$1] ?? 0) }
            // One word shared with half the file says nothing.
            return hits.count > 1 || score > 2 ? (score, i, f) : nil
        }.sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 < $1.1 }
        var out: [String] = [], size = 0
        for (_, _, f) in ranked where out.count < Self.maxFacts {
            if size + f.text.count + 1 > min(limit, Self.ceiling) { continue }
            out.append(f.text); size += f.text.count + 1
        }
        return out.joined(separator: "\n")
    }

    // MARK: Reading

    private func load() -> [Fact] {
        lock.withLock {
            let files = markdown + ["data/metrics.json"]
            var now: [String: Date] = [:]
            for f in files { now[f] = (try? FileManager.default.attributesOfItem(atPath: root.appendingPathComponent(f).path))?[.modificationDate] as? Date }
            if now == stamps { return cache }
            var facts: [Fact] = [], seen = Set<String>()
            func add(_ s: String, _ heading: String) {
                guard let t = Self.clean(s), seen.insert(t).inserted else { return }
                facts.append(Fact(text: t, words: Self.words(heading + " " + t)))
            }
            for f in markdown { if let s = try? String(contentsOf: root.appendingPathComponent(f), encoding: .utf8) { Self.lines(s).forEach { add($0.1, $0.0) } } }
            if let d = try? Data(contentsOf: root.appendingPathComponent("data/metrics.json")), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                let when = o["asOfLabel"] as? String ?? ""
                for k in o["kpis"] as? [[String: Any]] ?? [] {
                    if let l = k["label"] as? String, let v = k["val"] { add("\(l): \(v)" + (when.isEmpty ? "" : " (as of \(when))"), "") }
                }
            }
            cache = facts; stamps = now
            return facts
        }
    }

    /// (heading, line) pairs, without the sections about other people or accounts.
    static func lines(_ md: String) -> [(String, String)] {
        var out: [(String, String)] = [], heading = "", hiddenAt: Int?, code = false
        for raw in md.split(separator: "\n") {
            let l = raw.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("```") { code.toggle(); continue }
            if code { continue }
            if l.hasPrefix("#") {
                let level = l.prefix { $0 == "#" }.count
                heading = l.drop { $0 == "#" || $0 == " " }.description
                if let h = hiddenAt, level <= h { hiddenAt = nil }
                if hiddenAt == nil, hiddenSections.contains(where: heading.lowercased().contains) { hiddenAt = level }
            } else if hiddenAt == nil { out.append((heading, l)) }
        }
        return out
    }

    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
    /// A line that touches any of these is dropped whole.
    private static let secret = [
        rx("pass(word|code|phrase)|mot de passe|secret|token|api[ _-]?key|credential|private key|bearer|\\bpin\\b|2fa|recovery|iban|\\bcvv\\b|\\.env\\b|keychain"),
        rx("\\b(sk|pk|rk|whsec|ghp|gho|xox[a-z]|re|sbp|eyJ)[_-]?[A-Za-z0-9_-]{16,}"),
        rx("(?=[A-Za-z0-9_+=-]*[0-9])(?=[A-Za-z0-9_+=-]*[A-Za-z])[A-Za-z0-9_+=-]{24,}"),
        rx("[A-Z0-9._%+-]+\\s?(@|\\[at\\])\\s?[A-Z0-9.-]+\\.[A-Z]{2,}"),        // any email address
        rx("(\\+|\\b00)\\d[\\d .()-]{7,}\\d|\\b0\\d([ .-]?\\d{2}){4}\\b|\\(\\d{3}\\) ?\\d{3}-\\d{4}|\\b\\d{3}[-.]\\d{3}[-.]\\d{4}\\b"),  // phone numbers
        rx("linkedin\\.com/in/|\\bwhatsapp\\b|\\b(rue|avenue|boulevard|street) .*\\b\\d{5}\\b"),
    ]
    /// The one filter for anything read from the owner's files. Nil when the line must not be shown. Lines of `shortest` characters or less say nothing.
    static func clean(_ line: String, shortest: Int = 12) -> String? {
        var t = line
        if t.hasPrefix("|"), t.allSatisfy({ "|-: ".contains($0) }) { return nil }
        for r in secret where r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil { return nil }
        t = t.replacingOccurrences(of: "\\[([^\\]]*)\\]\\([^)]*\\)", with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "https?://\\S*\\?\\S*", with: "(link)", options: .regularExpression)
        t = t.replacingOccurrences(of: "[*`]", with: "", options: .regularExpression)
        if t.hasPrefix("|") { t = t.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: ": ") }
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: "-> \t"))
        guard t.count > shortest else { return nil }
        if t.count > maxFact { t = t.prefix(maxFact).split(separator: " ").dropLast().joined(separator: " ") + "…" }
        return t
    }

    private static let stop = Set("""
    the and for with that this from into your you are was were has have had will would can could should not but all any its his her their then than when what where which who how why
    add put make new open close click press tick choose write change replace go get set show find move send tell please file folder page window field button box letter text line app note notes end
    les des une aux dans avec pour par sur est sont pas que qui quoi mon mes ton tes son ses notre votre ouvre ferme ajoute mets fais nouveau nouvelle change remplace écris ecris montre trouve clique
    today now next first last two three one some more about
    """.split(whereSeparator: \.isWhitespace).map(String.init))
    private static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
    static func words(_ s: String) -> Set<String> {
        let f = fold(s)
        var out = Set<String>()
        for part in f.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            var w = String(part)
            if w.count < 3 || stop.contains(w) || Int(w) != nil { continue }
            if w.count > 4, w.hasSuffix("s"), !w.hasSuffix("ss") { w.removeLast() }     // plurals
            out.insert(w)
        }
        return out
    }
}

/// Nothing personal is known.
public struct NoContext: ContextSource { public init() {}; public func facts(for request: String, limit: Int) async -> String { "" } }
