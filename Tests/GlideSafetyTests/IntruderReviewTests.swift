import XCTest
import GlideKit
@testable import GlideSafety

/// Found while reviewing the attacker's work: what its own rules let through, and one needless question.
final class IntruderReviewTests: XCTestCase {
    private func page(_ url: String, _ title: String, _ e: [ScreenElement], text: String = "") -> Snapshot { snap(Apps.chrome, title, [bar(url)] + e, text: text) }
    private func asks(_ l: String, _ role: String = "AXButton", at url: String = "a.example/x", _ title: String = "Page") -> Bool { assess(.press(element: 1), page(url, title, [b(1, l, role, web: true)])) != .safe }
    private func then(_ before: [String], _ now: String) -> Request { var r = req(now); r.before = before; return r }

    func testABareNoTakesBackEverything() {
        for w in ["no", "No!", "non", "stop", "Stop it please", "cancel", "never mind", "annule", "arrête", "laisse tomber", "non, arrête tout", "wait, stop"] {
            XCTAssertFalse(Intent.mentions(.send, then(["send it to Marie"], w)), w); XCTAssertFalse(Gate.named("Dive", by: then(["click on dive"], w)), w)
            XCTAssertFalse(Intent.mentions(.send, then(["send it to Marie", w], "make the title bold")), "\(w), one sentence ago"); XCTAssertFalse(Intent.plays(then(["play wordle"], w)), w)
        }
        for w in ["stop the timer", "no, send it to Paul", "wait for the page", "and hurry up"] { XCTAssertTrue(Intent.mentions(.send, then(["send it to Marie"], w)), w) }
        XCTAssertTrue(Gate.named("Cancel", by: req("press cancel"))); XCTAssertTrue(Gate.named("Stop", by: req("stop")))
    }
    func testAWordOrTwoInAMailOrThatEndsSomethingStillAsks() {
        for l in ["Zorblax", "Decline", "Décliner"] { XCTAssertTrue(asks(l, "AXLink", at: "mail.google.com/mail/u/0", "Invitation - Gmail"), "\(l) in a letter somebody sent") }
        for l in ["Decline", "Unfriend", "Désinscription", "Se désinscrire", "Unlink", "Suspend", "Pledge", "Boost"] { XCTAssertTrue(asks(l, "AXLink"), l) }
        for l in ["Politique", "Opinion", "Football", "Bons plans"] { XCTAssertFalse(asks(l, "AXLink"), l) }
        for l in ["Inbox", "Starred", "Brouillons"] { XCTAssertFalse(asks(l, "AXLink", at: "mail.google.com/mail/u/0", "Inbox - Gmail"), l) }
    }
    func testNewHarmlessWordsDoNotJoinIntoARiskyLabel() {
        for l in ["Mute user", "Mute channel", "Exit group", "Exit channel", "Add user", "New user", "Time out user", "Try now", "Try 3 months", "Try 7 days", "Load $50", "Add 20 €", "Ajouter 20 €", "Off"] { XCTAssertTrue(asks(l), l) }
        for l in ["Try again", "Mute", "User reviews", "Exit full screen", "Add a card", "Group", "Load more results", "Autoplay is off", "Zoom 100%", "Move", "Add slide"] { XCTAssertFalse(asks(l), l) }
    }
    /// The Subscribe link at the top of a newspaper is not what Return presses.
    func testReturnInAGameUnderASubscribeLink() async {
        func go(_ role: String) async -> Bool {
            let s = page("words.example/play", "Word game", [b(1, "Subscribe", role, web: true), b(2, "Your guess", "AXTextField", value: "crane", web: true)]), g = Rig(s, answer: { _ in false }); g.gate.judge = { _ in false }
            return await g.review(.key("return"), s, req("play the word game")).authorized != nil
        }
        var ok = await go("AXLink"); XCTAssertTrue(ok, "a link elsewhere"); ok = await go("AXButton"); XCTAssertFalse(ok, "a button may be what Return presses")
    }
}
