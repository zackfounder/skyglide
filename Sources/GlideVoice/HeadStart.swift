import Foundation
import GlideKit

/// How quiet it is after a draft. `pause` is long enough that a name is over: "open Google" is not going to be "open Google Chrome".
public enum Quiet: Sendable, Equatable { case talking, breath, pause; static let long = 0.55 }

/// The first things a sentence asks for, when they are already certain although the user is still talking: up to three openings one after the other, the app
/// named by "in Chrome, …", scrolling once the next words show that it was the whole command, and a search on a known site once its words are over.
/// Anything that could turn the sentence around, a no, a question, an if, means waiting for the last word.
public final class HeadStart: @unchecked Sendable {
    public static let most = 3
    private let lane: FastInstantLane, lock = NSLock()
    private var draft = "", now: [Action] = [], before: [Action] = [], given: [Action] = []
    public init(_ lane: FastInstantLane) { self.lane = lane }

    /// The talk key went down.
    public func reset() { lock.withLock { draft = ""; now = []; before = []; given = [] } }

    /// Call with every draft, again and again until it returns nil. Returns each step once, in the order of the sentence, when the draft is `settled`
    /// (a pause was heard) or says the same as the one before it. A sentence that no longer begins with what was started starts nothing more.
    public func next(_ draft: String, settled: Bool, long: Bool = false, language: Language) -> Action? {
        let found = lane.openings(of: draft, settled: settled, long: long, language: language)
        return lock.withLock {
            if draft != self.draft { before = now; self.draft = draft }
            now = found
            let n = given.count
            guard n < Self.most, found.count > n, Array(found.prefix(n)) == given, settled || before.count > n && before[n] == found[n] else { return nil }
            given.append(found[n]); return found[n]
        }
    }
    /// Everything said so far has begun already: nobody waits for anything, so the user can have more time to think of the rest.
    public func hasBegunAll(of draft: String, language: Language) -> Bool {
        let given = lock.withLock { self.given }; guard !given.isEmpty else { return false }
        return given.count == 1 ? lane.isHarmless(draft, language: language) && lane.match(draft, language: language, snapshot: nil) == given[0] : lane.several(draft, language: language) == given
    }
}

extension FastInstantLane {
    /// Words that change, forbid, question or time what was said, or ask to be shown instead.
    private static let doubts: Set<String> = ["don", "dont", "not", "never", "no", "nope", "without", "wait", "actually", "instead", "rather", "sorry", "mean", "stop", "cancel", "forget", "unless", "except", "cannot", "avoid", "or", "but", "oops", "scratch", "nah",
        "if", "when", "how", "why", "what", "which", "who", "where", "should", "show", "explain", "teach", "tomorrow", "later", "tonight", "until", "before", "after", "every", "remind",
        "ne", "n", "pas", "jamais", "non", "sans", "attends", "attendez", "plutot", "pardon", "enfin", "arrete", "annule", "oublie", "sauf", "evite", "ou", "mais", "oups", "si", "quand", "comment", "pourquoi", "quoi", "quel", "quelle", "quels", "quelles", "qui",
        "montre", "montrez", "explique", "demain", "tard", "avant", "apres", "chaque", "rappelle"]
    private static let askedNicely = ["can you", "could you", "would you", "will you", "tu peux", "peux tu", "pourrais tu", "vous pouvez", "pouvez vous", "pourriez vous"]
    /// Where the first thing asked for ends.
    private static let closer = try! NSRegularExpression(pattern: "[,;]\\s+|\\.\\s+|\\s+(?:and then|and|then|et puis|et|puis|ensuite|as a guest|in guest mode|en tant qu['\u{2019}]invité|en mode invité|en invité)(?=\\s|$)", options: .caseInsensitive)

    /// Nil unless the start of the sentence is one plain opening.
    func opening(of heard: String, settled: Bool, long: Bool = false, language: Language) -> Action? { openings(of: heard, settled: settled, long: long, language: language).first }

    /// Everything the sentence is certain to begin with, in its order. It ends at the first part that is not certain.
    public func openings(of heard: String, settled: Bool, long: Bool = false, language: Language) -> [Action] {
        // "Can you go on Google?" asks for it. Any other question does not.
        let asks = Phrase.normal(heard), draft = Self.askedNicely.contains(where: { asks.contains($0 + " ") }) ? heard.replacingOccurrences(of: "?", with: "") : heard
        let words = Set(Phrase.normal(draft).split(separator: " ").map(String.init))
        guard !draft.contains("?"), words.isDisjoint(with: Self.doubts) else { return [] }
        var from = draft.startIndex, out: [Action] = [], verb: String?
        /// What a part that is over asks for. `verb` carries over to a name alone: "open Notes and Mail".
        func whole(_ part: String, _ closer: Closer) -> Action? {
            let said = Phrase.clean(part) ?? ""
            if let a = plain(part, language) { return a }
            if let v = verb, !said.isEmpty, closer != .breath, let a = plain(v + " " + said, language) { return a }
            if closer == .word || closer == .comma, case .scroll(_, let n)? = isHarmless(part, language: language) ? match(part, language: language, snapshot: nil) : nil, abs(n) < Self.toEndLines { return .scroll(element: nil, lines: n) }
            return closer == .then || closer == .pause ? search(said, part, after: out.last) : nil
        }
        func keep(_ a: Action, _ part: String) -> Bool {
            guard !out.contains(a), !out.contains(Self.placed(a, after: out)) else { return false }
            if let p = Phrase.clean(part) { verb = Self.openVerbs.filter { p.hasPrefix($0 + " ") }.max { $0.count < $1.count } ?? verb }
            out.append(Self.placed(a, after: out)); return true
        }
        // "Hey Skyglide, open Notes and…": what stands before the first comma may be politeness only.
        for m in Self.closer.matches(in: draft, range: NSRange(draft.startIndex..., in: draft)) {
            guard let r = Range(m.range, in: draft), r.lowerBound >= from else { return out }
            let part = String(draft[from..<r.lowerBound]), mark = Phrase.normal(String(draft[r]))
            if out.isEmpty, let a = place(part, language) { return [a] }      // everything after it happens in that app, so nothing more is certain
            if out.isEmpty, let a = placeThenVerb(part, language) { return [a] }
            let closer: Closer = mark.isEmpty ? .comma : ["and", "et"].contains(mark) ? (goesOn(draft[r.upperBound...]) ? .then : .word) : ["then", "and then", "puis", "et puis", "ensuite"].contains(mark) ? .then : .guest
            if let a = whole(part, closer) {
                guard keep(a, part), closer != .guest else { return out }      // a guest window is another place than the next address would open in
                from = r.upperBound; continue
            }
            guard out.isEmpty, from == draft.startIndex, Phrase.isPolite(part) else { return out }
            from = r.upperBound
        }
        // Not closed by a word: only a real pause ends it, and "Google" may still become "Google Chrome".
        let rest = String(draft[from...])
        if out.isEmpty, let a = placeThenVerb(rest, language) ?? (settled && long ? place(rest, language) : nil) { return [a] }
        guard settled, let said = Phrase.clean(rest), long || !mayGoOn(said), let a = whole(rest, long ? .pause : .breath) else { return out }
        _ = keep(a, rest); return out
    }
    /// How a part of the sentence ended. A search needs more than an "and", which may belong to its words.
    private enum Closer { case comma, word, then, guest, pause, breath }
    private static let nextVerbs: Set<String> = ["open", "click", "play", "press", "read", "tell", "give", "take", "pick", "choose", "go", "find", "watch", "scroll", "ouvre", "clique", "lance", "joue", "lis", "dis", "donne", "prends", "choisis", "va", "trouve", "regarde", "descends"]
    private func goesOn(_ s: Substring) -> Bool { Phrase.normal(String(s)).split(separator: " ").first.map { Self.nextVerbs.contains(String($0)) } ?? false }

    /// "In Chrome, …", "dans Notes, …": the app everything after it is about.
    private static let inside = try! NSRegularExpression(pattern: "^(?:in|inside|with|using|dans|avec|sur) (.+)$")
    private func place(_ part: String, _ l: Language) -> Action? {
        guard let s = Phrase.clean(part), let m = Self.inside.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range(at: 1), in: s), case .openApp(let n)? = plain("open " + s[r], l) else { return nil }
        return .openApp(n)
    }
    /// The same without its comma: "in Chrome open a new tab".
    private func placeThenVerb(_ part: String, _ l: Language) -> Action? {
        guard let s = Phrase.clean(part) else { return nil }
        let w = s.split(separator: " ").map(String.init)
        guard w.count > 2, let v = w.indices.dropFirst(2).first(where: { Self.nextVerbs.contains(w[$0]) || ["search", "write", "make", "create", "cherche", "ecris", "cree", "fais"].contains(w[$0]) }), v < 6 else { return nil }
        return place(w[..<v].joined(separator: " "), l)
    }
    private static let looks = try! NSRegularExpression(pattern: "^(?:search up|search for|search|look up|look for|cherche|cherchez|recherche) (.+)$")
    /// A search on a site that is named, or on the one just opened: "open Google and search for lamps". Not with numbers that may be a card or an account.
    private func search(_ said: String, _ part: String, after last: Action?) -> Action? {
        guard part.filter(\.isNumber).count < 6 else { return nil }
        let words = said.split(separator: " ").map(String.init)
        guard Set(words).isDisjoint(with: Self.sensitive), Set(words).isDisjoint(with: ["password", "passwords", "mdp", "code", "iban", "pin", "secret"]) else { return nil }
        if let u = Sites.search(said, part) { return .openURL(u) }
        let front: String? = switch last { case .openURL(let u)?, .openLink(let u, _)?: u; default: nil }
        guard let at = front, let site = ["https://www.google.com": "google", "https://www.youtube.com": "youtube"][at],
              let m = Self.looks.firstMatch(in: said, range: NSRange(said.startIndex..., in: said)), let r = Range(m.range(at: 1), in: said) else { return nil }
        return Sites.search("search \(said[r]) on \(site)", part).map { .openURL($0) }
    }
    private static let browsers: Set<String> = ["google chrome", "safari", "firefox", "microsoft edge", "arc", "brave browser", "opera", "vivaldi"]
    /// "Open Safari and go on YouTube": the page belongs in the browser that was named, not in the usual one.
    private static func placed(_ a: Action, after out: [Action]) -> Action {
        guard case .openURL(let u) = a, let b = out.reversed().lazy.compactMap({ x -> String? in switch x { case .openApp(let n), .switchTo(let n): Self.browsers.contains(Phrase.normal(n)) ? n : nil; default: nil } }).first else { return a }
        return .openLink(u, app: b)
    }
    private func plain(_ part: String, _ l: Language) -> Action? {
        guard isHarmless(part, language: l), let a = match(part, language: l, snapshot: nil) else { return nil }
        switch a {
        case .openApp, .switchTo: return a
        case .openURL(let u): return URLComponents(string: u).map { $0.query == nil && $0.path.isEmpty } == true ? a : nil
        default: return nil
        }
    }
    /// Another app or site has a longer name that starts with the last words.
    private func mayGoOn(_ said: String) -> Bool {
        let w = said.split(separator: " ").map(String.init), names = appNames.map(Phrase.normal) + Array(Sites.hosts.keys)
        return (1...max(1, w.count)).contains { n in let end = w.suffix(n).joined(separator: " ") + " "; return names.contains { $0.hasPrefix(end) } }
    }

    /// "Open Notes and Mail", "open YouTube, Gmail and lichess": two to four openings in one sentence, every one of them certain. Empty when any is not.
    public func several(_ text: String, language: Language) -> [Action] {
        let words = Set(Phrase.normal(text).split(separator: " ").map(String.init))
        guard !text.contains("?"), words.isDisjoint(with: Self.doubts), words.isDisjoint(with: Self.sensitive) else { return [] }
        let spaced = text.replacingOccurrences(of: "(?i)(,)?\\s+(and|et)\\s+", with: ", ", options: .regularExpression)
        var parts = spaced.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        while let f = parts.first, Phrase.isPolite(f) { parts.removeFirst() }
        while let e = parts.last, Phrase.isPolite(e) { parts.removeLast() }
        guard (2...4).contains(parts.count), let first = Phrase.clean(parts[0]), let verb = Self.openVerbs.filter({ first.hasPrefix($0 + " ") }).max(by: { $0.count < $1.count }) else { return [] }
        var out: [Action] = []
        for (i, p) in parts.enumerated() {
            // The verb carries over to the names after it: "open Notes and Mail".
            let said = Phrase.clean(p) ?? "", own = plain(p, language)
            guard let a = own ?? (i > 0 ? plain(verb + " " + said, language) : nil), !out.contains(a), !out.contains(Self.placed(a, after: out)) else { return [] }
            if case .switchTo = a { return [] }
            out.append(Self.placed(a, after: out))
        }
        return out
    }
}
