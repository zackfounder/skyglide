import Foundation
import GlideKit

/// Turns an answer written for the eye into words for the ear: no markdown, no long addresses, units and money as people say them.
public enum SpokenText {
    /// Longer answers stop at the end of a sentence. The screen shows the rest.
    public static let most = 60

    /// Only the start of a long page is looked at, which is plenty for a minute of words.
    public static func clean(_ text: String, _ l: Language, most: Int = most) -> String {
        cap(numbers(symbols(addresses(plain(String(text.prefix(4000)))), l), l), most).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Small tools
    private static let made = NSCache<NSString, NSRegularExpression>()
    private static func regex(_ p: String) -> NSRegularExpression {
        if let r = made.object(forKey: p as NSString) { return r }
        let r = try! NSRegularExpression(pattern: p, options: [.anchorsMatchLines]); made.setObject(r, forKey: p as NSString); return r
    }
    private static func swap(_ s: String, _ p: String, _ by: String) -> String { regex(p).stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: by) }
    /// Groups that took no part are empty. Nil from `f` leaves the match as it was.
    private static func swap(_ s: String, _ p: String, _ f: ([String]) -> String?) -> String {
        var out = "", at = s.startIndex
        for m in regex(p).matches(in: s, range: NSRange(s.startIndex..., in: s)) {
            guard let r = Range(m.range, in: s) else { continue }
            out += s[at..<r.lowerBound]
            out += f((0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }) ?? String(s[r])
            at = r.upperBound
        }
        return out + s[at...]
    }

    // MARK: Marks for the eye
    private static func plain(_ text: String) -> String {
        var s = text.replacingOccurrences(of: "\r\n", with: "\n")
        s = swap(s, "```[\\s\\S]*?(```|\\z)", " ")
        s = swap(s, "!?\\[([^\\[\\]\\n]{0,300})\\]\\([^)\\n]{0,2000}\\)", "$1")
        s = swap(s, "`([^`\\n]*)`", "$1")
        s = swap(s, "</?[a-zA-Z][^>\\n]{0,80}>", "")
        s = swap(s, "^[ \\t:|-]*-{3,}[ \\t:|-]*$", "")                    // a rule, or the line under a table's head
        s = swap(s, "^[ \\t]*\\|(.*)$") { $0[1].split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: ", ") }
        s = swap(s, "^[ \\t]*(#{1,6}|>{1,6}|[-*•+])[ \\t]+", "")
        s = swap(s, "^[ \\t]*\\d{1,2}[.)][ \\t]+", "")
        s = swap(s, "\\*\\*([^*\\n]+)\\*\\*|__([^_\\n]+)__") { $0[1] + $0[2] }
        s = swap(s, "(?<![\\w*])[*_](?=\\S)([^*_\\n]+)(?<=\\S)[*_](?![\\w*])", "$1")
        s = swap(s, "~~([^~\\n]+)~~", "$1")
        s = String(s.unicodeScalars.filter { !($0.properties.isEmojiPresentation || $0.value == 0xFE0F || $0.value == 0x200D || (0x2600...0x27BF).contains($0.value) || $0.value >= 0x1F000 && $0.properties.isEmoji) })
        // Each line is said by itself.
        return s.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .map { ".!?…:;,".contains($0.last!) ? $0 : $0 + "." }.joined(separator: " ")
    }
    private static func addresses(_ s: String) -> String {
        var s = swap(s, "(?i)\\b(?:https?|ftp)://(?:[^\\s/@]*@)?(?:www\\.)?([^\\s/:?#,;)>\"»]*[^\\s/:?#,;.!)>\"»])(?:[/:?#][^\\s)>\"»]*[^\\s.,;:!?)>\"»]|/)?", "$1")
        s = swap(s, "(?i)(?<![\\w@.])www\\.([a-z0-9-]{1,40}(?:\\.[a-z0-9-]{1,40}){0,4}\\.[a-z]{2,20})(?:/[^\\s)>\"»]*[^\\s.,;:!?)>\"»]|/)?", "$1")
        s = swap(s, "(?i)(?<![\\w@./])((?:[a-z0-9-]{1,40}\\.){1,5}(?:com|org|net|fr|io|ai|app|dev|eu|uk|co|be|ch|ca|info))/(?:[^\\s)>\"»]*[^\\s.,;:!?)>\"»])?", "$1")
        // A file is known by its name, not by the folders above it.
        return swap(s, "(?<![\\w/])~?/(?:[^\\s/]{1,100}/){1,30}([^\\s/]*[^\\s/.,;:!?)])/?", "$1")
    }
    private static func symbols(_ s: String, _ l: Language) -> String {
        let en = l == .en
        var s = s
        for (a, e, f) in [("&", "and", "et"), ("≈", "about", "environ"), ("→", "to", "vers"), ("≥", "at least", "au moins"), ("≤", "at most", "au plus"), ("×", "times", "fois"), ("·", ",", ","), ("•", ",", ",")] where s.contains(a) {
            s = swap(s, "\\s*\(a)\\s*", en ? (e == "," ? ", " : " \(e) ") : (f == "," ? ", " : " \(f) "))
        }
        s = swap(s, "\\s=\\s", en ? " equals " : " égale ")
        return swap(s, "\\s+[–—]\\s+", ", ")
    }

    // MARK: Numbers
    private static let months: [Language: [String]] = [
        .en: ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"],
        .fr: ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"]]
    /// Written form: English one and many, French one and many. "h" and "m" and the like count only right after a number.
    private static let units: [String: (String, String, String, String)] = [
        "%": ("percent", "percent", "pour cent", "pour cent"), "°C": ("degree", "degrees", "degré", "degrés"), "°F": ("degree Fahrenheit", "degrees Fahrenheit", "degré Fahrenheit", "degrés Fahrenheit"), "°": ("degree", "degrees", "degré", "degrés"),
        "km/h": ("kilometre an hour", "kilometres an hour", "kilomètre heure", "kilomètres heure"), "mph": ("mile an hour", "miles an hour", "mile à l'heure", "miles à l'heure"), "km": ("kilometre", "kilometres", "kilomètre", "kilomètres"),
        "m²": ("square metre", "square metres", "mètre carré", "mètres carrés"), "m": ("metre", "metres", "mètre", "mètres"), "cm": ("centimetre", "centimetres", "centimètre", "centimètres"), "mm": ("millimetre", "millimetres", "millimètre", "millimètres"),
        "kg": ("kilo", "kilos", "kilo", "kilos"), "g": ("gram", "grams", "gramme", "grammes"), "l": ("litre", "litres", "litre", "litres"), "L": ("litre", "litres", "litre", "litres"), "ml": ("millilitre", "millilitres", "millilitre", "millilitres"),
        "TB": ("terabyte", "terabytes", "téraoctet", "téraoctets"), "GB": ("gigabyte", "gigabytes", "gigaoctet", "gigaoctets"), "MB": ("megabyte", "megabytes", "mégaoctet", "mégaoctets"), "KB": ("kilobyte", "kilobytes", "kilooctet", "kilooctets"),
        "To": ("terabyte", "terabytes", "téraoctet", "téraoctets"), "Go": ("gigabyte", "gigabytes", "gigaoctet", "gigaoctets"), "Mo": ("megabyte", "megabytes", "mégaoctet", "mégaoctets"), "Ko": ("kilobyte", "kilobytes", "kilooctet", "kilooctets"),
        "ms": ("millisecond", "milliseconds", "milliseconde", "millisecondes"), "s": ("second", "seconds", "seconde", "secondes"), "sec": ("second", "seconds", "seconde", "secondes"), "min": ("minute", "minutes", "minute", "minutes"), "h": ("hour", "hours", "heure", "heures"),
        "kWh": ("kilowatt hour", "kilowatt hours", "kilowattheure", "kilowattheures"), "W": ("watt", "watts", "watt", "watts"), "GHz": ("gigahertz", "gigahertz", "gigahertz", "gigahertz"), "Hz": ("hertz", "hertz", "hertz", "hertz")]
    private static let unitPattern = "(?<![\\w.,])(\\d+(?:[.,]\\d+)?) ?(" + units.keys.sorted { $0.count > $1.count }.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|") + ")(?![\\w²/°])"
    private static let coins: [String: (String, String, String, String)] = ["€": ("euro", "euros", "euro", "euros"), "EUR": ("euro", "euros", "euro", "euros"), "$": ("dollar", "dollars", "dollar", "dollars"), "USD": ("dollar", "dollars", "dollar", "dollars"), "£": ("pound", "pounds", "livre", "livres"), "GBP": ("pound", "pounds", "livre", "livres")]

    /// One in English, below two in French.
    private static func named(_ n: Double, _ w: (String, String, String, String), _ l: Language) -> String { l == .en ? (n == 1 ? w.0 : w.1) : (n < 2 ? w.2 : w.3) }
    /// "1,234.50" and "1 234,50" both give 1234 and 50. A comma or dot before exactly three digits is a group.
    private static func parts(_ s: String) -> (whole: Int, rest: String)? {
        let t = s.filter { !$0.isWhitespace }
        guard let i = t.lastIndex(where: { ",.".contains($0) }) else { return Int(t).map { ($0, "") } }
        let tail = String(t[t.index(after: i)...]), head = t[..<i].filter(\.isNumber)
        return tail.count == 3 && !head.isEmpty && head != "0" ? Int(head + tail).map { ($0, "") } : Int(head).map { ($0, tail) }
    }
    private static func money(_ n: String, _ size: String, _ sign: String, _ l: Language) -> String? {
        guard let w = coins[sign], let (whole, rest) = parts(n) else { return nil }
        let en = l == .en, number = rest.isEmpty ? "\(whole)" : "\(whole)\(en ? "." : ",")\(rest)", value = Double("\(whole).\(rest.isEmpty ? "0" : rest)") ?? 0
        if !size.isEmpty {
            let z = size.lowercased()
            if z == "k" { return "\(number) \(en ? "thousand" : "mille") \(en ? w.1 : w.3)" }
            let big = z.hasPrefix("b") || z.hasPrefix("md") || z.hasPrefix("milliard") ? ("billion", "billion", "milliard", "milliards") : ("million", "million", "million", "millions")
            return "\(number) \(named(value, big, l)) " + (en ? w.1 : w.3 == "euros" ? "d'euros" : "de \(w.3)")
        }
        guard rest.count == 2, let cents = Int(rest) else { return "\(number) \(named(value, w, l))" }
        if cents == 0 { return "\(whole) \(named(Double(whole), w, l))" }
        let small = sign == "£" || sign == "GBP" ? (en ? (cents == 1 ? "penny" : "pence") : "pence") : en ? (cents == 1 ? "cent" : "cents") : sign == "€" || sign == "EUR" ? (cents < 2 ? "centime" : "centimes") : (cents < 2 ? "cent" : "cents")
        return whole == 0 ? "\(cents) \(small)" : "\(whole) \(named(Double(whole), w, l)) \(cents)"
    }
    private static func time(_ h: Int, _ m: Int, _ half: String, _ l: Language) -> String? {
        guard h < 25, m < 60 else { return nil }
        if l == .fr {
            let hour = h == 0 || h == 24 ? "minuit" : h == 12 ? "midi" : h == 1 ? "1 heure" : "\(h) heures"
            return m == 0 ? hour : "\(hour) \(m)"
        }
        if !half.isEmpty { return m == 0 ? "\(h) \(half)" : nil }
        if h == 0 || h == 24 { return m == 0 ? "midnight" : "12:\(two(m)) AM" }
        if h == 12, m == 0 { return "noon" }
        return h > 12 ? (m == 0 ? "\(h - 12) PM" : "\(h - 12):\(two(m)) PM") : m == 0 ? "\(h) o'clock" : nil
    }
    private static func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

    private static func numbers(_ s: String, _ l: Language) -> String {
        let en = l == .en, minus = en ? "minus " : "moins ", to = en ? " to " : " à "
        var s = swap(s, "[\u{00A0}\u{202F}\u{2009}]", " ")
        s = swap(s, "\\b(\\d{4})-(\\d{2})-(\\d{2})\\b") { g in
            guard let m = Int(g[2]), (1...12).contains(m), let d = Int(g[3]), (1...31).contains(d) else { return nil }
            let name = months[l]![m - 1]; return en ? "\(name) \(d), \(g[1])" : "\(d == 1 ? "1er" : "\(d)") \(name) \(g[1])"
        }
        // "9:00-10:30", "5-10 km". Not phone numbers, dates or scores of three numbers.
        s = swap(s, "(?<![\\w-./:])(\\d{1,2}(?::\\d{2}|h\\d{0,2})) ?[-–] ?(\\d{1,2}(?::\\d{2}|h\\d{0,2}))(?![\\w-])", "$1\(to)$2")
        s = swap(s, "(?<![\\w-./:])(\\d{1,4}(?:[.,]\\d+)?) ?– ?(\\d{1,4})(?![\\w-./:]*\\d)", "$1\(to)$2")
        s = swap(s, "(?<![\\w-./:])(\\d{1,4}(?:[.,]\\d+)?)-(\\d{1,4}(?:[.,]\\d+)?)(?= ?(?:€|%|°|km|kg|min|h\\b|cm|m\\b|g\\b))", "$1\(to)$2")
        s = swap(s, "(?<![\\w-./:])(\\d{1,2}):(\\d{2})(?: ?([AaPp])(?:\\.[Mm]\\.|[Mm]\\b))?(?![\\d:])") { time(Int($0[1])!, Int($0[2])!, $0[3].isEmpty ? "" : $0[3].uppercased() + "M", l) }
        if !en { s = swap(s, "(?<![\\w.,])(\\d{1,2}) ?h ?(\\d{2})\\b") { time(Int($0[1])!, Int($0[2])!, "", l) } }
        s = swap(s, "(?<![\\w)\\]])[-−](?=[€$£]?\\d)", minus)
        let n = "(\\d{1,3}(?:[ ,.]\\d{3})+(?:[.,]\\d{1,2})?|\\d+(?:[.,]\\d+)?)", size = "(?: ?(k|K|Mds?|M|B|bn|million|billion|milliards?|millions)\\b)?"
        s = swap(s, "([€$£])" + n + size) { money($0[2], $0[3], $0[1], l) }
        s = swap(s, "(?<![\\w.,])" + n + " ?(k|Mds?|M)? ?(€|\\$|£|(?:EUR|USD|GBP)\\b)") { money($0[1], $0[2], $0[3], l) }
        if !en { s = swap(s, "(?<![\\w.,])(\\d{1,3}(?: \\d{3})+)(?![\\d])") { $0[1].filter { $0 != " " } } }      // "12 500" is one number, not two
        s = swap(s, unitPattern) { g in
            guard let w = units[g[2]], let v = Double(g[1].replacingOccurrences(of: ",", with: ".")) else { return nil }
            return "\(en ? g[1] : g[1].replacingOccurrences(of: ".", with: ",")) \(named(v, w, l))"
        }
        s = swap(s, "\\s+([.,;!?])(?=\\s|$)", "$1")
        return swap(s, "\\s{2,}", " ")
    }

    // MARK: Length
    private static let short: Set<String> = ["m", "mm", "mme", "mr", "mrs", "ms", "dr", "st", "no", "vs", "etc", "e.g", "i.e", "p", "ex", "env", "av", "apr"]
    static func sentences(_ s: String) -> [String] {
        var out: [String] = [], now = ""
        for w in s.split(whereSeparator: \.isWhitespace) {
            now += now.isEmpty ? String(w) : " " + w
            let bare = w.trimmingCharacters(in: CharacterSet(charactersIn: "\"”»)’'"))
            if let c = bare.last, ".!?…".contains(c), !(c == "." && short.contains(bare.dropLast().lowercased())) { out.append(now); now = "" }
        }
        return now.isEmpty ? out : out + [now]
    }
    private static func cap(_ s: String, _ most: Int) -> String {
        var out: [String] = [], n = 0
        for t in sentences(s) {
            let words = t.split(separator: " ")
            if n + words.count > most {
                guard out.isEmpty else { break }
                // One endless sentence: stop at its last comma, if that leaves enough of it.
                let first = words.prefix(most), stop = first.lastIndex { ",;:".contains($0.last!) }.flatMap { $0 >= most / 3 ? $0 : nil } ?? first.count - 1
                return first[...stop].joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ",;: ")) + "."
            }
            out.append(t); n += words.count
        }
        return out.joined(separator: " ")
    }
}
