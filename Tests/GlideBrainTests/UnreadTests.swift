@_spi(GlideSafety) import GlideKit
import XCTest
@testable import GlideBrain

/// A form is never sent while a date in it could not be read back.
final class UnreadTests: XCTestCase {
    private let day = ScreenElement(id: 50, role: "date", label: "Day", value: "", isWeb: true), go = ScreenElement(id: 51, role: "AXButton", label: "Submit", isWeb: true), open = ScreenElement(id: 52, role: "AXButton", label: "Open calendar", isWeb: true)
    private func snap(_ v: String) -> Snapshot { Snapshot(app: AppRef(name: "P", bundleID: "p", pid: 1), window: "", elements: [ScreenElement(id: 50, role: "date", label: "Day", value: v, isWeb: true), go, open], text: "") }

    func testSubmitWaitsForTheDate() async {
        let bad: [FakeModel.Reply] = [.say("set|50|2012-10-09\npress|51"), .say("press|51"), .say("key|return"), .say("cannot|The date did not stay in the field, so nothing was submitted.")]
        let r = Rig(fast: bad, strong: bad); r.world.failing = ["setText"]; r.world.added = [day, go, open]; r.world.web = true
        let o = await r.ask("Enter 9 October 2012 as the date and hit submit")
        XCTAssertFalse(r.world.performed.contains { if case .press(51) = $0 { return true }; if case .key = $0 { return true }; return false }, "\(r.world.performed)"); XCTAssertNotEqual(o.kind, .done, "\(o)")
    }
    func testSubmitGoesOnceTheDateIsThere() async {
        let r = Rig(fast: [.say("set|50|2012-10-09\npress|51\ndone|Submitted"), .say("done|Submitted")], strong: [.say("done|Submitted")]); r.world.added = [day, go, open]; r.world.web = true
        _ = await r.ask("Enter 9 October 2012 as the date and hit submit"); XCTAssertTrue(r.world.performed.contains(.press(element: 51)), "\(r.world.performed)")
    }
    func testWhatCountsAsSending() {
        let s = snap("")
        XCTAssertTrue(Unread.isSending(.press(element: 51), on: s)); XCTAssertTrue(Unread.isSending(.key("return"), on: s)); XCTAssertTrue(Unread.isSending(.point(Pointing(.tap, [.init(at: .zero)], what: "submit button")), on: s))
        XCTAssertFalse(Unread.isSending(.press(element: 52), on: s)); XCTAssertFalse(Unread.isSending(.press(element: 50), on: s)); XCTAssertFalse(Unread.isSending(.key("tab"), on: s)); XCTAssertFalse(Unread.isSending(.point(Pointing(.tap, [.init(at: .zero)], what: "9")), on: s))
    }

    // MARK: Where it counts
    private let app = AppRef(name: "P", bundleID: "p", pid: 1)
    private func date(_ id: Int, _ label: String, _ v: String, y: CGFloat = 100) -> ScreenElement { ScreenElement(id: id, role: "date", label: label, value: v, isWeb: true, frame: CGRect(x: 100, y: y, width: 120, height: 20)) }
    private func button(_ id: Int, _ label: String, _ x: CGFloat, _ y: CGFloat) -> ScreenElement { ScreenElement(id: id, role: "button", label: label, isWeb: true, frame: CGRect(x: x, y: y, width: 60, height: 20)) }
    private func page(_ e: [ScreenElement], _ address: String = "a.example/form", window: String = "Form", app: AppRef? = nil) -> Snapshot { var s = Snapshot(app: app ?? self.app, window: window, elements: e + [button(90, "Submit", 100, 600)], text: ""); s.address = address; return s }
    private func failed(_ id: Int, _ v: String, on s: Snapshot, _ all: [Unread.Entry] = []) -> [Unread.Entry] { var a = all; Unread.note(.setText(element: id, v), ok: false, on: s, in: &a); return a }
    private func isStopped(_ a: Action, _ all: [Unread.Entry], _ s: Snapshot) -> Bool { Unread.stops(a, all, on: s) != nil }

    func testItCountsOnlyOnItsPage() {
        let s = page([date(1, "Day", "")]), all = failed(1, "2027-01-31", on: s)
        XCTAssertTrue(isStopped(.press(element: 90), all, s)); XCTAssertTrue(isStopped(.key("return"), all, s))
        let away = [page([], "b.example/"), page([date(7, "Day", "")], "b.example/"), page([], "", window: "Notes", app: AppRef(name: "Notes", bundleID: "n", pid: 2)), page([date(1, "Day", "")], app: AppRef(name: "Q", bundleID: "q", pid: 3))]
        for o in away { XCTAssertFalse(isStopped(.press(element: 90), all, o), o.address); XCTAssertFalse(isStopped(.key("return"), all, o), o.address) }
        XCTAssertTrue(isStopped(.press(element: 90), all, page([])), "scrolled out of sight is not right")
        XCTAssertTrue(isStopped(.press(element: 90), all, page([date(1, "Day", "")], "a.example/form/2")), "the same field under another address")
        XCTAssertTrue(isStopped(.press(element: 90), all, page([date(8, "Day", "")])), "drawn anew"); XCTAssertFalse(isStopped(.press(element: 90), all, page([date(8, "Day", "2027-01-31")])))
        let own = page([date(1, "Day", "")], "", window: "Trip"), kept = failed(1, "2027-01-31", on: own)
        XCTAssertTrue(isStopped(.key("return"), kept, page([], "", window: "Trip - Edited"))); XCTAssertFalse(isStopped(.key("return"), kept, page([], "", window: "Search")))
    }
    func testAFailedDateDoesNotStopTheNextSite() async {
        let replies: [FakeModel.Reply] = [.say("set|50|2012-10-09"), .say("press|51"), .say("done|Sent")], r = Rig(fast: replies, strong: replies)
        r.world.failing = ["setText"]; r.world.added = [day, go]; r.world.web = true; r.world.address = "a.example/form"
        r.world.onPerform = { [w = r.world, go] a in if case .setText = a { w.lock.withLock { w.address = "b.example/"; w.added = [go] } } }
        _ = await r.ask("Enter 9 October 2012 as the date, then submit the other page"); XCTAssertTrue(r.world.performed.contains(.press(element: 51)), "\(r.world.performed)")
    }

    // MARK: The buttons of a calendar
    private var calendar: [ScreenElement] {
        let days = (1...31).map { n in button(100 + n, "\(n)", CGFloat(100 + (n - 1) % 7 * 40), CGFloat(200 + (n - 1) / 7 * 30)) }
        return days + [button(150, "Next month", 340, 170), button(151, "Next", 340, 170), button(152, "Done", 100, 360), button(153, "OK", 200, 360), button(154, "Submit", 280, 360), button(155, "Next", 100, 360), button(156, "Done", 100, 560)]
    }
    func testTheButtonsOfACalendarStayFree() {
        let s = page([date(1, "Day", "")]), all = failed(1, "2027-01-31", on: s), open = page([date(1, "Day", "")] + calendar)
        for id in [150, 151, 152, 153, 131] { XCTAssertFalse(isStopped(.press(element: id), all, open), "\(id)") }
        for w in ["next month", "the Next month button", "31"] { XCTAssertFalse(isStopped(.point(Pointing(.tap, [.init(at: CGPoint(x: 350, y: 180))], what: w)), all, open), w) }
        XCTAssertFalse(isStopped(.point(Pointing(.tap, [.init(at: CGPoint(x: 110, y: 370), words: ["Done"])], what: "Done button")), all, open))
        for w in ["Next month", "Previous year", "Mois suivant", "Année suivante", "Next, January 2027"] { XCTAssertFalse(isStopped(.press(element: 9), all, page([date(1, "Day", ""), button(9, w, 0, 0)])), w) }
    }
    func testAnOpenCalendarFreesNoSending() {
        let s = page([date(1, "Day", "")]), all = failed(1, "2027-01-31", on: s), open = page([date(1, "Day", "")] + calendar)
        for id in [90, 154, 155, 156] { XCTAssertTrue(isStopped(.press(element: id), all, open), "\(id)") }
        XCTAssertTrue(isStopped(.key("return"), all, open))
        XCTAssertTrue(isStopped(.point(Pointing(.tap, [.init(at: CGPoint(x: 290, y: 370), words: ["Submit"])], what: "next month")), all, open), "what is written there counts")
        for w in ["Done", "OK", "Next", "Next: pay for the month", "Submit month", "Continue to March"] { XCTAssertTrue(isStopped(.press(element: 9), all, page([date(1, "Day", ""), button(9, w, 0, 0)])), w) }
        // Days that were there before the date was typed are part of the form, and so may be its button.
        let part = failed(1, "2027-01-31", on: open); XCTAssertTrue(isStopped(.press(element: 152), part, open)); XCTAssertFalse(isStopped(.press(element: 150), part, open))
        XCTAssertFalse(isStopped(.press(element: 152), failed(1, "2027-01-31", on: open, all), open), "a second try keeps what the first one knew")
    }

    // MARK: The same moment
    func testMomentsAreComparedNotWords() {
        for (shown, want) in [("14:05", "2:05 PM"), ("14:05", "2:05pm"), ("09:05", "9:05"), ("00:10", "12:10 AM"), ("2027-01-31", "2027-01-31"), ("2027-01-31 14:05", "2027-01-31T14:05"), ("2027-01-31 14:05", "2027-01-31 2:05 PM"), ("2027-01-31 08:00", "2027-01-31")] { XCTAssertTrue(Unread.says(shown, want), "\(shown) \(want)") }
        for (shown, want) in [("02:05", "2:05 PM"), ("", "2:05 PM"), ("2027-01-30", "2027-01-31"), ("2027-01-31", "2027-01-31 14:05"), ("2027-01-31 14:06", "2027-01-31T14:05"), ("14:05", "2027-01-31"), ("01/31/2027", "2027-01-31"), ("14:05", "T"), ("", "")] { XCTAssertFalse(Unread.says(shown, want), "\(shown) \(want)") }
        let all = failed(1, "2:05 PM", on: page([date(1, "Hour", "")]))
        XCTAssertFalse(isStopped(.press(element: 90), all, page([date(1, "Hour", "14:05")]))); XCTAssertTrue(isStopped(.press(element: 90), all, page([date(1, "Hour", "02:05")])))
    }

    // MARK: Two fields with one name
    func testEachFieldKeepsItsOwnFailure() {
        for name in ["", "Date"] {
            let s = page([date(1, name, "", y: 100), date(2, name, "", y: 200)]); var all = failed(2, "2027-02-02", on: s, failed(1, "2027-01-31", on: s)); XCTAssertEqual(all.count, 2)
            func now(_ a: String, _ b: String) -> Snapshot { page([date(1, name, a, y: 100), date(2, name, b, y: 200)]) }
            for (a, b) in [("2027-01-31", ""), ("", "2027-02-02"), ("2027-02-02", "2027-01-31")] { XCTAssertTrue(isStopped(.press(element: 90), all, now(a, b)), "\(a) \(b)") }
            XCTAssertFalse(isStopped(.press(element: 90), all, now("2027-01-31", "2027-02-02")))
            Unread.note(.setText(element: 2, "2027-02-02"), ok: true, on: s, in: &all); XCTAssertEqual(all.map(\.id), [1], "only its own goes"); XCTAssertTrue(isStopped(.press(element: 90), all, now("", "2027-02-02")))
            let anew = page([date(11, name, "", y: 100), date(12, name, "2027-01-31", y: 200)]); XCTAssertTrue(isStopped(.press(element: 90), all, anew), "found by its place")
            Unread.note(.setText(element: 12, "2027-02-02"), ok: true, on: anew, in: &all); XCTAssertEqual(all.count, 1); Unread.note(.setText(element: 11, "2027-01-31"), ok: true, on: anew, in: &all); XCTAssertTrue(all.isEmpty)
        }
    }
    func testAnyWayOfWritingADateCounts() {
        let s = page([date(1, "Day", "")])
        for a in [Action.setText(element: 1, "2027-01-31"), .appendText(element: 1, "2027-01-31"), .replaceText(element: 1, old: "", new: "2027-01-31")] { XCTAssertEqual(Unread.entry(a, on: s)?.value, "2027-01-31") }
        XCTAssertNil(Unread.entry(.setText(element: 90, "x"), on: s))
    }
}
