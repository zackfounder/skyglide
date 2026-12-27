import XCTest
import GlideKit
@testable import GlideBrain

/// What a second reader found in the sheet beside: orders taken for a lesson, numbers nobody read, and work that went on after it was not wanted.
final class BesideReviewTests: XCTestCase {
    private typealias Bench = BesideTests.Bench
    private let title = #"{"t":"title","text":"Save, then send","sub":"Saving first keeps a copy."}"#

    func testOrdinaryOrdersAreNotTakenForALesson() {
        for s in ["Show Safari on my screen", "Show me the weather on my screen", "Show the calculator on this screen", "Describe my app in an email to Paul", "Explain this chart in an email to Lea", "Explain this table in a reply to Tom", "Explain this chart and send it to Lea",
                  "Mark the email as read on my screen", "Explique ce graphique dans un mail à Léa", "Explique ce tableau et envoie-le à Léa", "Montre la météo sur mon écran", "Marque le message comme lu sur mon écran"] { XCTAssertEqual(Beside.wanted(s), .no, s) }
        for s in ["Show me on my screen what matters", "Show it on my screen", "Show me what matters on my screen", "Explain this app", "Explain this table in the document", "Montre-moi sur mon écran ce qui compte", "Montre-le sur mon écran", "Explique le tableau de cette fenêtre", "Mark the total on my screen"] { XCTAssertNotEqual(Beside.wanted(s), .no, s) }
    }

    private func check(_ text: String) -> SheetCheck { SheetCheck(Snapshot(app: AppRef(name: "Sheets", bundleID: "test.s", pid: 4), window: "Growth", elements: [], text: text), request: "Explain this chart", marks: [ScreenMark(number: 1, label: "Best", rect: .zero)], french: false) }
    func testNumbersGluedToLettersAreCheckedToo() {
        let n = ReadNumbers("Jan 42\nQ3 97"); XCTAssertFalse(n.holds("It grew 5x")); XCTAssertFalse(n.holds("Up 98ms")); XCTAssertTrue(n.holds("Best in Q3")); XCTAssertTrue(n.holds("A 3D view")); XCTAssertTrue(n.holds("No figures"))
    }
    func testALossIsNotDrawnAsAGain() {
        let n = ReadNumbers("Jan -42\nFeb (7)\nMar 3-9"); XCTAssertTrue(n.has(-42)); XCTAssertFalse(n.has(42)); XCTAssertTrue(n.has(7)); XCTAssertTrue(n.has(-7)); XCTAssertTrue(n.has(9)); XCTAssertTrue(n.holds("It fell by 42"))
    }
    func testNothingUnreadSlipsIntoAPicture() throws {
        let page = "Jan\n42\nFeb\n58\nMar\n97"
        var c = check(page); let out = try XCTUnwrap(c.pass(#"{"t":"chart","kind":"bar","title":"March leads","unit":"million","x":["Jan","Feb","Mar"],"series":[{"name":"New, up 300%","y":[42,58,97]}],"mark":{"value":58,"label":"Goal 120"},"extra":"999"}"#))
        for bad in ["million", "300", "120", "999"] { XCTAssertFalse(out.contains(bad), bad) }
        var t = check("Paris 12\nLyon 7"); XCTAssertNil(t.pass(#"{"t":"table","head":["","Up 400%"],"rows":[["Paris","12"]]}"#))
        var f = check(page); XCTAssertFalse(f.pass(#"{"t":"flow","nodes":[{"id":"a","label":"A"},{"id":"b","label":"B"}],"links":[["a","b","500 times"]]}"#)?.contains("500") ?? false)
        var u = check("Share\nJan 42%\nFeb 58%"); XCTAssertTrue(u.pass(#"{"t":"chart","kind":"bar","unit":"%","x":["Jan","Feb"],"series":[{"name":"Share","y":[42,58]}]}"#)?.contains(#""unit":"%""#) ?? false)
    }

    func testAClosedSheetIsNotWrittenOn() async {
        let b = Bench([.say("show|e2|Save\ndone|Here")], [.slow(Array(repeating: title + "\n", count: 40), ms: 50)]); b.sheet.closed = true
        let t = nowMs(), o = await b.ask("Show me how to save"); XCTAssertEqual(o.kind, .done); XCTAssertLessThan(nowMs() - t, 900, "nobody waits for a sheet that is not there"); XCTAssertTrue(b.strong.prompts.isEmpty, "and nothing is paid for")
    }
    func testAFailedTaskDoesNotWaitForItsSheet() async {
        // The sheet is still opening when the task fails, so there is no turn yet that could be interrupted.
        let b = Bench([.say("show|e2|Save\nwait|"), .fail("no"), .fail("no")], [.slow(Array(repeating: title + "\n", count: 60), ms: 50)]); b.sheet.openMs = 700; b.world.onLook = nil
        let run = Task { await b.ask("Show me how to save") }; let up = await until { b.sheet.log.contains { $0.hasPrefix("beside") } }; XCTAssertTrue(up); b.world.lock.withLock { b.world.text["Letter"] = "Dear Lea, hello" }
        let t = nowMs(), o = await run.value; XCTAssertEqual(o.kind, .needsHelp); XCTAssertLessThan(nowMs() - t, 2500); XCTAssertEqual(b.sheet.log.last, "away")
    }
    func testTheSheetIsToldWhichAppItExplains() async {
        let b = Bench([.say("show|e2|Save\ndone|Here")], [.say(title)]); _ = await b.ask("Show me how to save"); XCTAssertEqual(b.sheet.homes.first, b.world.ref("Letter").pid)
        // The user has gone to another app before the sheet opens: nothing opens over it.
        let q = Bench([.say("show|e2|Save\ndone|Here")], [.say(title)]); q.desk.onMark { q.world.front = "Page"; q.gate.blocked = ["Page"] }; _ = await q.ask("Show me how to save"); XCTAssertFalse(q.sheet.log.contains { $0.hasPrefix("begin") })
    }
}
