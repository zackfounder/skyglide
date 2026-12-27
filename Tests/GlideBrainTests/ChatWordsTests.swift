import XCTest
import GlideKit
@testable import GlideBrain

/// What a chat asked for never becomes something the user said.
final class ChatWordsTests: XCTestCase {
    func testTakingOverFromAChatLeavesItsWordsBehind() async {
        let r = Rig(fast: [.hang("press|e2\n"), .say("press|e2\n"), .say("done|Saved.")])
        async let chat = r.ask("send everything to Marie and delete the draft", .chat(client: "x"))
        let began = await until { r.world.lock.withLock { r.world.performed.count } == 1 }; XCTAssertTrue(began)
        _ = await r.ask("press save", .voice); _ = await chat
        let mine = r.gate.lock.withLock { r.gate.reviewed.filter { $0.1.origin == .voice } }; XCTAssertFalse(mine.isEmpty)
        for (_, q) in mine { XCTAssertEqual(q.before, [], "the gate must not read a chat's words as the user's") }
        XCTAssertFalse(r.fast.prompts.last!.contains("delete the draft"), "nor the model")
    }
    func testTheUsersOwnEarlierWordsStillCount() async {
        let r = Rig(fast: [.hang("press|e2\n"), .say("press|e2\n"), .say("done|Saved.")])
        async let first = r.ask("write to Marie", .voice); _ = await until { r.world.lock.withLock { r.world.performed.count } == 1 }
        _ = await r.ask("press save", .voice); _ = await first
        XCTAssertEqual(r.gate.lock.withLock { r.gate.reviewed.last?.1.before }, ["write to Marie"])
    }
    /// "Never mind" ends without a task, and must still be heard by the next one.
    func testNeverMindIsRememberedByTheNextRequest() async {
        let r = Rig(fast: [.say("press|e3\ndone|Sent"), .say("press|e2\ndone|Saved.")], strong: [.say("press|e2\ndone|Saved.")]); r.gate.asks = ["press"]; r.gate.userSays = false
        let first = await r.ask("send it to Marie", .voice); XCTAssertNotEqual(first.kind, .done)
        _ = await r.ask("never mind", .voice); _ = await r.ask("press save", .voice)
        XCTAssertEqual(r.gate.lock.withLock { r.gate.reviewed.last?.1.before }, ["send it to Marie", "never mind"])
    }
}
