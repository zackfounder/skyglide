import Foundation
import GlideKit

/// A text the user asked for, such as a letter, a translation, study cards, a plan or some code, on its way from the model's reply to a page.
/// It is written in the very reply that decided to write it, so nobody waits for a second model. Every line is text to show: nothing in it can act.
struct TextSheet {
    let title: String
    private var said: [String] = [], rows: [[String]] = [], code: [String]?, ended = false
    /// What the model said about the text on a last line of its own, for the pill.
    private(set) var ending = ""
    private(set) var written = 0
    init(_ t: String) { title = String(t.trimmingCharacters(in: .whitespacesAndNewlines).prefix(90)) }

    static func block(_ o: [String: Any]) -> String { PageProgress.json(o) }
    var opening: String { Self.block(["t": "title", "text": title, "copy": true]) }

    /// The blocks that are finished with this line.
    mutating func push(_ raw: String) -> [String] {
        guard !ended, written < 60_000 else { return [] }
        let l = raw.trimmingCharacters(in: .whitespaces); written += raw.count
        if l.hasPrefix("```") {
            if let c = code { code = nil; return c.isEmpty ? [] : [Self.block(["t": "code", "text": c.joined(separator: "\n"), "copy": true])] }
            let out = flush(); code = []; return out
        }
        if code != nil { code!.append(raw); return [] }
        if l.isEmpty { return flush() }
        if l.lowercased().hasPrefix("done|") { ended = true; ending = String(l.dropFirst(5)).trimmingCharacters(in: .whitespaces); return flush() }
        if let c = Self.card(l) { return flush() + [Self.block(["t": "cards", "items": [["q": c.0, "a": c.1]]])] }
        if l.hasPrefix("#") {
            let h = l.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
            return flush() + (h.isEmpty || h.caseInsensitiveCompare(title) == .orderedSame ? [] : [Self.block(["t": "heading", "text": h])])
        }
        if l.hasPrefix("|"), l.count > 2 {
            let c = l.trimmingCharacters(in: CharacterSet(charactersIn: "| ")).components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }, out = said.isEmpty ? [] : flush()
            if !c.allSatisfy({ !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } }) { rows.append(c) }
            return out
        }
        let out = rows.isEmpty ? [] : flush()
        said.append(raw.trimmingCharacters(in: .newlines))
        return said.count >= 6 && said.allSatisfy(Self.isPoint) ? out + flush() : out
    }
    /// What is left when the reply is over, also when it was cut off.
    mutating func end() -> [String] { let c = code ?? []; code = nil; return flush() + (c.isEmpty ? [] : [Self.block(["t": "code", "text": c.joined(separator: "\n"), "copy": true])]) }

    private mutating func flush() -> [String] {
        var out: [String] = []
        if !rows.isEmpty { let n = rows[0].count; out.append(Self.block(["t": "table", "head": rows[0], "rows": rows.dropFirst().map { r in (0..<n).map { $0 < r.count ? r[$0] : "" } }])); rows = [] }
        if !said.isEmpty { out.append(Self.block(["t": "words", "text": said.joined(separator: "\n")])); said = [] }
        return out
    }
    private static func isPoint(_ l: String) -> Bool { l.range(of: "^\\s*([-•*]|\\d{1,2}[.)])\\s", options: .regularExpression) != nil }
    /// card|QUESTION|ANSWER
    private static func card(_ l: String) -> (String, String)? {
        guard l.lowercased().hasPrefix("card|") else { return nil }
        let f = l.dropFirst(5).split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        return f.count == 2 && !f[0].isEmpty && !f[1].isEmpty ? (f[0], f[1]) : nil
    }

    /// A block as plain words, for an answer that has no page.
    static func plain(_ block: String) -> String? {
        guard let o = (try? JSONSerialization.jsonObject(with: Data(block.utf8))) as? [String: Any] else { return nil }
        switch o["t"] as? String {
        case "cards": return (o["items"] as? [[String: String]])?.map { ($0["q"] ?? "") + "\n" + ($0["a"] ?? "") }.joined(separator: "\n")
        case "table": return ([o["head"] as? [String] ?? []] + (o["rows"] as? [[String]] ?? [])).map { $0.joined(separator: " | ") }.joined(separator: "\n")
        default: return o["text"] as? String
        }
    }

    // MARK: An answer that is too long for the pill
    /// The pill shows four lines of about sixty letters. What does not fit there was never readable, so it goes on a page.
    static let pillHolds = 230
    static func overflows(_ t: String, _ more: [String]) -> Bool { t.count > pillHolds || more.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
    /// The answer often stands before the colon of a long first sentence, "It cost 97.4 million, 13.4 more than planned: ...". Only with a figure in it: "Here is what I found:" says nothing.
    private static func clause(_ s: String) -> String? {
        guard let r = s.range(of: "[ \u{00A0}\u{202F}]?:(?=\\s)", options: .regularExpression) else { return nil }
        let c = String(s[..<r.lowerBound]), open = c.filter { $0 == "(" }.count, shut = c.filter { $0 == ")" }.count
        return c.count > 24 && c.count <= 160 && open == shut && c.contains(where: \.isNumber) ? c + "." : nil
    }
    /// "1. a 2. b 3. c" in one line becomes three lines. Only when the numbers really count up from one.
    static func unfold(_ t: String) -> String {
        guard !t.contains("\n") else { return t }
        var out = "", rest = Substring(t), n = 1
        while let r = rest.range(of: "(?<![\\p{L}\\d.,])\(n)[.)] ", options: .regularExpression) {
            let before = rest[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
            out += before + (out.isEmpty && before.isEmpty ? "" : "\n") + (n == 1 && !before.isEmpty ? "\n" : "") + rest[r]; rest = rest[r.upperBound...]; n += 1
        }
        return n > 3 ? out + rest : t
    }
    /// The first sentence, when it can stand alone in the pill.
    static func gist(_ t: String) -> String? {
        let one = t.split(separator: "\n").first.map(String.init) ?? t
        guard let r = one.range(of: "[.!?…](?=\\s|$)", options: .regularExpression) else { return one.count <= 160 && one.count > 12 && !one.hasSuffix(":") ? one : nil }
        let s = String(one[..<r.upperBound])
        if s.count > 160 { return clause(s) }
        return s.count > 24 && s.range(of: "\\d[.]$", options: .regularExpression) == nil ? s : nil
    }
}
