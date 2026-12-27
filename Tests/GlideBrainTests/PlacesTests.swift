import XCTest
@_spi(GlideSafety) import GlideKit
@testable import GlideBrain

/// The small world, with a window that can be shown.
private final class Seeing: SeeingEyes, @unchecked Sendable {
    let world: World; var pictures = 0, aims: [(Pointing.Kind, [Aim], String, Int?)] = [], refuses: String?, unnamed = 0, isDrawing = false, forgot = 0
    init(_ w: World) { world = w }
    func frontApp() async -> AppRef? { await world.frontApp() }
    func app(named n: String) async -> AppRef? { await world.app(named: n) }
    func look(at a: AppRef) async throws -> Snapshot { var s = try await world.look(at: a); s.unnamed = unnamed; s.isDrawing = isDrawing; return s }
    func see(_ a: AppRef) async throws -> Sight { if let refuses { throw GlideError.unsupported(refuses) }; pictures += 1; return Sight(id: pictures, jpeg: Data([1]), width: 1100, height: 700, app: a) }
    func aim(_ k: Pointing.Kind, _ p: [Aim], what: String, sight: Int?, in s: Snapshot) async throws -> Pointing { aims.append((k, p, what, sight)); return Pointing(id: aims.count, k, p.map { _ in .init(at: CGPoint(x: 1, y: 1)) }, what: what) }
    func forget() { forgot += 1 }
}
/// Remembers which prompts came with a picture.
private final class Sharp: ModelProvider, @unchecked Sendable {
    let inner: FakeModel; var with: [Bool] = []
    init(_ r: [FakeModel.Reply]) { inner = FakeModel("sharp", r) }
    var name: String { "sharp" }
    func start(instructions: String) async throws {}
    func turn(_ t: String) -> AsyncStream<ModelEvent> { inner.turn(t) }
    func turn(_ t: String, picture: Sight?) -> AsyncStream<ModelEvent> { with.append(picture != nil); return inner.turn(t) }
    func interrupt() async { await inner.interrupt() }
    func stop() async {}
    var wiped = 0; func forgetPictures() async { wiped += 1 }
}
private struct SeeRig {
    let world = World(), gate = FakeGate(), screen = Screen(), stop = StopSignal(), eyes: Seeing, fast: FakeModel, sharp: Sharp, agent: GlideAgent
    init(fast f: [FakeModel.Reply] = [], sharp s: [FakeModel.Reply] = [], strong: [FakeModel.Reply] = []) {
        eyes = Seeing(world); fast = FakeModel("fast", f); sharp = Sharp(s)
        agent = GlideAgent(eyes: eyes, hands: world, gate: gate, presenter: screen, lane: NoLane(), context: NoFacts(), stop: stop, fast: fast, strong: FakeModel("strong", strong), routines: RoutineStore(file: URL(fileURLWithPath: "/tmp/gl-\(UUID().uuidString.prefix(8))/r.json")), seer: sharp)
    }
    func ask(_ t: String) async -> AgentOutcome { await agent.handle(Request(text: t, origin: .typed)) }
}

final class PlacesTests: XCTestCase {
    func testOnlyTheLastNameOfAPathIsPressed() {
        for (n, r, yes) in [("Jinny", "Select Jinny>Lynett", true), ("Lynett", "Select Jinny>Lynett", false), ("File", "choose \"File\" > \"Export\" > PDF", true), ("Export", "choose \"File\" > \"Export\" > PDF", true), ("PDF", "choose File > Export > PDF", false), ("Save", "Press Save", false), ("le", "File > Export", false)] { XCTAssertEqual(Named.opensLevel(n, in: r), yes, n + " in " + r) }
    }
    /// A menu that was opened on the way is no end, whatever the quick model says.
    func testAnOpenedMenuIsNotTheEndOfAPath() async {
        let r = SeeRig(fast: [.say("hover|e2\ndone|Selected Save"), .say("press|e3\ndone|Selected Send"), .say("done|Selected Send")]); r.world.answers = true
        let o = await r.ask("Select Save>Send"); XCTAssertEqual(o.kind, .done, o.text); XCTAssertEqual(r.world.performed.map(\.kind), ["point", "press"])
        let h = SeeRig(fast: [.say("hover|e2\ndone|There"), .say("done|There")]); h.world.answers = true
        _ = await h.ask("Hover over Save"); XCTAssertEqual(h.world.performed.count, 1)
    }
    func testLines() {
        XCTAssertEqual(Step.parse("see|"), .see); XCTAssertEqual(Step.parse("copy|e3|e5"), .copy(3, 5)); XCTAssertEqual(Step.parse("select|e4"), .point(.tap3, [.element(4)], "")); XCTAssertEqual(Step.parse("tap|120,45|blue circle"), .point(.tap, [.pixel(CGPoint(x: 120, y: 45))], "blue circle")); XCTAssertEqual(Step.parse("tap2| 12 , 4 |x"), .point(.tap2, [.pixel(CGPoint(x: 12, y: 4))], "x"))
        XCTAssertEqual(Step.parse("drag|1,2|3,4|5,6|the line"), .point(.drag, [.pixel(CGPoint(x: 1, y: 2)), .pixel(CGPoint(x: 3, y: 4)), .pixel(CGPoint(x: 5, y: 6))], "the line"))
        XCTAssertEqual(Step.parse("drag|e4|e7"), .point(.drag, [.element(4), .element(7)], "")); XCTAssertEqual(Step.parse("drag|e4|30,40|handle"), .point(.drag, [.element(4), .pixel(CGPoint(x: 30, y: 40))], "handle"))
        XCTAssertEqual(Step.parse("hover|e4"), .point(.hover, [.element(4)], "")); XCTAssertEqual(Step.parse("tap|e4|x"), .act(.press(element: 4)))
        for l in ["tap|", "tap|here", "tap|-4,5|x", "tap|1,2,3|x", "tap|nan,4|x", "tap|99999,1|x", "drag|1,2|x", "drag|e4", "hover|"] { guard case .invalid? = Step.parse(l) else { XCTFail(l); continue } }
    }
    func testTheModelAsksForAPicture() async {
        let r = SeeRig(fast: [.say("see|\n")], sharp: [.say("tap|300,200|blue circle\ndone|Clicked the circle"), .say("done|Clicked the circle")])
        let o = await r.ask("Click the round thing"); XCTAssertEqual(o.kind, .done)
        XCTAssertEqual(r.eyes.aims.count, 1); XCTAssertEqual(r.eyes.aims[0].3, 1); XCTAssertEqual(r.world.performed.map(\.kind), ["point"]); XCTAssertEqual(r.sharp.with, [true])
        XCTAssert(r.sharp.inner.prompts[0].contains("1100 x 700") && r.sharp.inner.prompts[0].contains("tap|X,Y|WHAT")); XCTAssertFalse(r.fast.prompts[0].contains("tap|X,Y")); XCTAssertGreaterThan(r.eyes.forgot, 0); XCTAssertEqual(r.sharp.wiped, 1)
        let said = await r.screen.states.contains { if case .thinking(let t) = $0 { return t.contains("picture of the window") }; return false }; XCTAssert(said)
    }
    /// Where the window did not react, the result is checked, and on a picture as well.
    func testATapWithoutAnEffectIsChecked() async {
        let r = SeeRig(fast: [.say("see|")], sharp: [.say("tap|3,4|dot\ndone|ok"), .say("done|ok")]); r.world.says = "Clicked the dot, no change seen yet"
        _ = await r.ask("Click the round thing"); XCTAssertEqual(r.sharp.with, [true, true])
    }
    func testComesByItselfOnlyWhereWordsCannotServe() async {
        func count(_ ask: String, unnamed: Int = 0, drawing: Bool = false) async -> Int { let r = SeeRig(fast: [.say("done|ok")], sharp: [.say("done|ok"), .say("done|ok")]); r.eyes.unnamed = unnamed; r.eyes.isDrawing = drawing; _ = await r.ask(ask); return min(1, r.eyes.pictures) }
        let a = await count("Click the blue circle", unnamed: 3), b = await count("Click the blue circle"), c = await count("What is the total?", unnamed: 3), d = await count("What is the total?", drawing: true), e = await count("Glisse le curseur sur 7", unnamed: 1)
        XCTAssertEqual([a, b, c, d, e], [1, 0, 0, 1, 1])
        let f = await count("Find me a red dress and sort by price", unnamed: 9), g = await count("Pick the red one", drawing: true); XCTAssertEqual([f, g], [0, 1], "an ordinary page with pictures on it is read, not shown")
    }
    func testARefusalIsToldOnceAndNotTriedAgain() async {
        let r = SeeRig(fast: [.say("see|"), .say("press|e2\ndone|Saved"), .say("done|Saved")]); r.eyes.refuses = "No picture can be taken of this window: it asks for a password"
        let o = await r.ask("Save it"); XCTAssertEqual(o.kind, .done); XCTAssertEqual(r.eyes.pictures, 0); XCTAssert(r.sharp.with.isEmpty); XCTAssert(r.fast.prompts[1].contains("asks for a password") && r.fast.prompts[1].contains("Do not write see|"))
    }
    func testPlacesNeedAPictureAndIDsDoNot() async {
        let r = SeeRig(fast: [.say("tap|3,4|dot"), .say("drag|e2|e3\ndone|Moved"), .say("done|Moved")]); _ = await r.ask("Put Save after Send")
        XCTAssertEqual(r.eyes.aims.count, 1); XCTAssertEqual(r.eyes.aims[0].1, [.element(2), .element(3)]); XCTAssertEqual(r.eyes.aims[0].2, "Save > Send"); XCTAssertNil(r.eyes.aims[0].3); XCTAssertEqual(r.world.performed.count, 1); XCTAssert(r.fast.prompts[1].contains("needs a picture"))
    }
    func testAChangedPlaceIsLookedAtAgainAndIsNoMiss() async {
        let r = SeeRig(fast: [.say("see|")], sharp: [.say("tap|3,4|dot"), .say("tap|5,6|dot\ndone|ok"), .say("done|ok")]); r.world.gone = 1
        let o = await r.ask("Click the round thing"); XCTAssertEqual(o.kind, .done); XCTAssertEqual(r.world.performed.count, 1); XCTAssertEqual(r.sharp.with.prefix(2), [true, true])
    }
    func testNotKeptAsARoutineAndStopReachesTheModel() async {
        let r = SeeRig(fast: [.say("see|")], sharp: [.say("tap|3,4|dot\ndone|ok"), .say("done|ok")]); _ = await r.ask("Click the round thing")
        let o = await r.ask("save this as dots"); XCTAssertEqual(o.kind, .needsHelp); XCTAssert(o.text.contains("cannot be saved"), o.text)
        let h = SeeRig(fast: [.say("see|")], sharp: [.hang("tap|3,")]), t = Task { await h.ask("Click the round thing") }
        _ = await until { !h.sharp.inner.prompts.isEmpty }; h.stop.stop(); let e = await t.value; XCTAssertEqual(e.kind, .stopped); XCTAssert(h.world.performed.isEmpty); let cut = await until { h.sharp.inner.interrupts > 0 }; XCTAssert(cut)
    }
    func testThePictureGoesDownThePipeAsTheDocsSay() throws {
        XCTAssertEqual(ClaudeSession.content("hi", nil) as? String, "hi")
        let c = try XCTUnwrap(ClaudeSession.content("hi", Sight(id: 1, jpeg: Data([0xFF, 0xD8]), width: 1, height: 1, app: AppRef(name: "", bundleID: "", pid: 0))) as? [[String: Any]])
        XCTAssertEqual(c.map { $0["type"] as? String }, ["image", "text"]); XCTAssertEqual(c[0]["source"] as? [String: String], ["type": "base64", "media_type": "image/jpeg", "data": "/9g="])
    }
}
