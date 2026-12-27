import AppKit
import GlideKit
import XCTest
@testable import GlideBrain

/// The real page in a browser without a window, over a small server on this Mac that takes pictures of it and passes on keys. Only when asked for: REAL_PAGE=http://127.0.0.1:8720
/// The reading, the search and the waiting are Skyglide's own. The page's list of words stands in for macOS's, and the picture for the one of the window.
final class RealPage: @unchecked Sendable {
    let at: String, app = AppRef(name: "Google Chrome", bundleID: "com.google.Chrome", pid: 9); var keys: [(at: Double, key: String)] = [], shots = 0, shotMs = 0.0, save: String?
    init(_ at: String) { self.at = at }
    func get(_ p: String) async -> Data? { guard let u = URL(string: at + p), let (d, r) = try? await URLSession.shared.data(from: u), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }; return d }
    private struct Listed: Decodable { struct E: Decodable { let role: String, t: String, x: Double, y: Double, w: Double, h: Double }; let url: String, title: String, els: [E] }
    func snapshot() async -> Snapshot? {
        guard let d = await get("/els"), let l = try? JSONDecoder().decode(Listed.self, from: d) else { return nil }
        let e = l.els.enumerated().map { i, e in let b = e.role == "AXButton" ? "button" : e.role == "AXLink" ? "link" : "text"; return ScreenElement(id: i + 1, role: b, label: b == "text" ? "" : e.t, value: b == "text" ? e.t : nil, isWeb: true, frame: CGRect(x: e.x, y: e.y, width: e.w, height: e.h)) }
        let words = l.els.map(\.t).joined(separator: "\n"); var s = Snapshot(app: app, window: l.title, elements: e, text: words); s.page = words; s.address = l.url.replacingOccurrences(of: "https://", with: ""); return s
    }
    func picture() async -> (picture: GamePicture, page: CGRect)? {
        let t = nowMs(); guard let d = await get("/shot"), let i = NSBitmapImageRep(data: d)?.cgImage else { return nil }
        shots += 1; shotMs += nowMs() - t; if let save { try? d.write(to: URL(fileURLWithPath: "\(save)/last.png")) }
        let scale = Double(ProcessInfo.processInfo.environment["REAL_DPR"] ?? "2")!, f = CGRect(x: 0, y: 0, width: Double(i.width) / scale, height: Double(i.height) / scale)
        return GamePicture(i, frame: f).map { ($0, f) }
    }
    var world: GamePlayer.World {
        GamePlayer.World(see: { await self.snapshot() }, picture: { _ in await self.picture() }, click: { p, _, _ in await self.get("/click?x=\(p.x)&y=\(p.y)") != nil ? .ok : .missed },
                         key: { k, _ in self.keys.append((nowMs(), k)); return await self.get("/key?k=Arrow\(k.capitalized)") != nil ? .ok : .missed }, live: { !Task.isCancelled }, trace: { print("TRACE", self.keys.count, $0) })
    }
}
final class RealTilesTests: XCTestCase {
    override class func setUp() { setvbuf(stdout, nil, _IOLBF, 0) }
    /// Boards cut out of the real page, as the headless browser showed them on 27 December 2026. The file name holds the scale and the tiles.
    private func saved() throws -> [(name: String, picture: CGImage, scale: CGFloat, tiles: [Int])] {
        let at = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/real2048")
        return try FileManager.default.contentsOfDirectory(at: at, includingPropertiesForKeys: nil).filter { $0.pathExtension == "png" }.map { f in
            let n = f.deletingPathExtension().lastPathComponent.split(separator: "-"); return (f.lastPathComponent, try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: f))?.cgImage), CGFloat(Int(n[0].dropFirst())!), n.dropFirst().map { Int($0)! })
        }
    }
    func testSavedBoardsAreReadExactly() throws {
        let all = try saved(); XCTAssertGreaterThanOrEqual(all.count, 6)
        for f in all {
            let frame = CGRect(x: 0, y: 0, width: CGFloat(f.picture.width) / f.scale, height: CGFloat(f.picture.height) / f.scale), x = try XCTUnwrap(GamePicture(f.picture, frame: frame)), eye = TileReader()
            let l = try XCTUnwrap(Lattice.all(x.patches(in: frame).filter { $0.fill > 0.5 }.map(\.box)).first { $0.columns == 4 && $0.rows == 4 }, f.name)
            XCTAssertEqual(eye.cells(x, l).map(eye.look), f.tiles.map { $0 == 0 ? .empty : .tile($0) }, f.name)
        }
    }
    /// The player itself on the saved pictures, with the words the real page lists: it reads every board, sends the first arrow on a running game, and none on a finished one.
    func testThePlayerOnSavedPages() async throws {
        for f in try saved() {
            let frame = CGRect(x: 400, y: 130, width: CGFloat(f.picture.width) / f.scale, height: CGFloat(f.picture.height) / f.scale), x = try XCTUnwrap(GamePicture(f.picture, frame: frame)), b = try XCTUnwrap(Twenty48.board(f.tiles)), over = Twenty48.isOver(b)
            let said = over ? ["Game Over", "1440 points scored in 139 moves. No powerups used!", "Play Again", "Undo"] : ["2048", "Score", "8", "Best", "1440", "N or R New Game", "1", "2", "3"], app = AppRef(name: "Google Chrome", bundleID: "com.google.Chrome", pid: 9)
            var s = Snapshot(app: app, window: "2048 • Play the Free Online Game", elements: said.enumerated().map { ScreenElement(id: $0 + 1, role: "text", label: "", value: $1, isWeb: true, frame: CGRect(x: 420 + $0 * 45, y: 60, width: 40, height: 20)) }, text: said.joined(separator: "\n")); s.page = said.joined(separator: "\n"); s.address = "play2048.co"; let page = s
            var keys = 0, seen: Twenty48.Board?; let g = try XCTUnwrap(GameScreen.all(page, named: "play 2048").first { $0.kind == .tiles }, f.name)
            let player = GamePlayer(g, page, GamePlayer.World(see: { page }, picture: { _ in (x, frame) }, click: { _, _, _ in .ok }, key: { _, _ in keys += 1; return .ended }, live: { true }, trace: { _ in })); player.onBoard = { seen = $0 }
            _ = await player.play(); XCTAssertEqual(seen.map(Twenty48.tiles), f.tiles, f.name); XCTAssertEqual(player.isStale, over, f.name); XCTAssertEqual(keys, over ? 0 : 1, f.name)
        }
    }
    func testTheRealPage() async throws {
        let e = ProcessInfo.processInfo.environment; guard let at = e["REAL_PAGE"] else { throw XCTSkip("only on demand") }
        let p = RealPage(at); p.save = e["REAL_SAVE"]; guard let s = await p.snapshot(), let g = GameScreen.all(s, named: "play 2048").first(where: { $0.kind == .tiles }) else { return XCTFail("the page is not known") }
        let player = GamePlayer(g, s, p.world, goal: e["REAL_GOAL"].flatMap { Int($0) }), t = nowMs(); var top = 0; player.onBoard = { let m = Twenty48.tiles($0).max()!; if m > top, m >= 64, let d = p.save { try? FileManager.default.copyItem(atPath: "\(d)/last.png", toPath: "\(d)/real-\(m)-\(Int(nowMs()) % 100_000).png"); print("TILES \(m)", Twenty48.tiles($0)) }; top = max(top, m); if e["REAL_BOARDS"] != nil { print("BOARD", Twenty48.tiles($0)) } }
        let r = await player.play(), secs = (nowMs() - t) / 1000
        print("REAL \(r); moves \(player.moves) keys \(p.keys.count) best \(top) points \(player.points) rejected \(player.rejected) corrected \(player.corrected) in \(Int(secs)) s, picture \(Int(p.shotMs / Double(max(1, p.shots)))) ms; last keys \(p.keys.suffix(10).map(\.key))")
        guard case .over = r else { return XCTFail("\(r)") }
    }
}
/// The whole agent on the real page: it looks, starts a new game when the old one is finished, plays, and answers. The safety gate, the window and macOS are stand-ins.
private final class RealMac: Eyes, Hands, Reflexes, GameEyes, @unchecked Sendable {
    let p: RealPage, lock = NSLock(); var last: Snapshot?, did: [String] = []
    init(_ p: RealPage) { self.p = p }
    func frontApp() async -> AppRef? { p.app }
    func app(named: String) async -> AppRef? { p.app }
    func look(at a: AppRef) async throws -> Snapshot { guard let s = await p.snapshot() else { throw GlideError.unsupported("the page is gone") }; lock.withLock { last = s }; return s }
    func target(of a: Action, in s: Snapshot?) async -> CGRect? { nil }
    func perform(_ a: AuthorizedAction) async throws -> ActionResult {
        switch a.action {
        case .key(let k): _ = await p.world.key(k, Snapshot(app: p.app, window: "", elements: [], text: ""))
        case .press(let id): let e = lock.withLock { last?.elements.first { $0.id == id } }; if let f = e?.frame { lock.withLock { did.append(e!.said) }; _ = await p.get("/click?x=\(f.midX)&y=\(f.midY)") }
        default: break
        }
        return ActionResult(ok: true, summary: "Sent", canUndo: false)
    }
    func undoLast() async throws -> ActionResult { ActionResult(ok: true, summary: "", canUndo: false) }
    func picture(of app: AppRef, _ s: Snapshot) async -> (picture: GamePicture, page: CGRect)? { await p.picture() }
    func glance(app: AppRef, snapshot: Snapshot) async -> String? { nil }
    func run(_ plan: ReflexPlan, app: AppRef, snapshot: Snapshot, request: Request, live: @escaping @Sendable () -> Bool, show: @escaping @Sendable (Int) async -> Bool) async -> ReflexReport { ReflexReport(.stopped) }
}
extension RealTilesTests {
    func testTheAgentOnTheRealPage() async throws {
        let e = ProcessInfo.processInfo.environment; guard let at = e["REAL_PAGE"], let said = e["REAL_SAID"] else { throw XCTSkip("only on demand") }; setvbuf(stdout, nil, _IOLBF, 0)
        let p = RealPage(at); p.save = e["REAL_SAVE"]; let r = RealMac(p), m = FakeModel("fast", Array(repeating: .say("key|down\nkey|left"), count: 9)), t = nowMs()
        let a = GlideAgent(eyes: r, hands: r, gate: FakeGate(), presenter: Screen(), lane: NoLane(), context: NoFacts(), stop: StopSignal(), fast: m, strong: FakeModel("strong", Array(repeating: .say("key|down"), count: 9)), routines: RoutineStore(file: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("gl-\(UUID().uuidString.prefix(8))/r.json")))
        a.reflex = r; a.onTrace = { t in if !t.hasPrefix("act"), !t.hasPrefix("look") { print("TRACE", p.keys.count, t) } }
        let o = await a.handle(Request(text: said, origin: .typed)); print("AGENT \(o.kind): \(o.text) | keys \(p.keys.count), pressed \(r.did), model asked \(m.prompts.count) times, \(Int((nowMs() - t) / 1000)) s")
    }
}
