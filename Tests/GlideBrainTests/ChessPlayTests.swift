import GlideKit
import XCTest
@testable import GlideBrain

/// A page with a chess board against the computer, in every form a site may give it.
private final class ChessPage: FakePage, Eyes, Hands, Reflexes, GameEyes, @unchecked Sendable {
    enum Letters { case none, inside, outside }
    let lock = NSLock(), side: CGFloat, whiteBelow: Bool, letters: Letters, list: Bool, lookMs: Double, answerMs: Double, last: Int
    var b = ChessBoard()!, sans: [String] = [], answerAt = 0.0, d: Dice, mineMoves = 0, waits: [Double] = [], myTurnAt = nowMs(), photos = 0, wrong = 0, sees = true, over = false, foe: ChessEngine?
    init(side: CGFloat = 60, whiteBelow: Bool = true, letters: Letters = .inside, list: Bool = true, look: Double = 0, answer: Double = 60, last: Int = 6, seed: UInt64 = 1) {
        self.side = side; self.whiteBelow = whiteBelow; self.letters = letters; self.list = list; lookMs = look; answerMs = answer; self.last = last; d = Dice(s: seed); super.init()
        if !whiteBelow { answerAt = nowMs() + 30 }
    }
    private func lk<T>(_ f: () -> T) -> T { lock.withLock(f) }
    private var board: CGRect { CGRect(x: 130, y: 110, width: 8 * side, height: 8 * side) }
    private func cell(_ s: Int) -> CGRect { let i = ChessSight.place(s, whiteBelow); return CGRect(x: board.minX + CGFloat(i % 8) * side, y: board.minY + CGFloat(i / 8) * side, width: side, height: side) }
    private func san(_ m: ChessMove) -> String { let p = Int(abs(b.sq[m.from])); if p == 6, abs(m.to - m.from) == 2 { return m.to > m.from ? "O-O" : "O-O-O" }; let n = ChessMove.name(m.from) + "x" + ChessMove.name(m.to); return (p == 1 ? n : String(Array(" PNBRQK")[p]) + n) + (m.promotion != 0 ? "=" + ["", "P", "N", "B", "R", "Q"][Int(abs(m.promotion))] : "") }
    private func make(_ m: ChessMove) { sans.append(san(m)); b.make(m) }
    private func move() { if answerAt > 0, nowMs() > answerAt { answerAt = 0; let l = b.legal; if let m = foe?.best(b, seconds: 0.03) ?? l.randomElement(using: &d) { make(m) }; myTurnAt = nowMs() } }
    private func snap() -> Snapshot {
        move(); var e: [ScreenElement] = [], w = "Chess. Playing against the computer. \(mineMoves >= last ? "Game aborted" : "")\n"; if mineMoves >= last { over = true }
        if letters != .none { for i in 0..<8 {
            let f = cell(whiteBelow ? i : 56 + i), r = cell(whiteBelow ? i * 8 : i * 8 + 7)
            e.append(item(20 + i, String(Array("abcdefgh")[i]), letters == .inside ? CGRect(x: f.maxX - 12, y: f.maxY - 15, width: 8, height: 13) : CGRect(x: f.midX - 4, y: f.maxY + 5, width: 8, height: 13)))
            e.append(item(40 + i, "\(i + 1)", letters == .inside ? CGRect(x: r.minX + 3, y: r.minY + 2, width: 8, height: 13) : CGRect(x: r.minX - 16, y: r.midY - 7, width: 8, height: 13)))
        } }
        if list { for (i, m) in sans.enumerated() { w += (i % 2 == 0 ? "\(i / 2 + 1). " : "") + m + " " } }
        var s = Snapshot(app: app, window: "Chess", elements: e, text: ""); s.page = w; return s
    }
    override func draw(_ c: CGContext) {
        for s in 0..<64 { let r = cell(s); box(c, r, (s / 8 + s) % 2 == 0 ? 0x769656 : 0xEEEED2); let p = b.sq[s]; if p != 0 { let q = r.insetBy(dx: side * 0.2, dy: side * 0.16); box(c, q, 0x222222, round: q.width / 2); box(c, q.insetBy(dx: 2, dy: 2), p > 0 ? 0xFAFAFA : 0x444444, round: q.width / 2 - 2) } }
    }
    func frontApp() async -> AppRef? { app }
    func app(named: String) async -> AppRef? { app }
    func look(at a: AppRef) async throws -> Snapshot { if lookMs > 0 { try? await Task.sleep(nanoseconds: UInt64(lookMs * 1e6)) }; return lk { snap() } }
    func target(of a: Action, in s: Snapshot?) async -> CGRect? { nil }
    func perform(_ a: AuthorizedAction) async throws -> ActionResult {
        guard case .drag(let p, let q, _) = a.action else { return ActionResult(ok: false, summary: "no", canUndo: false) }
        try? await Task.sleep(nanoseconds: 120_000_000)
        lk { move(); guard let f = (0..<64).first(where: { cell($0).insetBy(dx: side * 0.15, dy: side * 0.15).contains(p) }), let t = (0..<64).first(where: { cell($0).insetBy(dx: side * 0.15, dy: side * 0.15).contains(q) }), b.white == whiteBelow, let m = b.legal.first(where: { $0.from == f && $0.to == t && [0, 5].contains(abs($0.promotion)) }) else { if p != q { wrong += 1 }; return }
            waits.append(nowMs() - myTurnAt); make(m); mineMoves += 1; if mineMoves < last { answerAt = nowMs() + answerMs } }
        return ActionResult(ok: true, summary: "played", canUndo: false)
    }
    func undoLast() async throws -> ActionResult { ActionResult(ok: true, summary: "", canUndo: false) }
    func picture(of app: AppRef, _ s: Snapshot) async -> (picture: GamePicture, page: CGRect)? { lk { photos += 1; return sees ? (picture(), frame) : nil } }
    func glance(app: AppRef, snapshot: Snapshot) async -> String? { nil }
    func run(_ plan: ReflexPlan, app: AppRef, snapshot: Snapshot, request: Request, live: @escaping @Sendable () -> Bool, show: @escaping @Sendable (Int) async -> Bool) async -> ReflexReport { ReflexReport(.stopped) }
}

final class ChessPlayTests: XCTestCase {
    private func play(_ p: ChessPage, _ t: String = "play chess against the computer") async -> AgentOutcome {
        let a = GlideAgent(eyes: p, hands: p, gate: FakeGate(), presenter: Screen(), lane: NoLane(), context: NoFacts(), stop: StopSignal(), fast: FakeModel("fast", []), strong: FakeModel("strong", []), routines: RoutineStore(file: URL(fileURLWithPath: "/tmp/gl-\(UUID().uuidString.prefix(8))/r.json")))
        a.reflex = p; return await a.handle(Request(text: t, origin: .typed))
    }
    func testEveryKindOfBoard() async {
        for (n, p) in [("inside", ChessPage()), ("outside", ChessPage(letters: .outside)), ("flipped, outside", ChessPage(whiteBelow: false, letters: .outside)), ("small", ChessPage(side: 24, letters: .outside)), ("no letters", ChessPage(letters: .none)), ("no letters, flipped", ChessPage(whiteBelow: false, letters: .none)),
                       ("no list of moves", ChessPage(list: false)), ("neither, flipped, small", ChessPage(side: 30, whiteBelow: false, letters: .none, list: false)), ("no picture", { let p = ChessPage(); p.sees = false; return p }())] {
            let o = await play(p); XCTAssertEqual(o.kind, .done, "\(n): \(o.text)"); XCTAssertEqual(p.mineMoves, 6, n); XCTAssertEqual(p.wrong, 0, n)
        }
    }
    func testTimePerMove() async {
        var all: [Double] = []      // against an opponent that plays sensibly, so the games are like each other
        for _ in 0..<2 { let p = ChessPage(look: 80, answer: 400, last: 14); p.foe = ChessEngine(); let o = await play(p); XCTAssertEqual(o.kind, .done); all += p.waits.dropFirst(5) }
        let w = all.sorted(); print("MEASURED chess: from the computer's move to ours, after the opening, \(w.count) moves, median \(Int(w[w.count / 2])) ms, slowest \(Int(w.last!)) ms, looks of 80 ms, a drag of 120 ms")
    }
    func testABoardIsFoundInItsPictureOnly() throws {
        for (side, white) in [(CGFloat(60), true), (24, false), (77, true)] {
            let p = ChessPage(side: side, whiteBelow: white, letters: .none), i = p.picture(), f = try XCTUnwrap(Lattice.chess(i), "\(side)"); XCTAssertEqual(f.minX, 130, accuracy: 2); XCTAssertEqual(f.width, 8 * side, accuracy: 3)
            XCTAssertEqual(ChessSight(i, f)?.holds(ChessBoard()!), white)
        }
        XCTAssertNil(Lattice.chess(TilePage().picture())); XCTAssertNil(Lattice.chess(SudokuPage(String(repeating: "0", count: 81)).picture())); XCTAssertNil(Lattice.chess(MinePage(8, 8, 9, seed: 1).picture()))
    }
    func testAnotherBoardIsNotGuessed() throws {
        let b = ChessBoard()!, p = ChessPage(letters: .none); let f = try XCTUnwrap(Lattice.chess(p.picture())), s = try XCTUnwrap(ChessSight(p.picture(), f)); XCTAssertEqual(s.moves(from: b, true), [])
        for m in ["e4", "e5", "Nf3", "Nc6"] { b.make(b.move(m)!) }; XCTAssertNil(s.moves(from: b, true), "four moves away")
    }
}
