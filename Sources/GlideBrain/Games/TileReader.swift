import CoreGraphics
import CoreText
import Foundation
import GlideKit

/// Reads the tiles of a 2048 board out of a picture, whatever its colours and its lettering. No network and no AI.
/// A number is compared as a whole with the same number in several fonts. What the rules of the game have proved is remembered, so the page's own lettering is known after a few moves.
final class TileReader {
    enum Look: Equatable { case empty, tile(Int), unclear }
    static let wide = 36, high = 16
    struct Shape { let bits: [Float], ratio: Double, sum: Float }
    struct Cell { let ground: UInt32, shape: Shape? }
    private static let fonts = ["Arial-BoldMT", "Helvetica-Bold", "HelveticaNeue-Medium", "Verdana-Bold", "AvenirNext-Bold", "Futura-Medium", "Georgia-Bold", "TimesNewRomanPS-BoldMT", "ArialRoundedMTBold", "Menlo-Bold", "Avenir-Black", "Arial-Black"]
    private static let models: [(n: Int, shape: Shape)] = (1...16).flatMap { p in fonts.compactMap { f in drawn("\(1 << p)", f).map { (1 << p, $0) } } }
    /// Draws the numbers once, on a thread of its own: the system's font service can keep a thread waiting, and the threads of running jobs are few.
    static func ready() async { await withCheckedContinuation { c in DispatchQueue.global(qos: .userInitiated).async { _ = models.count; c.resume() } } }
    private var learned: [(n: Int, shape: Shape, ground: UInt32)] = []
    /// The colour of a free cell, once one was seen.
    private(set) var free: UInt32?
    func forget() { learned = []; free = nil }

    private static func drawn(_ t: String, _ font: String) -> Shape? {
        let w = 260, h = 90; var px = [UInt8](repeating: 0, count: w * h)
        let ok = px.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            let l = CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(font as CFString, 50, nil), NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)]))
            c.textPosition = CGPoint(x: 20, y: 25); CTLineDraw(l, c); return true
        }
        return ok ? shape(w, h) { x, y in Float(px[y * w + x]) / 255 } : nil
    }
    /// What is drawn, cut out and brought to one size.
    private static func shape(_ w: Int, _ h: Int, _ ink: (Int, Int) -> Float) -> Shape? {
        var x0 = w, x1 = -1, y0 = h, y1 = -1
        for y in 0..<h { for x in 0..<w where ink(x, y) > 0.5 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        guard x1 > x0, y1 - y0 >= 5 else { return nil }
        let bw = Double(x1 - x0 + 1), bh = Double(y1 - y0 + 1); var out = [Float](repeating: 0, count: wide * high), sum: Float = 0
        for j in 0..<high { for i in 0..<wide {
            var s: Float = 0
            for b in 0..<3 { for a in 0..<3 { s += ink(min(x1, x0 + Int((Double(i) + (Double(a) + 0.5) / 3) * bw / Double(wide))), min(y1, y0 + Int((Double(j) + (Double(b) + 0.5) / 3) * bh / Double(high)))) } }
            out[j * wide + i] = s / 9; sum += s / 9
        } }
        return Shape(bits: out, ratio: bw / bh, sum: sum)
    }
    /// 0 for the same, 1 for nothing in common.
    static func differ(_ a: Shape, _ b: Shape) -> Double {
        let r = abs(log(a.ratio / b.ratio)); guard r < 0.5 else { return 1 }
        var d: Float = 0; for i in a.bits.indices { d += abs(a.bits[i] - b.bits[i]) }
        return Double(d / max(1, a.sum + b.sum)) + r * 0.45
    }

    /// One cell. Nil when its rim has several colours: a tile is still on its way, or something lies over it.
    static func cell(_ p: GamePicture, _ r: CGRect) -> Cell? {
        let kx = CGFloat(p.width) / p.frame.width, ky = CGFloat(p.height) / p.frame.height
        let x0 = Int(((r.minX - p.frame.minX) * kx).rounded(.up)), x1 = Int((r.maxX - p.frame.minX) * kx), y0 = Int(((r.minY - p.frame.minY) * ky).rounded(.up)), y1 = Int((r.maxY - p.frame.minY) * ky), w = x1 - x0, h = y1 - y0
        guard x0 >= 0, y0 >= 0, x1 <= p.width, y1 <= p.height, w > 16, h > 16 else { return nil }
        func at(_ x: Double, _ y: Double) -> UInt32 { p.pixels[(y0 + min(h - 1, Int(y * Double(h)))) * p.width + x0 + min(w - 1, Int(x * Double(w)))] }
        // All around, close to the edge and away from the rounded corners.
        var rim: [UInt32] = []; for t in [0.16, 0.33, 0.5, 0.67, 0.84] { rim += [at(t, 0.055), at(t, 0.945), at(0.055, t), at(0.945, t)] }
        var ground = rim.min { a, b in rim.reduce(0) { $0 + GamePicture.far($1, a) } < rim.reduce(0) { $0 + GamePicture.far($1, b) } }!, shade: ((Double) -> UInt32)?
        if rim.contains(where: { GamePicture.far($0, ground) > 14 }) {
            // High tiles are often shaded from top to bottom. Both sides then show the same in every row, and it changes little by little. An edge that crosses the cell does not.
            let n = 17, step = 0.89 / Double(n - 1), rows = (0..<n).map { (at(0.055, 0.055 + Double($0) * step), at(0.945, 0.055 + Double($0) * step)) }
            guard rows[1..<(n - 1)].allSatisfy({ GamePicture.far($0.0, $0.1) <= 14 }), (2..<(n - 1)).allSatisfy({ GamePicture.far(rows[$0].0, rows[$0 - 1].0) <= 26 }) else { return nil }
            func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> UInt32 { ([16, 8, 0] as [UInt32]).reduce(0) { $0 << 8 | UInt32((Double(a >> $1 & 255) * (1 - t) + Double(b >> $1 & 255) * t).rounded()) } }
            let side = rows.map { mix($0.0, $0.1, 0.5) }
            let tone: (Double) -> UInt32 = { y in let k = min(Double(n - 2), max(1, (y - 0.055) / step)), i = min(n - 3, Int(k)); return mix(side[i], side[i + 1], k - Double(i)) }
            guard [0.16, 0.33, 0.5, 0.67, 0.84].allSatisfy({ GamePicture.far(at($0, 0.11), tone(0.11)) <= 20 && GamePicture.far(at($0, 0.89), tone(0.89)) <= 20 }) else { return nil }
            shade = tone; ground = tone(0.5)
        }
        let mx = max(2, w * 7 / 100), my = max(2, h * 7 / 100), iw = w - 2 * mx, ih = h - 2 * my; var most = 0, far = [Int](repeating: 0, count: iw * ih)
        for y in 0..<ih { let g = shade?(Double(my + y) / Double(h)) ?? ground; for x in 0..<iw { let d = GamePicture.far(p.pixels[(y0 + my + y) * p.width + x0 + mx + x], g); far[y * iw + x] = d; most = max(most, d) } }
        guard most > 26 else { return Cell(ground: ground, shape: nil) }
        let k = Float(most), s = shape(iw, ih) { x, y in Float(far[y * iw + x]) / k }
        return Cell(ground: ground, shape: s ?? Shape(bits: [Float](repeating: 0, count: wide * high), ratio: 99, sum: 0))
    }
    func look(_ c: Cell?) -> Look {
        guard let c else { return .unclear }
        guard let s = c.shape else { return free.map { GamePicture.far($0, c.ground) < 12 } ?? true ? .empty : .unclear }
        if let free, GamePicture.far(free, c.ground) < 5 { return .unclear }      // a tile that is still growing
        var best: [Int: Double] = [:]
        for m in learned { let d = Self.differ(m.shape, s) - (GamePicture.far(m.ground, c.ground) < 8 ? 0.05 : 0); if d < best[m.n] ?? 9 { best[m.n] = d } }
        if let b = best.min(by: { $0.value < $1.value }), b.value < 0.06, best.allSatisfy({ $0.key == b.key || $0.value > b.value + 0.04 }) { return .tile(b.key) }
        for m in Self.models { let d = Self.differ(m.shape, s); if d < best[m.n] ?? 9 { best[m.n] = d } }
        let order = best.sorted { $0.value < $1.value }
        guard let a = order.first, a.value < 0.34, order.count < 2 || order[1].value - a.value > 0.035 else { return .unclear }
        return .tile(a.key)
    }
    /// The rules leave only 2 and 4 for a new tile. In an unusual lettering that is enough to tell it.
    func new(_ c: Cell?) -> Int? {
        guard let s = c?.shape, s.sum > 0, free.map({ GamePicture.far($0, c!.ground) >= 5 }) ?? true else { return nil }
        // The colour tells a 2 from a 4 as soon as one of them is known.
        let near = learned.filter { GamePicture.far($0.ground, c!.ground) < 4 }.map(\.n), known = Set(learned.map(\.n)).intersection([2, 4])
        if let n = near.first(where: { $0 == 2 || $0 == 4 }) { return n }
        if near.isEmpty, known.count == 1 { return 6 - known.first! }
        func d(_ n: Int) -> Double { min(learned.filter { $0.n == n }.map { Self.differ($0.shape, s) }.min() ?? 1, Self.models.filter { $0.n == n }.map { Self.differ($0.shape, s) }.min() ?? 1) }
        let a = d(2), b = d(4); return min(a, b) < 0.5 && abs(a - b) > 0.03 ? (a < b ? 2 : 4) : nil
    }
    func cells(_ p: GamePicture, _ l: Lattice) -> [Cell?] {
        let c = (0..<16).map { Self.cell(p, l.cell($0)) }
        if free == nil, let e = c.compactMap({ $0 }).first(where: { $0.shape == nil }) { free = e.ground }
        return c
    }
    /// What these cells show was proved by the move that led to them.
    func learn(_ c: [Cell?], _ tiles: [Int]) {
        for (c, n) in zip(c, tiles) { guard let c else { continue }
            guard n > 0 else { if c.shape == nil { free = c.ground }; continue }
            guard let s = c.shape, s.sum > 0 else { continue }; let same = learned.filter { $0.n == n }
            if same.count < 6, !same.contains(where: { Self.differ($0.shape, s) < 0.03 && GamePicture.far($0.ground, c.ground) < 8 }) { learned.append((n, s, c.ground)) }
        }
    }
    /// Whether two pictures of the board show the same, and nothing moves any more.
    static func isStill(_ a: [Cell?], _ b: [Cell?]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { x, y in
            guard let x, let y, GamePicture.far(x.ground, y.ground) < 5, (x.shape == nil) == (y.shape == nil) else { return false }
            guard let p = x.shape, let q = y.shape else { return true }; return differ(p, q) < 0.03
        }
    }
}
