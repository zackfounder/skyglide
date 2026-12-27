import XCTest
import GlideKit
@testable import GlideBrain

/// Counts looks, and can make them slow or change the page between them.
private final class Watched: Eyes, @unchecked Sendable {
    let world: World, lock = NSLock(); var looks: [String] = [], ms: UInt64 = 0, pages: [Snapshot] = []
    init(_ w: World) { world = w }
    func frontApp() async -> AppRef? { await world.frontApp() }
    func app(named n: String) async -> AppRef? { await world.app(named: n) }
    func look(at a: AppRef) async throws -> Snapshot {
        let next: Snapshot? = lock.withLock { looks.append(a.name); return pages.isEmpty ? nil : pages.count == 1 ? pages[0] : pages.removeFirst() }
        if ms > 0 { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
        if let next { return next }
        return try await world.look(at: a)
    }
    var count: Int { lock.withLock { looks.count } }
}

/// A browser whose screen depends on how long ago the last step was. Every look takes a little time, as a real one does.
private final class Later: Eyes, @unchecked Sendable {
    let lock = NSLock(), app = AppRef(name: "Browser", bundleID: "test.Browser", pid: 7)
    var acted: Double?, looks = 0
    let at: @Sendable (Double, Int) -> Snapshot      // milliseconds since the last step, minus 1 before any, and how many looks came before
    init(_ f: @escaping @Sendable (Double, Int) -> Snapshot) { at = f }
    func frontApp() async -> AppRef? { app }
    func app(named n: String) async -> AppRef? { n == app.name ? app : nil }
    func look(at a: AppRef) async throws -> Snapshot {
        try? await Task.sleep(nanoseconds: 15_000_000)
        return lock.withLock { looks += 1; return at(acted.map { nowMs() - $0 } ?? -1, looks) }
    }
}
/// Pressing e1 (a button), e2 (a link) and e3 (a field) on a small web page.
private func shop(_ words: [String], title: String = "Shop", address: String = "", state: String = "") -> Snapshot {
    let e = [ScreenElement(id: 1, role: "button", label: "Search", isWeb: true), .init(id: 2, role: "link", label: "Details", isWeb: true), .init(id: 3, role: "field", label: "Name", value: "", isWeb: true)]
        + words.enumerated().map { ScreenElement(id: 10 + $0, role: "text", label: $1, isWeb: true) }
    var s = Snapshot(app: AppRef(name: "Browser", bundleID: "test.Browser", pid: 7), window: title, elements: e, text: "app Browser, window \"\(title)\"\n" + e.map { "e\($0.id) \($0.role) \"\($0.label)\"" }.joined(separator: "\n") + state)
    s.address = address; return s
}

/// The next look waits for what the step does to the screen, and no longer.
final class AnswerTests: XCTestCase {
    /// How long from the step until the model saw the screen, how many turns, and what it saw.
    private func run(_ step: String, then: [FakeModel.Reply] = [.say("done|x"), .say("done|x")], strong: [FakeModel.Reply] = [], _ f: @escaping @Sendable (Double, Int) -> Snapshot) async -> (ms: Double, turns: Int, seen: String, rig: Rig, looks: Int, outcome: AgentOutcome) {
        let r = Rig(fast: [.say(step + "\nlook|")] + then, strong: strong), e = Later(f), start = Moments()
        r.world.onPerform = { _ in start.add(); e.lock.withLock { e.acted = nowMs() } }
        let a = GlideAgent(eyes: e, hands: r.world, gate: r.gate, presenter: r.screen, lane: NoLane(), context: NoFacts(), stop: r.stop, fast: r.fast, strong: r.strong, routines: RoutineStore(file: r.dir.appendingPathComponent("r.json")))
        let o = await a.handle(Request(text: "Press the search button", origin: .typed))
        return ((r.fast.at.dropFirst().first ?? .infinity) - (start.all.first ?? 0), r.fast.prompts.count + r.strong.prompts.count, r.fast.prompts.dropFirst().first ?? "", r, e.looks, o)
    }
    func testAButtonThatAnswersLateIsSeenInTheFirstTurn() async {
        let o = await run("press|e1") { ms, _ in shop(["Offer \(ms > 300 ? "new" : "old")"]) }
        XCTAssertTrue(o.seen.contains("Offer new"), "never the old screen"); XCTAssertGreaterThan(o.ms, 300); XCTAssertLessThan(o.ms, 600); XCTAssertEqual(o.turns, 2); XCTAssertFalse(o.seen.contains("Nothing on this screen has changed"))
        print("late button: \(Int(o.ms)) ms, \(o.turns) turns")
    }
    func testAButtonThatAnswersAtOnceCostsAlmostNothing() async {
        let o = await run("press|e1") { ms, _ in shop([ms >= 0 ? "new" : "old"]) }
        XCTAssertTrue(o.seen.contains("\"new\"")); XCTAssertLessThan(o.ms, 220); print("quick button: \(Int(o.ms)) ms")
    }
    func testAButtonThatDoesNothingIsReportedPlainly() async {
        for step in ["press|e1", "key|return", "menu|File|New"] {
            let o = await run(step) { _, _ in shop(["old"]) }
            XCTAssertTrue(o.seen.contains("Nothing on this screen has changed"), step); XCTAssertGreaterThan(o.ms, 600); XCTAssertLessThan(o.ms, 950)
        }
    }
    func testOrdinaryStepsDoNotWait() async {
        for step in ["set|e3|Lea", "scroll||3"] {
            let o = await run(step) { _, _ in shop(["old"]) }
            XCTAssertLessThan(o.ms, 150, step); XCTAssertFalse(o.seen.contains("Nothing on this screen has changed"), step)
        }
    }
    func testATypedWordIsNotTheAnswerToReturn() async {
        let o = await run("set|e3|Lea\nkey|return") { ms, _ in var s = shop(["\(ms > 250 ? "Lea is here" : "nobody")"]); if ms >= 0 { s = Snapshot(app: s.app, window: s.window, elements: s.elements, text: s.text + "\nfield Lea") }; return s }
        XCTAssertTrue(o.seen.contains("Lea is here")); XCTAssertLessThan(o.ms, 600)
    }
    func testAButtonThatLoadsAPageUsesThePageWait() async {
        let o = await run("press|e1") { ms, _ in ms < 0 ? shop(["old"]) : ms < 500 ? shop(["old"], state: PageState.loadingLine) : shop(["Result 1", "Result 2"]) }
        XCTAssertTrue(o.seen.contains("Result 2")); XCTAssertLessThan(o.ms, 1000); XCTAssertEqual(o.turns, 2)
    }
    func testANewAddressProvesTheNewPageEvenWithTheSameTitle() async {
        func go(_ old: String, _ new: String) async -> Double {
            let o = await run("press|e2") { ms, _ in ms > 200 ? shop(["Second page"], address: new) : shop(["First page"], address: old) }
            XCTAssertTrue(o.seen.contains("Second page")); return o.ms
        }
        let with = await go("a.com/1", "a.com/2"), without = await go("", ""); print("same title: \(Int(with)) ms with an address, \(Int(without)) ms without")
        XCTAssertLessThan(with, 700); XCTAssertGreaterThan(without, 1500, "an empty address means unknown")
    }
    func testAnAddressThatChangesBeforeTheWordsIsNotTakenForTheNewPage() async {
        let o = await run("press|e2") { ms, _ in shop([ms > 350 ? "Second page" : "First page"], address: ms > 50 ? "a.com/2" : "a.com/1") }
        XCTAssertTrue(o.seen.contains("Second page")); XCTAssertLessThan(o.ms, 900)
    }
    func testAFewAdvertsMovingAreCalm() async {
        let o = await run("press|e2") { ms, n in ms < 0 ? shop(["old"], title: "Start") : shop((0..<(100 + n % 3)).map { "Story \($0)" }, title: "News") }
        XCTAssertLessThan(o.ms, 900, "a count that moves by two in a hundred"); XCTAssertTrue(o.seen.contains("Story 99"))
    }
    private func wait(_ f: @escaping @Sendable (Double, Int) -> Snapshot, patience: Double = 2, replies: Int = 1, strong: [FakeModel.Reply] = []) async -> (ms: Double, seen: String, rig: Rig, outcome: AgentOutcome) {
        let r = Rig(fast: Array(repeating: .say("wait|"), count: replies) + [.say("done|x"), .say("done|x")], strong: strong), t0 = nowMs(), e = Later { _, n in f(nowMs() - t0, n) }
        let a = GlideAgent(eyes: e, hands: r.world, gate: r.gate, presenter: r.screen, lane: NoLane(), context: NoFacts(), stop: r.stop, fast: r.fast, strong: r.strong, routines: RoutineStore(file: r.dir.appendingPathComponent("r.json"))); a.patience = patience
        let o = await a.handle(Request(text: "Press the search button", origin: .typed))
        return ((r.fast.at.dropFirst().first ?? .infinity) - t0, r.fast.prompts.dropFirst().first ?? "", r, o)
    }
    func testWaitSeesAScoreThatChangesByOneDigit() async {
        let o = await wait({ ms, _ in shop(["Score: \(ms > 300 ? 4 : 3)"]) }, patience: 10)
        XCTAssertTrue(o.seen.contains("Score: 4")); XCTAssertFalse(o.seen.contains("Nothing on this screen has changed")); XCTAssertLessThan(o.ms, 2300)
    }
    func testWaitIgnoresACounterThatAlwaysRunsAndTheTimeOfDay() async {
        let o = await wait({ ms, n in shop(["Viewers \(n)", "It is 10:\(ms > 200 ? 31 : 30)"]) })
        XCTAssertTrue(o.seen.contains("Nothing on this screen has changed")); XCTAssertGreaterThan(o.ms, 380); XCTAssertLessThan(o.ms, 700, "the first wait is the short one")
    }
    func testThreeQuietWaitsGiveTheStrongModelOneTry() async {
        let r = await wait({ _, _ in shop(["old"]) }, patience: 0.3, replies: 9, strong: [.say("press|e1\ndone|x"), .say("done|Pressed it")])
        XCTAssertEqual(r.outcome.kind, .done, r.outcome.text); XCTAssertEqual(r.rig.fast.prompts.count, 3); XCTAssertTrue(r.rig.strong.prompts[0].contains("waited three times"))
        let q = await wait({ _, _ in shop(["old"]) }, patience: 0.3, replies: 9, strong: Array(repeating: .say("wait|"), count: 9))
        XCTAssertEqual(q.outcome.kind, .needsHelp); XCTAssertEqual(q.rig.strong.prompts.count, 1); XCTAssertEqual(q.outcome.text, "I can’t see how to do this")
    }
}

final class SpeedTests: XCTestCase {
    private func rig(fast f: [FakeModel.Reply], strong s: [FakeModel.Reply] = []) -> (Rig, Watched, GlideAgent) {
        let r = Rig(fast: f, strong: s), w = Watched(r.world)
        let a = GlideAgent(eyes: w, hands: r.world, gate: r.gate, presenter: r.screen, lane: NoLane(), context: NoFacts(), stop: r.stop, fast: r.fast, strong: r.strong, routines: RoutineStore(file: r.dir.appendingPathComponent("r.json")))
        return (r, w, a)
    }
    private func page(_ title: String, _ n: Int, _ state: String = "", text: String = "") -> Snapshot {
        let e = (1...n).map { ScreenElement(id: $0, role: "link", label: "Link \($0)", isWeb: true) }
        var s = Snapshot(app: AppRef(name: "Browser", bundleID: "test.Browser", pid: 7), window: title, elements: e, text: "app Browser, window \"\(title)\"\n" + e.map { "e\($0.id) link \"\($0.label)\"" }.joined(separator: "\n") + state)
        s.page = text; return s
    }

    func testPrepareSavesTheFirstLookAndNeverActsOrAsksAModel() async {
        let (r, w, a) = rig(fast: [.say("append|e1|.\ndone|Saved")]); w.ms = 150
        a.prepare("", language: .en)
        for _ in 0..<50 { a.prepare("Press sa", language: .en) }
        let looked = await until { w.count == 1 }; XCTAssertTrue(looked)
        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(w.count, 1, "calls in quick succession share one look")
        XCTAssertEqual(r.fast.prompts.count + r.strong.prompts.count, 0); XCTAssertEqual(r.world.performed, []); XCTAssertEqual(r.gate.reviewed.count, 0)
        let states = await r.screen.states.count; XCTAssertEqual(states, 0)
        let o = await a.handle(Request(text: "Press save", origin: .voice))
        XCTAssertEqual(o.kind, .done); XCTAssertEqual(w.count, 1); XCTAssertTrue(r.fast.prompts[0].contains("Dear Lea")); XCTAssertEqual(r.gate.reviewed.count, 1)
    }
    func testAnOldOrOtherLookIsNotUsed() async {
        let (r, w, a) = rig(fast: [.say("append|e1|.\ndone|Saved"), .say("append|e1|.\ndone|Saved")])
        a.prepare("Press save", language: .en); _ = await until { w.count == 1 }
        r.world.front = "Page"                                    // the user moved to another app
        _ = await a.handle(Request(text: "Press save", origin: .voice))
        XCTAssertEqual(w.looks, ["Letter", "Page"]); XCTAssertTrue(r.fast.prompts[0].contains("184.50")); XCTAssertFalse(r.fast.prompts[0].contains("Dear Lea"))
        a.prepare("Press save", language: .en); _ = await until { w.count == 3 }
        try? await Task.sleep(nanoseconds: UInt64(GlideAgent.freshFor + 50) * 1_000_000)
        r.world.text["Page"] = "New total"
        _ = await a.handle(Request(text: "Press save", origin: .voice))
        XCTAssertEqual(w.count, 4); XCTAssertTrue(r.fast.prompts[1].contains("New total"))
    }
    func testAChatNeverGetsTheEarlyLookAndABlockedAppIsNeverRead() async {
        let (r, w, a) = rig(fast: [.say("append|e1|.\ndone|Saved")])
        a.prepare("Press save", language: .en); _ = await until { w.count == 1 }
        _ = await a.handle(Request(text: "Press save", origin: .chat(client: "x"))); XCTAssertEqual(w.count, 2, "a chat looks for itself, through its own permission")
        let (q, v, b) = rig(fast: []); q.gate.blocked = ["Letter"]
        b.prepare("Press save", language: .en); try? await Task.sleep(nanoseconds: 80_000_000); XCTAssertEqual(v.count, 0)
        _ = r
    }
    func testAPageIsTakenWhenTheBrowserSaysItIsLoaded() async {
        let (r, w, a) = rig(fast: [.say("url|https://a.b"), .say("done|The tower is 330 metres tall")])
        w.pages = [page("Start", 9), page("Tower", 5, PageState.loadingLine), page("Tower", 5, PageState.loadingLine), page("Tower", 5, PageState.loadingLine), page("Tower", 40, text: "The tower is 330 metres tall")]
        r.world.front = "Browser"; let t = nowMs()
        let o = await a.handle(Request(text: "How tall is the tower?", origin: .voice))
        XCTAssertEqual(o.text, "The tower is 330 metres tall"); XCTAssertLessThan(nowMs() - t, 1200)
        XCTAssertTrue(r.fast.prompts[1].contains("Link 40"), "never the half loaded page"); XCTAssertFalse(r.fast.prompts[1].contains("still loading"))
        XCTAssertEqual(r.fast.prompts.count, 2, "read off the page, so no check turn")
    }
    func testAnAnswerThatIsNotOnThePageIsStillChecked() async {
        let (r, w, a) = rig(fast: [.say("url|https://a.b"), .say("done|The tower is 324 metres tall"), .say("done|The tower is 330 metres tall")], strong: [])
        w.pages = [page("Start", 9), page("Tower", 40, text: "The tower is 330 metres tall")]; r.world.front = "Browser"
        let o = await a.handle(Request(text: "How tall is the tower?", origin: .voice))
        XCTAssertEqual(r.fast.prompts.count, 3); XCTAssertEqual(o.text, "The tower is 330 metres tall")
    }
    func testGrounding() {
        let s = page("Hacker News", 5, text: "Freenet 1.0 (freenet.org) 568 points 181 comments")
        func ok(_ a: String, _ s: Snapshot) -> Bool { Grounded.holds(a, on: s, request: "What is the top story on Hacker News?") }
        XCTAssertTrue(ok("The top story is \"Freenet 1.0\" with 568 points.", s))
        for bad in ["The top story is \"Freenet 1.0\" with 569 points.", "It is by Tim Cook.", "I could not find it.", "", "The top story is on Hacker News."] { XCTAssertFalse(ok(bad, s), bad) }
        XCTAssertFalse(ok("The top story has 568 points.", page("Hacker News", 5, PageState.loadingLine, text: "568 points")), "not while the page is loading")
        for q in ["What is the weather in Lille?", "How tall is it?", "Quelle est la météo ?"] { XCTAssertTrue(FollowUp.asksForFact(q), q) }
        for q in ["Open the page?", "What is it and add it to my notes", "How do I cancel?", "Can you send it?"] { XCTAssertFalse(FollowUp.asksForFact(q), q) }
    }
}
