import Foundation

/// A date field that does not show its parts takes them one after another from the keyboard, in the order of the user's region. This turns a plain value into those keys.
enum DateKeys {
    /// A moment the way it is typed: "2027-01-31", "14:05", or both. `holds` is what a native field says it shows (NSAccessibilityDateTimeComponentsFlags); both when it does not say.
    static func plain(_ d: Date, holds: Int = 0, zone: TimeZone = .current) -> String {
        var c = Calendar(identifier: .gregorian); c.timeZone = zone; let p = c.dateComponents([.year, .month, .day, .hour, .minute], from: d)
        let day = String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!), time = String(format: "%02d:%02d", p.hour!, p.minute!)
        return holds & 0xc0 != 0 && holds & 0x0c == 0 ? day : holds & 0x0c != 0 && holds & 0xc0 == 0 ? time : day + " " + time
    }
    /// The same value as numbers.
    static func moment(_ text: String) -> Moment? {
        guard of(text) != nil else { return nil }
        var m = Moment()
        for p in plain(text) ?? [] {
            let d = p.split(separator: "-").compactMap { Int($0) }, t = p.split(separator: ":").compactMap { Int($0) }
            if d.count == 3 { m.day = (d[0], d[1], d[2]) } else if t.count == 2 { m.time = (t[0], t[1]) }
        }
        return m.day == nil && m.time == nil ? nil : m
    }
    /// "2027-01-31", "14:05", "2:05 PM", or a date and a time. Nil for anything else, and for a day or an hour that does not exist.
    static func of(_ text: String, locale: Locale = .current) -> (keys: [String], order: String)? {
        guard let t = plain(text) else { return nil }
        guard (1...2).contains(t.count) else { return nil }
        var keys: [String] = [], said: [String] = []
        for (i, p) in t.enumerated() {
            if i == 0, let d = date(p, locale) { keys += d.keys; said.append(d.order) } else if i == t.count - 1, let h = time(p, locale) { keys += (i > 0 && keys.last?.count == 1 && said[0].hasSuffix("year") ? ["right"] : []) + h.keys; said.append(h.order) } else { return nil }
        }
        return (keys, said.joined(separator: ", "))
    }
    /// Its pieces, with the half of the day worked into the hour.
    private static func plain(_ text: String) -> [String]? {
        var t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "T", with: " ").split(separator: " ").map(String.init)
        // "9:22 PM" and "9:22pm" say the same as 21:22.
        if let l = t.last?.lowercased(), let half = ["am", "pm"].first(where: l.hasSuffix) {
            let own = l.dropLast(2); t.removeLast(); if !own.isEmpty { t.append(String(own)) }
            let n = t.last?.split(separator: ":").map { Int($0) } ?? []; guard n.count == 2, let h = n[0], (1...12).contains(h), n[1] != nil else { return nil }
            t[t.count - 1] = "\(h % 12 + (half == "pm" ? 12 : 0)):\(t.last!.split(separator: ":")[1])"
        }
        return t
    }
    private static func date(_ s: String, _ l: Locale) -> (keys: [String], order: String)? {
        let n = s.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard n.count == 3, let y = n[0], let m = n[1], let d = n[2], (1000...9999).contains(y) else { return nil }
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
        let parts = DateComponents(year: y, month: m, day: d); guard let real = c.date(from: parts), case let r = c.dateComponents([.year, .month, .day], from: real), r.year == y, r.month == m, r.day == d else { return nil }
        let order = (DateFormatter.dateFormat(fromTemplate: "yMd", options: 0, locale: l) ?? "yMd").reduce(into: [Character]()) { if "yMd".contains($1), !$0.contains($1) { $0.append($1) } }
        guard order.count == 3 else { return nil }
        var keys: [String] = []
        for (i, p) in order.enumerated() {
            keys += (p == "y" ? "\(y)" : String(format: "%02d", p == "M" ? m : d)).map(String.init)
            if p == "y", i < 2 { keys.append("right") }      // a year can have more digits, so the field waits for them
        }
        return (keys, order.map { $0 == "y" ? "year" : $0 == "M" ? "month" : "day" }.joined(separator: " "))
    }
    private static func time(_ s: String, _ l: Locale) -> (keys: [String], order: String)? {
        let n = s.split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
        guard n.count == 2, let h = n[0], let m = n[1], (0...23).contains(h), (0...59).contains(m) else { return nil }
        let half = DateFormatter.dateFormat(fromTemplate: "jmm", options: 0, locale: l)?.contains("a") == true
        let keys = (String(format: "%02d", half ? (h + 11) % 12 + 1 : h) + String(format: "%02d", m)).map(String.init)
        return (keys + (half ? [h < 12 ? "a" : "p"] : []), half ? "hour minutes am or pm" : "hour minutes")
    }
}
