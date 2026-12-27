import CoreGraphics
import Foundation

/// Remembers what lit up on a page, and in which order, such as the buttons of a memory game or the keys of a lesson. Fed with frames, asked at the end. No model.
struct Recall {
    /// Small fields of the page with their mean colour, so that a frame costs little to keep.
    private struct Look { let at: Double, cells: [UInt8] }
    private let page: ReflexFrame.Box, cell: Int, across: Int, down: Int
    private var looks: [Look] = []
    private(set) var changed = 0.0
    static let most = 900

    init(_ f: ReflexFrame, page r: CGRect) {
        page = f.box(r); cell = max(4, max(page.x1 - page.x0, page.y1 - page.y0) / 120)
        across = max(1, (page.x1 - page.x0) / cell); down = max(1, (page.y1 - page.y0) / cell); add(f)
    }
    mutating func add(_ f: ReflexFrame) {
        guard looks.count < Self.most, f.width >= page.x1, f.height >= page.y1 else { return }
        var c = [UInt8](repeating: 0, count: across * down * 3), k = 0
        for j in 0..<down { for i in 0..<across {
            var r = 0, g = 0, b = 0, n = 0
            for y in stride(from: page.y0 + j * cell, to: page.y0 + (j + 1) * cell, by: 2) { for x in stride(from: page.x0 + i * cell, to: page.x0 + (i + 1) * cell, by: 2) { let p = f.pixels + (y * f.width + x) * 4; r += Int(p[2]); g += Int(p[1]); b += Int(p[0]); n += 1 } }
            c[k] = UInt8(r / n); c[k + 1] = UInt8(g / n); c[k + 2] = UInt8(b / n); k += 3
        } }
        if let l = looks.last, !zip(l.cells, c).contains(where: { abs(Int($0) - Int($1)) > 6 }) { return }
        if !looks.isEmpty { changed = f.shown }
        looks.append(Look(at: f.shown, cells: c))
    }

    struct Flash: Equatable { let box: CGRect, at: Double; var until = 0.0 }
    /// Every lighting up, in order, with its place as shares of the page. `now` is when the watching ended. The same place counts again only after it went dark.
    func flashes(until now: Double) -> [Flash] {
        guard looks.count > 1 else { return [] }
        let last = looks.map(\.at).dropFirst() + [now], held = zip(looks, last).map { max(1, $1 - $0.at) }, n = across * down
        // How a field looks at rest is how it looked for the longest time.
        var rest = looks[0].cells, moves = [Bool](repeating: false, count: n)
        for i in 0..<n {
            func v(_ l: Look, _ k: Int) -> Int { Int(l.cells[i * 3 + k]) }
            func same(_ a: Look, _ b: Look) -> Bool { (0..<3).allSatisfy { abs(v(a, $0) - v(b, $0)) <= 12 } }
            guard looks.contains(where: { !same($0, looks[0]) }) else { continue }
            moves[i] = true; var kinds: [(look: Look, time: Double)] = []
            for (l, t) in zip(looks, held) { if let k = kinds.firstIndex(where: { same($0.look, l) }) { kinds[k].time += t } else { kinds.append((l, t)) } }
            let best = kinds.max { $0.time < $1.time }!.look; for k in 0..<3 { rest[i * 3 + k] = best.cells[i * 3 + k] }
        }
        var out: [Flash] = [], lit: [(box: CGRect, i: Int)] = [], sizes: [CGFloat] = []
        for l in looks {
            let here = patches(l.cells, rest, moves)
            var still: [(box: CGRect, i: Int)] = []
            for b in here {
                if let old = lit.first(where: { Self.same($0.box, b) }) { still.append((b, old.i)) } else { still.append((b, out.count)); out.append(Flash(box: b, at: l.at, until: now)); sizes.append(b.width * b.height) }
            }
            for old in lit where !still.contains(where: { $0.i == old.i }) { out[old.i].until = l.at }
            lit = still
        }
        // A clock or a counter that ticks beside the buttons is much smaller than they are.
        guard let big = sizes.max() else { return [] }
        return out.filter { $0.box.width * $0.box.height > big * 0.2 }
    }
    private static func same(_ a: CGRect, _ b: CGRect) -> Bool { let i = a.intersection(b); return !i.isNull && i.width * i.height > 0.4 * min(a.width * a.height, b.width * b.height) }
    private func patches(_ c: [UInt8], _ rest: [UInt8], _ moves: [Bool]) -> [CGRect] {
        var on = moves.indices.map { i in moves[i] && (0..<3).contains { abs(Int(c[i * 3 + $0]) - Int(rest[i * 3 + $0])) > 20 } }, out: [CGRect] = []
        for s in on.indices where on[s] {
            var todo = [s], x0 = across, x1 = 0, y0 = down, y1 = 0, n = 0; on[s] = false
            while let i = todo.popLast() {
                let x = i % across, y = i / across; n += 1; x0 = min(x0, x); x1 = max(x1, x + 1); y0 = min(y0, y); y1 = max(y1, y + 1)
                for (u, v) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)] where u >= 0 && v >= 0 && u < across && v < down && on[v * across + u] { on[v * across + u] = false; todo.append(v * across + u) }
            }
            // The whole page going dark is no button.
            if n >= 4, x1 - x0 > 1, y1 - y0 > 1, n * 3 < across * down { out.append(CGRect(x: CGFloat(x0) / CGFloat(across), y: CGFloat(y0) / CGFloat(down), width: CGFloat(x1 - x0) / CGFloat(across), height: CGFloat(y1 - y0) / CGFloat(down))) }
        }
        return out
    }
}
