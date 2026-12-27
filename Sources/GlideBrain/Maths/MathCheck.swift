import Foundation

/// Works an answer out a second time, in code: puts solutions back in, measures areas and slopes, counts every case.
/// It only reads formulas. What it finds is the verdict; what the model thinks of its own answer plays no part.
enum MathCheck {
    enum Verdict: Equatable {
        case agrees([How])
        /// What the code found instead, for the second try.
        case differs(String)
        /// Nothing could be worked out: no check, one that cannot be read, or one that has nothing to do with the answer.
        case unknown(String)
    }
    enum How: String { case putBack, allFound, measured, counted, tried, compared, slope }

    static func number(_ v: Any?) -> Double? {
        if let n = v as? NSNumber { return n.doubleValue }
        guard let s = v as? String, let f = Formula.read(s, long: true) else { return nil }; let x = f.value(); return x.isNaN ? nil : x
    }
    private static func close(_ a: Double, _ b: Double, _ tol: Double) -> Bool { a.isFinite && b.isFinite && abs(a - b) <= tol * max(1, abs(a), abs(b)) }
    private static func show(_ v: Double) -> String { String(format: "%.8g", v) }

    static func run(_ checks: [[String: Any]], answer: String, seconds: Double = 2) -> Verdict {
        guard !checks.isEmpty else { return .unknown("no check") }
        let end = Date().addingTimeInterval(seconds); var how: [How] = [], tied = false, unread: String?
        for c in checks.prefix(6) {
            switch one(c, end) {
            case .agrees(let h): how += h.filter { !how.contains($0) }; if ties(c, answer) { tied = true }
            case .differs(let w): return .differs(w)
            case .unknown(let w): unread = w
            }
        }
        if how.isEmpty { return .unknown(unread ?? "no check") }
        // One part that nobody could check is not hidden behind the parts that were.
        if let unread { return .unknown(unread) }
        return tied ? .agrees(how) : .unknown("the check is not about the answer")
    }

    // MARK: One check
    private static func one(_ c: [String: Any], _ end: Date) -> Verdict {
        func f(_ k: String) -> Formula? { (c[k] as? String ?? (c[k] as? NSNumber).map { "\($0)" }).flatMap { Formula.read($0, long: true) } }
        let x = c["var"] as? String ?? "x", unread = Verdict.unknown("the check cannot be read")
        func result(_ found: Double?, _ claimed: Double, _ what: String, _ how: How, _ tol: Double) -> Verdict {
            guard let found, found.isFinite else { return .unknown("\(what) could not be worked out") }
            return close(found, claimed, tol) ? .agrees([how]) : .differs("\(what) is \(show(found)) when it is worked out in code, but the answer says \(show(claimed)).")
        }
        switch c["kind"] as? String {
        case "equation":
            guard case .op("=", let a, let b)? = f("equation"), let list = c["roots"] as? [Any] else { return unread }
            let roots = list.compactMap(number), g = Formula.op("-", a, b); guard roots.count == list.count, g.unknowns == [x] else { return unread }
            /// 0.6191 is a rounded root: the true one must lie within its last digit.
            func rounded(_ r: Double, _ raw: Any) -> Bool { guard let d = "\(raw)".split(separator: ".").last, "\(raw)".contains("."), d.count >= 3, d.count <= 8, d.allSatisfy(\.isNumber) else { return false }; let h = pow(10, -Double(d.count)); return !MathPlot.zeros(g, x, r - h, r + h, steps: 200).isEmpty }
            for (r, raw) in zip(roots, list) { let u = a.value([x: r]), v = b.value([x: r]); guard close(u, v, 1e-6) || rounded(r, raw) else { return .differs("\(x) = \(show(r)) does not solve it: the left side gives \(show(u)) and the right side \(show(v)).") } }
            if (c["whole"] as? Bool) == true { return .agrees([.putBack]) }
            // Everything else in the stretch is looked for too, so that a forgotten solution shows.
            guard let p = number(c["from"]), let q = number(c["to"]), p < q else { return .agrees([.putBack]) }
            let lo = max(p, -1e6), hi = min(q, 1e6), found = MathPlot.zeros(g, x, lo, hi, steps: 20_000), edge = (hi - lo) * 1e-6
            let open = (c["open"] as? Bool) == true
            if let more = found.first(where: { z in !roots.contains { abs($0 - z) < max(1e-4, abs(z) * 1e-4) } && !(open && (z - lo < edge || hi - z < edge)) }) { return .differs("\(x) = \(show(more)) also solves it and is missing from the answer.") }
            return .agrees([.putBack, .allFound])
        case "system":
            guard let e = c["equations"] as? [String], let at = c["at"] as? [String: Any], !e.isEmpty else { return unread }
            let v = at.compactMapValues(number); guard v.count == at.count else { return unread }
            for s in e { guard let g = Formula.read(s, long: true), g.unknowns.isSubset(of: Set(v.keys)) else { return unread }
                if case .op("=", let a, let b) = g { let p = a.value(v), q = b.value(v); guard close(p, q, 1e-6) else { return .differs("In \(s) the values give \(show(p)) on the left and \(show(q)) on the right.") } } else if g.value(v) != 1 { return .differs("\(s) is not true for these values.") } }
            return .agrees([.putBack])
        case "value":
            guard let a = f("expr"), a.unknowns.isEmpty, let v = number(c["is"]) else { return unread }; return result(a.value(), v, "The value", .measured, 1e-6)
        case "integral":
            guard let a = f("expr"), a.unknowns.isSubset(of: [x]), let p = number(c["from"]), let q = number(c["to"]), let v = number(c["is"]) else { return unread }; return result(integral(a, x, p, q), v, "The integral", .measured, 1e-5)
        case "sum":
            guard let a = f("expr"), let p = number(c["from"]), let q = number(c["to"]), let v = number(c["is"]) else { return unread }; return result(sum(a, x, p, q), v, "The sum", .measured, 1e-6)
        case "limit":
            guard let a = f("expr"), let to = number(c["to"]), let v = number(c["is"]) else { return unread }; return result(limit(a, x, to, c["side"] as? String), v, "The limit", .measured, 1e-4)
        case "derivative", "antiderivative":
            // The slope of one is measured and compared with the other, at places where both have a value.
            let down = c["kind"] as? String == "derivative"; guard let of = f("of"), let made = f("is") else { return unread }
            let g = down ? of : made, d = down ? made : of; var seen = 0
            for t in [-2.7, -1.6, -0.83, -0.41, 0.23, 0.47, 0.71, 1.37, 1.9, 2.6, 3.4, 5.2] {
                let h = 1e-4, k = (8 * (g.value([x: t + h]) - g.value([x: t - h])) - (g.value([x: t + 2 * h]) - g.value([x: t - 2 * h]))) / (12 * h), v = d.value([x: t]); guard k.isFinite, v.isFinite else { continue }
                seen += 1; if !close(k, v, 1e-5) { return .differs("At \(x) = \(t) the slope is \(show(k)), but the answer gives \(show(v)).") }
            }
            return seen >= 3 ? .agrees([.slope]) : .unknown("no place where both have a value")
        case "extremes":
            guard let a = f("expr"), let p = number(c["from"]), let q = number(c["to"]), p < q, p.isFinite, q.isFinite else { return unread }
            var lo = (Double.infinity, p), hi = (-Double.infinity, p); let n = 20_000, w = (q - p) / Double(n)
            for i in 0...n { let t = i == n ? q : p + w * Double(i), v = a.value([x: t]); if v.isFinite { if v < lo.0 { lo = (v, t) }; if v > hi.0 { hi = (v, t) } } }
            func sharpen(_ t: Double, _ s: Double) -> Double { var l = max(p, t - w), h = min(q, t + w); for _ in 0..<80 { let m = l + (h - l) / 3, k = h - (h - l) / 3; if s * a.value([x: m]) > s * a.value([x: k]) { h = k } else { l = m } }; let v = a.value([x: (l + h) / 2]); return s > 0 ? max(hi.0, v) : min(lo.0, v) }
            for (k, s, t) in [("max", 1.0, hi.1), ("min", -1.0, lo.1)] { if let v = number(c[k]) { let r = result(sharpen(t, s), v, s > 0 ? "The maximum" : "The minimum", .measured, 1e-5); guard case .agrees = r else { return r } } }
            return c["min"] == nil && c["max"] == nil ? unread : .agrees([.measured])
        case "count", "all", "which":
            guard let v = c["vars"] as? [String: Any], let when = f("when") else { return unread }
            let given = c["given"] == nil ? nil : f("given"); if c["given"] != nil, given == nil { return unread }
            var names: [String] = [], from: [Int] = [], to: [Int] = [], size = 1.0
            for (k, r) in v.sorted(by: { $0.key < $1.key }) { guard let r = r as? [Any], r.count == 2, let a = number(r[0]), let b = number(r[1]), a == a.rounded(), b == b.rounded(), abs(a) < 1e12, abs(b) < 1e12, b >= a, b - a < 1e7 else { return unread }; names.append(k); from.append(Int(a)); to.append(Int(b)); size *= b - a + 1 }
            guard !names.isEmpty, size <= 3_000_000, when.unknowns.union(given?.unknowns ?? []).isSubset(of: Set(names)) else { return .unknown("too many cases to count") }
            let are = (c["are"] as? [Any])?.compactMap(number); if c["kind"] as? String == "which", are == nil || names.count != 1 { return unread }
            var list: [Double] = [], now = from, hit = 0, all = 0, n = 0, bad: [Int]?, total = 0.0
            let weigh = c["sum"] == nil ? nil : f("sum"); if c["sum"] != nil, weigh == nil { return unread }
            repeat {
                n += 1; if n % 64 == 0, Date() > end { return .unknown("counting took too long") }
                let at = Dictionary(uniqueKeysWithValues: zip(names, now.map(Double.init)))
                if given.map({ $0.value(at) == 1 }) ?? true { all += 1; let w = when.value(at); if w.isNaN { return unread }; if w == 1 { hit += 1; if are != nil { list.append(Double(now[0])) }; if let weigh { total += weigh.value(at) } } else if bad == nil { bad = now } }
                var i = names.count - 1; while i >= 0 { now[i] += 1; if now[i] <= to[i] { break }; now[i] = from[i]; i -= 1 }; if i < 0 { break }
            } while true
            if c["kind"] as? String == "all" { return all == 0 ? unread : hit == all ? .agrees([.compared]) : .differs("It is not true for \(zip(names, bad!).map { "\($0) = \($1)" }.joined(separator: ", ")).") }
            if let are {
                if let more = list.first(where: { !are.contains($0) }) { return .differs("\(names[0]) = \(show(more)) also fits and is missing from the answer.") }
                if let less = are.first(where: { !list.contains($0) }) { return .differs("\(names[0]) = \(show(less)) does not fit.") }
                return .agrees([.tried])
            }
            if let s = number(c["sum_is"]), weigh != nil { return result(total, s, "The sum over all cases", .counted, 1e-9) }
            if let s = number(c["share"]) { return all == 0 ? unread : result(Double(hit) / Double(all), s, "The share, \(hit) of \(all) cases,", .counted, 1e-4) }
            guard let s = number(c["is"]) else { return unread }; return result(Double(hit), s, "The number of cases", .counted, 1e-9)
        case "same":
            guard let a = f("a"), let b = f("b") else { return unread }
            let names = a.unknowns.union(b.unknowns).sorted(), r = c["vars"] as? [String: [Any]] ?? [:]; var seen = 0, s: UInt64 = 7
            for _ in 0..<60 { var at: [String: Double] = [:]; for k in names { s = s &* 6364136223846793005 &+ 1442695040888963407; let u = Double(s >> 33) / Double(1 << 31), p = number(r[k]?.first) ?? -4, q = number(r[k]?.last) ?? 4; at[k] = p + (q - p) * u }
                let u = a.value(at), v = b.value(at); guard u.isFinite, v.isFinite else { continue }; seen += 1; if !close(u, v, 1e-7) { return .differs("The two sides differ at \(at.sorted { $0.key < $1.key }.map { "\($0.key) = \(show($0.value))" }.joined(separator: ", ")): \(show(u)) and \(show(v)).") } }
            return seen >= 5 || names.isEmpty && seen > 0 ? .agrees([.compared]) : .unknown("no place where both have a value")
        default: return .unknown("no check")
        }
    }

    // MARK: Is it about the answer?
    /// The value that was checked must stand in the answer the person reads, or the check says nothing about it.
    static func ties(_ c: [String: Any], _ answer: String) -> Bool {
        let kind = c["kind"] as? String ?? ""; if kind == "all" || kind == "same" && c["is"] == nil { return true }
        let (values, said) = said(answer)
        func there(_ v: Double) -> Bool { values.contains { close($0, v, 1e-9) || abs($0) > 0 && abs($0 - v) <= 0.006 * abs(v) && $0 != $0.rounded() } || values.contains { close($0 / 100, v, 0.006) } && answer.contains("%") }
        switch kind {
        case "equation": let r = (c["roots"] as? [Any] ?? []).compactMap(number); return r.isEmpty || r.allSatisfy(there) || values.contains(Double(r.count)) || r.count > 1 && values.contains { close($0, r.reduce(0, +), 1e-9) }
        case "system": return (c["at"] as? [String: Any] ?? [:]).values.compactMap(number).contains(where: there)
        case "which": return (c["are"] as? [Any] ?? []).compactMap(number).allSatisfy(there)
        case "extremes": return ["max", "min"].compactMap { number(c[$0]) }.allSatisfy(there)
        case "derivative", "antiderivative":
            guard let g = (c["is"] as? String).flatMap({ Formula.read($0, long: true) }), let x = g.unknowns.first ?? c["var"] as? String else { return false }
            let at = [0.37, 1.21, 2.3]; return said.contains { f in f.unknowns.isSubset(of: [x]) && at.allSatisfy { t in let u = f.value([x: t]), v = g.value([x: t]); return u.isNaN && v.isNaN || close(u, v, 1e-7) } }
        default: return ["is", "share", "sum_is"].compactMap { number(c[$0]) }.contains(where: there)
        }
    }
    /// Every number and formula that can be read in the answer: "x = 2 or x = −5", "15/28 ≈ 53,6 %", "3x² ln(x) + x²".
    private static func said(_ s: String) -> ([Double], [Formula]) {
        let t = s.replacingOccurrences(of: "(?<=\\d)[\u{202F}\u{00A0} ](?=\\d{3}(?!\\d))", with: "", options: .regularExpression).replacingOccurrences(of: "eˣ", with: "e^x").replacingOccurrences(of: "ⁿ", with: "^n")
        var f: [Formula] = [], v: [Double] = []
        for one in [t.replacingOccurrences(of: "(?<=\\d),(?=\\d{3}(?!\\d))", with: "", options: .regularExpression), t.replacingOccurrences(of: "(?<=\\d),(?=\\d)", with: ".", options: .regularExpression)] {
            let cut = one.replacingOccurrences(of: "[=≈;:%]|,|\\.(?!\\d)|(?<!\\p{L})(?:\\p{L}{4,}|or|ou|and|et|to|so|is|the|at|for|km|cm|est|with|des|les)(?!\\p{L})(?!\\()|\\+ ?C$", with: "\u{1}", options: .regularExpression)
            for p in cut.split(separator: "\u{1}") { if let g = Formula.read(String(p).trimmingCharacters(in: .whitespaces)) { f.append(g); let x = g.value(); if x.isFinite { v.append(x) } } }
            // Numbers with a unit or a word right behind them.
            for r in one.matches(of: #/[-−]?\d+(?:\.\d+)?(?:/\d+)?/#) { if let g = Formula.read(String(r.output)) { let x = g.value(); if x.isFinite { v.append(x) } } }
            // 1 ± √6/2
            if one.contains("±") { for k in ["+", "-"] { for p in cut.replacingOccurrences(of: "±", with: k).split(separator: "\u{1}") { if let g = Formula.read(String(p)) { let x = g.value(); if x.isFinite { v.append(x) } } } } }
        }
        return (v, f)
    }

    // MARK: Measuring
    /// The area under a curve, also to infinity and with a steep end. Nil when two ways of measuring do not agree.
    static func integral(_ f: Formula, _ x: String, _ a: Double, _ b: Double) -> Double? {
        if a > b { return integral(f, x, b, a).map { -$0 } }; if a == b { return 0 }
        // The points crowd towards both ends, which tames an end where the curve shoots up and reaches out to infinity.
        func go(_ n: Int) -> Double {
            let h = 8.0 / Double(n); var s = 0.0
            for i in -n...n {
                let u = Double(i) * h / 2 * 1.0, q = Double.pi / 2 * sinh(u); var t: Double, w: Double
                switch (a.isFinite, b.isFinite) {
                case (true, true): let e = 1 / (1 + Foundation.exp(2 * abs(q))), half = (b - a); t = u < 0 ? a + half * e : b - half * e; w = half / 2 * (.pi / 2) * cosh(u) / pow(cosh(min(abs(q), 350)), 2); if t <= a || t >= b { continue }
                case (true, false): t = a + Foundation.exp(q); w = (.pi / 2) * cosh(u) * Foundation.exp(q)
                case (false, true): t = b - Foundation.exp(q); w = (.pi / 2) * cosh(u) * Foundation.exp(q)
                default: t = sinh(q); w = (.pi / 2) * cosh(u) * cosh(q)
                }
                guard t.isFinite, w.isFinite, w > 0 else { continue }
                let v = f.value([x: t]) * w; if v.isFinite { s += v }
            }
            return s * h / 2
        }
        /// For curves with a corner or many waves in a finite stretch.
        func plain(_ n: Int) -> Double { let h = (b - a) / Double(n); var s = 0.0; for i in 0..<n { let v = f.value([x: a + (Double(i) + 0.5) * h]); if v.isFinite { s += v } }; return s * h }
        let p = go(400), q = go(801); if close(p, q, 1e-7), p.isFinite { if !a.isFinite || !b.isFinite { return q }; let r = plain(20_000); if close(q, r, 1e-3) { return q } }
        guard a.isFinite, b.isFinite else { return nil }
        let r = plain(40_000), s = plain(80_000); return close(r, s, 1e-6) ? s : nil
    }
    private static func sum(_ f: Formula, _ x: String, _ a: Double, _ b: Double) -> Double? {
        // Beyond this, adding 1 changes nothing and the count would never end.
        guard abs(a) < 1e9, a == a.rounded(), b.isInfinite || abs(b) < 1e9 else { return nil }
        func upto(_ n: Double) -> Double { var s = 0.0, k = a; while k <= n { s += f.value([x: k]); k += 1 }; return s }
        if b.isFinite { return b - a <= 1_000_000 ? upto(b) : nil }
        // An endless sum: the rest shrinks in a regular way, and three stops show where it goes.
        let s = [4000.0, 8000, 16000, 32000].map { upto(a + $0) }; if close(s[2], s[3], 1e-12) { return s[3] }
        func ahead(_ p: Double, _ q: Double, _ r: Double) -> Double { let d = (r - q) - (q - p); return d == 0 ? r : r - (r - q) * (r - q) / d }
        let u = ahead(s[0], s[1], s[2]), v = ahead(s[1], s[2], s[3]); return close(u, v, 1e-6) ? v : nil
    }
    private static func limit(_ f: Formula, _ x: String, _ to: Double, _ side: String?) -> Double? {
        // Closer and closer, but not so close that rounding takes over: the calmest stretch counts.
        func from(_ s: Double) -> Double? {
            let v = (4...24).map { k -> Double in let h = pow(2, Double(k)); return f.value([x: to.isInfinite ? (to > 0 ? h : -h) : to + s / h]) }
            var best: (Double, Double)?
            for i in 1..<v.count - 1 where v[i - 1].isFinite && v[i].isFinite && v[i + 1].isFinite {
                let r = 2 * v[i + 1] - v[i], q = 2 * v[i] - v[i - 1], d = abs(r - q); if best == nil || d < best!.1 { best = (r, d) } }
            guard let best, best.1 <= 1e-5 * max(1, abs(best.0)) else { return nil }; return best.0
        }
        if to.isInfinite { return from(1) }
        if side == "right" { return from(1) }; if side == "left" { return from(-1) }
        guard let p = from(1) else { return from(-1) }; guard let q = from(-1) else { return p }; return close(p, q, 1e-4) ? (p + q) / 2 : nil
    }
}
