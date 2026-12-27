import Foundation
import GlideKit

/// An answer that was worked out here: the line for the pill, and the page with the steps when there is something to explain.
struct MathAnswer { let text: String; var blocks: [String] = [] }

/// School mathematics without a model: exact, at once, or nil. Anything less than certain is nil and goes to the model.
enum MathQuick {
    static func answer(_ raw: String, _ language: Language) -> MathAnswer? {
        guard raw.utf8.count <= 300 else { return nil }
        let l = tongue(raw, language); var t = MathWords.clean(raw)
        // A date, a phone number or a score is no sum.
        guard t.range(of: "\\d\\s*[-/]\\s*\\d+\\s*[-/]\\s*\\d{2,}(?![\\d)]*\\s*[+*])", options: .regularExpression) == nil || t.contains("+") || t.contains("=") else { return nil }
        guard !MathWords.unsure(t, l) else { return nil }
        t = t.replacingOccurrences(of: polite, with: "", options: .regularExpression).replacingOccurrences(of: "(?:(?<![\\d)])!|[ ?.:])*(?:,? ?(?:please|s'il te pla[iî]t|stp))?(?:(?<![\\d)])!|[ ?.:=])*$", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "^(?:(?:the|le|la|les)\\s+|l'\\s*)", with: "", options: .regularExpression)
        guard !t.isEmpty else { return nil }
        return percent(t, l) ?? integers(t, l) ?? list(t, l) ?? shape(t, l) ?? calculus(t, l) ?? graph(t, l) ?? equations(t, l) ?? sum(t, l)
    }
    private static let polite = "^(?:(?:hey|ok|please|can you|could you|tell me|give me|dis-moi|donne-moi|peux-tu|tu peux|stp)[ ,]+)*(?:(?:what(?:'s| is| are)|how much is|calculate|compute|work out|find|evaluate|calcule[rz]?|combien (?:font|fait|ça fait|vaut|valent)|trouve[rz]?|donne|quel(?:le)?s? (?:est|sont)|c'est quoi|que vaut) )?"
    /// The words decide the language when they are clear about it.
    static func tongue(_ s: String, _ l: Language) -> Language {
        let t = " " + MathWords.clean(s) + " "
        if t.range(of: "[éèêàç]|[^\\p{L}](combien|résous|font|entre|dérive|calcule|racine|intégrale|fois|moins|moyenne|aire|quel|quelle|est|et|de|du|des|les|pgcd|ppcm|augmente|baisse)[^\\p{L}]", options: .regularExpression) != nil { return .fr }
        return t.range(of: "[^\\p{L}](the|is|of|and|solve|what|how|equals|squared|find|times|minus|derivative|integral|from|by)[^\\p{L}]", options: .regularExpression) != nil ? .en : l
    }
    private static func match(_ p: String, _ t: String) -> [String]? {
        guard let r = try? NSRegularExpression(pattern: "^(?:\(p))$"), let m = r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { return nil }
        return (1..<max(1, m.numberOfRanges)).map { Range(m.range(at: $0), in: t).map { String(t[$0]) } ?? "" }
    }
    private static let n = "(-?[\\d][\\d ,.]*)"
    private static func number(_ s: String, _ l: Language) -> Ratio? { let t = MathWords.numbers(s.trimmingCharacters(in: .whitespaces), l); return t.contains(" ") || t.contains(",") ? nil : t.hasPrefix("-") ? Ratio(String(t.dropFirst()))?.minus : Ratio(t) }

    // MARK: Writing numbers
    static func whole(_ s: String, _ l: Language) -> String {
        let neg = s.hasPrefix("-"), d = Array(neg ? String(s.dropFirst()) : s); var out = ""
        for (i, c) in d.enumerated() { if i > 0, (d.count - i) % 3 == 0, d.count > 4 || l == .en { out += l == .fr ? "\u{202F}" : "," }; out.append(c) }
        return (neg ? "−" : "") + out
    }
    static func decimal(_ v: Double, _ l: Language, _ places: Int = 4) -> String { (abs(v) < 0.5 * pow(10, -Double(places)) ? 0 : v).formatted(.number.precision(.fractionLength(0...places)).locale(Locale(identifier: l == .fr ? "fr_FR" : "en_US"))).replacingOccurrences(of: "-", with: "−") }
    /// Four places, or more when the number is small, so that it is never shown as nothing.
    private static func close(_ v: Double, _ l: Language) -> String { v == 0 || abs(v) >= 0.01 ? decimal(v, l) : decimal(v, l, min(15, 3 - Int(log10(abs(v)).rounded(.down)))) }
    /// 3.25 as a decimal that ends, else nil.
    static func ending(_ r: Ratio, _ l: Language) -> String? {
        // Digit by digit: a Double would round the end of a long number away.
        var ten = 1
        for p in 0...6 {
            if ten % r.d == 0 {
                let a = abs(r.n), rest = String(a % r.d * (ten / r.d)); guard p > 0 else { return whole("\(r.n)", l) }
                return (r.n < 0 ? "−" : "") + whole("\(a / r.d)", l) + (l == .fr ? "," : ".") + String(repeating: "0", count: p - rest.count) + rest
            }
            ten *= 10
        }
        return nil
    }
    static func show(_ r: Ratio, _ l: Language) -> String { r.isWhole ? whole("\(r.n)", l) : "\(r.n < 0 ? "−" : "")\(abs(r.n))/\(r.d)" }
    static func block(_ o: [String: Any]) -> String { PageProgress.json(o) }
    static func title(_ answer: String, _ ask: String) -> String { block(["t": "title", "text": answer, "sub": ask]) }
    static func work(_ items: [(String, String)], checked: String) -> String { block(["t": "working", "items": items.map { ["say": $0.0, "tex": $0.1] }, "checked": checked]) }

    // MARK: Sums
    private static func sum(_ t: String, _ l: Language) -> MathAnswer? {
        // "-5 squared" may be 25 or −25.
        guard t.range(of: "(?:^|\\()\\s*(?:-|−|minus |moins )\\s*[\\d.,]+\\s+(?:squared|cubed|au carré|au cube|to the power|puissance)", options: .regularExpression) == nil else { return nil }
        var u = t, unit = ""
        for (k, p) in [("deg", "(?<=\\d)\\s*(?:°|degrees?\\b|degrés?\\b)"), ("rad", "(?<=[\\d)i])\\s*(?:radians?\\b|rad\\b)")] where u.range(of: p, options: .regularExpression) != nil { guard unit.isEmpty else { return nil }; unit = k; u = u.replacingOccurrences(of: p, with: "", options: .regularExpression) }
        let s = MathWords.signs(u, l).replacingOccurrences(of: "(?<=\\d)\\s*x\\s*(?=\\d)", with: " * ", options: .regularExpression)
        guard let f = Formula.read(s), f.unknowns.isEmpty, s.range(of: "[=<>]", options: .regularExpression) == nil else { return nil }
        if case .num = f { return nil }; if case .name = f { return nil }; if case .neg(.num) = f { return nil }; if case .call("pct", _) = f { return nil }
        if f.has(["sin", "cos", "tan", "asin", "acos", "atan"]) { return angle(f, unit, l) }
        guard unit.isEmpty else { return nil }
        // "9/11" alone may be a date, "24/7" too.
        if case .op("/", .num, .num) = f, t.range(of: "\\d/\\d", options: .regularExpression) != nil { return nil }
        let left = say(f, l)
        if let r = f.exact {
            if let e = ending(r, l), r.isWhole || !t.contains("/") { return MathAnswer(text: "\(left) = \(e)") }
            let mixed = abs(r.n) > r.d ? " = \(r.n < 0 ? "−" : "")\(abs(r.n) / r.d) \(abs(r.n) % r.d)/\(r.d)" : ""
            return MathAnswer(text: "\(left) = \(show(r, l))\(mixed) " + (ending(r, l).map { "= " + $0 } ?? "≈ " + close(r.value, l)))
        }
        // Too long for a plain number, but still exact.
        if case .op("^", .num(let a), .num(let b)) = f, a.isWhole, b.isWhole, a.n > 1, b.n > 1, b.n < 1200, let d = Numbers.product(Array(repeating: a.n, count: b.n)) { return MathAnswer(text: "\(left) = \(whole(d, l))") }
        if case .call("fact", let a) = f, case .num(let k) = a[0], k.isWhole, k.n > 1, k.n < 200, let d = Numbers.product(Array(1...k.n)) { return MathAnswer(text: "\(left) = \(whole(d, l))") }
        let v = f.value(); guard v.isFinite, abs(v) < 1e12, abs(v) > 1e-4 else { return nil }
        // √50 = 5√2
        if case .call("sqrt", let a) = f, let r = a[0].exact, r.isWhole, r.n > 1 { let (k, m) = pull(r.n); if k > 1 { return MathAnswer(text: "\(left) = \(k)√\(m) ≈ \(decimal(v, l))") } }
        return MathAnswer(text: "\(left) ≈ \(close(v, l))")
    }
    /// Nobody means 30 radians by "sin 30". From 15 on, a whole number without pi is degrees, and the answer says so, with the other reading beside it.
    private static func angle(_ f: Formula, _ unit: String, _ l: Language) -> MathAnswer? {
        let fr = l == .fr, left = say(f, l), radians = f.value()
        func shown(_ v: Double) -> String { let v = abs(v) < 1e-12 ? 0 : v; return (abs(v * 10_000 - (v * 10_000).rounded()) < 1e-8 ? "= " : "≈ ") + decimal(v, l) }
        func fine(_ v: Double) -> Bool { v.isFinite && abs(v) < 1e9 && (abs(v) > 1e-3 || abs(v) < 1e-12) }
        if f.has(["asin", "acos", "atan"]) {
            guard unit.isEmpty, f.angles.isEmpty, fine(radians) else { return nil }
            if case .call = f { return MathAnswer(text: "\(left) \(shown(radians * 180 / .pi))° (\(fr ? "en radians" : "in radians") \(shown(radians)))") }
            return nil
        }
        let all = f.angles.filter { $0.exact?.n != 0 }, big = all.filter { a in !a.has(["pi"]) && a.exact.map { $0.isWhole && abs($0.n) >= 15 } == true }
        if unit == "deg" || unit.isEmpty && !big.isEmpty {
            guard unit == "deg" || big.count == all.count, !all.contains(where: { $0.exact == nil }) else { return nil }
            let d = f.inDegrees, v = d.value(); guard fine(v) else { return nil }
            return MathAnswer(text: "\(say(d, l)) \(shown(v))" + (unit == "deg" || !fine(radians) ? "" : fr ? " (en degrés ; en radians, \(left) \(shown(radians)))" : " (in degrees; in radians, \(left) \(shown(radians)))"))
        }
        guard fine(radians) else { return nil }
        return MathAnswer(text: "\(left) \(shown(radians))" + (all.allSatisfy { $0.has(["pi"]) } ? "" : fr ? " (angle en radians)" : " (angle in radians)"))
    }
    /// The largest square is taken out of the root: 50 → 5, 2.
    static func pull(_ n: Int) -> (Int, Int) { var k = 1, m = n, i = 2; while i * i <= m, i < 100_000 { while m % (i * i) == 0 { m /= i * i; k *= i }; i += 1 }; return (k, m) }
    /// The formula in one line, so that the person sees how it was understood.
    static func say(_ f: Formula, _ l: Language) -> String { put(f, l).0 }
    private static func put(_ f: Formula, _ l: Language) -> (String, Int) {
        func w(_ f: Formula, _ least: Int) -> String { let (s, p) = put(f, l); return p < least ? "(\(s))" : s }
        switch f {
        case .num(let r): return (r.isWhole ? whole("\(r.n)", l) : ending(r, l) ?? show(r, l), 4)
        case .name(let n): return (["pi": "π", "inf": "∞"][n] ?? n, 4)
        case .neg(let a): return ("−" + w(a, 2), 1)
        case .op("^", let a, let b): if case .num(let p) = b, p.isWhole, p.n > 1, p.n < 10 { return (w(a, 4) + ["", "", "²", "³", "⁴", "⁵", "⁶", "⁷", "⁸", "⁹"][p.n], 3) }; return (w(a, 4) + "^" + w(b, 4), 3)
        case .op("*", let a, let b): let r = w(b, 2), tight = b.unknowns.isEmpty == false && r.first?.isNumber != true; return (w(a, 2) + (tight ? "" : " × ") + r, 2)
        case .op("/", let a, let b): return (w(a, 2) + "/" + w(b, 3), 2)
        case .op(let o, let a, let b): return ("\(w(a, 1)) \([Character("-"): "−", "l": "≤", "g": "≥", "n": "≠"][o] ?? String(o)) \(w(b, 2))", 1)
        case .call("sqrt", let a): return ("√" + w(a[0], 4), 4)
        case .call("cbrt", let a): return ("∛" + w(a[0], 4), 4)
        case .call("fact", let a): return (w(a[0], 4) + "!", 4)
        case .call("pct", let a): return (w(a[0], 4) + (l == .fr ? "\u{202F}%" : "%"), 4)
        case .call("up", let a): return ("\(w(a[0], 1)) + \(w(a[1], 4))" + (l == .fr ? "\u{202F}%" : "%"), 1)
        case .call("down", let a): return ("\(w(a[0], 1)) − \(w(a[1], 4))" + (l == .fr ? "\u{202F}%" : "%"), 1)
        case .call(let n, let a) where ["sind", "cosd", "tand"].contains(n): return ("\(n.dropLast())(\(a[0].exact.map { show2($0, l) } ?? say(a[0], l))°)", 4)
        case .call(let n, let a): return ("\(n)(\(a.map { say($0, l) }.joined(separator: ", ")))", 4)
        }
    }

    // MARK: Percent
    private static func percent(_ t: String, _ l: Language) -> MathAnswer? {
        let fr = l == .fr, pc = "\\s*(?:%|percent|per cent|pour ?cent)", sign = fr ? "\u{202F}%" : "%"
        func out(_ r: Ratio?, _ make: (String) -> String) -> MathAnswer? { r.flatMap { r in ending(r, l) ?? "≈ " + decimal(r.value, l, 2) }.map { MathAnswer(text: make($0).replacingOccurrences(of: "= ≈", with: "≈")) } }
        let d = MathWords.digits(t)
        if let m = match("(increase|raise|augmente[rz]?|decrease|reduce|lower|diminue[rz]?|baisse[rz]?|réduis|réduire) \(n) (?:by|de) \(n)\(pc)", d), let a = number(m[1], l), let p = number(m[2], l), let q = Ratio(100) as Ratio? {
            let up = ["increase", "raise"].contains(m[0]) || m[0].hasPrefix("augmente"), k = Ratio(1).plus((up ? p : p.minus).over(q)!)
            return out(k.flatMap(a.times)) { "\(show2(a, l)) \(up ? "+" : "−") \(show2(p, l))\(sign) = \($0)" }
        }
        for (p, first) in [("\(n) is what percent(?:age)? of \(n)", true), ("what percent(?:age)? of \(n) is \(n)", false), ("\(n) (?:est|représente|c'est) quel pourcentage de \(n)", true), ("quel pourcentage de \(n) (?:représente|est|représentent) \(n)", false)] {
            if let m = match(p, d), let x = number(m[0], l), let y = number(m[1], l) { let a = first ? x : y, b = first ? y : x; return out(a.over(b).flatMap { $0.times(Ratio(100)) }) { "\(show2(a, l)) / \(show2(b, l)) = \($0)\(sign)" } }
        }
        if let m = match("(?:percent(?:age)? (?:change|increase|decrease)|pourcentage (?:d'évolution|de variation)|variation en pourcentage|taux d'évolution) (?:from|de) \(n) (?:to|à) \(n)", d), let a = number(m[0], l), let b = number(m[1], l), a.n > 0 {
            return out(b.plus(a.minus).flatMap { $0.over(a) }.flatMap { $0.times(Ratio(100)) }) { "\(show2(a, l)) → \(show2(b, l)) = \(b.value > a.value ? "+" : "")\($0)\(sign)" }
        }
        return nil
    }
    private static func show2(_ r: Ratio, _ l: Language) -> String { ending(r, l) ?? show(r, l) }

    // MARK: Whole numbers
    private static func integers(_ t: String, _ l: Language) -> MathAnswer? {
        let fr = l == .fr, w = MathWords.digits(t), d = MathWords.numbers(w, l)
        func many(_ s: String) -> [Int]? { guard let p = MathWords.list(s, l)?.map({ Int($0) }) else { return nil }; return p.count > 1 && p.allSatisfy { ($0 ?? 0) > 0 && $0! < 1_000_000_000 } ? p.map { $0! } : nil }
        func power(_ n: Int) -> String { Numbers.factors(n).map { $0.1 == 1 ? "\($0.0)" : "\($0.0)" + String(String($0.1).map { Array("⁰¹²³⁴⁵⁶⁷⁸⁹")[Int(String($0))!] }) }.joined(separator: " × ") }
        if let m = match("(?:greatest common (?:divisor|factor)|highest common factor|gcd|gcf|hcf|pgcd|plus grand (?:commun diviseur|diviseur commun)) (?:of|de|entre)? ?([\\d ,;a-z]+)", w), let v = many(m[0]) {
            let g = v.reduce(0, Ratio.gcd); return MathAnswer(text: fr ? "PGCD(\(v.map(String.init).joined(separator: " ; "))) = \(whole("\(g)", l))" : "GCD(\(v.map(String.init).joined(separator: ", "))) = \(whole("\(g)", l))")
        }
        if let m = match("(?:least common multiple|lowest common multiple|lcm|ppcm|plus petit (?:commun multiple|multiple commun)) (?:of|de|entre)? ?([\\d ,;a-z]+)", w), let v = many(m[0]) {
            var r = 1; for x in v { let q = (r / Ratio.gcd(r, x)).multipliedReportingOverflow(by: x); if q.overflow { return nil }; r = q.partialValue }
            return MathAnswer(text: fr ? "PPCM(\(v.map(String.init).joined(separator: " ; "))) = \(whole("\(r)", l))" : "LCM(\(v.map(String.init).joined(separator: ", "))) = \(whole("\(r)", l))")
        }
        if let m = match("(?:factor(?:ise|ize)?|prime factor(?:s|i[sz]ation)?(?: of)?|décompose[rz]?|décomposition(?: en facteurs premiers)?(?: de)?|factorise[rz]?) (\\d+)(?: (?:into|in|as|en) (?:primes?|prime factors|a product of primes|(?:produit de )?facteurs premiers|nombres premiers))?", d) ?? match("facteurs premiers (?:de|du nombre) (\\d+)", d), let v = Int(m[0]), v > 1, v < 1_000_000_000_000 {
            return MathAnswer(text: Numbers.isPrime(v) ? (fr ? "\(whole(m[0], l)) est un nombre premier" : "\(whole(m[0], l)) is a prime number") : "\(whole(m[0], l)) = \(power(v))")
        }
        if let m = match("is (\\d+) (?:a )?prime(?: number)?", d) ?? match("(?:est-ce que )?(\\d+) est(?:-il|-ce| il)? (?:un nombre )?premier", d), let v = Int(m[0]), v < 1_000_000_000_000 {
            if Numbers.isPrime(v) { return MathAnswer(text: fr ? "Oui, \(whole(m[0], l)) est premier" : "Yes, \(whole(m[0], l)) is prime") }
            return MathAnswer(text: (fr ? "Non, " : "No, ") + "\(whole(m[0], l))" + (v < 2 ? (fr ? " n'est pas premier" : " is not prime") : " = \(power(v))"))
        }
        if let m = match("how many (?:positive )?divisors (?:does|has) (\\d+)(?: have| got)?", d) ?? match("combien de diviseurs (?:positifs )?(?:a|possède) (?:le nombre )?(\\d+)", d) ?? match("combien (\\d+) a(?:-t-il)? de diviseurs", d), let v = Int(m[0]), v > 0, v < 1_000_000_000_000 {
            let k = Numbers.factors(v).reduce(1) { $0 * ($1.1 + 1) }; return MathAnswer(text: (fr ? "\(whole(m[0], l)) a \(k) diviseurs" : "\(whole(m[0], l)) has \(k) positive divisors") + (v > 1 ? " (\(whole(m[0], l)) = \(power(v)))" : ""))
        }
        return nil
    }

    // MARK: Lists
    private static func list(_ t: String, _ l: Language) -> MathAnswer? {
        let fr = l == .fr, word = "(?:arithmetic )?(?:mean|average|median|standard deviation|moyenne|médiane|écart[- ]type)"
        guard let m = match("((?:\(word))(?:(?:,? (?:and|et) |, )(?:the |la |le |l')?\(word))*) (?:of|de|des nombres|of the numbers) (?:these numbers:? |the numbers |cette série:? |la série )?([-\\d.,; andet]+)", t) else { return nil }
        guard let read = MathWords.list(m[1], l) else { return nil }
        let v = read.map { Double($0) }; guard v.count > 1, v.count <= 200, !v.contains(where: { $0 == nil }) else { return nil }
        let x = v.map { $0! }.sorted(), c = Double(x.count), mean = x.reduce(0, +) / c, mid = x.count % 2 == 1 ? x[x.count / 2] : (x[x.count / 2 - 1] + x[x.count / 2]) / 2, square = x.reduce(0) { $0 + ($1 - mean) * ($1 - mean) }
        var out: [String] = []
        func eq(_ v: Double) -> String { let s = decimal(v, l); return (abs((v * 10_000).rounded() / 10_000 - v) < 1e-12 ? "= " : "≈ ") + s }
        if m[0].range(of: "mean|average|moyenne", options: .regularExpression) != nil { out.append((fr ? "Moyenne " : "Mean ") + eq(mean)) }
        if m[0].range(of: "median|médiane", options: .regularExpression) != nil { out.append((fr ? "médiane " : "median ") + eq(mid)) }
        if m[0].range(of: "deviation|écart", options: .regularExpression) != nil { out.append((fr ? "écart type " : "standard deviation ") + eq((square / c).squareRoot()) + (fr ? " (\(eq((square / (c - 1)).squareRoot())) pour un échantillon)" : " (\(eq((square / (c - 1)).squareRoot())) as a sample)")) }
        let s2 = out.joined(separator: ", "); return MathAnswer(text: s2.prefix(1).uppercased() + s2.dropFirst())
    }

    // MARK: Shapes
    private static func shape(_ t: String, _ l: Language) -> MathAnswer? {
        let fr = l == .fr, d = MathWords.digits(t), unit = "(?: ?(mm|cm|dm|m|km|in|ft|metres|meters|mètres|centimètres|centimeters|inches|feet))?"
        func u(_ s: String, _ p: Int) -> String { let k = ["metres": "m", "meters": "m", "mètres": "m", "centimètres": "cm", "centimeters": "cm", "inches": "in", "feet": "ft"][s] ?? s; return k.isEmpty ? "" : " " + k + ["", "", "²", "³"][p] }
        if let m = match("(area|circumference|perimeter|aire|surface|circonférence|périmètre) (?:of|d'|de) ?(?:a |un |the |le )?(?:circle|cercle|disque|disc|disk) (?:with |of |de |avec un )?(?:a )?(radius|diameter|rayon|diamètre) (?:of |de )?\(n)\(unit)", d), let x = number(m[2], l), x.n > 0, let r = m[1].hasPrefix("diam") ? x.over(Ratio(2)) : x {
            let area = ["area", "aire", "surface"].contains(m[0]); guard let k = area ? r.times(r) : r.times(Ratio(2)) else { return nil }
            let c = k == Ratio(1) ? "π" : "\(show2(k, l))π"
            return MathAnswer(text: (area ? (fr ? "Aire" : "Area") + " = π × \(show2(r, l))²" : (fr ? "Périmètre" : "Circumference") + " = 2π × \(show2(r, l))") + " = \(c) ≈ \(decimal(k.value * .pi, l, 2))" + u(m[3], area ? 2 : 1))
        }
        if let m = match("volume (?:of|d'|de) ?(?:a |une? |the |la )?(?:sphere|sphère|ball|boule) (?:with |of |de |avec un )?(?:a )?(radius|diameter|rayon|diamètre) (?:of |de )?\(n)\(unit)", d), let x = number(m[1], l), x.n > 0, let r = m[0].hasPrefix("diam") ? x.over(Ratio(2)) : x, let k = r.to(3)?.times(Ratio(4, 3)!) {
            return MathAnswer(text: "V = 4/3 × π × \(show2(r, l))³ = \(k == Ratio(1) ? "" : ending(k, l) ?? "(\(show(k, l)))")π ≈ \(decimal(k.value * .pi, l, 2))" + u(m[2], 3))
        }
        if let m = match("(?:area|aire) (?:of|d'|de) ?(?:a |un |the |du )?triangle (?:with |de |avec )?(?:sides|côtés|des côtés)(?: of| de| lengths?)? \(n)\(unit),? \(n)\(unit),? (?:and |et (?:de )?)?\(n)\(unit)", d.replacingOccurrences(of: ",", with: " ").replacingOccurrences(of: "  ", with: " ")) ?? match("(?:area|aire) (?:of|d'|de) ?(?:a |un )?triangle (?:with |de |avec )?(?:sides|côtés) (\\d+)()[, ]+(\\d+)()[, ]*(?:and|et) (\\d+)\(unit)", d),
           let a = Double(m[0].trimmingCharacters(in: .whitespaces)), let b = Double(m[2].trimmingCharacters(in: .whitespaces)), let c = Double(m[4].trimmingCharacters(in: .whitespaces)) {
            guard a + b > c, a + c > b, b + c > a else { return MathAnswer(text: fr ? "Un tel triangle n'existe pas : un côté est trop long" : "There is no such triangle: one side is too long") }
            let s = (a + b + c) / 2, v = (s * (s - a) * (s - b) * (s - c)).squareRoot(), exact = abs(v - v.rounded()) < 1e-9
            return MathAnswer(text: (fr ? "Aire (formule de Héron) " : "Area (Heron's formula) ") + (exact ? "= " : "≈ ") + decimal(v, l, 3) + u(m[5], 2))
        }
        return nil
    }

    // MARK: Equations
    private static let solve = "^(?:solve|résous|résoudre|résolvez)?\\s*(?:for [a-z]\\s*:?\\s*)?(?:the |this |cette |ce |le |l')?\\s*(?:system|système|equations?|équations?)?(?: of equations| d'équations)?\\s*:?\\s*(?:[a-z] (?:if|when|such that|si|tel que|quand) )?"
    private static func equations(_ t: String, _ l: Language) -> MathAnswer? {
        let s = t.replacingOccurrences(of: solve, with: "", options: .regularExpression).replacingOccurrences(of: " for [a-z]$", with: "", options: .regularExpression)
        let parts = MathWords.signs(s, l).replacingOccurrences(of: "\\s+(?:and|et)\\s+|\\s*;\\s*|,\\s+|\\n", with: "\u{1}", options: .regularExpression).split(separator: "\u{1}").map(String.init)
        guard (1...4).contains(parts.count) else { return nil }
        var all: [(Formula, Formula)] = []
        for p in parts { guard case .op("=", let a, let b)? = Formula.read(p) else { return nil }; if case .op("=", _, _) = a { return nil }; all.append((a, b)) }
        let x = all.reduce(into: Set<String>()) { $0.formUnion($1.0.unknowns); $0.formUnion($1.1.unknowns) }.sorted()
        guard x.count == all.count else { return nil }
        return x.count == 1 ? one(all[0].0, all[0].1, x[0], l) : system(all, x, l)
    }
    /// The exact real roots of a polynomial, each as (text, formula, value, how it was found), or nil when they cannot all be written exactly here.
    struct Root { let text: String, tex: String, value: Double, exact: Ratio? }
    private static func one(_ a: Formula, _ b: Formula, _ x: String, _ l: Language) -> MathAnswer? {
        let fr = l == .fr
        guard let p = Formula.op("-", a, b).polynomial(x), let c = cleared(p) else { return nil }
        let ask = "\(say(a, l)) = \(say(b, l))", start = "\(a.tex) = \(b.tex)", or = fr ? " ou " : " or "
        var steps: [(String, String)] = [(fr ? "On part de l'équation" : "Start with the equation", start)]
        if c.count == 1 {
            let every = c[0] == 0; let s = every ? (fr ? "Vrai pour tout \(x)" : "True for every \(x)") : (fr ? "Aucune solution" : "No solution")
            return MathAnswer(text: s, blocks: [title(s, ask), work(steps + [(fr ? "Tout passer à gauche : \(x) disparaît" : "Bring everything to the left: \(x) disappears", "\(c[0]) = 0")], checked: "")])
        }
        let same = "\(tex(c, x)) = 0"; if case .num(let z) = b, z.n == 0, p.map({ $0.n }) == c, p.allSatisfy(\.isWhole) {} else if c.count > 2 { steps.append((fr ? "Tout passer à gauche" : "Bring everything to the left", same)) }
        guard let roots = solve(c, x, l, &steps) else { return nil }
        let answer = roots.isEmpty ? (fr ? "Aucune solution réelle" : "No real solution") : roots.map { r in "\(x) = \(r.text)" + (r.exact?.isWhole == true ? "" : r.exact.flatMap { ending($0, l) }.map { " = " + $0 } ?? " ≈ " + decimal(r.value, l)) }.joined(separator: or)
        // Put back into the equation as it was asked, not into the tidied one.
        var said: [String] = []
        for r in roots {
            let u = a.value([x: r.value]), v = b.value([x: r.value]); guard abs(u - v) <= 1e-7 * max(1, abs(u), abs(v)) else { return nil }
            said.append(fr ? "\(x) = \(decimal(r.value, l)) donne \(decimal(u, l)) des deux côtés" : "\(x) = \(decimal(r.value, l)) gives \(decimal(u, l)) on both sides")
        }
        var blocks = [title(answer, ask), work(steps, checked: said.isEmpty ? "" : (fr ? "Vérifié : " : "Checked: ") + said.joined(separator: fr ? " ; " : "; ") + ".")]
        if c.count > 2, let g = MathPlot.curves([(fr ? "côté gauche moins côté droit" : "left side minus right side", .op("-", a, b))], x, around: roots.map(\.value) + (c.count == 3 ? [-Double(c[1]) / Double(2 * c[2])] : []), marks: roots.map { ($0.value, 0, "\(x) = \(decimal($0.value, l, 2))") }, title: roots.isEmpty ? (fr ? "La courbe ne touche jamais zéro" : "The curve never touches zero") : (fr ? "La courbe coupe zéro aux solutions" : "The curve crosses zero at the solutions")) { blocks.append(g) }
        return MathAnswer(text: answer, blocks: blocks)
    }
    /// Whole coefficients without a common factor, the leading one positive.
    private static func cleared(_ p: [Ratio]) -> [Int]? {
        var m = 1; for r in p { let q = (m / Ratio.gcd(m, r.d)).multipliedReportingOverflow(by: r.d); if q.overflow { return nil }; m = q.partialValue }
        var c: [Int] = []; for r in p { let q = r.n.multipliedReportingOverflow(by: m / r.d); if q.overflow || abs(q.partialValue) > 1_000_000_000 { return nil }; c.append(q.partialValue) }
        let g = max(1, c.reduce(0, Ratio.gcd)), s = c.last! < 0 ? -1 : 1; return c.map { s * $0 / g }
    }
    static func tex(_ c: [Int], _ x: String) -> String {
        var out = ""
        for (i, k) in c.enumerated().reversed() where k != 0 { out += out.isEmpty ? (k < 0 ? "-" : "") : k < 0 ? " - " : " + "; out += (abs(k) == 1 && i > 0 ? "" : "\(abs(k))") + (i == 0 ? "" : i == 1 ? x : "\(x)^{\(i)}") }
        return out.isEmpty ? "0" : out
    }
    private static func solve(_ c: [Int], _ x: String, _ l: Language, _ steps: inout [(String, String)]) -> [Root]? {
        let fr = l == .fr
        func plain(_ r: Ratio) -> Root { Root(text: show(r, l), tex: r.tex, value: r.value, exact: r) }
        switch c.count {
        case 2:
            let r = Ratio(-c[0], c[1])!
            if c[0] != 0, c[1] != 1 { steps.append((fr ? "Isoler \(x)" : "Get \(x) on its own", "\(tex([0, c[1]], x)) = \(-c[0])")) }
            steps.append((c[1] == 1 ? (fr ? "Il reste" : "What is left") : fr ? "Diviser par \(c[1])" : "Divide by \(c[1])", "\(x) = \(r.tex)")); return [plain(r)]
        case 3:
            let (a, b, k) = (c[2], c[1], c[0]); let D = b * b - 4 * a * k
            if D >= 0, let q = Ratio.root(D) {
                let r = [Ratio(-b - q, 2 * a)!, Ratio(-b + q, 2 * a)!].sorted { $0.value > $1.value }, u = r[0] == r[1] ? [r[0]] : r
                func f(_ r: Ratio) -> String { r.n == 0 ? x : r.isWhole ? "(\(x) \(r.n > 0 ? "-" : "+") \(abs(r.n)))" : "(\(r.d)\(x) \(r.n > 0 ? "-" : "+") \(abs(r.n)))" }
                let lead = a / (r[0].d * r[1].d)
                steps.append((fr ? "Factoriser" : "Factor", (lead == 1 ? "" : "\(lead)") + (u.count == 1 ? f(u[0]) + "^{2}" : f(r[0]) + f(r[1])) + " = 0"))
                steps.append((fr ? "Un produit est nul quand un facteur est nul" : "A product is zero when one factor is zero", u.map { "\(x) = \($0.tex)" }.joined(separator: fr ? "\\quad\\text{ou}\\quad " : "\\quad\\text{or}\\quad ")))
                return u.map(plain)
            }
            steps.append((fr ? "Calculer le discriminant" : "Work out the discriminant", "\\Delta = b^{2} - 4ac = \(b < 0 ? "(\(b))" : "\(b)")^{2} - 4 \\times \(a) \\times \(k < 0 ? "(\(k))" : "\(k)") = \(D)"))
            if D < 0 { steps.append((fr ? "Il est négatif : aucun nombre réel ne convient" : "It is negative, so no real number fits", "\\Delta < 0")); return [] }
            let (m, s) = pull(D), g = Ratio.gcd(Ratio.gcd(b, m), 2 * a), (B, M, A) = (-b / g, m / g, 2 * a / g), root = (M == 1 ? "" : "\(M)") + "√\(s)", rt = (M == 1 ? "" : "\(M)") + "\\sqrt{\(s)}"
            steps.append((fr ? "Appliquer la formule" : "Use the quadratic formula", "\(x) = \\frac{-b \\pm \\sqrt{\\Delta}}{2a} = \\frac{\(-b) \\pm \\sqrt{\(D)}}{\(2 * a)}"))
            func text(_ sign: String) -> String { let top = B == 0 ? (sign == "−" ? "−" : "") + root : "\(B < 0 ? "−" : "")\(abs(B)) \(sign) \(root)"; return A == 1 ? top : B == 0 ? "\(top)/\(A)" : "(\(top))/\(A)" }
            func t2(_ sign: String) -> String { let top = B == 0 ? (sign == "-" ? "-" : "") + rt : "\(B) \(sign) \(rt)"; return A == 1 ? top : "\\frac{\(top)}{\(A)}" }
            let v = [(Double(B) + Double(M) * Double(s).squareRoot()) / Double(A), (Double(B) - Double(M) * Double(s).squareRoot()) / Double(A)]
            steps.append((fr ? "Simplifier" : "Simplify", "\(x) = \(t2("+")) \\approx \(String(format: "%.4f", v[0]))\\quad\\text{\(fr ? "ou" : "or")}\\quad \(x) = \(t2("-")) \\approx \(String(format: "%.4f", v[1]))"))
            return [Root(text: text("+"), tex: t2("+"), value: v[0], exact: nil), Root(text: text("−"), tex: t2("-"), value: v[1], exact: nil)]
        default:
            // A whole or simple root is looked for and divided out, until at most a square is left.
            guard abs(c[0]) < 1_000_000, abs(c.last!) < 10_000 else { return nil }
            func at(_ r: Ratio) -> Bool { var v = Ratio(0); for k in c.reversed() { guard let q = v.times(r)?.plus(Ratio(k)) else { return false }; v = q }; return v.n == 0 }
            func div(_ n: Int) -> [Int] { (1...max(1, abs(n))).filter { n % $0 == 0 } }
            let try0: [Ratio] = c[0] == 0 ? [Ratio(0)] : Array(div(c[0]).flatMap { p in div(c.last!).flatMap { q in [Ratio(p, q)!, Ratio(-p, q)!] } }.prefix(4000))
            guard let r = try0.sorted(by: { ($0.d, abs($0.n)) < ($1.d, abs($1.n)) }).first(where: at) else { return nil }
            var q: [Ratio] = [], carry = Ratio(0); for k in c.reversed() { guard let v = carry.times(r)?.plus(Ratio(k)) else { return nil }; q.append(v); carry = v }
            q.removeLast(); guard let rest = cleared(q.reversed()) else { return nil }
            steps.append((fr ? "On trouve une racine en essayant : \(show(r, l))" : "Trying simple numbers gives one root: \(show(r, l))", "\(x) = \(r.tex)"))
            steps.append((fr ? "Diviser par ce facteur. Il reste" : "Divide that factor out. What is left", "\(tex(rest, x)) = 0"))
            guard let more = solve(rest, x, l, &steps) else { return nil }
            return ([plain(r)] + more.filter { $0.exact != r }).sorted { $0.value > $1.value }
        }
    }
    private static func system(_ all: [(Formula, Formula)], _ x: [String], _ l: Language) -> MathAnswer? {
        let fr = l == .fr, n = x.count; var m: [[Ratio]] = []
        for (a, b) in all { guard let r = Formula.op("-", a, b).linear else { return nil }; m.append(x.map { r[$0] ?? Ratio(0) } + [(r[""] ?? Ratio(0)).minus]) }
        func row(_ r: [Ratio]) -> String { var s = ""; for (k, v) in zip(r, x) where k.n != 0 { s += s.isEmpty ? (k.n < 0 ? "-" : "") : k.n < 0 ? " - " : " + "; let a = k.n < 0 ? k.minus : k; s += (a == Ratio(1) ? "" : a.tex) + v }; return (s.isEmpty ? "0" : s) + " = " + r.last!.tex }
        func cases(_ r: [[Ratio]]) -> String { "\\begin{cases}" + r.map(row).joined(separator: " \\\\ ") + "\\end{cases}" }
        let ask = all.map { "\(say($0.0, l)) = \(say($0.1, l))" }.joined(separator: ", "); var steps: [(String, String)] = [(fr ? "On part du système" : "Start with the system", cases(m))]
        for k in 0..<n {
            guard let p = (k..<n).first(where: { m[$0][k].n != 0 }) else { return nil }      // none or endlessly many solutions: the model explains which
            m.swapAt(k, p)
            for i in (k + 1)..<max(n, k + 1) where m[i][k].n != 0 { guard let f = m[i][k].over(m[k][k]) else { return nil }; for j in 0...n { guard let v = f.times(m[k][j])?.minus, let w = m[i][j].plus(v) else { return nil }; m[i][j] = w } }
            if k < n - 1 { steps.append((fr ? "Éliminer \(x[k]) des équations suivantes" : "Remove \(x[k]) from the equations below", cases(m))) }
        }
        var v = Array(repeating: Ratio(0), count: n)
        for k in stride(from: n - 1, through: 0, by: -1) {
            var s = m[k][n]; for j in (k + 1)..<max(n, k + 1) { guard let q = m[k][j].times(v[j])?.minus, let w = s.plus(q) else { return nil }; s = w }
            guard let r = s.over(m[k][k]) else { return nil }; v[k] = r
            steps.append((k == n - 1 ? (fr ? "La dernière équation donne \(x[k])" : "The last equation gives \(x[k])") : fr ? "Remonter pour trouver \(x[k])" : "Go back up to find \(x[k])", "\(x[k]) = \(r.tex)"))
        }
        let at = Dictionary(uniqueKeysWithValues: zip(x, v.map(\.value)))
        for (a, b) in all { let p = a.value(at), q = b.value(at); guard abs(p - q) <= 1e-7 * max(1, abs(p), abs(q)) else { return nil } }
        let answer = zip(x, v).map { "\($0) = \(show($1, l))" }.joined(separator: ", ")
        var blocks = [title(answer, ask), work(steps, checked: fr ? "Vérifié : ces valeurs vont dans chacune des \(n) équations." : "Checked: these values fit all \(n) equations.")]
        if n == 2 {
            // Both lines, and the point where they meet.
            let lines = all.enumerated().compactMap { i, e -> (String, Formula)? in guard let r = Formula.op("-", e.0, e.1).linear, let b = r[x[1]], b.n != 0, let s = (r[x[0]] ?? Ratio(0)).over(b)?.minus, let c = (r[""] ?? Ratio(0)).over(b)?.minus else { return nil }; return (say(e.0, l) + " = " + say(e.1, l), .op("+", .op("*", .num(s), .name(x[0])), .num(c))) }
            if lines.count == 2, let g = MathPlot.curves(lines, x[0], around: [v[0].value], marks: [(v[0].value, v[1].value, "(\(decimal(v[0].value, l, 2))\(fr ? " ; " : ", ")\(decimal(v[1].value, l, 2)))")], title: fr ? "Les deux droites se coupent à la solution" : "The two lines meet at the solution") { blocks.append(g) }
        }
        return MathAnswer(text: answer, blocks: blocks)
    }

    // MARK: Calculus and graphs
    private static func poly(_ s: String, _ l: Language) -> (Formula, String, [Ratio])? {
        let t = s.replacingOccurrences(of: "^(?:the function |la fonction )?(?:[fgy](?: ?\\(x\\))? ?= ?)?", with: "", options: .regularExpression)
        guard let f = Formula.read(MathWords.signs(t, l)), f.unknowns.count == 1, let x = f.unknowns.first, let p = f.polynomial(x), p.count > 1 else { return nil }; return (f, x, p)
    }
    private static func write(_ p: [Ratio], _ x: String, _ l: Language) -> (String, String) {
        var s = "", t = ""
        for (i, k) in p.enumerated().reversed() where k.n != 0 {
            let a = k.n < 0 ? k.minus : k, sup = i < 2 ? "" : String(String(i).map { Array("⁰¹²³⁴⁵⁶⁷⁸⁹")[Int(String($0))!] })
            s += s.isEmpty ? (k.n < 0 ? "−" : "") : k.n < 0 ? " − " : " + "; t += t.isEmpty ? (k.n < 0 ? "-" : "") : k.n < 0 ? " - " : " + "
            s += a == Ratio(1) && i > 0 ? "" : a.isWhole ? "\(a.n)" : i > 0 && a.n == 1 ? "" : i > 0 ? "\(a.n)" : "\(a.n)/\(a.d)"; t += a == Ratio(1) && i > 0 ? "" : a.tex
            s += i == 0 ? "" : x + sup + (a.isWhole ? "" : "/\(a.d)"); t += i == 0 ? "" : i == 1 ? x : "\(x)^{\(i)}"
        }
        return s.isEmpty ? ("0", "0") : (s, t)
    }
    private static func calculus(_ t: String, _ l: Language) -> MathAnswer? {
        let fr = l == .fr
        if let m = match("(?:derivative of|differentiate|derive|d/dx(?: of)?|dérivée? de|dérive[rz]?|dériver) (.+?)(?: with respect to [a-z]| par rapport à [a-z])?", t), let (f, x, p) = poly(m[0], l) {
            let d = p.enumerated().dropFirst().compactMap { $1.times(Ratio($0)) }; guard d.count == p.count - 1 else { return nil }
            let (s, tx) = write(d, x, l), terms = p.enumerated().reversed().filter { $0.element.n != 0 }.map { i, k -> (String, String) in
                let one = write((0...i).map { $0 == i ? k : Ratio(0) }, x, l).1, out = i == 0 ? "0" : write((0..<i).map { $0 == i - 1 ? k.times(Ratio(i))! : Ratio(0) }, x, l).1
                return (i == 0 ? (fr ? "Une constante ne change pas : sa dérivée est nulle" : "A constant does not change, so it gives zero") : i == 1 ? (fr ? "Un terme en \(x) donne son coefficient" : "A term in \(x) gives its coefficient") : (fr ? "L'exposant \(i) descend devant, puis diminue de 1" : "The exponent \(i) comes down in front, then drops by 1"), "\\left(\(one)\\right)' = \(out)") }
            // The slope measured on the curve itself, at three places.
            let q = Formula.read(tx.replacingOccurrences(of: "\\frac{", with: "(").replacingOccurrences(of: "}{", with: "/").replacingOccurrences(of: "{", with: "(").replacingOccurrences(of: "}", with: ")"))
            for v in [-1.3, 0.7, 2.1] { let h = 1e-4, slope = (f.value([x: v + h]) - f.value([x: v - h])) / (2 * h); guard let q, abs(slope - q.value([x: v])) < 1e-4 * max(1, abs(slope)) else { return nil } }
            var b = [title("\(fr ? "Dérivée : " : "Derivative: ")\(s)", say(f, l)), work([(fr ? "On dérive terme par terme" : "Take it term by term", f.tex)] + terms + [(fr ? "Additionner" : "Add them up", tx)], checked: fr ? "Vérifié : la pente mesurée sur la courbe en trois points donne la même valeur." : "Checked: the slope measured on the curve at three points gives the same value.")]
            if let q, let g = MathPlot.curves([(say(f, l), f), (fr ? "dérivée" : "derivative", q)], x, around: [], marks: [], title: fr ? "La dérivée coupe zéro là où la courbe est plate" : "The derivative crosses zero where the curve is flat") { b.append(g) }
            return MathAnswer(text: s, blocks: b)
        }
        guard let m = match("(?:integral of|integrate|antiderivative of|primitive de|intégrale de|intègre[rz]?|intégrer) (.+?)(?: d[a-z])?(?: (?:from|between|de|entre) (\\S+?) (?:to|and|à|et) (\\S+?))?(?: d[a-z])?", t), let (f, x, p) = poly(m[0], l) else { return nil }
        let up = [Ratio(0)] + p.enumerated().compactMap { $1.over(Ratio($0 + 1)) }; guard up.count == p.count + 1 else { return nil }
        let (s, tx) = write(up, x, l), first = (fr ? "Prendre une primitive, terme par terme : l'exposant monte de 1 et on divise par lui" : "Take the antiderivative term by term: the exponent goes up by 1 and you divide by it", "\\int \\left(\(f.tex)\\right) d\(x) = \(tx) + C")
        if m[1].isEmpty { guard m[2].isEmpty else { return nil }; return MathAnswer(text: "\(s) + C", blocks: [title("\(s) + C", say(f, l)), work([first], checked: "")]) }
        guard let a = Formula.read(MathWords.signs(m[1], l))?.exact, let b = Formula.read(MathWords.signs(m[2], l))?.exact else { return nil }
        func at(_ r: Ratio) -> Ratio? { var v = Ratio(0); for k in up.reversed() { guard let q = v.times(r)?.plus(k) else { return nil }; v = q }; return v }
        guard let A = at(a), let B = at(b), let r = B.plus(A.minus) else { return nil }
        guard let measured = MathCheck.integral(f, x, a.value, b.value), abs(measured - r.value) < 1e-6 * max(1, abs(r.value)) else { return nil }
        let answer = show(r, l) + (r.isWhole ? "" : (ending(r, l).map { " = " + $0 } ?? " ≈ " + decimal(r.value, l)))
        var blocks = [title(answer, fr ? "Intégrale de \(say(f, l)) entre \(show(a, l)) et \(show(b, l))" : "Integral of \(say(f, l)) from \(show(a, l)) to \(show(b, l))"), work([first, (fr ? "Valeur en haut moins valeur en bas" : "Value at the top minus value at the bottom", "\\int_{\(a.tex)}^{\(b.tex)} \\left(\(f.tex)\\right) d\(x) = \(B.tex) - \(A.n < 0 ? "\\left(\(A.tex)\\right)" : A.tex) = \(r.tex)")], checked: fr ? "Vérifié : l'aire mesurée sous la courbe donne \(decimal(measured, l))." : "Checked: the area measured under the curve gives \(decimal(measured, l)).")]
        if let g = MathPlot.curves([(say(f, l), f)], x, around: [a.value, b.value], marks: [], title: fr ? "L'aire comptée" : "The area that is counted", area: (a.value, b.value)) { blocks.append(g) }
        return MathAnswer(text: answer, blocks: blocks)
    }
    private static func graph(_ t: String, _ l: Language) -> MathAnswer? {
        let fr = l == .fr
        guard let m = match("(?:plot|graph|draw|sketch|show(?: me)?|trace[rz]?(?:-moi)?|dessine[rz]?(?:-moi)?|affiche[rz]?|montre(?:-moi)?)? ?(?:the |a |la |le |un )?(?:graph|curve|plot|courbe|graphique|graphe)? ?(?:of |de |d')?(?:the function |la fonction )?(?:[fgy](?: ?\\(x\\))? ?= ?)?(.+)", t), t.range(of: "^(?:plot|graph|draw|sketch|show|trace|dessine|affiche|montre|courbe)", options: .regularExpression) != nil,
              // "show me x" asks for a thing called x, not for the line y = x.
              m[0].count > 1 || t.range(of: "^(?:plot|graph|trace)|\\b(?:graph|curve|courbe|graphique|graphe)\\b|=", options: .regularExpression) != nil,
              let f = Formula.read(MathWords.signs(m[0], l)), f.unknowns == ["x"], t.range(of: "[<>]", options: .regularExpression) == nil, !MathWords.signs(m[0], l).contains("=") else { return nil }
        let name = "y = " + say(f, l), text = fr ? "Courbe de \(name)" : "Graph of \(name)"
        guard let g = MathPlot.curves([(name, f)], "x", around: [], marks: MathPlot.zeros(f, "x", -10, 10).prefix(6).map { ($0, 0, decimal($0, l, 2)) }, title: name) else { return nil }
        return MathAnswer(text: text, blocks: [title(name, fr ? "Les points marqués sont ceux où la courbe coupe zéro." : "The marked points are where the curve crosses zero."), g])
    }
}
