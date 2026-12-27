import Foundation
import GlideKit

/// A sum said or typed in plain words, English or French. Anything less than certain is nil and goes to the model.
struct Arithmetic: Equatable {
    enum Op: String { case add = "+", subtract = "−", multiply = "×", divide = "÷" }
    let numbers: [String], ops: [Op]            // digits with a plain dot
    let percentLast: Bool                       // 1200 × 20 %
    let result: Double

    static let equals = ["equals", "égal", "égale", "est égal à"], allClear = ["all clear", "tout effacer"], clear = ["clear", "effacer"]
    private static let digits = ["0": "0", "1": "1", "2": "2", "3": "3", "4": "4", "5": "5", "6": "6", "7": "7", "8": "8", "9": "9"]

    /// Labels for every key, in order. Several names per key, because Calculator follows the system language.
    var keys: [[String]] {
        var out: [[String]] = []
        for (i, n) in numbers.enumerated() {
            if i > 0 {
                switch ops[i - 1] {
                case .add: out.append(["add", "plus", "additionner", "ajouter", "addition"])
                case .subtract: out.append(["subtract", "minus", "soustraire", "moins", "soustraction"])
                case .multiply: out.append(["multiply", "multiplier", "multiplication"])
                case .divide: out.append(["divide", "diviser", "division"])
                }
            }
            for c in n { out.append(c == "." ? ["point", "decimal", "virgule", "séparateur décimal"] : [String(c)]) }
        }
        if percentLast { out.append(["percent", "pourcentage", "pour cent", "pourcent"]) }
        return out
    }

    func sentence(_ l: Language) -> String {
        var s = Self.show(numbers[0], l)
        for (i, o) in ops.enumerated() { s += " \(o.rawValue) " + Self.show(numbers[i + 1], l) }
        if percentLast { s += l == .fr ? "\u{202F}%" : "%" }
        return s + " = " + Self.format(result, l)
    }
    private static func show(_ n: String, _ l: Language) -> String { l == .fr ? n.replacingOccurrences(of: ".", with: ",") : n }
    static func format(_ v: Double, _ l: Language) -> String {
        v.formatted(.number.precision(.fractionLength(0...6)).locale(Locale(identifier: l == .fr ? "fr_FR" : "en_US")))
    }

    /// True when this text from the display is the result, whichever way the numbers are written.
    func matches(_ shown: String) -> Bool {
        let t = shown.unicodeScalars.filter { !CharacterSet.whitespaces.contains($0) && $0.properties.generalCategory != .format }.map(String.init).joined().replacingOccurrences(of: "−", with: "-")
        guard !t.isEmpty, t.allSatisfy({ $0.isNumber || "-.,'\u{2019}eE+".contains($0) }) else { return false }
        let plain = t.replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "\u{2019}", with: "")
        let readings = [plain.replacingOccurrences(of: ",", with: ""), plain.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")]
        return readings.compactMap(Double.init).contains { abs($0 - result) <= max(abs(result), 1) * 1e-7 }
    }

    // MARK: Reading
    private static let lead = try! NSRegularExpression(pattern: "^(?:(?:hey|ok|please|can you|could you|tell me|dis-moi|peux-tu|stp)[ ,]+)*(?:what(?:'s| is| does)|how much is|calculate|compute|work out|calcule[rz]?|combien (?:font|fait|ça fait)|c'est combien|(?:ça )?fait combien|quel est le résultat de)\\s+", options: .caseInsensitive)
    private static let tail = try! NSRegularExpression(pattern: "(?:[ ,.;?!]*(?:(?:and )?(?:work it out|do it|show me|show it|fais-le|montre-le)?\\s*(?:in|on|with|using|dans|sur|avec) (?:the |my |la |ma )?(?:calculator|calculatrice|calculette)(?: app)?|please|equals?|make|s'il te pla[iî]t|stp|égale?|font|=))*[ .?!]*$", options: .caseInsensitive)
    private static let words: [String: String] = {
        var w: [String: String] = [:]
        for (i, n) in "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty".split(separator: " ").enumerated() { w[String(n)] = "\(i)" }
        for (i, n) in "zéro un deux trois quatre cinq six sept huit neuf dix onze douze treize quatorze quinze seize".split(separator: " ").enumerated() { w[String(n)] = "\(i)" }
        for (n, v) in ["vingt": 20, "thirty": 30, "trente": 30, "forty": 40, "quarante": 40, "fifty": 50, "cinquante": 50, "sixty": 60, "soixante": 60, "seventy": 70, "eighty": 80, "ninety": 90] { w[n] = "\(v)" }
        return w
    }()

    static func parse(_ raw: String, _ l: Language) -> Arithmetic? {
        guard raw.count < 160 else { return nil }
        let l = MathQuick.tongue(raw, l)
        var t = raw.precomposedStringWithCanonicalMapping.lowercased().trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\u{2019}", with: "'")
        func cut(_ r: NSRegularExpression) { t = r.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "") }
        cut(lead); cut(tail)
        for (a, b) in [("multiplied by", "×"), ("multiplié par", "×"), ("times", "×"), ("fois", "×"), ("divided by", "÷"), ("divisé par", "÷"), ("plus", "+"), ("minus", "−"), ("moins", "−"),
                       ("percent of", "%of"), ("per cent of", "%of"), ("% of", "%of"), ("pour cent de", "%of"), ("pourcent de", "%of"), ("% de", "%of")] {
            t = t.replacingOccurrences(of: "(?<![\\p{L}])" + NSRegularExpression.escapedPattern(for: a) + "(?![\\p{L}])", with: " \(b) ", options: .regularExpression)
        }
        t = t.replacingOccurrences(of: "(?<=\\d)\\s*[x*]\\s*(?=\\d)", with: " × ", options: .regularExpression)
        // A dash or slash without spaces may be a date or a phone number, so only one is accepted.
        let tight = t.filter { $0 == "-" || $0 == "/" }.count
        if tight > 1, t.range(of: "\\d[-/]\\d", options: .regularExpression) != nil { return nil }
        t = t.replacingOccurrences(of: "(?<=\\d)\\s*-\\s*(?=\\d)", with: " − ", options: .regularExpression).replacingOccurrences(of: "(?<=\\d)\\s*/\\s*(?=\\d)", with: " ÷ ", options: .regularExpression)
        t = t.replacingOccurrences(of: "[+×÷−]", with: " $0 ", options: .regularExpression)
        t = MathWords.spaced(t.replacingOccurrences(of: "[\u{00A0}\u{202F}]", with: " ", options: .regularExpression))      // 1 200
        guard !MathWords.unsure(t, l) else { return nil }
        var numbers: [String] = [], ops: [Op] = [], percent = false, wantNumber = true
        for w in t.split(whereSeparator: { $0.isWhitespace }).map(String.init) {
            if wantNumber { guard let n = number(w, l) else { return nil }; numbers.append(n); wantNumber = false; continue }
            if w == "%of" { guard numbers.count == 1, ops.isEmpty else { return nil }; percent = true; ops.append(.multiply) }
            else if let o = Op(rawValue: w), !percent { ops.append(o) } else { return nil }
            wantNumber = true
        }
        guard !wantNumber, !ops.isEmpty, ops.count <= 12, let r = evaluate(numbers, ops, percent), r.isFinite, abs(r) < 1e15, r == 0 || abs(r) > 1e-3 else { return nil }
        return Arithmetic(numbers: percent ? numbers.reversed() : numbers, ops: ops, percentLast: percent, result: r)
    }
    private static func number(_ w: String, _ l: Language) -> String? {
        if let n = words[w] { return n }
        var s = w
        if s.range(of: "^\\d{1,3}(,\\d{3})+(\\.\\d+)?$", options: .regularExpression) != nil, l == .en { s = s.replacingOccurrences(of: ",", with: "") }
        else { s = s.replacingOccurrences(of: ",", with: ".") }
        return s.range(of: "^\\d{1,12}(\\.\\d{1,8})?$", options: .regularExpression) != nil ? s : nil
    }
    private static func evaluate(_ n: [String], _ ops: [Op], _ percent: Bool) -> Double? {
        let v = n.compactMap(Double.init); guard v.count == ops.count + 1 else { return nil }
        if percent { return v[0] / 100 * v[1] }
        var sums = [v[0]]
        for (i, o) in ops.enumerated() {
            let x = v[i + 1]
            switch o {
            case .add: sums.append(x)
            case .subtract: sums.append(-x)
            case .multiply: sums[sums.count - 1] *= x
            case .divide: if x == 0 { return nil }; sums[sums.count - 1] /= x
            }
        }
        return sums.reduce(0, +)
    }
}
