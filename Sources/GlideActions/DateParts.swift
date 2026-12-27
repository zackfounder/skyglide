import ApplicationServices
import Foundation

/// The parts of a date or time field on a page: one small spinner for each number. The page's own language decides their order and whether there is an AM and PM,
/// not the region of this Mac, and not every browser moves on by itself after two digits. So each part is found by its name, filled by itself and read back.
enum DatePart: String, CaseIterable {
    case year, month, day, hour, minute, half

    private static let names: [String: DatePart] = ["year": .year, "annee": .year, "month": .month, "mois": .month, "day": .day, "jour": .day, "hour": .hour, "hours": .hour, "heure": .hour, "heures": .hour, "minute": .minute, "minutes": .minute, "ampm": .half]
    /// By its name, where the first word that says it counts: a browser may put the name of the whole field behind it. The half of the day often has no name, only what it says.
    static func of(_ label: String, says: String) -> DatePart? {
        let t = AXEyes.fold(label).replacingOccurrences(of: "am/pm", with: "ampm")
        for w in t.split(whereSeparator: { !$0.isLetter }) { if ["second", "seconds", "seconde", "secondes", "millisecond", "milliseconds", "milliseconde", "millisecondes"].contains(String(w)) { return nil }; if let p = names[String(w)] { return p } }
        return half(says) == nil ? nil : .half
    }
    /// True for the morning. Nil when it is neither.
    static func half(_ s: String) -> Bool? { switch s.lowercased().filter(\.isLetter) { case "am": true; case "pm": false; default: nil } }
    var word: String { self == .half ? "am or pm" : rawValue }
}

struct DateField {
    struct Part { let kind: DatePart, element: AXUIElement }
    let whole: AXUIElement, parts: [Part]

    /// Nil when this field does not show its parts, as a date of a Mac app.
    init?(_ e: AXUIElement) {
        var found: [Part] = []
        func go(_ x: AXUIElement, _ depth: Int) {
            for c in AX.elements(x, kAXChildrenAttribute) where found.count < 8 {
                guard AX.string(c, kAXRoleAttribute) == "AXIncrementor" else { if depth < 5 { go(c, depth + 1) }; continue }
                let label = [kAXTitleAttribute, kAXDescriptionAttribute].compactMap { AX.string(c, $0) }.first { !$0.isEmpty } ?? ""
                if let k = DatePart.of(label, says: Self.said(c)) { found.append(Part(kind: k, element: c)) }
            }
        }
        go(e, 0)
        guard !found.isEmpty, Set(found.map(\.kind)).count == found.count else { return nil }
        whole = e; parts = found
    }
    static func said(_ e: AXUIElement) -> String { AX.string(e, kAXValueDescriptionAttribute) ?? "" }
    func has(_ k: DatePart) -> Bool { parts.contains { $0.kind == k } }
    var order: String { parts.map(\.kind.word).joined(separator: " ") }

    /// What a part holds. An empty one says 0, except the half of the day: that one shows a half and says -1.
    static func holds(_ p: Part) -> Int? {
        guard let n = AX.string(p.element, kAXValueAttribute).flatMap(Double.init), n.isFinite, abs(n) < 1e6 else { return nil }
        guard p.kind == .half else { return Int(n) }
        return n < 0 ? nil : DatePart.half(said(p.element)).map { $0 ? 0 : 1 }
    }
    /// What each part must hold, in the order of the field. Nil when the field asks for nothing of what was given, or has no place for a piece of it.
    func wanted(_ m: Moment) -> [(part: Part, number: Int, keys: String)]? {
        if m.day != nil, !(has(.year) && has(.month) && has(.day)) { return nil }
        if m.time != nil, !(has(.hour) && has(.minute)) { return nil }
        let out = parts.compactMap { p -> (part: Part, number: Int, keys: String)? in
            guard let (n, k) = Self.value(p.kind, m, halves: has(.half)) else { return nil }
            return (p, n, k)
        }
        return out.isEmpty ? nil : out
    }
    static func value(_ k: DatePart, _ m: Moment, halves: Bool) -> (Int, String)? {
        func two(_ n: Int) -> (Int, String) { (n, String(format: "%02d", n)) }
        switch k {
        case .year: return m.day.map { ($0.year, String($0.year)) }
        case .month: return m.day.map { two($0.month) }
        case .day: return m.day.map { two($0.day) }
        case .hour: return m.time.map { two(halves ? ($0.hour + 11) % 12 + 1 : $0.hour) }
        case .minute: return m.time.map { two($0.minute) }
        case .half: return m.time.map { $0.hour < 12 ? (0, "a") : (1, "p") }
        }
    }
    /// As written in a request: 2012-10-09, 21:05, or both. Empty while a part of it is missing.
    var text: String {
        let v = Dictionary(uniqueKeysWithValues: parts.compactMap { p in Self.holds(p).map { (p.kind, $0) } }); var out: [String] = []
        if let y = v[.year], let m = v[.month], let d = v[.day], y > 0, m > 0, d > 0 { out.append(String(format: "%04d-%02d-%02d", y, m, d)) }
        if let h = v[.hour], let m = v[.minute] {
            // Midnight and an empty field both say 0, and only the time of the whole field tells them apart.
            if has(.half) { if let half = v[.half], h > 0 { out.append(String(format: "%02d:%02d", h % 12 + (half == 1 ? 12 : 0), m)) } }
            else if h > 0 || m > 0 || Moment(day: nil, time: (0, 0)).isSaid(by: AX.value(whole, kAXValueAttribute)) == true { out.append(String(format: "%02d:%02d", h, m)) }
        }
        return out.joined(separator: " ")
    }
}

/// A date, a time or both.
struct Moment {
    var day: (year: Int, month: Int, day: Int)?, time: (hour: Int, minute: Int)?
    /// Whether the whole field says the same. Nil when it does not say a date at all. A browser counts with the clock of today, also for a day in summer, so both ways are tried.
    func isSaid(by v: AnyObject?, zone: TimeZone = .current, now: Date = Date()) -> Bool? {
        guard let d = v as? Date else { return nil }
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
        return [zone.secondsFromGMT(for: d), zone.secondsFromGMT(for: now)].contains { off in
            let p = c.dateComponents([.year, .month, .day, .hour, .minute], from: d.addingTimeInterval(Double(off)))
            return (day.map { p.year == $0.year && p.month == $0.month && p.day == $0.day } ?? true) && (time.map { p.hour == $0.hour && p.minute == $0.minute } ?? true)
        }
    }
    /// With the month as a word, so that nobody has to guess which number is the day.
    var words: String {
        let names = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        return [day.map { "\($0.day) \(names[$0.month - 1]) \($0.year)" }, time.map { String(format: "%02d:%02d", $0.hour, $0.minute) }].compactMap { $0 }.joined(separator: " ")
    }
}
