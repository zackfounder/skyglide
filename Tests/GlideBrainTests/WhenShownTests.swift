import XCTest
import GlideKit
@testable import GlideBrain

/// "Click Continue when it appears", from the user or from the model: pressed at once, reviewed like every press, and never the wrong one.
final class WhenShownTests: XCTestCase {
    private func button(_ id: Int, _ l: String, _ role: String = "button") -> ScreenElement { ScreenElement(id: id, role: role, label: l, frame: CGRect(x: 9, y: 9, width: 50, height: 20)) }
    private func later(_ ms: UInt64, _ f: @escaping @Sendable () -> Void) { Task { try? await Task.sleep(nanoseconds: ms * 1_000_000); f() } }

    func testTheUsersWords() {
        for (s, n) in ["Click Continue when it appears": "Continue", "press the Install button as soon as it's ready": "Install", "Please click on \"Skip ad\" once it shows up.": "Skip ad", "when Continue appears, click it": "Continue", "Click Join the moment it is enabled": "Join",
                       "Clique sur Continuer dès qu'il apparaît": "Continuer", "Clique sur le bouton Accepter quand il est prêt": "Accepter", "dès que Télécharger s’affiche, clique dessus": "Télécharger", "Appuie sur Passer l'annonce dès qu'elle apparaît": "Passer l'annonce"] { XCTAssertEqual(WhenShown.name(in: s), n, s) }
        for s in ["Click Continue", "click it when it appears", "click Next and then Pay when it appears", "click the first one when it appears", "tell me when Continue appears", "when it rains, click it", "click Continue when Lea writes", "Click Continue when it appears and then send the mail", "clique dessus quand il apparaît"] { XCTAssertNil(WhenShown.name(in: s), s) }
    }
    func testOneExactControlThatIsOn() {
        func s(_ e: [ScreenElement], _ t: String = "") -> Snapshot { Snapshot(app: AppRef(name: "A", bundleID: "a", pid: 1), window: "w", elements: e, text: t) }
        XCTAssertEqual(WhenShown.find("continue", in: s([button(1, "Continue")])), .one(1)); XCTAssertEqual(WhenShown.find("Continue", in: s([button(1, "Continue without paying")])), .none)
        XCTAssertEqual(WhenShown.find("Continue", in: s([button(1, "Continue", "text"), button(2, "Continue", "field")])), .none, "words and fields are no buttons")
        XCTAssertEqual(WhenShown.find("Continue", in: s([button(1, "Continue"), button(2, "Continue", "link")])), .several)
        XCTAssertEqual(WhenShown.find("Continue", in: s([button(1, "Continue")], "app A\ne1 button \"Continue\" disabled")), .none); XCTAssertEqual(WhenShown.find("disabled", in: s([button(1, "disabled")], "e1 button \"disabled\"")), .one(1))
        XCTAssertEqual(WhenShown.find("Continue", in: s([button(1, "Continue", ScreenElement.pictureRole)])), .one(1)); XCTAssertEqual(WhenShown.find("", in: s([button(1, "")])), .none)
    }
    func testTheButtonInARowOfTheSameName() {
        func s(_ b: CGRect, _ role: String = "button") -> Snapshot { Snapshot(app: AppRef(name: "A", bundleID: "a", pid: 1), window: "w", elements: [ScreenElement(id: 7, role: "row", label: "Continue", frame: CGRect(x: 0, y: 0, width: 300, height: 20)), ScreenElement(id: 8, role: role, label: "Continue", frame: b)], text: "") }
        XCTAssertEqual(WhenShown.find("Continue", in: s(CGRect(x: 10, y: 2, width: 80, height: 16))), .one(8)); XCTAssertEqual(WhenShown.find("Continue", in: s(CGRect(x: 10, y: 90, width: 80, height: 16))), .several, "a button elsewhere"); XCTAssertEqual(WhenShown.find("Continue", in: s(CGRect(x: 10, y: 2, width: 80, height: 16), "text")), .one(7))
    }
    func testTheStep() { XCTAssertEqual(Step.parse("when|Continue"), .when("Continue")); XCTAssertEqual(Step.parse("when|"), .invalid("when|")); XCTAssertTrue(Prompts.fast.contains("when|NAME")) }

    func testPressedInTheSameReplyAndReviewed() async {
        let r = Rig(fast: [.say("press|e2\nwhen|Join\ndone|Joined"), .say("done|Joined")]), w = r.world, b = button(50, "Join")
        w.onPerform = { a in if a == .press(element: 2) { Task { try? await Task.sleep(nanoseconds: 200_000_000); w.lock.withLock { w.added = [b] } } } }
        r.gate.onReview = { a in if a == .press(element: 50) { XCTAssertTrue(w.lock.withLock { !w.added.isEmpty }) } }
        let o = await r.ask("Save, then join"); XCTAssertEqual(o.kind, .done, o.text + o.detail)
        XCTAssertEqual(w.performed, [.press(element: 2), .press(element: 50)]); XCTAssertEqual(r.gate.reviewed.map(\.0), w.performed, "each one goes through the gate")
        XCTAssertEqual(r.fast.prompts.count + r.strong.prompts.count, 2, "the steps and the check, no turn for the button")
    }
    func testANoIsANo() async {
        let r = Rig(fast: [.say("when|Join\ndone|Joined")]), w = r.world; w.added = [button(50, "Join")]; r.gate.asks = ["press"]; r.gate.userSays = false
        let o = await r.ask("Join it"); XCTAssertNotEqual(o.kind, .done); XCTAssertEqual(w.performed, []); XCTAssertEqual(r.gate.approvals, 1)
    }
    func testTwoOfThatNameGoBackToTheModel() async {
        let r = Rig(fast: [.say("when|Join"), .say("cannot|Two of them")], strong: [.say("cannot|Two of them")]), w = r.world; w.added = [button(50, "Join"), button(51, "Join")]
        _ = await r.ask("Join it"); XCTAssertEqual(w.performed, []); XCTAssertTrue(r.fast.prompts[1].contains("Several things are called"))
    }
    func testTheSameButtonIsNotPressedTwiceOnOnePage() async {
        let r = Rig(fast: [.say("press|e4\nwhen|Next\ndone|x"), .say("done|x"), .say("done|x")], strong: [.say("done|x")]), w = r.world; w.labels = [4: "Next"]
        async let o = r.ask("Press Next twice"); _ = await until { w.performed.count == 1 }; try? await Task.sleep(nanoseconds: 500_000_000); XCTAssertEqual(w.performed, [.press(element: 4)], "nothing has changed yet")
        w.lock.withLock { w.added = [button(60, "Back")] }; _ = await o; XCTAssertEqual(w.performed, [.press(element: 4), .press(element: 4)])
    }
    func testTheUsersOwnWordsNeedNoModelAndStopEndsTheWait() async {
        let r = Rig(), w = r.world, b = button(50, "Join"); w.screenExtra = "\ne50 button \"Join\" disabled"; w.added = [b]
        later(250) { w.lock.withLock { w.screenExtra = "\ne50 button \"Join\"" } }
        let t = nowMs(), o = await r.ask("Click Join when it appears"); XCTAssertEqual(o.kind, .done, o.text + o.detail); XCTAssertEqual(w.performed, [.press(element: 50)]); XCTAssertGreaterThan(nowMs() - t, 240, "not while it is switched off")
        XCTAssertEqual(r.fast.prompts.count + r.strong.prompts.count, 0); XCTAssertEqual(r.gate.reviewed.count, 1)
        let q = Rig(); later(200) { q.stop.stop() }; let n = nowMs(), e = await q.ask("Click Join when it appears"); XCTAssertEqual(e.kind, .stopped); XCTAssertLessThan(nowMs() - n, 1500); q.world.added = [b]; try? await Task.sleep(nanoseconds: 300_000_000); XCTAssertEqual(q.world.performed, [])
    }
    func testNothingIsPressedForSomebodyWhoWantsToBeShown() async {
        let r = Rig(fast: [.say("when|Join"), .say("done|x")], strong: [.say("done|x")]); r.world.added = [button(50, "Join")]; _ = await r.ask("Show me where to click to join"); XCTAssertEqual(r.world.performed, [])
    }

    /// Eyes that say "something changed" at once, every time, and a window that can close.
    private final class Jumpy: WakingEyes, @unchecked Sendable {
        let world: World, lock = NSLock(); private var _looks = 0, _state = 0
        init(_ w: World) { world = w }
        var looks: Int { lock.withLock { _looks } }
        /// 0 open, 1 no window, 2 the app is closed.
        var state: Int { get { lock.withLock { _state } } set { lock.withLock { _state = newValue } } }
        func frontApp() async -> AppRef? { await world.frontApp() }
        func app(named n: String) async -> AppRef? { state == 2 ? nil : await world.app(named: n) }
        func look(at a: AppRef) async throws -> Snapshot {
            lock.withLock { _looks += 1 }
            switch state { case 0: return try await world.look(at: a); case 1: return Snapshot(app: a, window: "", elements: [], text: "no window"); default: throw GlideError.notFound(a.name) }
        }
        func change(in app: AppRef, within ms: Double, naming: String?) async {}
    }
    private func jumpy() -> (Jumpy, World, StopSignal, GlideAgent) {
        let w = World(), e = Jumpy(w), stop = StopSignal()
        return (e, w, stop, GlideAgent(eyes: e, hands: w, gate: FakeGate(), presenter: Screen(), lane: NoLane(), context: NoFacts(), stop: stop, fast: FakeModel("fast"), strong: FakeModel("strong"), routines: RoutineStore(file: URL(fileURLWithPath: "/tmp/gl-\(UUID().uuidString.prefix(8))/r.json"))))
    }
    func testAClosedWindowIsNotAskedAgainWithoutAPause() async {
        let (e, w, stop, agent) = jumpy(); later(200) { e.state = 1 }; async let o = agent.handle(Request(text: "Click Join when it appears", origin: .typed))
        try? await Task.sleep(nanoseconds: 400_000_000); let n = e.looks, t = nowMs(); try? await Task.sleep(nanoseconds: 1_000_000_000); let rate = Double(e.looks - n) / (nowMs() - t) * 1000
        stop.stop(); _ = await o; XCTAssertLessThan(rate, 22); XCTAssertEqual(w.performed, [])
    }
    func testAClosedWindowOrAppEndsTheWait() async {
        for (state, most) in [(1, GlideAgent.goneFor + 2_500), (2, 2_000.0)] {
            let (e, w, _, agent) = jumpy(); later(200) { e.state = state }; let t = nowMs(), o = await agent.handle(Request(text: "Click Join when it appears", origin: .typed))
            XCTAssertLessThan(nowMs() - t, most); XCTAssertNotEqual(o.kind, .done); XCTAssertTrue(o.text.contains("closed") || o.detail.contains("closed"), o.text + o.detail); XCTAssertEqual(w.performed, [])
        }
    }
    func testOnlyInTheWindowAndOnThePageOfTheUser() async {
        for page in [true, false] {
            let r = Rig(), w = r.world, b = button(50, "Join"); w.window = "Call 1"; w.address = page ? "https://a.test/room?x=1" : ""; w.web = page
            later(200) { w.lock.withLock { w.added = [b]; if page { w.address = "https://b.test/room" } else { w.window = "Another call" } } }
            async let o = r.ask("Click Join when it appears"); try? await Task.sleep(nanoseconds: 700_000_000); XCTAssertEqual(w.performed, [], "elsewhere")
            w.lock.withLock { w.window = "Call 2"; if page { w.address = "https://a.test/room?x=2#top" } }; let end = await o; XCTAssertEqual(end.kind, .done, end.text + end.detail); XCTAssertEqual(w.performed, [.press(element: 50)])
        }
    }
    func testNewWordsOfTheUserEndTheWait() async {
        let r = Rig(fast: [.say("press|e2\ndone|Saved"), .say("done|Saved")], strong: [.say("done|Saved")]), w = r.world
        let first = Task { await r.ask("Click Join when it appears") }; try? await Task.sleep(nanoseconds: 300_000_000); let t = nowMs()
        let more = Task { await r.ask("Also save the letter") }; _ = await until(3) { w.performed.contains(.press(element: 2)) }
        XCTAssertEqual(w.performed, [.press(element: 2)]); XCTAssertLessThan(nowMs() - t, 3_000); r.stop.stop(); _ = await first.value; _ = await more.value
    }
}
