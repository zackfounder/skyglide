import CoreGraphics
import Foundation

/// One picture of one window for a game on it. It stays in memory on this Mac, is looked at once and forgotten.
public struct GamePicture: Sendable {
    public let width: Int, height: Int, pixels: [UInt32]      // 0xRRGGBB
    /// What it covers, in global screen points.
    public let frame: CGRect
    public init(width: Int, height: Int, pixels: [UInt32], frame: CGRect) { self.width = width; self.height = height; self.pixels = pixels; self.frame = frame }
    static let longest: CGFloat = 1600
    public init?(_ i: CGImage, frame: CGRect) {
        let k = min(1, Self.longest / CGFloat(max(i.width, i.height)), max(1, frame.width) * 1.25 / CGFloat(i.width)), w = max(1, Int(CGFloat(i.width) * k)), h = max(1, Int(CGFloat(i.height) * k)); var p = [UInt32](repeating: 0, count: w * h)
        let ok = p.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return false }
            c.interpolationQuality = .medium; c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)); return true
        }
        guard ok else { return nil }
        for i in p.indices { p[i] &= 0xFFFFFF }
        self.init(width: w, height: h, pixels: p, frame: frame)
    }
    var sx: CGFloat { CGFloat(width) / frame.width }
    var sy: CGFloat { CGFloat(height) / frame.height }
    /// The colour at a place on the screen.
    public func at(_ p: CGPoint) -> UInt32? { let x = Int((p.x - frame.minX) * sx), y = Int((p.y - frame.minY) * sy); return x >= 0 && y >= 0 && x < width && y < height ? pixels[y * width + x] : nil }
    @inline(__always) public static func far(_ a: UInt32, _ b: UInt32) -> Int { max(abs(Int(a >> 16 & 255) - Int(b >> 16 & 255)), abs(Int(a >> 8 & 255) - Int(b >> 8 & 255)), abs(Int(a & 255) - Int(b & 255))) }
    public static func light(_ c: UInt32) -> Int { (Int(c >> 16 & 255) * 3 + Int(c >> 8 & 255) * 6 + Int(c & 255)) / 10 }
    public enum Hue: Sendable { case none, red, orange, yellow, green, cyan, blue, purple }
    /// Which colour that is, `none` for white, grey and black.
    public static func hue(_ c: UInt32) -> Hue {
        let r = Double(c >> 16 & 255), g = Double(c >> 8 & 255), b = Double(c & 255), v = max(r, g, b), d = v - min(r, g, b)
        guard v > 40, d / v > 0.22 else { return .none }
        var h = 60 * (v == r ? (g - b) / d : v == g ? 2 + (b - r) / d : 4 + (r - g) / d); if h < 0 { h += 360 }
        switch h { case ..<16, 335...: return .red; case ..<38: return .orange; case ..<70: return .yellow; case ..<165: return .green; case ..<195: return .cyan; case ..<255: return .blue; default: return .purple }
    }

    // MARK: Cells
    /// What a cell looks like: its ground, how much of its middle is something else, and the most common colour of that.
    public struct Cell: Sendable, Equatable { public let ground: UInt32, ink: Double, colour: UInt32, light: Double, middle: UInt32 }
    public func cell(_ r: CGRect) -> Cell? {
        let a = CGPoint(x: r.minX + r.width * 0.12, y: r.minY + r.height * 0.12), b = CGPoint(x: r.maxX - r.width * 0.12, y: r.maxY - r.height * 0.12)
        // Three of the four corners agree on the ground, whatever is written into one of them.
        let c = [a, b, CGPoint(x: a.x, y: b.y), CGPoint(x: b.x, y: a.y)].compactMap(at); guard c.count == 4 else { return nil }
        let ground = c.max { x, y in c.filter { Self.far($0, x) < 14 }.count < c.filter { Self.far($0, y) < 14 }.count }!
        var n = 0, ink = 0, sum = 0, kinds: [UInt32: (n: Int, r: Int, g: Int, b: Int)] = [:]
        let x0 = max(0, Int((r.minX + r.width * 0.16 - frame.minX) * sx)), x1 = min(width, Int((r.maxX - r.width * 0.16 - frame.minX) * sx)), y0 = max(0, Int((r.minY + r.height * 0.16 - frame.minY) * sy)), y1 = min(height, Int((r.maxY - r.height * 0.16 - frame.minY) * sy))
        guard x1 > x0, y1 > y0 else { return nil }
        let step = max(1, min(x1 - x0, y1 - y0) / 28)
        for y in stride(from: y0, to: y1, by: step) { for x in stride(from: x0, to: x1, by: step) {
            let p = pixels[y * width + x]; n += 1; guard Self.far(p, ground) > 38 else { continue }
            ink += 1; sum += Self.light(p); let k = (p >> 5) & 0x070707; var e = kinds[k] ?? (0, 0, 0, 0); e.n += 1; e.r += Int(p >> 16 & 255); e.g += Int(p >> 8 & 255); e.b += Int(p & 255); kinds[k] = e
        } }
        let m = kinds.values.max { $0.n < $1.n }, colour = m.map { UInt32($0.r / $0.n) << 16 | UInt32($0.g / $0.n) << 8 | UInt32($0.b / $0.n) } ?? ground
        return Cell(ground: ground, ink: Double(ink) / Double(n), colour: colour, light: ink == 0 ? 0 : Double(sum) / Double(ink), middle: at(CGPoint(x: r.midX, y: r.midY)) ?? ground)
    }
    /// Eight by eight mean colours, to know a card again.
    public func face(_ r: CGRect, inset: CGFloat = 0.12) -> [UInt32] {
        var out: [UInt32] = []; let q = r.insetBy(dx: r.width * inset, dy: r.height * inset)
        for j in 0..<8 { for i in 0..<8 {
            var s = (0, 0, 0), n = 0
            for b in 0..<4 { for a in 0..<4 { if let c = at(CGPoint(x: q.minX + (CGFloat(i) + (CGFloat(a) + 0.5) / 4) * q.width / 8, y: q.minY + (CGFloat(j) + (CGFloat(b) + 0.5) / 4) * q.height / 8)) { s.0 += Int(c >> 16 & 255); s.1 += Int(c >> 8 & 255); s.2 += Int(c & 255); n += 1 } } }
            n = max(1, n); out.append(UInt32(s.0 / n) << 16 | UInt32(s.1 / n) << 8 | UInt32(s.2 / n))
        } }
        return out
    }
    /// The mean difference of two faces, 0 to 255.
    public static func differ(_ a: [UInt32], _ b: [UInt32]) -> Double { a.count == b.count && !a.isEmpty ? Double(zip(a, b).reduce(0) { $0 + far($1.0, $1.1) }) / Double(a.count) : 255 }

    // MARK: Patches
    public struct Patch: Sendable, Equatable { public let box: CGRect, fill: Double, colour: UInt32 }
    /// Patches of one colour, with their places on the screen. A word or a piece that lies inside a cell does not change its outline.
    /// - Parameter area: only this part of the screen, such as the web page.
    public func patches(in area: CGRect? = nil, least: CGFloat = 9) -> [Patch] {
        struct Run { var x0: Int32, x1: Int32, y: Int32, c: UInt32 }
        let q = (area ?? frame).intersection(frame); guard !q.isNull, q.width > 20, q.height > 20 else { return [] }
        let ax = Int((q.minX - frame.minX) * sx), bx = min(width, Int((q.maxX - frame.minX) * sx)), ay = Int((q.minY - frame.minY) * sy), by = min(height, Int((q.maxY - frame.minY) * sy))
        var runs: [Run] = [], up: [Int32] = []; runs.reserveCapacity(60_000); up.reserveCapacity(60_000)
        func root(_ i: Int32) -> Int32 { var i = i; while up[Int(i)] != i { up[Int(i)] = up[Int(up[Int(i)])]; i = up[Int(i)] }; return i }
        var before = 0..<0, noisy = false
        pixels.withUnsafeBufferPointer { px in
            for y in ay..<by {
                let row = y * width, first = runs.count; var x = ax, at = before.lowerBound
                while x < bx {
                    let c = px[row + x]; var e = x + 1; while e < bx, Self.far(px[row + e], c) <= 5 { e += 1 }
                    if e - x >= 3 {      // soft rims are no patches
                        let n = Int32(runs.count); runs.append(Run(x0: Int32(x), x1: Int32(e), y: Int32(y), c: c)); up.append(n)
                        while at < before.upperBound, Int(runs[at].x1) <= x { at += 1 }
                        var j = at
                        while j < before.upperBound, Int(runs[j].x0) < e { if Self.far(runs[j].c, c) <= 5 { let a = root(Int32(j)), b = root(n); if a != b { up[Int(max(a, b))] = min(a, b) } }; j += 1 }
                    }
                    x = e
                }
                before = first..<runs.count
                if runs.count > 400_000 { noisy = true; return }      // a photo or a film, no board
            }
        }
        if noisy { return [] }
        struct Sum { var x0: Int32, x1: Int32, y0: Int32, y1: Int32, n: Int, c: UInt32, longest: Int32 }
        var sums: [Int32: Sum] = [:]
        for (i, r) in runs.enumerated() {
            let k = root(Int32(i)), w = r.x1 - r.x0
            if var s = sums[k] { s.x0 = min(s.x0, r.x0); s.x1 = max(s.x1, r.x1); s.y1 = r.y + 1; s.n += Int(w); if w > s.longest { s.longest = w; s.c = r.c }; sums[k] = s } else { sums[k] = Sum(x0: r.x0, x1: r.x1, y0: r.y, y1: r.y + 1, n: Int(w), c: r.c, longest: w) }
        }
        return sums.values.compactMap { s in
            let w = CGFloat(s.x1 - s.x0) / sx, h = CGFloat(s.y1 - s.y0) / sy; guard w >= least, h >= least else { return nil }
            return Patch(box: CGRect(x: frame.minX + CGFloat(s.x0) / sx, y: frame.minY + CGFloat(s.y0) / sy, width: w, height: h), fill: Double(s.n) / Double(Int(s.x1 - s.x0) * Int(s.y1 - s.y0)), colour: s.c)
        }.sorted { ($0.box.minY, $0.box.minX) < ($1.box.minY, $1.box.minX) }
    }
}

/// Cells of one size at one distance, in columns and rows.
public struct Lattice: Sendable, Equatable {
    /// The middle of the first cell, and the way to the next.
    public let first: CGPoint, dx: CGFloat, dy: CGFloat, columns: Int, rows: Int, size: CGSize
    public init(first: CGPoint, dx: CGFloat, dy: CGFloat, columns: Int, rows: Int, size: CGSize) { self.first = first; self.dx = dx; self.dy = dy; self.columns = columns; self.rows = rows; self.size = size }
    /// Cells that fill this frame without gaps.
    public init(_ f: CGRect, columns c: Int, rows r: Int) { let s = CGSize(width: f.width / CGFloat(c), height: f.height / CGFloat(r)); self.init(first: CGPoint(x: f.minX + s.width / 2, y: f.minY + s.height / 2), dx: s.width, dy: s.height, columns: c, rows: r, size: s) }
    public var count: Int { columns * rows }
    public func middle(_ i: Int) -> CGPoint { CGPoint(x: first.x + CGFloat(i % columns) * dx, y: first.y + CGFloat(i / columns) * dy) }
    public func cell(_ i: Int) -> CGRect { let m = middle(i); return CGRect(x: m.x - size.width / 2, y: m.y - size.height / 2, width: size.width, height: size.height) }
    public var frame: CGRect { cell(0).union(cell(count - 1)) }
    /// The cell a place belongs to.
    public func index(_ p: CGPoint) -> Int? {
        let x = ((p.x - first.x) / dx).rounded(), y = ((p.y - first.y) / dy).rounded(); guard x >= 0, y >= 0, Int(x) < columns, Int(y) < rows else { return nil }
        return abs(p.x - first.x - x * dx) < 0.42 * dx && abs(p.y - first.y - y * dy) < 0.42 * dy ? Int(y) * columns + Int(x) : nil
    }

    /// Every regular arrangement among these boxes, the largest first.
    public static func all(_ boxes: [CGRect]) -> [Lattice] {
        var rest = boxes.filter { $0.width >= 8 && $0.height >= 8 && $0.width < 3 * $0.height && $0.height < 3 * $0.width }.sorted { $0.width * $0.height < $1.width * $1.height }, out: [Lattice] = []
        while let s = rest.first {
            // Lines between boxes can be thicker here and there, so sizes differ a little.
            let w = s.width * 1.16 + 1, h = s.height * 1.16 + 1, group = rest.filter { $0.width >= s.width * 0.86 - 1 && $0.height >= s.height * 0.86 - 1 && $0.width <= w && $0.height <= h }
            let used = Set(group.map(Key.init)); rest.removeAll { used.contains(Key($0)) }
            if group.count >= 6, group.count <= 1200 { out += fit(group) }
        }
        return out.sorted { $0.count > $1.count }
    }
    private struct Key: Hashable { let x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat; init(_ r: CGRect) { x = r.minX; y = r.minY; w = r.width; h = r.height } }
    /// The distance that comes back most often between neighbours.
    private static func pitch(_ v: [CGFloat]) -> CGFloat? {
        let s = v.sorted(); guard !s.isEmpty else { return nil }
        var best = (n: 0, at: s[0]); for a in s { let near = s.filter { abs($0 - a) <= max(1.5, a * 0.07) }; if near.count > best.n { best = (near.count, near.reduce(0, +) / CGFloat(near.count)) } }
        return best.at
    }
    private static func fit(_ group: [CGRect]) -> [Lattice] {
        let w = group.map(\.width).sorted()[group.count / 2], h = group.map(\.height).sorted()[group.count / 2]
        let across = group.compactMap { a in group.filter { abs($0.midY - a.midY) < h * 0.3 && $0.midX > a.midX + w * 0.6 }.map { $0.midX - a.midX }.min() }, down = group.compactMap { a in group.filter { abs($0.midX - a.midX) < w * 0.3 && $0.midY > a.midY + h * 0.6 }.map { $0.midY - a.midY }.min() }
        guard let dx = pitch(across), let dy = pitch(down), dx < 2.2 * w, dy < 2.2 * h else { return [] }
        var left = Set(group.indices), out: [Lattice] = []
        while let s = left.min() {
            var at: [Int: (Int, Int)] = [s: (0, 0)], line = [s]; left.remove(s)
            while let i = line.popLast() {
                let a = group[i], (ax, ay) = at[i]!
                for j in left {
                    let b = group[j], x = (b.midX - a.midX) / dx, y = (b.midY - a.midY) / dy, rx = x.rounded(), ry = y.rounded()
                    guard abs(rx) + abs(ry) > 0, abs(rx) + abs(ry) <= 2, abs(x - rx) < 0.14, abs(y - ry) < 0.14 else { continue }
                    at[j] = (ax + Int(rx), ay + Int(ry)); line.append(j); left.remove(j)
                }
            }
            guard at.count >= 6 else { continue }
            let xs = at.values.map(\.0), ys = at.values.map(\.1), x0 = xs.min()!, x1 = xs.max()!, y0 = ys.min()!, y1 = ys.max()!, c = x1 - x0 + 1, r = y1 - y0 + 1
            guard c >= 2, r >= 2, at.count * 100 >= c * r * 55 else { continue }
            func mean(_ v: [CGFloat]) -> CGFloat { v.reduce(0, +) / CGFloat(max(1, v.count)) }
            func edge(_ k: Int, _ x: Bool) -> CGFloat { mean(at.filter { (x ? $0.value.0 : $0.value.1) == k }.map { x ? group[$0.key].midX : group[$0.key].midY }) }
            let l = edge(x0, true), t = edge(y0, false)
            out.append(Lattice(first: CGPoint(x: l, y: t), dx: (edge(x1, true) - l) / CGFloat(c - 1), dy: (edge(y1, false) - t) / CGFloat(r - 1), columns: c, rows: r, size: CGSize(width: w, height: h)))
        }
        return out
    }
    /// A board of that many columns and rows in a picture.
    public static func find(_ p: GamePicture, in area: CGRect?, columns: Int, rows: Int) -> Lattice? { all(p.patches(in: area).filter { $0.fill > 0.3 }.map(\.box)).first { $0.columns == columns && $0.rows == rows } }

    /// Three by three cells open to the outside, drawn with two lines down and two across.
    public static func hash(_ p: GamePicture, in area: CGRect?) -> Lattice? {
        for q in p.patches(in: area, least: 60) where q.fill < 0.3 && q.box.width < 1.4 * q.box.height && q.box.height < 1.4 * q.box.width {
            func lined(_ down: Bool) -> [CGFloat] {
                var on: [CGFloat] = []; let n = 90
                for i in 0...n { let t = CGFloat(i) / CGFloat(n); var hit = 0; for j in 1..<24 { let u = CGFloat(j) / 24, c = p.at(CGPoint(x: q.box.minX + (down ? t : u) * q.box.width, y: q.box.minY + (down ? u : t) * q.box.height)); if let c, GamePicture.far(c, q.colour) < 40 { hit += 1 } }; if hit >= 21 { on.append(t) } }
                return on
            }
            let ok = [lined(true), lined(false)].allSatisfy { on in on.contains { abs($0 - 1.0 / 3) < 0.05 } && on.contains { abs($0 - 2.0 / 3) < 0.05 } && on.allSatisfy { abs($0 - 1.0 / 3) < 0.07 || abs($0 - 2.0 / 3) < 0.07 } }
            if ok { let l = Lattice(q.box, columns: 3, rows: 3); return Lattice(first: l.first, dx: l.dx, dy: l.dy, columns: 3, rows: 3, size: CGSize(width: l.dx * 0.86, height: l.dy * 0.86)) }
        }
        return nil
    }
    /// A chess board: eight by eight squares in two colours that take turns.
    public static func chess(_ p: GamePicture, in area: CGRect? = nil) -> CGRect? {
        for l in all(p.patches(in: area).filter { $0.fill > 0.25 }.map(\.box)) where l.columns == 8 && l.rows == 8 && abs(l.dx - l.dy) < 0.06 * l.dx {
            let f = CGRect(x: l.first.x - l.dx / 2, y: l.first.y - l.dy / 2, width: 8 * l.dx, height: 8 * l.dy), b = Lattice(f, columns: 8, rows: 8), g = (0..<64).map { p.cell(b.cell($0)).map { GamePicture.light($0.ground) } ?? 0 }
            func side(_ k: Int) -> Int { (0..<64).filter { ($0 + $0 / 8) % 2 == k }.map { g[$0] }.sorted()[16] }
            let a = side(0), c = side(1), mid = (a + c) / 2; guard abs(a - c) > 16 else { continue }
            // The last move is often shown in another colour, so a few may differ.
            if (0..<64).filter({ (g[$0] > mid) == ((($0 + $0 / 8) % 2 == 0) == (a > c)) }).count >= 58 { return f }
        }
        return nil
    }
}

/// Looks at one window for a game the user asked to play. Nil when a picture is not allowed there, or the permission is missing.
public protocol GameEyes: AnyObject, Sendable { func picture(of app: AppRef, _ s: Snapshot) async -> (picture: GamePicture, page: CGRect)? }
