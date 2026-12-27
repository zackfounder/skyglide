import Foundation

/// Picks a move by looking ahead, on this Mac, with no AI call. Iterative deepening alpha-beta with a table of seen positions.
final class ChessEngine: @unchecked Sendable {
    private struct Entry { var hash: UInt64 = 0, move = ChessMove(from: 0, to: 0), score: Int32 = 0, depth: Int8 = -1, kind: Int8 = 0 }
    private var table = [Entry](repeating: Entry(), count: 1 << 18), killers = [[ChessMove]](repeating: [], count: 128), history = [Int](repeating: 0, count: 64 * 64)
    private var until = 0.0, nodes = 0, over = false
    private(set) var depth = 0, score = 0
    var stopped: () -> Bool = { false }
    /// Whether it may answer before the time is over.
    var settles = true
    private(set) var guessed: (hash: UInt64, seconds: Double)?

    static let worth = [0, 100, 320, 330, 500, 900, 0]
    // Where each piece likes to stand, from White's side, first row is rank 8.
    private static let rows: [[Int]] = [[],
        [0,0,0,0,0,0,0,0, 50,50,50,50,50,50,50,50, 10,10,20,30,30,20,10,10, 5,5,10,25,25,10,5,5, 0,0,0,20,20,0,0,0, 5,-5,-10,0,0,-10,-5,5, 5,10,10,-20,-20,10,10,5, 0,0,0,0,0,0,0,0],
        [-50,-40,-30,-30,-30,-30,-40,-50, -40,-20,0,0,0,0,-20,-40, -30,0,10,15,15,10,0,-30, -30,5,15,20,20,15,5,-30, -30,0,15,20,20,15,0,-30, -30,5,10,15,15,10,5,-30, -40,-20,0,5,5,0,-20,-40, -50,-40,-30,-30,-30,-30,-40,-50],
        [-20,-10,-10,-10,-10,-10,-10,-20, -10,0,0,0,0,0,0,-10, -10,0,5,10,10,5,0,-10, -10,5,5,10,10,5,5,-10, -10,0,10,10,10,10,0,-10, -10,10,10,10,10,10,10,-10, -10,5,0,0,0,0,5,-10, -20,-10,-10,-10,-10,-10,-10,-20],
        [0,0,0,0,0,0,0,0, 5,10,10,10,10,10,10,5, -5,0,0,0,0,0,0,-5, -5,0,0,0,0,0,0,-5, -5,0,0,0,0,0,0,-5, -5,0,0,0,0,0,0,-5, -5,0,0,0,0,0,0,-5, 0,0,0,5,5,0,0,0],
        [-20,-10,-10,-5,-5,-10,-10,-20, -10,0,0,0,0,0,0,-10, -10,0,5,5,5,5,0,-10, -5,0,5,5,5,5,0,-5, 0,0,5,5,5,5,0,-5, -10,5,5,5,5,5,0,-10, -10,0,5,0,0,0,0,-10, -20,-10,-10,-5,-5,-10,-10,-20],
        [-30,-40,-40,-50,-50,-40,-40,-30, -30,-40,-40,-50,-50,-40,-40,-30, -30,-40,-40,-50,-50,-40,-40,-30, -30,-40,-40,-50,-50,-40,-40,-30, -20,-30,-30,-40,-40,-30,-30,-20, -10,-20,-20,-20,-20,-20,-20,-10, 20,20,0,0,0,0,20,20, 20,30,10,0,0,10,30,20],
        [-50,-40,-30,-20,-20,-30,-40,-50, -30,-20,-10,0,0,-10,-20,-30, -30,-10,20,30,30,20,-10,-30, -30,-10,30,40,40,30,-10,-30, -30,-10,30,40,40,30,-10,-30, -30,-10,20,30,30,20,-10,-30, -30,-30,0,0,0,0,-30,-30, -50,-30,-30,-30,-30,-30,-30,-50]]
    private static let place: UnsafeMutablePointer<Int> = { let p = UnsafeMutablePointer<Int>.allocate(capacity: 8 * 64); for t in 0..<8 { for s in 0..<64 { p[t * 64 + s] = t == 0 ? 0 : rows[t][s ^ 56] } }; return p }()

    private func evaluate(_ b: ChessBoard) -> Int {
        var v = 0, heavy = 0, bishops = (0, 0); let q = Self.place
        var wp: [Int] = [0, 0, 0, 0, 0, 0, 0, 0], bp = wp      // pawns per file
        for s in 0..<64 { let p = Int(b.sq[s]); if p == 0 { continue }
            if p > 0 { v += Self.worth[p]; if p < 6 { v += q[p * 64 + s] }; if p == 1 { wp[s & 7] += 1 }; if p == 3 { bishops.0 += 1 } }
            else { v -= Self.worth[-p]; if p > -6 { v -= q[-p * 64 + (s ^ 56)] }; if p == -1 { bp[s & 7] += 1 }; if p == -3 { bishops.1 += 1 } }
            let a = abs(p); if a > 1, a < 6 { heavy += Self.worth[a] }
        }
        for f in 0..<8 { if wp[f] > 1 { v -= 15 * (wp[f] - 1) }; if bp[f] > 1 { v += 15 * (bp[f] - 1) } }
        for s in 8..<56 {      // a pawn no enemy pawn can stop, and rooks on open files
            let p = b.sq[s], x = s & 7, y = s >> 3
            if p == 1 { var free = true; for f in max(0, x - 1)...min(7, x + 1) where bp[f] > 0 { var r = y + 1; while r < 7 { if b.sq[r * 8 + f] == -1 { free = false }; r += 1 } }; if free { v += [0, 5, 10, 20, 40, 70, 110, 0][y] } }
            if p == -1 { var free = true; for f in max(0, x - 1)...min(7, x + 1) where wp[f] > 0 { var r = y - 1; while r > 0 { if b.sq[r * 8 + f] == 1 { free = false }; r -= 1 } }; if free { v -= [0, 5, 10, 20, 40, 70, 110, 0][7 - y] } }
        }
        for s in 0..<64 { if b.sq[s] == 4, wp[s & 7] == 0 { v += bp[s & 7] == 0 ? 20 : 10 }; if b.sq[s] == -4, bp[s & 7] == 0 { v -= wp[s & 7] == 0 ? 20 : 10 } }
        if bishops.0 > 1 { v += 30 }; if bishops.1 > 1 { v -= 30 }
        let mid = min(heavy, 6000), k = b.kings.0, e = b.kings.1 ^ 56
        v += (q[6 * 64 + k] * mid + q[7 * 64 + k] * (6000 - mid)) / 6000 - (q[6 * 64 + e] * mid + q[7 * 64 + e] * (6000 - mid)) / 6000
        if heavy < 2500, abs(v) > 300 {      // winning: drive the bare king to the edge and walk up to it
            let (own, foe) = v > 0 ? b.kings : (b.kings.1, b.kings.0), fx = foe & 7, fy = foe >> 3
            let edge = max(3 - fx, fx - 4) + max(3 - fy, fy - 4), near = 14 - abs((own & 7) - fx) - abs((own >> 3) - fy)
            v += (v > 0 ? 1 : -1) * (edge * 10 + near * 4)
        }
        return (b.white ? v : -v) + 10
    }
    private func order(_ l: inout [ChessMove], _ b: ChessBoard, _ first: ChessMove?, _ ply: Int) {
        let k = ply < 128 ? killers[ply] : []
        l = l.map { m -> (Int, ChessMove) in
            if m == first { return (1 << 30, m) }
            let t = Int(abs(b.sq[m.to])); if t > 0 || m.promotion == 5 { return (1_000_000 + Self.worth[t] * 10 - Int(abs(b.sq[m.from])) + Int(m.promotion) * 1000, m) }
            return (k.contains(m) ? 900_000 : min(800_000, history[m.from * 64 + m.to]), m)
        }.sorted { $0.0 > $1.0 }.map(\.1)
    }
    private func quiet(_ b: ChessBoard, _ a0: Int, _ beta: Int, _ ply: Int) -> Int {
        if tick() { return 0 }
        var a = a0; let check = ply < 90 && b.inCheck
        if !check { let v = evaluate(b); if v >= beta { return v }; a = max(a, v); if ply > 100 { return v } }
        var l: [ChessMove] = []; b.pseudo(&l, captures: !check); order(&l, b, nil, 127); var any = false
        for m in l where b.make(m) { any = true; let v = -quiet(b, -beta, -a, ply + 1); b.undo(); if over { return 0 }; if v >= beta { return v }; a = max(a, v) }
        return check && !any ? -30_000 + ply : a
    }
    private func tick() -> Bool { nodes += 1; if nodes & 1023 == 0, Date().timeIntervalSinceReferenceDate > until || stopped() { over = true }; return over }

    private func search(_ b: ChessBoard, _ depth0: Int, _ a0: Int, _ beta: Int, _ ply: Int, null: Bool = true) -> Int {
        if tick() { return 0 }
        if ply > 0, b.repeated { return 0 }
        let check = b.inCheck, depth = check ? depth0 + 1 : depth0
        if depth <= 0 || ply > 80 { return quiet(b, a0, beta, ply) }
        var a = a0; let slot = Int(b.hash & UInt64(table.count - 1)), e = table[slot], hit = e.hash == b.hash && e.depth >= 0
        if hit, ply > 0, Int(e.depth) >= depth {
            var s = Int(e.score); if s > 29_000 { s -= ply } else if s < -29_000 { s += ply }
            if e.kind == 0 || (e.kind == 1 && s >= beta) || (e.kind == 2 && s <= a) { return s }
        }
        if null, !check, depth >= 3, beta < 29_000, ply > 0, (0..<64).contains(where: { let p = b.sq[$0] * (b.white ? 1 : -1); return p > 1 && p < 6 }) {
            b.pass(); let v = -search(b, depth - 3, -beta, -beta + 1, ply + 1, null: false); b.unpass()
            if over { return 0 }; if v >= beta { return beta }
        }
        var l: [ChessMove] = []; b.pseudo(&l); order(&l, b, hit ? e.move : nil, ply)
        var best = -32_000, bestMove = ChessMove(from: 0, to: 0), n = 0
        for m in l {
            let calm = b.sq[m.to] == 0 && m.promotion == 0
            guard b.make(m) else { continue }
            n += 1; var v: Int
            if n == 1 { v = -search(b, depth - 1, -beta, -a, ply + 1) } else {
                let less = n > 4 && depth >= 3 && calm && !check ? (n > 12 ? 2 : 1) : 0
                v = -search(b, depth - 1 - less, -a - 1, -a, ply + 1)
                if v > a, less > 0 || v < beta { v = -search(b, depth - 1, -beta, -a, ply + 1) }
            }
            b.undo(); if over { return 0 }
            if v > best { best = v; bestMove = m }
            if v > a { a = v }
            if a >= beta { if calm, ply < 128 { killers[ply] = [m] + killers[ply].filter { $0 != m }.prefix(1); history[m.from * 64 + m.to] += depth * depth }; break }
        }
        if n == 0 { return check ? -30_000 + ply : 0 }
        let kept = best > 29_000 ? best + ply : best < -29_000 ? best - ply : best
        table[slot] = Entry(hash: b.hash, move: bestMove, score: Int32(kept), depth: Int8(min(depth, 100)), kind: best >= beta ? 1 : best <= a0 ? 2 : 0)
        return best
    }
    /// Thinks while the other side does, about the position after the reply it expects. When that reply comes, the time already spent counts. Ends when the task is cancelled.
    func ponder(_ b: ChessBoard) {
        guessed = nil; let e = table[Int(b.hash & UInt64(table.count - 1))], all = b.legal
        let c = b.copy(); if e.hash == b.hash, all.contains(e.move) { c.make(e.move) } else if all.count == 1 { c.make(all[0]) } else { return }
        let own = stopped, t = Date().timeIntervalSinceReferenceDate; stopped = { own() || Task.isCancelled }; settles = false; _ = best(c, seconds: 8); stopped = own; settles = true
        guessed = (c.hash, Date().timeIntervalSinceReferenceDate - t)
    }
    /// The best move found in the time given. Nil when the game is over.
    func best(_ b: ChessBoard, seconds: Double) -> ChessMove? {
        let all = b.legal; guard var pick = all.first else { return nil }
        let seconds = guessed.map { settles && $0.hash == b.hash ? max(seconds * 0.2, seconds - $0.seconds) : seconds } ?? seconds
        until = Date().timeIntervalSinceReferenceDate + seconds; over = false; nodes = 0; depth = 0
        history = history.map { $0 / 8 }; killers = [[ChessMove]](repeating: [], count: 128)
        if all.count == 1 { return pick }
        let began = Date().timeIntervalSinceReferenceDate; var same = 0
        for d in 1...40 {
            let old = pick, v = search(b, d, -31_000, 31_000, 0); if over { break }
            let e = table[Int(b.hash & UInt64(table.count - 1))]; if e.hash == b.hash, all.contains(e.move) { pick = e.move }
            depth = d; score = v; if abs(v) > 29_000 { break }
            // The next look ahead takes several times as long as all before it. And a move that nothing has changed for a while will stay.
            same = pick == old ? same + 1 : 0; let share = (Date().timeIntervalSinceReferenceDate - began) / seconds
            if settles, share > 0.55 || share > 0.2 && same >= 4 && d >= 7 { break }
        }
        return pick
    }
}
