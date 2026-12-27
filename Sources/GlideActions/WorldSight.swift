import Accelerate
import CoreGraphics
import Foundation
import GlideKit

/// A frame made small: enough to tell that the view turns, stands still or fills with lava, and cheap enough to make 20 times a second.
struct WorldLook: Sendable {
    static let w = 160, h = 90, bands = 12
    /// Twelve strips from the sky to the ground, each the mean of four rows.
    var grey: [Float], strips: [Float], lava = 0.0, tint = 0.0, hearts = 0, at = 0.0

    init(_ f: ReflexFrame, hud: Bool = false) {
        let w = Self.w, h = Self.h, fw = f.width, src = f.pixels; var c = [Float](repeating: 0, count: w * Self.bands), hot = 0, seen = 0, red = 0
        let xs = (0..<w).map { min(fw - 1, (2 * $0 + 1) * fw / (2 * w)) * 4 }, gx = w / 5, hx = w * 4 / 5
        grey = [Float](unsafeUninitializedCapacity: w * h) { out, n in
            let o = out.baseAddress!
            xs.withUnsafeBufferPointer { xs in
                for y in 0..<h {
                    let line = src + min(f.height - 1, (2 * y + 1) * f.height / (2 * h)) * fw * 4, to = o + y * w, floor = y >= h * 45 / 100 && y < h * 88 / 100; var x = 0
                    while x < w {
                        let p = line + xs[x], b = Int(p[0]), v = Int(p[1]), r = Int(p[2]); to[x] = Float((r * 77 + v * 151 + b * 28) >> 8); red += r - (v + b) / 2
                        if floor, x >= gx, x < hx { seen += 1; if r > 180, b < 70, v > 50, v < 165, r - v > 50 { hot += 1 } }
                        x += 1
                    }
                    if y >= 12, y < 60 { c.withUnsafeMutableBufferPointer { let k = $0.baseAddress! + (y - 12) / 4 * w; var q: Float = 0.25; vDSP_vsma(to, 1, &q, k, 1, k, 1, vDSP_Length(w)) } }
                }
            }
            n = w * h
        }
        strips = c; lava = Double(hot) / Double(max(1, seen)); tint = Double(red) / Double(w * h); at = f.arrived
        // The row of hearts is small, so its pixels are counted one by one.
        if hud { var n = 0, y = f.height * 78 / 100; while y < f.height { var p = src + (y * fw + fw / 4) * 4; let e = src + (y * fw + fw / 2) * 4; while p < e { if p[2] > 200, p[1] < 70, p[0] < 70 { n += 1 }; p += 4 }; y += 1 }; hearts = n }
    }

    /// How far the view went to the side since `a`, as a share of the width. Positive: things went to the right, so the head turned left. Nil when nothing fits.
    static func shift(_ a: WorldLook, _ b: WorldLook, most: Int = 44) -> Double? {
        // The middle of the new look is searched in the old one, strip by strip. At the sides a wide view is stretched, so they do not count.
        let n = w / 2, from = w / 4, len = vDSP_Length(n), most = min(most, from); var cost = [Float](repeating: 0, count: 2 * most + 1), gap = [Float](repeating: 0, count: n)
        a.strips.withUnsafeBufferPointer { p in b.strips.withUnsafeBufferPointer { q in
            for s in -most...most { for k in 0..<bands { var d: Float = 0; vDSP_vsub(p.baseAddress! + k * w + from - s, 1, q.baseAddress! + k * w + from, 1, &gap, 1, len); vDSP_meamgv(gap, 1, &d, len); cost[s + most] += d } }
        } }
        let i = cost.indices.min { cost[$0] < cost[$1] }!, mean = cost.reduce(0, +) / Float(cost.count); guard mean > 4, cost[i] < mean * 0.75 else { return nil }
        var s = Double(i - most)
        if i > 0, i < cost.count - 1 { let l = Double(cost[i - 1]), m = Double(cost[i]), r = Double(cost[i + 1]), k = l - 2 * m + r; if k > 1e-6 { s += 0.5 * (l - r) / k } }
        return s / Double(w)
    }
    /// How much the middle of the view differs, where a block was just put or broken.
    static func differAtMiddle(_ a: WorldLook, _ b: WorldLook) -> Double {
        var d = 0.0, n = 0.0; for y in (h / 2 - 9)..<(h / 2 + 9) { for x in (w / 2 - 10)..<(w / 2 + 10) { d += Double(abs(a.grey[y * w + x] - b.grey[y * w + x])); n += 1 } }; return d / n
    }
    /// How much two looks differ, without the hand and the bar at the bottom.
    static func differ(_ a: WorldLook, _ b: WorldLook) -> Double {
let n = vDSP_Length(w * h * 7 / 10); var gap = [Float](repeating: 0, count: Int(n)), d: Float = 0; vDSP_vsub(a.grey, 1, b.grey, 1, &gap, 1, n); vDSP_meamgv(gap, 1, &d, n); return Double(d)
    }
}

/// Follows one place of a picture through the looks that came after it, so that an answer that took two seconds still points at the right thing.
struct WorldTrack {
    private static let half = 7, side = 15
    private var patch = [Float](repeating: 0, count: 225); private(set) var at: CGPoint, sure = 1.0
    init(_ look: WorldLook, at p: CGPoint) {
        at = p; let cx = Self.x(p.x), cy = Self.y(p.y), n = Self.side
        for r in 0..<n { for c in 0..<n { patch[r * n + c] = look.grey[(cy - Self.half + r) * WorldLook.w + cx - Self.half + c] } }
        var m: Float = 0, s: Float = 0; vDSP_meanv(patch, 1, &m, 225); m = -m; vDSP_vsadd(patch, 1, &m, &patch, 1, 225); vDSP_svesq(patch, 1, &s, 225); s = s > 1 ? 1 / sqrt(s) : 0; vDSP_vsmul(patch, 1, &s, &patch, 1, 225)
    }
    /// Never so near the edge that the patch hangs over it.
    private static func x(_ v: CGFloat) -> Int { max(half, min(WorldLook.w - half - 1, Int(v * CGFloat(WorldLook.w)))) }
    private static func y(_ v: CGFloat) -> Int { max(half, min(WorldLook.h - half - 1, Int(v * CGFloat(WorldLook.h)))) }
    /// It should be there now, after a turn that was worked out.
    mutating func expect(_ p: CGPoint) { at = p }
    /// - Parameter moved: how far the whole view went meanwhile, as a share of the width.
    mutating func follow(_ l: WorldLook, moved: Double, reach: Int = 9, tall: Int = 4) {
        at.x += moved; guard (0...1).contains(at.x) else { sure = 0; return }
        let cx = Self.x(at.x), cy = Self.y(at.y), n = Self.side, w = WorldLook.w; var best: Float = -1, bx = cx, by = cy
        l.grey.withUnsafeBufferPointer { g in patch.withUnsafeBufferPointer { p in
            for y in max(Self.half, cy - tall)...min(WorldLook.h - Self.half - 1, cy + tall) { for x in max(Self.half, cx - reach)...min(w - Self.half - 1, cx + reach) {
                var dot: Float = 0, sum: Float = 0, sq: Float = 0; let o = g.baseAddress! + (y - Self.half) * w + x - Self.half
                for r in 0..<n { var a: Float = 0, b: Float = 0, c: Float = 0; vDSP_dotpr(o + r * w, 1, p.baseAddress! + r * n, 1, &a, 15); vDSP_sve(o + r * w, 1, &b, 15); vDSP_svesq(o + r * w, 1, &c, 15); dot += a; sum += b; sq += c }
                let s = dot / sqrt(max(1, sq - sum * sum / 225)) - Float(abs(x - cx) + abs(y - cy)) * 0.004; if s > best { best = s; bx = x; by = y }
            } }
        } }
        sure = Double(best); if best > 0.6 { at = CGPoint(x: (Double(bx) + 0.5) / Double(w), y: (Double(by) + 0.5) / Double(WorldLook.h)) }
    }
}

/// Looks at every frame that comes and raises the alarm by itself, without waiting for the loop.
final class WorldEye: @unchecked Sendable {
    private let lock = NSLock(), hud: Bool, alarm: @Sendable (String, Double) -> Void
    private var frame: ReflexFrame?, last: WorldLook?, past: [WorldLook] = [], full = 0, lost = 0, calm = 0.0, _travel = 0.0, _on = false, closed = false
    var looks = 0
    /// - Parameter alarm: what is wrong, and when the frame that showed it arrived.
    init(hud: Bool, alarm: @escaping @Sendable (String, Double) -> Void) { self.hud = hud; self.alarm = alarm }
    /// Off while commands are typed or lines are drawn: a new wall may be as orange as lava.
    var watches: Bool { get { lock.withLock { _on } } set { lock.withLock { _on = newValue; full = 0; lost = 0 } } }
    var newest: (frame: ReflexFrame, look: WorldLook)? { lock.withLock { frame.flatMap { f in last.map { (f, $0) } } } }
    /// How far the view has gone to the side since the start, in widths.
    var travel: Double { lock.withLock { _travel } }
    func close() { lock.withLock { closed = true; frame = nil } }

    func take(_ f: ReflexFrame) {
        if lock.withLock({ closed || last.map { f.arrived - $0.at < 33 } ?? false }) { return }      // thirty a second are plenty
        let l = WorldLook(f, hud: hud); var what: String?
        lock.withLock {
            guard !closed else { return }
            if let p = last, let s = WorldLook.shift(p, l) { _travel += s }
            if _on {
                if l.lava > 0.2 { what = "lava" }
                // Half a heart less, in two looks one after the other. The row is there as soon as the game is.
                if hud, l.hearts >= 12 { if full == 0 { full = l.hearts }; if Double(l.hearts) < Double(full) * 0.96 { lost += 1; if lost >= 2 { what = "hurt" } } else { lost = 0; full = max(full, l.hearts) } }
                if let p = past.first(where: { l.at - $0.at < 300 }), l.tint - p.tint > 35 { what = "hurt" }
            }
            frame = f; last = l; looks += 1; past.append(l); if past.count > 40 { past.removeFirst() }
        }
        if let what { alarm(what, f.arrived) }
    }
    /// Whether the view has stood still for so many milliseconds. macOS sends no frame at all for a picture that does not change.
    func isStill(_ ms: Double) -> Bool {
        lock.withLock { guard let l = last else { return false }; let now = reflexNow(); if now - l.at > ms { return now - l.at > ms + 700 }      // a busy Mac also sends none for a moment
            guard let o = past.last(where: { now - $0.at >= ms }) else { return false }; return WorldLook.differ(o, l) < 1.0 }
    }
}
