import GlideKit
import XCTest
@testable import GlideBrain

final class GameSolverTests: XCTestCase {
    func testTilesSlideAsTheRulesSay() throws {
        func b(_ v: [Int]) throws -> Twenty48.Board { try XCTUnwrap(Twenty48.board(v)) }
        let s = try b([2, 2, 4, 0, 0, 0, 0, 2, 4, 4, 4, 4, 8, 0, 8, 16])
        XCTAssertEqual(Twenty48.tiles(Twenty48.move(s, .left)), [4, 4, 0, 0, 2, 0, 0, 0, 8, 8, 0, 0, 16, 16, 0, 0]); XCTAssertEqual(Twenty48.tiles(Twenty48.move(s, .right)), [0, 0, 4, 4, 0, 0, 0, 2, 0, 0, 8, 8, 0, 0, 16, 16])
        XCTAssertEqual(Twenty48.tiles(Twenty48.move(s, .up)), [2, 2, 8, 2, 4, 4, 8, 4, 8, 0, 0, 16, 0, 0, 0, 0]); XCTAssertEqual(Twenty48.tiles(Twenty48.move(s, .down)), [0, 0, 0, 0, 2, 0, 0, 2, 4, 2, 8, 4, 8, 4, 8, 16])
        XCTAssertNil(Twenty48.board([3] + [Int](repeating: 0, count: 15))); XCTAssertNil(Twenty48().best(try b([2, 4, 2, 4, 4, 2, 4, 2, 2, 4, 2, 4, 4, 2, 4, 2])), "stuck")
    }
    func testTicTacToeNeverLoses() {
        // Every way the other side can play, from both seats.
        func lost(_ b: [Int], _ mine: Bool) -> Int {
            let w = TicTacToe.winner(b); if w != 0 { return w < 0 ? 1 : 0 }; if !b.contains(0) { return 0 }
            if mine { var n = b; n[TicTacToe.best(b)!] = 1; return lost(n, false) }
            return (0..<9).filter { b[$0] == 0 }.reduce(0) { var n = b; n[$1] = -1; return $0 + lost(n, true) }
        }
        XCTAssertEqual(lost([Int](repeating: 0, count: 9), true), 0); XCTAssertEqual(lost([Int](repeating: 0, count: 9), false), 0)
    }
    func testConnectFourWinsAndBlocks() throws {
        func rows(_ s: String) -> [Int] { s.filter { !$0.isWhitespace }.map { $0 == "x" ? 1 : $0 == "o" ? -1 : 0 } }
        let win = rows("....... ....... ....... ....... ....... ooo.xxx"), block = rows("....... ....... ....... ....... .x..... xooo...")
        XCTAssertEqual(ConnectFour().best(try XCTUnwrap(ConnectFour.Board(win)), seconds: 0.1), 3); XCTAssertEqual(ConnectFour().best(try XCTUnwrap(ConnectFour.Board(block)), seconds: 0.1), 4)
        XCTAssertNil(ConnectFour.Board(rows("x...... ....... ....... ....... ....... .......")), "a disc cannot float"); XCTAssertNil(ConnectFour.Board([Int](repeating: 0, count: 41)))
    }
    func testSudokuOnlyWithOneAnswer() throws {
        let p = "800000000003600000070090200050007000000045700000100030001000068008500010090000400".map { $0.wholeNumberValue! }, s = try XCTUnwrap(Sudoku.solve(p))
        XCTAssertTrue(zip(p, s).allSatisfy { $0 == 0 || $0 == $1 }); for i in 0..<9 { XCTAssertEqual(Set((0..<9).map { s[i * 9 + $0] }).count, 9); XCTAssertEqual(Set((0..<9).map { s[$0 * 9 + i] }).count, 9) }
        XCTAssertNil(Sudoku.solve([Int](repeating: 0, count: 81)), "many answers"); var bad = p; bad[1] = 8; XCTAssertNil(Sudoku.solve(bad))
    }
    func testMinesLogic() throws {
        // One mine beside the 1s: the cell that both rule out is safe.
        let m = Mines(wide: 3, high: 2, mines: 1), n = try XCTUnwrap(m.next([1, 1, 0, -1, -1, 0].map { $0 })); XCTAssertFalse(n.open.isEmpty)
        let sure = try XCTUnwrap(Mines(wide: 4, high: 2, mines: 1).next([0, 1, 1, 1, 0, 1, -1, -1])); XCTAssertTrue(sure.sure); XCTAssertEqual(sure.open, [7])
        XCTAssertNil(Mines(wide: 3, high: 1, mines: 1).next([0, 2, -1]), "a 2 with one place cannot be")
    }
    func testWordMarksAndGuesses() throws {
        func m(_ g: String, _ w: String) -> [Int] { let x = WordGuess.marks(Array(g.utf8), for: Array(w.utf8)); return (0..<g.count).map { x / Int(pow(3.0, Double($0))) % 3 } }
        XCTAssertEqual(m("speed", "abide"), [0, 0, 1, 0, 1]); XCTAssertEqual(m("allee", "eagle"), [1, 1, 0, 1, 2])
        var lost: [String] = []
        for (fr, words) in [(false, ["crane", "mummy", "hoard", "stove", "vivid", "jaunt", "epoxy", "knoll"]), (true, ["table", "fleur", "neige", "poire", "verre", "chien"])] { for w in words {
            var g = WordGuess(length: 5, french: fr), ok = false
            for k in 0..<6 { guard let x = g.next(tries: 6 - k) else { break }; if x == w { ok = true; break }; g.learn(x, m(x, w).map { WordGuess.Mark(rawValue: $0)! }) }
            if !ok { lost.append(w) }
        } }
        XCTAssertEqual(lost, []); XCTAssertTrue(Set(WordList.english).count == WordList.english.count && WordList.english.allSatisfy { $0.utf8.count == 5 } && WordList.french.allSatisfy { $0.utf8.count == 5 })
        var g = WordGuess(length: 5, french: false); XCTAssertFalse(g.learn("crane", [.right, .right, .right, .right, .present]), "no word fits that")
    }
}

final class GamePlayerTests: XCTestCase {
    override class func setUp() { setvbuf(stdout, nil, _IOLBF, 0) }
    private func won(_ r: GamePlayer.Result, _ what: String = "", file: StaticString = #filePath, line: UInt = #line) { if case .over = r { return }; XCTFail("\(what) \(r)", file: file, line: line) }
    func testPlays2048FromThePageAlone() async {
        let p = TilePage(); p.goal = 1024; p.crowd(TilePage.crowded); let t = nowMs(), r = await p.play(.tiles, pictures: false, think: 0); won(r); XCTAssertTrue(p.isOver, "\(r)")
        print("MEASURED 2048 page: \(p.keysSent) keys in \(Int(nowMs() - t)) ms, highest \(Twenty48.tiles(p.b).max()!)")
    }
    /// Whatever a page does in the middle of it, the game goes on until no tile can move.
    func testA2048EndsOnlyWhenNothingMoves() async {
        let cases: [(String, (TilePage) -> Void)] = [
            ("plain", { _ in }), ("no word at the end", { $0.over = nil }), ("slides for half a second", { $0.slide = 520; $0.crowd([1024, 512, 1024, 512, 256, 1024, 512, 1024, 1024, 512, 1024, 256, 16, 32, 0, 64]) }), ("scrolls", { $0.scrollEvery = 4 }), ("loses keys", { $0.dropEvery = 4 }), ("board gone for a moment", { $0.goneEvery = 6 }),
            ("a panel at the goal", { $0.goal = 1024; $0.panel = true }), ("a win without a panel", { $0.goal = 1024 }), ("needs a click first", { $0.needsClick = true }), ("another tab in front", { $0.awayEvery = 6 }), ("an advert with a price", { $0.words += " Save $5 today" }),
        ]
        // Side by side: they mostly wait for their pages.
        await withTaskGroup(of: Void.self) { all in for (n, set) in cases { all.addTask {
            let p = TilePage(); p.crowd(TilePage.crowded); set(p); let t = nowMs(), r = await p.play(.tiles, pictures: n != "scrolls", think: 0); self.won(r, n); XCTAssertTrue(p.isOver, "\(n): \(r)"); XCTAssertLessThanOrEqual(p.keysWhileAway, 1, n); XCTAssertLessThan(p.keysSent, 60, "\(n): keys that do nothing")
            if n == "a panel at the goal" { XCTAssertEqual(p.clicksOnPanel, 1) } else if n != "needs a click first" { XCTAssertEqual(p.clicks, 0, n) }
            print("MEASURED 2048 \(n): \(p.keysSent) keys in \(Int(nowMs() - t)) ms, highest \(Twenty48.tiles(p.b).max()!)")
        } } }
    }
    func testAnEndedOrFrozen2048IsHandedOver() async {
        let p = TilePage(); p.crowd([2, 4, 2, 4, 4, 2, 4, 2, 2, 4, 2, 4, 4, 2, 4, 2]); p.words += " Game over!"; let r = await p.play(.tiles); guard case .unread = r else { return XCTFail("\(r)") }; XCTAssertEqual(p.keysSent, 0, "a new game has to be started first")
        let q = TilePage(); q.crowd(TilePage.crowded); q.slide = .infinity; q.pressed("left"); q.slide = 0; let o = await q.play(.tiles); guard case .unread = o else { return XCTFail("\(o)") }
    }
    func testA2048WithoutNumbersIsLeftAlone() async { let p = TilePage(); p.hidesNumbers = true; let r = await p.play(.tiles, pictures: false); guard case .unread = r else { return XCTFail("\(r)") } }
    func testGuessesAWordFromTheNamesOfTheCells() async { for w in ["crane", "vivid", "month"] { let p = WordPage(w); won(await p.play(.letters, pictures: false), w); XCTAssertEqual(p.rows.last?.0, w) } }
    func testGuessesAWordFromTheColours() async { for w in ["hoard", "epoxy"] { let p = WordPage(w, named: false); won(await p.play(.letters), w); XCTAssertEqual(p.rows.last?.0, w) } }
    func testAWordThatIsNotTakenIsReplaced() async { let p = WordPage("month"); p.refuses = ["slate"]; won(await p.play(.letters)); XCTAssertEqual(p.rows.last?.0, "month") }
    func testSixLetters() async { let p = WordPage("planet"); won(await p.play(.letters)); XCTAssertEqual(p.rows.last?.0, "planet") }
    func testSolvesASudokuWithKeysOrThePageKeys() async {
        for keys in [true, false] { let p = SudokuPage("530070000600195000098000060800060003400803001700020006060000280000419005000080079"); p.takesKeys = keys; won(await p.play(.sudoku)); XCTAssertEqual(p.v, Sudoku.solve(p.given)!) }
    }
    func testClearsMines() async {
        var won = 0, read = 0; for s in 1...6 { let p = MinePage(9, 9, 10, seed: UInt64(s), two: s % 2 == 0), r = await p.play(.mines); if case .over = r { read += 1 }; if p.words.contains("You win") { won += 1 } else { XCTAssertTrue(p.lost, "\(r)") } }
        print("MEASURED mines pages: \(won) of 6 won, \(read) read to the end"); XCTAssertEqual(read, 6); XCTAssertGreaterThanOrEqual(won, 3)
    }
    func testFindsAllPairs() async { let p = PairPage(16, seed: 3); won(await p.play(.pairs)); XCTAssertEqual(p.gone.count, 16) }
    func testRowsAgainstTheComputer() async {
        for (w, h, l) in [(3, 3, true), (3, 3, false), (7, 6, false)] { let p = RowPage(w, h, seed: 4, lines: l), r = await p.play(w == 3 ? .tictactoe : .four); won(r); guard case .over(let t) = r else { continue }; XCTAssertFalse(t.contains("computer won"), t); XCTAssertTrue(p.over) }
    }
    func testABoardInAPhotoOrNoBoardIsNotPlayed() async {
        final class Empty: FakePage, @unchecked Sendable {}
        for (k, t) in [(GameScreen.Kind.mines, "Minesweeper, reveal the board, 10 mines"), (.pairs, "Memory game, match the pairs of cards"), (.tictactoe, "Tic tac toe against the computer"), (.sudoku, "Sudoku")] { let p = Empty(); p.words = t; let r = await p.play(k); guard case .unread = r else { XCTFail("\(k) \(r)"); continue }; XCTAssertEqual(p.clicks + p.keysSent, 0) }
    }
}

/// 2048 on pages that are only drawings, as the real one is: nothing names a tile.
final class DrawnTilesTests: XCTestCase {
    override class func setUp() { setvbuf(stdout, nil, _IOLBF, 0) }
    func testEveryTileIsReadInEveryStyle() throws {
        var bad: [String] = [], n = 0
        for i in DrawnTiles.styles.indices { let p = DrawnTiles(i, seed: 1); p.slide = 0; p.swell = 0
            for shift in 0..<16 {
                p.b = Twenty48.board((0..<16).map { let k = ($0 * 5 + shift) % 14; return k == 0 ? 0 : 1 << min(13, k) })!; let x = p.picture(), eye = TileReader()
                let l = try XCTUnwrap(Lattice.all(x.patches(in: p.frame).filter { $0.fill > 0.5 }.map(\.box)).first { $0.columns == 4 && $0.rows == 4 }, p.style.name)
                for (c, want) in zip(eye.cells(x, l), Twenty48.tiles(p.b)) { n += 1; let r = eye.look(c); if r != (want == 0 ? .empty : .tile(want)) { bad.append("\(p.style.name) \(want): \(r)") } }
            }
        }
        let wrong = bad.filter { !$0.hasSuffix("unclear") }
        print("MEASURED tiles read cold: \(n - bad.count) of \(n), \(wrong.count) wrong"); print(Dictionary(grouping: bad) { $0 }.mapValues(\.count)); XCTAssertEqual(wrong, []); XCTAssertLessThan(bad.count, n / 20)
    }
    /// The first moves of a new game, where nothing is known yet, in every style.
    func testAFreshGameIsReadFromTheFirstMove() async {
        await withTaskGroup(of: Void.self) { all in for s in 0..<12 { if s >= 4 { await all.next() }; all.addTask {
            let p = DrawnTiles(s, seed: UInt64(1_000 + s)); p.slide = 16; p.swell = 10; let (r, g) = await p.run(goal: 16, think: 0, look: 1)
            guard case .over = r else { return XCTFail("\(p.style.name) \(s): \(r)") }; XCTAssertEqual(p.wrong, 0, "\(p.style.name) \(s)"); XCTAssertEqual(g.corrected, 0, "\(p.style.name) \(s)")
        } } }
    }
    func testStopsAtTheTileTheUserNamed() async {
        let p = DrawnTiles(0, seed: 3), (r, g) = await p.run(goal: 64); guard case .over(let t) = r else { return XCTFail("\(r)") }
        XCTAssertEqual(p.best, 64); XCTAssertTrue(t.contains("64") && t.contains("\(p.points) points") && t.contains("\(p.moved) moves"), t); XCTAssertEqual(p.wrong, 0); XCTAssertEqual(p.early, 0); XCTAssertEqual(g.corrected, 0)
    }
    func testScrollAndLostKeysAndNoWordAtTheEnd() async {
        for k in 0..<3 {
            let p = DrawnTiles(k, seed: 9); p.b = Twenty48.board(TilePage.crowded)!; if k == 0 { p.scrollAt = 5 }; if k == 1 { p.dropEvery = 4 }; if k == 2 { p.overText = nil }
            let (r, _) = await p.run(think: 0); guard case .over(let t) = r else { XCTFail("\(k) \(r)"); continue }; XCTAssertTrue(p.isOver, "\(k) \(t)"); XCTAssertEqual(p.wrong, 0, "\(k)"); XCTAssertEqual(p.early, 0, "\(k)")
        }
    }
    func testTheGoalInTheUsersWords() {
        for (t, n) in [("Open 2048 and play until you reach the 512 tile.", 512), ("play 2048 until you get to 1,024", 1024), ("joue à 2048 jusqu'à la tuile 256", 256), ("joue à 2048 jusqu’à atteindre 1024", 1024), ("play 2048 and reach 2048", 2048), ("play 2048", nil), ("play 2048 and get the highest score possible", nil), ("play 2048 until you lose", nil), ("play 2048 until you get 512 points", nil), ("joue à 2048 jusqu'à ce que tu perdes", nil)] as [(String, Int?)] { XCTAssertEqual(GamePlayer.goal(t), n, t) }
    }
    /// Whole games on fresh seeds. A long run by hand: DRAWN_SEEDS=101-112 DRAWN_FAST=1. With the timing of a real page: DRAWN_GOAL=256
    func testWholeGames() async throws {
        let e = ProcessInfo.processInfo.environment; guard let r = e["DRAWN_SEEDS"]?.split(separator: "-").compactMap({ UInt64($0) }), r.count == 2 else { throw XCTSkip("set DRAWN_SEEDS=101-112") }
        for s in r[0]...r[1] {
            let p = DrawnTiles(Int(s), seed: s); let fast = e["DRAWN_FAST"] != nil; if fast { p.slide = 16; p.swell = 10 }; let t = nowMs(), (o, g) = await p.run(goal: e["DRAWN_GOAL"].flatMap { Int($0) }, look: fast ? 1 : 25), sec = (nowMs() - t) / 1000
            print("GAME seed \(s) \(p.style.name): score \(p.points) best \(p.best) moves \(p.moved) in \(Int(sec)) s, \(String(format: "%.2f", Double(p.moved) / sec)) a second, keys \(p.keysSent), wrong \(p.wrong), early \(p.early), thrown out \(g.rejected), corrected \(g.corrected), over \(p.isOver); \(o)"); if e["DRAWN_GOAL"] == nil { XCTAssertTrue(p.isOver) }; XCTAssertEqual(p.wrong, 0)
        }
    }
}

final class GameScreenTests: XCTestCase {
    private func page(_ t: String, _ e: [ScreenElement] = []) -> Snapshot { let p = FakePage(); p.words = t; p.extra = e; return p.snapshot() }
    func testKnownByTheRulesNeverByTheName() {
        for (t, k) in [("Join the numbers and get to the 2048 tile!", GameScreen.Kind.tiles), ("Fusionnez les tuiles", .tiles), ("Fill every row and column with 1 to 9", .sudoku), ("10 mines left. Flag the mines", .mines), ("Retournez les cartes et trouvez les paires", .pairs), ("Tic Tac Toe. Your turn. Play against the computer", .tictactoe), ("Puissance 4 contre l'ordinateur", .four), ("2048 Score 0 Best 0 New Game", .tiles), ("Join the tiles to 2048. Save $5 today", .tiles)] { XCTAssertEqual(GameScreen.all(page(t)).first?.kind, k, t) }
        for t in ["Quarterly numbers for the team", "Welcome to 2048.example", "Three in a row", "Mines and quarries of Wales", "Wine and food pairs", "My calendar"] { XCTAssertEqual(GameScreen.all(page(t)).map(\.kind), [], t) }
    }
    func testWhichGameARequestMeans() {
        let s = page("2048\nJoin the tiles\nScore 0\nNew Game")
        for t in ["Play", "Play this game", "Play for 5 minutes", "play for half an hour", "Play this game perfectly", "Play this like a pro", "Joue à ce jeu comme un pro", "Joue ici pendant dix minutes", "Joue le mieux possible", "play it as well as you can", "Play a quick game", "play carefully", "Play here until you lose", "Play 2048", "Play the tile game", "Win this one", "joue parfaitement", "Play 3 rounds"] { XCTAssertTrue(GameScreen.isMeant(t, .tiles, s), t) }
        for t in ["Play Krillion", "Play Krillion for 5 minutes", "Play Krillion perfectly", "Joue à Krillion comme un pro", "Joue à Snake", "Play Wordle", "play chess against the computer", "Open Krillion and play it", "Play the Krillion game"] { XCTAssertFalse(GameScreen.isMeant(t, .tiles, s), t) }
        XCTAssertTrue(GameScreen.isMeant("Play chess", nil, page("Chess"))); XCTAssertFalse(GameScreen.isMeant("Play 2048", nil, page("Chess"))); XCTAssertTrue(GameScreen.isMeant("Play Snake", .tiles, page("Snake. Join the tiles")))
    }
    func testALinkTo2048MakesNo2048() {
        let link = ScreenElement(id: 1, role: "link", label: "2048", isWeb: true, frame: .zero), p = page("Snake\nScore 0\nNew Game\n2048", [link]); XCTAssertEqual(GameScreen.all(p, named: "play 2048, then snake").map(\.kind), [])
    }
    func testNeverAgainstAPersonAndNeverForMoney() {
        for t in ["Tic tac toe. Waiting for an opponent", "Tic tac toe. Share this link with a friend. Or play against the computer", "Connect four. Your opponent is Marie. Play vs computer", "Connect four with friends",
                  "Join the tiles to 2048. Place your bet", "Tic tac toe against the computer. Cash out $5", "Memory pairs, match the cards. Win 10 €", "Démineur avec drapeaux, mise minimum 1"] { XCTAssertEqual(GameScreen.all(page(t)).map(\.kind), [], t) }
        // The offer of another game is no opponent.
        let link = ScreenElement(id: 1, role: "link", label: "Play against the computer", isWeb: true, frame: .zero); XCTAssertEqual(GameScreen.all(page("Tic tac toe online Play against the computer", [link])).map(\.kind), [])
    }
    func testTheMarkCountsOnlyWithTheWords() throws {
        let l = Lattice(CGRect(x: 100, y: 100, width: 300, height: 300), columns: 3, rows: 3), s = GameScreen.marked(page("Tic tac toe against the computer"), GameScreen.mark("tictactoe", l)), g = try XCTUnwrap(GameScreen(s))
        XCTAssertEqual(g.lattice?.columns, 3); XCTAssertTrue(g.isMove(l.middle(4), s)); XCTAssertFalse(g.isMove(CGPoint(x: 500, y: 200), s))
        XCTAssertNil(GameScreen(GameScreen.marked(page("My bank"), GameScreen.mark("tictactoe", l)))); XCTAssertNil(GameScreen(GameScreen.marked(page("Sudoku"), GameScreen.mark("tictactoe", l)))?.lattice)
        let link = GameScreen.marked(page("Tic tac toe against the computer", [ScreenElement(id: 3, role: "link", label: "Ad", isWeb: true, frame: l.cell(4))]), GameScreen.mark("tictactoe", l)); XCTAssertFalse(g.isMove(l.middle(4), link)); XCTAssertTrue(g.isMove(l.middle(0), link))
    }
    func testAHalfKeyboardIsNone() { let p = WordPage("crane"); XCTAssertNotNil(GameScreen.keyboard(p.snapshot())); var s = p.snapshot(); s = Snapshot(app: s.app, window: "", elements: s.elements.filter { $0.label != "q" && $0.label != "enter" }, text: ""); XCTAssertNil(GameScreen.keyboard(s)) }
}

/// A browser with 2048 in front, played through the whole agent.
private final class TileMac: TilePage, Eyes, Hands, Reflexes, GameEyes, @unchecked Sendable {
    let lock = NSLock(); var advert = 0, busy = 0, advertShown = false, presses = 0
    private func lk<T>(_ f: () throws -> T) rethrows -> T { try lock.withLock(f) }
    func frontApp() async -> AppRef? { app }
    func app(named: String) async -> AppRef? { app }
    func look(at a: AppRef) async throws -> Snapshot { lk { hidesNumbers = advertShown; extra = advertShown ? [item(77, "Close advert", CGRect(x: 700, y: 80, width: 40, height: 40), "button")] : []; return snapshot() } }
    func target(of a: Action, in s: Snapshot?) async -> CGRect? { nil }
    func perform(_ a: AuthorizedAction) async throws -> ActionResult {
        try lk {
            switch a.action {
            case .key(let k): keysSent += 1; if busy > 0, keysSent % busy == 0 { throw GlideError.unsupported("the user is typing") }; if !advertShown { pressed(k); if advert > 0, taken == advert { advertShown = true } }
            case .drag(let p, _, _): clicks += 1; clicked(p)
            case .press: presses += 1; advertShown = false
            default: return ActionResult(ok: false, summary: "no", canUndo: false)
            }
            return ActionResult(ok: true, summary: "Sent", canUndo: false)
        }
    }
    func undoLast() async throws -> ActionResult { ActionResult(ok: true, summary: "", canUndo: false) }
    func picture(of app: AppRef, _ s: Snapshot) async -> (picture: GamePicture, page: CGRect)? { lk { (picture(), frame) } }
    func glance(app: AppRef, snapshot: Snapshot) async -> String? { nil }
    func run(_ plan: ReflexPlan, app: AppRef, snapshot: Snapshot, request: Request, live: @escaping @Sendable () -> Bool, show: @escaping @Sendable (Int) async -> Bool) async -> ReflexReport { ReflexReport(.stopped) }
}
final class GameAgentTests: XCTestCase {
    private func play(_ p: TileMac, _ t: String, _ gate: FakeGate = FakeGate(), _ script: [FakeModel.Reply] = []) async -> (AgentOutcome, FakeModel) {
        let m = FakeModel("fast", script), a = GlideAgent(eyes: p, hands: p, gate: gate, presenter: Screen(), lane: NoLane(), context: NoFacts(), stop: StopSignal(), fast: m, strong: FakeModel("strong", []), routines: RoutineStore(file: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("gl-\(UUID().uuidString.prefix(8))/r.json")))
        a.reflex = p; if ProcessInfo.processInfo.environment["GAME_TRACE"] != nil { a.onTrace = { t in if !t.hasPrefix("act") { print("TRACE", Int(nowMs()) % 1_000_000, t) } } }; return (await a.handle(Request(text: t, origin: .typed)), m)
    }
    func testAWholeGameWithoutTheModel() async {
        for t in ["play 2048", "play 2048 and don't stop until it is over", "joue à 2048 et ne t'arrête pas"] { let p = TileMac(); p.crowd(TilePage.crowded); let (o, m) = await play(p, t); XCTAssertEqual(o.kind, .done, "\(t): \(o.text)"); XCTAssertTrue(p.isOver, t); XCTAssertEqual(m.prompts.count, 0, t) }
        let p = TileMac(); p.crowd(TilePage.crowded); _ = await play(p, "do not play 2048"); XCTAssertEqual(p.keysSent, 0)
    }
    /// A good game is longer than any other task may be.
    func testALongGameGoesPastTheLimitOfOtherTasks() async {
        let p = TileMac(); p.d = Dice(s: 11); p.panel = true; let t = nowMs(), (o, m) = await play(p, "play 2048")
        print("MEASURED 2048 whole game, simulated page: \(p.keysSent) keys in \(Int(nowMs() - t)) ms, highest \(Twenty48.tiles(p.b).max()!), \(m.prompts.count) model turns; \(o.text)")
        XCTAssertEqual(o.kind, .done, o.text); XCTAssertTrue(p.isOver, o.text); XCTAssertEqual(m.prompts.count, 0)
    }
    func testTheUserAtTheKeyboardAndAScreenThatMovedOnEndNothing() async {
        let p = TileMac(), g = FakeGate(); p.crowd(TilePage.crowded); p.busy = 3; g.agains = Array(repeating: "The app changed. Look again.", count: 9); let (o, m) = await play(p, "play 2048", g); XCTAssertEqual(o.kind, .done, o.text); XCTAssertTrue(p.isOver); XCTAssertEqual(m.prompts.count, 0)
    }
    func testAfterAnAdvertWasClosedTheGameGoesOn() async {
        let p = TileMac(); p.crowd(TilePage.crowded); p.advert = 5; let (o, m) = await play(p, "play 2048", FakeGate(), [.say("press|e77\nwait|0"), .say("wait|0")])
        XCTAssertEqual(o.kind, .done, o.text); XCTAssertTrue(p.isOver, o.text); XCTAssertEqual(p.presses, 1); XCTAssertLessThanOrEqual(m.prompts.count, 2)
    }
}

/// The same through the whole agent, with a board that is only a drawing.
private final class DrawnMac: DrawnTiles, Eyes, Hands, Reflexes, GameEyes, @unchecked Sendable {
    let lock = NSLock(); var noPicture = false, presses = 0, newGames = 0
    private func lk<T>(_ f: () throws -> T) rethrows -> T { try lock.withLock(f) }
    func frontApp() async -> AppRef? { app }
    func app(named: String) async -> AppRef? { app }
    func look(at a: AppRef) async throws -> Snapshot { lk { snapshot() } }
    func target(of a: Action, in s: Snapshot?) async -> CGRect? { nil }
    func perform(_ a: AuthorizedAction) async throws -> ActionResult {
        lk { switch a.action { case .key(let k): keysSent += 1; pressed(k); case .press(let id): presses += 1; if id == 4 { newGames += 1 }; popup = false; covered = false; if id == 4, isOver { restart() }; default: break } }
        return ActionResult(ok: true, summary: "Sent", canUndo: false)
    }
    func undoLast() async throws -> ActionResult { ActionResult(ok: true, summary: "", canUndo: false) }
    func picture(of app: AppRef, _ s: Snapshot) async -> (picture: GamePicture, page: CGRect)? { lk { noPicture || other != nil ? nil : (picture(), frame) } }
    func glance(app: AppRef, snapshot: Snapshot) async -> String? { nil }
    func run(_ plan: ReflexPlan, app: AppRef, snapshot: Snapshot, request: Request, live: @escaping @Sendable () -> Bool, show: @escaping @Sendable (Int) async -> Bool) async -> ReflexReport { ReflexReport(.stopped) }
}
final class DrawnAgentTests: XCTestCase {
    private func play(_ p: DrawnMac, _ t: String, _ script: [FakeModel.Reply] = []) async -> (AgentOutcome, FakeModel) {
        let m = FakeModel("fast", script), a = GlideAgent(eyes: p, hands: p, gate: FakeGate(), presenter: Screen(), lane: NoLane(), context: NoFacts(), stop: StopSignal(), fast: m, strong: FakeModel("strong", Array(repeating: .say("key|down"), count: 9)), routines: RoutineStore(file: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("gl-\(UUID().uuidString.prefix(8))/r.json")))
        a.reflex = p; if ProcessInfo.processInfo.environment["GAME_TRACE"] != nil { a.onTrace = { t in if !t.hasPrefix("act") { print("TRACE", t) } } }; return (await a.handle(Request(text: t, origin: .typed)), m)
    }
    func testTheTutorialIsClosedAndTheSolverPlaysToTheEnd() async {
        let p = DrawnMac(0, seed: 21); p.b = Twenty48.board(TilePage.crowded)!; p.popup = true; let (o, m) = await play(p, "play 2048 until you lose, get the highest score possible", [.say("press|e7\nwait|0"), .say("wait|0")])
        XCTAssertEqual(o.kind, .done, o.text + o.detail); XCTAssertTrue(p.isOver, o.text); XCTAssertTrue(o.text.contains("Best tile \(p.best)"), o.text); XCTAssertLessThanOrEqual(m.prompts.count, 2); XCTAssertEqual(p.presses, 1); XCTAssertEqual(p.early, 0)
    }
    func testAnAdvertInTheMiddleKeepsMovesAndPoints() async {
        let p = DrawnMac(1, seed: 22); p.coverAt = 9; let (o, m) = await play(p, "play 2048 until you reach the 64 tile", [.say("press|e77\nwait|0"), .say("wait|0")])
        XCTAssertEqual(o.kind, .done, o.text + o.detail); XCTAssertEqual(p.best, 64); XCTAssertTrue(o.text.contains("\(p.moved) moves") && o.text.contains("\(p.points) points"), "\(o.text) but \(p.moved), \(p.points)"); XCTAssertLessThanOrEqual(m.prompts.count, 2)
    }
    func testABoardNobodyCanReadIsNotPlayedBlind() async {
        let p = DrawnMac(0, seed: 23); p.noPicture = true; let (o, _) = await play(p, "play 2048", Array(repeating: .say("key|down\nkey|left"), count: 9))
        XCTAssertEqual(p.keysSent, 0); XCTAssertEqual(o.kind, .needsHelp, o.text); XCTAssertTrue(o.text.contains("blindly"), o.text)
    }
    /// The page lists a score and a "2" for a shortcut, both of which could be tiles. Neither the model nor the player may send a key for that.
    func testNoArrowKeyIsSentForNumbersThatAreNoTiles() async {
        let p = DrawnMac(4, seed: 24); p.noPicture = true; p.points = 16; p.extra = [p.item(30, "2", CGRect(x: 540, y: 640, width: 20, height: 20)), p.item(31, "Score", CGRect(x: 420, y: 52, width: 40, height: 14)), p.item(32, "Best", CGRect(x: 500, y: 52, width: 40, height: 14))]
        let (o, m) = await play(p, "Play 2048 and get the highest score you can.", Array(repeating: .say("key|left\nkey|down\nkey|right"), count: 40)); XCTAssertEqual(p.keysSent, 0); XCTAssertEqual(o.kind, .needsHelp, o.text); XCTAssertLessThan(m.prompts.count, 8)
    }
    /// The arrows of the next game are the model's, though the request also names 2048 and the page links to it.
    func testTheNextGameGetsItsArrowKeys() async {
        for (t, link) in [("Play 2048, then play Snake", true), ("Play 2048, then play Snake", false), ("joue à 2048 puis à Snake", true)] {
            let p = DrawnMac(4, seed: 28); p.other = ("Snake", "games.example/snake", "Snake\nScore\n0\nBest\n12\nNew Game\nUse the arrow keys" + (link ? "\nMore games\n2048" : ""), [p.item(1, "Snake", CGRect(x: 120, y: 70, width: 90, height: 30)), p.item(2, "New Game", CGRect(x: 420, y: 100, width: 120, height: 30), "button")] + (link ? [p.item(3, "2048", CGRect(x: 120, y: 640, width: 60, height: 20), "link")] : []))
            let (o, _) = await play(p, t, [.say("key|up"), .say("key|left"), .say("done|Played Snake.")]); XCTAssertGreaterThanOrEqual(p.keysSent, 1, "\(t): \(o.text)")
        }
    }
    /// Moves that only serve to find the board are made once in a job, however often it tries.
    func testTrialKeysAreSentOncePerJob() async {
        let p = DrawnMac(4, seed: 29); p.noPicture = true; p.extra = [p.item(30, "2", CGRect(x: 200, y: 640, width: 20, height: 20)), p.item(31, "4", CGRect(x: 540, y: 600, width: 20, height: 20))]
        let (o, _) = await play(p, "Play 2048", Array(repeating: .say("wait|0"), count: 20)); XCTAssertLessThanOrEqual(p.keysSent, 10, o.text); XCTAssertEqual(o.kind, .needsHelp, o.text)
    }
    /// "Game over" in the rules, and a board under a panel: this game still runs, and nobody may throw it away.
    func testARunningGameIsNotThrownAway() async {
        let p = DrawnMac(4, seed: 30); p.rules = " When no tile can move, it is game over."; p.popup = true; p.b = Twenty48.board([0, 4, 0, 2, 8, 64, 16, 4, 4, 128, 4, 8, 2, 8, 2, 4])!; let was = p.b
        let (o, _) = await play(p, "Play 2048", Array(repeating: .say("wait|0"), count: 20)); XCTAssertEqual(p.newGames, 0, o.text); XCTAssertEqual(p.b, was)
    }
    /// The site's own end layer lies over the board.
    func testAnEndLayerOverTheBoardMakesWayForANewGame() async {
        let p = DrawnMac(4, seed: 31); p.namesEnd = true; p.points = 3024; p.b = Twenty48.board([2, 4, 64, 2, 8, 64, 16, 4, 4, 128, 4, 8, 2, 8, 2, 4])!
        let (o, _) = await play(p, "Play 2048 until you reach the 32 tile", Array(repeating: .say("wait|0"), count: 9)); XCTAssertEqual(p.newGames, 1, o.text); XCTAssertEqual(p.best, 32, o.text)
    }
    /// "Play Krillion" while a 2048 is open is about another game.
    func testAnotherGameIsNotPlayedOnTheBoardInFront() async {
        for t in ["Play Krillion and get the most niche answers possible", "Play chess against the computer", "Can you play Wordle"] { let p = DrawnMac(4, seed: 25); let (o, _) = await play(p, t, [.say("done|Opened it.")]); XCTAssertEqual(p.keysSent, 0, "\(t): \(o.text)") }
        for t in ["Play this game until you reach the 16 tile", "play it until you reach the 16 tile", "Joue à ce jeu jusqu’à atteindre 16"] { let p = DrawnMac(4, seed: 25); let (o, m) = await play(p, t); XCTAssertGreaterThanOrEqual(p.best, 16, "\(t): \(o.text)"); XCTAssertEqual(m.prompts.count, 0, t) }
    }
    /// The finished game of last time is still on the page: a new one is started, and the old score is not told as the new one.
    func testAFinishedGameMakesWayForANewOne() async {
        let p = DrawnMac(4, seed: 26); p.shrinks = true; p.points = 3024; p.b = Twenty48.board([2, 4, 64, 2, 8, 64, 16, 4, 4, 128, 4, 8, 2, 8, 2, 4])!
        let (o, m) = await play(p, "Play 2048 until you reach the 32 tile", [.say("done|The game is over: 3,024 points.")]); XCTAssertEqual(m.prompts.count, 0); XCTAssertEqual(p.presses, 1); XCTAssertEqual(p.best, 32, o.text); XCTAssertFalse(o.text.contains("3024"), o.text)
    }
    func testAShrinkingBoardAtTheEndIsTheEnd() async {
        let p = DrawnMac(4, seed: 27); p.shrinks = true; p.b = Twenty48.board(TilePage.crowded)!; let (o, _) = await play(p, "play 2048 until you lose"); XCTAssertEqual(o.kind, .done, o.text + o.detail); XCTAssertTrue(p.isOver); XCTAssertTrue(o.text.contains("over") && o.text.contains("Best tile \(p.best)"), o.text); XCTAssertEqual(p.wrong, 0)
    }
}
