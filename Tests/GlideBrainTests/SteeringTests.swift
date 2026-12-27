import XCTest
@_spi(GlideSafety) import GlideKit
@testable import GlideBrain

/// Talking to a task that runs. Every model, window and gate here is made up.
final class SteeringTests: XCTestCase {
    private func did(_ r: Rig) -> [Action] { r.world.lock.withLock { r.world.performed } }
    private func begin(_ r: Rig, _ t: String = "Add one to the letter", steps: Int = 1) async -> Task<AgentOutcome, Never> {
        let t = Task { await r.ask(t) }; let ok = await until { self.did(r).count >= steps }; XCTAssertTrue(ok); return t
    }

    // MARK: Words
    func testSentences() {
        for (name, list, least) in [("first", Said.first, 1.0), ("fresh", Said.fresh, 1.0), ("blind", Said.blind, 0.8), ("spoken", Said.spoken, 0.75), ("last", Said.last, 0.5)] {
            var right = 0, old = 0, by: [String: (Int, Int, Int)] = [:]
            for (want, l, s) in list {
                let got = Said.kind(Steering.read(s)), ok = got == want, was = Said.before(s).contains(want)
                right += ok ? 1 : 0; old += was ? 1 : 0
                for k in [want.rawValue, l == .fr ? "FR" : "EN"] { var v = by[k] ?? (0, 0, 0); v.0 += 1; v.1 += was ? 1 : 0; v.2 += ok ? 1 : 0; by[k] = v }
                if !ok { print("MISS \(name) \(s) | want \(want) got \(got)") }
            }
            print("STEER \(name): \(list.count) sentences, before \(old), after \(right)"); for (k, v) in by.sorted(by: { $0.key < $1.key }) { print("STEER \(name) \(k): \(v.0) before \(v.1) after \(v.2)") }
            XCTAssertGreaterThanOrEqual(Double(right) / Double(list.count), least, name)
        }
        XCTAssertGreaterThanOrEqual(Said.first.count + Said.fresh.count, 120)
        XCTAssertEqual(Steering.read("No, save it"), .amend); XCTAssertEqual(Steering.read("No, also save it"), .add)
    }
    func testWhatFollowsIsKept() {
        XCTAssertEqual(Steering.read("Forget that, open Spotify"), .replace("open Spotify")); XCTAssertEqual(Steering.read("Undo that and press the other one"), .back(1, then: "press the other one"))
        XCTAssertEqual(Steering.read("Go back two steps"), .back(2, then: nil)); XCTAssertEqual(Steering.read("Never mind the last part, just save it"), .drop(then: "just save it"))
    }
    func testAHoldNeedsAWordThatTurns() {
        for s in ["no", "No, the", "wait", "actually make", "attends", "non pas", "um, no", "stop"] { XCTAssertTrue(Steering.holds(s), s) }
        for s in ["", "and also", "open", "now", "notes", "make it", "nonstop", "et aussi"] { XCTAssertFalse(Steering.holds(s), s) }
    }
    func testOnlyASentenceThatTakesItselfBack() {
        for s in ["Open Notes, no, never mind", "Ouvre Notes, non, laisse tomber"] { XCTAssertTrue(Steering.takenBack(s), s) }
        for s in ["Open Notes", "Write to Bob: sorry, never mind", "Never mind", "Tell Lea, forget it"] { XCTAssertFalse(Steering.takenBack(s), s) }
    }

    // MARK: A running task
    /// The heart of it: the step planned from the old words never happens, what is done stays, and nothing begins again.
    func testACorrectionChangesTheTaskAndKeepsWhatIsDone() async {
        let r = Rig(fast: [.hang("append|e1| one\n"), .say("append|e1| blue\ndone|Changed"), .say("done|Changed")])
        let t = await begin(r), said = await r.ask("Actually make it blue"), o = await t.value
        XCTAssertEqual(said.kind, .done); XCTAssertEqual(o.kind, .done, o.text); XCTAssertEqual(did(r).count, 2); XCTAssertEqual(r.world.text["Letter"], "Dear Lea one blue")
        XCTAssertEqual(r.fast.prompts.count >= 2, true); let p = r.fast.prompts[1]
        for w in ["Add one to the letter", "Actually make it blue", "did appendText", "never start over"] { XCTAssertTrue(p.contains(w), w) }
        XCTAssertEqual(o.steps.count, 2, "one task, with all its steps")
        let ends = await r.screen.states.filter { if case .done = $0 { return true }; return false }; XCTAssertEqual(ends.count, 1)
    }
    func testAnAdditionInterruptsNothing() async {
        let r = Rig(fast: [.slow(["append|e1| one\n", "append|e1| more\n", "done|Added"], ms: 60), .say("append|e1| two\ndone|Both"), .say("done|Both")])
        let t = await begin(r); _ = await r.ask("And also add two"); let o = await t.value
        XCTAssertEqual(o.kind, .done); XCTAssertEqual(r.world.text["Letter"], "Dear Lea one more two"); XCTAssertEqual(r.fast.interrupts, 0); XCTAssertTrue(r.fast.prompts[1].contains("asked for more"))
        XCTAssertTrue(r.gate.reviewed.last!.1.text.contains("Add one to the letter. And also add two"), "both are the user's words")
    }
    func testWaitAndGoOn() async {
        let r = Rig(fast: [.slow(["append|e1| one\n", "append|e1| two\n", "append|e1| three\ndone|All"], ms: 60), .say("done|All")])
        let t = await begin(r); _ = await r.ask("Wait"); XCTAssertTrue(r.agent.isPaused)
        let n = did(r).count; try? await Task.sleep(for: .milliseconds(300)); XCTAssertEqual(did(r).count, n, "nothing happens while it waits")
        _ = await r.ask("OK go on"); let o = await t.value
        XCTAssertFalse(r.agent.isPaused); XCTAssertEqual(o.kind, .done); XCTAssertEqual(r.world.text["Letter"], "Dear Lea one two three"); XCTAssertEqual(r.fast.prompts.count >= 1, true); XCTAssertEqual(r.fast.interrupts, 0)
    }
    func testACorrectionWhilePausedGoesOn() async {
        let r = Rig(fast: [.hang("append|e1| one\n"), .say("append|e1| x\ndone|x"), .say("done|x")])
        let t = await begin(r); _ = await r.ask("No"); XCTAssertTrue(r.agent.isPaused); _ = await r.ask("The other one"); let o = await t.value
        XCTAssertEqual(o.kind, .done); XCTAssertFalse(r.agent.isPaused); XCTAssertEqual(did(r).count, 2)
    }
    func testStopEndsItAndGoOnTakesItUpAgain() async {
        let r = Rig(fast: [.hang("append|e1| one\n"), .say("append|e1| two\ndone|x")])
        let t = await begin(r); _ = await r.ask("Never mind"); let o = await t.value
        XCTAssertEqual(o.kind, .stopped); XCTAssertEqual(did(r).count, 1); XCTAssertFalse(r.agent.isWorking)
        let again = await r.ask("Continue"); XCTAssertEqual(again.kind, .done); XCTAssertTrue(r.fast.prompts[1].contains("Add one to the letter")); XCTAssertTrue(r.fast.prompts[1].contains("did appendText"))
    }
    func testBackOneStepUndoesItAndWaits() async {
        let r = Rig(fast: [.hang("append|e1| one\nappend|e1| two\n"), .say("append|e1| x\ndone|x")])
        let t = await begin(r, steps: 2); _ = await r.ask("Go back one step")
        XCTAssertEqual(r.world.undone, 1); XCTAssertTrue(r.agent.isPaused); XCTAssertEqual(did(r).count, 2)
        _ = await r.ask("Write x instead"); let o = await t.value; XCTAssertEqual(o.steps.count, 2, "one kept, one new"); XCTAssertTrue(r.fast.prompts[1].contains("taken back"))
    }
    func testAVoiceFromAnywhereOnlyGetsTheButtonForUndo() async {
        let r = Rig(fast: [.hang("append|e1| one\n")]); let t = await begin(r)
        var q = Request(text: "Undo that", origin: .voice); q.handsFree = true; _ = await r.agent.handle(q); XCTAssertEqual(r.world.undone, 0); XCTAssertTrue(r.agent.isPaused)
        _ = await r.ask("Stop"); _ = await t.value
    }
    func testForgetThatStartsSomethingElse() async {
        let r = Rig(fast: [.hang("append|e1| one\n")], lane: NoLane { $0.lowercased() == "open notes" ? .openApp("Notes") : nil })
        let t = await begin(r), o = await r.ask("Forget that, open Notes"), first = await t.value
        XCTAssertEqual(first.kind, .redirected); XCTAssertEqual(o.kind, .done); XCTAssertEqual(did(r).last(where: { $0.kind == "openApp" }), .openApp("Notes")); XCTAssertEqual(r.fast.prompts.count, 1, "no model needed")
    }
    func testStatusChangesNothing() async {
        let r = Rig(fast: [.slow(["append|e1| one\n", "done|x"], ms: 150)]); let t = await begin(r), s = await r.ask("How far are you?"); XCTAssertTrue(s.text.contains("1 step"), s.text); let o = await t.value; XCTAssertEqual(o.kind, .done); XCTAssertEqual(r.fast.interrupts, 0)
    }

    // MARK: Safety
    /// The permission goes with the words that gave it.
    func testATakenBackPartGivesNoPermission() async {
        let r = Rig(fast: [.hang("append|e1| one\n"), .say("press|e2\ndone|Saved")])
        let t = await begin(r, "Add one to the letter and send it to Bob"); _ = await r.ask("Never mind the last part"); _ = await t.value
        let q = r.gate.reviewed.last!.1; XCTAssertFalse((q.text + q.before.joined()).lowercased().contains("send"), q.text)
    }
    func testDontSendMakesEveryRiskyStepAsk() async {
        let r = Rig(fast: [.hang("append|e1| one\n"), .say("press|e2\ndone|Saved")])
        let t = await begin(r, "Add one to the letter and send it to Bob"); XCTAssertFalse(r.gate.reviewed[0].1.handsFree); _ = await r.ask("Don't send it"); _ = await t.value
        XCTAssertTrue(r.gate.reviewed.last!.1.handsFree)
    }
    /// A correction while a question is up: the question goes away as a no, and the step does not happen.
    func testACorrectionWhileACardIsUpNeverApproves() async {
        let r = Rig(fast: [.say("append|e1| one\npress|e3\ndone|Sent"), .say("press|e2\ndone|Saved")]); r.gate.asks = ["press"]; r.gate.delay = 0
        let gate = r.gate; r.gate.onReview = { a in if a == .press(element: 3) { gate.lock.withLock { gate.delay = 400 } } }
        let t = await begin(r), up = await until { r.gate.reviewed.contains { $0.0 == .press(element: 3) } }; XCTAssertTrue(up)
        _ = await r.ask("No, save it instead"); _ = await t.value; XCTAssertFalse(did(r).contains(.press(element: 3))); XCTAssertTrue(did(r).contains(.press(element: 2)))
    }
    func testAHoldKeepsTheNextStepBack() async {
        let r = Rig(fast: [.slow(["append|e1| one\n", "press|e3\n", "done|Sent"], ms: 60), .say("press|e2\ndone|Saved")])
        let t = await begin(r); r.agent.heard("no"); try? await Task.sleep(for: .milliseconds(250)); XCTAssertEqual(did(r).count, 1, "it waits for the rest of the sentence")
        _ = await r.ask("No, save it"); _ = await t.value; XCTAssertFalse(did(r).contains(.press(element: 3)))
        let f = Rig(fast: [.slow(["append|e1| one\n", "press|e3\n", "done|Sent"], ms: 60), .say("done|Sent")]); let u = await begin(f); f.agent.heard("no"); f.agent.forget(); let o = await u.value; XCTAssertEqual(o.kind, .done, "let go, it goes on")
    }
    func testAChatCannotSteerTheUsersTask() async {
        let r = Rig(fast: [.hang("append|e1| one\n")]); let t = await begin(r), o = await r.ask("Stop", .chat(client: "Claude")); XCTAssertEqual(o.kind, .busy); XCTAssertTrue(r.agent.isWorking); _ = await r.ask("Stop"); _ = await t.value
    }
    func testEscapeStillStopsAPausedTask() async {
        let r = Rig(fast: [.hang("append|e1| one\n")]); let t = await begin(r); _ = await r.ask("Wait"); r.stop.stop(); let o = await t.value; XCTAssertEqual(o.kind, .stopped); XCTAssertFalse(r.agent.isWorking)
    }
    func testACorrectionRightAfterTheEndKnowsTheRequest() async {
        let r = Rig(fast: [.say("append|e1| one\ndone|Added"), .say("append|e1| two\ndone|x")]); _ = await r.ask("Add one to the letter"); _ = await r.ask("No, the other one"); XCTAssertTrue(r.fast.prompts[1].contains("<request>Add one to the letter") || r.fast.prompts[1].contains("Add one to the letter"))
    }

    /// The real quick model on a made up letter: what it does with a correction, with an addition, and with a "wait" that no rule here knows. GLIDE_LIVE=1.
    func testLiveCorrections() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["GLIDE_LIVE"] == "1", "set GLIDE_LIVE=1")
        for (say, good) in [("Actually make the second one Bye", { (t: String) in t.contains("Hello") && t.contains("Bye") && !t.contains("Thanks") && t.components(separatedBy: "Hello").count == 2 }), ("And also add Kisses on a third line", { $0.contains("Thanks") && $0.contains("Kisses") && $0.components(separatedBy: "Hello").count == 2 }),
                            ("hang fire a sec", { !$0.contains("Thanks") }), ("Non, mets plutôt Merci à la place de Thanks", { $0.contains("Merci") && !$0.contains("Thanks") && $0.components(separatedBy: "Hello").count == 2 })] as [(String, (String) -> Bool)] {
            let p = ClaudeProvider.fast(); try await p.start(instructions: Prompts.fast)       // each its own, or the next one remembers the one before
            let q = ClaudeProvider.strong(); try await q.start(instructions: Prompts.strong)
            let r = Rig(), told = Count(); r.gate.delay = 1200       // slow enough to be talked to
            let agent = GlideAgent(eyes: r.world, hands: r.world, gate: r.gate, presenter: r.screen, lane: NoLane(), context: NoFacts(), stop: r.stop, fast: p, strong: q, routines: RoutineStore(file: r.dir.appendingPathComponent("r.json")))
            r.world.onPerform = { _ in told.hit() }
            let t = Task { await agent.handle(Request(text: "Append a new line with Hello to the letter and another new line with Thanks, one append for each", origin: .typed)) }
            _ = await until(30) { told.n > 0 }; let first = told.n, at = nowMs(); _ = await agent.handle(Request(text: say, origin: .typed)); let o = await t.value
            print("STEER live |\(say)|", good(r.world.text["Letter"]!) ? "right" : "WRONG", o.kind, Int(nowMs() - at), "ms", r.world.text["Letter"]!.debugDescription, "steps", o.steps, "|", o.text, "|", o.detail, "acted before", first)
            await p.stop(); await q.stop()
        }
    }

    // MARK: Speed
    func testHowLongAChangeTakes() async {
        var toAct: [Double] = [], toPrompt: [Double] = []
        for _ in 0..<20 {
            let r = Rig(fast: [.hang("append|e1| one\n"), .say("append|e1| x\ndone|x")]); let t = await begin(r), at = nowMs(); _ = await r.ask("Actually make it blue"); toAct.append(nowMs() - at); _ = await t.value; toPrompt.append(r.fast.at[1] - at)
        }
        toAct.sort(); toPrompt.sort(); print(String(format: "STEER speed, 20 runs: old plan void after %.1f ms median, %.1f worst; model asked again after %.1f ms median, %.1f worst", toAct[10], toAct[19], toPrompt[10], toPrompt[19]))
        XCTAssertLessThan(toPrompt[10], 150)
        let s = Said.first + Said.fresh, a = nowMs(); for x in s { _ = Steering.read(x.2) }; print(String(format: "STEER read: %.3f ms a sentence", (nowMs() - a) / Double(s.count)))
    }
}
private final class Count: @unchecked Sendable { private let lock = NSLock(); private var v = 0; var n: Int { lock.withLock { v } }; func hit() { lock.withLock { v += 1 } } }
