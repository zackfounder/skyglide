import GlideKit
import XCTest
@testable import GlideBrain

final class ChessTests: XCTestCase {
    func testTheRulesCountEveryMove() throws {
        for (fen, d, n) in [(ChessBoard.start, 3, 8902), ("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", 3, 97862), ("8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1", 4, 43238), ("r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1", 3, 9467), ("rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8", 3, 62379)] {
            let b = try XCTUnwrap(ChessBoard(fen)), h = b.hash; XCTAssertEqual(b.perft(d), n, fen); XCTAssertEqual(b.hash, h)
        }
    }
    func testReadsMovesAsSitesWriteThem() throws {
        let b = try XCTUnwrap(ChessBoard())
        for m in ["e4", "c5", "♘f3", "d6", "d4", "cxd4", "Nxd4", "Nf6", "Nc3", "a6", "Be2", "e5", "Nb3", "Be7", "O-O", "O-O", "Be3", "Nbd7"] { let x = try XCTUnwrap(b.move(m), m); XCTAssertTrue(b.make(x)) }
        XCTAssertNil(b.move("Qh8")); XCTAssertNil(b.move("hello"))
        let p = try XCTUnwrap(ChessBoard("3n4/4P3/8/8/8/k7/8/K7 w - - 0 1")); XCTAssertEqual(p.move("exd8=Q")?.text, "e7d8q")
    }
    func testFollowsARealPage() throws {
        let b = try XCTUnwrap(ChessText.game(in: "12345678abcdefghStockfish level 31e4Nf62Nc3e63e5Nd54Nxd5exd55Nf3d66d4dxe57Nxe5Qe78Bb5+Nc69O-OBd710Nxc6bxc611Bxc6O-O-O12Bxd5c613Bc4Be614Bxe6+fxe615Qg4Rd516Re1Rd617Bf4Qf718Bxd6Qf519Qxf5exf520Re8+Kb721Bxf8g6Anonymous Your turn   +10 ")); XCTAssertEqual(b.ply, 42); XCTAssertTrue(b.white)
        XCTAssertEqual(b.legal.isEmpty, false); XCTAssertEqual(ChessText.game(in: "nothing here 1 2 3")?.ply, 0)
        XCTAssertEqual(ChessText.game(in: "1. e4 e5 2. d4 exd4 3. c3 dxc3")?.ply, 6); XCTAssertEqual(ChessText.game(in: "1e4e52d4d53exd5Qxd5")?.ply, 6)
    }
    func testABoardIsFoundFromItsEdges() throws {
        var e: [ScreenElement] = []
        for i in 0..<8 { e.append(.init(id: i, role: "text", label: "\(i + 1)", isWeb: true, frame: CGRect(x: 682, y: 694 - 70 * i, width: 8, height: 17))); e.append(.init(id: 10 + i, role: "text", label: String("abcdefgh".map { $0 }[i]), isWeb: true, frame: CGRect(x: 136 + 70 * i, y: 746, width: 8, height: 17))) }
        let s = Snapshot(app: AppRef(name: "Google Chrome", bundleID: "com.google.Chrome", pid: 1), window: "Play Stockfish level 3", elements: e, text: ""), c = try XCTUnwrap(ChessScreen(s))
        XCTAssertTrue(c.whiteBelow); XCTAssertTrue(c.againstComputer); XCTAssertEqual(c.centre(0).x, 165, accuracy: 4); XCTAssertEqual(c.centre(0).y, 728, accuracy: 4); XCTAssertEqual(c.centre(63).x, 655, accuracy: 4); XCTAssertEqual(c.centre(63).y, 238, accuracy: 4)
        XCTAssertNil(ChessScreen(Snapshot(app: s.app, window: "x", elements: Array(e.dropLast()), text: "")))
    }
    func testFindsMateAndTakesWhatIsFree() throws {
        for (fen, want) in [("6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1", ["d1d8"]), ("r1bqkb1r/pppp1ppp/2n2n2/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR w KQkq - 0 1", ["h5f7"]), ("4k3/8/8/3q4/8/8/8/3RK3 w - - 0 1", ["d1d5"]), ("k7/8/8/8/8/8/1r6/K6r w - - 0 1", ["a1b2"])] {
            let b = try XCTUnwrap(ChessBoard(fen)), m = ChessEngine().best(b, seconds: 1); XCTAssertTrue(want.contains(m?.text ?? "none"), "\(fen) \(m?.text ?? "none")")
        }
        XCTAssertNil(ChessEngine().best(try XCTUnwrap(ChessBoard("R5k1/5ppp/8/8/8/8/8/K7 b - - 0 1")), seconds: 0.2), "mated")
    }
}
