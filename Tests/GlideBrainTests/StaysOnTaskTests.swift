import XCTest
@_spi(GlideSafety) import GlideKit
@testable import GlideBrain

/// Tasks that lost their thread, stopped for no reason or never stopped. Every model, window and gate here is made up.
final class StaysOnTaskTests: XCTestCase {
    private func did(_ r: Rig) -> [Action] { r.world.lock.withLock { r.world.performed } }
    private func times(_ n: Int, _ s: String) -> [FakeModel.Reply] { Array(repeating: .say(s), count: n) }
    private func agent(_ r: Rig, eyes: Eyes? = nil, fast: ModelProvider? = nil, strong: ModelProvider? = nil, facts: ContextSource = NoFacts()) -> GlideAgent {
        GlideAgent(eyes: eyes ?? r.world, hands: r.world, gate: r.gate, presenter: r.screen, lane: NoLane(), context: facts, stop: r.stop, fast: fast ?? r.fast, strong: strong ?? r.strong, routines: RoutineStore(file: r.dir.appendingPathComponent("r.json")))
    }

    // MARK: Words
    func testGoOnGoogleIsNotGoOn() {
        for s in ["Go on Google and search shoes", "Go on YouTube and play the last MrBeast video", "Go on lichess and play", "Vas-y sur Google", "Recommence une partie", "Continue watching Dark on Netflix", "Retry the payment on Amazon", "Go on and open Safari", "Continue ma série sur Netflix"] {
            XCTAssertFalse(FollowUp.isContinue(s) || FollowUp.continuesWith(s), s)
        }
        for s in ["Try again", "Try again ", "Continue", "Please continue", "Go on", "Go on.", "OK, go on please", "Keep going", "Retry", "Do it again", "Réessaie", "Réessayez", "Vas-y", "Vas-y, continue", "Continuez s'il vous plaît", "Continue playing", "Keep playing", "Continue the game", "Continue la partie", "I will do that step, then continue", "Je fais cette étape, puis continue", "Continue where you left off", "Go on with it"] { XCTAssertTrue(FollowUp.isContinue(s), s) }
        for s in ["Try again with Safari", "Continue until the end", "Go on but not that one", "Continue and save it", "Continue mais sans envoyer"] { XCTAssertTrue(FollowUp.continuesWith(s), s); XCTAssertFalse(FollowUp.isContinue(s), s) }
    }
    func testGoOnGoogleStartsSomethingNew() async {
        let r = Rig(fast: [.say("append|e1| one\ndone|Added"), .say("append|e1| x\ndone|x")])
        _ = await r.ask("Add one to the letter"); _ = await r.ask("Go on Google and search for shoes")
        XCTAssertFalse(r.fast.prompts[1].contains("Finish the earlier request")); XCTAssertEqual(r.gate.reviewed.last!.1.before, [])
    }
    func testWhatIsAddedToTryAgainCounts() async {
        let r = Rig(fast: [.say("append|e1| one\ndone|Added"), .say("append|e1| x\ndone|x")])
        _ = await r.ask("Add one to the letter"); _ = await r.ask("Try again with two")
        XCTAssertTrue(r.fast.prompts[1].contains("Finish the earlier request")); XCTAssertEqual(r.gate.reviewed.last!.1.before, ["Add one to the letter"]); XCTAssertEqual(r.gate.reviewed.last!.1.text, "Try again with two")
    }
    func testAPoliteOrderIsNoQuestion() async {
        for s in ["Can you add lunch with Sam to my calendar tomorrow?", "Could you please send it?", "Tu peux ajouter un déjeuner ?", "Est-ce que tu peux l'ajouter ?", "Pouvez-vous me réserver une table ?", "Peux-tu fermer la fenêtre ?"] { XCTAssertFalse(FollowUp.isQuestion(s), s); XCTAssertTrue(GlideAgent.unfinished("The event was not created", asked: s), s) }
        for s in ["Can you tell me the time?", "Could you find a flight to Rome?", "Is it open?", "Peux-tu me dire l'heure ?", "Tu peux m'expliquer ça ?", "Pouvez-vous lire la page ?", "Can we ship there?", "Can you explain it?"] { XCTAssertTrue(FollowUp.isQuestion(s), s) }
        let r = Rig(fast: [.say("append|e1|x\ndone|The event was not created")], strong: times(3, "cannot|The event was not created"))
        let o = await r.ask("Can you add lunch with Sam to my calendar tomorrow?"); XCTAssertEqual(o.kind, .needsHelp, o.text)
    }
    func testWhatIsWorthALongWait() {
        for s in ["Wait until the export is finished, then close the window", "When the download is done, open it", "Attends que l'export soit fini puis ferme", "Attendez jusqu'à la fin", "Dès que le téléchargement est terminé, ouvre-le", "Wait for the build to pass and tell me"] { XCTAssertTrue(Complexity.waitsForTheEnd(s), s) }
        for s in ["Press save", "Export the video", "When you are done, close Safari", "Press next every 5 seconds until it is finished", "Write \"wait until it is finished\" to Bob", "Refresh the page until it is ready", "Wait 2 seconds, then press save"] { XCTAssertFalse(Complexity.waitsForTheEnd(s), s) }
        for s in ["Exporting 44%", "3 of 12", "12 / 40 files", "2 min left", "Encore 3 min restantes"] { XCTAssertTrue(Lines.isProgress(s), s) }
        for s in ["Viewers 12", "Score: 4", "10:31"] { XCTAssertFalse(Lines.isProgress(s), s) }
    }

    // MARK: Games and circles
    /// 2048: the same keys again and again, and only the numbers on the board change.
    func testAGameWhoseNumbersChangeGoesOn() async {
        let r = Rig(fast: times(12, "key|down\nkey|left\nlook|") + times(2, "done|Score 48"), strong: times(2, "done|Score 48")), w = r.world, n = Moments()
        w.onPerform = { _ in n.add(); w.lock.withLock { w.screenExtra = "\ntext \"Score \(n.all.count * 4)\"" } }
        let o = await r.ask("Play 2048"); XCTAssertEqual(o.kind, .done, o.text + o.detail); XCTAssertEqual(did(r).count, 24)
        XCTAssertFalse(r.fast.prompts.contains { $0.contains("changed nothing") }, "the board did move")
    }
    func testAQuantityIsRaisedOnePressAtATime() async {
        let r = Rig(fast: times(8, "press|e2\nlook|") + times(2, "done|8"), strong: times(2, "done|8")), w = r.world, n = Moments()
        w.onPerform = { _ in n.add(); w.lock.withLock { w.screenExtra = "\ntext \"Quantity \(n.all.count)\"" } }
        let o = await r.ask("Set the quantity to eight"); XCTAssertEqual(o.kind, .done, o.text); XCTAssertEqual(did(r).count, 8)
    }
    func testAClockDoesNotHideACircleForEver() async {
        let r = Rig(fast: times(80, "press|e2\nlook|")), w = r.world, n = Moments()
        w.onPerform = { _ in n.add(); w.lock.withLock { w.screenExtra = "\ntext \"Visitors \(n.all.count)\"" } }
        let o = await r.ask("Press save"); XCTAssertEqual(o.kind, .needsHelp); XCTAssertEqual(did(r).count, 27, "the first screen had no counter yet")
    }

    // MARK: Waits
    func testWaitingForSecondsEndsLikeAnyOtherWait() async {
        let r = Rig(fast: times(40, "wait|0.05"), strong: times(40, "wait|0.05")); r.agent.patience = 0.2
        let o = await r.ask("Press the greyed out button"); XCTAssertEqual(o.kind, .needsHelp); XCTAssertLessThan(r.fast.prompts.count + r.strong.prompts.count, 7); XCTAssertEqual(o.text, "I can’t see how to do this")
    }
    func testLookingAtTwoAppsInTurnEnds() async {
        let r = Rig(fast: (0..<60).map { .say($0 % 2 == 0 ? "look|Page" : "look|Letter") }, strong: (0..<60).map { .say($0 % 2 == 0 ? "look|Page" : "look|Letter") }); r.agent.patience = 0.1
        let o = await r.ask("Compare the letter with the page"); XCTAssertEqual(o.kind, .needsHelp); XCTAssertLessThan(r.fast.prompts.count + r.strong.prompts.count, 30)
    }
    /// The export counts up, then says that it is over. No model is asked meanwhile.
    func testWaitUntilItIsFinishedWatchesWithoutAModel() async {
        let r = Rig(fast: [.say("wait|"), .say("press|e2\ndone|Closed"), .say("done|Closed")], strong: times(2, "done|Closed")), w = r.world, t0 = nowMs(); r.agent.patience = 0.1; r.agent.longest = 20
        w.onLook = { let ms = nowMs() - t0; w.lock.withLock { w.screenExtra = ms < 2500 ? "\ntext \"Exporting \(Int(ms / 50))%\"" : "\ntext \"Export finished\"" } }
        let o = await r.ask("Wait until the export is finished, then press save"); XCTAssertEqual(o.kind, .done, o.text + o.detail); XCTAssertEqual(did(r), [.press(element: 2)])
        XCTAssertTrue(r.fast.prompts[1].contains("Export finished"))
    }
    func testAnAskedWaitStillEndsAndTakesNewWords() async {
        let r = Rig(fast: times(5, "wait|")); r.agent.longest = 0.4
        let o = await r.ask("Wait until the export is finished, then press save"); XCTAssertEqual(o.kind, .needsHelp); XCTAssertEqual(r.fast.prompts.count, 1)
        let q = Rig(fast: [.say("wait|"), .say("press|e2\ndone|Saved"), .say("done|Saved")], strong: times(2, "done|Saved")); q.agent.longest = 60
        let t = Task { await q.ask("Wait until the export is finished, then press save") }; _ = await until { q.fast.prompts.count == 1 }; try? await Task.sleep(for: .milliseconds(200))
        let at = nowMs(); _ = await q.ask("And also press send"); _ = await until { q.fast.prompts.count > 1 }; XCTAssertLessThan(nowMs() - at, 2500); q.stop.stop(); _ = await t.value
    }
    func testAPercentageIsProgressAndNotAQuietWait() async {
        let r = Rig(fast: times(6, "wait|") + times(2, "done|Exported"), strong: times(3, "ask|not needed")), w = r.world, n = Moments(); r.agent.patience = 0.3
        w.onLook = { n.add(); w.lock.withLock { w.screenExtra = "\ntext \"Exporting \(n.all.count)%\"" } }
        let o = await r.ask("Export the video"); XCTAssertEqual(o.kind, .done, o.text); XCTAssertEqual(r.strong.prompts.count, 0)
    }

    // MARK: Memory
    func testAnOpenQuestionIsAnsweredLate() async {
        let r = Rig(fast: [.say("ask|Which one?"), .say("append|e1| blue\ndone|x")], strong: [.say("ask|Which one?")]); r.agent.remembers = 0
        _ = await r.ask("Add the colour to the letter"); _ = await r.ask("The blue one")
        XCTAssertTrue(r.fast.prompts[1].contains("Add the colour to the letter") && r.fast.prompts[1].contains("Which one?")); XCTAssertEqual(r.gate.reviewed.last!.1.before, ["Add the colour to the letter"])
    }
    func testTryAgainWorksLateButAFinishedTaskIsForgotten() async {
        let r = Rig(fast: [.fail("x"), .fail("x"), .say("append|e1| one\ndone|x"), .say("append|e1| two\ndone|x")]); r.agent.remembers = 0
        let o = await r.ask("Add one to the letter"); XCTAssertEqual(o.kind, .needsHelp); _ = await r.ask("Try again"); XCTAssertTrue(r.fast.prompts[2].contains("Add one to the letter"))
        _ = await r.ask("No, the other one"); XCTAssertFalse(r.fast.prompts[3].contains("Add one to the letter"))
    }
    /// The card is still there, but these words are a request of their own: the old yes to sending does not cover them.
    func testALateNewRequestGetsNoOldPermission() async {
        let r = Rig(fast: [.say("ask|To whom?"), .say("press|e2\ndone|x")], strong: [.say("ask|To whom?")]); r.agent.remembers = 0
        _ = await r.ask("Send the letter"); _ = await r.ask("Open the page and press save"); XCTAssertEqual(r.gate.reviewed.last!.1.before, [])
    }
    func testTheFirstRequestSurvivesManyAnswers() async {
        let r = Rig(fast: times(6, "ask|What else?") + [.say("append|e1|x\ndone|x")], strong: times(6, "ask|What else?"))
        for s in ["Write a letter to Sam about Friday", "Don't send it", "Shorter", "With a PS", "More formal", "In French"] { _ = await r.ask(s) }
        _ = await r.ask("Try again"); let q = r.gate.reviewed.last!.1
        XCTAssertTrue(r.fast.prompts.last!.contains("Sam about Friday")); XCTAssertEqual(q.before.first, "Write a letter to Sam about Friday"); XCTAssertTrue(q.before.contains("Don't send it"), "a no in between is never lost")
    }
    func testAModelThatTakesOverKnowsTheFactsAndTheTaskBefore() async {
        struct Facts: ContextSource { func facts(for r: String, limit: Int) async -> String { "Accountant: Lea Martin" } }
        let r = Rig(fast: [.say("append|e1| one\ndone|The flight costs 43 euros"), .say("append|e1| two\ndefer")], strong: [.say("append|e1| three\nlook|"), .say("done|x"), .say("done|x")]), a = agent(r, facts: Facts())
        _ = await a.handle(Request(text: "Add the flight to the letter", origin: .typed)); _ = await a.handle(Request(text: "Put that in a note to my accountant", origin: .typed))
        XCTAssertTrue(r.strong.prompts[0].contains("Lea Martin") && r.strong.prompts[0].contains("43 euros"), r.strong.prompts[0]); XCTAssertFalse(r.strong.prompts[1].contains("<facts>"), "told once")
    }

    // MARK: Undo, turns and the start
    func testUndoDuringATaskTakesBackItsOwnStepsOnly() async {
        let r = Rig(fast: [.say("append|e1|1\nappend|e1|2\nappend|e1|3\ndone|x"), .say("done|x"), .hang("append|e1|4\n")])
        _ = await r.ask("Add three things"); let t = Task { await r.ask("Add four") }; _ = await until { self.did(r).count == 4 }
        await r.agent.undo(); _ = await t.value; XCTAssertEqual(r.world.undone, 1, "the three steps of the finished task stay")
        await r.agent.undo(); XCTAssertEqual(r.world.undone, 2, "a second undo is one step, not a stale count")
    }
    func testUndoDuringATaskThatDidNothingTakesBackTheOneBefore() async {
        let r = Rig(fast: [.say("append|e1|1\nappend|e1|2\ndone|x"), .say("done|x"), .hang("")])
        _ = await r.ask("Add two things"); let t = Task { await r.ask("Find a train") }; _ = await until { r.fast.prompts.count >= 2 }; try? await Task.sleep(for: .milliseconds(100))
        await r.agent.undo(); _ = await t.value; XCTAssertEqual(r.world.undone, 2)
    }
    /// The old task wakes up late, in the middle of the first turn of the new one.
    func testAnOldTaskNeverEndsTheTurnOfTheNewOne() async {
        let r = Rig(fast: [.say("press|e2\npress|e3\ndone|x"), .slow(["append|e1| two\n", "done|Added two"], ms: 700)]), first = Flag(false)
        r.world.onPerform = { _ in if first.set(true) { Thread.sleep(forTimeInterval: 1.5) } }      // an app that hangs while the step is under way
        let t = Task { await r.ask("Press save") }; _ = await until { first.isOn }
        let o = await r.ask("Find a train from Paris to Lyon"); _ = await t.value
        XCTAssertEqual(o.text, "Added two"); XCTAssertEqual(r.fast.prompts.count, 2, "the turn of the new task is not cut")
    }
    func testAMissingStrongModelDoesNotStopTheStart() async throws {
        final class Down: ModelProvider, @unchecked Sendable {
            let name = "down"; func start(instructions: String) async throws { throw GlideError.unsupported("overloaded") }
            func turn(_ t: String) -> AsyncStream<ModelEvent> { AsyncStream { $0.yield(.failed("overloaded")); $0.finish() } }
            func interrupt() async {}; func stop() async {}
        }
        let r = Rig(); try await agent(r, strong: Down()).start()
        do { try await agent(r, fast: Down()).start(); XCTFail("without the quick model nothing works") } catch {}
    }
}
