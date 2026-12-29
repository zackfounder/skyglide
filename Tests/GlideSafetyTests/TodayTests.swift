import XCTest
import GlideKit
@testable import GlideSafety

/// The cards of 29 December 2026, on made up pages like the ones they came up on.
final class TodayTests: XCTestCase {
    private func b(_ id: Int, _ l: String, _ role: String = "button") -> ScreenElement { ScreenElement(id: id, role: role, label: l, isWeb: true) }
    func desk(_ label: String, role: String = "button", _ url: String = "console.example.com/redis", window: String = "Redis", more: [String] = []) -> Snapshot {
        let e = [b(1, label, role)] + more.enumerated().map { b(20 + $0.offset, $0.element, "text") }
        var s = Snapshot(app: Apps.chrome, window: window, elements: e, text: ([window] + e.map { "e\($0.id) \($0.role) \"\($0.label)\"" }).joined(separator: "\n"), takenAt: Date()); s.address = url; return s
    }
    func cards(_ a: Action, _ s: Snapshot, _ said: String, _ from: Origin = .voice) async -> [String] { let r = Rig(s, change: { $0 = .app }); _ = await r.review(a, s, Request(text: said, origin: from)); return r.presenter.cards.map(\.title) }
    static let plans = ["Pay As You Go", "$0.20 per 100K commands", "Fixed from $10 per month", "Usage and billing"]
    private let press = Action.press(element: 1), claude = Origin.chat(client: "claude-code")
    private func titles(_ a: Action, _ s: Snapshot, _ said: String = "download the backup, then do all the other steps", _ from: Origin = .voice) async -> Int { await cards(a, s, said, from).count }

    func testOrdinaryButtonsOfAChatPass() async {
        for l in ["Create Storage", "Create Database", "Continue", "expander", "Serverless DB"] { let n = await titles(press, desk(l), "set up the storage", claude); XCTAssertEqual(n, 0, l) }
    }
    func testBigStepsOfAChatStillAsk() async {
        for l in ["Pay now", "Buy now", "Delete database", "Delete", "Send", "Post", "Install", "Download RDB", "Invite member", "Submit", "Sign in", ""] { let n = await titles(press, desk(l), "do it all", claude); XCTAssertEqual(n, 1, l) }
        let plan = await titles(press, desk("Continue", more: Self.plans), "take the free plan", claude); XCTAssertEqual(plan, 1, "beside prices")
        let account = await titles(press, desk("Continue", window: "Account security"), "go on", claude); XCTAssertEqual(account, 1)
    }
    func testAFileTheUserAskedForDownloads() async {
        for l in ["Download RDB", "Download backup", "Download CSV", "Télécharger la facture"] { let n = await titles(press, desk(l)); XCTAssertEqual(n, 0, l) }
        for l in ["Download", "Download for Mac", "Download the app", "Download now", "Download installer", "Install update", "Download backup.dmg"] { let n = await titles(press, desk(l)); XCTAssertEqual(n, 1, l) }
        let unasked = await titles(press, desk("Download RDB"), "read this page to me"); XCTAssertEqual(unasked, 1)
    }
    static let id = "3f2a9c1e-77aa-4c1b-9d1e-0a1b2c3d4e5f"
    private func link(_ u: String, after s: Snapshot, also: Snapshot? = nil, _ from: Origin = .voice) async -> Int {
        let r = Rig(s, change: { $0 = .app }); if let also { r.gate.observe(also) }; r.gate.observe(s)
        _ = await r.review(.openURL(u), nil, Request(text: "do all the other steps", origin: from)); for c in r.presenter.cards { print("CARD", u, c.warning ?? "") }; return r.presenter.cards.count
    }
    func testASiteMayGetItsOwnWordsBack() async {
        let there = desk("Details", "console.example.com/redis/\(Self.id)?teamid=0")
        for from in [Origin.voice, claude] { let n = await link("https://console.example.com/redis/\(Self.id)/backups?teamid=0", after: there, from); XCTAssertEqual(n, 0) }
        for u in ["https://evil.example/redis/\(Self.id)", "https://console.example.com.evil.example/\(Self.id)", "https://example.com/\(Self.id)"] { let n = await link(u, after: there); XCTAssertEqual(n, 1, u) }
    }
    func testWordsOfAnotherPlaceStillAsk() async {
        let code = "AB12345678", mail = desk("Booking \(code)", "mail.example.org/inbox", window: "Inbox"), site = desk("Details", "shop.example.com/home")
        let a = await link("https://shop.example.com/x/\(code)", after: site, also: mail); XCTAssertEqual(a, 1, "another site in the same browser")
        var tabs = Snapshot(app: site.app, window: site.window, elements: site.elements + [ScreenElement(id: 40, role: "tab", label: "Booking \(code)")], text: site.text, takenAt: Date()); tabs.address = site.address; let b = await link("https://shop.example.com/x/\(code)", after: tabs); XCTAssertEqual(b, 1, "the title of another tab")
    }
    func testAButtonWithoutANameIsLookedForAgainFirst() async {
        let s = desk("", role: "link", "shop.example.com/checkout", window: "Checkout", more: ["Total $20.00", "Payment method"]), r = Rig(s, change: { $0 = .app }), q = Request(text: "go on", origin: .voice)
        guard case .elsewhere = await r.review(press, s, q) else { return XCTFail("looks elsewhere first") }
        XCTAssertEqual(r.presenter.cards.count, 0); _ = await r.review(press, s, q); XCTAssertEqual(r.presenter.cards.count, 1, "the second try asks")
    }
}
