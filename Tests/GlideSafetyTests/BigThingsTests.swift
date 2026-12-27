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
    func testAChatAndTheUsersOwnRuleStillAsk() async {
        let chat = await cards("DIVE", "play this game", .chat(client: "Claude")); XCTAssertEqual(chat.cards, 1)
        let p = AppPolicy(); try? p.set(.ask, for: Apps.chrome.bundleID); let own = await cards("DIVE", "play this game", policy: p); XCTAssertEqual(own.cards, 1)
    }
}
