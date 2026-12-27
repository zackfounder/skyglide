import Foundation

/// A fraction of whole numbers, exact. Nil as soon as a number no longer fits, so a rounded result can never pass for an exact one.
struct Ratio: Equatable, Hashable {
    let n: Int, d: Int
    init(_ n: Int) { self.n = n; d = 1 }
    init?(_ n: Int, _ d: Int) {
        guard d != 0, n != .min, d != .min else { return nil }
        let g = max(1, Self.gcd(n, d)), s = d < 0 ? -1 : 1; self.n = s * n / g; self.d = s * d / g
    }
    static func gcd(_ a: Int, _ b: Int) -> Int { var a = abs(a), b = abs(b); while b != 0 { (a, b) = (b, a % b) }; return a }
    private static func times(_ a: Int, _ b: Int) -> Int? { let r = a.multipliedReportingOverflow(by: b); return r.overflow ? nil : r.partialValue }
    func plus(_ o: Ratio) -> Ratio? {
        guard let a = Self.times(n, o.d), let b = Self.times(o.n, d), let c = Self.times(d, o.d) else { return nil }
        let s = a.addingReportingOverflow(b); return s.overflow ? nil : Ratio(s.partialValue, c)
    }
    func times(_ o: Ratio) -> Ratio? { guard let x = Ratio(n, o.d), let y = Ratio(o.n, d), let a = Self.times(x.n, y.n), let b = Self.times(x.d, y.d) else { return nil }; return Ratio(a, b) }
    func over(_ o: Ratio) -> Ratio? { o.n == 0 ? nil : Ratio(o.d, o.n).flatMap(times) }
    func to(_ e: Int) -> Ratio? {
        guard abs(e) <= 400, e >= 0 || n != 0 else { return nil }
        var r = Ratio(1); for _ in 0..<abs(e) { guard let x = r.times(self) else { return nil }; r = x }
        return e < 0 ? Ratio(1).over(r) : r
    }
    var minus: Ratio { Ratio(-n, d)! }
    var value: Double { Double(n) / Double(d) }
    var isWhole: Bool { d == 1 }
    /// "3.25" and "1200", with a plain dot.
    init?(_ s: String) {
        let p = s.split(separator: ".", omittingEmptySubsequences: false); guard p.count <= 2, let a = Int(p[0].isEmpty ? "0" : p[0]) else { return nil }
        guard p.count == 2, !p[1].isEmpty else { self.init(a, 1); return }
        guard p[1].count <= 12, let b = Int(p[1]), let whole = Self.times(a, Int(pow(10, Double(p[1].count)))) else { return nil }
        let sum = whole.addingReportingOverflow(b); guard !sum.overflow else { return nil }
        self.init(sum.partialValue, Int(pow(10, Double(p[1].count))))
    }
    /// The root of a square, exactly.
    var root: Ratio? { guard n >= 0, let a = Self.root(n), let b = Self.root(d) else { return nil }; return Ratio(a, b) }
    static func root(_ n: Int) -> Int? { guard n >= 0 else { return nil }; let r = Int(Double(n).squareRoot().rounded()); return (max(0, r - 1)...(r + 1)).first { $0.multipliedReportingOverflow(by: $0) == (n, false) } }
}

/// A formula, read from text and worked out here. It holds numbers, names, signs and the functions below, and nothing else, so nothing a model writes can run.
indirect enum Formula: Equatable {
    case num(Ratio), name(String), neg(Formula), op(Character, Formula, Formula), call(String, [Formula])

    static let functions: [String: Int] = ["sin": 1, "cos": 1, "tan": 1, "asin": 1, "acos": 1, "atan": 1, "sinh": 1, "cosh": 1, "tanh": 1, "exp": 1, "ln": 1, "log": 1, "log2": 1, "sqrt": 1, "cbrt": 1, "abs": 1, "floor": 1, "ceil": 1, "round": 1, "min": 2, "max": 2, "gcd": 2, "lcm": 2, "mod": 2, "binom": 2, "fact": 1, "isprime": 1, "issquare": 1]

    // MARK: Reading
    struct Trouble: Error {}
    private static let marks: [(String, String)] = [("**", "^"), ("−", "-"), ("–", "-"), ("×", "*"), ("·", "*"), ("⋅", "*"), ("÷", "/"), ("²", "^2"), ("³", "^3"), ("⁴", "^4"), ("π", " pi "), ("√", " sqrt "), ("≤", "<="), ("≥", ">="), ("≠", "!="), ("==", "="), ("[", "("), ("]", ")"), ("∞", " inf "), ("½", "(1/2)"), ("&&", " and "), ("||", " or ")]
    /// `long`: names of several letters are allowed, as in what a model writes. In what a person says, "xy" is not certain enough.
    static func read(_ s: String, long: Bool = false) -> Formula? {
        guard s.utf8.count <= 600 else { return nil }
        var t = s; for (a, b) in marks { t = t.replacingOccurrences(of: a, with: b) }
        var r = Reader(tokens(t, long), long); guard let f = try? r.either(), r.done else { return nil }; return f
    }
    private static func tokens(_ s: String, _ long: Bool) -> [String] {
        let c = Array(s); var out: [String] = [], i = 0
        while i < c.count {
            let x = c[i]
            if x.isWhitespace { i += 1; continue }
            var j = i + 1
            if x.isASCII, x.isNumber || x == "." { while j < c.count, c[j].isASCII && c[j].isNumber || c[j] == "." { j += 1 } }
            else if x.isLetter {
                while j < c.count, c[j].isLetter { j += 1 }
                if long { while j < c.count, c[j].isASCII && c[j].isNumber || c[j] == "_" { j += 1 } } else if String(c[i..<j]) == "log", j + 1 < c.count, c[j] == "2", c[j + 1] == "(" { j += 1 }
            }
            else if "<>!".contains(x), j < c.count, c[j] == "=" { j += 1 }
            out.append(String(c[i..<j])); i = j
        }
        return out
    }
    private struct Reader {
        let t: [String], long: Bool; var i = 0, depth = 0
        init(_ t: [String], _ l: Bool) { self.t = t; long = l }
        var done: Bool { i == t.count }
        var now: String? { i < t.count ? t[i] : nil }
        mutating func eat(_ s: String) -> Bool { if now == s { i += 1; return true }; return false }
        mutating func either() throws -> Formula { var a = try both(); while eat("or") { a = .op("|", a, try both()) }; return a }
        mutating func both() throws -> Formula { var a = try relation(); while eat("and") { a = .op("&", a, try relation()) }; return a }
        mutating func relation() throws -> Formula {
            var a = try sum(), out: Formula?
            while let w = now, let k = ["=": "=", "<": "<", ">": ">", "<=": "l", ">=": "g", "!=": "n"][w] { i += 1; let b = try sum(), one = Formula.op(Character(k), a, b); out = out.map { .op("&", $0, one) } ?? one; a = b }       // 1 < x < 3
            return out ?? a
        }
        mutating func sum() throws -> Formula {
            depth += 1; defer { depth -= 1 }; guard depth < 60 else { throw Trouble() }
            var a = try product()
            while let o = now, o == "+" || o == "-" {
                i += 1; let b = try product()
                if Formula.share(a) { throw Trouble() }                                   // 10% + 5 of what?
                if case .call("pct", let p) = b { a = .call(o == "+" ? "up" : "down", [a, p[0]]) } else if Formula.share(b) { throw Trouble() } else { a = .op(Character(o), a, b) }
            }
            return a
        }
        mutating func product() throws -> Formula {
            var a = try signed(), under = false
            while true {
                if eat("*") { a = .op("*", a, try signed()); under = false } else if eat("/") { a = .op("/", a, try signed()); under = true } else if long, eat("%") || eat("mod") { a = .call("mod", [a, try signed()]) }
                // 3x, 2(x + 1), x sin(x): written side by side. Two numbers side by side are no product.
                else if let w = now, w.first!.isLetter && !["and", "or", "mod"].contains(w) || w == "(" {
                    if under, !long { throw Trouble() }                                     // 6/2(1 + 2) and 1/2x are read in two ways
                    a = .op("*", a, try power()) } else { return a }
            }
        }
        mutating func signed() throws -> Formula { if eat("-") { return .neg(try signed()) }; if eat("+") { return try signed() }; return try power() }
        mutating func power() throws -> Formula {
            depth += 1; defer { depth -= 1 }; guard depth < 60 else { throw Trouble() }
            var a = try atom(); while eat("!") { a = .call("fact", [a]) }
            return eat("^") ? .op("^", a, try signedPower()) : a
        }
        private mutating func signedPower() throws -> Formula { if eat("-") { return .neg(try power()) }; return try power() }
        mutating func atom() throws -> Formula {
            guard let w = now else { throw Trouble() }; i += 1
            if w == "(" { let e = try either(); guard eat(")") else { throw Trouble() }; return e }
            if w.first!.isNumber || w.first == "." { // A check may carry more decimals than are kept exactly. Only there, the rest is left off.
                let dot = w.firstIndex(of: "."), kept = long && dot != nil ? String(w.prefix(w.distance(from: w.startIndex, to: dot!) + 13)) : w
                guard let r = Ratio(kept) else { throw Trouble() }
                // What a person writes as 20% is a share. The remainder is meant only by a model, or by "mod".
                if !long, eat("%") { guard now.map({ ["+", "-", "*", "/", ")", "="].contains($0) }) ?? true else { throw Trouble() }; return .call("pct", [.num(r)]) }
                return .num(r) }
            guard w.first!.isLetter else { throw Trouble() }
            let f = ["arcsin": "asin", "arccos": "acos", "arctan": "atan", "tg": "tan", "sqrtof": "sqrt", "cbrtof": "cbrt"][w.lowercased()] ?? w.lowercased(), worded = w.hasSuffix("of")
            if let n = Formula.functions[f] {
                if eat("(") {
                    var a = [try either()]; while eat(",") { a.append(try either()) }
                    guard eat(")"), a.count == n || n == 2 && a.count > 2 && f != "mod" && f != "binom" else { throw Trouble() }; return .call(f, a)
                }
                // sin x, √2, sin^2(x)
                guard n == 1 else { throw Trouble() }
                if f != "sqrt", eat("^") { let p = try atom(); return .op("^", .call(f, [eat("(") ? try closed() : try atom()]), p) }
                if long { return .call(f, [try power()]) }
                var a = try power(); let root = f == "sqrt" || f == "cbrt"
                if !root, case .op("^", _, _) = a { throw Trouble() }                      // ln x^2
                if case .num = a, let w = now, w.first!.isLetter, Formula.functions[w] == nil { guard !root, w.count == 1 || w == "pi" else { throw Trouble() }; i += 1; a = .op("*", a, .name(w)) }      // sin 2x
                if now == "/" && (worded || !root) || now == "*" && worded { throw Trouble() }        // the square root of 16 times 4
                return .call(f, [a])
            }
            guard long || w.count == 1 || w == "pi" || w == "inf" else { throw Trouble() }
            return .name(w)
        }
        private mutating func closed() throws -> Formula { let e = try either(); guard eat(")") else { throw Trouble() }; return e }
    }

    /// A share of something that is not named: 10%, −10%, 10% × 3.
    private static func share(_ f: Formula) -> Bool { switch f { case .call("pct", _): return true; case .neg(let a): return share(a); case .op("*", let a, _), .op("/", let a, _): return share(a); default: return false } }
    /// The same with every sine, cosine and tangent taken of degrees.
    var inDegrees: Formula {
        switch self {
        case .num, .name: return self
        case .neg(let a): return .neg(a.inDegrees)
        case .op(let o, let a, let b): return .op(o, a.inDegrees, b.inDegrees)
        case .call(let f, let a): return .call(["sin": "sind", "cos": "cosd", "tan": "tand"][f] ?? f, a.map(\.inDegrees))
        }
    }
    /// What the sines, cosines and tangents in it are taken of.
    var angles: [Formula] {
        switch self {
        case .num, .name: return []
        case .neg(let a): return a.angles
        case .op(_, let a, let b): return a.angles + b.angles
        case .call(let f, let a): return (["sin", "cos", "tan"].contains(f) ? a : []) + a.flatMap(\.angles)
        }
    }
    func has(_ names: Set<String>) -> Bool {
        switch self {
        case .num: return false
        case .name(let n): return names.contains(n)
        case .neg(let a): return a.has(names)
        case .op(_, let a, let b): return a.has(names) || b.has(names)
        case .call(let f, let a): return names.contains(f) || a.contains { $0.has(names) }
        }
    }

    // MARK: Values
    /// The letters that stand for something unknown.
    var unknowns: Set<String> {
        switch self {
        case .num: return []
        case .name(let n): return ["pi", "e", "inf"].contains(n) ? [] : [n]
        case .neg(let a): return a.unknowns
        case .op(_, let a, let b): return a.unknowns.union(b.unknowns)
        case .call(_, let a): return a.reduce(into: []) { $0.formUnion($1.unknowns) }
        }
    }
    /// Not a number where the formula has no real value. A statement is 1 when true and 0 when not.
    func value(_ at: [String: Double] = [:]) -> Double {
        switch self {
        case .num(let r): return r.value
        case .name(let n): return at[n] ?? (n == "pi" ? .pi : n == "e" ? M_E : n == "inf" ? .infinity : .nan)
        case .neg(let a): return -a.value(at)
        case .op(let o, let a, let b):
            let x = a.value(at); if o == "&", x == 0 { return 0 }; if o == "|", x == 1 { return 1 }
            let y = b.value(at); if x.isNaN || y.isNaN { return .nan }
            func near(_ x: Double, _ y: Double) -> Bool { abs(x - y) <= 1e-9 * max(1, abs(x), abs(y)) }
            switch o {
            case "+": return x + y
            case "-": return x - y
            case "*": return x * y
            case "/": return y == 0 ? .nan : x / y
            case "^":
                // (−8)^(1/3) has a real value.
                if x < 0, y != y.rounded() { if case .op("/", .num(let p), .num(let q)) = b, p.isWhole, q.isWhole, q.n % 2 != 0 { return pow(-x, y) * (p.n % 2 == 0 ? 1 : -1) }; return .nan }
                return pow(x, y)
            case "&": return x != 0 && y != 0 ? 1 : 0
            case "|": return x != 0 || y != 0 ? 1 : 0
            case "=": return near(x, y) ? 1 : 0
            case "n": return near(x, y) ? 0 : 1
            case "<": return x < y && !near(x, y) ? 1 : 0
            case ">": return x > y && !near(x, y) ? 1 : 0
            case "l": return x < y || near(x, y) ? 1 : 0
            case "g": return x > y || near(x, y) ? 1 : 0
            default: return .nan
            }
        case .call(let f, let a):
            let v = a.map { $0.value(at) }; guard let x = v.first, !v.contains(where: \.isNaN) else { return .nan }
            func whole() -> [Int]? { v.allSatisfy { abs($0) < 1e15 && $0 == $0.rounded() } ? v.map { Int($0) } : nil }
            switch f {
            case "sin": return Foundation.sin(x)
            case "cos": return Foundation.cos(x)
            case "tan": return Foundation.tan(x)
            case "sind", "cosd", "tand":
                let d = x.truncatingRemainder(dividingBy: 360), exact: [Double: Double] = [0: 0, 30: 0.5, 90: 1, 150: 0.5, 180: 0, 210: -0.5, 270: -1, 330: -0.5]
                func s(_ a: Double) -> Double { let p = (a.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360); return exact[p] ?? Foundation.sin(p * .pi / 180) }
                if f == "sind" { return s(d) }; if f == "cosd" { return s(d + 90) }
                return s(d + 90) == 0 ? .nan : abs(d).truncatingRemainder(dividingBy: 90) == 45 ? (s(d) * s(d + 90) > 0 ? 1 : -1) : s(d) / s(d + 90)
            case "pct": return x / 100
            case "up": return x * (1 + v[1] / 100)
            case "down": return x * (1 - v[1] / 100)
            case "asin": return Foundation.asin(x)
            case "acos": return Foundation.acos(x)
            case "atan": return Foundation.atan(x)
            case "sinh": return Foundation.sinh(x)
            case "cosh": return Foundation.cosh(x)
            case "tanh": return Foundation.tanh(x)
            case "exp": return Foundation.exp(x)
            case "ln": return x > 0 ? Foundation.log(x) : .nan
            case "log": return x > 0 ? log10(x) : .nan
            case "log2": return x > 0 ? Foundation.log2(x) : .nan
            case "sqrt": return x >= 0 ? x.squareRoot() : .nan
            case "cbrt": return Foundation.cbrt(x)
            case "abs": return Swift.abs(x)
            case "floor": return x.rounded(.down)
            case "ceil": return x.rounded(.up)
            case "round": return x.rounded()
            case "min": return v.min()!
            case "max": return v.max()!
            case "gcd": return whole().map { Double($0.reduce(0, Ratio.gcd)) } ?? .nan
            case "lcm": return whole().map { $0.reduce(1.0) { (r: Double, k: Int) -> Double in if k == 0 { return 0 }; guard r < 9e15 else { return .nan }; return r / Double(Ratio.gcd(Int(r), k)) * Double(Swift.abs(k)) } } ?? .nan
            case "mod": let m = v[1]; return m == 0 ? .nan : x - m * (x / m).rounded(.down)
            case "binom": guard let w = whole(), w[1] >= 0, w[0] >= 0, w[0] < 2000 else { return .nan }; return w[1] > w[0] ? 0 : (0..<Swift.min(w[1], w[0] - w[1])).reduce(1.0) { ($0 * Double(w[0] - $1) / Double($1 + 1)) }.rounded()
            case "fact": guard x >= 0, x == x.rounded(), x <= 170 else { return .nan }; return x < 2 ? 1 : (2...Int(x)).reduce(1.0) { $0 * Double($1) }
            case "isprime": guard abs(x) < 1e12 else { return .nan }; return whole().map { Numbers.isPrime($0[0]) ? 1 : 0 } ?? .nan
            case "issquare": return whole().map { Ratio.root($0[0]) != nil ? 1 : 0 } ?? .nan
            default: return .nan
            }
        }
    }
    /// The value as a fraction, only when every step stays exact.
    var exact: Ratio? {
        switch self {
        case .num(let r): return r
        case .name: return nil
        case .neg(let a): return a.exact?.minus
        case .op(let o, let a, let b):
            guard let x = a.exact, let y = b.exact else { return nil }
            switch o { case "+": return x.plus(y); case "-": return x.plus(y.minus); case "*": return x.times(y); case "/": return x.over(y); case "^": return y.isWhole ? x.to(y.n) : nil; default: return nil }
        case .call(let f, let a):
            guard let x = a.first?.exact else { return nil }
            if f == "pct" { return x.over(Ratio(100)) }
            if f == "up" || f == "down" { guard let p = a[1].exact, let k = (f == "up" ? p : p.minus).over(Ratio(100))?.plus(Ratio(1)) else { return nil }; return x.times(k) }
            switch f { case "sqrt": return x.root; case "cbrt": let r = Ratio(Int(Foundation.cbrt(x.value).rounded())); return r.to(3) == x ? r : nil; case "abs": return x.n < 0 ? x.minus : x
            case "fact": guard x.isWhole, (0...20).contains(x.n) else { return nil }; return Ratio((0..<x.n).reduce(1) { $0 * ($1 + 1) })
            default: return nil }
        }
    }
    /// The coefficients in one unknown, the constant first. Nil when it is no polynomial.
    func polynomial(_ x: String) -> [Ratio]? {
        func add(_ a: [Ratio], _ b: [Ratio], _ s: Int) -> [Ratio]? {
            var out: [Ratio] = []
            for i in 0..<max(a.count, b.count) { let p = i < a.count ? a[i] : Ratio(0), q = i < b.count ? b[i] : Ratio(0); guard let r = p.plus(s < 0 ? q.minus : q) else { return nil }; out.append(r) }
            return Self.trim(out)
        }
        func mul(_ a: [Ratio], _ b: [Ratio]) -> [Ratio]? {
            guard a.count + b.count <= 14 else { return nil }
            var out = Array(repeating: Ratio(0), count: a.count + b.count - 1)
            for (i, p) in a.enumerated() { for (j, q) in b.enumerated() { guard let m = p.times(q), let r = out[i + j].plus(m) else { return nil }; out[i + j] = r } }
            return Self.trim(out)
        }
        switch self {
        case .num(let r): return [r]
        case .name(let n): return n == x ? [Ratio(0), Ratio(1)] : nil
        case .neg(let a): return a.polynomial(x)?.map(\.minus)
        case .call: return exact.map { [$0] }
        case .op(let o, let a, let b):
            guard let p = a.polynomial(x), let q = b.polynomial(x) else { return nil }
            switch o {
            case "+": return add(p, q, 1)
            case "-": return add(p, q, -1)
            case "*": return mul(p, q)
            case "/": guard q.count == 1, q[0].n != 0 else { return nil }; let r = p.compactMap { $0.over(q[0]) }; return r.count == p.count ? r : nil
            case "^": guard q.count == 1, q[0].isWhole, (0...12).contains(q[0].n) else { return nil }; var r = [Ratio(1)]; for _ in 0..<q[0].n { guard let m = mul(r, p) else { return nil }; r = m }; return r
            default: return nil
            }
        }
    }
    static func trim(_ p: [Ratio]) -> [Ratio] { var p = p; while p.count > 1, p.last!.n == 0 { p.removeLast() }; return p }
    /// a·x + b·y + … = c, the constant under "". Nil when it is not of that kind.
    var linear: [String: Ratio]? {
        func join(_ a: [String: Ratio], _ b: [String: Ratio], _ s: Bool) -> [String: Ratio]? { var o = a; for (k, v) in b { guard let r = (o[k] ?? Ratio(0)).plus(s ? v : v.minus) else { return nil }; o[k] = r }; return o }
        func scale(_ a: [String: Ratio], _ f: Ratio) -> [String: Ratio]? { var o = a; for (k, v) in a { guard let r = v.times(f) else { return nil }; o[k] = r }; return o }
        if let e = exact { return ["": e] }
        switch self {
        case .name(let n): return unknowns.isEmpty ? nil : [n: Ratio(1)]
        case .neg(let a): return a.linear.flatMap { scale($0, Ratio(-1)) }
        case .op(let o, let a, let b):
            if o == "+" || o == "-" { guard let p = a.linear, let q = b.linear else { return nil }; return join(p, q, o == "+") }
            if o == "*" { if let f = a.exact { return b.linear.flatMap { scale($0, f) } }; if let f = b.exact { return a.linear.flatMap { scale($0, f) } } }
            if o == "/", let f = b.exact, let g = Ratio(1).over(f) { return a.linear.flatMap { scale($0, g) } }
            return nil
        default: return nil
        }
    }

    // MARK: Writing
    /// In the notation of formulas, for the page.
    var tex: String { write().0 }
    /// 1 a sum, 2 a product or a minus sign, 3 a power, 4 a thing of its own.
    private func write() -> (String, Int) {
        func w(_ f: Formula, _ least: Int) -> String { let (s, p) = f.write(); return p < least ? "\\left(\(s)\\right)" : s }
        switch self {
        case .num(let r): return r.isWhole ? ("\(r.n)", r.n < 0 ? 2 : 4) : (r.tex, 4)
        case .name(let n): return (["pi": "\\pi", "inf": "\\infty"][n] ?? (n.count > 1 ? "\\text{\(n)}" : n), 4)
        case .neg(let a): return ("-" + w(a, 2), 1)
        case .op(let o, let a, let b):
            switch o {
            case "+": return (w(a, 1) + " + " + w(b, 2), 1)
            case "-": return (w(a, 1) + " - " + w(b, 2), 1)
            case "*": let r = w(b, 2); return (w(a, 2) + (r.first?.isNumber == true || r.hasPrefix("\\frac") && a.unknowns.isEmpty ? " \\times " : a.exact != nil ? "" : "\\,") + r, 2)
            case "/": return ("\\frac{\(a.tex)}{\(b.tex)}", 3)
            case "^": return (w(a, 4) + "^{\(b.tex)}", 3)
            default: return (w(a, 1) + [Character("="): " = ", "<": " < ", ">": " > ", "l": " \\le ", "g": " \\ge ", "n": " \\ne ", "&": "\\text{ and }", "|": "\\text{ or }"][o, default: " "] + w(b, 1), 0)
            }
        case .call(let f, let a):
            switch f {
            case "sqrt": return ("\\sqrt{\(a[0].tex)}", 4)
            case "cbrt": return ("\\sqrt[3]{\(a[0].tex)}", 4)
            case "abs": return ("\\left|\(a[0].tex)\\right|", 4)
            case "exp": return ("e^{\(a[0].tex)}", 3)
            case "pct": return (a[0].tex + "\\%", 4)
            case "up", "down": return (w(a[0], 1) + (f == "up" ? " + " : " - ") + a[1].tex + "\\%", 1)
            case "fact": return (w(a[0], 4) + "!", 4)
            case "binom": return ("\\binom{\(a[0].tex)}{\(a[1].tex)}", 4)
            default: return (["sin", "cos", "tan", "ln", "log"].contains(f) ? "\\\(f)\\left(\(a.map(\.tex).joined(separator: ", "))\\right)" : "\\operatorname{\(f)}\\left(\(a.map(\.tex).joined(separator: ", "))\\right)", 4)
            }
        }
    }
}

extension Ratio { var tex: String { isWhole ? "\(n)" : (n < 0 ? "-" : "") + "\\frac{\(abs(n))}{\(d)}" } }

enum Numbers {
    static func isPrime(_ n: Int) -> Bool { guard n > 1 else { return false }; if n < 4 { return true }; if n % 2 == 0 { return false }; var i = 3; while i * i <= n { if n % i == 0 { return false }; i += 2 }; return true }
    static func factors(_ n: Int) -> [(Int, Int)] { var n = n, p = 2, out: [(Int, Int)] = []; while p * p <= n { var k = 0; while n % p == 0 { n /= p; k += 1 }; if k > 0 { out.append((p, k)) }; p += p == 2 ? 1 : 2 }; if n > 1 { out.append((n, 1)) }; return out }
    /// a^b or n! with every digit, however long.
    static func product(_ f: [Int]) -> String? {
        var d = [1]; for x in f { guard x < 1_000_000_000 else { return nil }; var c = 0; for i in d.indices { let v = d[i] * x + c; d[i] = v % 1_000_000_000; c = v / 1_000_000_000 }; while c > 0 { d.append(c % 1_000_000_000); c /= 1_000_000_000 }; if d.count > 40 { return nil } }
        return String(d.last!) + d.dropLast().reversed().map { String(format: "%09d", $0) }.joined()
    }
}
