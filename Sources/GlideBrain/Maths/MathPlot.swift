import Foundation

/// Graphs and figures for the page. Every point is worked out here; the page only joins them.
enum MathPlot {
    private static func block(_ o: [String: Any]) -> String { PageProgress.json(o) }
    private static func r(_ v: Double) -> Double { v == 0 ? 0 : abs(v) > 1e12 ? v : (v * 1e5).rounded() / 1e5 }

    /// Where a curve crosses zero in this stretch, found by looking and then by halving. A jump over zero, as in 1/x, is no crossing.
    static func zeros(_ f: Formula, _ x: String, _ a: Double, _ b: Double, steps: Int = 4000) -> [Double] {
        guard a < b, a.isFinite, b.isFinite else { return [] }
        func at(_ t: Double) -> Double { f.value([x: t]) }
        var out: [Double] = [], p = a, u = at(a), w = Double.nan, big = 1e-9
        func add(_ z: Double) { if !out.contains(where: { abs($0 - z) < max(1e-6, (b - a) * 1e-6) }) { out.append(z) } }
        for i in 0...steps {
            let t = i == steps ? b : a + (b - a) * Double(i) / Double(steps), v = at(t); if v.isFinite { big = max(big, min(1e6, abs(v))) }
            if v == 0 { add(t) } else if i > 0, u.isFinite, v.isFinite, u != 0, (u < 0) != (v < 0) {
                var l = p, h = t, lv = u; for _ in 0..<80 { let m = (l + h) / 2, k = at(m); if k == 0 || !k.isFinite { l = m; h = m; break }; if (k < 0) == (lv < 0) { l = m; lv = k } else { h = m } }
                let z = (l + h) / 2; if abs(at(z)) < 1e-6 * max(1, abs(u), abs(v)) { add(z) }
            } else if i > 1, u.isFinite, v.isFinite, w.isFinite, abs(u) <= abs(w), abs(u) <= abs(v), u != 0 {
                // It may only touch zero there, as x² does.
                var l = p - (b - a) / Double(steps), h = t; for _ in 0..<100 { let m1 = l + (h - l) / 3, m2 = h - (h - l) / 3; if abs(at(m1)) < abs(at(m2)) { h = m2 } else { l = m1 } }
                let z = (l + h) / 2; if abs(at(z)) < 1e-10 * max(1, abs(w), abs(v)) { add(abs(z - z.rounded()) < 1e-6 && abs(at(z.rounded())) <= abs(at(z)) ? z.rounded() : z) }
            }
            w = u; p = t; u = v
        }
        return out.sorted()
    }

    /// Up to three curves. `around`: places that must be in the picture.
    static func curves(_ all: [(String, Formula)], _ x: String, around: [Double], marks: [(Double, Double, String)], title: String, area: (Double, Double)? = nil, span: (Double, Double)? = nil, note: String = "") -> String? {
        // JSON holds no infinity, and writing one ends the program.
        let marks = marks.filter { $0.0.isFinite && $0.1.isFinite && abs($0.0) < 1e12 && abs($0.1) < 1e12 }, around = around.filter(\.isFinite), area = area.flatMap { $0.0.isFinite && $0.1.isFinite ? $0 : nil }
        var a: Double, b: Double
        if let span, span.0 < span.1 { (a, b) = span } else if let lo = around.min(), let hi = around.max() { let w = max(hi - lo, abs(hi) * 0.2, 2); a = lo - w * 0.6; b = hi + w * 0.6 } else { (a, b) = (-5, 5) }
        guard a.isFinite, b.isFinite, abs(a) < 1e9, abs(b) < 1e9 else { return nil }
        let n = 240, xs = (0...n).map { a + (b - a) * Double($0) / Double(n) }, ys = all.prefix(3).map { f in xs.map { f.1.value([x: $0]) } }
        let real = ys.flatMap { $0 }.filter(\.isFinite).sorted(); guard real.count > n / 8 else { return nil }
        // A curve that shoots up near an edge must not flatten the rest: the middle nine tenths decide, when they are much smaller.
        let q = (real[real.count / 20], real[real.count - 1 - real.count / 20]), wide = real.last! - real[0], calm = q.1 - q.0
        var lo = wide > calm * 4 ? q.0 - calm * 0.3 : real[0], hi = wide > calm * 4 ? q.1 + calm * 0.3 : real.last!
        for m in marks { lo = min(lo, m.1); hi = max(hi, m.1) }; lo = min(lo, 0); hi = max(hi, 0)
        if hi - lo < 1e-9 { hi += 1; lo -= 1 }; let room = (hi - lo) * 0.06; if lo < 0 { lo -= room }; hi += room
        guard lo.isFinite, hi.isFinite, (hi - lo).isFinite else { return nil }
        func parts(_ y: [Double]) -> [[[Double]]] {
            var out: [[[Double]]] = [], now: [[Double]] = [], last = Double.nan
            func cut() { if now.count > 1 { out.append(now) }; now = [] }
            for (t, v) in zip(xs, y) {
                if !v.isFinite || v > hi + (hi - lo) || v < lo - (hi - lo) || last.isFinite && abs(v - last) > (hi - lo) * 0.9 { cut(); last = v.isFinite ? v : .nan; if v.isFinite, v <= hi + (hi - lo), v >= lo - (hi - lo) { now.append([r(t), r(v)]) }; continue }
                now.append([r(t), r(v)]); last = v
            }
            cut(); return out
        }
        var o: [String: Any] = ["t": "plot", "title": title, "x": [r(a), r(b)], "y": [r(lo), r(hi)], "xname": x, "curves": zip(all, ys).map { ["name": $0.0.0, "d": parts($0.1)] as [String: Any] },
                                "points": marks.filter { $0.0 >= a && $0.0 <= b && $0.1.isFinite }.prefix(8).map { ["x": r($0.0), "y": r($0.1), "label": $0.2] as [String: Any] }]
        if let area, let f = all.first?.1 { let p = max(a, min(area.0, area.1)), q = min(b, max(area.0, area.1)); if p < q { o["area"] = (0...120).map { p + (q - p) * Double($0) / 120 }.compactMap { t -> [Double]? in let v = f.value([x: t]); return v.isFinite ? [r(t), r(max(lo, min(hi, v)))] : nil } } }
        if !note.isEmpty { o["note"] = note }
        return block(o)
    }

    /// What a model asked for: {"t":"plot","var":"x","from":-3,"to":4,"curves":[{"expr":"x^2","name":"…"}],"points":[[2,4,"…"]],"area":[0,1]}
    static func asked(_ o: [String: Any]) -> String? {
        let x = o["var"] as? String ?? "x", all = (o["curves"] as? [[String: Any]] ?? []).compactMap { c -> (String, Formula)? in (c["expr"] as? String).flatMap { Formula.read($0, long: true) }.flatMap { $0.unknowns.subtracting([x]).isEmpty ? (c["name"] as? String ?? "", $0) : nil } }
        guard !all.isEmpty, let a = MathCheck.number(o["from"]), let b = MathCheck.number(o["to"]), a < b else { return nil }
        let marks = (o["points"] as? [[Any]] ?? []).compactMap { p -> (Double, Double, String)? in guard p.count >= 2, let u = MathCheck.number(p[0]), let v = MathCheck.number(p[1]) else { return nil }; return (u, v, p.count > 2 ? p[2] as? String ?? "" : "") }
        let s = (o["area"] as? [Any])?.compactMap(MathCheck.number)
        return curves(all, x, around: [], marks: marks, title: o["title"] as? String ?? "", area: s?.count == 2 ? (s![0], s![1]) : nil, span: (a, b), note: o["note"] as? String ?? "")
    }
}
