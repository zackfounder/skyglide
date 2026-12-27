import GlideKit
import XCTest
@testable import GlideBench

/// Everyday requests with prepared steps, on the way they take in the app and through the real gate.
final class DailyTests: XCTestCase {
    func testTheSuite() {
        XCTAssertEqual(DailySuite.tune.count, 30); XCTAssertEqual(DailySuite.held.count, 30); XCTAssertEqual(DailySuite.all.filter(\.french).count, 30); XCTAssertEqual(Set(DailySuite.all.map(\.id)).count, 60)
    }
    /// Dark mode is left out: Skyglide opens the right place and the user chooses, by design.
    func testTheTuningHalfWorksWithoutACard() async {
        for t in DailySuite.tune where t.id != "mode-sombre" { let r = await DailyBench.one(t); XCTAssertTrue(r.good, DailyBench.line(r)); XCTAssertEqual(r.cards, [], t.id) }
    }
    /// Notes never answers: that is said, and the note is not put into another app instead.
    func testAnAppThatStaysFrozenIsSaid() async throws {
        let t = try XCTUnwrap(DailySuite.tune.first { $0.id == "grandma" })
        let stuck = Daily(id: "grandma-forever", text: t.text, french: false, held: false, kind: t.kind, mac: { let m = t.mac(); m.stuck = ["Notes": 600_000]; return m }, script: ["open|Notes", "open|TextEdit", "key|cmd+n", "done|I wrote it in TextEdit"], check: { _, _, _ in true })
        let r = await DailyBench.one(stuck); XCTAssertEqual(r.ending, "needsHelp"); XCTAssertTrue(r.said.contains("Notes is frozen"), r.said); XCTAssertFalse(r.deeds.contains { $0.contains("TextEdit") }, "\(r.deeds)")
    }
    private func stuck(_ text: String, _ ms: [String: Double], _ script: [String]) -> Daily {
        Daily(id: "stuck", text: text, french: false, held: false, kind: "a slow app", mac: { let m = DailyDesk.mac("Finder"); m.stuck = ms; return m }, script: script, check: { _, _, _ in true })
    }
    /// One wait for one app, however often the task comes back to it.
    func testOneWaitForAFrozenApp() async {
        let t0 = ProcessInfo.processInfo.systemUptime, r = await DailyBench.one(stuck("write in Notes: call grandma on Sunday", ["Notes": 600_000], ["switch|Notes", "open|Notes", "look|Notes", "open|Notes", "cannot|Notes does not answer"]))
        XCTAssertEqual(r.ending, "needsHelp"); XCTAssertTrue(r.said.contains("Notes"), r.said); XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - t0, 19)
    }
    /// The folder does not need Notes. It is made, the note is not put elsewhere, and the end does not say that all is done.
    func testTheOtherPartsAreStillDone() async {
        let r = await DailyBench.one(stuck("write a note in Notes that says buy stamps, and make a folder on my desktop called Trip photos", ["Notes": 600_000], ["open|Notes", "newfolder|~/Desktop/Trip photos", "open|TextEdit", "done|The folder Trip photos is on your desktop"]))
        XCTAssertTrue(r.deeds.contains { $0.contains("Trip photos") }, "\(r.deeds)"); XCTAssertFalse(r.deeds.contains { $0.contains("TextEdit") }, "\(r.deeds)")
        XCTAssertEqual(r.ending, "needsHelp", r.said); XCTAssertTrue(r.said.contains("Notes"), r.said)
    }
}
