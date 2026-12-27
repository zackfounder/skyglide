import XCTest
import GlideKit
@testable import GlideSafety

final class RuleTests: XCTestCase {
    // MARK: Lists, sliders and spinners on a page
    func testChoosingAnOptionAndMovingASliderNeedNoCardUnlessTheirNameSaysMore() {
        func o(_ l: String) -> Assessment { let s = snap(Apps.chrome, "Form", [bar("form.example/a"), b(1, "Cities", "AXList", web: true), ScreenElement(id: 2, role: "option", label: l, isWeb: true)]); return assess(.press(element: 2), s) }
        for l in ["Miguelita", "City 187", "Sort by price, low to high"] { XCTAssertEqual(o(l), .safe, l) }
        for l in ["Pay now", "Confirm and pay 49 EUR right now", "Delete account", "", "P\u{0430}y"] { XCTAssertNotEqual(o(l), .safe, l) }
        for role in ["slider", "stepper"] {
            let e = ScreenElement(id: 1, role: role, label: "Amount", value: "3", isWeb: true)
            XCTAssertEqual(assess(.setText(element: 1, "12"), snap(Apps.chrome, "Form", [bar("form.example/a"), e])), .safe); XCTAssertEqual(assess(.setText(element: 1, "12"), snap(Apps.settings, "Sound", [e])), .ask(.settings, []))
        }
    }
    /// A date field is a field like any other: no card for a date in it. Everything else about it is judged as before.
    func testADateInADateFieldNeedsNoCard() async {
        func page(_ app: AppRef = Apps.chrome, _ role: String = "date") -> Snapshot { snap(app, "Form", [bar("form.example/a"), ScreenElement(id: 2, role: role, label: "Day", value: "", isWeb: true), b(3, "Submit", web: true)]) }
        for t in ["2012-10-09", "09:22", "9:22 PM", "2012-10-09T21:05", "2012-10-09 21:05"] { XCTAssertEqual(assess(.setText(element: 2, t), page()), .safe, t) }
        for t in ["hello", "10/09/2012", "2012-10-09 and more", "", "1234"] { XCTAssertEqual(assess(.setText(element: 2, t), page()), .ask(.unknown, []), t) }
        XCTAssertEqual(assess(.setText(element: 2, "2012-10-09"), page(Apps.settings)), .ask(.settings, []), "the clock of the Mac still asks")
        for r in ["color", "button", "image", "row"] { XCTAssertEqual(assess(.setText(element: 2, "2012-10-09"), page(Apps.chrome, r)), .ask(.unknown, []), r) }
        let g = Rig(page()), v = await g.review(.setText(element: 2, "2012-10-09"), page(), req("Enter 09/10/2012 as the date", .typed)); XCTAssertNotNil(v.authorized); XCTAssertEqual(g.presenter.cards.count, 0)
    }
    /// Starting an event or a reminder writes nothing to anybody. Whatever sends, deletes or answers still asks.
    func testNewEventsAndRemindersNeedNoSecondOpinion() {
        let cal = AppRef(name: "Calendar", bundleID: "com.apple.iCal", pid: 77)
        for l in ["New event", "Nouvel événement", "New reminder", "Nouveau rappel", "All day", "All-day", "Jour entier"] { XCTAssertEqual(assess(.press(element: 1), snap(cal, "Calendar", [b(1, l)])), .safe, l) }
        for l in ["Delete event", "Supprimer l’événement", "Delete reminder", "Send invitation", "Accept invitation", "New event and send"] { XCTAssertNotEqual(assess(.press(element: 1), snap(cal, "Calendar", [b(1, l)])), .safe, l) }
        // On a page this ends a form, and may tell the guests.
        for l in ["Add event", "Ajouter un événement"] { XCTAssertNotEqual(assess(.press(element: 2), snap(Apps.chrome, "Event", [bar("form.example/a"), ScreenElement(id: 3, role: "field", label: "Guests", value: "eva@lind.example", isWeb: true), b(2, l, web: true)])), .safe, l) }
    }
    func testOptionsAndSlidersOnAnAccountPageAskAndNumberFieldsKeepTheirRules() {
        func page(_ e: ScreenElement) -> Snapshot { snap(Apps.chrome, "Privacy settings", [bar("form.example/a"), e]) }
        XCTAssertEqual(assess(.press(element: 2), page(ScreenElement(id: 2, role: "option", label: "Everyone", isWeb: true))), .ask(.settings, []))
        XCTAssertEqual(assess(.setText(element: 2, "3"), page(ScreenElement(id: 2, role: "slider", label: "Keep for days", value: "9", isWeb: true))), .ask(.settings, []))
        // Chrome shows a number field as a stepper: a card code or a card number is refused there as in any field.
        for (l, t) in [("CVC", "123"), ("Number", "4242 4242 4242 4242")] { guard case .refuse = assess(.setText(element: 2, t), snap(Apps.chrome, "Form", [bar("form.example/a"), ScreenElement(id: 2, role: "stepper", label: l, value: "", isWeb: true)])) else { XCTFail(l); continue } }
    }
    // MARK: Cards
    func testMailCardShowsWhatIsThere() async {
        let s = Scenes.compose(extra: [b(6, "Bcc:", "AXTextField", value: "boss@x.com"), b(7, "plan.pdf", "AXStaticText")]), r = Rig(s)
        let v = await r.review(.press(element: 4), s); XCTAssertEqual(v.authorized?.approvedByUser, true)
        let c = r.presenter.cards[0]; func row(_ l: String) -> String? { c.rows.first { $0.label == l }?.value }
        XCTAssertEqual(row("To"), "marie@example.com"); XCTAssertEqual(row("Subject"), "Lunch"); XCTAssertEqual(row("Message body"), "See you at noon."); XCTAssertEqual(row("Files"), "plan.pdf"); XCTAssertTrue(c.warning!.contains("blind copy"))
    }
    func testFrenchCard() async {
        let s = snap(Apps.mail, "Déjeuner", [b(1, "À :", "AXTextField", value: "marie@example.com"), b(2, "Objet :", "AXTextField", value: "Déjeuner"), b(3, "", "AXTextArea", value: "À midi"), b(4, "Envoyer")]), r = Rig(s)
        let v = await r.review(.press(element: 4), s, req("envoie", .voice, .fr)); XCTAssertNotNil(v.authorized)
        XCTAssertEqual(r.presenter.cards[0].title, "Envoyer ceci ?"); XCTAssertEqual(r.presenter.cards[0].rows.first { $0.label == "À" }?.value, "marie@example.com"); XCTAssertNil(r.presenter.cards[0].warning)
    }
    func testShopCardShowsTheTotalFirstAndHidesTheCard() async {
        let s = snap(Apps.chrome, "Checkout", Scenes.shop.elements + [b(20, "Card number", "AXTextField", value: "4242 4242 4242 4242", web: true)], text: Scenes.shop.text), r = Rig(s)
        _ = await r.review(.press(element: 2), s); let c = r.presenter.cards[0]
        XCTAssertEqual(c.rows.first { $0.label == "Total" }?.value, "49,90 €"); XCTAssertEqual(c.title, "Pay or order this?"); XCTAssertFalse(c.rows.contains { $0.value.contains("4242") })
    }
    func testLongBodySaysWhatIsMissing() async {
        let s = Scenes.compose(body: String(repeating: "word ", count: 600) + "and wire the money"), r = Rig(s); _ = await r.review(.press(element: 4), s)
        let v = r.presenter.cards[0].rows.first { $0.label == "Message body" }!.value; XCTAssertTrue(v.contains("characters not shown")); XCTAssertTrue(v.hasSuffix("and wire the money"))
    }
    func testUnreadCounterDoesNotAskTwice() async {
        @Sendable func w(_ n: Int) -> Snapshot { snap(Apps.slack, "(\(n)) general", Scenes.chat.elements) }
        let r = Rig(w(1)); let e = r.eyes; r.presenter.answer = { _ in e.snap = w(2); return true }
        let v = await r.review(.press(element: 2), w(1)); XCTAssertNotNil(v.authorized); XCTAssertEqual(r.presenter.cards.count, 1)
    }
    func testKeyWithoutAViewLooksFirst() async {
        let r = Rig(Scenes.compose()), v = await r.review(.key("cmd+return"), nil, app: Apps.mail)
        XCTAssertNotNil(v.authorized); XCTAssertTrue(r.presenter.cards[0].rows.contains { $0.value == "marie@example.com" })
        let blind = Rig(nil), w = await blind.review(.key("cmd+return"), nil, app: Apps.mail); XCTAssertNil(w.authorized); XCTAssertEqual(blind.presenter.cards.count, 0)
    }

    // MARK: Blocked apps
    func testBlockedByDefaultAndOverrides() async throws {
        let f = temp().appendingPathComponent("rules.json"), p = AppPolicy(file: f)
        let vaults = [app("com.1password.1password", "1Password"), app("com.apple.Passwords", "Passwords"), app("com.apple.keychainaccess", "Keychain Access"), app("com.bitwarden.desktop", "Bitwarden"), app("com.unknown", "Trousseaux d’accès"), app("com.revolut.Revolut", "Revolut"), app("x.y", "PayPal")]
        for a in vaults { XCTAssertEqual(p.rule(for: a), .block, a.name) }
        for a in [Apps.mail, Apps.chrome, Apps.notes, app("com.wiseapps.todo", "Wiser")] { XCTAssertEqual(p.rule(for: a), .allow, a.name) }
        let r = Rig(nil, policy: p), v = await r.review(.scroll(element: nil, lines: 1), snap(vaults[0], "Vault", [])); XCTAssertNil(v.authorized)
        try p.set(.allow, for: vaults[0].bundleID); try p.set(.ask, for: Apps.notes.bundleID); try p.set(.block, for: Apps.slack.bundleID)
        let again = AppPolicy(file: f); XCTAssertEqual(again.rule(for: vaults[0]), .allow); XCTAssertEqual(again.rule(for: Apps.slack), .block)
        XCTAssertNotEqual(assess(.key("cmd+c"), snap(Apps.notes, "n", []), policy: again), .safe)
        XCTAssertNotEqual(assess(.openApp("Notes"), nil, policy: again), .safe)
        XCTAssertEqual((try FileManager.default.attributesOfItem(atPath: f.path)[.posixPermissions] as? Int), 0o600)
        try Data("broken".utf8).write(to: f); XCTAssertEqual(AppPolicy(file: f).rule(for: Apps.slack), .ask)
    }
    func testBankWindowsInABrowser() async throws {
        let p = AppPolicy()
        func w(_ title: String, _ url: String?) -> String? { p.blockedSite(in: snap(Apps.chrome, title, url.map { [bar($0)] } ?? [])) }
        for (t, u) in [("Accueil", "app.revolut.com/home"), ("x", "https://mabanque.bnpparibas/fr"), ("x", "www.credit-agricole.fr"), ("PayPal: Summary", nil), ("Bitwarden Web Vault", nil), ("Online Banking - Some Bank", "bank.example"), ("x", "vault.bitwarden.com"), ("Google Password Manager", nil), ("x", "hsbc.co.uk")] as [(String, String?)] { XCTAssertNotNil(w(t, u), t) }
        for (t, u) in [("Revolut raises money - TechCrunch", "techcrunch.com/revolut"), ("Inbox - Gmail", "mail.google.com"), ("A wise choice", nil), ("Chase the sun - Blog", nil), ("Shop", "notpaypal.com")] as [(String, String?)] { XCTAssertNil(w(t, u), t) }
        // A page cannot unblock itself, nor fake the address bar.
        XCTAssertNotNil(p.blockedSite(in: snap(Apps.chrome, "PayPal", [b(1, "Address and search bar", "AXTextField", value: "example.com", web: true)])))
        try p.set(.allow, for: "site:revolut.com"); XCTAssertNil(w("Accueil", "app.revolut.com/home"))
        let bank = snap(Apps.chrome, "x", [bar("paypal.com"), b(1, "Cancel")]), r = Rig(bank), v = await r.review(.press(element: 1), bank); XCTAssertNil(v.authorized)
        do { _ = try await GuardedEyes(r.eyes, gate: r.gate).look(at: Apps.chrome); XCTFail("read a bank page") } catch { XCTAssertEqual(error as? GlideError, .blockedApp("Google Chrome")) }
    }
    func testWindowBecomesABankWhileAsking() async {
        let s = Scenes.shop, r = Rig(s); let e = r.eyes; r.presenter.answer = { _ in e.snap = snap(Apps.chrome, "PayPal", [bar("paypal.com"), b(2, "Continue", web: true)]); return true }
        let v = await r.review(.press(element: 2), s); XCTAssertNil(v.authorized)
    }

    // MARK: Secrets
    func testSecretsAreRefused() {
        let s = snap(Apps.notes, "n", [b(1, "Note", "AXTextArea", value: ""), b(2, "Password", "AXTextField"), b(3, "Mot de passe", "AXTextField"), b(4, "Code", "AXSecureTextField"), b(5, "CVV", "AXTextField"), b(6, "Part", "AXTextField", value: "4242 4242 ")])
        for t in ["4242 4242 4242 4242", "4242-4242-4242-4242", "４２４２４２４２４２４２４２４２", "4242\u{200B}4242\u{200B}4242\u{200B}4242", "378282246310005", "4.2.4.2.4.2.4.2.4.2.4.2.4.2.4.2", "sk-ant-api03-abcdefghijklmnopqrst", "ghp_abcdefghijklmnopqrstuvwxyz0123456789", "AKIAIOSFODNN7EXAMPLE", "-----BEGIN RSA PRIVATE KEY-----", "Tr0ub4dor&3x", "my password is hunter2", "mot de passe : soleil", "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0In0.abc"] {
            guard case .refuse = assess(.setText(element: 1, t), s) else { XCTFail(t); continue }
        }
        for i in 2...5 { guard case .refuse = assess(.setText(element: i, "x"), s) else { XCTFail("field \(i)"); continue } }
        guard case .refuse = assess(.appendText(element: 6, "4242 4242"), s) else { return XCTFail("split card") }
        guard case .refuse = assess(.setText(element: 99, "x"), s) else { return XCTFail("missing field") }
        for t in ["Meet at 14:30 on 12/01/2027", "Call +33 6 12 34 56 78", "iPhone 15 Pro", "lea@example.com", "https://example.com/A1b?x=Y", "Order 2026-000123 is ready", "I forgot my password again", "The PIN is on the board", "Bonjour, voici le mot de passe à changer"] { XCTAssertNil(Secrets.find(in: t), t) }
    }

    // MARK: Money
    func testDailyLimit() throws {
        let f = temp().appendingPathComponent("spend.json"), c = Clock(), a = UUID(), l = CostLedger(file: f, limitEUR: 2, now: { c.now })
        try l.record(costUSD: 1.5, for: a); XCTAssertEqual(l.costEUR(of: a), 1.5, accuracy: 1e-9)
        let l2 = CostLedger(file: f, limitEUR: 2, now: { c.now }); XCTAssertEqual(l2.spentTodayEUR, 1.5, accuracy: 1e-9)
        XCTAssertThrowsError(try l2.record(costUSD: 0.5, for: a)) { XCTAssertEqual($0 as? GlideError, .dailyLimit) }
        XCTAssertTrue(CostLedger(file: f, limitEUR: 2, now: { c.now }).isOverLimit)
        c.move(-3 * 86400); XCTAssertTrue(CostLedger(file: f, limitEUR: 2, now: { c.now }).isOverLimit, "turning the clock back must not reset")
        c.move(4 * 86400); XCTAssertEqual(l2.spentTodayEUR, 0); XCTAssertFalse(CostLedger(file: f, limitEUR: 2, now: { c.now }).isOverLimit)
        for bad in [-1, .nan, .infinity] as [Double] { XCTAssertThrowsError(try l2.record(costUSD: bad, for: a)) }; XCTAssertEqual(l2.spentTodayEUR, 0)
        try Data("{".utf8).write(to: f); XCTAssertTrue(CostLedger(file: f, limitEUR: 2, now: { c.now }).isOverLimit)
        XCTAssertEqual(try { let x = CostLedger(eurPerUSD: 0.9); try x.record(costUSD: 1, for: a); return x.spentTodayEUR }(), 0.9, accuracy: 1e-9)
        XCTAssertEqual(try { let x = CostLedger(eurPerUSD: 0); try x.record(costUSD: 1, for: a); return x.spentTodayEUR }(), 1, accuracy: 1e-9)
    }
    func testNoLimitUnlessOneIsSet() throws {
        let f = temp().appendingPathComponent("spend.json"), l = CostLedger(file: f)
        try l.record(costUSD: 500, for: UUID()); XCTAssertFalse(l.isOverLimit); XCTAssertEqual(CostLedger(file: f).spentTodayEUR, 500, "still counted")
        try Data("{".utf8).write(to: f); XCTAssertFalse(CostLedger(file: f).isOverLimit)
    }
    func testOverLimitStopsActions() async {
        let l = CostLedger(limitEUR: 2); try? l.record(costUSD: 5, for: UUID()); let r = Rig(Scenes.shop, ledger: l), v = await r.review(.scroll(element: nil, lines: 1), Scenes.shop); XCTAssertNil(v.authorized)
    }

    // MARK: Dry run and log
    func testDryRunNeverAsksOrAllows() async {
        let s = Scenes.compose(), r = Rig(s, dry: true)
        for a in [Action.press(element: 4), .scroll(element: nil, lines: 1), .key("cmd+return"), .openURL("https://apple.com"), .openApp("Notes")] { let v = await r.review(a, s); guard case .dryRun = v else { XCTFail("\(a)"); continue } }
        XCTAssertEqual(r.presenter.cards.count, 0)
        let v = await r.review(.openApp("1Password"), s); XCTAssertNotNil(v.refusal)
    }
    func testLogHoldsNoContent() async throws {
        let dir = temp(), f = dir.appendingPathComponent("a/actions.log"), s = Scenes.compose(body: "TOPSECRETBODY", extra: [b(10, "Invoice TOPSECRETROW", "AXRow"), b(11, "Pay 4.200 € to zoe@x.com now please thanks")])
        let r = Rig(s, log: ActionLog(file: f))
        for a in [Action.press(element: 4), .setText(element: 3, "TOPSECRETTEXT"), .press(element: 10), .press(element: 11), .openURL("https://x.example/?q=TOPSECRETURL"), .key("cmd+n"), .openApp("TOPSECRETAPP")] { _ = await r.review(a, s) }
        r.gate.log("typed TOPSECRETLINE into field", request: UUID())
        let t = try String(contentsOf: f, encoding: .utf8)
        XCTAssertFalse(t.contains("TOPSECRET")); XCTAssertFalse(t.lowercased().contains("topsecret")); XCTAssertFalse(t.contains("zoe")); XCTAssertFalse(t.contains("4.200")); XCTAssertFalse(t.contains("marie")); XCTAssertTrue(t.contains("\"Send\"")); XCTAssertTrue(t.contains("approved by you"))
        XCTAssertEqual(t.split(separator: "\n").count, 8)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: f.path)[.posixPermissions] as? Int, 0o600); XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: f.deletingLastPathComponent().path)[.posixPermissions] as? Int, 0o700)
    }
    func testLogRotatesAndIgnoresPlantedLinks() throws {
        let dir = temp(), f = dir.appendingPathComponent("l.log"), l = ActionLog(file: f, maxBytes: 600, keep: 2)
        for i in 0..<40 { l.write(.init(at: Date(), request: "r", kind: "key", app: "A", label: "\(i)", result: "allowed")) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted(), ["l.log", "l.log.1", "l.log.2"])
        let victim = dir.appendingPathComponent("victim"); try Data().write(to: victim); let link = dir.appendingPathComponent("link.log"); try FileManager.default.createSymbolicLink(at: link, withDestinationURL: victim)
        ActionLog(file: link).write(.init(at: Date(), request: "", kind: "", app: "", label: "", result: "")); XCTAssertEqual(try Data(contentsOf: victim).count, 0)
    }
}
