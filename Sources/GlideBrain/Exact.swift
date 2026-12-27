import Foundation
import GlideKit

/// Values that must arrive exactly as they were read: a DNS record, a key, a proof of ownership. They are carried by reference, so no model writes them out again,
/// and code compares them character by character. A model sees only the name and the length of what is carried.
final class Carried {
    struct Value { let name: String, text: String, from: String }
    private(set) var kept: [Value] = []
    /// What was written into fields in this task, by reference or not, and every long code seen on a screen.
    private(set) var written: [String] = [], codes = Set<String>(), warned = Set<String>()
    private var read: Date?      // every step asks, also each key of a game, and a long page takes a while

    enum Found { case whole(String), cut, none }
    /// The whole text of an item. A screen reader cuts long labels, and pages cut long values themselves; the text of the page often still has all of it.
    static func text(of id: Int, on s: Snapshot) -> Found {
        guard let e = s.elements.first(where: { $0.id == id }) else { return .none }
        // A field holds all of its text, and an empty one only has a name.
        if ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(e.axRole) { return e.value.map { $0.isEmpty ? .none : .whole($0) } ?? .none }
        let raw = (e.value?.isEmpty == false ? e.value! : e.label).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return .none }
        guard let head = Exact.head(ofCut: raw) else { return .whole(raw) }
        let whole = Set(s.page.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.hasPrefix(head) && $0.count > head.count && Exact.head(ofCut: $0) == nil })
        // Another cell or a button can stand on the same line: then nobody can tell where the value ends.
        let inCode = !head.contains(" ") || !head.hasPrefix("ssh-") && !Exact.codes(String(head.split(separator: " ").last!)).isEmpty
        if whole.contains(where: { $0.contains("\t") || inCode && $0.dropFirst(head.count).contains(where: \.isWhitespace) }) { return .cut }
        return whole.count == 1 ? .whole(whole.first!) : .cut
    }
    /// Nil when it is kept, else what the model is told.
    func keep(_ id: Int, as name: String, on s: Snapshot) -> String? {
        switch Self.text(of: id, on: s) {
        case .none: return "e\(id) holds no text to keep."
        case .cut: return Exact.cutOff(id)
        case .whole(let t):
            kept.removeAll { $0.name == name }; kept.append(.init(name: name, text: t, from: s.window)); if kept.count > 20 { kept.removeFirst() }
            return nil
        }
    }
    func value(_ name: String) -> String? { kept.first { $0.name == name }?.text }
    func value(of t: String) -> Bool { kept.contains { $0.text == t } }
    func see(_ s: Snapshot) { guard read != s.takenAt else { return }; read = s.takenAt; if codes.count < 2_000 { codes.formUnion(Exact.codes(s.elements.flatMap { [$0.label, $0.value ?? ""] }.joined(separator: "\n") + "\n" + s.page)) } }
    func wrote(_ t: String) { if !t.isEmpty { written.removeAll { $0 == t }; written.append(t); if written.count > 60 { written.removeFirst() } } }

    /// A long code that a model wrote out again and got a little wrong, or whose end it made up. Said once for each code: the second time it is let through, since it may be meant.
    func slip(_ t: String, asked: String) -> String? {
        for c in Exact.codes(t) where !codes.contains(c) && !asked.contains(c) {
            guard let near = codes.first(where: { Exact.nearly(c, $0) }), warned.insert(c).inserted else { continue }
            let at = zip(c, near).prefix { $0 == $1 }.count + 1
            return "Nothing was written: the long value differs from the one that was read, from character \(at) on. Never write such a value out. Use copy|, or keep|ID|NAME on its page and put|ID|NAME here."
        }
        return nil
    }
    /// For the prompts: names and lengths, never the text.
    var listed: String { kept.isEmpty ? "" : "kept for put|: " + kept.map { "\($0.name) (\($0.text.count) characters\($0.from.isEmpty ? "" : ", from " + String($0.from.prefix(40))))" }.joined(separator: ", ") }

    /// What code can say about the last screen: a name that got its domain twice, and which kept values stand there exactly.
    func compared(_ s: Snapshot) -> [String] {
        let all = Exact.shown(s); var out: [String] = []
        for w in written { if let twice = Exact.doubled(w, on: all) { out.append("The page shows \(twice.saved), so it adds the domain by itself. Correct the record: write only \(twice.part) as its name.") } }
        for k in kept where written.contains(k.text) {
            if all.contains(where: { Exact.stands(k.text, in: $0) }) { out.append("Compared character by character: \(k.name) stands on this screen exactly as it was read.") }
            else if all.contains(where: { l in l.split(separator: " ").contains { Exact.head(ofCut: String($0)).map { $0.count >= 12 && k.text.contains($0) } ?? false } || Exact.head(ofCut: l).map { $0.count >= 12 && k.text.hasPrefix($0) } ?? false }) { out.append("\(k.name) stands on this screen, cut off by the page. What can be read is the same, and it was written exactly.") }
        }
        return out
    }
}

enum Exact {
    static func cutOff(_ id: Int) -> String { "e\(id) is cut off on this screen, so its end is unknown. Show all of it first: a button such as Show full value, or the item itself. Never make up the rest." }
    /// As a whole, not as a part of a longer value: "203.0.113.2" does not stand in "203.0.113.24".
    static func stands(_ v: String, in l: String) -> Bool {
        func goesOn(_ c: Character?) -> Bool { c.map { $0.isLetter || $0.isNumber || "-_+/=".contains($0) } ?? false }
        var from = l.startIndex
        while let r = l.range(of: v, options: .literal, range: from..<l.endIndex) {
            let before = l[..<r.lowerBound].last, rest = l[r.upperBound...]
            if !goesOn(before), before != ".", !goesOn(rest.first), !(rest.first == "." && goesOn(rest.dropFirst().first)) { return true }
            from = l.index(after: r.lowerBound)
        }
        return false
    }
    /// The part before "…" of a text that is cut there.
    static func head(ofCut t: String) -> String? {
        for end in ["…", "..."] where t.hasSuffix(end) { let h = String(t.dropLast(end.count)).trimmingCharacters(in: .whitespaces); return h.count >= 6 ? h : nil }
        return nil
    }
    /// Words of 20 characters or more with digits and letters mixed: nobody reads these, they are only copied.
    static func codes(_ t: String) -> Set<String> {
        // Cut into words by bytes first: nearly all are short, and a page can be long.
        var out = Set<String>()
        for long in t.utf8.split(whereSeparator: { $0 <= 32 }) where long.count >= 20 {
            guard let l = String(long) else { continue }
            for part in l.split(whereSeparator: { $0.isWhitespace || "\",;|".contains($0) }) where part.count >= 20 { let w = String(part); if isCode(w) { out.insert(w) } }
        }
        return out
    }
    private static func isCode(_ w: String) -> Bool {
        guard !w.contains("://"), !w.contains("…"), w.contains(where: \.isNumber), w.contains(where: \.isLetter) else { return false }
        return w.filter { $0 == "." }.count < 2
    }
    /// The same beginning, about as long, and not the same: a slip of the pen. Or the beginning of a longer one.
    static func nearly(_ a: String, _ b: String) -> Bool {
        guard a != b else { return false }
        let head = zip(a, b).prefix { $0 == $1 }.count, tail = zip(a.reversed(), b.reversed()).prefix { $0 == $1 }.count, long = max(a.count, b.count)
        return head >= 12 && (head + tail) * 10 >= long * 7 || head >= 30
    }
    static func shown(_ s: Snapshot) -> [String] { s.elements.flatMap { [$0.label, $0.value ?? ""] }.filter { !$0.isEmpty } + s.page.components(separatedBy: "\n") }
    /// "shop.lumen.test" written, "shop.lumen.test.lumen.test" on the page.
    static func doubled(_ w: String, on lines: [String]) -> (saved: String, part: String)? {
        let t = w.trimmingCharacters(in: CharacterSet(charactersIn: " .")).lowercased(), p = t.split(separator: ".")
        guard p.count >= 2, p.count < 9, t.range(of: "^[a-z0-9_-]+(\\.[a-z0-9_-]+)+$", options: .regularExpression) != nil else { return nil }
        for n in 2...min(3, p.count) where n <= p.count {
            let zone = p.suffix(n).joined(separator: "."), twice = t + "." + zone
            if lines.contains(where: { l in l.lowercased().split { $0.isWhitespace || "?,;".contains($0) }.contains { $0 == twice } }) { return (twice, n == p.count ? "@" : p.dropLast(n).joined(separator: ".")) }
        }
        return nil
    }
}

/// The page is about one domain, the request about another.
enum Place {
    private static let name = try! NSRegularExpression(pattern: "(?<![A-Za-z0-9_.@-])(?:[A-Za-z0-9_-]+\\.)+[A-Za-z]{2,}(?![A-Za-z0-9_-]|[A-Za-z0-9._-]*@)")
    private static let files: Set<String> = ["js", "ts", "md", "png", "jpg", "jpeg", "svg", "pdf", "html", "css", "json", "txt", "zip", "csv", "swift", "py", "yml", "yaml", "toml", "app", "xml", "env", "doc", "docx", "xls", "xlsx", "mp4", "mov", "mp3"]
    static func domains(_ t: String) -> Set<String> {
        Set(name.matches(in: t, range: NSRange(t.startIndex..., in: t)).compactMap { Range($0.range, in: t).map { t[$0].lowercased() } }.filter { !files.contains(String($0.split(separator: ".").last!)) })
    }
    private static func same(_ a: String, _ b: String) -> Bool { a == b || a.hasSuffix("." + b) || b.hasSuffix("." + a) }
    /// The domain this page is about, when it is none of those in the request. Read from the title and the path of the address, never from the site's own name.
    static func wrong(_ s: Snapshot, asked: String) -> (here: String, wanted: String)? {
        let want = domains(asked); guard !want.isEmpty, !s.address.isEmpty else { return nil }
        let parts = s.address.replacingOccurrences(of: "https://", with: "").split(separator: "/", maxSplits: 1).map(String.init), host = parts.first?.lowercased() ?? ""
        let here = domains(s.window + " " + (parts.count > 1 ? parts[1].replacingOccurrences(of: "/", with: " ") : "")).filter { !same($0, host) }
        guard here.count == 1, let h = here.first, !want.contains(where: { same($0, h) }), !want.contains(where: { same($0, host) }) else { return nil }
        return want.min { ($0.count, $0) < ($1.count, $1) }.map { (h, $0) }
    }
    /// Steps that change something on the page, or begin to.
    static func changes(_ a: Action, on s: Snapshot) -> Bool {
        switch a {
        case .setText, .appendText, .replaceText: return true
        case .press(let id):
            guard let e = s.elements.first(where: { $0.id == id }), e.isWeb else { return false }
            if ["AXSwitch", "AXCheckBox"].contains(e.axRole) { return true }
            guard ["AXButton", "AXMenuItem"].contains(e.axRole), let w = Named.fold(e.said).split(separator: " ").first else { return false }
            return ["add", "save", "edit", "delete", "remove", "publish", "apply", "update", "ajouter", "enregistrer", "modifier", "supprimer", "retirer", "publier", "appliquer"].contains(String(w))
        default: return false
        }
    }
}

/// A form is not sent with a date nobody could read back.
enum Unread {
    /// A date field that does not hold what was typed, and where it is. It counts only there.
    struct Entry: Equatable {
        let id: Int, label: String, place: CGRect?, app: AppRef, address: String, window: String, value: String
        /// Other date fields with the same name, and whether days to choose from were in view already.
        let twins: Set<Int>; var hadDays: Bool
        /// The same page or window. A title may gain or lose its end, such as "Edited".
        func isHere(_ s: Snapshot) -> Bool {
            guard s.app == app else { return false }
            if !address.isEmpty, !s.address.isEmpty { return address == s.address }
            return s.window.hasPrefix(window) || window.hasPrefix(s.window)
        }
        /// The field on this look. A page may draw it anew under another ID, so its name and place count too.
        func field(in s: Snapshot) -> ScreenElement? {
            guard s.app == app else { return nil }
            let all = s.elements.filter { $0.role == "date" }
            if let e = all.first(where: { $0.id == id }) { return e }
            guard isHere(s) else { return nil }
            let named = all.filter { $0.label == label }
            if twins.isEmpty, !label.isEmpty { return named.count == 1 ? named[0] : nil }
            guard let p = place else { return nil }
            let near = named.filter { e in !twins.contains(e.id) && e.frame.map { abs($0.midX - p.midX) < 12 && abs($0.midY - p.midY) < 12 } ?? false }
            return near.count == 1 ? near[0] : nil
        }
        /// Still wrong, on the page that is in front. One that is out of sight there was not seen to be right.
        func isLeft(on s: Snapshot) -> Bool { field(in: s).map { !Unread.says($0.value ?? "", value) } ?? isHere(s) }
    }
    /// What this step puts into a date field. Hands treat adding to a date as setting it.
    static func entry(_ a: Action, on s: Snapshot?) -> Entry? {
        let id: Int, text: String
        switch a { case .setText(let e, let t), .appendText(let e, let t), .replaceText(let e, _, let t): id = e; text = t; default: return nil }
        guard let s, let e = s.elements.first(where: { $0.id == id }), e.role == "date" else { return nil }
        return Entry(id: id, label: e.label, place: e.frame, app: s.app, address: s.address, window: s.window, value: text, twins: Set(s.elements.filter { $0.role == "date" && $0.label == e.label && $0.id != id }.map(\.id)), hadDays: days(s) != nil)
    }
    /// After a date was typed: only the entry of this very field changes.
    static func note(_ a: Action, ok: Bool, on s: Snapshot?, in all: inout [Entry]) {
        guard let s, var new = entry(a, on: s) else { return }
        // Days that came into view after the first try are a calendar that opened, also for the second one.
        if let old = all.first(where: { $0.field(in: s)?.id == new.id }) { new.hadDays = old.hadDays }
        all.removeAll { $0.field(in: s)?.id == new.id }
        if !ok { all.append(new) }
    }
    /// The one that keeps this step from being taken.
    static func stops(_ a: Action, _ all: [Entry], on s: Snapshot) -> Entry? {
        let left = all.filter { $0.isLeft(on: s) }
        return left.isEmpty || !isSending(a, on: s, inline: left.contains(where: \.hadDays)) ? nil : left[0]
    }

    // MARK: The same moment
    private static let form = try! NSRegularExpression(pattern: "^(?:(\\d{4})-(\\d{1,2})-(\\d{1,2}))?[ T]*(?:(\\d{1,2}):(\\d{2})(?::\\d{2}(?:\\.\\d+)?)? ?(am|pm)?)?$", options: .caseInsensitive)
    /// Year, month and day, then hour and minute. Nil for anything that is not written that way.
    static func moment(_ text: String) -> (day: [Int]?, time: [Int]?)? {
        let t = text.trimmingCharacters(in: .whitespaces); guard !t.isEmpty, let m = form.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { return nil }
        func part(_ i: Int) -> String? { Range(m.range(at: i), in: t).map { String(t[$0]) } }
        let day = (1...3).compactMap { part($0).flatMap { Int($0) } }; var time = (4...5).compactMap { part($0).flatMap { Int($0) } }
        if let half = part(6)?.lowercased() { guard (1...12).contains(time[0]) else { return nil }; time[0] = time[0] % 12 + (half == "pm" ? 12 : 0) }
        return day.isEmpty && time.isEmpty ? nil : (day.count == 3 ? day : nil, time.count == 2 ? time : nil)
    }
    /// Whether a field that shows this holds what was wanted. It may say more, such as the hour beside a day, never less.
    static func says(_ shown: String, _ wanted: String) -> Bool {
        guard let w = moment(wanted), let s = moment(shown) else { return !shown.isEmpty && shown == wanted }
        return (w.day == nil || w.day == s.day) && (w.time == nil || w.time == s.time)
    }

    // MARK: What sends
    private static let sends: Set<String> = ["submit", "send", "ok", "done", "save", "confirm", "continue", "next", "book", "apply", "register", "search", "pay", "order", "create", "add", "update", "soumettre", "envoyer", "valider", "termine", "enregistrer", "confirmer", "continuer", "suivant", "reserver", "rechercher", "payer", "commander", "creer", "ajouter", "modifier"]
    private static let units: Set<String> = Set(["month", "year", "decade", "week", "mois", "annee", "decennie", "semaine"] + ["en_US", "fr_FR"].flatMap { l in var c = Calendar(identifier: .gregorian); c.locale = Locale(identifier: l); return c.monthSymbols.map(Named.fold) })
    private static let turning: Set<String> = ["next", "previous", "suivant", "suivante", "precedent", "precedente", "go", "to", "the", "show", "aller", "au", "a", "l", "le", "la", "button", "arrow", "bouton", "fleche", "day", "of", "in"]
    /// "Next month" turns a page of a calendar. Every word has to be about that, so "Next, pay for the month" is not.
    private static func turns(_ words: [String]) -> Bool { words.contains(where: units.contains) && words.allSatisfy { units.contains($0) || turning.contains($0) || Int($0) != nil } }
    /// Where the days of an open calendar are: most days of a month, each on its own, and not spread over the page.
    static func days(_ s: Snapshot) -> CGRect? {
        var at: [Int: CGRect] = [:]
        for e in s.elements where e.role != "date" {
            guard let f = e.frame, f.width < 120, f.height < 90, !f.isEmpty else { continue }
            let w = Named.fold(e.said).split(separator: " ").map(String.init), n = w.compactMap { Int($0) }.filter { (1...31).contains($0) }
            if n.count == 1, w.count == 1 || w.contains(where: units.contains), at[n[0]] == nil { at[n[0]] = f }
        }
        guard at.count >= 20 else { return nil }
        let r = at.values.reduce(CGRect.null) { $0.union($1) }; return r.width < 900 && r.height < 600 ? r : nil
    }
    /// A calendar that opened after the date was typed has its own Done, OK or Next, close to its days. In one that was there before, such a button may well be the one of the form, so it waits.
    private static func isCalendars(_ word: String, at f: CGRect?, on s: Snapshot) -> Bool {
        guard let f, let d = days(s), d.insetBy(dx: -24, dy: -64).contains(CGPoint(x: f.midX, y: f.midY)) else { return false }
        return ["next", "suivant"].contains(word) ? f.midY < d.minY : ["done", "ok", "apply", "termine", "valider"].contains(word)
    }
    /// Whether this step would send what is in the fields. Other buttons stay free, such as those of a calendar.
    static func isSending(_ a: Action, on s: Snapshot, inline: Bool = false) -> Bool {
        func sending(_ words: [String], _ hit: [String], _ f: CGRect?) -> Bool { !hit.isEmpty && !turns(words) && (inline || words.filter { !["the", "button", "le", "bouton"].contains($0) } != [hit[0]] || !isCalendars(hit[0], at: f, on: s)) }
        func split(_ t: String) -> [String] { Named.fold(t).split(separator: " ").map(String.init) }
        switch a {
        case .key(let k): return ["return", "enter", "cmd+return", "cmd+enter"].contains(k.lowercased())
        case .press(let id):
            guard let e = s.elements.first(where: { $0.id == id }), ["AXButton", "AXLink", "AXMenuItem"].contains(e.axRole) else { return false }
            let w = split(e.said); return sending(w, w.prefix(1).filter(sends.contains), e.frame)
        case .point(let t):
            guard t.kind == .tap else { return false }
            // What is written at the place counts more than what the model calls it.
            let there = split(t.path.first?.words.joined(separator: " ") ?? ""), said = split(t.what), hit = (there + said).filter(sends.contains)
            let f = t.path.first.map { CGRect(origin: $0.at, size: .zero) }
            if !there.isEmpty { return sending(there, there.filter(sends.contains), f) || (there.filter(sends.contains).isEmpty && sending(said, said.filter(sends.contains), f)) }
            return sending(said, hit, f)
        default: return false
        }
    }
}
