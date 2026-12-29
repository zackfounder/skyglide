import XCTest
@testable import GlideKit
@testable import GlideBrain

final class BigTaskTests: XCTestCase {
    func testReturnGoesOnWithTheNumbers() {
        XCTAssertEqual(BigTask.afterReturn("1. a", "1. a\n"), "1. a\n2. "); XCTAssertEqual(BigTask.afterReturn("x\n9) b", "x\n9) b\n"), "x\n9) b\n10. ")
        XCTAssertEqual(BigTask.afterReturn("1. a\n2. ", "1. a\n2. \n"), "1. a\n")      // Return on an empty number ends the list
        for (a, b) in [("hello", "hello\n"), ("1. a", "1. ab"), ("3.5 kg", "3.5 kg\n"), ("", "\n"), ("2026 was good", "2026 was good\n")] { XCTAssertNil(BigTask.afterReturn(a, b), a) }
    }
    func testNumbered() {
        XCTAssertEqual(BigTask.numbered("open Notes\n\n  write hello\n7. save it"), "1. open Notes\n2. write hello\n3. save it"); XCTAssertEqual(BigTask.numbered(""), "1. ")
        XCTAssertTrue(BigTask.hasSteps("Do this:\n1. a\n2. b")); XCTAssertFalse(BigTask.hasSteps("1. a")); XCTAssertFalse(BigTask.hasSteps("1. \n2. ")); XCTAssertFalse(BigTask.hasSteps("3.5 kg\n4.5 kg"))
    }
    func testShelf() {
        let s = BigTask.Shelf(), a = UUID(); s.put(BigTask(brain: .best, behind: true), for: a); XCTAssertEqual(s.of(a)?.brain, .best); XCTAssertNil(s.of(UUID()))
        for _ in 0..<30 { s.put(BigTask(), for: UUID()) }; XCTAssertNil(s.of(a))
    }

    private let steps = "1. write hello in the letter\n2. press Save"
    private func run(_ brain: BigTask.Brain, deep: FakeModel?, fast: FakeModel, strong: FakeModel) async -> (AgentOutcome, World) {
        let w = World(), a = GlideAgent(eyes: w, hands: w, gate: FakeGate(), presenter: Screen(), lane: NoLane(), context: NoFacts(), stop: StopSignal(), fast: fast, strong: strong, routines: RoutineStore(file: URL(fileURLWithPath: "/tmp/gl-\(UUID().uuidString.prefix(8))/r.json")))
        if let deep { a.deep = { deep } }
        let r = Request(text: steps, origin: .typed); BigTask.shelf.put(BigTask(brain: brain), for: r.id); return (await a.handle(r), w)
    }
    private let does = [FakeModel.Reply.say("append|e1|hello\npress|e2"), .say("done|Written and saved"), .say("done|Written and saved")]
    func testThePickedModelDoesTheWork() async {
        for b in [BigTask.Brain.quick, .balanced, .best] {
            let f = FakeModel("f", b == .quick ? does : []), s = FakeModel("s", b == .balanced ? does : b == .quick ? [.say("done|Written and saved")] : [])      // Sonnet checks what Haiku did
            let d = FakeModel("d", b == .best ? does : []), (o, w) = await run(b, deep: d, fast: f, strong: s)
            XCTAssertEqual(o.kind, .done, "\(b) \(o.text) \(o.detail)"); XCTAssertFalse(w.performed.isEmpty, "\(b)")
            let used = [f, s, d].map { !$0.prompts.isEmpty }; XCTAssertEqual(used[2], b == .best); if b == .best { XCTAssertEqual(used, [false, false, true]) } else { XCTAssertTrue(used[b == .quick ? 0 : 1]) }
            XCTAssertTrue((b == .quick ? f : b == .balanced ? s : d).prompts[0].contains("The user numbered the steps"), "\(b)")
        }
    }
    func testWithoutOpusTheTaskGoesOn() async {
        for d in [nil, FakeModel("d", [.fail("no such model"), .fail("no such model")])] { let s = FakeModel("s", does), (o, _) = await run(.best, deep: d, fast: FakeModel("f"), strong: s); XCTAssertEqual(o.kind, .done, o.text + o.detail); XCTAssertFalse(s.prompts.isEmpty) }
    }
}
