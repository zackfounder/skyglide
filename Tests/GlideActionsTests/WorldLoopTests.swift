import AppKit
import CoreGraphics
@_spi(GlideSafety) import GlideKit
import XCTest
@testable import GlideActions

/// A made up game window. It listens to the same calls as a real one, and nothing on the user's screen is touched.
final class FakeGame: Surveying, ReflexSource, Camera, WorldBody, WorldGate, WorldSink, KeyKeeping, @unchecked Sendable {
    let l = NSLock(), app = AppRef(name: "java", bundleID: "", pid: 77), frame = CGRect(x: 50, y: 50, width: 800, height: 450)
    var title = "Minecraft 26.1 - Singleplayer", place: WorldPlace = .own, window: CGRect?, frontNow: pid_t = 77, moves: UInt32 = 0, presses: UInt32 = 0, hasKeeper = true, refuseStep: Int?, stillSays: String?, focus: ReflexUnder = .nothing, middle: ReflexUnder = .nothing, given: [[ScreenElement]] = [], answers: [String] = ["The game time is 1200 tick(s)"], strokeOK = true
    var log: [(at: Double, what: String)] = [], down: Set<WorldInput> = [], typed: [String] = [], strokes: [[CGPoint]] = [], ended: [String] = [], view = 0.0, sensitivity = 0.0016, on: (@Sendable (ReflexFrame) -> Void)?, goneCamera: (@Sendable () -> Void)?, goneKeeper: (@Sendable () -> Void)?, paintMore: ((UnsafeMutablePointer<UInt8>, Int, Int) -> Void)?, timer: DispatchSourceTimer?
    init() { window = frame }
    func lk<T>(_ f: () -> T) -> T { l.withLock(f) }
    var names: [String] { lk { log.map(\.what) } }
    // Eyes and pictures
    func frontApp() async -> AppRef? { app }
    func app(named: String) async -> AppRef? { app }
    func look(at a: AppRef) async throws -> Snapshot { Snapshot(app: a, window: lk { title }, elements: [], text: "", takenAt: Date()) }
    func surveyed(at a: AppRef) async throws -> (Snapshot, Survey?) { var v = Survey(window: frame); v.window = frame; v.area = frame; return (try await look(at: a), v) }
    func freshID() -> Int { 1 }
    var isAllowed: Bool { true }
    func take(pid: pid_t, frame: CGRect) async -> WindowPicture? { nil }
    /// Stripes on a wall far away: turning shows other ones.
    func paint() -> ReflexFrame {
        let v = lk { view }, more = lk { paintMore }
        return ReflexFrame(width: 640, height: 360, shown: reflexNow()) { p in
            for x in 0..<640 { let u = (Double(x) / 640 + v) * 11, g = UInt8(max(0, min(255, 120 + 50 * sin(u) + 40 * sin(u * 2.7 + 1) + 25 * sin(u * 0.31)))), i = x * 4; p[i] = g; p[i + 1] = g; p[i + 2] = g; p[i + 3] = 255 }
            for y in 1..<360 { memcpy(p + y * 2560, p, 2560) }
            more?(p, 640, 360)
        }
    }
    func send() { let f = paint(); lk { on }?(f) }
    func start(pid: pid_t, window: CGWindowID, frame: CGRect, onFrame: @escaping @Sendable (ReflexFrame) -> Void, onEnd: @escaping @Sendable () -> Void) async -> Bool {
        lk { on = onFrame; goneCamera = onEnd }; send()
        let t = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "fake.camera")); t.schedule(deadline: .now(), repeating: .milliseconds(34)); t.setEventHandler { [weak self] in self?.send() }; t.resume(); lk { timer = t }; return true
    }
    func stop() async { lk { timer?.cancel(); timer = nil; on = nil } }
    // Body
    func place(of w: CGWindowID, pid: pid_t) -> CGRect? { lk { window } }
    var front: pid_t? { lk { frontNow } }
    func bringForward(_ a: AuthorizedAction) async throws -> ActionResult? { nil }
    func under(_ p: CGPoint, pid: pid_t, page: CGRect) -> ReflexUnder { lk { middle } }
    func focused(pid: pid_t, window: CGRect) -> ReflexUnder { lk { focus } }
    func stroke(_ p: [CGPoint], _ a: AuthorizedAction) async throws -> ActionResult { lk { strokes.append(p); return ActionResult(ok: strokeOK, summary: strokeOK ? "" : AXHands.userMoved, canUndo: false) } }
    func sink(pid: pid_t, window: CGWindowID, frame: CGRect) -> any WorldSink { self }
    func keeper(pid: pid_t, window: CGWindowID, frame: CGRect, onGone: @escaping @Sendable () -> Void) -> (any KeyKeeping)? { lk { goneKeeper = onGone; return hasKeeper ? self : nil } }
    /// `wave`: the mouse moves for so many milliseconds after the first question.
    var wave = 0.0, asked = 0.0
    func hand() -> (moves: UInt32, presses: UInt32) { lk { if asked == 0 { asked = reflexNow() }; return (moves + UInt32(min(wave, reflexNow() - asked) / 10), presses) } }
    // Keys
    private static func n(_ i: WorldInput) -> String { switch i { case .key(let k): return k.name; case .button(let b): return "mouse " + b.rawValue } }
    func set(_ i: WorldInput, down d: Bool, with held: Set<WorldInput>) { lk { if d { down.insert(i) } else { down.remove(i) }; log.append((reflexNow(), (d ? "+" : "-") + Self.n(i))) } }
    func turn(_ dx: Int, _ dy: Int) { lk { view += Double(dx) * sensitivity; log.append((reflexNow(), "turn \(dx) \(dy)")) } }
    func type(_ s: String) { lk { typed.append(s); log.append((reflexNow(), "type")) } }
    func note(_ i: WorldInput, down: Bool) -> Bool { true }
    func beat() {}
    func finish() {}
    // Gate
    func begin(_ plan: WorldPlan, app: AppRef, snapshot: Snapshot, window: UInt32, request: Request) async -> Result<WorldPass, WorldProblem> { .success(WorldPass(app: app, requestID: request.id, window: window, place: lk { place }, plan: plan)) }
    func still(_ s: Snapshot, _ pass: WorldPass) -> String? { lk { stillSays } }
    func leave(for i: Int, under: [ScreenElement], isSecret: Bool, _ pass: WorldPass) -> Result<AuthorizedAction, WorldProblem> {
        if i >= 0 { lk { given.append(under) } }
        if isSecret || lk({ refuseStep }) == i { return .failure(WorldProblem("no")) }
        return .success(AuthorizedAction(action: .switchTo("x"), app: pass.app, snapshot: nil, requestID: pass.requestID, approvedByUser: false))
    }
    func end(_ pass: WorldPass, _ line: String) { lk { ended.append(line) } }
}

final class WorldLoopTests: XCTestCase {
    private func wait(_ ms: Double) async { try? await Task.sleep(nanoseconds: UInt64(ms * 1e6)) }
    private final class Flag: @unchecked Sendable { let l = NSLock(); private var v = true; var on: Bool { get { l.withLock { v } } set { l.withLock { v = newValue } } } }
    private func run(_ g: FakeGame, _ line: String, stop: StopSignal = StopSignal(), live: Flag = Flag(), sign: Bool = true, scout: (any WorldScout)? = nil, look: Double = 0.1, _ during: @escaping @Sendable () async -> Void = {}) async throws -> WorldReport {
        let r = WorldRunner(ax: g, gate: g, stop: stop, camera: g, still: g, body: g, scout: scout, mayPicture: { _ in true }, windows: { _ in [.init(id: 7, bounds: g.frame)] }, read: { _, _, _ in g.lk { g.answers } }); r.lookEvery = look
        let s = try await g.look(at: g.app), side = Task { await during() }
        let out = await r.run(try WorldPlan(line), app: g.app, snapshot: s, request: Request(text: "play", origin: .typed), live: { live.on }, show: { _ in sign }); await side.value; return out
    }
    private func isLost(_ r: WorldReport) -> Bool { if case .lost = r.end { return true }; return false }
    private func isRefused(_ r: WorldReport) -> Bool { if case .refused = r.end { return true }; return false }
    private func isDanger(_ r: WorldReport) -> Bool { if case .danger = r.end { return true }; return false }

    // MARK: The line
    func testALineIsReadExactly() throws {
        let w = WorldKey("w")!, p = try WorldPlan("hold w+space 1.5s; tap e x2; turn left 90; look down 20; press left 2s; click right 3; slot 4; wait 500ms; reach \"the nearest tree\" 30s")
        XCTAssertEqual(p.steps, [.hold([w, WorldKey("space")!], 1.5), .tap(WorldKey("e")!, 2), .turn(-90), .look(-20), .press(.left, 2), .click(.right, 3), .slot(4), .wait(0.5), .reach("the nearest tree", 30)])
        XCTAssertEqual(try WorldPlan("command \"/time set day\"").steps, [.command("/time set day")]); XCTAssertEqual(try WorldPlan("draw 10,10 50,90").steps, [.draw([CGPoint(x: 0.1, y: 0.1), CGPoint(x: 0.5, y: 0.9)])])
        guard case .draw(let c) = try WorldPlan("circle 50,50 20").steps[0] else { return XCTFail() }; XCTAssertEqual(c.count, 25); XCTAssertEqual(c[0].x, 0.7, accuracy: 0.001)
        for bad in ["", "hold return 1s", "hold cmd+q 1s", "tap escape", "tap delete", "hold w", "hold w 11s", "hold a+b+c+d+e 1s", "turn up 20", "turn left -5", "slot 0", "draw 10,10", "draw 10,10 120,5", "circle 5,5 20", "reach \"tree\" 61s", "say \"open", "shell \"rm\"", "hold w nan", "tap w x999",
                    Array(repeating: "wait 10s", count: 13).joined(separator: ";"), Array(repeating: "tap w", count: 41).joined(separator: ";")] { XCTAssertThrowsError(try WorldPlan(bad), bad) }
        for (n, c) in [("w", 13), ("a", 0), ("s", 1), ("d", 2), ("space", 49), ("shift", 56), ("e", 14), ("1", 18), ("9", 25)] { XCTAssertEqual(WorldKey(n)?.code, UInt16(c)); XCTAssertEqual(WorldKey(code: UInt16(c))?.name, n) }
    }
    func testWhatThePictureModelMaySay() {
        XCTAssertEqual(WorldAdvice("320,90 far", width: 640, height: 360), .at(CGPoint(x: 0.5, y: 0.25), .far)); XCTAssertEqual(WorldAdvice("There", width: 640, height: 360), .there); XCTAssertEqual(WorldAdvice("turn left", width: 640, height: 360), .turn(-45)); XCTAssertEqual(WorldAdvice("danger", width: 1, height: 1), .danger)
        for bad in ["", "700,90 far", "-4,9 near", "320,90", "320,90 close", "press w", "I think it is there on the left", "nan,3 far", "1,2,3 far"] { XCTAssertNil(WorldAdvice(bad, width: 640, height: 360), bad) }
    }

    // MARK: Keys
    func testKeysGoDownTogetherForTheTimeAskedAndUpAgain() async throws {
        let g = FakeGame(), r = try await run(g, "hold w+space 600ms; tap e; press left 300ms")
        XCTAssertEqual(r.end, .done); XCTAssertEqual(r.steps, 3); XCTAssertEqual(g.names, ["+w", "+space", "-space", "-w", "+e", "-e", "+mouse left", "-mouse left"])
        let at = g.lk { g.log.map(\.at) }; XCTAssertEqual(at[3] - at[0], 600, accuracy: 60); XCTAssertEqual(at[7] - at[6], 300, accuracy: 60); XCTAssertTrue(g.down.isEmpty); XCTAssertEqual(g.ended.count, 1)
        print("WORLD hold 600 ms measured \(String(format: "%.1f", at[3] - at[0])), 300 ms measured \(String(format: "%.1f", at[7] - at[6]))")
    }
    /// The heart of it: whatever goes wrong, everything goes up, and nothing goes down after. The middle of 8 is under 100 ms. On a Mac that is building, single ones took 104 and 145 ms.
    func testEveryReasonLetsEverythingGoInUnder100MillisecondsInTheMiddle() async throws {
        typealias Case = (String, @Sendable (FakeGame, StopSignal, Flag) -> Void)
        let cases: [Case] = [("stop", { _, s, _ in s.stop() }), ("redirected", { _, _, f in f.on = false }), ("mouse", { g, _, _ in Task { for _ in 0..<6 { g.lk { g.moves += 2 }; try? await Task.sleep(nanoseconds: 8_000_000) } } }), ("own key", { g, _, _ in g.lk { g.presses += 1 } }),
                             ("other app", { g, _, _ in g.lk { g.frontNow = 5 } }), ("window moved", { g, _, _ in g.lk { g.window = g.frame.offsetBy(dx: 90, dy: 0) } }), ("window gone", { g, _, _ in g.lk { g.window = nil } }), ("picture ended", { g, _, _ in g.lk { g.goneCamera }?() }), ("keeper gone", { g, _, _ in g.lk { g.goneKeeper }?() })]
        for (name, f) in cases {
            var times: [Double] = []
            for _ in 0..<8 {
                let g = FakeGame(), stop = StopSignal(), live = Flag(), box = Box()
                let r = try await run(g, "hold w+shift 5s; press left 5s", stop: stop, live: live) { while g.lk({ g.down.count }) < 2 { try? await Task.sleep(nanoseconds: 2_000_000) }; try? await Task.sleep(nanoseconds: 60_000_000); box.t = reflexNow(); f(g, stop, live) }
                XCTAssertTrue(g.down.isEmpty, name); XCTAssertEqual(g.names.filter { $0.hasPrefix("+") }.count, 2, "\(name): nothing goes down after"); XCTAssertNotEqual(r.end, .done, name)
                switch name { case "stop", "redirected": XCTAssertEqual(r.end, .stopped, name); case "mouse", "own key": XCTAssertEqual(r.end, .hand, name); default: XCTAssertTrue(isLost(r), "\(name) \(r.end)") }
                times.append(g.lk { g.log.last!.at } - box.t)
            }
            XCTAssertLessThan(times.sorted()[4], 100, name); XCTAssertLessThan(times.max()!, 1_000, name); print("WORLD let go after \(name): middle \(String(format: "%.1f", times.sorted()[4])) ms, slowest \(String(format: "%.1f", times.max()!)) ms of 8")
        }
    }
    private final class Box: @unchecked Sendable { var t = 0.0 }
    func testNothingIsPressedWithoutTheKeeperTheSignOrTheGate() async throws {
        let a = FakeGame(); a.hasKeeper = false; let ra = try await run(a, "hold w 1s"); XCTAssertTrue(isRefused(ra)); XCTAssertEqual(a.names, [])
        let b = FakeGame(), rb = try await run(b, "hold w 1s", sign: false); XCTAssertTrue(isRefused(rb)); XCTAssertEqual(b.names, [])
        let c = FakeGame(); c.refuseStep = 1; let rc = try await run(c, "tap e; tap r; tap f"); XCTAssertTrue(isRefused(rc)); XCTAssertEqual(c.names, ["+e", "-e"])
        let d = FakeGame(); d.focus = .element(ScreenElement(id: 1, role: "field", label: "Name"), secret: false); let rd = try await run(d, "tap e"); XCTAssertTrue(isRefused(rd)); XCTAssertEqual(d.names, [])
        let e = FakeGame(), s = StopSignal(); s.stop(); let re = try await run(e, "tap e", stop: s); XCTAssertEqual(re.end, .stopped); XCTAssertEqual(e.names, [])
        let f = FakeGame(); f.stillSays = "other world"; let rf = try await run(f, "hold w 3s"); XCTAssertEqual(rf.end, .lost("other world")); XCTAssertTrue(f.down.isEmpty); XCTAssertLessThan(rf.seconds, 1.5)
    }
    /// A card can stay open for a minute. If the window shows another world by then, not one key goes down in it.
    func testAWorldThatChangedWhileTheCardWasOpenGetsNoKeyAtAll() async throws {
        let g = FakeGame(); g.stillSays = "other world"; let r = try await run(g, "tap e; hold w 1s", look: 5); XCTAssertEqual(r.end, .lost("other world")); XCTAssertEqual(g.names, [])
    }
    /// What lies under a click, and what the space bar would press, reaches the gate. A hidden field there ends it.
    func testTheGateHearsWhatAClickOrTheSpaceBarWouldPress() async throws {
        let buy = ScreenElement(id: 1, role: "button", label: "Buy"), g = FakeGame(); g.middle = .element(buy, secret: false); g.refuseStep = 1; _ = try await run(g, "tap e; click left"); XCTAssertEqual(g.lk { g.given.map { $0.map(\.label) } }, [[], ["Buy"]]); XCTAssertEqual(g.names, ["+e", "-e"])
        let f = FakeGame(); f.focus = .element(buy, secret: false); _ = try await run(f, "tap space"); XCTAssertEqual(f.lk { f.given.first?.map(\.label) }, ["Buy"])
        let s = FakeGame(); s.middle = .element(ScreenElement(id: 1, role: "field", label: ""), secret: true); let r = try await run(s, "press left 1s"); XCTAssertTrue(isRefused(r)); XCTAssertEqual(s.names, [])
    }
    func testTheHandThatPressedAllowMayStillMoveAway() async throws {
        let g = FakeGame(); g.wave = 400; let r = try await run(g, "hold w 300ms"); XCTAssertEqual(r.end, .done)
        let h = FakeGame(), s = StopSignal(); h.wave = 1_500; let q = try await run(h, "hold w 300ms", stop: s) { while h.lk({ h.asked }) == 0 { try? await Task.sleep(nanoseconds: 2_000_000) }; s.stop() }; XCTAssertEqual(q.end, .stopped); XCTAssertEqual(h.names, [])
    }
    /// The next run uses the same camera, so a late "off" of this one would blind it.
    func testTheCameraIsOffWhenARunIsOver() async throws {
        for _ in 0..<5 { let g = FakeGame(); _ = try await run(g, "tap e"); XCTAssertNil(g.lk { g.on }) }
    }
    func testFrenchCountsRight() {
        var r = WorldReport(.done); for (n, t) in [(0, "0 étape sur 3 faite"), (1, "1 étape sur 3 faite"), (2, "2 étapes sur 3 faites")] { r.steps = n; r.of = 3; XCTAssertEqual(r.line(.fr), t) }
    }
    func testAResidualMoveOfTheMouseIsNoHand() async throws {
        let g = FakeGame(), r = try await run(g, "hold w 700ms") { try? await Task.sleep(nanoseconds: 300_000_000); g.lk { g.moves += 2 } }; XCTAssertEqual(r.end, .done)
    }
    func testAfterClosingNoKeyGoesDown() {
        let g = FakeGame(), h = HeldKeys(g, keeper: g); XCTAssertTrue(h.press(.key(.forward))); h.close(.stopped); h.close(.done)
        XCTAssertFalse(h.press(.key(.jump))); XCTAssertFalse(h.type("x")); XCTAssertFalse(h.turn(4, 0)); XCTAssertEqual(g.names, ["+w", "-w"]); XCTAssertEqual(h.end, .stopped)
    }

    // MARK: Danger and turning
    func testLavaAndHurtStopIt() async throws {
        for (name, paint) in [("lava", { (p: UnsafeMutablePointer<UInt8>, w: Int, h: Int) in for y in h * 45 / 100..<h { if y > h * 45 / 100 { memcpy(p + (y * w + w / 4) * 4, p + (h * 45 / 100 * w + w / 4) * 4, w * 2) } else { for x in w / 4..<w * 3 / 4 { let i = (y * w + x) * 4; p[i] = 20; p[i + 1] = 100; p[i + 2] = 220 } } } }),
                              ("hurt", { p, w, h in for i in 0..<w { p[i * 4 + 2] = UInt8(min(255, Int(p[i * 4 + 2]) + 90)) }; for y in 1..<h { memcpy(p + y * w * 4, p, w * 4) } })] {
            var all: [Double] = []
            for _ in 0..<6 {
                let g = FakeGame(), r = try await run(g, "hold w 4s") { try? await Task.sleep(nanoseconds: 500_000_000); g.lk { g.paintMore = paint } }
                XCTAssertTrue(isDanger(r), "\(name) \(r.end)"); XCTAssertTrue(g.down.isEmpty); all += r.reaction
            }
            XCTAssertEqual(all.count, 6); XCTAssertLessThan(all.sorted()[all.count / 2], 100); XCTAssertLessThan(all.max() ?? .infinity, 1_000); print("WORLD \(name): frame to every key up, ms \(all.map { String(format: "%.1f", $0) })")
        }
    }
    func testLosingHeartsStopsItAndFullOnesDoNot() async throws {
        @Sendable func hearts(_ n: Int) -> (UnsafeMutablePointer<UInt8>, Int, Int) -> Void { { p, w, h in for k in 0..<n { for y in h * 85 / 100..<h * 85 / 100 + 6 { for x in w * 3 / 10 + k * 9..<w * 3 / 10 + k * 9 + 7 { let i = (y * w + x) * 4; p[i] = 20; p[i + 1] = 20; p[i + 2] = 230 } } } } }
        let g = FakeGame(); g.paintMore = hearts(10); let r = try await run(g, "hold w 3s") { try? await Task.sleep(nanoseconds: 600_000_000); g.lk { g.paintMore = hearts(8) } }; XCTAssertTrue(isDanger(r))
        let ok = FakeGame(); ok.paintMore = hearts(10); let q = try await run(ok, "hold w 1s"); XCTAssertEqual(q.end, .done)
    }
    func testTurningIsMeasuredInThePictureWhateverTheMouseSpeed() async throws {
        var off: [Double] = []
        for s in [0.0004, 0.0008, 0.0016, 0.003] {
            for d in [-90.0, -30, 45, 180] { let g = FakeGame(); g.sensitivity = s; let r = try await run(g, d < 0 ? "turn left \(-d)" : "turn right \(d)"); XCTAssertEqual(r.end, .done); off.append((g.view / 0.0078 - d) / abs(d) * 100) }
        }
        print("WORLD turning, percent off: \(off.map { String(format: "%.1f", $0) })"); XCTAssertLessThan(off.map(abs).max()!, 12)
        let deaf = FakeGame(); deaf.sensitivity = 0; let r = try await run(deaf, "turn left 90; hold w 1s"); XCTAssertTrue(isRefused(r)); XCTAssertFalse(deaf.names.contains("+w"))
    }

    func testMinecraftsOwnMouseSetting() {
        XCTAssertEqual(WorldRunner.degrees("fov:1.0\nmouseSensitivity:0.5\nlang:en_us")!, 0.15, accuracy: 0.0001); XCTAssertNil(WorldRunner.degrees("fov:1.0")); XCTAssertNil(WorldRunner.degrees("mouseSensitivity:7"))
    }

    // MARK: Commands
    func testCommandsAreTypedOnlyWhenTheGameAnswers() async throws {
        let g = FakeGame(), r = try await run(g, "command \"/time set day\"; command \"/weather clear\""); XCTAssertEqual(r.end, .done); XCTAssertEqual(r.steps, 2)
        XCTAssertEqual(g.typed, ["/time query gametime", "/time set day", "/weather clear"]); XCTAssertEqual(Array(g.names.prefix(5)), ["+t", "-t", "type", "+return", "-return"])
        let off = FakeGame(); off.answers = ["Unknown or incomplete command. See below for error"]; let q = try await run(off, "command \"/time set day\""); XCTAssertTrue(isRefused(q)); XCTAssertEqual(off.typed, ["/time query gametime"])
        let mute = FakeGame(); mute.answers = []; let m = try await run(mute, "command \"/time set day\""); XCTAssertTrue(isRefused(m)); XCTAssertEqual(mute.typed.count, 1)
    }
    func testAComplaintOfTheGameStopsTheRest() async throws {
        let g = FakeGame(), all = (0..<12).map { "command \"/setblock ~\($0) ~0 ~5 stone keep\"" }.joined(separator: ";")
        let r = try await run(g, all) { while g.lk({ g.typed.count }) < 3 { try? await Task.sleep(nanoseconds: 3_000_000) }; g.lk { g.answers = ["Le temps de jeu est de 12 tick(s)", "Commande inconnue ou incomplète. Voir l'erreur ci-dessous"] } }
        XCTAssertTrue(isRefused(r)); XCTAssertLessThan(g.typed.count, 7); XCTAssertEqual(g.typed.count - 1, r.steps)
    }
    func testAPausedGameGoesOnAndADeadPlayerDoesNot() async throws {
        let g = FakeGame(); g.answers = ["Game Menu", "Back to Game", "Options..."]; let r = try await run(g, "tap e"); XCTAssertEqual(r.end, .done); XCTAssertEqual(g.names, ["+escape", "-escape", "+e", "-e"])
        // A message goes to a server too, where the same menu opens as soon as the card takes the keyboard.
        let m = FakeGame(); m.place = .shared; m.answers = ["Back to Game"]; _ = try await run(m, "say \"hello\""); XCTAssertEqual(Array(m.names.prefix(3)), ["+escape", "-escape", "+t"]); XCTAssertEqual(m.typed, ["hello"])
        let d = FakeGame(); d.answers = ["You Died!", "Respawn"]; let q = try await run(d, "hold w 1s"); XCTAssertTrue(isRefused(q)); XCTAssertEqual(d.names, [])
    }
    func testWhatTheGameSaysIsReadWithTheMistakesOfItsFont() {
        XCTAssertTrue(WorldChat.works(["The game tirne is", "The game time ls 5 tick(s)"])); XCTAssertTrue(WorldChat.works(["Le temps de jeu est de 9 tick(s)"])); for t in ["/time query gametime", "Successfully filled 9 block(s)", "Steve joined the game", ""] { XCTAssertFalse(WorldChat.works([t]), t) }
        XCTAssertEqual(WorldChat.errors(["Unknown or lncomplete command. See be1ow for error", "...ommand<--[HERE]", "Successfully filled 9 block(s)", "No blocks were filled"]), 2)
    }

    // MARK: Drawing
    func testLinesGoToTheirPlacesAndAHandEndsThem() async throws {
        let g = FakeGame(); g.place = .other; let r = try await run(g, "draw 0,0 50,50 100,0; box 25,25 75,75"); XCTAssertEqual(r.end, .done); XCTAssertEqual(g.names, [])
        XCTAssertEqual(g.strokes.count, 2); XCTAssertEqual(g.strokes[0], [CGPoint(x: 50, y: 50), CGPoint(x: 450, y: 275), CGPoint(x: 850, y: 50)]); XCTAssertEqual(g.strokes[1].count, 5)
        let h = FakeGame(); h.strokeOK = false; let q = try await run(h, "draw 0,0 50,50; draw 1,1 2,2"); XCTAssertEqual(q.end, .hand); XCTAssertEqual(h.strokes.count, 1)
    }
}

/// The words of the chat in the game's own letters, painted over a busy picture. The letters come from the game on this Mac and are never kept.
final class WorldFontTests: XCTestCase {
    func testTheGamesOwnLettersAreRead() async throws {
        let jar = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/minecraft/versions/26.1/26.1.jar"); guard FileManager.default.fileExists(atPath: jar.path) else { throw XCTSkip("needs the game") }
        let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip"); p.arguments = ["-p", jar.path, "assets/minecraft/textures/font/ascii.png"]; p.standardOutput = o; try p.run(); let png = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        let sheet = try XCTUnwrap(NSBitmapImageRep(data: png)); XCTAssertEqual(sheet.pixelsWide, 128)
        func on(_ c: UInt8, _ x: Int, _ y: Int) -> Bool { (sheet.colorAt(x: Int(c) % 16 * 8 + x, y: Int(c) / 16 * 8 + y)?.alphaComponent ?? 0) > 0.5 }
        func picture(_ lines: [String], _ k: Int) -> WindowPicture {
            let w = 1708, h = 960, c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
            for y in 0..<h / 24 + 1 { for x in 0..<w / 24 + 1 { let g = CGFloat((x * 7 + y * 13) % 11) / 22; c.setFillColor(red: 0.25 + g / 2, green: 0.4 + g, blue: 0.2 + g / 2, alpha: 1); c.fill([CGRect(x: x * 24, y: y * 24, width: 24, height: 24)]) } }
            for (n, l) in lines.reversed().enumerated() {
                let base = 48 * k + n * 9 * k; c.setFillColor(red: 0, green: 0, blue: 0, alpha: 0.5); c.fill([CGRect(x: 0, y: base, width: 320 * k, height: 9 * k)])
                for (dx, v) in [(k, CGFloat(0.25)), (0, 1)] {
                    var x = 4 * k; c.setFillColor(red: v, green: v, blue: v, alpha: 1)
                    for ch in l.utf8 { var wide = ch == 32 ? 3 : 0; for a in 0..<8 { for b in 0..<8 where on(ch, a, b) { wide = max(wide, a + 1); c.fill([CGRect(x: x + a * k + dx, y: base + (8 - b) * k - dx, width: k, height: k)]) } }; x += (wide + 1) * k }
                }
            }
            return WindowPicture(image: c.makeImage()!, frame: CGRect(x: 0, y: 0, width: 854, height: 480), window: 1)
        }
        var said: [String] = []
        for k in [2, 3, 4] {
            func read(_ l: [String]) async -> [String] { await PictureReader.read(picture(l, k), area: CGRect(x: 0, y: 0.45, width: 0.75, height: 0.55))?.map(\.label) ?? [] }
            let ok = await read(["The game time is 48210 tick(s)"]), fr = await read(["Le temps de jeu est de 48210 tick(s)"]), bad = await read(["The game time is 48210 tick(s)", "Unknown or incomplete command. See below for error", "/fil<--[HERE]"]), fine = await read(["Successfully filled 21 block(s)", "No blocks were filled"])
            said.append("scale \(k): \(WorldChat.works(ok)) \(WorldChat.works(fr)) \(WorldChat.errors(bad) > 0) \(WorldChat.errors(fine) == 0) \(ok) \(fr) \(bad)")
            do { XCTAssertTrue(WorldChat.works(ok) && WorldChat.works(fr) && WorldChat.errors(bad) > 0 && WorldChat.errors(fine) == 0, said.last!) }
        }
        print("WORLD game letters: \(said.joined(separator: " / "))")
    }
}

/// The real keeper, a real crash. A small process holds two keys in this test's own process, never in an app of the user, and is killed.
final class KeyKeeperTests: XCTestCase {
    func testACrashOrAHangLetsKeysGo() throws {
        let tool = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("GlideTry"); guard FileManager.default.isExecutableFile(atPath: tool.path) else { throw XCTSkip("GlideTry is not built") }
        guard CGPreflightPostEventAccess() else { throw XCTSkip("Events may not be sent from here") }
        let n = NSApplication.shared; n.setActivationPolicy(.prohibited); n.finishLaunching()
        let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "measuring"); defer { ProcessInfo.processInfo.endActivity(awake) }
        func events(_ s: Double, _ until: (Int) -> Bool) -> [(NSEvent.EventType, UInt16, Double)] {
            var out: [(NSEvent.EventType, UInt16, Double)] = []; let end = reflexNow() + s * 1000
            while reflexNow() < end { if let e = n.nextEvent(matching: [.keyDown, .keyUp, .flagsChanged], until: Date(timeIntervalSinceNow: 0.002), inMode: .default, dequeue: true) { out.append((e.type, e.keyCode, reflexNow())); if until(out.count) { break } } }; return out
        }
        for (mode, most) in [("beat", 100.0), ("hang", 1_000.0)] {
            var times: [Double] = []
            for _ in 0..<(mode == "beat" ? 6 : 2) {
                _ = events(0.4) { _ in false }      // nothing of the run before may count
                let p = Process(), out = Pipe(); p.executableURL = tool; p.arguments = ["--hold-for-test", "\(getpid())", mode]; p.standardOutput = out; try p.run()
                let down = events(6) { $0 == 2 }, held = reflexNow(); guard down.count == 2 else { p.terminate(); p.waitUntilExit(); if down.isEmpty { throw XCTSkip("No event came: this process may not get any here") }; return XCTFail("\(down)") }
                XCTAssertEqual(down.map(\.1), [13, 56]); var from = down[1].2
                if mode == "beat" { XCTAssertEqual(events(0.9) { _ in false }.count, 0, "a beating parent keeps them down"); from = reflexNow(); kill(p.processIdentifier, SIGKILL) }
                let up = events(3) { $0 == 2 }; XCTAssertEqual(Set(up.map(\.1)), [13, 56]); if let l = up.last { times.append(l.2 - from) }; if p.isRunning { p.terminate() }; p.waitUntilExit(); _ = held
            }
            print("WORLD keeper after a \(mode == "beat" ? "SIGKILL" : "hang"): ms \(times.map { String(format: "%.1f", $0) })"); XCTAssertLessThan(times.sorted()[times.count / 2], most); XCTAssertLessThan(times.max()!, 1_000)
        }
    }
}
