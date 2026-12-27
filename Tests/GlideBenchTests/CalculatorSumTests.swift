import GlideBrain
import GlideKit
import XCTest
@testable import GlideBench

/// The pill has answered. Calculator, in memory, shows the sum as well: only when it was named or is open.
final class CalculatorSumTests: XCTestCase {
    private func show(_ t: String, _ l: Language = .en, open: [String], origin: Origin = .voice) async -> (Bool, SimMac, SimGate) {
        let mac = Desk.mac("Notes", open: open), stop = StopSignal(), gate = SimGate(mac: mac, asked: [], stop: stop)
        let agent = Runner.agent(mac, gate, stop, Counted(Nobody(), role: "quick"), Counted(Nobody(), role: "quick"))
        return (await agent.calculator.show(Request(text: t, origin: origin, language: l)), mac, gate)
    }
    func testNamed() async {
        for (t, l, want) in [("What is 48 times 17? Work it out in Calculator", Language.en, "816"), ("calcule 6 fois 7 dans la calculatrice", .fr, "42"), ("12.5 plus 30 in the calculator", .en, "42.5")] {
            let (ok, mac, gate) = await show(t, l, open: ["Notes"])
            XCTAssertTrue(ok, t); XCTAssertEqual(mac["calc.show"], want, t); XCTAssertFalse(mac.deeds.contains { $0.hasPrefix("switch") }, "\(mac.deeds)"); XCTAssertEqual(gate.cards, 0, gate.questions.joined())
        }
    }
    func testOpenAlready() async {
        let (ok, mac, _) = await show("What is 48 times 17?", open: ["Notes", "Calculator"]); XCTAssertTrue(ok); XCTAssertEqual(mac["calc.show"], "816"); XCTAssertEqual(mac.front, "Notes")
    }
    /// Somebody's own sum is never cleared, and nothing is typed behind it. Whoever names Calculator wants this sum in it.
    func testInUse() async {
        for busy in ["250", "1.5"] {
            let mac = Desk.mac("Notes", ["calc.show": busy, "calc.now": busy], open: ["Notes", "Calculator"]), stop = StopSignal(), gate = SimGate(mac: mac, asked: [], stop: stop), a = Runner.agent(mac, gate, stop, Counted(Nobody(), role: "quick"), Counted(Nobody(), role: "quick"))
            let ok = await a.calculator.show(Request(text: "What is 48 times 17?", origin: .voice, language: .en)); XCTAssertFalse(ok); XCTAssertEqual(mac.deeds, []); XCTAssertEqual(mac["calc.show"], busy)
            let named = await a.calculator.show(Request(text: "What is 48 times 17 in Calculator?", origin: .voice, language: .en)); XCTAssertTrue(named); XCTAssertEqual(mac["calc.show"], "816")
        }
    }
    /// A new request ends the typing.
    func testCancelled() async {
        let mac = Desk.mac("Notes", open: ["Notes", "Calculator"]), stop = StopSignal(), gate = SimGate(mac: mac, asked: [], stop: stop), a = Runner.agent(mac, gate, stop, Counted(Nobody(), role: "quick"), Counted(Nobody(), role: "quick"))
        let t = Task { while !Task.isCancelled { await Task.yield() }; return await a.calculator.show(Request(text: "What is 48 times 17?", origin: .voice, language: .en)) }; t.cancel(); let ok = await t.value; XCTAssertFalse(ok); XCTAssertEqual(mac.deeds, [])
    }
    func testNotNamedAndNotOpen() async {
        let (ok, mac, _) = await show("What is 48 times 17?", open: ["Notes"]); XCTAssertFalse(ok); XCTAssertEqual(mac.deeds, []); XCTAssertFalse(mac.open.contains("Calculator"))
    }
    func testNoSumOrNotTheUser() async {
        for t in ["open Calculator", "what is the budget plus 20 in Calculator"] { let (ok, mac, _) = await show(t, open: ["Notes", "Calculator"]); XCTAssertFalse(ok); XCTAssertEqual(mac.deeds, [], t) }
        let (ok, mac, _) = await show("What is 48 times 17?", open: ["Notes", "Calculator"], origin: .routine("x")); XCTAssertFalse(ok); XCTAssertEqual(mac.deeds, [])
    }
}
private final class Nobody: ModelProvider, @unchecked Sendable {
    let name = "nobody"
    func start(instructions: String) async throws {}
    func turn(_ text: String) -> AsyncStream<ModelEvent> { AsyncStream { $0.finish() } }
    func interrupt() async {}
    func stop() async {}
}
