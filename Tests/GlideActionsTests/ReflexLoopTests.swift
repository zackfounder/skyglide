import CoreGraphics
@_spi(GlideSafety) import GlideKit
import XCTest
@testable import GlideActions

/// A made up window: frames, places, answers and clicks. Nothing on the user's screen is touched.
private final class Desk: Surveying, ReflexSource, Camera, ReflexBody, ReflexGate, @unchecked Sendable {
    let l = NSLock(), app = AppRef(name: "Play", bundleID: "test.play", pid: 1), frame = CGRect(x: 100, y: 100, width: 760, height: 600)
    var allowed = true, secret = false, address = "", window: CGRect?, there: [ReflexUnder] = [.nothing], frontNow: pid_t = 2, comes = true, refuse: String?, stillSays: String?, leaveSays: ReflexLeave?, listensBehind = true
    var pressed: [(at: Double, action: Action, behind: Bool)] = [], targets: [ReflexTarget] = [], ended: [String] = [], began = 0, stopped = 0, brought = 0, on: (@Sendable (ReflexFrame) -> Void)?, gone: (@Sendable () -> Void)?
    var shape: (Paint.Shape, CGRect, UInt32)?, words: [(String, CGPoint, CGFloat, UInt32)] = [], ground = 0xFFFDF8, onPress: ((Desk) -> Void)?
    init() { window = frame }
    func lk<T>(_ f: () -> T) -> T { l.withLock(f) }
    func paint() -> ReflexFrame { lk { var p = Paint(ground: ground); if let shape { p.shapes = [shape]; if rings { p.shapes += [(.circle, shape.1.insetBy(dx: 15, dy: 15), 0xFFFFFF), (.circle, shape.1.insetBy(dx: 28, dy: 28), shape.2)] } }; p.words = words; return p }.frame() }
    func send() { let f = paint(); lk { on }?(f) }
    // Eyes
    func frontApp() async -> AppRef? { app }
    func app(named: String) async -> AppRef? { app }
    func look(at a: AppRef) async throws -> Snapshot { var s = Snapshot(app: a, window: "Play", elements: [ScreenElement(id: 5, role: "group", label: "Field", frame: CGRect(x: 100, y: 400, width: 760, height: 300))], text: "", takenAt: Date()); s.address = lk { address }; return s }
    func surveyed(at a: AppRef) async throws -> (Snapshot, Survey?) { var v = Survey(window: frame); v.window = frame; v.area = frame; v.holdsSecret = lk { secret }; return (try await look(at: a), v) }
    func freshID() -> Int { 9 }
    // Pictures
    var isAllowed: Bool { lk { allowed } }
    func start(pid: pid_t, window: CGWindowID, frame: CGRect, onFrame: @escaping @Sendable (ReflexFrame) -> Void, onEnd: @escaping @Sendable () -> Void) async -> Bool { lk { began += 1; on = onFrame; gone = onEnd }; send(); return true }
    func stop() async { lk { stopped += 1; on = nil } }
    func take(pid: pid_t, frame: CGRect) async -> WindowPicture? { nil }
    // Body
    func place(of window: CGWindowID, pid: pid_t) -> CGRect? { lk { self.window } }
    func under(_ p: CGPoint, pid: pid_t, page: CGRect) -> ReflexUnder { lk { there.count > 1 ? there.removeFirst() : there[0] } }
    func focused(pid: pid_t, window: CGRect) -> ReflexUnder { lk { there[0] } }
    var front: pid_t? { lk { frontNow } }
    func press(_ a: AuthorizedAction, window: CGWindowID, behind: Bool) async throws -> ActionResult { let f = lk { () -> ((Desk) -> Void)? in pressed.append((reflexNow(), a.action, behind)); return !behind || listensBehind ? onPress : nil }; f?(self); return ActionResult(ok: true, summary: "Clicked", canUndo: false) }
    /// Clicks without a pause: how many, and whether the app takes them. Nil: like any other press.
    var taps = 0, quickWay: Bool?, rings = false
    func tap(_ a: AuthorizedAction) async throws -> ActionResult {
        guard let on = lk({ taps += 1; return quickWay }) else { return try await press(a, window: 0, behind: false) }
        if on { lk { onPress }?(self) }; return ActionResult(ok: true, summary: "Clicked", canUndo: false)
    }
    var led: [(p: CGPoint, last: CGPoint?)] = [], taken = false
    func lead(_ a: AuthorizedAction, to p: CGPoint, last: CGPoint?) async throws -> ActionResult { lk { if taken { return ActionResult(ok: false, summary: "You moved the mouse", canUndo: false) }; led.append((p, last)); return ActionResult(ok: true, summary: "Followed it", canUndo: false) } }
    func bringForward(_ a: AuthorizedAction) async throws -> ActionResult? { lk { brought += 1; if comes { frontNow = app.pid } }; return nil }
    // Gate
    func begin(_ plan: ReflexPlan, app: AppRef, snapshot: Snapshot, window: UInt32, areas: [CGRect], request: Request) async -> Result<ReflexPass, ReflexProblem> { if let r = lk({ refuse }) { return .failure(ReflexProblem(r)) }; return .success(ReflexPass(id: UUID(), app: app, requestID: request.id, window: window, areas: areas, keys: plan.keysUsed, clicks: plan.clicks, drags: plan.drags, seconds: plan.seconds, presses: plan.presses)) }
    func still(_ s: Snapshot, _ pass: ReflexPass) -> String? { lk { stillSays } }
    var deaf: String?
    func mayListen(_ s: Snapshot, _ r: Request) -> String? { lk { deaf } }
    func leave(for t: ReflexTarget, _ pass: ReflexPass) -> ReflexLeave { lk { () -> ReflexLeave in targets.append(t); if let leaveSays { return leaveSays }
        let a: Action; switch t.kind { case .click(let p): a = .drag(from: p, to: p, what: "a click"); case .drag(let p, let q): a = .drag(from: p, to: q, what: "a drag"); case .key(let k): a = .key(k); case .line(let q): a = .drag(from: q.first ?? .zero, to: q.last ?? .zero, what: "a line") }
        return .go(AuthorizedAction(action: a, app: pass.app, snapshot: nil, requestID: pass.requestID, approvedByUser: false)) } }
    func end(_ pass: ReflexPass, _ line: String) { lk { ended.append(line) } }
}

final class ReflexLoopTests: XCTestCase {
    private let green: (Paint.Shape, CGRect, UInt32) = (.rect, CGRect(x: 300, y: 350, width: 100, height: 100), 0x22A55B), request = Request(text: "play", origin: .typed)
    private final class Flag: @unchecked Sendable { let l = NSLock(); private var _on = true, _shown: [Int] = []; var on: Bool { get { l.withLock { _on } } set { l.withLock { _on = newValue } } }; var shown: [Int] { l.withLock { _shown } }; func show(_ n: Int) { l.withLock { _shown.append(n) } } }
    private func run(_ d: Desk, _ line: String = "2s; 5 presses; when green in page then click", stop: StopSignal = StopSignal(), live: Flag = Flag(), sign: Bool = true, read: @escaping LocalPerception.Reader = { _, _ in [] }, sight: (@Sendable () -> any Perception)? = nil, look: Double = 0.1, during: @escaping @Sendable () async -> Void = {}) async throws -> (ReflexReport, Double) {
        let r = ReflexRunner(ax: d, gate: d, stop: stop, camera: d, still: d, body: d, sight: sight ?? { LocalPerception(read: read) }, read: read, mayPicture: { _ in true }, windows: { _ in [.init(id: 7, bounds: d.frame)] }); r.lookEvery = look
        let s = try await d.look(at: d.app), side = Task { await during() }, out = await r.run(try ReflexPlan(line), app: d.app, snapshot: s, request: request, live: { live.on }, show: { live.show($0); return sign }), t = reflexNow(); await side.value; return (out, t)
    }
    private func wait(_ ms: Double) async { try? await Task.sleep(nanoseconds: UInt64(ms * 1e6)) }
    private func lost(_ r: ReflexReport) -> Bool { if case .lost = r.end { return true }; return false }
    private func refused(_ r: ReflexReport) -> Bool { if case .refused = r.end { return true }; return false }

    func testItPressesTheThingWhenItAppears() async throws {
        let d = Desk(), live = Flag(); d.onPress = { d in d.lk { d.shape = nil }; d.send() }
        let (r, _) = try await run(d, "1s; 5 presses; when green in page then click", live: live) { [self] in for _ in 0..<3 { await wait(200); d.lk { d.shape = self.green }; d.send() } }
        XCTAssertEqual(r.end, .time); XCTAssertEqual(r.presses, 3); XCTAssertEqual(r.fired, [3]); XCTAssertEqual(r.way, "behind"); XCTAssertEqual(live.shown.first, 0)
        for p in d.pressed { guard case .drag(let a, let b, _) = p.action else { return XCTFail() }; XCTAssertEqual(a, b); XCTAssertEqual(a.x, 450, accuracy: 2); XCTAssertEqual(a.y, 500, accuracy: 2) }
        XCTAssertEqual(d.ended.count, 1); XCTAssertEqual(r.decided.count, 3); XCTAssertEqual(r.sent.count, 3); await wait(30); XCTAssertEqual(d.stopped, 1)
        print("REFLEX LOOP with a made up window: frame to decision \(r.decided.map { String(format: "%.1f", $0) }), gate \(r.checked.map { String(format: "%.2f", $0) }) ms")
    }
    func testNothingIsPressedOnAnEmptyPage() async throws { let d = Desk(), (r, _) = try await run(d, "1s; 5 presses; when green in page then click"); XCTAssertEqual(r.presses, 0); XCTAssertEqual(r.end, .time) }
    func testThePressLimit() async throws {
        let d = Desk(); d.shape = green
        let (r, _) = try await run(d, "3s; 2 presses; when green in page then click again 60ms"); XCTAssertEqual(r.end, .presses); XCTAssertEqual(d.pressed.count, 2)
    }
    /// Escape twice ends in StopSignal. From there to the end of the run is measured, also while the app hangs behind it.
    func testStopWithin100Milliseconds() async throws {
        var worst = 0.0
        for i in 0..<6 {
            let d = Desk(), stop = StopSignal(), at = Flag(), box = Moment(); d.shape = i % 2 == 0 ? green : nil; _ = at
            let (r, end) = try await run(d, "9s; 300 presses; when green in page then click again 60ms", stop: stop) { [self] in await wait(150 + Double(i) * 13); box.t = reflexNow(); stop.stop() }
            XCTAssertEqual(r.end, .stopped); worst = max(worst, end - box.t); let n = d.pressed.count; XCTAssertFalse(d.pressed.contains { $0.at > box.t + 5 }); await wait(80); XCTAssertEqual(d.pressed.count, n)
        }
        print("REFLEX STOP slowest of 6: \(String(format: "%.1f", worst)) ms"); XCTAssertLessThan(worst, 100)
    }
    private final class Moment: @unchecked Sendable { let l = NSLock(); private var v = 0.0; var t: Double { get { l.withLock { v } } set { l.withLock { v = newValue } } } }
    func testTheTaskEndsAndSoDoesTheRun() async throws { let d = Desk(), live = Flag(); d.shape = green; let (r, _) = try await run(d, "9s; 300 presses; when green in page then click", live: live) { [self] in await wait(150); live.on = false }; XCTAssertEqual(r.end, .stopped) }
    func testTheWindowMovesClosesOrChanges() async throws {
        for (n, change) in [("moved", { (d: Desk) in d.lk { d.window = d.frame.offsetBy(dx: 30, dy: 0) } }), ("closed", { d in d.lk { d.window = nil } }), ("stream ended", { d in d.lk { d.gone }?() }), ("other site", { d in d.lk { d.stillSays = "The window shows another page." } }),
                            ("password", { d in d.lk { d.secret = true } })] as [(String, @Sendable (Desk) -> Void)] {
            let d = Desk(), at = Moment(); let (r, end) = try await run(d, "9s; 300 presses; when green in page then click") { [self] in await wait(150); at.t = reflexNow(); change(d); await wait(50); d.lk { d.shape = self.green }; d.send() }
            XCTAssertTrue(lost(r), "\(n): \(r.end)"); XCTAssertLessThan(end - at.t, 400, n)
        }
    }
    func testWhatItRefusesToStart() async throws {
        let a = Desk(); a.allowed = false; let b = Desk(); b.secret = true; let c = Desk(); c.refuse = "no"
        for d in [a, b, c] { let (r, _) = try await run(d); XCTAssertTrue(refused(r)); XCTAssertEqual(d.began, 0); XCTAssertTrue(d.pressed.isEmpty) }
        let d = Desk(), (r, _) = try await run(d, sign: false); XCTAssertTrue(refused(r), "no sign, no watching"); XCTAssertEqual(d.began, 0)
        let e = Desk(), (s, _) = try await run(e, sight: { Away() }); XCTAssertTrue(refused(s), "a perception that sends frames away"); XCTAssertEqual(e.began, 0)
    }
    private final class Away: Perception, @unchecked Sendable { var staysOnThisMac: Bool { false }; func begin(_ s: ReflexSetting, _ first: ReflexFrame) {}; func see(_ f: ReflexFrame) async -> ReflexSeen { ReflexSeen(rules: [], endings: []) }; func pressed(_ r: Int, _ s: Sighting) {}; func deaf(_ r: Int) -> Int { 0 } }
    func testARefusedPlaceEndsTheRun() async throws { let d = Desk(); d.shape = green; d.leaveSays = .never("The button there does more than play."); let (r, _) = try await run(d); XCTAssertTrue(refused(r)); XCTAssertTrue(d.pressed.isEmpty); XCTAssertEqual(d.targets.count, 1) }
    /// The words on a thing reach the gate before it is pressed, and until they are read it is not pressed.
    func testWordsOnTheThingGoToTheGateFirst() async throws {
        let d = Desk(); d.shape = green; d.words = [("Buy", CGPoint(x: 325, y: 405), 26, 0xFFFFFF)]
        let (r, _) = try await run(d, "3s; 1 press; when green in page then click", read: LocalPerception.vision, look: 5); XCTAssertEqual(r.presses, 1); XCTAssertTrue(d.targets[0].words.joined(separator: " ").contains("Buy"), "\(d.targets[0].words)")
        let n = Desk(); n.shape = green; n.words = d.words; let (s, _) = try await run(n, "1s; 1 press; when green in page then click", read: { _, _ in nil }); XCTAssertEqual(s.presses, 0, "unread, so not pressed")
    }
    /// A target of rings is several patches of one colour in one place. One press is for all of them, also while the page has not drawn the next one yet.
    func testOnePressForAllRingsOfATarget() async throws {
        let d = Desk(); d.frontNow = 1; d.rings = true; d.shape = (.circle, CGRect(x: 300, y: 350, width: 90, height: 90), 0x22A55B); d.quickWay = true
        d.onPress = { d in DispatchQueue.global().asyncAfter(deadline: .now() + 0.06) { d.lk { d.shape = nil }; d.send() }; DispatchQueue.global().asyncAfter(deadline: .now() + 0.02) { d.lk { d.words = [("7", CGPoint(x: 20, y: 30), 20, 0)] }; d.send() } }
        let (r, _) = try await run(d, "1s; 9 presses; when green in page then click again 60ms"); XCTAssertEqual(r.presses, 1); XCTAssertEqual(d.taps, 1); XCTAssertEqual(r.way, "front")
    }
    /// A page that is slow to draw still shows the old thing. A picture from before the press is no reason for a second one.
    func testASlowPageGetsNoSecondPress() async throws {
        let d = Desk(); d.frontNow = 1; d.shape = green; d.quickWay = true
        d.onPress = { d in DispatchQueue.global().asyncAfter(deadline: .now() + 0.15) { d.lk { d.shape = nil }; d.send() } }
        let (r, _) = try await run(d, "1s; 9 presses; when green in page then click again 60ms"); XCTAssertEqual(r.presses, 1)
    }
    /// A button that never changes is still pressed again and again when the rules say so.
    func testAStillButtonIsPressedAgain() async throws {
        let d = Desk(); d.frontNow = 1; d.shape = green; d.quickWay = true
        let (r, _) = try await run(d, "2s; 5 presses; when green in page then click again 60ms"); XCTAssertEqual(r.presses, 5)
    }
    /// An app that does not notice clicks without a pause gets plain ones.
    func testAnAppThatNeedsThePauseGetsIt() async throws {
        let d = Desk(); d.frontNow = 1; d.shape = green; d.quickWay = false; d.onPress = { d in d.lk { d.shape = nil }; d.send() }
        let (r, _) = try await run(d, "3s; 9 presses; when green in page then click again 200ms"); XCTAssertEqual(d.taps, 2); XCTAssertEqual(d.pressed.count, 1); XCTAssertEqual(r.presses, 3)
    }
    /// The same picture with the same words on it is read once.
    func testTheSamePixelsAreReadOnce() async throws {
        let d = Desk(), n = Counter(); d.frontNow = 1; d.shape = green; d.words = [("Go", CGPoint(x: 330, y: 405), 26, 0xFFFFFF)]
        let word = d.words; d.onPress = { d in d.lk { d.shape = nil; d.words = [] }; d.send(); DispatchQueue.global().asyncAfter(deadline: .now() + 0.12) { d.lk { d.shape = (.rect, CGRect(x: 300, y: 350, width: 100, height: 100), 0x22A55B); d.words = word }; d.send() } }
        let (r, _) = try await run(d, "2s; 4 presses; when green in page then click", read: { f, b in if b.x1 - b.x0 < 200 { n.add() }; return [] }, look: 9); XCTAssertEqual(r.presses, 4); XCTAssertEqual(n.n, 1)
    }
    private final class Counter: @unchecked Sendable { let l = NSLock(); private var v = 0; var n: Int { l.withLock { v } }; func add() { l.withLock { v += 1 } } }
    func testAnAppThatDoesNotAnswerIsNotPressed() async throws { let d = Desk(); d.shape = green; d.there = [.silent]; let (r, _) = try await run(d, "1s; 5 presses; when green in page then click"); XCTAssertEqual(r.presses, 0) }
    func testAnAppThatOnlyListensInFront() async throws {
        let d = Desk(); d.shape = green; d.listensBehind = false; d.onPress = { d in d.lk { d.shape = nil }; d.send() }
        let (r, _) = try await run(d, "3s; 9 presses; when green in page then click again 200ms"); XCTAssertEqual(r.way, "front"); XCTAssertEqual(d.pressed.map(\.behind), [true, true, false]); XCTAssertEqual(d.brought, 1)
        let u = Desk(); u.shape = green; u.listensBehind = false; u.comes = false; let (s, _) = try await run(u, "3s; 9 presses; when green in page then click again 200ms"); XCTAssertTrue(lost(s), "the user went to another app"); XCTAssertEqual(u.pressed.filter { !$0.behind }.count, 1)
    }
    /// Nothing is tried from behind when the app is in front already.
    func testAnAppInFrontGetsRealClicksAtOnce() async throws {
        let d = Desk(); d.shape = green; d.frontNow = 1; d.listensBehind = false; d.onPress = { d in d.lk { d.shape = nil }; d.send() }
        let (r, _) = try await run(d, "1s; 9 presses; when green in page then click again 200ms"); XCTAssertEqual(r.way, "front"); XCTAssertEqual(d.pressed.map(\.behind), [false])
    }
    /// A shade that differs in a few pixels is no answer to a press, a new digit is.
    func testFieldsTellADigitFromAShade() {
        func f(_ g: UInt32, _ word: String = "") -> ReflexFrame { var p = Paint(ground: 0xFFFDF8); p.shapes = [(.rect, CGRect(x: 300, y: 350, width: 100, height: 100), g)]; if !word.isEmpty { p.words = [(word, CGPoint(x: 60, y: 80), 26, 0x24211D)] }; return p.frame() }
        let a = f(0x22A55B), b = f(0x23A45C), c = f(0x22A55B, "7"), d = f(0x22A55B, "8"), w = a.box(CGRect(x: 0, y: 0, width: 1, height: 1))
        XCTAssertNotEqual(a.mark(w), b.mark(w)); XCTAssertFalse(ReflexFrame.differ(a.fields(w), b.fields(w))); XCTAssertTrue(ReflexFrame.differ(c.fields(w), d.fields(w)))
        let t = reflexNow(); for _ in 0..<20 { _ = a.fields(w) }; print("REFLEX fields \((reflexNow() - t) / 20) ms")
    }
    func testKeysAndStopText() async throws {
        let d = Desk(); d.shape = green; d.address = "a"
        let (r, _) = try await run(d, "4s; 9 presses; when green in page then key space again 5000ms; stop when text \"Game over\"", read: LocalPerception.vision, look: 5) { [self] in await wait(200); d.lk { d.words = [("Game over", CGPoint(x: 60, y: 80), 40, 0x24211D)] }; d.send() }
        XCTAssertEqual(d.pressed.map(\.action), [.key("space")]); if case .seen = r.end {} else { XCTFail("\(r.end)") }
    }

    // MARK: Following and remembering
    private func at(_ x: CGFloat) -> (Paint.Shape, CGRect, UInt32) { (.rect, CGRect(x: x, y: 350, width: 100, height: 100), 0x22A55B) }
    func testThePointerFollowsAndNothingIsPressed() async throws {
        let d = Desk(); d.frontNow = 1; d.shape = at(200)
        let (r, _) = try await run(d, "5s; 300 presses; when green then follow") { [self] in await wait(350); for i in 1...20 { d.lk { d.shape = at(200 + CGFloat(i) * 15) }; d.send(); await wait(50) }; for _ in 0..<30 { d.send(); await wait(50) } }
        XCTAssertTrue(d.pressed.isEmpty); let led = d.lk { d.led }; XCTAssertGreaterThan(led.count, 3); XCTAssertNil(led[0].last); XCTAssertEqual(led.dropFirst().map(\.last), led.dropLast().map { $0.p })
        XCTAssertEqual(led.last!.p.x, 100 + 550, accuracy: 25, "it ends on the thing"); XCTAssertEqual(r.end, .time)
    }
    func testAThingAtRestIsNotChased() async throws { let d = Desk(); d.frontNow = 1; d.shape = at(200); _ = try await run(d, "1s; 300 presses; when green then follow") { [self] in for _ in 0..<12 { await wait(50); d.send() } }; XCTAssertEqual(d.lk { d.led.count }, 1) }
    func testTheUsersHandEndsIt() async throws { let d = Desk(); d.frontNow = 1; d.taken = true; d.shape = at(200); let (r, _) = try await run(d, "2s; 300 presses; when green then follow"); XCTAssertTrue(lost(r)); XCTAssertEqual(r.presses, 0) }
    func testAShownOrderIsRemembered() async throws {
        let d = Desk(), stop = StopSignal(), r = ReflexRunner(ax: d, gate: d, stop: stop, camera: d, still: d, body: d, sight: { LocalPerception(read: { _, _ in [] }) }, read: { _, _ in [] }, mayPicture: { _ in true }, windows: { _ in [.init(id: 7, bounds: d.frame)] })
        let task = Task { for x in [100, 500, 300] as [CGFloat] { await wait(350); d.lk { d.shape = at(x) }; d.send(); await wait(250); d.lk { d.shape = nil }; d.send() } }
        let o = await r.recall(app: d.app, language: .en, patience: 3, live: { true }, show: { _ in true }); await task.value
        XCTAssertEqual(o.count, 3); for (p, x) in zip(o, [150, 550, 350]) { XCTAssertEqual(p.x * 760, CGFloat(x), accuracy: 10) }; XCTAssertTrue(d.pressed.isEmpty); for _ in 0..<100 where d.lk({ d.stopped }) == 0 { await wait(20) }; XCTAssertEqual(d.lk { d.stopped }, 1)
        // A clock that ticks beside them all the time does not hold it up.
        let c = Desk(), q = ReflexRunner(ax: c, gate: c, stop: StopSignal(), camera: c, still: c, body: c, sight: { LocalPerception(read: { _, _ in [] }) }, read: { _, _ in [] }, mayPicture: { _ in true }, windows: { _ in [.init(id: 7, bounds: c.frame)] })
        // One task draws both, as one window does: two of them could hand in their frames in the wrong order.
        let tick = Task { for i in 0..<300 where !Task.isCancelled { c.lk { c.words = [(String(60 - i / 10), CGPoint(x: 700, y: 40), 26, 0x24211D)]; c.shape = (12..<17).contains(i) ? at(100) : (25..<30).contains(i) ? at(500) : nil }; c.send(); await wait(50) } }
        let from = reflexNow(), w = await q.recall(app: c.app, language: .en, patience: 6, live: { true }, show: { _ in true }), took = reflexNow() - from; tick.cancel()
        XCTAssertEqual(w.count, 2); XCTAssertLessThan(took, 6_000); print("RECALL beside a ticking clock: \(Int(took)) ms")
        stop.stop(); let n = await r.recall(app: d.app, language: .en, patience: 1, live: { true }, show: { _ in true }); XCTAssertEqual(n, [])
    }
    private final class Horn: SoundSource, @unchecked Sendable {
        let l = NSLock(); private var s: (@Sendable (SoundPiece) -> Void)?
        func start(pid: pid_t, window: CGWindowID, onSound: @escaping @Sendable (SoundPiece) -> Void, onEnd: @escaping @Sendable () -> Void) async -> Bool { l.withLock { s = onSound }; return true }
        func stop() async { l.withLock { s = nil } }
        func blow() { let f = l.withLock { s }; f?(SoundPiece(samples: [Float](repeating: 0.3, count: 960), rate: 48_000, at: reflexNow())); f?(SoundPiece(samples: [Float](repeating: 0, count: 9_600), rate: 48_000, at: reflexNow() + 20)) }
    }
    private func hearing(_ d: Desk, _ line: String, ear: Ear?, during: @escaping @Sendable () async -> Void) async throws -> ReflexReport {
        let r = ReflexRunner(ax: d, gate: d, stop: StopSignal(), camera: d, still: d, body: d, sight: { LocalPerception(read: { _, _ in [] }) }, read: { _, _ in [] }, mayPicture: { _ in true }, windows: { _ in [.init(id: 7, bounds: d.frame)] }); r.ear = ear
        let s = try await d.look(at: d.app), side = Task { await during() }, out = await r.run(try ReflexPlan(line), app: d.app, snapshot: s, request: request, live: { true }, show: { _ in true }); await side.value; await r.stopListening(); return out
    }
    func testOnePressForEachSound() async throws {
        let d = Desk(), h = Horn(), r = try await hearing(d, "2s; 9 presses; when sound then key space", ear: Ear(source: h, reader: { s, _, _ in for await _ in s {} }, isBusy: { false })) { [self] in for _ in 0..<3 { await wait(400); h.blow() } }
        XCTAssertEqual(r.end, .time); XCTAssertEqual(r.presses, 3); XCTAssertTrue(d.pressed.allSatisfy { if case .key("space") = $0.action { return true }; return false })
    }
    func testNoRuleAboutSoundWithoutAnEarOrAgainstTheGate() async throws {
        let a = try await hearing(Desk(), "1s; 9 presses; when sound then key space", ear: nil) {}; XCTAssertTrue(refused(a))
        let d = Desk(); d.deaf = "not here"; let b = try await hearing(d, "1s; 9 presses; when sound then key space", ear: Ear(source: Horn(), reader: { _, _, _ in }, isBusy: { false })) {}; XCTAssertTrue(refused(b)); XCTAssertTrue(d.pressed.isEmpty)
    }
}
