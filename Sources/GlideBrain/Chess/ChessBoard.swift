import Foundation

struct ChessMove: Equatable, Hashable, Sendable {
    var from: Int, to: Int, promotion: Int8 = 0      // squares 0...63, a1 = 0, h8 = 63
    static func name(_ s: Int) -> String { String(UnicodeScalar(UInt8(97 + s % 8))) + "\(s / 8 + 1)" }
    static func square(_ t: String) -> Int? {
        let b = Array(t.utf8); guard b.count == 2, (97...104).contains(b[0]), (49...56).contains(b[1]) else { return nil }
        return Int(b[1] - 49) * 8 + Int(b[0] - 97)
    }
    var text: String { Self.name(from) + Self.name(to) + (promotion == 0 ? "" : ["", "p", "n", "b", "r", "q"][Int(abs(promotion))]) }
}

/// A position and the rules of chess. White pieces are 1...6 (pawn, knight, bishop, rook, queen, king), black the same below zero.
final class ChessBoard: @unchecked Sendable {
    static let start = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
    let sq = UnsafeMutablePointer<Int8>.allocate(capacity: 64)
    private(set) var white = true, castle = 0, ep = -1, half = 0, hash: UInt64 = 0, kings = (4, 60)
    private struct Undo { var move: ChessMove, taken: Int8, takenAt: Int, castle: Int, ep: Int, half: Int, hash: UInt64 }
    private var undos: [Undo] = []
    var ply: Int { undos.count }
    /// The same game on a board of its own.
    func copy() -> ChessBoard { let b = ChessBoard()!; for u in undos { b.make(u.move) }; return b }

    init?(_ fen: String = ChessBoard.start) {
        sq.initialize(repeating: 0, count: 64)
        let f = fen.split(separator: " ").map(String.init), rows = (f.first ?? "").split(separator: "/")
        guard f.count >= 2, rows.count == 8 else { return nil }
        for (i, row) in rows.enumerated() {
            var x = 0
            for c in row {
                if let n = c.wholeNumberValue { x += n; continue }
                guard let k = "pnbrqk".firstIndex(of: Character(c.lowercased())), x < 8 else { return nil }
                let p = Int8("pnbrqk".distance(from: "pnbrqk".startIndex, to: k) + 1), s = (7 - i) * 8 + x
                sq[s] = c.isUppercase ? p : -p; x += 1
                if p == 6 { if c.isUppercase { kings.0 = s } else { kings.1 = s } }
            }
        }
        white = f[1] == "w"
        if f.count > 2 { for (c, b) in [("K", 1), ("Q", 2), ("k", 4), ("q", 8)] where f[2].contains(c) { castle |= b } }
        if f.count > 3 { ep = ChessMove.square(f[3]) ?? -1 }
        hash = fullHash()
    }
    deinit { sq.deallocate() }

    // MARK: Hash
    private static let keys: [UInt64] = { var s: UInt64 = 0x9E3779B97F4A7C15; return (0..<(13 * 64 + 16 + 65 + 1)).map { _ in s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s &* 0x2545F4914F6CDD1D } }()
    private static let k = UnsafeMutablePointer<UInt64>.allocate(capacity: keys.count).with { p in for (i, v) in keys.enumerated() { p[i] = v } }
    @inline(__always) private func key(_ p: Int8, _ s: Int) -> UInt64 { Self.k[(Int(p) + 6) * 64 + s] }
    private func state() -> UInt64 { Self.k[832 + castle] ^ Self.k[848 + ep + 1] ^ (white ? 0 : Self.k[913]) }
    private func fullHash() -> UInt64 { var h = state(); for s in 0..<64 where sq[s] != 0 { h ^= key(sq[s], s) }; return h }

    // MARK: Attacks
    static let knight = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)], king = [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)]
    func attacked(_ s: Int, byWhite w: Bool) -> Bool {
        let x = s & 7, y = s >> 3, me: Int8 = w ? 1 : -1
        let py = w ? y - 1 : y + 1
        if py >= 0, py < 8 { if x > 0, sq[py * 8 + x - 1] == me { return true }; if x < 7, sq[py * 8 + x + 1] == me { return true } }
        for (dx, dy) in Self.knight { let a = x + dx, b = y + dy; if a >= 0, a < 8, b >= 0, b < 8, sq[b * 8 + a] == 2 * me { return true } }
        for (i, d) in Self.king.enumerated() {
            var a = x + d.0, b = y + d.1, first = true
            while a >= 0, a < 8, b >= 0, b < 8 {
                let p = sq[b * 8 + a] * me
                if p != 0 { if p == 5 || (first && p == 6) || (i & 1 == 0 ? p == 4 : p == 3) { return true }; break }
                a += d.0; b += d.1; first = false
            }
        }
        return false
    }
    var inCheck: Bool { attacked(white ? kings.0 : kings.1, byWhite: !white) }

    // MARK: Moves
    func pseudo(_ out: inout [ChessMove], captures: Bool = false) {
        let me: Int8 = white ? 1 : -1
        for s in 0..<64 {
            let p = sq[s] * me; if p <= 0 { continue }
            let x = s & 7, y = s >> 3
            switch p {
            case 1:
                let d = white ? 1 : -1, last = white ? 7 : 0, t = s + 8 * d
                func add(_ to: Int) { if to >> 3 == last { for q: Int8 in captures ? [5] : [5, 2, 4, 3] { out.append(.init(from: s, to: to, promotion: q)) } } else { out.append(.init(from: s, to: to)) } }
                if t >= 0, t < 64, sq[t] == 0, !captures || t >> 3 == last { add(t); if !captures, y == (white ? 1 : 6), sq[t + 8 * d] == 0 { out.append(.init(from: s, to: t + 8 * d)) } }
                for dx in [-1, 1] where x + dx >= 0 && x + dx < 8 && t >= 0 && t < 64 { if sq[t + dx] * me < 0 || (t + dx == ep && sq[t + dx] == 0) { add(t + dx) } }
            case 2, 6:
                for (dx, dy) in p == 2 ? Self.knight : Self.king { let a = x + dx, b = y + dy; if a >= 0, a < 8, b >= 0, b < 8 { let q = sq[b * 8 + a] * me; if q < 0 || (q == 0 && !captures) { out.append(.init(from: s, to: b * 8 + a)) } } }
                if p == 6, !captures {
                    let short = white ? 1 : 4, long = white ? 2 : 8
                    if castle & short != 0, sq[s + 1] == 0, sq[s + 2] == 0, !attacked(s, byWhite: !white), !attacked(s + 1, byWhite: !white) { out.append(.init(from: s, to: s + 2)) }
                    if castle & long != 0, sq[s - 1] == 0, sq[s - 2] == 0, sq[s - 3] == 0, !attacked(s, byWhite: !white), !attacked(s - 1, byWhite: !white) { out.append(.init(from: s, to: s - 2)) }
                }
            default:
                for (i, d) in Self.king.enumerated() where p == 5 || (i & 1 == 0) == (p == 4) {
                    var a = x + d.0, b = y + d.1
                    while a >= 0, a < 8, b >= 0, b < 8 {
                        let q = sq[b * 8 + a] * me; if q > 0 { break }
                        if q < 0 || !captures { out.append(.init(from: s, to: b * 8 + a)) }
                        if q < 0 { break }; a += d.0; b += d.1
                    }
                }
            }
        }
    }
    private static func rights(_ s: Int) -> Int { switch s { case 0: 2; case 7: 1; case 4: 3; case 56: 8; case 63: 4; case 60: 12; default: 0 } }

    /// Plays the move. False, with nothing changed, when it would leave the king in check.
    @discardableResult func make(_ m: ChessMove) -> Bool {
        let p = sq[m.from], me: Int8 = white ? 1 : -1; var at = m.to
        if abs(p) == 1, m.to == ep, m.from & 7 != m.to & 7, sq[m.to] == 0 { at = m.to + (white ? -8 : 8) }
        let taken = sq[at]
        undos.append(.init(move: m, taken: taken, takenAt: at, castle: castle, ep: ep, half: half, hash: hash))
        hash ^= state()
        if taken != 0 { hash ^= key(taken, at); sq[at] = 0 }
        let put = m.promotion == 0 ? p : m.promotion * me
        hash ^= key(p, m.from) ^ key(put, m.to); sq[m.from] = 0; sq[m.to] = put
        if abs(p) == 6 {
            if white { kings.0 = m.to } else { kings.1 = m.to }
            if abs(m.to - m.from) == 2 { let (a, b) = m.to > m.from ? (m.to + 1, m.to - 1) : (m.to - 2, m.to + 1); sq[b] = sq[a]; sq[a] = 0; hash ^= key(sq[b], a) ^ key(sq[b], b) }
        }
        castle &= ~(Self.rights(m.from) | Self.rights(m.to))
        ep = abs(p) == 1 && abs(m.to - m.from) == 16 ? (m.from + m.to) / 2 : -1
        half = abs(p) == 1 || taken != 0 ? 0 : half + 1
        white.toggle(); hash ^= state()
        if attacked(white ? kings.1 : kings.0, byWhite: white) { undo(); return false }
        return true
    }
    func undo() {
        guard let u = undos.popLast() else { return }
        white.toggle(); let m = u.move, p = m.promotion == 0 ? sq[m.to] : (white ? 1 : -1)
        sq[m.from] = p; sq[m.to] = 0
        if u.taken != 0 { sq[u.takenAt] = u.taken }
        if abs(p) == 6 {
            if white { kings.0 = m.from } else { kings.1 = m.from }
            if abs(m.to - m.from) == 2 { let (a, b) = m.to > m.from ? (m.to + 1, m.to - 1) : (m.to - 2, m.to + 1); sq[a] = sq[b]; sq[b] = 0 }
        }
        castle = u.castle; ep = u.ep; half = u.half; hash = u.hash
    }
    /// Lets the other side move twice. Only for the search.
    func pass() { undos.append(.init(move: .init(from: 0, to: 0), taken: 0, takenAt: 0, castle: castle, ep: ep, half: half, hash: hash)); hash ^= state(); ep = -1; white.toggle(); hash ^= state() }
    func unpass() { let u = undos.removeLast(); white.toggle(); ep = u.ep; hash = u.hash }
    var repeated: Bool { half >= 100 || undos.suffix(half).contains { $0.hash == hash } }

    var legal: [ChessMove] { var l: [ChessMove] = []; pseudo(&l); return l.filter { if make($0) { undo(); return true }; return false } }

    // MARK: Notation
    /// "Nbd7", "exd8=Q+", "O-O" or "♘f3", as sites write moves.
    func move(_ san: String) -> ChessMove? {
        var t = san.map { c -> String in ["♔": "K", "♚": "K", "♕": "Q", "♛": "Q", "♖": "R", "♜": "R", "♗": "B", "♝": "B", "♘": "N", "♞": "N", "♙": "", "♟": "", "0": "O"][c] ?? String(c) }.joined()
        t.removeAll { "+#x=!?\u{FE0E}\u{FE0F} ".contains($0) }
        let all = legal
        if t == "O-O" || t == "O-O-O" { let d = t == "O-O" ? 2 : -2; return all.first { abs(sq[$0.from]) == 6 && $0.to - $0.from == d } }
        var promo: Int8 = 0, piece: Int8 = 1
        if let c = t.last, let i = " PNBRQ".firstIndex(of: c), t.count > 2 { promo = Int8(" PNBRQ".distance(from: " PNBRQ".startIndex, to: i)); t.removeLast() }
        if let c = t.first, let i = " PNBRQK".firstIndex(of: c) { piece = Int8(" PNBRQK".distance(from: " PNBRQK".startIndex, to: i)); t.removeFirst() }
        guard t.count >= 2, t.count <= 4, let to = ChessMove.square(String(t.suffix(2))) else { return nil }
        let hint = t.dropLast(2)
        let fit = all.filter { m in m.to == to && abs(sq[m.from]) == piece && m.promotion == promo && hint.allSatisfy { ChessMove.name(m.from).contains($0) } }
        return fit.count == 1 ? fit[0] : nil
    }
    func perft(_ d: Int) -> Int { if d == 0 { return 1 }; var l: [ChessMove] = [], n = 0; pseudo(&l); for m in l where make(m) { n += perft(d - 1); undo() }; return n }
}
private extension UnsafeMutablePointer { func with(_ f: (Self) -> Void) -> Self { f(self); return self } }

/// Follows a game from the text of a page, where the moves run together: "20Re8+Kb721Bxf8g6". Only one way to cut it gives legal moves.
enum ChessText {
    static func game(in page: String) -> ChessBoard? {
        let t = Array(page.replacingOccurrences(of: "\u{A0}", with: " ").filter { !$0.isWhitespace && $0 != "." })
        var best: [ChessMove] = []
        for i in t.indices where t[i] == "1" {
            guard let b = ChessBoard() else { return nil }
            var line: [ChessMove] = [], budget = 4_000
            func follow(_ at: Int) {      // true game text is found on the first try nearly always
                if line.count > best.count { best = line }
                budget -= 1; guard budget > 0, at < t.count else { return }
                var p = at
                if b.white { let n = Array(String(line.count / 2 + 1)); guard at + n.count <= t.count, Array(t[at..<at + n.count]) == n else { return }; p += n.count }
                for len in stride(from: min(8, t.count - p), through: 2, by: -1) {
                    let last = t[p + len - 1], san = String(t[p..<p + len])
                    guard last.isNumber || "+#QRBNO0♕♖♗♘♛♜♝♞".contains(last), t[p].isLetter || t[p] == "0" || "♔♕♖♗♘♙♚♛♜♝♞♟".contains(t[p]), let m = b.move(san), b.make(m) else { continue }
                    let before = best.count; line.append(m); follow(p + len); line.removeLast(); b.undo()
                    if best.count > before, best.count > line.count + 4 { return }
                }
            }
            follow(i)
        }
        guard let b = ChessBoard() else { return nil }
        for m in best { b.make(m) }
        return b
    }
}
