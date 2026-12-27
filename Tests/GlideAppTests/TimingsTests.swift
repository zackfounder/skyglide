import XCTest
import GlideKit
import GlideSafety
@testable import Glide
@testable import GlideBrain

/// A clock moved by hand.
private final class Hand: @unchecked Sendable { var t = 1000.0 }
private final class Quiet: StatePresenter, ApprovalPresenter, @unchecked Sendable {
    nonisolated init() {}
    @MainActor func show(_ s: GlideState) {}
    @MainActor func point(at rect: CGRect?) {}
    nonisolated func ask(_ c: ApprovalCard) async -> Bool { false }
}
/// A model that never comes to an end by itself.
private final class Endless: ModelProvider, @unchecked Sendable {
    let name = "endless"; private let lock = NSLock(); private var open: [AsyncStream<ModelEvent>.Continuation] = []
    var started: Bool { lock.withLock { !open.isEmpty } }
    func start(instructions: String) async throws {}
    func turn(_ text: String) -> AsyncStream<ModelEvent> { AsyncStream { c in lock.withLock { open.append(c) } } }
    func interrupt() async { lock.withLock { let o = open; open = []; return o }.forEach { $0.yield(.failed("interrupted")); $0.finish() } }
    func stop() async { await interrupt() }
}
private struct Nothing: ContextSource { func facts(for request: String, limit: Int) async -> String { "" } }
private final class OneWindow: Eyes, @unchecked Sendable {
    let app = AppRef(name: "Notes", bundleID: "com.apple.Notes", pid: 1)
    func frontApp() async -> AppRef? { app }
    func app(named: String) async -> AppRef? { app }
    func look(at a: AppRef) async throws -> Snapshot { Snapshot(app: app, window: "Notes", elements: [ScreenElement(id: 1, role: "button", label: "New")], text: "Notes") }
}
private final class FakeHands: Hands, @unchecked Sendable {
    func target(of action: Action, in snapshot: Snapshot?) async -> CGRect? { nil }
    func perform(_ a: AuthorizedAction) async throws -> ActionResult { ActionResult(ok: true, summary: "Done", canUndo: false) }
    func undoLast() async throws -> ActionResult { throw GlideError.unsupported("") }
}
private struct Always: InstantLane { func match(_ text: String, language: Language, snapshot: Snapshot?) -> Action? { .scroll(element: nil, lines: 3) } }
private struct Never: InstantLane { func match(_ text: String, language: Language, snapshot: Snapshot?) -> Action? { nil } }

final class TimingsTests: XCTestCase {
    private var home: URL!, hand = Hand()
    override func setUp() async throws { home = FileManager.default.temporaryDirectory.appendingPathComponent("clock-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true); hand = Hand() }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: home) }
    private func clock() -> Timings { let h = hand; return Timings(folder: home, time: { h.t }) }
    private func rows(_ c: Timings) -> [String] {
        c.flush(); return ((try? String(contentsOf: home.appendingPathComponent("timings.csv"), encoding: .utf8)) ?? "").split(separator: "\n").map { $0.split(separator: ",").dropFirst().joined(separator: " ") }
    }

    func testASimpleSpokenCommand() {
        let c = clock(), id = UUID()
        c.mark("release"); hand.t += 200; c.begin(id, voice: true); hand.t += 30; c.local(id, ok: true); hand.t += 10; c.shown()
        XCTAssertEqual(rows(c), ["instant_first_action 230", "instant_total 240"])
    }
    func testARequestToClaudeIsNeverMixedWithSimpleOnes() {
        let c = clock(), id = UUID()
        c.mark("release"); c.begin(id, voice: true); hand.t += 900; c.sending(id); hand.t += 100; c.acted(id); hand.t += 500; c.sending(id); c.acted(id); hand.t += 1000; c.ended(id, done: true, model: true); hand.t += 5; c.shown(); c.shown()
        XCTAssertEqual(rows(c), ["speech_end_to_action_sent 900", "speech_end_to_first_action 1000", "request_total 2505"])
    }
    func testTypedWordsAreNotCalledSpoken() {
        let c = clock(), a = UUID(), b = UUID()
        c.mark("release"); hand.t += 5000; c.begin(a, voice: false); hand.t += 7; c.local(a, ok: true); c.shown()
        c.begin(b, voice: false); hand.t += 70; c.acted(b); c.ended(b, done: true, model: true)
        XCTAssertEqual(rows(c), ["typed_instant_action 7", "instant_total 7", "request_to_first_action 70"])
    }
    func testAnAnswerWithoutAStep() {
        let c = clock(), a = UUID(), b = UUID()
        c.begin(a, voice: false); hand.t += 800; c.ended(a, done: true, model: true); c.shown()
        c.begin(b, voice: false); hand.t += 300; c.worded(); hand.t += 4000; c.worded(); c.ended(b, done: true, model: true); c.shown()      // a page shows a short answer first
        XCTAssertEqual(rows(c), ["answer_first_word 800", "request_total 800", "answer_first_word 300", "request_total 4300"])
    }
    func testWaitingForTheUserIsNotCounted() {
        let c = clock(), a = UUID()
        c.begin(a, voice: false); hand.t += 100; c.asking(true); hand.t += 9000; c.asking(true); hand.t += 1000; c.asking(false); hand.t += 50; c.acted(a); c.ended(a, done: true, model: true); c.shown()
        XCTAssertEqual(rows(c), ["request_to_first_action 150", "request_total 150"])
    }
    func testNeitherAKnownCommandNorAModel() {
        let c = clock(), a = UUID()
        c.mark("release"); c.begin(a, voice: true); hand.t += 60; c.acted(a); c.ended(a, done: true, model: false); c.shown()
        XCTAssertEqual(rows(c), ["other_first_action 60", "other_total 60"])
    }
    func testStopAndWhatDoesNotCount() {
        let c = clock(), a = UUID(), b = UUID()
        c.stopping()                                                             // nothing was running
        c.begin(a, voice: false); hand.t += 100; c.stopping(); hand.t += 20; c.stopping(); hand.t += 13; c.ended(a, done: false, model: true); c.shown(); c.stopping(); hand.t += 900
        c.begin(b, voice: false); c.acted(a); c.ended(a, done: true, model: true); hand.t += 10; c.ended(b, done: false, model: false); c.shown()      // what comes late from the old one changes nothing
        XCTAssertEqual(rows(c), ["stop 33"])
    }
    func testNothingButNamesAndNumbersIsWritten() throws {
        let c = clock(), id = UUID(); c.begin(id, voice: false); hand.t += 1; c.local(id, ok: true); c.shown(); c.flush()
        for l in try String(contentsOf: home.appendingPathComponent("timings.csv"), encoding: .utf8).split(separator: "\n") { XCTAssertNotNil(l.range(of: "^[0-9TZ:-]+,[a-z_]+,[0-9]+$", options: .regularExpression), String(l)) }
    }

    // MARK: With the real agent
    private func agent(_ c: Timings, _ lane: InstantLane, _ model: Endless, _ stop: StopSignal) -> GlideAgent {
        let out = Quiet(), gate = Gate(presenter: out, eyes: nil, stop: stop, folder: home)
        let a = GlideAgent(eyes: OneWindow(), hands: TimedHands(FakeHands(), clock: c), gate: gate, presenter: out, lane: TimedLane(lane: lane, clock: c), context: Nothing(), stop: stop, fast: model, strong: model, routines: RoutineStore(file: home.appendingPathComponent("r.json")))
        a.onFinish = { r, o, _ in c.ended(r.id, done: o.kind == .done, model: o.costUSD > 0) }
        return a
    }
    func testTheAgentsOwnSimpleCommandIsCountedAsOne() async {
        let c = Timings(folder: home), a = agent(c, Always(), Endless(), StopSignal()), r = Request(text: "scroll down", origin: .voice)
        c.mark("release"); c.begin(r.id, voice: true); await a.run(r)
        XCTAssertEqual(rows(c).map { $0.split(separator: " ")[0] }, ["speech_end_to_action_sent", "instant_first_action"])
    }
    /// Escape twice to the end of the task, with the real agent and gate, a model that never ends, and stand in eyes and hands. Closing a real connection to Claude is not in it.
    func testStopOfARunningRequest() async {
        var took: [Double] = []
        let stop = StopSignal(), model = Endless(), c = Timings(folder: home), a = agent(c, Never(), model, stop)
        for _ in 0..<50 {
            let r = Request(text: "tidy up my notes about the garden", origin: .typed); c.begin(r.id, voice: false)
            let t = Task { await a.run(r) }
            var waited = 0; while !model.started, waited < 4000 { try? await Task.sleep(for: .milliseconds(1)); waited += 1 }
            XCTAssertTrue(model.started)
            let from = Timings.now(); c.stopping(); stop.stop(); await t.value; took.append(Timings.now() - from)
            await model.interrupt()
        }
        let s = took.sorted(); print(String(format: "MEASURED stop, stand in model: p50 %.1f ms, p95 %.1f ms, max %.1f ms, n %d", s[24], s[47], s[49], s.count))
        XCTAssertEqual(rows(c).filter { $0.hasPrefix("stop ") }.count, 50); XCTAssertLessThan(s[24], 100)
    }
}
