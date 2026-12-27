import CoreGraphics
import Foundation
import GlideKit

/// Where white and black pieces stand, seen in a picture. It cannot tell a knight from a bishop, and need not: the game is followed from a known position.
struct ChessSight: Equatable {
    /// Square by square as on the screen, from the top left. 0 is empty.
    let ink: [Double], light: [Double]
    static let least = 0.07

    init?(_ p: GamePicture, _ frame: CGRect) {
        let l = Lattice(frame, columns: 8, rows: 8), c = (0..<64).map { p.cell(l.cell($0)) }; guard c.allSatisfy({ $0 != nil }) else { return nil }
        ink = c.map { $0!.ink }; light = c.map { $0!.light }
    }
    /// The place on the screen, 0 to 63, of a square.
    static func place(_ s: Int, _ whiteBelow: Bool) -> Int { whiteBelow ? (7 - s / 8) * 8 + s % 8 : s / 8 * 8 + 7 - s % 8 }

    /// -1, 0 or 1 for every square, for one way to hold the board. White is what is lighter, by the middle between the two groups.
    func sides(_ whiteBelow: Bool) -> [Int] {
        let full = (0..<64).filter { ink[$0] >= Self.least }.map { light[$0] }.sorted(); guard full.count > 1 else { return [Int](repeating: 0, count: 64) }
        // The widest gap in the middle parts dark from light.
        var cut = 128.0, gap = 0.0; for i in 1..<full.count { let g = full[i] - full[i - 1]; if g > gap { gap = g; cut = (full[i] + full[i - 1]) / 2 } }
        return (0..<64).map { s in let i = Self.place(s, whiteBelow); return ink[i] < Self.least ? 0 : light[i] > cut ? 1 : -1 }
    }
    static func sides(_ b: ChessBoard) -> [Int] { (0..<64).map { b.sq[$0].signum() == 0 ? 0 : b.sq[$0] > 0 ? 1 : -1 } }
    private static func off(_ a: [Int], _ b: [Int]) -> Int { zip(a, b).filter { $0 != $1 }.count }

    /// How the board is held, when the position on it is this one. A square or two may be hidden by a mark.
    func holds(_ b: ChessBoard) -> Bool? {
        let want = Self.sides(b), a = Self.off(sides(true), want), c = Self.off(sides(false), want)
        return min(a, c) > 2 || a == c ? nil : a < c
    }
    /// The moves that lead from a position to what is seen, one, or two when both sides have moved. Nil while a piece is still on its way, or when more than one move fits.
    func moves(from b: ChessBoard, _ whiteBelow: Bool) -> [ChessMove]? {
        let now = sides(whiteBelow); if now == Self.sides(b) { return [] }
        func one() -> [ChessMove] { b.legal.filter { b.make($0); defer { b.undo() }; return Self.sides(b) == now } }
        func pick(_ l: [ChessMove]) -> ChessMove? {      // a pawn that arrives becomes a queen
            guard let f = l.first, l.allSatisfy({ $0.from == f.from && $0.to == f.to }) else { return nil }; return l.first { abs($0.promotion) == 5 } ?? f
        }
        let single = one(); if !single.isEmpty { return pick(single).map { [$0] } }
        // Not more squares than two moves can change.
        guard Self.off(now, Self.sides(b)) <= 8 else { return nil }
        var found: [ChessMove]?
        for m in b.legal { b.make(m); defer { b.undo() }; guard Self.off(now, Self.sides(b)) <= 4, let n = pick(one()) else { continue }; if let f = found, f[0].from != m.from || f[0].to != m.to || f[1] != n { return nil }; if found == nil || abs(m.promotion) == 5 { found = [m, n] } }
        return found
    }
}
