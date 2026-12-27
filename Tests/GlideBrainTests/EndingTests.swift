import XCTest
import GlideKit
@testable import GlideBrain

/// What the user reads when a step does not work.
final class EndingTests: XCTestCase {
    func testOurOwnStepNamesNeverReachTheUser() {
        for l in Language.allCases { for k in ["no progress", "grammar", "see", "show", "look Notes", "open Notes"] {
            let s = Stuck(k, k.hasPrefix("open") ? "Notes did not open" : "raw reason e12", l), all = s.title + " " + s.detail
            XCTAssertFalse(all.contains("no progress") || all.contains("grammar") || all.contains("raw reason") || all.contains("—"), all); XCTAssertFalse(s.detail.isEmpty); XCTAssertLessThan(s.title.count, 60)
        } }
        XCTAssertEqual(Stuck("open Notes", "Notes did not open", .en).title, "Notes did not open"); XCTAssertEqual(Stuck("look Mail", "x", .fr).title, "Je ne vois pas Mail")
    }
    func testARealStepKeepsItsNameAndItsReason() {
        let s = Stuck("press \u{201C}Save\u{201D}", "press \u{201C}Save\u{201D}: the button is greyed out", .en)
        XCTAssertEqual(s.title, "I could not do this step: press \u{201C}Save\u{201D}"); XCTAssertEqual(s.detail, "the button is greyed out.")
        XCTAssertEqual(Stuck("open the door", "it is locked", .en).title, "I could not do this step: open the door", "a step that only starts like one of ours")
        for (why, want) in [("no item e12 on the latest screen", "It is no longer on the screen."), ("not found: Save", "I could not find it. Check its name, then try again."), ("That button is gone. Look again.", "That button is gone."), ("not possible: Skyglide does not touch password fields", "I can’t do that here. Do this step yourself, then say \u{201C}continue\u{201D}.")] { XCTAssertEqual(Stuck.plain(why, of: "x", .en), want) }
        XCTAssertEqual(Stuck.plain("Look again. It moved.", of: "x", .en), "Look again. It moved.", "only the words at the end are for the model")
    }
    func testABlockedOrFrozenAppIsNamedAndNotCalledClosed() {
        for (step, w) in [("look Chrome", ""), ("Press \u{201C}A\u{201D}", "Press \u{201C}A\u{201D}: ")] {
            let b = Stuck(step, w + "Chrome is blocked, do not try it again", .en), f = Stuck(step, w + "Chrome is frozen, do not try it again", .fr)
            XCTAssertEqual(b.title, "Chrome is blocked"); XCTAssertTrue(b.detail.contains("Settings, under Apps")); XCTAssertEqual(f.title, "Chrome ne répond plus"); XCTAssertFalse((b.detail + f.detail).contains("do not try"))
        }
        XCTAssertTrue(Stuck("look Mail", "no permission: Accessibility", .en).detail.contains("press Check next to Permissions"))
    }
    func testTheInnerNamesOfAGameNeverReachTheUser() {
        XCTAssertEqual(Stuck("wait", "The computer has not moved for ten minutes.", .en).title, "The computer has not moved for ten minutes")
        for k in ["read", "move", "wait", "reflex"] { for l in Language.allCases { let s = Stuck(k, "Une raison.", l); XCTAssertFalse(s.title.hasSuffix(k)); XCTAssertFalse(s.title.contains("this step")); XCTAssertFalse(s.detail.isEmpty) } }
        XCTAssertFalse(Stuck("reflex", "pressed 40 of 40, lost", .en).title.contains("40 of 40"), "a report for the model")
    }
}
