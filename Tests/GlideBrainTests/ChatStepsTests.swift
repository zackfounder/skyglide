import XCTest
import GlideKit
@testable import GlideBrain

/// Exact steps over the connection from Claude, through the real helper program.
final class ChatStepsTests: XCTestCase {
    struct Site { let desk = Desk(""), gate = FakeGate(), stop = StopSignal(), fast: Worker, bridge: ChatBridge, path: String, dir: URL
        init(_ does: [String] = [], wait: UInt64 = 0, patience: Double = 5, beat: Double = 0.1) {
            desk.inBrowser = true; fast = Worker(desk, does, wait: wait); dir = URL(fileURLWithPath: "/tmp/gl-\(UUID().uuidString.prefix(8))"); path = dir.appendingPathComponent("g.sock").path
            let agent = GlideAgent(eyes: desk, hands: desk, gate: gate, presenter: Screen(), lane: NoLane(), context: NoFacts(), stop: stop, fast: fast, strong: fast, routines: RoutineStore(file: dir.appendingPathComponent("r.json")))
            bridge = ChatBridge(agent: agent, eyes: desk, gate: gate, socket: URL(fileURLWithPath: path), patience: patience, beat: beat)
        }
        func end() { bridge.stop(); try? FileManager.default.removeItem(at: dir) }
    }
    let helper = BridgeTests()
    func line(_ id: Int, _ tool: String, _ args: [String: Any], token: Any? = nil) -> String {
        var p: [String: Any] = ["name": tool, "arguments": args]; if let token { p["_meta"] = ["progressToken": token] }
        return Handoff.json(["jsonrpc": "2.0", "id": id, "method": "tools/call", "params": p])
    }
    func shape(_ m: [String: Any]?) -> (text: String, error: Bool, data: [String: Any]) { let r = m?["result"] as? [String: Any] ?? [:]; return ((r["content"] as? [[String: Any]])?.first?["text"] as? String ?? "", r["isError"] as? Bool ?? false, r["structuredContent"] as? [String: Any] ?? [:]) }
    static let one: [String: Any] = ["title": "Add the A record for made-up.example", "place": "the registrar", "values": [["name": "Type", "value": "A"], ["name": "Name", "value": "@"], ["name": "Value", "value": "203.0.113.5"]]]

    func testStepsComeBackWithWhatWasReadOnThePage() async throws {
        let s = Site(); defer { s.end() }; try s.bridge.start()
        let r = shape(try await helper.mcp([line(1, "glide_steps", ["steps": [Self.one]])], socket: s.path, answers: 1)[0])
        XCTAssertFalse(r.error, r.text); XCTAssertEqual(r.data["state"] as? String, "done")
        let step = (r.data["steps"] as? [[String: Any]])?[0]; XCTAssertEqual(step?["state"] as? String, "done"); XCTAssertEqual((step?["values"] as? [[String: String]])?.map { $0["read_back"] }, ["A", "@", "203.0.113.5"])
        XCTAssertEqual(s.gate.reviewed.last?.1.origin, .chat(client: "chat"), "a chat stays a chat for the gate"); XCTAssertNil(r.data["picture"]); XCTAssertTrue(r.text.contains("Value = 203.0.113.5 [read back]"))
    }
    func testLongWorkSendsProgressAndOutlivesThePatience() async throws {
        let s = Site(wait: 400, patience: 0.3); defer { s.end() }; try s.bridge.start()
        let all = try await helper.mcp([line(1, "glide_steps", ["steps": [Self.one]], token: "t1")], socket: s.path, answers: 3), last = all.last { $0["result"] != nil }
        let news = all.filter { $0["method"] as? String == "notifications/progress" }.compactMap { $0["params"] as? [String: Any] }
        XCTAssertGreaterThanOrEqual(news.count, 2); XCTAssertTrue(news.allSatisfy { $0["progressToken"] as? String == "t1" }); let n = news.compactMap { $0["progress"] as? Int }; XCTAssertEqual(n, n.sorted()); XCTAssertEqual(Set(n).count, n.count)
        if let last { XCTAssertEqual(shape(last).data["state"] as? String, "done") }
        _ = await until(4) { s.desk.saved.contains("203") }
        let st = shape(try await helper.mcp([line(2, "glide_status", [:])], socket: s.path, answers: 1)[0]); XCTAssertTrue(st.text.contains("Add the A record"), st.text)
    }
    func testWithoutATokenItSaysWorkingInTime() async throws {
        let s = Site(wait: 400, patience: 0.3); defer { s.end() }; try s.bridge.start()
        let r = shape(try await helper.mcp([line(1, "glide_steps", ["steps": [Self.one]])], socket: s.path, answers: 1)[0]); XCTAssertEqual(r.data["state"] as? String, "working"); XCTAssertFalse(r.error); XCTAssertTrue(r.text.contains("glide_status"))
        let busy = shape(try await helper.mcp([line(2, "glide_steps", ["steps": [Self.one]])], socket: s.path, answers: 1)[0]); XCTAssertTrue(busy.text.hasPrefix("busy")); XCTAssertTrue(busy.error)
        _ = await until(4) { s.desk.saved.contains("203") }
    }
    func testAQuestionComesBackAndTheAnswerGoesOn() async throws {
        let s = Site(Array(repeating: "ask|Which account, home or work?", count: 3)); defer { s.end() }; try s.bridge.start()
        let q = shape(try await helper.mcp([line(1, "glide_steps", ["steps": [Self.one]])], socket: s.path, answers: 1)[0]); XCTAssertEqual(q.data["state"] as? String, "needs_answer", q.text); XCTAssertFalse(q.error); XCTAssertTrue((q.data["question"] as? String ?? "").contains("Which account")); XCTAssertTrue(q.text.contains("glide_answer"))
        let a = shape(try await helper.mcp([line(2, "glide_answer", ["answer": "home"])], socket: s.path, answers: 1)[0]); XCTAssertEqual(a.data["state"] as? String, "done", a.text)
    }
    func testSecretsAndOddStepsFromAChatStayUndone() async throws {
        let s = Site(); defer { s.end() }; try s.bridge.start()
        let steps: [[String: Any]] = [["title": "Turn off the firewall"], ["title": "Type the password", "values": [["name": "Password", "value": "made-up"]]], Self.one]
        let r = shape(try await helper.mcp([line(1, "glide_steps", ["steps": steps])], socket: s.path, answers: 1)[0])
        XCTAssertEqual((r.data["steps"] as? [[String: Any]])?.map { $0["state"] as? String }, ["refused", "yours", "waiting"]); XCTAssertEqual(s.fast.prompts.count, 0); XCTAssertEqual(s.desk.performed, [])
    }
    func testBadStepsAndNoAppAreSaidClearly() async throws {
        let s = Site(); defer { s.end() }
        let off = shape(try await helper.mcp([line(1, "glide_steps", ["steps": [Self.one]])], socket: s.path, answers: 1)[0]); XCTAssertTrue(off.error); XCTAssertEqual(off.data["state"] as? String, "closed"); XCTAssertTrue(off.text.contains("nothing was done"))
        try s.bridge.start()
        for bad: [String: Any] in [["steps": []], [:], ["steps": [["place": "x"]]], ["steps": [["title": "x", "values": [["name": "a"]]]]], ["steps": [["title": "x", "command": "a\nb"]]], ["steps": Array(repeating: Self.one, count: 21)]] {
            let r = shape(try await helper.mcp([line(1, "glide_steps", bad)], socket: s.path, answers: 1)[0]); XCTAssertTrue(r.error, "\(bad)"); XCTAssertNotNil(r.data["state"]) }
        XCTAssertEqual(s.fast.prompts.count, 0)
        let pic = shape(try await helper.mcp([line(1, "glide_look", ["app": "Chrome", "picture": true])], socket: s.path, answers: 1)[0]); XCTAssertTrue(pic.text.contains("No picture")); XCTAssertFalse(pic.error)
    }
    func testAnotherChatCannotAnswer() async throws {
        let s = Site(Array(repeating: "ask|Which account?", count: 3)); defer { s.end() }; try s.bridge.start()
        let q = await helper.call(s.path, ["op": "steps", "client": "one", "steps": [Self.one]]); XCTAssertEqual((q?["data"] as? [String: Any] ?? q)?["state"] as? String, "needs_answer", "\(q ?? [:])")
        let a = await helper.call(s.path, ["op": "answer", "client": "two", "answer": "go on"]); XCTAssertNil(a?["steps"])
    }
    /// The answer has the shape that was promised. Only what this schema uses is checked.
    func testAnswersFitTheirSchema() async throws {
        let s = Site(); defer { s.end() }; try s.bridge.start()
        let all = try await helper.mcp([#"{"jsonrpc":"2.0","id":0,"method":"tools/list"}"#], socket: s.path, answers: 1), tools = (all[0]["result"] as? [String: Any])?["tools"] as? [[String: Any]] ?? [], schema = tools.first { $0["name"] as? String == "glide_steps" }?["outputSchema"] as? [String: Any]
        let r = shape(try await helper.mcp([line(1, "glide_steps", ["steps": [Self.one]])], socket: s.path, answers: 1)[0])
        func fits(_ v: Any, _ s: [String: Any], _ at: String) { switch s["type"] as? String {
            case "object": guard let o = v as? [String: Any], let p = s["properties"] as? [String: [String: Any]] else { return XCTFail(at) }; for n in s["required"] as? [String] ?? [] { XCTAssertNotNil(o[n], at + "." + n) }; for (k, x) in o { if let q = p[k] { fits(x, q, at + "." + k) } else { XCTFail("\(at).\(k) is not promised") } }
            case "array": guard let a = v as? [Any], let i = s["items"] as? [String: Any] else { return XCTFail(at) }; a.forEach { fits($0, i, at + "[]") }
            case "string": guard let t = v as? String else { return XCTFail(at) }; if let e = s["enum"] as? [String] { XCTAssertTrue(e.contains(t), "\(at) \(t)") }
            case "integer": XCTAssertTrue(v is NSNumber, at)
            default: XCTFail(at) } }
        fits(r.data, try XCTUnwrap(schema), "answer")
    }
}
