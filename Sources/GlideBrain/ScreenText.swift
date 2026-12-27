import Foundation
import GlideKit

/// What the browser says about its page. AXEyes puts it on the last line, which no page can write.
enum PageState {
    case loading, loaded, unknown
    static let loadingLine = "\npage still loading", unknownLine = "\npage loading state unknown"
    static func of(_ s: Snapshot) -> PageState { s.text.hasSuffix(loadingLine) ? .loading : s.text.hasSuffix(unknownLine) ? .unknown : .loaded }
    /// The page has arrived but is still filling itself in, as Google Flights does. Pressing now would miss.
    static func isFilling(_ s: Snapshot) -> Bool {
        s.elements.contains { e in e.isWeb && e.role == "progress" && e.label.range(of: "load|chargement|result|résultat", options: [.regularExpression, .caseInsensitive]) != nil } ||
        s.elements.contains { e in e.isWeb && e.label.count < 80 && ["fetching results", "loading results", "searching for flights", "recherche en cours", "chargement des résultats", "récupération des résultats"].contains { e.label.range(of: $0, options: .caseInsensitive) != nil } }
    }
    /// It is for Skyglide, not for the model, which would only keep looking.
    static func removed(_ t: String) -> String { for l in [loadingLine, unknownLine] where t.hasSuffix(l) { return String(t.dropLast(l.count)) }; return t }
}

/// Everything read from the screen goes to a model through here, as data in a tag it cannot close.
enum ScreenText {
    static let limit = 24_000
    private static let tag = try! NSRegularExpression(
        pattern: "<(?=[\\s/\\\\]*(screen|heard|request|facts|results|check|earlier|system|user|assistant)\\b)", options: .caseInsensitive)

    /// Defuses any of our own tags, including ones hidden with invisible characters or look-alike brackets.
    static func neutral(_ s: String, limit: Int = ScreenText.limit) -> String {
        var u = String.UnicodeScalarView()
        for c in s.unicodeScalars {
            switch c.properties.generalCategory {
            case .format: continue                                       // zero width, direction marks
            case .control where c != "\n" && c != "\t": continue
            default: break
            }
            switch c { case "\u{FF1C}", "\u{FE64}": u.append("<"); case "\u{FF0F}": u.append("/"); default: u.append(c) }
        }
        var t = String(u)
        if t.count > limit { t = String(t.prefix(limit)) + "\n(cut)" }
        return tag.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "\u{2039}")
    }
    static func wrap(_ s: String) -> String { "<screen>\n" + neutral(s) + "\n</screen>" }
    static func wrap(_ s: Snapshot) -> String { wrap(render(s)) }
    static func wrap(_ s: Snapshot, about words: String, asked: Bool) -> String {
        guard !s.page.isEmpty else { return wrap(s) }
        let p = passages(s.page, about: words, limit: asked ? 9_000 : 4_000)
        return "<screen>\n" + neutral(render(s), limit: 16_000) + (p.isEmpty ? "" : "\npage text that fits the request, \(s.page.count) characters in all:\n" + neutral(p, limit: 10_000)) + "\n</screen>"
    }

    private static let common = Set("the a an of to in on and or for is are was it this that what who how when where which with my me i you please tell show give find open go page site web chrome google safari search look le la les un une des de du et ou est sont ce cette quel quelle qui quoi comment quand avec mon ma mes moi je tu il stp dis montre donne trouve ouvre va sur dans pour cherche".split(separator: " ").map(String.init))
    private static func folded(_ s: String) -> [String] { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init) }
    /// The parts of a long page that share the most telling words with the request, in page order. The start of the page when nothing does.
    static func passages(_ page: String, about: String, limit: Int) -> String {
        if page.count <= limit { return page }
        // Why something failed stands in a line that says so, whatever words the question used.
        let asksWhy = folded(about).contains { f in ["fail", "error", "erreur", "why", "pourquoi", "wrong", "broke", "crash", "echou", "echec", "plant", "marche"].contains { f.hasPrefix($0) } }
        let words = Set(asksWhy ? ["error", "erreur", "failed", "failure", "cannot", "refused", "exception", "denied"] : []).union(folded(about).filter { $0.count > 1 && !common.contains($0) }.map { $0.count > 5 ? String($0.prefix($0.count - 2)) : $0 })
        let whole = folded(about).contains { ["summarise", "summarize", "summary", "resume", "resumer", "explain", "explique", "expliquer", "read", "lis", "lire"].contains($0) }
        guard !whole, !words.isEmpty else { return String(page.prefix(limit)) }
        // Blocks of about 400 characters, cut at line ends.
        var blocks: [String] = [""]
        for l in page.split(separator: "\n") {
            var l = l[...]
            while !l.isEmpty { if blocks.last!.count > 400 { blocks.append("") }; blocks[blocks.count - 1] += l.prefix(500) + "\n"; l = l.dropFirst(500) }
        }
        let bags = blocks.map(folded)
        func hits(_ b: [String]) -> Set<String> { words.filter { w in b.contains { $0.hasPrefix(w) } } }
        let found = bags.map(hits); var seen: [String: Int] = [:]; for f in found { for w in f { seen[w, default: 0] += 1 } }
        let scores = zip(found, bags).map { f, b in f.reduce(0.0) { $0 + log(1 + Double(blocks.count) / Double(seen[$1]!)) } * (f.isEmpty ? 0 : 1) + (b.contains { $0.first!.isNumber } && !f.isEmpty ? 0.3 : 0) }
        guard scores.contains(where: { $0 > 0 }) else { return String(page.prefix(limit)) }
        var take = Set<Int>(), used = 0
        for i in blocks.indices.sorted(by: { scores[$0] != scores[$1] ? scores[$0] > scores[$1] : $0 < $1 }) where scores[i] > 0 { if used + blocks[i].count > limit { break }; take.insert(i); used += blocks[i].count }
        return take.sorted().map { blocks[$0] }.joined(separator: "…\n")
    }

    static func render(_ s: Snapshot) -> String { PageState.removed(list(s)) }
    private static func list(_ s: Snapshot) -> String {
        let head = "app \(s.app.name), window \"\(s.window)\""
        // Eyes normally renders ids into the text. If it did not, build the list here so the model always has ids.
        if let f = s.elements.first, !s.text.contains("e\(f.id) ") {
            let list = s.elements.map { e in
                var l = "e\(e.id) \(e.role)" + (e.label.isEmpty ? "" : " \"\(e.label)\"")
                if let on = e.isOn { l += on ? " on" : " off" }
                if let v = e.value { l += " = \"\(v.replacingOccurrences(of: "\n", with: "\\n").prefix(600))\"" }
                return l
            }.joined(separator: "\n")
            return head + "\n" + list + (s.text.isEmpty ? "" : "\n" + s.text)
        }
        return s.text.hasPrefix("app ") ? s.text : head + "\n" + s.text
    }
}
