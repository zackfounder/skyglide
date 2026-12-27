import Foundation

/// 2048 on a field of four by four: looks several moves ahead over every tile that may appear, and picks the slide that keeps most room. No AI call.
/// A tile is its power of two in four bits, the first row in the lowest bits, the first column in the lowest bits of a row.
final class Twenty48: @unchecked Sendable {
    typealias Board = UInt64
    enum Way: Int, CaseIterable, Sendable { case up, down, left, right; var key: String { ["up", "down", "left", "right"][rawValue] } }

    private struct Tables {
        var left = [UInt16](repeating: 0, count: 65_536), right = [UInt16](repeating: 0, count: 65_536), worth = [Float](repeating: 0, count: 65_536)
        init() {
            // Table of powers, so that filling this in takes a moment only.
            let p4 = (0..<16).map { pow(Double($0), 4) }, p35 = (0..<16).map { pow(Double($0), 3.5) }
            for r in 0..<65_536 {
                var t = [r & 15, r >> 4 & 15, r >> 8 & 15, r >> 12 & 15], sum = 0.0, empty = 0, merges = 0, before = 0, run = 0
                for v in t { sum += p35[v]; if v == 0 { empty += 1 } else { if before == v { run += 1 } else if run > 0 { merges += 1 + run; run = 0 }; before = v } }
                if run > 0 { merges += 1 + run }
                var a = 0.0, b = 0.0
                for i in 1..<4 { if t[i - 1] > t[i] { a += p4[t[i - 1]] - p4[t[i]] } else { b += p4[t[i]] - p4[t[i - 1]] } }
                worth[r] = Float(200_000 + 270 * Double(empty) + 700 * Double(merges) - 47 * min(a, b) - 11 * sum)
                // Slide towards the first column. A tile merges once.
                t = Self.slide(t); let l = t[0] | t[1] << 4 | t[2] << 8 | t[3] << 12
                left[r] = UInt16(l); right[Self.turned(r)] = UInt16(Self.turned(l))
            }
        }
        static func turned(_ r: Int) -> Int { r >> 12 | r >> 4 & 0xF0 | r << 4 & 0xF00 | r << 12 & 0xF000 }
        static func slide(_ t: [Int]) -> [Int] {
            var out: [Int] = [], open = false
            for v in t where v != 0 { if open, out.last == v, v < 15 { out[out.count - 1] = v + 1; open = false } else { out.append(v); open = true } }
            return out + [Int](repeating: 0, count: 4 - out.count)
        }
    }
    private static let tables = Tables()
    private static let left = keep(tables.left), right = keep(tables.right), worth = keep(tables.worth)
    private static func keep<T>(_ a: [T]) -> UnsafePointer<T> { let p = UnsafeMutablePointer<T>.allocate(capacity: a.count); p.initialize(from: a, count: a.count); return UnsafePointer(p) }

    static func turn(_ x: Board) -> Board {      // rows become columns
        let a1 = x & 0xF0F0_0F0F_F0F0_0F0F, a2 = x & 0x0000_F0F0_0000_F0F0, a3 = x & 0x0F0F_0000_0F0F_0000
        let a = a1 | a2 << 12 | a3 >> 12, b1 = a & 0xFF00_FF00_00FF_00FF, b2 = a & 0x00FF_00FF_0000_0000, b3 = a & 0x0000_0000_FF00_FF00
        return b1 | b2 >> 24 | b3 << 24
    }
    @inline(__always) private static func rows(_ b: Board, _ t: UnsafePointer<UInt16>) -> Board {
        Board(t[Int(b & 0xFFFF)]) | Board(t[Int(b >> 16 & 0xFFFF)]) << 16 | Board(t[Int(b >> 32 & 0xFFFF)]) << 32 | Board(t[Int(b >> 48)]) << 48
    }
    static func move(_ b: Board, _ w: Way) -> Board {
        switch w { case .left: return rows(b, left); case .right: return rows(b, right); case .up: return turn(rows(turn(b), left)); case .down: return turn(rows(turn(b), right)) }
    }
    static func board(_ v: [Int]) -> Board? {      // 0, 2, 4, 8 and so on, row by row
        guard v.count == 16 else { return nil }
        var b: Board = 0
        for (i, n) in v.enumerated() where n != 0 { guard n >= 2, n <= 32_768, n & (n - 1) == 0 else { return nil }; b |= Board(n.trailingZeroBitCount) << (4 * i) }
        return b
    }
    static func tiles(_ b: Board) -> [Int] { (0..<16).map { let v = Int(b >> (4 * $0) & 15); return v == 0 ? 0 : 1 << v } }
    static func empty(_ b: Board) -> Int { var x = b, n = 0; for _ in 0..<16 { if x & 15 == 0 { n += 1 }; x >>= 4 }; return n }
    /// The points of one slide: what the tiles that came together are worth.
    static func gain(_ b: Board, _ w: Way) -> Int {
        let v = tiles(b); var sum = 0
        for k in 0..<4 {
            var line = (0..<4).map { v[w == .left || w == .right ? k * 4 + $0 : $0 * 4 + k] }; if w == .right || w == .down { line.reverse() }
            var last = 0; for n in line where n > 0 { if n == last { sum += 2 * n; last = 0 } else { last = n } }
        }
        return sum
    }
    static func isOver(_ b: Board) -> Bool { Way.allCases.allSatisfy { move(b, $0) == b } }

    private static func score(_ b: Board) -> Float {
        let t = turn(b)
        @inline(__always) func s(_ x: Board) -> Float { worth[Int(x & 0xFFFF)] + worth[Int(x >> 16 & 0xFFFF)] + worth[Int(x >> 32 & 0xFFFF)] + worth[Int(x >> 48)] }
        return s(b) + s(t)
    }
    private struct Seen { var board: Board = 0, depth: Int8 = 0, run: UInt32 = 0, value: Float = 0 }
    private var seen = [Seen](repeating: Seen(), count: 1 << 16), run: UInt32 = 0, until = 0.0, looks = 0

    private func chance(_ b: Board, _ depth: Int, _ p: Float) -> Float {
        if depth <= 0 || p < 0.0002 { return Self.score(b) }
        let slot = Int(truncatingIfNeeded: (b &* 0x9E37_79B9_7F4A_7C15) >> 48), e = seen[slot]
        if e.run == run, e.board == b, Int(e.depth) >= depth { return e.value }
        let n = Float(Self.empty(b)), q = p / n; var sum: Float = 0, x = b, one: Board = 1
        for _ in 0..<16 { if x & 15 == 0 { sum += 0.9 * best(b | one, depth, q * 0.9) + 0.1 * best(b | one << 1, depth, q * 0.1) }; x >>= 4; one <<= 4 }
        sum /= n; seen[slot] = Seen(board: b, depth: Int8(depth), run: run, value: sum); return sum
    }
    private func best(_ b: Board, _ depth: Int, _ p: Float) -> Float {
        looks += 1; var v: Float = 0
        for w in Way.allCases { let n = Self.move(b, w); if n != b { v = max(v, chance(n, depth - 1, p)) } }
        return v
    }
    /// The best slide, or nil when none is left. Goes deeper while there is time.
    func best(_ b: Board, seconds: Double = 0.02) -> Way? {
        let ways = Way.allCases.map { ($0, Self.move(b, $0)) }.filter { $0.1 != b }
        guard ways.count > 1 else { return ways.first?.0 }
        let kinds = Set(Self.tiles(b).filter { $0 > 0 }).count, most = max(3, min(8, kinds - 1)), began = Date().timeIntervalSinceReferenceDate
        var pick = ways[0].0
        for d in 2...most {
            run &+= 1; let v = ways.map { chance($0.1, d - 1, 1) }
            pick = ways[v.indices.max { v[$0] < v[$1] }!].0
            // One step deeper costs about six times as much.
            if (Date().timeIntervalSinceReferenceDate - began) * 7 > seconds { break }
        }
        return pick
    }
}
