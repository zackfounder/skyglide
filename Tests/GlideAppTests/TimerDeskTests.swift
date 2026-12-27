import GlideBrain
import GlideKit
import XCTest
@testable import Glide

/// The way from "it is due" to the card and the menu bar. No window and no sound.
@MainActor final class TimerDeskTests: XCTestCase {
    final class Quiet: TimerRinging, @unchecked Sendable { func ring(forAWhile: Bool) {}; func hush() {} }
    func until(_ f: @escaping () -> Bool) async { var n = 0; while !f(), n < 500 { n += 1; try? await Task.sleep(for: .milliseconds(10)) } }

    func testACardWaitsForAnOpenQuestionAndItsButtonsWork() async {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("desk-\(UUID())/timers.json"); defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let desk = TimerDesk(center: TimerCenter(file: file, ringer: Quiet()), language: .en)
        var shown: [GlideState] = [], bar: [String?] = [], said: [String] = [], busy = true
        desk.show = { shown.append($0) }; desk.menuBar = { bar.append($0) }; desk.busy = { busy }; desk.speak = { t, _ in said.append(t) }; desk.start()
        XCTAssertFalse(desk.took("Got it"), "no card, so not ours")
        let a = await desk.skill.answer(Request(text: "set a timer for 1 second for the tea", origin: .typed)); XCTAssertEqual(a?.text, "Tea timer set for 1 second.")
        await until { bar.contains("0:01") }; XCTAssertEqual(desk.board.rows.first?.title, "Tea")
        await until { !said.isEmpty }; XCTAssertEqual(said, ["Tea: time’s up"]); XCTAssertTrue(shown.isEmpty, "an open question stays"); await until { bar.last == .some(nil) }; XCTAssertEqual(bar.last, .some(nil))
        busy = false; desk.tick(); XCTAssertEqual(shown, [.needsHelp(title: "Tea: time’s up", detail: "", options: ["Snooze 5 minutes", "Got it"])])
        XCTAssertFalse(desk.took("Something else")); XCTAssertTrue(desk.took("Snooze 5 minutes")); XCTAssertEqual(shown.last, .done("Tea timer set for 5 minutes.", canUndo: false, costUSD: 0)); XCTAssertEqual(desk.center.items.count, 1); XCTAssertFalse(desk.took("Snooze 5 minutes"), "once")
        desk.center.stop()
    }
}
