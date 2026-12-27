import CoreGraphics
import Foundation
import GlideKit

/// Measures things in a picture of the window. A model can say which dot it means, not where its middle is to the pixel: that is counted here.
struct Geometry {
    typealias Box = ReflexFrame.Box
    private let f: ReflexFrame, ground: (r: Int, g: Int, b: Int), whole: Box
    init(_ f: ReflexFrame) { self.f = f; whole = Box(x0: 0, y0: 0, x1: f.width, y1: f.height); ground = Drawer.main(f, whole) ?? (255, 255, 255) }
    /// That part of a window at its full size.
    init?(_ p: WindowPicture, _ area: CGRect) {
        let part = p.pixels(area), w = Int(part.width), h = Int(part.height)
        guard w >= 8, h >= 8, let cut = p.image.cropping(to: part), let c = Self.context(w, h), let d = c.data else { return nil }
        c.interpolationQuality = .none; c.draw(cut, in: CGRect(x: 0, y: 0, width: w, height: h))
        self.init(ReflexFrame(width: w, height: h, shown: 0) { memcpy($0, d, w * h * 4) })
    }
    static func context(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }
    var size: CGSize { CGSize(width: f.width, height: f.height) }

    private func colour(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) { let p = f.pixels + (y * f.width + x) * 4; return (Int(p[2]), Int(p[1]), Int(p[0])) }
    private func isInk(_ x: Int, _ y: Int) -> Bool { Drawer.far(colour(x, y), ground) > 48 }

    /// The commonest colour of the few pixels around a place, so that a soft edge or a stray dot says nothing.
    func ink(_ q: CGPoint) -> String? {
        var n: [UInt32: Int] = [:]
        for y in max(0, Int(q.y) - 4)...min(f.height - 1, max(0, Int(q.y) + 4)) { for x in max(0, Int(q.x) - 4)...min(f.width - 1, max(0, Int(q.x) + 4)) { let c = colour(x, y); n[UInt32(c.r << 16 | c.g << 8 | c.b), default: 0] += 1 } }
        return n.max { ($0.value, $1.key) < ($1.value, $0.key) }.map { String(format: "%06X", $0.key) }
    }

    /// All pixels joined with this one that look like it. Nil when there are more than `most`, or when they run into the edge and may not.
    private func patch(_ x: Int, _ y: Int, within: Int = 60, in b: Box, most: Int, free: Bool = true) -> [(x: Int, y: Int)]? {
        let c = colour(x, y), w = b.x1 - b.x0; var seen = [Bool](repeating: false, count: w * (b.y1 - b.y0)), out = [(x: x, y: y)], i = 0
        seen[(y - b.y0) * w + x - b.x0] = true
        while i < out.count {
            let p = out[i]; i += 1
            if !free, p.x == b.x0 || p.y == b.y0 || p.x == b.x1 - 1 || p.y == b.y1 - 1 { return nil }
            for (u, v) in [(p.x + 1, p.y), (p.x - 1, p.y), (p.x, p.y + 1), (p.x, p.y - 1)] where u >= b.x0 && u < b.x1 && v >= b.y0 && v < b.y1 {
                let k = (v - b.y0) * w + u - b.x0
                if !seen[k], Drawer.far(colour(u, v), c) <= within { seen[k] = true; out.append((u, v)); if out.count > most { return nil } }
            }
        }
        return out
    }
    private static func box(_ p: [(x: Int, y: Int)]) -> CGRect { let x = p.map(\.x), y = p.map(\.y); return CGRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()! + 1, height: y.max()! - y.min()! + 1) }
    /// Drawn pixels nearest to a place, for an aim that is a little off.
    private func near(_ x: Int, _ y: Int, _ reach: Int) -> (x: Int, y: Int)? {
        var best: (x: Int, y: Int)?, least = reach * reach + 1
        for v in max(0, y - reach)...min(f.height - 1, y + reach) { for u in max(0, x - reach)...min(f.width - 1, x + reach) { let d = (u - x) * (u - x) + (v - y) * (v - y); if d < least, isInk(u, v) { least = d; best = (u, v) } } }
        return best
    }

    /// The exact middle of the thing at or close to a place. `whole` is for a figure somebody points into, such as a large circle. Otherwise it is a dot, which may have lines running into it.
    func middle(near q: CGPoint, whole: Bool = false) -> CGPoint? {
        guard q.x >= 0, q.y >= 0, q.x <= size.width, q.y <= size.height else { return nil }
        let x = min(f.width - 1, Int(q.x)), y = min(f.height - 1, Int(q.y)), reach = max(10, min(f.width, f.height) / 24), most = f.width * f.height / 2
        /// Inside an outline: the empty room around the place, when it is closed on all sides.
        func room() -> CGPoint? { guard !isInk(x, y), let p = patch(x, y, in: self.whole, most: most, free: false), case let b = Self.box(p), min(b.width, b.height) >= 12 else { return nil }; return CGPoint(x: b.midX, y: b.midY) }
        if whole, let r = room() { return r }
        guard let s = isInk(x, y) ? (x, y) : near(x, y, reach) else { return whole ? nil : room() }
        guard let p = patch(s.0, s.1, in: self.whole, most: most) else { return nil }
        let b = Self.box(p), fill = Double(p.count) / Double(b.width * b.height), side = b.width / b.height
        if whole || side > 0.8 && side < 1.25 && fill > 0.7 { return CGPoint(x: b.midX, y: b.midY) }
        return thickest(p, s)
    }
    /// A dot with lines in it is one patch. Taken off from its edge layer by layer, the thin lines go first, and the middle of the dot is what is left last.
    private func thickest(_ p: [(x: Int, y: Int)], _ s: (Int, Int)) -> CGPoint? {
        let r = 60, w = 2 * r + 3, ox = s.0 - r - 1, oy = s.1 - r - 1; var on = [Bool](repeating: false, count: w * w)
        for q in p where abs(q.x - s.0) <= r && abs(q.y - s.1) <= r { on[(q.y - oy) * w + q.x - ox] = true }
        var layer = 0
        while true {
            var next = on, left = 0, sx = 0, sy = 0, n = 0
            for v in 1..<w - 1 { for u in 1..<w - 1 where on[v * w + u] {
                let k = v * w + u; n += 1; sx += u; sy += v
                // Across and around in turn, which keeps a round thing round.
                let stays = on[k - 1] && on[k + 1] && on[k - w] && on[k + w] && (layer % 2 == 0 || on[k - w - 1] && on[k - w + 1] && on[k + w - 1] && on[k + w + 1])
                if stays { left += 1 } else { next[k] = false }
            } }
            if left == 0 { return n == 0 ? nil : CGPoint(x: Double(ox) + Double(sx) / Double(n) + 0.5, y: Double(oy) + Double(sy) / Double(n) + 0.5) }
            on = next; layer += 1
        }
    }

    /// Where a figure leads, in pixels. Nil when one of its things cannot be found.
    /// - Parameters:
    ///   - unit: pixels in one point of the screen, the finest step a mouse can take.
    ///   - controls: where buttons and the like lie, in pixels. Where there is a choice of places, none on a control is taken: a click there would press it.
    func place(_ g: Figure, unit: CGFloat = 1, controls: [CGRect] = []) -> CGPoint? {
        let found = (g.kind == .right ? Array(g.points.prefix(2)) : g.points).map { middle(near: $0, whole: g.kind == .center) }
        guard !found.contains(where: { $0 == nil }) else { return nil }
        let p = found.map { $0! }
        func clear(_ q: CGPoint) -> Bool { !controls.contains { $0.insetBy(dx: -4 * unit, dy: -4 * unit).contains(q) } }
        switch g.kind { case .center: return p[0]; case .mid: return Self.mid(p[0], p[1]); case .bisect: return Self.bisect(p[0], p[1], p[2], in: size, unit: unit, free: clear); case .right:
            return Self.right(p[0], p[1], toward: g.points.count > 2 ? g.points[2] : nil, in: size, unit: unit) { guard clear($0) else { return false }; let x = Int($0.x), y = Int($0.y); return x >= 0 && y >= 0 && x < self.f.width && y < self.f.height && !self.isInk(x, y) }
        }
    }
    static func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
    private static func holds(_ p: CGPoint, _ s: CGSize) -> Bool { p.x > s.width * 0.02 && p.y > s.height * 0.02 && p.x < s.width * 0.98 && p.y < s.height * 0.98 }
    /// On the line that halves the angle, between a third and the whole length of its longer side. A mouse stands on whole steps only,
    /// so of all the whole steps along that line the one that halves the angle best is taken, and of equally good ones the furthest.
    static func bisect(_ v: CGPoint, _ a: CGPoint, _ b: CGPoint, in s: CGSize, unit u: CGFloat = 1, free: (CGPoint) -> Bool = { _ in true }) -> CGPoint? {
        let la = hypot(a.x - v.x, a.y - v.y), lb = hypot(b.x - v.x, b.y - v.y); guard la > 1, lb > 1 else { return nil }
        var d = CGPoint(x: (a.x - v.x) / la + (b.x - v.x) / lb, y: (a.y - v.y) / la + (b.y - v.y) / lb), l = hypot(d.x, d.y)
        if l < 1e-6 { d = CGPoint(x: -(a.y - v.y) / la, y: (a.x - v.x) / la); l = 1 }      // a straight line: straight across
        let far = max(la, lb); var best: (p: CGPoint, off: CGFloat)?, any: CGPoint?
        // Two points at a time, because a page shown at twice its size has a pixel of its own only there.
        for n in stride(from: far, through: far * 0.2, by: -u) {
            if n < far * 0.33, best != nil || any != nil { break }
            let q = CGPoint(x: v.x + d.x / l * n, y: v.y + d.y / l * n), p = CGPoint(x: (q.x / u / 2).rounded() * u * 2, y: (q.y / u / 2).rounded() * u * 2)
            if any == nil, holds(q, s), free(q) { any = q }
            guard holds(p, s), free(p), hypot(p.x - v.x, p.y - v.y) > 1 else { continue }
            let off = abs((p.x - v.x) * d.y - (p.y - v.y) * d.x) / l / hypot(p.x - v.x, p.y - v.y)      // the sine of the angle between that step and the line
            if best == nil || off < best!.off - 1e-9 { best = (p, off) }
        }
        return best?.p ?? any
    }
    /// A quarter turn from the first side, on the named side, else where there is more room. Full length if it fits, else a shorter one.
    /// Both ends are put on whole steps first, and only lengths that end on a whole step again are tried before any other: so the angle is exactly right and not nearly.
    static func right(_ v: CGPoint, _ a: CGPoint, toward t: CGPoint?, in s: CGSize, unit u: CGFloat = 1, free: (CGPoint) -> Bool = { _ in true }) -> CGPoint? {
        func step(_ x: CGFloat) -> CGFloat { (x / u).rounded() }
        let o = CGPoint(x: step(v.x), y: step(v.y)), d = CGPoint(x: step(a.x) - o.x, y: step(a.y) - o.y); guard hypot(d.x, d.y) > 1 else { return nil }
        var g = Int(abs(d.x)), r = Int(abs(d.y)); while r != 0 { (g, r) = (r, g % r) }
        // On a page shown at twice its size only every second step is a pixel of its own, so those come first.
        let whole = (1...g).reversed().filter { $0 * 6 >= g }, even = g % 2 == 0 ? whole.filter { $0 % 2 == 0 } : whole
        for k in (even + whole).map({ CGFloat($0) / CGFloat(g) }) + [0.75, 0.5, 0.25] {
            let both = [CGPoint(x: o.x - d.y * k, y: o.y + d.x * k), CGPoint(x: o.x + d.y * k, y: o.y - d.x * k)].map { CGPoint(x: $0.x * u, y: $0.y * u) }
            func room(_ p: CGPoint) -> CGFloat { t.map { -hypot($0.x - p.x, $0.y - p.y) } ?? min(p.x, p.y, s.width - p.x, s.height - p.y) }
            // With a side named, the other side is no answer.
            let ways = t.map { t in both.filter { ($0.x - v.x) * (t.x - v.x) + ($0.y - v.y) * (t.y - v.y) > 0 } } ?? both
            if let p = ways.filter({ holds($0, s) && free($0) }).max(by: { room($0) < room($1) }) { return p }
        }
        return nil
    }
}
