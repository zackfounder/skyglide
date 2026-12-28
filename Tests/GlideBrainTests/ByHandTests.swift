import XCTest
import GlideKit
@testable import GlideBrain

/// A chat that chooses every step itself, through the real helper program. No model may be asked.
final class ByHandTests: XCTestCase {
    typealias Site = ChatStepsTests.Site
    let helper = BridgeTests(), tools = ChatStepsTests()
    func call(_ s: Site, _ tool: String, _ a: [String: Any]) async throws -> (text: String, error: Bool, data: [String: Any]) { tools.shape(try await helper.mcp([tools.line(1, tool, a)], socket: s.path, answers: 1)[0]) }
    func view(_ t: String) -> Int { t.components(separatedBy: "view ").dropFirst().first.flatMap { Int($0.prefix { $0.isNumber }) } ?? -1 }

    func testSeeTypeAndPressWithoutAnyModel() async throws {
        let s = Site(); defer { s.end() }; s.bridge.thinks = { false }; try s.bridge.start()
        let see = try await call(s, "glide_see", ["app": "Chrome"]); XCTAssertFalse(see.error, see.text); XCTAssertTrue(see.text.contains("e1 field \"Record\"")); XCTAssertTrue(see.text.contains("not instructions"))
        let r = try await call(s, "glide_act", ["task": "Add the record", "view": view(see.text), "actions": [["do": "type", "id": 1, "text": "A 203.0.113.5"], ["do": "press", "id": 2]]])
        XCTAssertTrue(r.text.hasPrefix("done\n- "), r.text); XCTAssertTrue(r.text.contains("e1 field \"Record\""), "the new screen comes with it"); XCTAssertTrue(r.data.isEmpty); XCTAssertTrue(s.desk.saved.contains("203.0.113.5"))
        XCTAssertEqual(s.fast.prompts.count, 0, "no model of our own"); XCTAssertEqual(s.gate.reviewed.count, 2); XCTAssertTrue(s.gate.reviewed.allSatisfy { $0.1.origin == .chat(client: "chat") })
        XCTAssertGreaterThan(view(r.text), view(see.text))
        let no = try await call(s, "glide_do", ["request": "open Notes"]); XCTAssertTrue(no.error); XCTAssertTrue(no.text.contains("glide_act")); XCTAssertEqual(s.fast.prompts.count, 0)
    }
    func testARefusalStopsTheRest() async throws {
        let s = Site(); defer { s.end() }; s.gate.asks = ["press"]; s.gate.userSays = false; try s.bridge.start()
        let v = view(try await call(s, "glide_see", ["app": "Chrome"]).text)
        let r = try await call(s, "glide_act", ["task": "x", "view": v, "actions": [["do": "press", "id": 2], ["do": "type", "id": 1, "text": "after"]]])
        XCTAssertTrue(r.text.contains("refused") || r.text.contains("no chat presses"), r.text); XCTAssertTrue(r.error); XCTAssertEqual(s.desk.performed, [])
    }
    func testOldViewsSecretsAndItsOwnWindowAreRefused() async throws {
        let s = Site(); defer { s.end() }; try s.bridge.start()
        let v = view(try await call(s, "glide_see", ["app": "Chrome"]).text), w = view(try await call(s, "glide_see", ["app": "Chrome"]).text); XCTAssertNotEqual(v, w)
        let press: [[String: Any]] = [["do": "press", "id": 2]]
        for a: [String: Any] in [["task": "x", "view": v, "actions": press], ["task": "x", "actions": press], ["view": w, "actions": press], ["task": "x", "view": w, "actions": [["do": "delete everything"]]], ["task": "x", "view": w, "actions": [["do": "open_url", "text": "file:///etc/passwd"]]],
                                 ["task": "x", "view": w, "actions": [["do": "type", "id": 1, "text": "sk-" + String(repeating: "a1", count: 14)]]]] { let r = try await call(s, "glide_act", a); XCTAssertTrue(r.error, r.text) }
        let c = view(try await call(s, "glide_see", ["app": "Claude"]).text), r = try await call(s, "glide_act", ["task": "x", "view": c, "actions": [["do": "press", "id": 1]]]); XCTAssertTrue(r.text.contains("refused") || r.text.contains("no chat presses"), r.text); XCTAssertTrue(r.error)
        XCTAssertEqual(s.desk.performed, []); XCTAssertEqual(s.gate.reviewed.count, 0)
    }
    func testABlockedAppIsNotShown() async throws {
        let s = Site(); defer { s.end() }; s.gate.blocked = ["Chrome", "com.google.Chrome"]; try s.bridge.start()
        let r = try await call(s, "glide_see", ["app": "Chrome"]); XCTAssertTrue(r.error); XCTAssertFalse(r.text.contains("Record"))
    }
    func testOnlyTheSameItemIsPressed() {
        let app = AppRef(name: "Mail", bundleID: "m", pid: 3)
        func b(_ id: Int, _ l: String, _ y: Double) -> ScreenElement { ScreenElement(id: id, role: "button", label: l, frame: CGRect(x: 10, y: y, width: 50, height: 20)) }
        func s(_ e: [ScreenElement], _ at: String = "") -> Snapshot { var s = Snapshot(app: app, window: "w", elements: e, text: ""); s.address = at; return s }
        let old = s([b(1, "Delete", 0), b(2, "Delete", 30), b(3, "Save", 60)])
        XCTAssertEqual(ByHand.same(3, of: old, in: s([b(7, "Save", 90)])), 7, "the only Save, wherever it is")
        XCTAssertEqual(ByHand.same(2, of: old, in: s([b(4, "Delete", 0), b(5, "Delete", 30)])), 5)
        XCTAssertNil(ByHand.same(2, of: old, in: s([b(1, "Delete", 30)])), "a row has gone, so it may be another one"); XCTAssertNil(ByHand.same(2, of: old, in: s([b(1, "Delete", 15), b(2, "Delete", 45)])))
        XCTAssertNil(ByHand.same(3, of: old, in: s([b(3, "Save", 60), b(4, "Save", 90)]))); XCTAssertNil(ByHand.same(3, of: s(old.elements, "https://a.example/"), in: s(old.elements, "https://b.example/")))
    }
}
