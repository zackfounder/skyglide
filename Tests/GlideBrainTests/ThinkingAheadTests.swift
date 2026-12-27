import XCTest
@_spi(GlideSafety) import GlideKit
@testable import GlideBrain

/// A quick model with a second session for guesses.
private final class QuickFake: QuickProvider, @unchecked Sendable {
    let name = "quick", real: FakeModel, beside: FakeModel
    private let lock = NSLock(); private var _thinking: [Bool] = [], _kept = 0, _dropped = 0
    var thinking: [Bool] { lock.withLock { _thinking } }
    var kept: Int { lock.withLock { _kept } }
    var dropped: Int { lock.withLock { _dropped } }
    init(_ r: [FakeModel.Reply], guesses: [FakeModel.Reply]) { real = FakeModel("real", r); beside = FakeModel("beside", guesses) }
    func start(instructions: String) async throws {}
    func turn(_ t: String) -> AsyncStream<ModelEvent> { turn(t, thinking: true) }
    func turn(_ t: String, thinking: Bool) -> AsyncStream<ModelEvent> { lock.withLock { _thinking.append(thinking) }; return real.turn(t) }
    func guess(_ t: String) -> AsyncStream<ModelEvent> { beside.turn(t) }
    func keepGuess() async -> Bool { lock.withLock { _kept += 1 }; return true }
    func dropGuess() async { lock.withLock { _dropped += 1 }; await beside.interrupt() }
    func interrupt() async { await real.interrupt() }
    func stop() async {}
}
private final class Told: @unchecked Sendable { private let lock = NSLock(); private var v: [AheadEvent] = []; func add(_ e: AheadEvent) { lock.withLock { v.append(e) } }; var all: [AheadEvent] { lock.withLock { v } } }

private struct AheadRig {
    let world = World(), gate = FakeGate(), stop = StopSignal(), told = Told(), quick: QuickFake, strong: FakeModel, agent: GlideAgent
    init(_ real: [FakeModel.Reply] = [], guesses: [FakeModel.Reply] = [], strong s: [FakeModel.Reply] = [], lane: NoLane = NoLane()) {
        quick = QuickFake(real, guesses: guesses); strong = FakeModel("strong", s)
        agent = GlideAgent(eyes: world, hands: world, gate: gate, presenter: Screen(), lane: lane, context: NoFacts(), stop: stop, fast: quick, strong: strong,
                           routines: RoutineStore(file: URL(fileURLWithPath: "/tmp/gl-\(UUID().uuidString.prefix(8))/r.json")))
        world.answers = true
        agent.onAhead = { [told] in told.add($0) }
        agent.quietReview = { [gate] a, r in gate.asks.contains(a.kind) ? .refused("would ask") : await gate.review(a, app: nil, snapshot: nil, request: r) }
    }
    var performed: [Action] { world.lock.withLock { world.performed } }
    func say(_ t: String) async -> AgentOutcome { await agent.handle(Request(text: t, origin: .voice)) }
    func guess(_ t: String) async -> Bool { let n = told.all.count; agent.think(ahead: t, language: .en); return await until(0.6) { told.all.count > n } }
}

final class ThinkingAheadTests: XCTestCase {
    func testAGuessThatWasRightIsUsedAndNothingHappensBefore() async {
        let r = AheadRig(guesses: [.say("press|e2\ndone|Saved", cost: 0.004)])
        let sent = await r.guess("Press the save button"); XCTAssertTrue(sent)
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(r.performed, [], "nothing is done while the user talks"); XCTAssertEqual(r.gate.reviewed.count, 0)
        let o = await r.say("Um, press the save button.")
        XCTAssertEqual(o.kind, .done, o.text); XCTAssertEqual(r.performed, [.press(element: 2)]); XCTAssertEqual(r.gate.reviewed.count, 1, "through the gate like any step")
        XCTAssertEqual(r.quick.real.prompts.count, 0); XCTAssertEqual(r.quick.kept, 1); XCTAssertEqual(o.costUSD, 0.004, accuracy: 1e-9); XCTAssertEqual(r.told.all, [.guessSent, .guessUsed])
    }
    func testAWrongGuessIsThrownAwayAndLeavesNoTrace() async {
        let r = AheadRig([.say("press|e3\ndone|Sent")], guesses: [.say("press|e2\ndone|Saved")])
        _ = await r.guess("Press the save button")
        let o = await r.say("Press the save button's neighbour")
        XCTAssertEqual(o.kind, .done); XCTAssertEqual(r.performed, [.press(element: 3)]); XCTAssertEqual(r.quick.kept, 0)
        let dropped = await until { r.quick.dropped == 1 }; XCTAssertTrue(dropped); XCTAssertEqual(r.told.all, [.guessSent, .guessWasted])
        XCTAssertFalse(r.quick.real.prompts[0].contains("save button</request>"))
    }
    func testAChangedScreenMakesTheGuessUseless() async {
        let r = AheadRig([.say("done|x"), .say("done|x")], guesses: [.say("press|e2\ndone|Saved")])
        _ = await r.guess("Press the save button"); r.world.lock.withLock { r.world.front = "Page" }
        try? await Task.sleep(for: .milliseconds(1600))       // the early look is too old by now
        _ = await r.say("Press the save button"); XCTAssertEqual(r.quick.kept, 0); XCTAssertEqual(r.performed, [])
    }
    func testNothingIsSentInPrivateModeOrForAnInstantCommand() async {
        let r = AheadRig(); r.agent.isPrivate = { true }
        let a = await r.guess("Press the save button"); XCTAssertFalse(a); XCTAssertEqual(r.quick.beside.prompts.count, 0)
        r.agent.headStart(.openApp("Notes"), said: "open Notes and", language: .en); try? await Task.sleep(for: .milliseconds(80)); XCTAssertEqual(r.performed, [])
        let i = AheadRig(lane: NoLane { $0.hasPrefix("Open the app") ? .openApp("Notes") : nil })
        let b = await i.guess("Open the app Notes"); XCTAssertFalse(b)
        for s in ["Undo", "What is 12 times 9", "Open the", "Find flights to", "Explain how a plane flies in the sky"] { let c = await i.guess(s); XCTAssertFalse(c, s) }
    }
    func testACancelledHoldAndAStopThrowTheGuessAway() async {
        for stops in [false, true] {
            let r = AheadRig([.say("done|x"), .say("done|x")], guesses: [.hang("press|e2\n")])
            _ = await r.guess("Press the save button")
            if stops { r.stop.stop() } else { r.agent.forget() }
            let dropped = await until { r.quick.dropped == 1 }; XCTAssertTrue(dropped)
            _ = await r.say("Press the save button"); XCTAssertEqual(r.quick.kept, 0); XCTAssertEqual(r.performed, [])
        }
    }
    func testAtMostThreeGuessesInOneHold() async {
        let r = AheadRig(guesses: Array(repeating: .hang(""), count: 9))
        for s in ["Find a flight today", "Find a flight today from Paris", "Find a flight today from Paris nonstop", "Find a flight today from Paris nonstop cheap", "Find a flight today from Paris nonstop cheap fast"] { _ = await r.guess(s) }
        XCTAssertEqual(r.quick.beside.prompts.count, 2, "the last one is kept for the whole request")
        for s in ["Find a flight today from Paris nonstop cheap fast now", "Find a flight today from Paris nonstop cheap fast now or later"] { let n = r.told.all.count; r.agent.think(ahead: s, language: .en, whole: true); _ = await until(0.6) { r.told.all.count > n } }
        XCTAssertEqual(r.quick.beside.prompts.count, Ahead.most); XCTAssertTrue(r.quick.beside.prompts.last!.contains("cheap fast now"))
    }
    func testSameWords() {
        for (a, b) in [("find flights to Lisbon", "Find flights to Lisbon."), ("um find flights to Lisbon", "Find flights, to Lisbon please"), ("play l’album", "play l'album"), ("if it rains tell me", "If it rains, tell me.")] { XCTAssertTrue(Ahead.same(a, b), a) }
        for (a, b) in [("press save", "don't press save"), ("press save", "press save now or not"), ("set it to 3.5", "set it to 35"), ("write hello bob", "write Hello, Bob"), ("find flights to Lisbon", "find flights to Lisbon tomorrow"), ("", "")] { XCTAssertFalse(Ahead.same(a, b), a) }
        XCTAssertTrue(Ahead.same("write hello Bob", "write hello Bob."))
        XCTAssertFalse(Ahead.isWhole("go on")); XCTAssertFalse(Ahead.isWhole("find me a flight to")); XCTAssertTrue(Ahead.isWhole("find me a flight to Rome"))
    }

    func testWordsToTypeMustBeExact() {
        for (a, b) in [("enter hello bob in the box", "Enter Hello, Bob in the box"), ("insert dear lea", "insert Dear Léa"), ("saisis bonjour bob", "saisis Bonjour, Bob"), ("rédige cher bob", "rédige Cher Bob")] { XCTAssertFalse(Ahead.same(a, b), a) }
        XCTAssertTrue(Ahead.same("trouve un train entre Paris et Lyon", "Trouve un train entre Paris et Lyon."))
    }
    /// The window got new controls while the user spoke. An ID that was not on the screen the guess saw means nothing now.
    func testAGuessCannotPressWhatItNeverSaw() async {
        let r = AheadRig([.say("done|x"), .say("done|x")], guesses: [.say("press|e9\ndone|Saved")])
        _ = await r.guess("Press the save button"); r.world.lock.withLock { r.world.shift = 1 }
        try? await Task.sleep(for: .milliseconds(1600))
        _ = await r.say("Press the save button"); XCTAssertEqual(r.quick.kept, 1); XCTAssertEqual(r.performed, [])
    }
    func testTheLeadIsPaidForWhenItOpensAPage() async {
        let r = AheadRig([.say("url|https://www.google.com/travel/flights\ndone|x", cost: 0.05)], strong: [.hang(""), .say("press|e2\ndone|x", cost: 0), .say("done|x", cost: 0)])
        let o = await r.say("Find a flight to Rome and if it is under 100 euros write the price in my letter"); XCTAssertEqual(o.kind, .done, o.text + o.detail)
        XCTAssertEqual(r.performed.filter { $0.kind == "openURL" }.count, 1); XCTAssertEqual(o.costUSD, 0.05, accuracy: 1e-9)
    }
    func testAddresses() {
        XCTAssertTrue(Action.openURL("https://www.Lichess.org/").opensSame(as: .openURL("https://lichess.org")))
        XCTAssertFalse(Action.openURL("https://youtu.be/AbC").opensSame(as: .openURL("https://youtu.be/abc")), "a path tells capitals apart")
    }

    // MARK: Head start
    func testAHeadStartOpensOnceAndTheTaskKnows() async {
        let r = AheadRig([.say("open|Notes\nurl|https://lichess.org\ndone|Both are open"), .say("done|Both are open")], strong: [.say("done|x")])
        r.agent.headStart(.openApp("Notes"), said: "Open Notes and", language: .en)
        r.agent.headStart(.openApp("Notes"), said: "Open Notes and Mail and", language: .en); r.agent.headStart(.openApp("Mail"), said: "Open Notes and Mail and", language: .en)
        let opened = await until { r.performed.count == 4 }; XCTAssertTrue(opened); XCTAssertEqual(r.performed, [.openApp("Notes"), .switchTo("Notes"), .openApp("Mail"), .switchTo("Mail")]); XCTAssertEqual(r.told.all, [.headStart], "told once")
        _ = await r.say("Open Notes and look at a chess site")
        XCTAssertEqual(r.performed.filter { $0 == .openApp("Notes") }.count, 1, "not opened twice"); XCTAssertTrue(r.performed.contains(.openURL("https://lichess.org")))
        XCTAssertTrue(r.quick.real.prompts[0].contains("did openApp"), "it is told what is already done")
    }
    func testAHeadStartIsOnlyEverAPlainOpening() async {
        let r = AheadRig()
        for a in [Action.press(element: 2), .key("return"), .setText(element: 1, "x"), .trash(path: "a"), .openSettings("wifi"), .openURL("https://a.com/?q=x"), .openURL("http://a.com"), .openURL("https://a.com/buy/now"), .openURL("https://me:pw@a.com")] {
            r.agent.forget(); r.agent.headStart(a, said: "x", language: .en)
        }
        r.agent.forget(); r.gate.asks = ["openApp"]; r.agent.headStart(.openApp("Notes"), said: "open Notes and", language: .en)     // the gate would ask
        r.agent.forget(); r.gate.asks = []; r.agent.mayStartEarly = { false }; r.agent.headStart(.openApp("Notes"), said: "open Notes and", language: .en)
        try? await Task.sleep(for: .milliseconds(120)); XCTAssertEqual(r.performed, []); XCTAssertEqual(r.gate.approvals, 0)
    }
    func testAtMostThreeAndNoneAfterOneThatFailed() async {
        let r = AheadRig()
        for n in ["Notes", "Mail", "Safari", "Music"] { r.agent.headStart(.openApp(n), said: "open", language: .en) }
        _ = await until { r.performed.count == 6 }; try? await Task.sleep(for: .milliseconds(60)); XCTAssertEqual(r.performed.filter { $0.kind == "openApp" }, [.openApp("Notes"), .openApp("Mail"), .openApp("Safari")])
        let f = AheadRig(); f.world.failing = ["openApp"]
        f.agent.headStart(.openApp("Notes"), said: "open", language: .en); f.agent.headStart(.openURL("https://lichess.org"), said: "open", language: .en)
        try? await Task.sleep(for: .milliseconds(120)); XCTAssertEqual(f.performed, [.openApp("Notes")])
    }
    func testOnlyAPlainSearchStartsEarly() async {
        XCTAssertTrue(Action.openURL("https://www.google.com/search?q=red+cats").isPlainSearch); XCTAssertTrue(Action.openLink("https://www.youtube.com/results?search_query=caf%C3%A9", app: "Safari").isPlainSearch)
        for u in ["https://www.google.com/search?q=", "https://www.google.com/search?q=a&btnI=1", "https://google.com.evil.io/search?q=a", "https://www.google.com/search?q=https://x.io", "http://www.google.com/search?q=a"] { XCTAssertFalse(Action.openURL(u).isPlainSearch, u) }
    }
    /// A scroll that the finished sentence does not mean goes back by as much, one that it means stays and is not done twice.
    func testAnEarlyScrollIsTakenBackWhenTheSentenceTurns() async {
        for (meant, ends) in [(true, [Action.scroll(element: nil, lines: -10)]), (false, [.scroll(element: nil, lines: -10), .scroll(element: nil, lines: 10)])] {
            let r = AheadRig([.say("done|x")]); let gate = r.gate
            r.agent.headStart(.scroll(element: nil, lines: -10), said: "scroll down and", language: .en); try? await Task.sleep(for: .milliseconds(60)); XCTAssertEqual(r.performed, [], "not without its own review")
            r.agent.quietReviewIn = { a, s, q in await gate.review(a, app: s.app, snapshot: s, request: q) }; r.agent.stillMeant = { _, _ in meant ? [.scroll(element: nil, lines: -10)] : [] }
            r.agent.forget(); r.agent.headStart(.scroll(element: nil, lines: -10), said: "scroll down and", language: .en); _ = await until { r.performed.count == 1 }
            _ = await r.say("Scroll down and tell me the title"); XCTAssertEqual(r.performed, ends)
            XCTAssertEqual(r.quick.real.prompts[0].contains("did scroll"), meant)
        }
    }
    func testNeverMindBringsBackTheAppTheUserWasIn() async {
        let r = AheadRig(); let w = r.world; r.world.onPerform = { a in if case .switchTo(let n) = a { w.lock.withLock { w.front = n } } }
        r.agent.headStart(.openApp("Notes"), said: "Open Notes and", language: .en); _ = await until { r.performed.count == 2 }
        let o = await r.say("Open Notes and, no, never mind"); XCTAssertEqual(o.kind, .done)
        XCTAssertEqual(r.performed.last, .switchTo("Letter")); XCTAssertEqual(r.world.front, "Letter"); XCTAssertEqual(r.quick.real.prompts.count, 0, "nobody is asked anything")
    }
    /// A timer or the memory may have answered the sentence before, so a new one that begins later must not pull the user out of the app it opened.
    func testANewSentenceTakesNothingBackAndAGivenUpOneDoes() async {
        for (gone, ends) in [(false, Action.switchTo("Notes")), (true, .switchTo("Letter"))] {
            let r = AheadRig(); let w = r.world; r.world.onPerform = { a in if case .switchTo(let n) = a { w.lock.withLock { w.front = n } } }
            r.agent.headStart(.openApp("Notes"), said: "Open Notes and", language: .en); _ = await until { r.performed.count == 2 }
            r.agent.forget(takeBack: gone); if gone { _ = await until { r.performed.count == 3 } } else { try? await Task.sleep(for: .milliseconds(150)) }
            XCTAssertEqual(r.performed.last, ends)
        }
    }
    func testAHeadStartOfACancelledHoldIsForgotten() async {
        let r = AheadRig([.say("open|Notes\ndone|Opened")])
        r.agent.headStart(.openApp("Notes"), said: "Open Notes and", language: .en); _ = await until { r.performed.count == 2 }
        r.agent.forget(); _ = await r.say("Please get me the notes app")
        XCTAssertFalse(r.quick.real.prompts[0].contains("did openApp"))
    }

    // MARK: Quick first turns
    func testOnlyTheFirstPlainTurnIsWithoutThought() async {
        let r = AheadRig([.say("press|e2\nlook|"), .say("press|e3\ndone|x"), .say("done|x")])
        _ = await r.say("Press save, then the other one"); XCTAssertEqual(r.quick.thinking.first, false); XCTAssertTrue(r.quick.thinking.dropFirst().allSatisfy { $0 })
        for s in ["Calculate 48 plus 7 and put it in the letter", "What does it say?"] { let q = AheadRig([.say("done|x"), .say("done|x")], strong: [.say("done|x")]); _ = await q.say(s); XCTAssertEqual(q.quick.thinking.first ?? true, true, s) }
    }
    func testAFirstStepBeforeHandingOver() async {
        let r = AheadRig([.say("url|https://mail.google.com\ndefer")], strong: [.say("done|Read it"), .say("done|Read it")])
        let o = await r.say("Sort out my school stuff"); XCTAssertEqual(o.kind, .done, o.text)
        XCTAssertEqual(r.performed, [.openURL("https://mail.google.com")]); XCTAssertTrue(r.strong.prompts[0].contains("did openURL"))
    }
    func testTheLeadMayOpenThePageAndThePlannerStartsFromIt() async {
        let r = AheadRig([.say("url|https://www.google.com/travel/flights\n")], strong: [.hang(""), .say("press|e2\ndone|x"), .say("done|x")])
        let o = await r.say("Find a flight to Rome and if it is under 100 euros write the price in my letter"); XCTAssertEqual(o.kind, .done, o.text + o.detail)
        XCTAssertEqual(r.performed.first, .openURL("https://www.google.com/travel/flights")); XCTAssertEqual(r.performed.count, 2); XCTAssertTrue(r.strong.prompts[1].contains("did openURL"))
    }
    func testDates() {
        let d = ISO8601DateFormatter().date(from: "2026-12-26T12:00:00Z")!
        let s = Prompts.dates("find flights next week", now: d); XCTAssertTrue(s.contains("Saturday 2026-12-26") && s.contains("Fri 2027-01-01") && s.contains("Next week starts on Mon 2026-12-28"), s)
        XCTAssertFalse(Prompts.dates("le train de vendredi", now: d).isEmpty); XCTAssertFalse(Prompts.dates("aujourd’hui", now: d).isEmpty)
        XCTAssertEqual(Prompts.dates("open Notes", now: d), "")
    }
    func testSeveralOpeningsNeedNoModel() async {
        let r = AheadRig(); r.agent.several = { t, _ in t == "Open Notes and YouTube" ? [.openApp("Notes"), .openURL("https://www.youtube.com")] : [] }
        let o = await r.say("Open Notes and YouTube"); XCTAssertEqual(o.kind, .done); XCTAssertEqual(r.performed, [.openApp("Notes"), .openURL("https://www.youtube.com")]); XCTAssertEqual(r.quick.real.prompts.count, 0)
    }
}

extension ProviderTests {
    private func read(_ s: AsyncStream<ModelEvent>) async -> (String, Double, String?) {
        var t = "", c = 0.0, f: String?
        for await e in s { switch e { case .searching: break; case .text(let x): t += x; case .finished(let x, _): c = x; case .failed(let w): f = w } }
        return (t, c, f)
    }
    func testAKeptGuessBecomesTheSessionAndADroppedOneIsGone() async throws {
        let p = try await make(); let real = await say(p, "PID"); _ = await until(5) { p.warmed == 1 }
        let g = p.guess("PID"), ok = await until { p.sent >= 3 }; XCTAssertTrue(ok)
        try await Task.sleep(for: .milliseconds(150))         // it may finish before it is wanted
        let kept = await p.keepGuess(); XCTAssertTrue(kept)
        let a = await read(g); XCTAssertNil(a.2); XCTAssertNotEqual(a.0, real.0); XCTAssertGreaterThan(a.1, 0)
        let next = await say(p, "PID"); XCTAssertEqual(next.0, a.0, "the guess is the session now")

        let before = await say(p, "PID"), h = p.guess("HANG"); try await Task.sleep(for: .milliseconds(200)); await p.dropGuess()
        let lost = await read(h); XCTAssertNotNil(lost.2); XCTAssertFalse(lost.0.contains("done"))
        let gone = await p.keepGuess(); XCTAssertFalse(gone)
        try await Task.sleep(for: .milliseconds(200))
        let after = await say(p, "PID"); XCTAssertEqual(after.0, before.0, "the real session never noticed"); XCTAssertGreaterThan(after.1, 0.0199, "what the guess cost is counted")
        await p.stop()
    }
    /// The second guess of a hold takes the fresh spare as it is. A warm up in front of it would cost money and time.
    func testASecondGuessIsNotHeldUpByAWarmUp() async throws {
        let p = try await make(); _ = await until(5) { p.warmed == 1 }; try await Task.sleep(for: .milliseconds(200))
        _ = p.guess("HANG"); let spare = await until(5) { p.processCount == 3 }; XCTAssertTrue(spare); try await Task.sleep(for: .milliseconds(400))
        let g = p.guess("hello"), a = await read(g); XCTAssertEqual(a.0, "done|ok\n"); XCTAssertEqual(p.warmed, 1)
        await p.stop()
    }
    /// A hold that comes to nothing still cost something, even when no real turn ever follows.
    func testAThrownAwayGuessIsWrittenDownAtOnce() async throws {
        let p = try await make(), w = World(), g = FakeGate(), told = Told()
        _ = await until(5) { p.warmed == 1 }; try await Task.sleep(for: .milliseconds(200)); _ = await p.lateCost()
        let a = GlideAgent(eyes: w, hands: w, gate: g, presenter: Screen(), lane: NoLane(), context: NoFacts(), stop: StopSignal(), fast: p, strong: FakeModel("strong"), routines: RoutineStore(file: URL(fileURLWithPath: "/tmp/gl-\(UUID().uuidString.prefix(8))/r.json")))
        a.onAhead = { told.add($0) }; a.think(ahead: "Press the green button", language: .en)
        let sent = await until(5) { told.all == [.guessSent] }; XCTAssertTrue(sent); try await Task.sleep(for: .milliseconds(200)); a.forget()
        let paid = await until(3) { g.lock.withLock { g.spent } > 0.0099 }; XCTAssertTrue(paid); await p.stop()
    }
    func testAGuessWithoutASpareIsNoHarm() async throws {
        let p = try await make(spare: false), g = await read(p.guess("hello")); XCTAssertNotNil(g.2)
        let a = await say(p, "hello"); XCTAssertEqual(a.0, "done|ok\n"); await p.stop()
    }
}
