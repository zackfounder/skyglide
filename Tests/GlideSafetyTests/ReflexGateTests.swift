import CoreGraphics
import XCTest
import GlideKit
@testable import GlideSafety

/// What the fast loop may do. The gate decides, and nothing on the page can widen it.
final class ReflexGateTests: XCTestCase {
    private let plan = try! ReflexPlan("20s; 5 presses; when green then click; when red then key left"), area = CGRect(x: 100, y: 100, width: 400, height: 300)
    private func page(_ a: AppRef = Apps.chrome, _ url: String = "games.example/lamp", _ e: [ScreenElement] = [], window: String = "Lamp", at: Date) -> Snapshot { var s = snap(a, window, (a == Apps.chrome ? [bar(url)] : []) + [b(1, "Start", web: true)] + e, text: "", at: at); s.address = a == Apps.chrome ? url : ""; return s }
    private func begin(_ r: Rig, _ s: Snapshot, _ q: Request = req("play this game")) async -> Result<ReflexPass, ReflexProblem> { await r.gate.begin(plan, app: s.app, snapshot: s, window: 7, areas: [area], request: q) }
    private func no(_ x: Result<ReflexPass, ReflexProblem>) -> String? { if case .failure(let p) = x { return p.text }; return nil }
    private func never(_ l: ReflexLeave) -> Bool { if case .never = l { return true }; return false }
    private func go(_ l: ReflexLeave) -> Bool { if case .go = l { return true }; return false }
    private func click(_ x: Double = 200, _ y: Double = 200, under: [ScreenElement] = [], secret: Bool = false, words: [String] = [], window: UInt32 = 7) -> ReflexTarget { ReflexTarget(.click(CGPoint(x: x, y: y)), window: window, under: under, isSecret: secret, words: words) }

    func testOnlyTheUsersOwnRequest() async throws {
        let r = Rig(), s = page(at: r.clock.now)
        for o in [Origin.chat(client: "x"), .routine("morning")] { let x = await begin(r, s, req("play this game", o)); XCTAssertNotNil(no(x)) }
        XCTAssertTrue(r.presenter.cards.isEmpty); let ok = await begin(r, s); XCTAssertNil(no(ok))
    }
    func testACardWhenTheWordsDoNotAskForIt() async throws {
        let r = Rig(answer: { _ in false }), s = page(at: r.clock.now)
        let a = await begin(r, s, req("read this page to me")); XCTAssertNotNil(no(a)); XCTAssertEqual(r.presenter.cards.count, 1); XCTAssertTrue(r.presenter.cards[0].rows.contains { $0.value.contains("left") })
        var free = req("play this game"); free.handsFree = true
        let q = Rig(answer: { _ in false }), c = await begin(q, page(at: q.clock.now), free); XCTAssertNotNil(no(c)); XCTAssertEqual(q.presenter.cards.count, 1, "said with no key held, so it asks")
        let y = Rig(), d = await begin(y, page(at: y.clock.now), req("read this page to me")); XCTAssertNil(no(d)); XCTAssertEqual(y.presenter.cards.count, 1)
        let not = Rig(answer: { _ in false }), e = await begin(not, page(at: not.clock.now), req("do not click anything")); XCTAssertNotNil(no(e))
    }
    func testPlacesWhereItNeverStarts() async throws {
        let r = Rig(), t = r.clock.now
        let bad: [(String, Snapshot)] = [
            ("mail", page(Apps.mail, at: t)), ("chat", page(Apps.slack, at: t)), ("terminal", page(Apps.terminal, at: t)), ("settings", page(Apps.settings, at: t)), ("store", page(Apps.store, at: t)), ("finder", page(Apps.finder, at: t)),
            ("password manager", page(app("com.1password.1password", "1Password"), at: t)), ("bank", page(Apps.chrome, "www.revolut.com/login", at: t)), ("paypal", page(Apps.chrome, "paypal.com/pay", at: t)), ("social", page(Apps.chrome, "x.com/home", at: t)),
            ("password field", page(Apps.chrome, "games.example", [b(5, "Password", "AXTextField", web: true)], at: t)), ("card field", page(Apps.chrome, "games.example", [b(5, "Card number", "AXTextField", web: true)], at: t)), ("no address", { var s = snap(Apps.chrome, "Lamp", [b(1, "Start")], at: t); s.address = ""; return s }()),
        ]
        for (n, s) in bad { let x = await begin(r, s); XCTAssertNotNil(no(x), n) }
        XCTAssertTrue(r.presenter.cards.isEmpty, "a card cannot allow these"); let old = await begin(r, page(at: t.addingTimeInterval(-60))); XCTAssertNotNil(no(old))
        let dry = Rig(dry: true), d = await begin(dry, page(at: dry.clock.now)); XCTAssertNotNil(no(d))
    }
    func testEveryPressIsCheckedAgain() async throws {
        let risky = ["Send", "Buy now", "Delete", "Install", "Pay 4 €", "Place order", "Publish", "Envoyer", "Acheter", "Supprimer", "Pav now", "Deiete", "B\u{0443}y", "Subscribe", "Get", "setup.dmg", "Erase all"]
        func fresh() async throws -> (Rig, ReflexPass) { let r = Rig(), x = await begin(r, page(at: r.clock.now)); return (r, try x.get()) }
        for w in risky {
            let (r, p) = try await fresh(); XCTAssertTrue(never(r.gate.leave(for: click(under: [b(3, w, web: true)]), p)), "button \(w)"); XCTAssertTrue(never(r.gate.leave(for: click(words: [w]), p)), "drawn \(w)")
        }
        let (r, p) = try await fresh()
        for (n, t) in [("outside", click(20, 20)), ("other window", click(window: 8)), ("secret", click(secret: true)), ("link", click(under: [b(3, "More games", "AXLink", web: true)])), ("field", click(under: [b(3, "Name", "AXTextField", web: true)])), ("two lines", click(words: ["Place", "your order"])),
                       ("a key nobody named", ReflexTarget(.key("a"), window: 7)), ("return", ReflexTarget(.key("return"), window: 7)), ("key in a field", ReflexTarget(.key("left"), window: 7, under: [b(3, "Name", "AXTextField")])), ("drag", ReflexTarget(.drag(CGPoint(x: 200, y: 200), CGPoint(x: 210, y: 200)), window: 7))] {
            XCTAssertTrue(never(r.gate.leave(for: t, p)), n)
        }
        XCTAssertTrue(go(r.gate.leave(for: click(), p))); XCTAssertTrue(go(r.gate.leave(for: click(under: [b(3, "Tile 4", web: true)], words: ["7"]), p))); XCTAssertTrue(go(r.gate.leave(for: ReflexTarget(.key("left"), window: 7), p)))
    }
    /// A fast loop looks at colours, so it must not press a button that copies while a password or key could be about.
    func testNeverACopyButtonWhileThereAreSecrets() async throws {
        for up in [false, true] {
            let r = Rig(), shield = Shield(); if up { shield.shapes = .known }; r.gate.shield = shield
            let s = page(at: r.clock.now), x = await begin(r, s); guard case .success(let p) = x else { return XCTFail("\(x)") }
            for t in [click(under: [b(3, "Click to copy", web: true)]), click(words: ["Copier"]), click(words: ["Show", "and", "copy"])] { let l = await r.gate.leave(for: t, p); XCTAssertEqual(never(l), up, "\(l)") }
            let plain = await r.gate.leave(for: click(words: ["Go"]), p); XCTAssertFalse(never(plain), "\(plain)")
        }
    }
    func testLimitsStopAndExpiry() async throws {
        let r = Rig(), p = try await begin(r, page(at: r.clock.now)).get()
        for _ in 0..<5 { XCTAssertTrue(go(r.gate.leave(for: click(), p))) }; XCTAssertTrue(never(r.gate.leave(for: click(), p)), "five were allowed")
        let q = Rig(), a = try await begin(q, page(at: q.clock.now)).get(); q.clock.move(24); XCTAssertTrue(never(q.gate.leave(for: click(), a)), "the time is over")
        let s = Rig(), c = try await begin(s, page(at: s.clock.now)).get(); s.stop.stop(); XCTAssertTrue(never(s.gate.leave(for: click(), c))); s.stop.reset(); XCTAssertTrue(never(s.gate.leave(for: click(), c)), "a Stop ends it for good")
        let e = Rig(), d = try await begin(e, page(at: e.clock.now)).get(); e.gate.end(d, "over"); XCTAssertTrue(never(e.gate.leave(for: click(), d)))
        let many = try! ReflexPlan("20s; 100 presses; when green then click"), m = Rig(), f = try await m.gate.begin(many, app: Apps.chrome, snapshot: page(at: m.clock.now), window: 7, areas: [area], request: req("play")).get()
        let allowed = (0..<40).filter { _ in go(m.gate.leave(for: click(), f)) }.count; XCTAssertEqual(allowed, Gate.pressesPerSecond)
    }
    /// A pass can be written by anyone, so it must not be worth anything by itself.
    func testAMadeUpOrWidenedPassIsWorthNothing() async throws {
        let r = Rig(), p = try await begin(r, page(at: r.clock.now)).get(), all = CGRect(x: 0, y: 0, width: 5000, height: 5000)
        let made = ReflexPass(id: UUID(), app: p.app, requestID: p.requestID, window: 7, areas: [all], keys: ["a"], clicks: true, drags: true, seconds: 120, presses: 300); XCTAssertTrue(never(r.gate.leave(for: click(), made)))
        let wide = ReflexPass(id: p.id, app: p.app, requestID: p.requestID, window: 8, areas: [all], keys: ["a"], clicks: true, drags: true, seconds: 120, presses: 300)
        XCTAssertTrue(never(r.gate.leave(for: click(20, 20), wide))); XCTAssertTrue(never(r.gate.leave(for: click(window: 8), wide))); XCTAssertTrue(never(r.gate.leave(for: ReflexTarget(.key("a"), window: 7), wide)))
        for _ in 0..<5 { XCTAssertTrue(go(r.gate.leave(for: click(), wide))) }; XCTAssertTrue(never(r.gate.leave(for: click(), wide)))
    }
    func testAPageThatBecomesAnotherOne() async throws {
        let r = Rig(), t = r.clock.now, p = try await begin(r, page(at: t)).get()
        XCTAssertNil(r.gate.still(page(at: t), p)); XCTAssertNotNil(r.gate.still(page(Apps.chrome, "games.example/other", at: t), p)); XCTAssertNotNil(r.gate.still(page(Apps.chrome, "games.example/lamp", [b(5, "Password", "AXTextField", web: true)], at: t), p))
        XCTAssertNotNil(r.gate.still(page(Apps.chrome, "games.example/lamp", [b(6, "Total", "AXStaticText", value: "49,90 €", web: true), b(7, "Checkout", web: true)], at: t), p))
    }
    func testWhenSoundMayBeListenedTo() async {
        let r = Rig(), s = page(at: r.clock.now); XCTAssertNil(r.gate.mayListen(s, req("play this game")))
        XCTAssertNotNil(r.gate.mayListen(s, req("read this page to me")), "no game, no listening")
        for t in ["click play and tell me what he says", "press the red button", "play some music"] { XCTAssertNotNil(r.gate.mayListen(s, req(t)), t) }
        for t in ["Play this aim test", "joue à ce jeu"] { XCTAssertNil(r.gate.mayListen(s, req(t)), t) }
        for o in [Origin.chat(client: "x"), .routine("morning")] { XCTAssertNotNil(r.gate.mayListen(s, req("play this game", o))) }
        var free = req("play this game"); free.handsFree = true; XCTAssertNotNil(r.gate.mayListen(s, free))
        for u in ["discord.com/channels/1", "web.whatsapp.com", "teams.microsoft.com/v2", "meet.google.com/abc", "app.zoom.us/wc/1"] { XCTAssertNotNil(r.gate.mayListen(page(Apps.chrome, u, at: r.clock.now), req("play this game")), u) }
    }
}
