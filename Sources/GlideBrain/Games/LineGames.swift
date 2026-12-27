import Foundation

/// Tic tac toe, played without a mistake. 1 is who moves, -1 the other, 0 free.
enum TicTacToe {
    static let lines = [[0, 1, 2], [3, 4, 5], [6, 7, 8], [0, 3, 6], [1, 4, 7], [2, 5, 8], [0, 4, 8], [2, 4, 6]]
    static func winner(_ b: [Int]) -> Int { for l in lines where b[l[0]] != 0 && b[l[0]] == b[l[1]] && b[l[1]] == b[l[2]] { return b[l[0]] }; return 0 }
    static func best(_ b: [Int]) -> Int? {
        guard b.count == 9, winner(b) == 0 else { return nil }
        func value(_ b: [Int], _ me: Int, _ d: Int) -> Int {
            let w = winner(b); if w != 0 { return w == me ? 10 - d : d - 10 }; var v = -100
            for i in 0..<9 where b[i] == 0 { var n = b; n[i] = me; v = max(v, -value(n, -me, d + 1)) }
            return v == -100 ? 0 : v
        }
        if !b.contains(where: { $0 != 0 }) { return 4 }
        // Of equal moves the one that leaves the other side most ways to go wrong.
        return [4, 0, 2, 6, 8, 1, 3, 5, 7].filter { b[$0] == 0 }.map { i -> (Int, Int, Int) in
            var n = b; n[i] = 1; let traps = (0..<9).filter { n[$0] == 0 }.filter { var m = n; m[$0] = -1; return winner(m) == 0 && value(m, 1, 0) > 0 }.count
            return (-value(n, -1, 1), traps, i)
        }.max { ($0.0, $0.1) < ($1.0, $1.1) }?.2
    }
}

/// Connect four on seven columns and six rows. Bit boards, alpha-beta with a table, deeper while there is time.
final class ConnectFour: @unchecked Sendable {
    /// Seven bits a column from the bottom, the top one always empty.
    struct Board: Equatable, Sendable { var me: UInt64 = 0, all: UInt64 = 0
        init() {}
        /// Row by row from the top, 1 for who moves, -1 for the other. Nil when a disc floats or the numbers cannot be right.
        init?(_ v: [Int]) {
            guard v.count == 42 else { return nil }
            for x in 0..<7 { var ended = false; for y in 0..<6 { let c = v[(5 - y) * 7 + x]; if c == 0 { ended = true; continue }; if ended { return nil }; let b: UInt64 = 1 << UInt64(x * 7 + y); all |= b; if c == 1 { me |= b } } }
            let mine = me.nonzeroBitCount, other = all.nonzeroBitCount - mine; guard mine == other || mine + 1 == other || mine == other + 1 else { return nil }
        }
        func open(_ x: Int) -> Bool { all >> UInt64(x * 7 + 5) & 1 == 0 }
        func played(_ x: Int) -> Board { var b = Board(); b.me = me ^ all; b.all = all | (all + 1 << UInt64(x * 7)); return b }
        static func four(_ p: UInt64) -> Bool { for s: UInt64 in [1, 7, 6, 8] { let m = p & p >> s; if m & m >> (2 * s) != 0 { return true } }; return false }
        /// Whether the side that has just moved has four.
        var lost: Bool { Self.four(me ^ all) }
        func wins(_ x: Int) -> Bool { open(x) && Self.four(me | (all + 1 << UInt64(x * 7)) & (0x3F << UInt64(x * 7)) & ~all) }
        /// Free places that would make four, whether they can be reached now or not.
        static func threats(_ p: UInt64, _ all: UInt64) -> UInt64 {
            var r = p << 1 & p << 2 & p << 3
            for s: UInt64 in [7, 6, 8] { let a = p << s & p << (2 * s), b = p >> s & p >> (2 * s); r |= a & p << (3 * s) | a & p >> s | b & p >> (3 * s) | b & p << s }
            return r & ~all & field
        }
        static let field: UInt64 = (0..<7).reduce(0) { $0 | 0x3F << UInt64($1 * 7) }
        static let even: UInt64 = (0..<7).reduce(0) { $0 | 0x2A << UInt64($1 * 7) }      // rows 2, 4 and 6
    }
    private struct Entry { var key: UInt64 = .max, value: Int16 = 0, depth: Int8 = -1, kind: Int8 = 0, move: Int8 = 3 }
    private var table = [Entry](repeating: Entry(), count: 1 << 19), until = 0.0, nodes = 0, over = false
    private(set) var depth = 0, score = 0
    var stopped: () -> Bool = { false }
    private static let order = [3, 2, 4, 1, 5, 0, 6]

    private func look(_ b: Board) -> Int {
        let o = b.me ^ b.all, mine = Board.threats(b.me, b.all), theirs = Board.threats(o, b.all), mid: UInt64 = 0x3F << 21, near: UInt64 = 0x3F << 14 | 0x3F << 28
        // Who moved first needs places on odd rows, the other on even ones.
        let first = b.all.nonzeroBitCount % 2 == 0, good = first ? ~Board.even : Board.even
        return 12 * (mine.nonzeroBitCount - theirs.nonzeroBitCount) + 20 * ((mine & good).nonzeroBitCount - (theirs & ~good).nonzeroBitCount) + 4 * ((b.me & mid).nonzeroBitCount - (o & mid).nonzeroBitCount) + 2 * ((b.me & near).nonzeroBitCount - (o & near).nonzeroBitCount)
    }
    private func search(_ b: Board, _ depth: Int, _ a0: Int, _ beta0: Int) -> Int {
        nodes += 1; if nodes & 2047 == 0, Date().timeIntervalSinceReferenceDate > until || stopped() { over = true }; if over { return 0 }
        let n = b.all.nonzeroBitCount; if n == 42 { return 0 }
        for x in 0..<7 where b.wins(x) { return 10_000 - n }
        // More than one place where the other side wins next is lost, one must be filled.
        var must = -1; let turn = { () -> Board in var t = b; t.me = b.me ^ b.all; return t }()
        for x in 0..<7 where turn.wins(x) { if must >= 0 { return n + 2 - 10_000 }; must = x }
        if depth <= 0 { return look(b) }
        var a = a0, beta = min(beta0, 9_998 - n); if a >= beta { return beta }
        let key = b.me &+ b.all, slot = Int(truncatingIfNeeded: (key &* 0x9E37_79B9_7F4A_7C15) >> 45), e = table[slot]
        if e.key == key, Int(e.depth) >= depth { let v = Int(e.value); if e.kind == 0 { return v }; if e.kind == 1 { a = max(a, v) } else { beta = min(beta, v) }; if a >= beta { return v } }
        var best = -32_000, move = 3
        let first = e.key == key ? Int(e.move) : 3
        for x in must >= 0 ? [must] : [first] + Self.order.filter({ $0 != first }) where b.open(x) {
            let v = -search(b.played(x), depth - 1, -beta, -a); if over { return 0 }
            if v > best { best = v; move = x }; a = max(a, v); if a >= beta { break }
        }
        table[slot] = Entry(key: key, value: Int16(best), depth: Int8(min(depth, 60)), kind: best >= beta ? 1 : best <= a0 ? 2 : 0, move: Int8(move))
        return best
    }
    /// The column to play, 0 to 6. Nil when the game is over.
    func best(_ b: Board, seconds: Double) -> Int? {
        let open = Self.order.filter(b.open); guard !b.lost, !Board.four(b.me), var pick = open.first else { return nil }
        if let w = open.first(where: b.wins) { return w }
        until = Date().timeIntervalSinceReferenceDate + seconds; over = false; nodes = 0; depth = 0
        for d in 1...(42 - b.all.nonzeroBitCount) {
            var best = -32_000, move = pick
            for x in [pick] + open.filter({ $0 != pick }) { let v = -search(b.played(x), d - 1, -31_000, -best); if over { break }; if v > best { best = v; move = x } }
            if over { break }; pick = move; depth = d; score = best; if abs(best) > 9_000 { break }
        }
        return pick
    }
}

/// Memory: which card to turn, from the faces seen so far.
struct Pairs {
    /// The face last seen under each card, and the cards already gone.
    var faces: [Int: String] = [:], gone: Set<Int> = []
    let count: Int
    init(_ n: Int) { count = n }
    private var known: [String: [Int]] { Dictionary(grouping: faces.keys.filter { !gone.contains($0) }.sorted()) { faces[$0]! } }
    var isOver: Bool { gone.count >= count }
    /// The first card of a turn: half of a pair that is known, else one never seen.
    func first() -> Int? { known.values.filter { $0.count > 1 }.map { $0[0] }.min() ?? unseen().first ?? (0..<count).first { !gone.contains($0) } }
    /// The second, once the first lies open.
    func second(after a: Int) -> Int? { faces[a].flatMap { f in known[f]?.first { $0 != a } } ?? unseen().first { $0 != a } ?? (0..<count).first { !gone.contains($0) && $0 != a } }
    private func unseen() -> [Int] { (0..<count).filter { faces[$0] == nil && !gone.contains($0) } }
    mutating func saw(_ i: Int, _ face: String) { faces[i] = face }
}
