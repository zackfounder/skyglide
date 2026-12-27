import Foundation

/// Minesweeper: works out which covered cells are certainly free, and when none is, which is the least likely to hold a mine.
struct Mines {
    /// 0 to 8 for an open cell, covered below zero. Row by row.
    static let covered = -1
    let wide: Int, high: Int, mines: Int?
    init(wide: Int, high: Int, mines: Int? = nil) { self.wide = wide; self.high = high; self.mines = mines }

    func around(_ i: Int) -> [Int] {
        let x = i % wide, y = i / wide; var o: [Int] = []
        for b in max(0, y - 1)...min(high - 1, y + 1) { for a in max(0, x - 1)...min(wide - 1, x + 1) where b * wide + a != i { o.append(b * wide + a) } }
        return o
    }
    /// Cells to open now. `sure` false: only one, a guess, with its chance of being a mine. Nil when the numbers contradict each other, so the page was read wrong.
    func next(_ cells: [Int]) -> (open: [Int], sure: Bool, risk: Double)? {
        guard cells.count == wide * high else { return nil }
        let hidden = cells.indices.filter { cells[$0] < 0 }; guard !hidden.isEmpty else { return ([], true, 0) }
        if hidden.count == cells.count { return ([(high / 2) * wide + wide / 2], false, Double(mines ?? cells.count / 6) / Double(cells.count)) }
        // Every number says how many mines lie in a set of covered cells.
        var rules: [(cells: Set<Int>, n: Int)] = []
        for i in cells.indices where cells[i] >= 0 { let c = around(i).filter { cells[$0] < 0 }; if c.count < cells[i] { return nil }; if !c.isEmpty { rules.append((Set(c), cells[i])) } }
        var free: Set<Int> = [], bad: Set<Int> = [], changed = true
        while changed {
            changed = false; var next: [(cells: Set<Int>, n: Int)] = []
            for r in rules {
                let c = r.cells.subtracting(free).subtracting(bad), n = r.n - r.cells.intersection(bad).count
                if n < 0 || n > c.count { return nil }
                if c.isEmpty { continue }
                if n == 0 { free.formUnion(c); changed = true } else if n == c.count { bad.formUnion(c); changed = true } else if !next.contains(where: { $0.cells == c }) { next.append((c, n)) }
            }
            // A set inside another leaves the rest with the rest.
            if !changed, next.count < 400 {
                var more: [(cells: Set<Int>, n: Int)] = []
                for a in next { for b in next where a.cells.count < b.cells.count && a.cells.isSubset(of: b.cells) { let c = b.cells.subtracting(a.cells), n = b.n - a.n; if n < 0 || n > c.count { return nil }; if n == 0 { free.formUnion(c); changed = true } else if n == c.count { bad.formUnion(c); changed = true } else if !next.contains(where: { $0.cells == c }), !more.contains(where: { $0.cells == c }) { more.append((c, n)) } } }
                if !changed, !more.isEmpty, next.count + more.count < 160 { next += more; changed = true }
            }
            rules = next
        }
        if !free.isEmpty { return (free.sorted(), true, 0) }

        // Nothing is certain by single rules: count all ways, group by group of cells that share a number.
        let left = mines.map { $0 - bad.count }
        var groups: [(cells: [Int], ways: [Int: (Double, [Double])])] = [], open = Set(rules.flatMap(\.cells))
        while let seed = open.min() {
            var g: Set<Int> = [seed], grown = true
            while grown { grown = false; for r in rules where !r.cells.isDisjoint(with: g) && !r.cells.isSubset(of: g) { g.formUnion(r.cells); grown = true } }
            open.subtract(g)
            guard let w = Self.count(g, rules.filter { !$0.cells.isDisjoint(with: g) }) else { groups = []; break }      // too many ways to count
            if w.ways.isEmpty { return nil }
            groups.append(w)
        }
        let edge = Set(rules.flatMap(\.cells)), far = hidden.filter { !edge.contains($0) && !bad.contains($0) }
        if groups.isEmpty, !edge.isEmpty || far.isEmpty {
            // The easy estimate: the worst number that touches a cell.
            var p: [Int: Double] = [:]; for r in rules { for c in r.cells { p[c] = max(p[c] ?? 0, Double(r.n) / Double(r.cells.count)) } }
            guard let m = p.min(by: { ($0.value, $0.key) < ($1.value, $1.key) }) else { return nil }
            return ([m.key], false, m.value)
        }
        /// How many ways to lay k mines in the cells that touch no number, against the other counts. Without a known total every cell counts one to five.
        func weight(_ k: Int) -> Double { guard let left else { return pow(0.2, Double(k)) }; let r = left - k; return r < 0 || r > far.count ? -.infinity : lgamma(Double(far.count + 1)) - lgamma(Double(r + 1)) - lgamma(Double(far.count - r + 1)) }
        func join(_ a: [Int: Double], _ b: [Int: Double]) -> [Int: Double] { var o: [Int: Double] = [:]; for (i, x) in a { for (j, y) in b { o[i + j, default: 0] += x * y } }; return o }
        var front: [[Int: Double]] = [[0: 1]], back: [[Int: Double]] = [[0: 1]]; let sums = groups.map { $0.ways.mapValues(\.0) }
        for s in sums { front.append(join(front.last!, s)) }; for s in sums.reversed() { back.append(join(back.last!, s)) }
        let all = front.last!, scale = left == nil ? 0 : all.keys.map(weight).max() ?? 0
        func factor(_ k: Int) -> Double { left == nil ? weight(k) : exp(weight(k) - scale) }
        let total = all.reduce(0) { $0 + $1.value * factor($1.key) }; guard total > 0, total.isFinite else { return nil }
        var p: [Int: Double] = [:]
        for (i, g) in groups.enumerated() {
            let others = join(front[i], back[groups.count - 1 - i])
            for (j, c) in g.cells.enumerated() { var s = 0.0; for (k, w) in g.ways { for (o, x) in others { s += w.1[j] * x * factor(k + o) } }; p[c] = s / total }
        }
        let zero = p.filter { $0.value < 1e-9 }.map(\.key); if !zero.isEmpty { return (zero.sorted(), true, 0) }
        if !far.isEmpty {
            var q = 0.2
            if let l = left { var s = 0.0; for (k, x) in all { s += x * factor(k) * Double(l - k) }; q = s / total / Double(far.count) }
            if q < 1e-9 { return (far, true, 0) }
            // Corners open the most ground for the least risk.
            let c = far.min { around($0).count < around($1).count }!; p[c] = q
        }
        // Of equal risks, the cell that tells most: next to many numbers.
        guard let low = p.values.min(), let m = p.filter({ $0.value < low + 0.005 }).keys.max(by: { (around($0).filter { cells[$0] >= 0 }.count, -$0) < (around($1).filter { cells[$0] >= 0 }.count, -$1) }) else { return nil }
        return ([m], false, p[m]!)
    }
    /// All layouts of one group: for each number of mines how many there are, and in how many each cell is one.
    private static func count(_ g: Set<Int>, _ rules: [(cells: Set<Int>, n: Int)]) -> (cells: [Int], ways: [Int: (Double, [Double])])? {
        // Neighbours in the order after each other, so a wrong start is noticed early.
        var order: [Int] = [], rest = g
        var line = rules.sorted { $0.cells.min()! < $1.cells.min()! }
        while !line.isEmpty { let i = line.indices.max { a, b in line[a].cells.intersection(order).count < line[b].cells.intersection(order).count }!; for c in line.remove(at: i).cells.sorted() where rest.remove(c) != nil { order.append(c) } }
        let at = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) }); var of = [[Int]](repeating: [], count: order.count), need = rules.map(\.n), open = rules.map(\.cells.count)
        for (i, r) in rules.enumerated() { for c in r.cells { of[at[c]!].append(i) } }
        var ways: [Int: (Double, [Double])] = [:], set: [Int] = [], budget = 400_000
        func go(_ i: Int) {
            budget -= 1; if budget < 0 { return }
            if i == order.count { var w = ways[set.count] ?? (0, [Double](repeating: 0, count: order.count)); w.0 += 1; for s in set { w.1[s] += 1 }; ways[set.count] = w; return }
            for mine in [0, 1] {
                var ok = true
                for r in of[i] { need[r] -= mine; open[r] -= 1; if need[r] < 0 || need[r] > open[r] { ok = false } }
                if ok { if mine == 1 { set.append(i) }; go(i + 1); if mine == 1 { set.removeLast() } }
                for r in of[i] { need[r] += mine; open[r] += 1 }
            }
        }
        go(0); return budget < 0 ? nil : (order, ways)
    }
}
