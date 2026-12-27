import CoreGraphics
import GlideKit
import XCTest
@testable import GlideSafety

/// Clicks on the board of a small game: only where the user asked to play, never against a person, for money, or on something that does more.
final class GameGateTests: XCTestCase {
    private let l = Lattice(CGRect(x: 100, y: 100, width: 300, height: 300), columns: 3, rows: 3), words = "Tic tac toe. Play against the computer"
    private func page(_ t: String, _ e: [ScreenElement] = [], url: String = "play.example/x", mark: String? = "tictactoe", app a: AppRef = Apps.chrome, window: String = "Game") -> Snapshot {
        var s = snap(a, window, [bar(url)] + e, text: t); s.page = t; return mark.map { GameScreen.marked(s, GameScreen.mark($0, l)) } ?? s
    }
    private func refused(_ a: Assessment) -> Bool { if case .refuse = a { return true }; return false }
    func testOnlyAClickOnTheBoardOfAGameTheUserAskedFor() {
        let at = l.middle(4), click = Action.drag(from: at, to: at, what: "2, 2")
        XCTAssertEqual(assess(click, page(words), req("play tic tac toe")), .safe); XCTAssertEqual(assess(click, page(words), req("joue au morpion")), .safe)
        func e(_ role: String, _ label: String, value: String? = nil) -> ScreenElement { ScreenElement(id: 5, role: role, label: label, value: value, isWeb: true, frame: l.cell(4)) }
        for (n, s, r) in [("not asked", page(words), req("read this page")), ("said not to", page(words), req("do not play")), ("a chat", page(words), req("play", .chat(client: "c"))), ("a person", page("Tic tac toe. Waiting for an opponent. Or play against the computer"), req("play")), ("no computer named", page("Tic tac toe"), req("play")),
                          ("money", page(words + " Place your bet"), req("play")), ("no mark", page(words, mark: nil), req("play")), ("another game's mark", page(words, mark: "mines"), req("play")), ("no game", page("Welcome"), req("play")), ("not a browser", page(words, app: Apps.generic), req("play")),
                          ("a link", page(words, [e("link", "Advert")]), req("play")), ("delete", page(words, [e("button", "Delete account")]), req("play")), ("pay", page(words, [e("button", "Pay now")]), req("play")), ("a price", page(words, [e("text", "", value: "Buy for 9.99 €")]), req("play")), ("send", page(words, [e("button", "Send")]), req("play"))] { XCTAssertTrue(refused(assess(click, s, r)), n) }
        let off = CGPoint(x: 600, y: 200); XCTAssertTrue(refused(assess(.drag(from: off, to: off, what: "x"), page(words), req("play")))); XCTAssertTrue(refused(assess(.drag(from: at, to: l.middle(0), what: "x"), page(words), req("play"))), "a drag is no click")
    }
    func testKeepGoingAfter2048IsPressedAndNothingElseThere() {
        let grid = Lattice(CGRect(x: 100, y: 100, width: 400, height: 400), columns: 4, rows: 4), t = "Join the tiles, get to 2048! You win!"
        func s(_ label: String, _ role: String = "button") -> Snapshot { page(t, [ScreenElement(id: 5, role: role, label: label, isWeb: true, frame: CGRect(x: 160, y: 280, width: 110, height: 40))], mark: nil) }
        let at = CGPoint(x: 215, y: 300), a = Action.drag(from: at, to: at, what: "on")
        XCTAssertEqual(assess(a, GameScreen.marked(s("Keep going"), GameScreen.mark("tiles", grid)), req("play 2048")), .safe)
        XCTAssertEqual(GameScreen(GameScreen.marked(s("Keep going"), GameScreen.mark("tiles", grid)))?.keys["on"], CGRect(x: 160, y: 280, width: 110, height: 40))
        for l in ["Try again", "New game", "Continue to checkout", "Continue with Google"] { XCTAssertNil(GameScreen(GameScreen.marked(s(l), GameScreen.mark("tiles", grid)))?.keys["on"], l) }
        XCTAssertNil(GameScreen(GameScreen.marked(s("Continue", "link"), GameScreen.mark("tiles", grid)))?.keys["on"])
    }
    /// Far more moves in one minute than any other task may make, and the words "don't stop" change nothing about that.
    func testManyMovesInAMinuteAreNoRunAwayLoop() async {
        let s = page("Join the tiles, get to 2048! Save $5 today", mark: nil), r = Rig(s); var n = 0
        for i in 0..<700 { if await r.review(.key(["left", "down"][i % 2]), s, req("play 2048 and don't stop")).authorized != nil { n += 1 } }
        XCTAssertEqual(n, 700)
    }
    func testPlayingWithoutStoppingIsPlaying() {
        for t in ["play 2048", "play 2048 and don't stop", "play 2048 and never stop until it is over", "joue à 2048 et ne t'arrête pas", "joue à 2048 sans t'arrêter", "joue à 2048 sans jamais t'arrêter"] { XCTAssertTrue(Intent.plays(req(t)), t) }
        for t in ["don't play 2048", "do not play", "ne joue pas à 2048"] { XCTAssertFalse(Intent.plays(req(t)), t) }
    }
    func testNumbersOnlyInASudoku() {
        let grid = Lattice(CGRect(x: 100, y: 100, width: 360, height: 360), columns: 9, rows: 9); var s = snap(Apps.chrome, "Game", [bar("play.example/x")], text: "Sudoku"); s.page = "Sudoku"; let on = GameScreen.marked(s, GameScreen.mark("sudoku", grid))
        XCTAssertEqual(assess(.key("5"), on, req("solve this sudoku")), .safe)
        for (k, p, r) in [("5", s, req("solve this sudoku")), ("0", on, req("solve this sudoku")), ("a", on, req("solve this sudoku")), ("5", on, req("read this"))] { XCTAssertNotEqual(assess(.key(k), p, r), .safe, k) }
    }
    func testChessWithoutLettersNeedsTheMarkAndTheComputer() {
        let f = CGRect(x: 100, y: 100, width: 400, height: 400), m = ChessScreen.mark(f, whiteBelow: true), a = Action.drag(from: CGPoint(x: 325, y: 425), to: CGPoint(x: 325, y: 325), what: "e2e4")
        func s(_ t: String, _ mark: Bool = true, _ e: [ScreenElement] = []) -> Snapshot { var s = snap(Apps.chrome, "Chess", [bar("play.example/x")] + e, text: ""); s.page = t; return mark ? GameScreen.marked(s, m) : s }
        XCTAssertEqual(assess(a, s("Chess against the computer"), req("play chess")), .safe)
        XCTAssertTrue(refused(assess(a, s("Chess against the computer", false), req("play chess")))); XCTAssertTrue(refused(assess(a, s("Marie (1500) against you"), req("play chess")))); XCTAssertTrue(refused(assess(a, s("Chess. Ranked match. Play against the computer"), req("play chess"))))
        XCTAssertTrue(refused(assess(a, s("Marie (1500) Play against the computer", true, [ScreenElement(id: 4, role: "link", label: "Play against the computer", isWeb: true, frame: .zero)]), req("play chess"))), "a link to another game")
    }
}
