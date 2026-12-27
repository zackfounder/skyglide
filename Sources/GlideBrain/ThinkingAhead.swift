import Foundation
import GlideKit

/// A provider that can answer at once without long thought, and can work on a guess beside its real session.
public protocol QuickProvider: ModelProvider {
    func turn(_ text: String, thinking: Bool) -> AsyncStream<ModelEvent>
    /// A turn in a session of its own, for words the user has not finished. Its events wait in the stream until somebody reads them. A new guess replaces the one before.
    func guess(_ text: String) -> AsyncStream<ModelEvent>
    /// False when there is no second session to guess in.
    var canGuess: Bool { get }
    /// The guess was right: its session becomes the real one. False when it cannot be used, and then it is gone.
    func keepGuess() async -> Bool
    /// The guess was wrong. Its session is closed for good, so nothing of it can reach a real task. What it cost is reported with the next real turn.
    func dropGuess() async
}
public extension QuickProvider { var canGuess: Bool { true } }

/// What the agent did before the words were final. For the speed log, no words.
public enum AheadEvent: String, Sendable { case headStart = "head_start", guessSent = "guess_sent", guessUsed = "guess_used", guessWasted = "guess_wasted" }

/// An answer that is being prepared for words that may still change.
struct Guess {
    let words: String, stream: AsyncStream<ModelEvent>, snapshot: Snapshot, asks: String, earlier: String, complex: Bool, done: [String]
    /// The planner's own answer to the same words, for a request it leads.
    var plan: AsyncStream<ModelEvent>?
    /// Everything the model was told is still true, and the screen is the one it saw.
    func fits(_ job: Job) -> Bool {
        guard let now = job.snapshot, now.app == snapshot.app, now.window == snapshot.window, now.address == snapshot.address else { return false }
        return job.complex == complex && job.earlier == earlier && job.lines == done && Ahead.same(words, job.request.text) && Ahead.key(asks) == Ahead.key(job.asks)
    }
}

/// When a draft may be thought about, and when it says the same as the final words.
enum Ahead {
    static let most = 3
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
    private static func has(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    private static let filler: Set<String> = ["um", "uh", "uhm", "erm", "hmm", "euh", "heu", "please", "stp", "svp"]
    private static func folded(_ s: String) -> [String] {
        // A dot, comma or sign inside a number or an address means something: "3.5" is not "35".
        s.replacingOccurrences(of: "\u{2019}", with: "'").lowercased().split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?…\"“”«»()")) }.filter { !$0.isEmpty && !filler.contains($0) }
    }
    static func key(_ s: String) -> String { folded(s.replacingOccurrences(of: "<", with: " <").replacingOccurrences(of: ">", with: "> ")).joined(separator: " ") }
    /// Words that will be written down somewhere. There a capital or a comma counts.
    private static let writes = rx("\\b(writ(e|ing)|enter|insert|draft|compose|dictate|schedule|remind|subject|type|typing|add|append|repl(y|ies)|respond|answer|send|say(ing)?|tell(?! me)|text|e-?mail|messages?|note|call(ed)?|named?|title|rename|replace|change|put|fill|post|comment|tweet|create|make|[eé]cri(s|re|vez)|tape[rz]?|ajoute[rz]?|r[eé]pon(ds|dre|dez)|envoie|envoyer|envoyez|dis(?![- ]moi)|dire|appel[eé]*|nomm[eé]*|titre|remplace[rz]?|change[rz]?|mets|mettre|cr[eé]e[rz]?|publie[rz]?|commente[rz]?|remplis|saisi[srt]*|entre[rz]|ins[eè]re[rz]?|r[eé]dige[rz]?|rappelle|objet)\\b")
    static func same(_ a: String, _ b: String) -> Bool {
        if has(writes, a) || has(writes, b) { let ends = CharacterSet(charactersIn: " .…\n\t"); return a.trimmingCharacters(in: ends) == b.trimmingCharacters(in: ends) }
        let x = folded(a); return !x.isEmpty && x == folded(b)
    }
    private static let open = rx("\\b(and|or|then|but|to|the|a|an|my|in|on|at|of|for|from|with|about|into|is|et|ou|puis|mais|le|la|les|un|une|des|du|de|d|à|au|aux|en|dans|sur|pour|avec|mon|ma|mes|est|qui|que)[ ,.…]*$")
    /// Long enough to mean something, and not stopped in the middle of a phrase.
    static func isWhole(_ s: String) -> Bool { s.split(whereSeparator: \.isWhitespace).count > 2 && !has(open, s.trimmingCharacters(in: .whitespacesAndNewlines)) }
    /// A sum, or an answer nobody checks, is asked for with thought allowed. The models of today decide that themselves (Haiku 5.5 thinks when it wants to, whatever is
    /// asked), so a guess loses nothing on these requests and may be made for them too.
    static func needsThought(_ s: String) -> Bool { Complexity.needsCalculation(s) || Complexity.repeats(s) || FollowUp.isQuestion(s) }
}

extension Action {
    /// The same address, however it was written: "https://www.lichess.org/" and "https://lichess.org".
    func opensSame(as o: Action) -> Bool {
        if self == o { return true }
        let a, b: String
        switch (self, o) { case (.openURL(let x), .openURL(let y)): (a, b) = (x, y); case (.openLink(let x, let m), .openLink(let y, let n)) where m == n: (a, b) = (x, y); default: return false }
        func plain(_ s: String) -> String { var t = s; for p in ["https://", "www."] where t.lowercased().hasPrefix(p) { t.removeFirst(p.count) }; let host = t.prefix { $0 != "/" && $0 != "?" }; t = host.lowercased() + t.dropFirst(host.count); if t.hasSuffix("/") { t.removeLast() }; return t }
        return plain(a) == plain(b)
    }
    /// Opening an app, or the front page of a site: nothing is typed, sent or changed, and the address carries nothing.
    var isPlainOpening: Bool {
        switch self {
        case .openApp, .switchTo: return true
        case .openURL(let u), .openLink(let u, _): guard let c = URLComponents(string: u) else { return false }; return c.scheme == "https" && c.host?.contains(".") == true && c.query == nil && c.fragment == nil && c.user == nil && c.port == nil && c.path.count < 2
        default: return false
        }
    }
    /// The results page of a search on Google or YouTube, and nothing but its words in the address.
    var isPlainSearch: Bool {
        let u: String; switch self { case .openURL(let x), .openLink(let x, _): u = x; default: return false }
        return ["https://www.google.com/search?q=", "https://www.youtube.com/results?search_query="].contains { u.hasPrefix($0) && u.count > $0.count && !u.dropFirst($0.count).contains(where: { "&#=?/@:".contains($0) }) }
    }
    /// Can be taken back by itself: not to an end of the page, from where nobody knows the way back.
    var isSmallScroll: Bool { if case .scroll(nil, let n) = self { return n != 0 && abs(n) < 1000 }; return false }
}
