import GlideUI
import XCTest
@testable import Glide

final class RoutineTimeTests: XCTestCase {
    func testOnceADayAndUpToTwoHoursLate() {
        let r = GlideUI.Routine(name: "Tidy", request: "Tidy my downloads", dailyAt: 540), id = r.id.uuidString
        func due(_ m: Int, _ ran: [String: String] = [:]) -> Bool { Routines.isDue(r, minute: m, day: "2026-12-26", ran: ran) }
        XCTAssertFalse(due(539)); XCTAssertTrue(due(540)); XCTAssertTrue(due(600), "the Mac slept at nine"); XCTAssertTrue(due(660)); XCTAssertFalse(due(661), "too late for today")
        XCTAssertFalse(due(541, [id: "2026-12-26"])); XCTAssertTrue(due(541, [id: "2026-12-25"]))
        var off = r; off.isOn = false; XCTAssertFalse(Routines.isDue(off, minute: 541, day: "x", ran: [:]))
        XCTAssertFalse(Routines.isDue(GlideUI.Routine(name: "a", request: "b"), minute: 541, day: "x", ran: [:]))
    }
}
