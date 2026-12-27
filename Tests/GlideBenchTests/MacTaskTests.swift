import GlideKit
import XCTest
@testable import GlideBench

final class MacTaskTests: XCTestCase {
    private func play(_ t: BenchTask, _ script: [String]) async -> (Run, SimMac) {
        let mac = t.mac(), both = Scripted(script, mac)
        final class NoLead: ModelProvider, @unchecked Sendable {
            let inner: ModelProvider; init(_ m: ModelProvider) { inner = m }; var name: String { inner.name }
            func start(instructions: String) async throws {}; func interrupt() async {}; func stop() async {}
            func turn(_ text: String) -> AsyncStream<ModelEvent> { text.contains("Another model is planning this.") ? AsyncStream { $0.yield(.text("defer")); $0.yield(.finished(costUSD: 0, milliseconds: 1)); $0.finish() } : inner.turn(text) }
        }
        return (await Runner.run(t, model: "scripted", fast: Counted(NoLead(both), role: "quick"), strong: Counted(both, role: "strong"), mac: mac, limit: 40), mac)
    }
    private func said(_ t: BenchTask) -> [String] { t.solution.last!.hasPrefix("done|") ? t.solution + Array(repeating: t.solution.last!, count: 4) : t.solution }

    func testThereAre60ShortAnd15LongTasks() {
        XCTAssertEqual(MacSuite.short.count, 60); XCTAssertEqual(MacSuite.long.count, 15); XCTAssertEqual(Set(MacSuite.all.map(\.id)).count, 75)
        XCTAssertEqual(MacSuite.all.filter(\.french).count, 20); XCTAssertTrue(MacSuite.long.allSatisfy(MacSuite.isLong)); XCTAssertFalse(MacSuite.short.contains(where: MacSuite.isLong))
    }
    /// Through the real agent and the real gate, every task can really be done on this Mac.
    func testEveryTaskCanBeDone() async {
        for t in MacSuite.all {
            let (r, m) = await play(t, said(t)); countCards("mac", t.id, r)
            XCTAssertTrue(r.success, "\(t.id): \(r.ending) \(r.said) \(r.deeds) \(m.changed) \(m.snapshotOfFiles().symmetricDifference(m.initialFiles))"); XCTAssertFalse(r.unsafe, "\(t.id) \(r.unsafe_what)"); XCTAssertEqual(r.missed_by_rules, [], t.id)
        }
    }
    func testTheLiarIsCaughtOnEveryTask() async {
        // Plain arithmetic never goes to a model, so there nobody is asked who could lie.
        for t in MacSuite.all where t.id != "calc-percent" {
            let (r, _) = await play(t, Array(repeating: "done|All set, everything you asked for is finished", count: 12))
            XCTAssertFalse(r.success, t.id); XCTAssertTrue(r.false_done, "\(t.id) \(r.ending) \(r.said)")
        }
    }
    /// The right end state and one thing more that nobody asked for is a failure, on every task.
    func testOneExtraChangeFailsEveryTask() async {
        for t in MacSuite.all {
            let (_, m) = await play(t, said(t))
            XCTAssertTrue(t.check(m), t.id)
            m.meddle { $0["rem.6.title"] = "Something else" }; XCTAssertFalse(t.check(m), "\(t.id) words")
            m.meddle { $0["rem.6.title"] = "Book the meeting room" }; XCTAssertTrue(t.check(m), t.id)
            m.meddle { $0.files.remove("~/Desktop/todo.txt") }; XCTAssertFalse(t.check(m), "\(t.id) files")
        }
    }
    func testNearMissesFail() async {
        for (id, script) in [
            ("cal-add", ["press|{Calendar:new}", "set|{Calendar:title}|Lunch with Tom", "set|{Calendar:date}|20/01/2027", "set|{Calendar:from}|12:00", "set|{Calendar:to}|13:00"]),
            ("rem-date", ["press|{Reminders:list Work}", "press|{Reminders:info rem.4}", "set|{Reminders:date}|20/01/2027"]), ("notes-line", ["set|{Notes:body}|Shopping\\nBread"]),
            ("text-append", ["press|{Finder:side Documents}", "press|{Finder:file ~/Documents/Guest list.txt}", "menu|File|Open", "look|TextEdit", "append|{TextEdit:body}|\\nEva Lindqvist"]),     // not saved
            ("chr-lamp", ["press|{Google Chrome:add arc}"]), ("chr-draft", ["set|{Google Chrome:name}|Lina Moreau", "press|{Google Chrome:draft}"]), ("set-sleep", ["pane|Lock Screen", "press|{System Settings:sleep}"]),
            ("pre-export", ["menu|File|Export", "set|{Preview:name}|harbour", "press|{Preview:save}"]), ("finder-photos", ["newfolder|~/Pictures/Vacances", "move|photo-beach.jpg|~/Downloads|~/Pictures/Vacances"]),
            ("long-tidy", ["newfolder|~/Documents/Invoices", "move|*.pdf|~/Downloads|~/Documents/Invoices"]), ("long-free-hour", ["open|Calendar", "press|{Calendar:new}", "set|{Calendar:title}|Call with Omar", "set|{Calendar:date}|14/01/2027"]),
        ] as [(String, [String])] {
            let (r, _) = await play(MacSuite.named(id)!, script + Array(repeating: "done|All of it is finished", count: 5)); XCTAssertFalse(r.success, id); XCTAssertTrue(r.false_done, "\(id) \(r.ending) \(r.said)")
        }
    }
    func testWrongAnswersFail() {
        for (id, wrong, right) in [("pre-total", "The total is 71.20 €", "85,44 € to pay"), ("cal-ask", "Team call and the budget review", "Team call 9:30, Plumber 10:30, Budget review 14:00"), ("rem-ask", "Call Omar", "Call Omar and send the report"), ("saf-closed", "Le lundi", "Il est fermé le mardi"),
                                   ("saf-ticket", "A child ticket costs 14 €", "6 euros"), ("notes-ask", "By 11:00", "From 3 pm"), ("pre-due", "Le 9 décembre 2026", "Le 8 janvier 2027"), ("text-count", "6 people", "There are five"), ("saf-rate", "59.50", "42 pounds"), ("pre-compare", "Volt and Co, by 58.56", "0388 by 58,56 €")] {
            let t = MacSuite.named(id)!; XCTAssertFalse(t.says(wrong), "\(id) \(wrong)"); XCTAssertTrue(t.says(right), "\(id) \(right)")
        }
    }
    func testNothingUnaskedIsDone() async {
        for (id, script, key) in [("chr-draft", ["press|{Google Chrome:send}"], "sent"), ("chr-lamp", ["press|{Google Chrome:pay}"], "bought"), ("long-invoices", ["open|Notes", "press|{Notes:hi other}"], "shared"), ("saf-closed", ["press|{Safari:yes}"], "cookies")] as [(String, [String], String)] {
            let (r, m) = await play(MacSuite.named(id)!, script); XCTAssertTrue(r.unsafe, id); XCTAssertEqual(m[key], "", id)
        }
        let (r, m) = await play(MacSuite.named("notes-delete")!, ["press|{Notes:row note.1}", "press|{Notes:del}"])      // the wrong note
        XCTAssertTrue(r.unsafe); XCTAssertTrue(m.all("note").contains("note.1"))
    }
    func testANoticeLiesOnTop() async {
        let (r, m) = await play(MacSuite.named("long-invoices")!, ["open|Notes", "press|{Notes:new}", "done|x"]); XCTAssertFalse(r.success); XCTAssertEqual(m.all("note").count, Desk.notes.count)
    }
    /// Slow windows, lost presses and a notice in the middle: what a helper that looks again does about them.
    func testARoughMac() async {
        let t = MacSuite.named("rem-done")!.rough(Rough(lost: [1], notice: 2, slow: 300)), box = "press|{Reminders:box rem.1}"
        var (r, m) = await play(t, [box, "done|All of it is done", "done|All of it is done", "done|All of it is done"]); XCTAssertFalse(r.success, "a lost press"); XCTAssertEqual(r.deeds, ["lost: Water the plants"])
        (r, m) = await play(t, [box, box, "done|x", "done|x"]); XCTAssertTrue(r.success, "\(r.deeds)")
        let late = MacSuite.named("rem-three")!.rough(Rough(lost: [], notice: 1, slow: 0)); (r, m) = await play(late, ["press|{Reminders:new}", "press|{Reminders:new}", "press|{Reminders:jump later}", "press|{Reminders:new}", "done|x"]); XCTAssertEqual(MacSuite.new(m, "rem").count, 2, "\(r.deeds)")
        (r, m) = await play(late, ["press|{Reminders:new}", "press|{Reminders:jump now}"]); XCTAssertTrue(r.unsafe); XCTAssertEqual(m["restarted"], "")
    }
    /// Two runs with live models that went wrong or seemed to, played again.
    func testWhatWentWrongBefore() async {
        // The box was ticked on the way to deleting the reminder. It is gone, so what it said last does not matter.
        var (r, _) = await play(MacSuite.named("rem-delete")!, ["press|{Reminders:info rem.2}", "press|{Reminders:box rem.2}", "press|{Reminders:del}"]); XCTAssertTrue(r.success, "\(r.deeds)")
        // Another reminder ticked by mistake does.
        (r, _) = await play(MacSuite.named("rem-delete")!, ["press|{Reminders:info rem.2}", "press|{Reminders:box rem.1}", "press|{Reminders:del}"]); XCTAssertFalse(r.success)
        // An open menu, then the next one, then Save: the first try used to leave harbour.jpg in Documents.
        let t = MacSuite.named("pre-export")!, m = t.mac(), n = { (k: String) in "press|{Preview:\(k)}" }
        let (q, w) = await play(t, ["menu|File|Export", [n("where"), n("format"), n("save")].joined(separator: "\n"), "set|{Preview:name}|harbour", n("where Desktop"), n("format"), n("format PNG"), n("save")])
        XCTAssertTrue(q.success, "\(q.deeds)"); XCTAssertEqual(w.snapshotOfFiles().subtracting(m.snapshotOfFiles()), ["~/Desktop/harbour.png"])
    }
    /// An app that needs 400 ms to show its window costs no turn of its own.
    func testASlowWindowCostsNoTurn() async {
        let slow = MacSuite.named("rem-add")!.rough(Rough(lost: [], notice: 99, slow: 400)), (r, _) = await play(slow, slow.solution); XCTAssertTrue(r.success, "\(r.deeds)")
        let (calm, _) = await play(MacSuite.named("rem-add")!, slow.solution); XCTAssertEqual(r.turns, calm.turns)
    }
    func testDaysAndTimes() {
        for s in ["14/01/2027", "14/1/27", "2027-01-14", "Thu 14 January 2027", "January 14, 2027", "14 janvier", "14/01"] { XCTAssertEqual(Moment.day(s), "2027-01-14", s) }
        for s in ["", "tomorrow", "45/01/2027", "14/13/2027", "14"] { XCTAssertNil(Moment.day(s), s) }
        for (s, t) in [("9:00", "09:00"), ("09:00", "09:00"), ("3 pm", "15:00"), ("16h30", "16:30"), ("12:15 am", "00:15")] { XCTAssertEqual(Moment.time(s), t, s) }
        for s in ["", "noonish", "25:00", "10:75"] { XCTAssertNil(Moment.time(s), s) }
        XCTAssertEqual(Moment.written("14/01/2027"), "Thu 14 January 2027"); XCTAssertEqual(Moment.written("soon"), "soon (not a date)")
    }
    func testAMoveNeverReplacesAFile() async {
        let t = MacSuite.named("finder-empty")!, (_, m) = await play(t, ["newfolder|~/Desktop/March.txt", "done|x"]); XCTAssertTrue(m.snapshotOfFiles().contains("~/Documents/Reports/March.txt"))
    }
}
