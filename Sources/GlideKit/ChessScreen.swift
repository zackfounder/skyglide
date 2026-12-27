import CoreGraphics
import Foundation

/// A chess board on a web page, found from the letters and numbers written along its edges, or from its picture when Skyglide has marked one.
public struct ChessScreen: Sendable, Equatable {
    public let frame: CGRect, whiteBelow: Bool, page: String, againstComputer: Bool, ending: String?
    public var side: CGFloat { frame.width / 8 }

    /// A board seen in a picture. Only Skyglide can make this mark: the roles of a page come from macOS.
    public static func mark(_ f: CGRect, whiteBelow: Bool) -> ScreenElement { ScreenElement(id: -8, role: GameScreen.boardRole, label: "chess \(whiteBelow ? "white" : "black")", isWeb: true, frame: f) }

    public init?(_ s: Snapshot) {
        let seen = s.elements.first { $0.role == GameScreen.boardRole && $0.label.hasPrefix("chess ") }
        var files: [Int: CGRect] = [:], ranks: [Int: CGRect] = [:]
        // The eight letters lie on one line and the eight numbers in one column. Anything else named "a" or "1" does not fit.
        let marks = s.elements.compactMap { e -> (String, CGRect)? in
            guard !e.isFromPicture, e.isWeb || e.role == "text" || e.axRole == "AXStaticText", let f = e.frame, f.width > 0 else { return nil }
            let t = (e.label.isEmpty ? e.value ?? "" : e.label).trimmingCharacters(in: .whitespaces).lowercased(); return t.count == 1 ? (t, f) : nil
        }
        let letters = marks.filter { "abcdefgh".contains($0.0) }, digits = marks.filter { "12345678".contains($0.0) }
        for (_, f) in letters { let row = letters.filter { abs($0.1.midY - f.midY) < 3 }; if Set(row.map(\.0)).count == 8 { for (t, r) in row { files[Int(t.utf8.first!) - 97] = r }; break } }
        for (_, f) in digits { let col = digits.filter { abs($0.1.midX - f.midX) < 4 }; if Set(col.map(\.0)).count == 8 { for (t, r) in col { ranks[Int(t)! - 1] = r }; break } }
        guard seen != nil || files.count == 8 && ranks.count == 8 else { return nil }
        page = s.page
        let words = (s.window + "\n" + s.text + "\n" + s.page).lowercased(), own = GameScreen.words(s)
        // A link that offers a game against the computer says nothing about the game on this board.
        againstComputer = ["stockfish level", "stockfish niveau", "/play/computer"].contains { words.contains($0) } || GameScreen.isMachine(own)
        ending = ["checkmate", "stalemate", "white is victorious", "black is victorious", "game aborted", "time out", "échec et mat", "pat •", "les blancs gagnent", "les noirs gagnent", "partie annulée"].first { words.contains($0) }
        guard files.count == 8, ranks.count == 8 else {
            guard let seen, let f = seen.frame, f.width > 90, abs(f.width - f.height) < 0.05 * f.width else { return nil }
            whiteBelow = seen.label.hasSuffix("white"); frame = f; return
        }
        let across = (files[7]!.midX - files[0]!.midX) / 7, up = (ranks[0]!.midY - ranks[7]!.midY) / 7, p = abs(up)
        guard p > 11, abs(abs(across) - p) < 2, (across > 0) == (up > 0) else { return nil }
        whiteBelow = up > 0
        let left = files.values.map(\.midX).min()!, bottom = files.values.map(\.maxY).max()!, numbers = ranks.values.map(\.midX).min()!
        // Numbers inside the right or the left edge, or just outside it.
        let x = numbers > left + 6.5 * p ? (numbers > left + 8 * p ? left - p / 2 : ranks.values.map(\.maxX).max()! - 8 * p) : min(ranks.values.map(\.minX).min()!, left - 4)
        let told = CGRect(x: x, y: bottom - 8 * p, width: 8 * p, height: 8 * p)
        // Coordinates may stand inside the squares or outside the board. The picture knows where the squares are.
        if let f = seen?.frame, abs(f.width - told.width) < 0.08 * told.width, abs(f.midX - told.midX) < 1.2 * p, abs(f.midY - told.midY) < 1.2 * p { frame = f } else { frame = told }
    }
    public func centre(_ square: Int) -> CGPoint {
        let x = whiteBelow ? square % 8 : 7 - square % 8, y = whiteBelow ? 7 - square / 8 : square / 8
        return CGPoint(x: frame.minX + (CGFloat(x) + 0.5) * side, y: frame.minY + (CGFloat(y) + 0.5) * side)
    }
}
