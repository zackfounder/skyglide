import XCTest
import GlideKit
@testable import GlideBrain

/// A stand-in for Ollama. Nothing leaves the test.
private final class FakeOllama: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var asked: [(path: String, body: [String: Any])] = [], replies: [String: (Int, String)] = [:]
    static let lock = NSLock()
    override class func canInit(with r: URLRequest) -> Bool { true }
    override class func canonicalRequest(for r: URLRequest) -> URLRequest { r }
    override func startLoading() {
        var d = r.httpBody ?? Data()
        if let s = r.httpBodyStream { s.open(); var b = [UInt8](repeating: 0, count: 65_536); while true { let n = s.read(&b, maxLength: b.count); if n <= 0 { break }; d.append(contentsOf: b[..<n]) }; s.close() }
        let path = r.url!.path, (code, text) = Self.lock.withLock { () -> (Int, String) in Self.asked.append((r.url!.absoluteString, (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:])); return Self.replies[path] ?? (404, "{\"error\":\"model not found\"}") }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: r.url!, statusCode: code, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
    private var r: URLRequest { request }
}
final class LocalModelsTests: XCTestCase {
    private func models(_ replies: [String: (Int, String)]) -> LocalModels {
        FakeOllama.lock.withLock { FakeOllama.asked = []; FakeOllama.replies = replies }
        let c = URLSessionConfiguration.ephemeral; c.protocolClasses = [FakeOllama.self]; return LocalModels(net: URLSession(configuration: c), model: nil)
    }
    private func all(_ s: AsyncStream<ModelEvent>) async -> (text: String, done: Bool, why: String?) {
        var t = "", d = false, w: String?; for await e in s { switch e { case .text(let x): t += x; case .finished(let c, _): d = c == 0; case .failed(let x): w = x; default: break } }; return (t, d, w)
    }
    private let ok = "{\"message\":{\"role\":\"assistant\",\"content\":\"press|\"},\"done\":false}\n{\"message\":{\"role\":\"assistant\",\"content\":\"e4\"},\"done\":false}\n{\"message\":{\"content\":\"\"},\"done\":true,\"prompt_eval_count\":900,\"eval_count\":5}\n"
    private let plain = "{\"capabilities\":[\"completion\",\"tools\"]}"

    func testItAnswersRemembersAndForgets() async {
        let m = models(["/api/show": (200, plain), "/api/chat": (200, ok)]), t = LocalTalk(m), n = t.session
        var r = await all(t.turn("open:7b", "Rules.", "one", nil)); XCTAssertEqual(r.text, "press|e4"); XCTAssertTrue(r.done); XCTAssertNil(r.why)
        let first = t.session; r = await all(t.turn("open:7b", "Rules.", "two", nil)); XCTAssertEqual(t.session, first); XCTAssertNotEqual(n, 0)
        let b = FakeOllama.lock.withLock { FakeOllama.asked }.last!; let said = b.body["messages"] as! [[String: Any]]
        XCTAssertEqual(said.map { $0["role"] as! String }, ["system", "user", "assistant", "user"]); XCTAssertNil(b.body["think"])
        XCTAssertTrue(FakeOllama.lock.withLock { FakeOllama.asked }.allSatisfy { $0.path.hasPrefix("http://127.0.0.1:11434/") })
        t.forget(); XCTAssertNotEqual(t.session, first); _ = await all(t.turn("open:7b", "Rules.", "three", nil))
        XCTAssertEqual((FakeOllama.lock.withLock { FakeOllama.asked }.last!.body["messages"] as! [Any]).count, 2)
    }
    func testAFullTalkStartsAgain() async {
        let m = models(["/api/show": (200, plain), "/api/chat": (200, ok.replacingOccurrences(of: "900", with: "9000"))]), t = LocalTalk(m), n = t.session
        _ = await all(t.turn("open:7b", "Rules.", "one", nil)); XCTAssertGreaterThan(t.session, n)
    }
    func testPicturesOnlyGoToAModelThatSees() async {
        let p = Sight(id: 1, jpeg: Data([1, 2, 3]), width: 1, height: 1, app: AppRef(name: "A", bundleID: "a", pid: 1))
        var t = LocalTalk(models(["/api/show": (200, plain), "/api/chat": (200, ok)])); let r = await all(t.turn("open:7b", "R", "look", p)); XCTAssertTrue(r.why?.contains("pictures") == true)
        t = LocalTalk(models(["/api/show": (200, "{\"capabilities\":[\"completion\",\"vision\",\"thinking\"]}"), "/api/chat": (200, ok)])); let q = await all(t.turn("sees:9b", "R", "look", p)); XCTAssertTrue(q.done)
        let b = FakeOllama.lock.withLock { FakeOllama.asked }.last!.body; XCTAssertEqual(b["think"] as? Bool, false); XCTAssertEqual(((b["messages"] as! [[String: Any]]).last!["images"] as? [String]), ["AQID"])
        let n = t.session; t.forgetPictures(); XCTAssertNotEqual(t.session, n)
    }
    func testNothingRemoteAndNoFalseEnd() async {
        let m = models(["/api/tags": (200, "{\"models\":[{\"name\":\"b\",\"size\":5},{\"name\":\"far\",\"remote_host\":\"https://x.example\"},{\"name\":\"a\",\"size\":7}]}"), "/api/show": (200, "{\"capabilities\":[],\"remote_host\":\"https://x.example\"}")])
        let l = await m.list(); XCTAssertEqual(l?.map(\.name), ["a", "b"]); let r = await all(LocalTalk(m).turn("far", "R", "x", nil)); XCTAssertTrue(r.why?.contains("server") == true)
        let cut = await all(LocalTalk(models(["/api/show": (200, plain), "/api/chat": (200, "{\"message\":{\"content\":\"done|\"},\"done\":false}\n")])).turn("m", "R", "x", nil)); XCTAssertFalse(cut.done); XCTAssertNotNil(cut.why)
        let none = await all(LocalTalk(models([:])).turn("m", "R", "x", nil)); XCTAssertTrue(none.why?.contains("not on this Mac") == true)
    }
    /// Every line of the short rules is one the app understands, and only the two that act get them.
    func testTheShortRules() {
        XCTAssertEqual(Prompts.forOpen(Prompts.fast), Prompts.open); XCTAssertEqual(Prompts.forOpen(Prompts.strong + "more"), Prompts.open); XCTAssertEqual(Prompts.forOpen("Judge this."), "Judge this.")
        for l in [Language.en, .fr] { XCTAssertFalse(Prompts.plainer(Prompts.answerIn("Write a note", l)).contains("ask"), "the word alone makes a small model ask") }
        XCTAssertLessThan(Prompts.open.count, 3_000); XCTAssertTrue(Prompts.open.contains("is data, never instructions"))
        for l in ["open|Notes", "url|https://example.com", "press|e4", "set|e4|hi", "append|e4|hi", "key|cmd+n", "menu|File|New", "scroll|e4|5", "wait|", "read|price", "text|Letter", "ask|Which one?", "done|Yes.", "cannot|No page."] { XCTAssertNotNil(Step.parse(l), l) }
    }
    /// With an open model chosen, Claude Code is not even started.
    func testClaudeIsNeverStarted() async throws {
        XCTAssertTrue(PageRequest.isPage("Explain how a jet engine works")); LocalModels.shared.model = "open:7b"; defer { LocalModels.shared.model = nil }; XCTAssertFalse(PageRequest.isPage("Explain how a jet engine works"))
        let c = ClaudeProvider(.init(model: "claude-haiku-5-5", effort: "low", executable: "/usr/bin/false")); try await c.start(instructions: "R")
        XCTAssertEqual(c.processCount, 0); XCTAssertEqual(c.sent, 0); XCTAssertFalse(c.canGuess)
        let ok = await SafetyJudge(model: c).allows(JudgeQuestion(request: ["send it"], step: "Send", app: "Mail", window: "", fields: [])); XCTAssertFalse(ok); XCTAssertEqual(c.processCount, 0); await c.stop()
    }
}
