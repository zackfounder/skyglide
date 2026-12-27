import CoreGraphics
import Foundation
import GlideKit

/// Keeps an eye on one of several things that look the same, from the moment it was marked until all of them stand still again.
/// Each thing is followed by its own outline, so two that pass close to each other, or partly over each other, do not change roles.
struct MarkedSight {
    private struct One { var x: Double, y: Double, vx = 0.0, vy = 0.0 }
    private var all: [One] = [], w = 0, h = 0, mask: [Bool] = [], odd: Int?, moving = false, last = 0.0, movedAt = 0.0, turn = 0
    /// Nothing moves for this long before the answer counts: between two moves there is often a short rest.
    static let calm = 600.0
    private static let step = 2

    mutating func reset() { all = []; odd = nil; moving = false; mask = []; turn += 1 }
    /// Whether a mark was seen and is being followed. For tests.
    var follows: Bool { odd != nil }

    mutating func see(_ f: ReflexFrame, _ found: [Blob], _ table: [Bool], now: Double) -> (id: Int, box: CGRect)? {
        if f.shown > last { let dt = last == 0 ? 0 : min(0.2, (f.shown - last) / 1000); last = f.shown; if moving { follow(f, table, dt) } else { settle(f, found) } }
        guard moving, let odd, now - movedAt > Self.calm, all.indices.contains(odd) else { return nil }
        let o = all[odd]; return (turn, f.share(.init(x0: Int(o.x) - w / 2, y0: Int(o.y) - h / 2, x1: Int(o.x) + w / 2, y1: Int(o.y) + h / 2)))
    }

    /// Before they start: which ones there are, and which one looks different for a moment.
    private mutating func settle(_ f: ReflexFrame, _ found: [Blob]) {
        // The largest group of about the same size.
        let group = found.prefix(24).map { a in found.prefix(24).filter { abs($0.w - a.w) * 5 <= a.w && abs($0.h - a.h) * 5 <= a.h } }.max { $0.count < $1.count } ?? []
        let here = group.map { One(x: Double($0.box.x0 + $0.box.x1) / 2, y: Double($0.box.y0 + $0.box.y1) / 2) }
        if here.count == all.count, all.count >= 2, all.allSatisfy({ o in here.contains { hypot($0.x - o.x, $0.y - o.y) < 2.5 } }) {
            mark(f)
        } else if odd != nil { moving = true; movedAt = f.shown; follow(f, Drawer.unlike(Drawer.main(f, .init(x0: 0, y0: 0, x1: f.width, y1: f.height)) ?? (255, 255, 255)), 0.016) }
        else if let b = group.first, here.count >= 2 {
            all = here; w = b.w; h = b.h; mask = []
            let x0 = Int(here[0].x) - w / 2, y0 = Int(here[0].y) - h / 2, ground = Drawer.main(f, .init(x0: 0, y0: 0, x1: f.width, y1: f.height)) ?? (255, 255, 255)
            for y in stride(from: 0, to: h, by: Self.step) { for x in stride(from: 0, to: w, by: Self.step) { let p = f.pixels + (min(f.height - 1, max(0, y0 + y)) * f.width + min(f.width - 1, max(0, x0 + x))) * 4; mask.append(Drawer.far((Int(p[2]), Int(p[1]), Int(p[0])), ground) > 40) } }
            mark(f)      // a still page sends no second picture before the mark is gone
        }
    }
    private mutating func mark(_ f: ReflexFrame) {
        let looks = all.map { o in Self.colour(f, Int(o.x), Int(o.y), max(2, min(w, h) / 6)) }
        for i in looks.indices {
            let rest = looks.indices.filter { $0 != i }.map { looks[$0] }; guard rest.count >= 2 || odd == nil, let r = rest.first else { continue }
            if Drawer.far(looks[i], r) > 40, rest.allSatisfy({ Drawer.far($0, r) <= 25 }) { odd = i; break }
        }
    }
    private static func colour(_ f: ReflexFrame, _ x: Int, _ y: Int, _ r: Int) -> (r: Int, g: Int, b: Int) {
        var a = 0, g = 0, b = 0, n = 0
        for v in stride(from: max(0, y - r), through: min(f.height - 1, y + r), by: 2) { for u in stride(from: max(0, x - r), through: min(f.width - 1, x + r), by: 2) { let p = f.pixels + (v * f.width + u) * 4; a += Int(p[2]); g += Int(p[1]); b += Int(p[0]); n += 1 } }
        return n == 0 ? (0, 0, 0) : (a / n, g / n, b / n)
    }

    private mutating func follow(_ f: ReflexFrame, _ table: [Bool], _ dt: Double) {
        for i in all.indices {
            let o = all[i], px = o.x + o.vx * dt, py = o.y + o.vy * dt, reach = min(Double(max(w, h)), 8 + hypot(o.vx, o.vy) * dt * 0.7)
            var best = (score: -1.0, x: px, y: py)
            func look(_ x: Double, _ y: Double, _ every: Int = 1) { let s = cover(f, table, Int(x) - w / 2, Int(y) - h / 2, every) - hypot(x - px, y - py) * 0.0015; if s > best.score { best = (s, x, y) } }
            // Roughly first, then closer: the whole search has to be over before the next picture comes.
            let stride = reach > 24 ? 6.0 : 3.0, every = max(1, min(w, h) / 24)
            var dy = -reach; while dy <= reach { var dx = -reach; while dx <= reach { look(px + dx, py + dy, every); dx += stride }; dy += stride }
            if stride > 3 { let m = best; for dy in -1...1 { for dx in -1...1 where dx != 0 || dy != 0 { look(m.x + Double(dx) * 3, m.y + Double(dy) * 3, every) } } }
            let c = best; best.score = -1; look(c.x, c.y); for dy in -2...2 { for dx in -2...2 where dx != 0 || dy != 0 { look(c.x + Double(dx), c.y + Double(dy)) } }
            guard best.score > 0.4 else { all[i].x = px; all[i].y = py; continue }      // under another one for a moment
            let went = hypot(best.x - o.x, best.y - o.y); if went > 1.6 { movedAt = f.shown }
            if dt > 0 { all[i].vx = o.vx * 0.4 + (best.x - o.x) / dt * 0.6; all[i].vy = o.vy * 0.4 + (best.y - o.y) / dt * 0.6 }
            all[i].x = best.x; all[i].y = best.y
        }
    }
    /// How much of the outline is filled there, 0 to 1.
    private func cover(_ f: ReflexFrame, _ table: [Bool], _ x0: Int, _ y0: Int, _ every: Int) -> Double {
        var on = 0, all = 0; let cols = (w + Self.step - 1) / Self.step, rows = (h + Self.step - 1) / Self.step
        table.withUnsafeBufferPointer { t in mask.withUnsafeBufferPointer { m in
            var r = every / 2; while r < rows {
                let v = y0 + r * Self.step; var c = every / 2
                while c < cols { let k = r * cols + c; if k < m.count, m[k] { all += 1; let u = x0 + c * Self.step; if v >= 0, v < f.height, u >= 0, u < f.width, t[Drawer.of(f.pixels + (v * f.width + u) * 4)] { on += 1 } }; c += every }
                r += every
            }
        } }
        return all == 0 ? 0 : Double(on) / Double(all)
    }
}
