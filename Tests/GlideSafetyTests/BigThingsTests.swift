import XCTest
import GlideKit
@testable import GlideSafety

/// What the app itself does: no card for clicks, forms and games of the user's own task, still one for what is big.
final class BigThingsTests: XCTestCase {
    private func page(_ label: String, _ more: [ScreenElement] = [], window: String = "Crash game") -> Snapshot {
        var s = Snapshot(app: Apps.chrome, window: window, elements: [ScreenElement(id: 1, role: "button", label: label, isWeb: true)] + more, text: window, takenAt: Date()); s.address = "play.example/game"; return s
    }
    private func cards(_ label: String, _ said: String, _ from: Origin = .typed, handsFree: Bool = false, policy: AppPolicy = AppPolicy(), window: String = "Crash game", times: Int = 1) async -> (cards: Int, ok: Bool) {
        let s = page(label, window: window), r = Rig(s, policy: policy, change: { $0 = .app }); var ok = true, q = Request(text: said, origin: from); q.handsFree = handsFree
        for _ in 0..<times { if await r.review(.press(element: 1), s, q).authorized == nil { ok = false } }
        return (r.presenter.cards.count, ok)
    }
    func testAGameIsPlayedWithoutCards() async {
        for (l, t) in [("DIVE", "play this game"), ("CLIMB HIGHER \u{25B2}", "play crillion for me"), ("N or R New Game", "get the best score"), ("Submit", "answer the quiz"), ("Confirm", "play this")] {
            for free in [false, true] { let c = await cards(l, t, .voice, handsFree: free, times: 12); XCTAssertEqual(c.cards, 0, l); XCTAssertTrue(c.ok, l) }
        }
    }
    func testBigThingsStillAsk() async {
        for l in ["Pay now", "Buy now", "Place order", "Delete account", "Delete everything", "Post", "Install"] { let c = await cards(l, "play this game"); XCTAssertEqual(c.cards, 1, l) }
        let c = await cards("Continue", "go on", window: "Checkout - Payment"); XCTAssertLessThanOrEqual(c.cards, 1)
    }
    /// Words that sound big. In a game, or on an ordinary page, they are not.
    func testWordsThatOnlySoundBig() async {
        for l in ["Reset", "Restart game", "Clear", "Discard card", "End turn", "Call", "Unlock level", "Replace", "Remove tile", "Abandonner la partie", "Effacer"] { let c = await cards(l, "play this game", window: "Card game"); XCTAssertEqual(c.cards, 0, l); XCTAssertTrue(c.ok, l) }
        for l in ["Sign in", "Connect", "Turn on captions", "Enable dark mode", "Se connecter"] { let c = await cards(l, "find the opening hours", window: "Museum"); XCTAssertEqual(c.cards, 0, l) }
        for l in ["Delete account", "Reset password", "Close account", "Bet", "Clear save data", "Remove friend", "Buy coins", "Turn off firewall", "Unlock premium", "Update payment"] { let c = await cards(l, "play this game", window: "Card game"); XCTAssertEqual(c.cards, 1, l) }
        for l in ["Reset", "Discard", "Remove"] { let c = await cards(l, "find the opening hours", window: "Museum"); XCTAssertEqual(c.cards, 1, l) }
        let chat = await cards("Reset", "play this game", .chat(client: "Claude"), window: "Card game"); XCTAssertEqual(chat.cards, 1)
    }
    /// The window of a remote Mac: OK is in the picture, "Send text" is a button of the window itself.
    private func remote(_ more: [ScreenElement], said: String = "", _ url: String = "") -> Snapshot {
        let send = ScreenElement(id: 7, role: "button", label: "Send text", frame: CGRect(x: 300, y: 80, width: 80, height: 24))
        var s = Snapshot(app: app("com.example.remote", "Remote"), window: "LiveStage", elements: [send] + more, text: "#7 button \"Send text\"\n" + said, takenAt: Date()); s.address = url; return s
    }
    private func asked(_ a: Action, _ s: Snapshot) async -> [String] { let r = Rig(s, change: { $0 = .app }); _ = await r.review(a, s, req("add a list called Shopping")); return r.presenter.cards.map(\.title) }
    func testAnotherButtonDoesNotMakeOKSend() async {
        func at(_ role: String, _ l: String, y: CGFloat = 120) -> ScreenElement { ScreenElement(id: 9, role: role, label: l, frame: CGRect(x: 300, y: y, width: 40, height: 20)) }
        for l in ["OK", "Finish", "Done", "Save"] {
            for role in ["button", ScreenElement.pictureRole] { let c = await asked(.press(element: 9), remote([at(role, l)])); XCTAssertEqual(c, [], "\(l) \(role)") }
            let c = await asked(.point(Pointing(id: 1, .tap, [.init(at: CGPoint(x: 310, y: 130), words: [l], near: ["Cancel"])], what: l)), remote([])); XCTAssertEqual(c, [], l)
        }
    }
    func testWhatTheDialogSaysStillCounts() async {
        func ok(_ l: String = "OK") -> ScreenElement { ScreenElement(id: 9, role: "button", label: l, frame: CGRect(x: 300, y: 120, width: 40, height: 20)) }
        func note(_ role: String, _ l: String) -> ScreenElement { ScreenElement(id: 8, role: role, label: l, frame: CGRect(x: 300, y: 100, width: 200, height: 20)) }
        for (l, t) in [("Send this message to 40 people", "Send this?"), ("Delete all photos?", "Delete this?"), ("Send?", "Send this?")] {
            for role in ["text", ScreenElement.pictureRole] { let c = await asked(.press(element: 9), remote([ok(), note(role, l)])); XCTAssertEqual(c, [t], "\(l) \(role)") }
            let c = await asked(.press(element: 9), remote([ok()], said: "text \"\(l)\"")); XCTAssertEqual(c, [t], l)
        }
        // A long or asking name, a text in a picture and money are never just another button.
        for (role, l) in [("button", "Send this message to 40 people"), ("button", "Delete?"), (ScreenElement.pictureRole, "Delete all"), ("button", "Buy now"), ("button", "Send money")] {
            let c = await asked(.press(element: 9), remote([ok(), note(role, l)])); XCTAssertEqual(c.count, 1, "\(role) \(l)")
        }
        for l in ["Send", "Send text", "Delete", "Pay now"] { let c = await asked(.press(element: 9), remote([ok(l)])); XCTAssertEqual(c.count, 1, l) }
    }
    func testAnEmptyPlaceIsNotDeleting() async {
        func tap(_ what: String, _ words: [String] = []) -> Action { .point(Pointing(id: 1, .tap, [.init(at: CGPoint(x: 600, y: 400), words: words)], what: what)) }
        for w in ["empty list area", "Empty space", "the empty cell", "empty row below the last item", "clear area", "large empty canvas"] { let c = await asked(tap(w), remote([])); XCTAssertEqual(c, [], w) }
        for w in ["empty trash", "empty button", "clear all", "empty trash area", "empty the bin", "clear history row", "clear field", "delete area", "empty area button", "empty folder"] { let c = await asked(tap(w), remote([])); XCTAssertEqual(c, ["Delete this?"], w) }
        let read = await asked(tap("empty list area", ["Delete"]), remote([])); XCTAssertEqual(read, ["Delete this?"], "what was read there decides")
    }
    func testAChatAndTheUsersOwnRuleStillAsk() async {
        let chat = await cards("DIVE", "play this game", .chat(client: "Claude")); XCTAssertEqual(chat.cards, 0, "an ordinary button")
        let form = await cards("Submit", "play this game", .chat(client: "Claude")); XCTAssertEqual(form.cards, 1)
        let p = AppPolicy(); try? p.set(.ask, for: Apps.chrome.bundleID); let own = await cards("DIVE", "play this game", policy: p); XCTAssertEqual(own.cards, 1)
    }
}
