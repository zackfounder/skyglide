import Foundation
import GlideKit

/// Turns what a person says or types into signs: "x squared plus three x equals ten" → "x^2 + 3 x = 10". English and French.
enum MathWords {
    private static let small: [String: Int] = {
        var w: [String: Int] = [:]
        for (i, n) in "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen".split(separator: " ").enumerated() { w[String(n)] = i }
        for (i, n) in "zéro un deux trois quatre cinq six sept huit neuf dix onze douze treize quatorze quinze seize".split(separator: " ").enumerated() { w[String(n)] = i }
        for (n, v) in ["une": 1, "twenty": 20, "vingt": 20, "vingts": 20, "thirty": 30, "trente": 30, "forty": 40, "quarante": 40, "fifty": 50, "cinquante": 50, "sixty": 60, "soixante": 60, "seventy": 70, "septante": 70, "eighty": 80, "ninety": 90, "nonante": 90] { w[n] = v }
        return w
    }()
    private static let big = ["hundred": 100, "cent": 100, "cents": 100, "thousand": 1000, "mille": 1000, "million": 1_000_000, "millions": 1_000_000]

    /// "vingt-cinq" is one number. "2x-sqrt(4)" and "pi-sqrt(2)" have a minus in them: only a dash between two number words goes.
    private static let joined: NSRegularExpression = { let w = (Array(small.keys) + Array(big.keys)).sorted { $0.count > $1.count }.joined(separator: "|"); return try! NSRegularExpression(pattern: "(?<!\\p{L})(\(w)|et|and)-(?=(?:\(w)|et|and)(?!\\p{L}))") }()
    /// Every run of number words becomes one number. "quatre vingt dix sept" → 97, "two hundred and five" → 205. Words that make no number stay.
    static func digits(_ t: String) -> String {
        let w = joined.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "$1 ").split(separator: " ").map(String.init)
        var out: [String] = [], i = 0
        while i < w.count {
            guard small[w[i]] != nil || big[w[i]] != nil, !(w[i].hasPrefix("cent") && i > 0 && ["per", "pour"].contains(out.last ?? "")) else { out.append(w[i]); i += 1; continue }
            var total = 0, part = 0, last = Int.max, ok = true, top = Int.max
            while i < w.count {
                if let v = small[w[i]] {
                    if v == 20, last == 4, part % 100 == 4 { part += 76; last = 20 }                             // quatre vingt
                    else if v < 10 ? last >= 20 && part % 10 == 0 || part == 0 || last == 10 && v > 6 : v < 20 ? part % 100 == 0 || [60, 80].contains(part % 100) : part % 100 == 0 { part += v; last = v } else { break }
                } else if let b = big[w[i]] {
                    if b == 100 { guard part < 10 else { ok = false; break }; part = max(1, part) * 100 } else { guard b < top else { ok = false; break }; top = b; total += max(1, part) * b; part = 0 }
                    last = b
                } else if ["and", "et"].contains(w[i]), i + 1 < w.count, let v = small[w[i + 1]], last == 100 || last == 1000 && v < 100 && w[i] == "and" || w[i] == "et" && [1, 11].contains(v) && last >= 20 && last <= 60 { }
                else { break }
                i += 1
            }
            if !ok { return t }
            out.append(String(total + part))
        }
        return out.joined(separator: " ")
    }

    private static let phrases: [(String, String)] = [
        ("is equal to|equals?|est égale? à|égale?|égal à", "="), ("multiplied by|times|multipliée? par|fois", "*"), ("divided by|over|divisée? par|sur", "/"), ("plus", "+"), ("minus|moins", "-"),
        ("squared|au carré", "^2"), ("cubed|au cube", "^3"), ("to the power(?: of)?|raised to(?: the power(?: of)?)?|(?:à la )?puissance|exposant", "^"),
        ("(?:the )?square root of|(?:la )?racine carrée? (?:de|d')", " sqrtof "), ("(?:the )?cube root of|(?:la )?racine cubique (?:de|d')", " cbrtof "), ("percent|per cent|pour ?cent", "%"), ("factorial|factorielle", "!"), ("infinity|l'infini|infini", " inf "), ("open (?:bracket|parenthesis)|ouvrez? la parenthèse", "("), ("close (?:bracket|parenthesis)|fermez? la parenthèse", ")"),
    ]
    private static let compiled = phrases.map { (try! NSRegularExpression(pattern: "(?<!\\p{L})(?:\($0.0))(?!\\p{L})"), $0.1) } + [(try! NSRegularExpression(pattern: "racine carrée? d'"), " sqrtof "), (try! NSRegularExpression(pattern: "racine cubique d'"), " cbrtof ")]
    /// Lower case, straight quotes, and the words above as signs. What is not known stays and makes the formula unreadable, which is right.
    static func signs(_ s: String, _ l: Language) -> String {
        var t = digits(clean(s))
        for (r, w) in compiled { t = r.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: " \(w) ") }
        return numbers(t, l)
    }
    static func clean(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased().trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "[\u{00A0}\u{202F}]", with: " ", options: .regularExpression) }
    /// Takes the sign out of every place where the pattern holds.
    private static func close(_ p: String, _ sign: String, _ s: String) -> String {
        var t = s; while let r = t.range(of: p, options: .regularExpression) { t.replaceSubrange(r, with: t[r].replacingOccurrences(of: sign, with: "")) }; return t
    }
    /// 1 200 → 1200, only where every group has three digits and no other number stands beside it.
    static func spaced(_ s: String) -> String { close("(?<![\\d.,])(?<!\\d )\\d{1,3}(?: \\d{3})+(?!\\d)(?! \\d)", " ", s) }
    /// 1,200 and 3,5 and 1 200, as the language writes them.
    static func numbers(_ s: String, _ l: Language) -> String {
        var t = spaced(s)
        if l == .en { t = close("(?<![\\d.,])\\d{1,3}(?:,\\d{3})+(?![\\d,])", ",", t) }
        else { t = t.replacingOccurrences(of: "(?<=\\d),(?=\\d)", with: ".", options: .regularExpression) }
        return t
    }
    /// "1,200" and "1.200" in French may be twelve hundred or one and a fifth. Then nothing is answered at once.
    static func unsure(_ s: String, _ l: Language) -> Bool { l == .fr && s.range(of: "(?<![\\d.,])[1-9]\\d{0,2}(?:,\\d{2}0(?![\\d.,])|\\.\\d{3}(?!\\d))", options: .regularExpression) != nil }
    /// The numbers of "1,200 and 1,300", "12,5 ; 13" or "4, 8, 6", with plain dots. Nil when a comma or a space can be read in two ways, as in "100,200 and 300".
    static func list(_ raw: String, _ l: Language) -> [String]? {
        func full(_ p: String, _ s: String) -> Bool { s.range(of: "^(?:\(p))$", options: .regularExpression) != nil }
        guard !unsure(raw, l) else { return nil }
        let all = raw.replacingOccurrences(of: "\\s*(?:;|,\\s+|,?\\s*\\b(?:and|et)\\b(?: de\\b)?)\\s*", with: "\u{1}", options: .regularExpression).split(separator: "\u{1}").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " ,")) }.filter { !$0.isEmpty }
        let plain = l == .fr ? "-?\\d+(?:[.,]\\d+)?" : "-?\\d+(?:\\.\\d+)?", group = l == .fr ? "-?\\d{1,3}(?: \\d{3})+(?:,\\d+)?" : "-?\\d{1,3}(?:(?:,\\d{3})+|(?: \\d{3})+)(?:\\.\\d+)?"
        var out: [String] = [], joined = false, apart = false
        for c in all {
            if full(plain, c) { out.append(c.replacingOccurrences(of: ",", with: ".")); continue }
            if full(group, c) {
                let g = c.split(whereSeparator: { " ,.-".contains($0) }); guard all.count > 1, g[0].count < 3 || g.dropFirst().contains(where: { $0.hasPrefix("0") }) else { return nil }
                joined = true; let t = c.filter { $0 != " " }; out.append(l == .fr ? t.replacingOccurrences(of: ",", with: ".") : t.filter { $0 != "," }); continue
            }
            let tight = !c.contains(" "), p = c.split(separator: tight ? "," : " ").map(String.init)
            guard p.count > 1, p.allSatisfy({ full(tight ? "\\d+" : plain, $0) }), !tight || p.count > 2 || l == .en && all.count == 1 else { return nil }
            for (a, b) in zip(p, p.dropFirst()) where full("\\d{1,3}", a) && full("\\d{3}(?:[.,]\\d+)?", b) { return nil }
            apart = true; out += p.map { $0.replacingOccurrences(of: ",", with: ".") }
        }
        return joined && apart ? nil : out
    }
}
