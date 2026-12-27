import XCTest
import GlideKit
@testable import GlideBrain

/// The process handling, against a stand-in for the claude binary.
final class ProviderTests: XCTestCase {
    static let script = """
    #!/usr/bin/python3 -u
    import sys, json, os, threading, time
    total = 0.0; busy = threading.Event(); halt = threading.Event(); lock = threading.Lock()
    def out(o):
        with lock: sys.stdout.write(json.dumps(o) + "\\n"); sys.stdout.flush()
    def text(t): out({"type": "stream_event", "event": {"delta": {"type": "text_delta", "text": t}}})
    def result(**k):
        global total
        total += 0.01; out(dict({"type": "result", "is_error": False, "total_cost_usd": total, "usage": {"input_tokens": 10}}, **k))
    def turn(t):
        if "CRASH" in t: os._exit(3)
        if "ENV" in t: text(",".join(sorted(os.environ)) + "\\n")
        elif "PID" in t: text(str(os.getpid()) + "\\n")
        elif "BIG" in t: text("x\\n"); result(usage={"input_tokens": 900000}); return
        elif "HANG" in t or "STUCK" in t:
            text("press|e1\\n")
            while not halt.is_set() or "STUCK" in t: time.sleep(0.005)
            halt.clear(); result(is_error=True, result="interrupted"); return
        else: text("done|ok\\n")
        result()
    for line in sys.stdin:
        m = json.loads(line)
        if m["type"] == "control_request":
            if m["request"]["subtype"] == "interrupt": halt.set()
            out({"type": "control_response", "response": {"subtype": "success", "request_id": m["request_id"]}})
        else: threading.Thread(target=turn, args=("".join(b.get("text", "") for b in m["message"]["content"]) if isinstance(m["message"]["content"], list) else m["message"]["content"],), daemon=True).start()
    """
    var file: URL!
    override func setUpWithError() throws {
        file = FileManager.default.temporaryDirectory.appendingPathComponent("fake-claude-\(UUID().uuidString)")
        try Self.script.write(to: file, atomically: true, encoding: .utf8); chmod(file.path, 0o755)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: file) }
    func make(spare: Bool = true) async throws -> ClaudeProvider {
        let p = ClaudeProvider(.init(model: "m", effort: "low", executable: file.path, keepSpare: spare)); try await p.start(instructions: "x"); return p
    }
    func say(_ p: ClaudeProvider, _ t: String) async -> (String, Double, String?) {
        var s = "", c = 0.0, f: String?
        for await e in p.turn(t) { switch e { case .searching: break; case .text(let x): s += x; case .finished(let x, _): c = x; case .failed(let w): f = w } }
        return (s, c, f)
    }
    func testCostIsPerTurnAndEnvironmentIsMinimal() async throws {
        let p = try await make()
        let a = await say(p, "hello"); XCTAssertEqual(a.0, "done|ok\n"); XCTAssertEqual(a.1, 0.02, accuracy: 1e-6, "the first turn carries the warm up")
        let b = await say(p, "hello"); XCTAssertEqual(b.1, 0.01, accuracy: 1e-6)
        let e = await say(p, "ENV")
        for k in e.0.trimmingCharacters(in: .newlines).split(separator: ",") { XCTAssertTrue(ClaudeProvider.allowedEnvironment.contains(String(k)) || ["LC_CTYPE", "__CF_USER_TEXT_ENCODING"].contains(k) || k.hasPrefix("__PYVENV") || k == "PWD" || k == "SDKROOT" || k == "CPATH" || k == "LIBRARY_PATH" || k == "MANPATH", String(k)) }
        await p.stop()
    }
    func testInterruptFreesTheCallerAtOnce() async throws {
        for (word, spare) in [("HANG", true), ("STUCK", true), ("HANG", false)] {
            let p = try await make(spare: spare)
            if spare { _ = await until { p.processCount == 2 } }
            var it = p.turn(word).makeAsyncIterator(); _ = await it.next()
            let t = nowMs(); await p.interrupt(); let freed = nowMs() - t
            var last: ModelEvent?; while let e = await it.next() { last = e }
            XCTAssertLessThan(freed, 100); XCTAssertLessThan(nowMs() - t, 100)
            guard case .failed("interrupted")? = last else { return XCTFail("\(String(describing: last))") }
            let u = nowMs(); let a = await say(p, "hello"); XCTAssertNil(a.2); XCTAssertEqual(a.0, "done|ok\n"); XCTAssertLessThan(nowMs() - u, 1000)
            await p.stop()
        }
    }
    /// The next process has already answered once before it is needed, and a request never waits for that.
    func testTheNextProcessIsWarmedAndARequestGoesFirst() async throws {
        let p = try await make(); _ = await say(p, "hello")
        let warmed = await until(5) { p.warmed == 1 }; XCTAssertTrue(warmed)
        let old = await say(p, "PID"); _ = await say(p, "BIG"); let new = await say(p, "PID"); XCTAssertNotEqual(old.0, new.0); XCTAssertNil(new.2)
        await p.stop()
    }
    /// Pictures of one task never go out again with the next one, and nothing is started anew when there were none.
    func testASessionThatSawAPictureIsReplacedOnceTheTaskIsOver() async throws {
        let p = try await make(spare: false), g = Sight(id: 1, jpeg: Data([1]), width: 1, height: 1, app: AppRef(name: "", bundleID: "", pid: 0))
        func pid(_ s: Sight? = nil) async -> String { var t = ""; for await e in p.turn("PID", picture: s) { if case .text(let x) = e { t += x } }; return t }
        let a = await pid(); await p.forgetPictures(); let b = await pid(); XCTAssertEqual(a, b)
        _ = await pid(g); let c = await pid(); XCTAssertEqual(c, a, "warm all through the task"); await p.forgetPictures(); let d = await pid(); XCTAssertNotEqual(d, a); XCTAssertFalse(d.isEmpty)
        var it = p.turn("HANG", picture: g).makeAsyncIterator(); _ = await it.next(); await p.interrupt(); await p.forgetPictures(); let e = await pid(); XCTAssertNotEqual(e, d); XCTAssertFalse(e.isEmpty)
        await p.stop()
    }
    func testCrashRestartsAndBigSessionsAreReplaced() async throws {
        let p = try await make()
        let c = await say(p, "CRASH"); XCTAssertNotNil(c.2)
        let a = await say(p, "PID"); XCTAssertNil(a.2)
        let same = await say(p, "PID"); XCTAssertEqual(a.0, same.0)
        let old = p.session; XCTAssertGreaterThan(old, 0); _ = await say(p, "BIG"); let b = await say(p, "PID"); XCTAssertNotEqual(a.0, b.0); XCTAssertNil(b.2); XCTAssertNotEqual(p.session, old, "a new memory has a new number")
        await p.stop(); let z = await say(p, "hello"); XCTAssertNotNil(z.2)
    }
}

/// The real model, on fakes only. Runs with GLIDE_LIVE=1 and uses at most 5 turns.
final class LiveTests: XCTestCase {
    func testHaikuOnFakes() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["GLIDE_LIVE"] == "1", "set GLIDE_LIVE=1")
        let p = ClaudeProvider.fast(); var t = nowMs()
        try await p.start(instructions: Prompts.fast); print("LIVE warm ms", Int(nowMs() - t))                      // turn 1
        let r = Rig(), first = Flag(false), t0 = nowMs()
        let agent = GlideAgent(eyes: r.world, hands: r.world, gate: r.gate, presenter: r.screen, lane: NoLane(), context: NoFacts(), stop: r.stop, fast: p, strong: FakeModel("strong", [.say("ask|not used")]), routines: RoutineStore(file: r.dir.appendingPathComponent("r.json")))
        r.world.onPerform = { _ in if first.set(true) { print("LIVE first action ms", Int(nowMs() - t0)) } }
        let o = await agent.handle(Request(text: "Add \"See you soon\" on a new line at the end of the letter", origin: .typed))   // turn 2
        print("LIVE outcome", o.kind, o.text, "cost", o.costUSD, "total ms", Int(nowMs() - t0))
        XCTAssertEqual(r.world.text["Letter"], "Dear Lea\nSee you soon"); XCTAssertEqual(o.kind, .done)
        _ = await until(5) { p.processCount == 2 }; try await Task.sleep(nanoseconds: 1_500_000_000)
        var it = p.turn("<request>append the numbers one to four hundred, one append line each, to e1</request>").makeAsyncIterator()       // turn 3
        while let e = await it.next() { if case .text = e { break } }
        t = nowMs(); await p.interrupt(); print("LIVE interrupt freed ms", nowMs() - t)
        _ = await until(4) { p.lastSettleMs > 0 }; print("LIVE process settled ms", p.lastSettleMs)
        t = nowMs(); var ok = false
        for await e in p.turn("<request>reply done|ok</request>") { switch e { case .searching: break; case .text: if !ok { ok = true; print("LIVE next turn first text ms", Int(nowMs() - t)) }; case .finished(let c, _): print("LIVE cost with interrupted turn", c); case .failed(let w): print("LIVE failed", w) } }  // turn 4
        XCTAssertTrue(ok); await p.stop()
    }
}
