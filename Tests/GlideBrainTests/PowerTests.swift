import XCTest
@_spi(GlideSafety) import GlideKit
@testable import GlideBrain

final class LiveStartTests: XCTestCase {
    func testWhatStartsAtOnce() throws {
        for (s, rule) in [("Click as many moving circles as possible.", "when moving circle then click"), ("click the moving red ball", "when moving red circle then click"), ("Catch all the falling boxes", "when moving square then click"), ("Clique sur les cercles bleus qui bougent", "when moving blue circle then click"),
                          ("Keep the mouse hovered over the colored square.", "when square min 3 then follow"), ("Keep your mouse inside the circle as it moves around.", "when circle min 3 then follow"), ("follow the green dot with the pointer", "when green circle min 3 then follow"), ("Garde la souris sur le carré rouge", "when red square min 3 then follow")] {
            guard case .reflex(let r)? = LiveStart.of(s) else { XCTFail(s); continue }
            XCTAssertTrue(r.contains(rule), "\(s): \(r)"); XCTAssertNoThrow(try ReflexPlan(r), r)
        }
        for s in ["Push the buttons in the order displayed.", "Repeat the sequence shown", "press the tiles in the order they light up", "Appuie sur les boutons dans l'ordre affiché"] { XCTAssertEqual(LiveStart.of(s), .order, s) }
    }
    func testWhatNeverDoes() {
        for s in ["Click the circle", "Click the moving circle and then send the mail", "Keep the window on top", "Follow the thread with Ana", "Follow the green party on Instagram", "Press the buttons in order", "Click on the numbers in ascending order.", "Order the shown items", "Click the buttons in the order shown in my email, then buy", "Buy the displayed order",
                  "Move the mouse over the square", "Keep my notes on the square meeting", "Repeat the last command", "hover over the menu", "Press the button shown", "Catch the moving truck company's mail", "Garde la fenêtre ouverte", String(repeating: "click the moving circle ", count: 9)] { XCTAssertNil(LiveStart.of(s), s) }
    }
}

final class FormsTests: XCTestCase {
    private let app = AppRef(name: "Browser", bundleID: "b", pid: 1)
    private func page(_ buttons: [String], more: [ScreenElement] = []) -> Snapshot {
        Snapshot(app: app, window: "Form", elements: [ScreenElement(id: 1, role: "field", label: "Name", isWeb: true), ScreenElement(id: 2, role: "radio", label: "Yes", isWeb: true)] + buttons.enumerated().map { ScreenElement(id: 10 + $0.offset, role: "button", label: $0.element, isWeb: true) } + more, text: "")
    }
    private func ask(_ s: Snapshot, _ did: [Action] = [.setText(element: 1, "x")], _ r: String = "Enter x and choose yes") -> String? { Forms.waiting(s, did.map { ($0, s) }, request: r) }
    func testAFilledFormWaitsForItsButton() { XCTAssertEqual(ask(page(["Submit"])), "Submit"); XCTAssertEqual(ask(page(["OK"]), [.press(element: 2)]), "OK"); XCTAssertEqual(ask(page(["Valider"]), [.setText(element: 1, "x")], "Écris x"), "Valider") }
    func testSortingByHandWaitsForTheButtonToo() {
        let s = page(["Submit"]), d = Action.point(Pointing(.drag, [.init(at: .zero), .init(at: CGPoint(x: 0, y: 50))], what: "x")), h = Action.point(Pointing(.hover, [.init(at: .zero)], what: "x"))
        XCTAssertEqual(ask(s, [d], "Sort the numbers"), "Submit"); XCTAssertNil(ask(s, [h], "Sort the numbers")); XCTAssertNil(ask(s, [d, .press(element: 10)], "Sort the numbers")); XCTAssertNil(ask(page(["Send"]), [d], "Sort the numbers"))
    }
    func testAndWhenNot() {
        XCTAssertNil(ask(page(["Submit"]), [.setText(element: 1, "x"), .press(element: 10)]), "pressed already"); XCTAssertNil(ask(page(["Submit"]), []), "nothing filled in"); XCTAssertNil(ask(page([])))
        for b in ["Send", "Pay", "Buy", "Post", "Delete", "Sign up", "Search", "Envoyer", "Payer"] { XCTAssertNil(ask(page([b])), b) }
        XCTAssertNil(ask(page(["Submit", "Cancel"])), "a choice is the user's")
        for r in ["Fill in x but don't submit", "only type x", "Just enter x", "Fill it in, I'll check before it goes", "Remplis sans envoyer", "Ne valide pas, écris x", "What does the form say?"] { XCTAssertNil(ask(page(["Submit"]), [.setText(element: 1, "x")], r), r) }
        XCTAssertNil(ask(page(["Submit"], more: (100..<150).map { ScreenElement(id: $0, role: "text", label: "t", isWeb: true) })), "a large page")
        let native = Snapshot(app: app, window: "Prefs", elements: [ScreenElement(id: 1, role: "field", label: "Name"), ScreenElement(id: 10, role: "button", label: "OK")], text: ""); XCTAssertNil(ask(native), "an app of its own")
    }
}

final class PowerLinesTests: XCTestCase {
    private func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
    func testLines() {
        XCTAssertEqual(Step.parse("taps|e4|e2|e9"), .taps([.element(4), .element(2), .element(9)], "")); XCTAssertEqual(Step.parse("taps|10,20|30,40|numbers"), .taps([.pixel(p(10, 20)), .pixel(p(30, 40))], "numbers"))
        XCTAssertEqual(Step.parse("colour|10,20|e5"), .ink(p(10, 20), 5)); XCTAssertEqual(Step.parse("sweep|hot"), .sweep("hot"))
        XCTAssertEqual(Step.parse("tap|mid(10,20;30,40)|middle"), .point(.tap, [.made(Figure(.mid, [p(10, 20), p(30, 40)])!)], "middle")); XCTAssertEqual(Step.parse("tap|right(1,2; 3,4)|x"), .point(.tap, [.made(Figure(.right, [p(1, 2), p(3, 4)])!)], "x"))
        XCTAssertEqual(Step.parse("tap|center(10,20)|x"), .point(.tap, [.made(Figure(.center, [p(10, 20)])!)], "x"))
        for l in ["taps|e4", "taps|", "taps|e4|word|e5", "taps|" + (0..<30).map { "e\($0 + 1)" }.joined(separator: "|"), "colour|e4|e5", "colour|1,2", "sweep|", "tap|mid(1,2)|x", "tap|mid(1,2;mid(1,2;3,4))|x", "tap|circle(1,2)|x", "tap|bisect(1,2;3,4)|x", "tap|mid(e1;e2)|x"] { guard case .invalid? = Step.parse(l) else { XCTFail(l); continue } }
    }
}

/// A page in memory: its controls, its picture, and what a click does to it. Picture pixels are screen points.
final class Stage: SeeingEyes, Hands, @unchecked Sendable {
    let lock = NSLock(), app = AppRef(name: "Browser", bundleID: "com.example.browser", pid: 77)
    var elements: [ScreenElement] = [], jpeg = Data([1]), aims: [(Pointing.Kind, [Aim])] = [], performed: [Action] = [], react: (Stage, Action) -> Void = { _, _ in }, colour: String?, drawing = false, lines = "", refuse: (Action) -> String? = { _ in nil }
    func frontApp() async -> AppRef? { app }
    func app(named: String) async -> AppRef? { app }
    func look(at a: AppRef) async throws -> Snapshot { lock.withLock { var s = Snapshot(app: app, window: "Task", elements: elements, text: elements.map { "e\($0.id) \($0.role) \"\($0.label)\"" + ($0.value.map { " = \"\($0)\"" } ?? "") + ($0.isOn == true ? " on" : "") }.joined(separator: "\n") + lines); s.address = "example.test/task"; s.isDrawing = drawing; return s } }
    func see(_ a: AppRef) async throws -> Sight { lock.withLock { var g = Sight(id: 1, jpeg: jpeg, width: 640, height: 480, app: app); let c = colour; g.ink = { _ in c }; return g } }
    func aim(_ k: Pointing.Kind, _ p: [Aim], what: String, sight: Int?, in s: Snapshot) async throws -> Pointing {
        lock.withLock { aims.append((k, p)); return Pointing(id: aims.count, k, p.map { a in
            switch a { case .pixel(let q): return .init(at: q); case .element(let id): let f = elements.first { $0.id == id }?.frame ?? .zero; return .init(at: CGPoint(x: f.midX, y: f.midY), element: id); case .made: return .init(at: .zero) }
        }, what: what) }
    }
    func forget() {}
    func target(of action: Action, in snapshot: Snapshot?) async -> CGRect? { nil }
    func perform(_ a: AuthorizedAction) async throws -> ActionResult { if let why = refuse(a.action) { throw GlideError.unsupported(why) }; return lock.withLock { performed.append(a.action); react(self, a.action); return ActionResult(ok: true, summary: "did \(a.action.kind)", canUndo: false) } }
    func undoLast() async throws -> ActionResult { ActionResult(ok: false, summary: "", canUndo: false) }
    func set(_ id: Int, _ v: String) { elements = elements.map { $0.id == id ? ScreenElement(id: id, role: $0.role, label: $0.label, value: v, isWeb: true, frame: $0.frame) : $0 } }
    var points: [CGPoint] { performed.compactMap { if case .point(let t) = $0 { return t.path.first?.at }; return nil } }
    func button(_ a: Action, _ id: Int) -> Bool { switch a { case .press(let e): return e == id; case .point(let t): guard let f = elements.first(where: { $0.id == id })?.frame, let p = t.path.first else { return false }; return p.element == id || f.contains(p.at); default: return false } }
}
struct StageRig {
    let stage = Stage(), gate = FakeGate(), screen = Screen(), stop = StopSignal(), agent: GlideAgent, first: ModelProvider
    init(fast: ModelProvider, strong: ModelProvider, seer: ModelProvider) {
        first = fast; agent = GlideAgent(eyes: stage, hands: stage, gate: gate, presenter: screen, lane: NoLane(), context: NoFacts(), stop: stop, fast: fast, strong: strong, routines: RoutineStore(file: URL(fileURLWithPath: "/tmp/gl-\(UUID().uuidString.prefix(8))/r.json")), seer: seer)
    }
    init(_ f: [FakeModel.Reply], sharp: [FakeModel.Reply] = []) { self.init(fast: FakeModel("fast", f), strong: FakeModel("strong"), seer: FakeModel("sharp", sharp)) }
    func ask(_ t: String) async -> AgentOutcome { await agent.handle(Request(text: t, origin: .typed)) }
    var fast: FakeModel { first as! FakeModel }
}
private func e(_ id: Int, _ role: String, _ label: String, _ value: String? = nil, _ f: CGRect = .zero) -> ScreenElement { ScreenElement(id: id, role: role, label: label, value: value, isWeb: true, frame: f) }

final class PowerStepTests: XCTestCase {
    private final class Shown: Reflexes, @unchecked Sendable {
        let lock = NSLock(); var orders: [[CGPoint]], asked = 0, plans: [ReflexPlan] = []
        init(_ o: [[CGPoint]] = []) { orders = o }
        func glance(app: AppRef, snapshot: Snapshot) async -> String? { nil }
        func run(_ plan: ReflexPlan, app: AppRef, snapshot: Snapshot, request: Request, live: @escaping @Sendable () -> Bool, show: @escaping @Sendable (Int) async -> Bool) async -> ReflexReport { lock.withLock { plans.append(plan) }; var r = ReflexReport(.time); r.presses = 12; r.fired = [12]; return r }
        func recall(app: AppRef, language: Language, patience: Double, live: @escaping @Sendable () -> Bool, show: @escaping @Sendable (Int) async -> Bool) async -> [CGPoint] { lock.withLock { asked += 1; return orders.isEmpty ? [] : orders.removeFirst() } }
    }
    /// The digits are gone after the first click, and the rest is still pressed, each with its own review.
    func testSeveralPlacesFromOneLook() async {
        let r = StageRig([.say("taps|e5|e3|e4\ndone|Clicked 1, 2 and 3"), .say("done|Clicked 1, 2 and 3")])
        r.stage.elements = [e(3, "text", "2", nil, CGRect(x: 10, y: 10, width: 20, height: 20)), e(4, "text", "3", nil, CGRect(x: 110, y: 10, width: 20, height: 20)), e(5, "text", "1", nil, CGRect(x: 210, y: 10, width: 20, height: 20))]; r.stage.react = { s, _ in s.elements = [] }
        let o = await r.ask("Click the numbers from small to large"); XCTAssertEqual(o.kind, .done, o.text); XCTAssertEqual(r.stage.points.map(\.x), [220, 20, 120]); XCTAssertEqual(r.gate.reviewed.count, 3)
        XCTAssertTrue(r.stage.performed.allSatisfy { if case .point(let t) = $0 { return t.remembered == true }; return false })
    }
    func testARefusalEndsTheRow() async {
        let r = StageRig([.say("taps|e3|e4|e3\ndone|ok"), .say("cannot|You said no")]); r.gate.asks = ["point"]; r.gate.userSays = false; r.stage.elements = [e(3, "text", "2"), e(4, "text", "3")]
        _ = await r.ask("Click the numbers from small to large"); XCTAssertTrue(r.stage.performed.isEmpty); XCTAssertEqual(r.gate.reviewed.count, 1)
    }
    /// The model wrote a wrong order. The request says which one it is, and it is put right before the first press.
    func testAWrongOrderOfNumbersIsPutRight() async {
        let r = StageRig([.say("taps|e4|e3|e5\ndone|Clicked"), .say("done|Clicked")]); r.stage.elements = [e(3, "text", "12", nil, CGRect(x: 10, y: 10, width: 20, height: 20)), e(4, "text", "30", nil, CGRect(x: 110, y: 10, width: 20, height: 20)), e(5, "text", "-1", nil, CGRect(x: 210, y: 10, width: 20, height: 20))]
        _ = await r.ask("Click the numbers in ascending order"); XCTAssertEqual(r.stage.points.map(\.x), [220, 20, 120]); XCTAssertEqual(r.gate.reviewed.count, 3)
    }
    func testAFirstPressOnTheWrongNumberIsHeldBackOnce() async {
        let r = StageRig([.say("press|e4"), .say("taps|e5|e3|e4\ndone|Clicked"), .say("done|Clicked")]); r.stage.elements = [e(3, "button", "12"), e(4, "button", "30"), e(5, "button", "-1")]
        _ = await r.ask("Click the numbers in ascending order"); XCTAssertEqual(r.stage.performed.count, 3); XCTAssertTrue(r.fast.prompts[1].contains("comes first")); XCTAssertEqual(r.stage.performed.first.map { r.stage.button($0, 5) }, true)
        let q = StageRig([.say("press|e4\ndone|Clicked"), .say("done|Clicked")]); q.stage.elements = r.stage.elements; _ = await q.ask("Click the number 30"); XCTAssertEqual(q.stage.performed.count, 1)
    }
    func testNearnessLeadsToASmallPlace() async {
        let r = StageRig([.say("sweep|exact>near>far")], sharp: [.say("done|Found it"), .say("done|Found it")]); r.stage.elements = [e(3, "text", "far")]
        r.stage.react = { s, a in if case .point(let t) = a, let p = t.path.first?.at { let d = hypot(p.x - 517, p.y - 101); s.elements = [e(3, "text", d < 9 ? "exact" : d < 90 ? "near" : "far")] } }
        _ = await r.ask("Find the exact place"); let p = r.stage.points.last!; XCTAssertLessThan(hypot(p.x - 517, p.y - 101), 9); XCTAssertLessThan(r.stage.performed.count, 40); XCTAssertEqual(r.gate.reviewed.count, r.stage.performed.count, "each stop has its own review")
    }
    func testAnUnknownPlaceInTheRowPressesNothing() async { let r = StageRig([.say("taps|e3|e99"), .say("cannot|No")]); r.stage.elements = [e(3, "text", "2")]; _ = await r.ask("Click the numbers from small to large"); XCTAssertTrue(r.stage.performed.isEmpty); XCTAssertTrue(r.fast.prompts[1].contains("e99")) }
    func testAColourIsReadAndWritten() async {
        for (has, want) in [("#ffffff", "#3FA27B"), ("ffffff", "3FA27B")] {
            let r = StageRig([.say("see|")], sharp: [.say("colour|40,50|e3\ndone|Set the colour"), .say("done|Set the colour")]); r.stage.colour = "3FA27B"; r.stage.elements = [e(3, "field", "Colour", has)]; r.stage.react = { s, a in if case .setText(let i, let t) = a { s.set(i, t) } }
            _ = await r.ask("Match the drawn colour"); guard case .setText(3, let t)? = r.stage.performed.first else { XCTFail(); continue }; XCTAssertEqual(t, want)
        }
    }
    func testAFormIsNotDoneBeforeItsButton() async {
        let r = StageRig([.say("set|e3|Lea\ndone|Entered Lea"), .say("press|e4\ndone|Submitted Lea"), .say("done|Submitted Lea")]); r.stage.elements = [e(3, "field", "Name", ""), e(4, "button", "Submit")]; r.stage.react = { s, a in if case .setText(let i, let t) = a { s.set(i, t) } }
        let o = await r.ask("Enter Lea as the name"); XCTAssertEqual(o.kind, .done); XCTAssertEqual(r.stage.performed.map(\.kind), ["setText", "press"]); XCTAssertTrue(r.fast.prompts[1].contains("It is not done yet"))
        let n = StageRig([.say("set|e3|Lea\ndone|Entered Lea"), .say("done|Entered Lea")]); n.stage.elements = r.stage.elements; n.stage.react = r.stage.react
        _ = await n.ask("Enter Lea as the name but don't submit"); XCTAssertEqual(n.stage.performed.count, 1); XCTAssertFalse(n.fast.prompts.contains { $0.contains("It is not done yet") })
    }
    func testTheReminderComesOnce() async { let r = StageRig([.say("set|e3|Lea\ndone|Entered"), .say("done|Entered"), .say("done|Entered")]); r.stage.elements = [e(3, "field", "Name", ""), e(4, "button", "Submit")]; r.stage.react = { s, a in if case .setText(let i, let t) = a { s.set(i, t) } }; _ = await r.ask("Enter Lea as the name"); XCTAssertEqual(r.fast.prompts.filter { $0.contains("It is not done yet") }.count, 1) }
    func testTheSweepStopsWhereTheWordShows() async {
        let r = StageRig([.say("sweep|warm")], sharp: [.say("done|Found it"), .say("done|Found it")]); r.stage.elements = [e(3, "text", "cold")]
        r.stage.react = { s, a in if case .point(let t) = a, let p = t.path.first?.at { s.elements = [e(3, "text", p.x > 300 && p.x < 420 && p.y > 150 && p.y < 260 ? "warm" : "cold")] } }
        _ = await r.ask("Find the warm place"); XCTAssertEqual(r.stage.points.last!.x, 373, accuracy: 1); XCTAssertTrue(r.stage.performed.allSatisfy { if case .point(let t) = $0 { return t.kind == .hover }; return false }); XCTAssertLessThan(r.stage.performed.count, 36)
    }
    func testAShownOrderIsPressedRoundAfterRound() async {
        func p(_ x: Double) -> CGPoint { CGPoint(x: x, y: 0.5) }
        let r = StageRig([.say("done|Repeated it"), .say("done|Repeated it")]), l = Shown([[p(0.25)], [p(0.25), p(0.75)]]); r.agent.reflex = l; r.stage.elements = [e(3, "text", "Round")]
        let o = await r.ask("Press the buttons in the order shown"); XCTAssertEqual(o.kind, .done, o.text); XCTAssertEqual(r.stage.points.map { ($0.x / 160).rounded() }, [1, 1, 3]); XCTAssertEqual(l.asked, 3); XCTAssertEqual(r.gate.reviewed.count, 3)
        let q = StageRig([.say("done|No"), .say("done|No")]), m = Shown([[p(0.25)]]); q.agent.reflex = m; _ = await q.ask("Press the buttons in order"); XCTAssertEqual(m.asked, 0); XCTAssertTrue(q.stage.performed.isEmpty)
    }
    func testMovingThingsStartBeforeTheModel() async {
        let all: [FakeModel.Reply] = [.say("done|Hit 12"), .say("done|Hit 12")], seer = FakeModel("sharp", all), r = StageRig(fast: FakeModel("fast", all), strong: FakeModel("strong"), seer: seer), l = Shown(); r.agent.reflex = l; r.stage.elements = [e(3, "text", "Click them")]
        _ = await r.ask("Click as many moving circles as possible."); XCTAssertEqual(l.plans.count, 1); XCTAssertTrue((r.fast.prompts + seer.prompts).first?.contains("12") ?? false, "the model hears what happened")
        let c = StageRig([.say("done|x"), .say("done|x")]), k = Shown(); c.agent.reflex = k; c.stage.elements = [e(3, "text", "x")]; _ = await c.agent.handle(Request(text: "Click as many moving circles as possible.", origin: .chat(client: "x"))); XCTAssertTrue(k.plans.isEmpty, "never from a chat")
    }
}
