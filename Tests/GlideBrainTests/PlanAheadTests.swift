import XCTest
@_spi(GlideSafety) import GlideKit
@testable import GlideBrain

/// A model with a second session for guesses, used for the quick one and for the planner.
private final class Two: QuickProvider, @unchecked Sendable {
    let name: String, real: FakeModel, beside: FakeModel, canGuess: Bool
    private let lock = NSLock(); private var _kept = 0, _dropped = 0
    var kept: Int { lock.withLock { _kept } }
    var dropped: Int { lock.withLock { _dropped } }
    init(_ n: String, _ r: [FakeModel.Reply], guesses: [FakeModel.Reply], canGuess: Bool = true) { name = n; real = FakeModel(n, r); beside = FakeModel(n + " beside", guesses); self.canGuess = canGuess }
    func start(instructions: String) async throws {}
    func turn(_ t: String) -> AsyncStream<ModelEvent> { real.turn(t) }
    func turn(_ t: String, thinking: Bool) -> AsyncStream<ModelEvent> { real.turn(t) }
    func guess(_ t: String) -> AsyncStream<ModelEvent> { beside.turn(t) }
    func keepGuess() async -> Bool { lock.withLock { _kept += 1 }; return true }
    func dropGuess() async { lock.withLock { _dropped += 1 }; await beside.interrupt() }
    func interrupt() async { await real.interrupt() }
    func stop() async {}
}
private final class Events: @unchecked Sendable { private let lock = NSLock(); private var v: [AheadEvent] = []; func add(_ e: AheadEvent) { lock.withLock { v.append(e) } }; var all: [AheadEvent] { lock.withLock { v } } }
private struct PlanRig {
    let world = World(), gate = FakeGate(), stop = StopSignal(), told = Events(), quick: Two, strong: Two, agent: GlideAgent
    init(_ real: [FakeModel.Reply] = [], guesses: [FakeModel.Reply] = [], strong s: [FakeModel.Reply] = [], plans: [FakeModel.Reply] = [], spare: Bool = true) {
        quick = Two("quick", real, guesses: guesses); strong = Two("strong", s, guesses: plans, canGuess: spare)
        agent = GlideAgent(eyes: world, hands: world, gate: gate, presenter: Screen(), lane: NoLane(), context: NoFacts(), stop: stop, fast: quick, strong: strong,
                           routines: RoutineStore(file: URL(fileURLWithPath: "/tmp/gl-\(UUID().uuidString.prefix(8))/r.json")))
        world.answers = true; agent.onAhead = { [told] in told.add($0) }
    }
    var performed: [Action] { world.lock.withLock { world.performed } }
    func say(_ t: String) async -> AgentOutcome { await agent.handle(Request(text: t, origin: .voice)) }
    func guess(_ t: String) async -> Bool { let n = told.all.count; agent.think(ahead: t, language: .en); return await until(0.6) { told.all.count > n } }
}

final class PlanAheadTests: XCTestCase {
    private let hard = "If the letter has a total press the save button, otherwise press the send button"

    func testThePlannerStartsWhileTheUserTalksAndActsOnlyAfterwards() async {
        let r = PlanRig(guesses: [.say("defer", cost: 0.001)], strong: [.say("done|Saved", cost: 0), .say("done|Saved", cost: 0)], plans: [.say("press|e2\n", cost: 0.004)])
        let sent = await r.guess(hard); XCTAssertTrue(sent); let planned = await until { r.strong.beside.prompts.count == 1 }; XCTAssertTrue(planned)
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(r.performed, [], "nothing is done while the user talks"); XCTAssertEqual(r.gate.reviewed.count, 0)
        XCTAssertFalse(r.strong.beside.prompts[0].contains("Another model is planning"), "the planner gets the request itself, not the lead's order")
        let o = await r.say(hard)
        XCTAssertEqual(r.performed, [.press(element: 2)]); XCTAssertEqual(r.gate.reviewed.count, 1, "through the gate like any step")
        XCTAssertEqual(r.strong.kept, 1); XCTAssertEqual(r.quick.kept, 1); XCTAssertFalse(r.strong.real.prompts.isEmpty, "and the check before done still happens"); XCTAssertTrue(r.strong.real.prompts.last!.contains("Check the result"))
        XCTAssertEqual(o.costUSD, 0.005, accuracy: 1e-9); XCTAssertEqual(r.strong.dropped, 0)
    }
    func testOtherWordsThrowBothAway() async {
        let r = PlanRig([.say("defer")], guesses: [.say("defer")], strong: [.say("press|e3\n"), .say("done|Sent")], plans: [.say("press|e2\n")])
        _ = await r.guess(hard)
        _ = await r.say("If the letter has no total press the save button, otherwise press the send button")
        XCTAssertEqual(r.performed, [.press(element: 3)]); XCTAssertEqual(r.strong.kept, 0); XCTAssertEqual(r.quick.kept, 0)
        let gone = await until { r.strong.dropped == 1 && r.quick.dropped == 1 }; XCTAssertTrue(gone)
    }
    func testAStopAndACancelledHoldThrowThePlanAway() async {
        for stops in [false, true] {
            let r = PlanRig(guesses: [.hang("")], plans: [.hang("press|e2\n")]); _ = await r.guess(hard); _ = await until { r.strong.beside.prompts.count == 1 }
            if stops { r.stop.stop() } else { r.agent.forget() }
            let gone = await until { r.strong.dropped == 1 && r.quick.dropped == 1 }; XCTAssertTrue(gone); XCTAssertEqual(r.performed, [])
        }
    }
    func testAPlainRequestNeverWakesThePlannerNorDoesPrivateMode() async {
        let r = PlanRig(guesses: [.say("press|e2\ndone|Saved")], plans: [.say("press|e2\n")])
        _ = await r.guess("Press the save button"); _ = await r.say("Press the save button")
        XCTAssertEqual(r.strong.beside.prompts.count, 0); XCTAssertEqual(r.strong.dropped, 0); XCTAssertEqual(r.strong.kept, 0)
        let p = PlanRig(); p.agent.isPrivate = { true }; let sent = await p.guess(hard); XCTAssertFalse(sent); XCTAssertEqual(p.strong.beside.prompts.count + p.quick.beside.prompts.count, 0)
    }
    func testAPlannerWithoutASpareSessionJustStartsLater() async {
        let r = PlanRig(guesses: [.say("defer")], strong: [.say("press|e2\n"), .say("done|Saved")], plans: [.say("press|e3\n")], spare: false)
        _ = await r.guess(hard); _ = await r.say(hard)
        XCTAssertEqual(r.strong.beside.prompts.count, 0); XCTAssertEqual(r.strong.kept, 0); XCTAssertEqual(r.performed, [.press(element: 2)])
    }
    /// The page the quick model opens is news to the planner, so what it had begun is not used.
    func testAPlanMadeBeforeThePageOpenedIsNotCarriedOut() async {
        let r = PlanRig(guesses: [.say("url|https://www.google.com/travel/flights\n")], strong: [.say("press|e3\n"), .say("done|x")], plans: [.hang("")])
        let words = "Find a flight to Rome and if it is under 100 euros write the price in my letter"
        _ = await r.guess(words); _ = await until { r.strong.beside.prompts.count == 1 }
        // The kept session is the real one from then on, and its turn is ended by the interrupt.
        let run = Task { await r.say(words) }; _ = await until { r.performed.count == 1 }; await r.strong.beside.interrupt(); _ = await run.value
        XCTAssertEqual(r.performed.first, .openURL("https://www.google.com/travel/flights")); XCTAssertFalse(r.performed.contains(.press(element: 2)))
        XCTAssertTrue(r.strong.real.prompts[0].contains("did openURL"), "it goes on from the new page")
    }
    /// A planner that needs 1 s and is asked 0.6 s before the words are final has 0.4 s left. Without a spare session it needs the whole second.
    func testTheHeadStartIsTakenOffTheWait() async {
        var took: [Bool: Double] = [:]
        for spare in [true, false] {
            let r = PlanRig(guesses: [.say("defer")], strong: spare ? [.say("done|Saved"), .say("done|Saved")] : [.slow(["press|e2\n"], ms: 1000), .say("done|Saved"), .say("done|Saved")], plans: [.slow(["press|e2\n"], ms: 1000)], spare: spare)
            nonisolated(unsafe) var at = 0.0; r.world.onPerform = { _ in if at == 0 { at = nowMs() } }
            _ = await r.guess(hard); try? await Task.sleep(for: .milliseconds(600)); let t = nowMs()
            _ = await r.say(hard); XCTAssertEqual(r.performed.first, .press(element: 2)); took[spare] = at - t
        }
        print("PLAN AHEAD first step after the final words: \(Int(took[true]!)) ms, without it \(Int(took[false]!)) ms")
        XCTAssertLessThan(took[true]!, took[false]! - 250)
    }
    /// Haiku 5.5 thinks when it wants to, whatever is asked, so a question loses nothing by being asked early.
    func testAQuestionIsAskedEarlyToo() async {
        let r = PlanRig(guesses: [.say("done|Dear Lea")]); let sent = await r.guess("What does the letter say?"); XCTAssertTrue(sent)
        let o = await r.say("What does the letter say?"); XCTAssertEqual(o.text, "Dear Lea"); XCTAssertEqual(r.quick.real.prompts.count, 0); XCTAssertEqual(r.performed, [])
        for s in ["Play this game until it is over", "What is 12 times 9"] { let n = PlanRig(); let c = await n.guess(s); XCTAssertFalse(c, s) }
    }
}
