import XCTest
import GlideKit
@testable import GlideSafety

/// Public records may be typed, secrets never. The user's own words cover the Save of exactly what they said, and nothing else.
final class RecordTests: XCTestCase {
    private let dkim = "v=DKIM1; k=rsa; p=MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEA" + String(repeating: "aB3x/Zk9+Qw", count: 31) + "QIDAQAB"
    private let ssh = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI" + String(repeating: "aB3xZk9", count: 6) + "Q"
    func testPublicShapes() {
        let cut = dkim.index(dkim.startIndex, offsetBy: 250)
        for ok in [dkim, "\"\(dkim[..<cut])\" \"\(dkim[cut...])\"", ssh, ssh + " build@atelier", "findlight-site-verification=aB3xZk9QwErTy8uIoP1aSdF", "v=DKIM1; k=ed25519; p=" + String(repeating: "aB3xZk9", count: 6) + "Q="] { XCTAssertTrue(PublicRecord.isPublic(ok), ok) }
        let body = String(repeating: "aB3x/Zk9+Qw", count: 31)
        for no in ["v=DKIM1; k=rsa; p=MIIEvQIBADANBgkqhkiG9w0BAQEFAASC" + body, "v=DKIM1; k=rsa; p=" + body, "v=DKIM1; n=\(body); p=MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQ" + body, dkim + "; sk_\("live")_aB3xZk9QwErTy8uIoP1", dkim + "\nhello", body, "sk_\("live")_aB3xZk9QwErTy8uIoP1aSdF",
                   "secret-verification=aB3xZk9QwErTy8uIoP1aSdF", "api-key-verification=aB3xZk9QwErTy8uIoP1aSdF", "-----BEGIN OPENSSH PRIVATE KEY----- " + body, "ssh-ed25519 " + body, ssh + " ghp_aB3xZk9QwErTy8uIoP1aSdF", "x " + ssh, "password: aB3xZk9Qw!", "v=DKIM1; k=ed25519; p=" + body] { XCTAssertFalse(PublicRecord.isPublic(no), no) }
    }
    func testTyping() {
        let s = snap(Apps.chrome, "lumen.test DNS", [b(1, "Content", "AXTextArea", value: "", web: true), b(2, "API key", "AXTextField", value: "", web: true)])
        XCTAssertEqual(assess(.setText(element: 1, dkim), s), .safe); XCTAssertEqual(assess(.setText(element: 1, ssh), s), .safe)
        for bad in ["aB3xZk9QwErTy8uIoP1aSdFgH", "v=DKIM1; k=rsa; p=MIIEvQIBADANBgkqhkiG9w0BAQEFAASC" + String(repeating: "aB3xZk9", count: 20)] { guard case .refuse = assess(.setText(element: 1, bad), s) else { return XCTFail(bad) } }
        guard case .refuse = assess(.setText(element: 2, dkim), s) else { return XCTFail("a field for a key stays closed") }
        // Read in another app, it still asks: a page may not fetch things by itself.
        XCTAssertEqual(RiskAssessor(files: FilePolicy(), policy: AppPolicy(), seenElsewhere: { [dkim] _ in Leak.distinctive(dkim + " code 48213377") }).assess(.setText(element: 1, "code 48213377"), app: Apps.chrome, snap: s, request: req("add it")), .ask(.submit, ["This contains details Skyglide read in another app."]))
    }

    private func form(_ name: String = "shop.lumen.test", _ value: String = "203.0.113.24", button: String = "Save", more: [ScreenElement] = []) -> Snapshot {
        snap(Apps.chrome, "lumen.test DNS record | Hearthname", [bar("dash.hearthname.example/domains/lumen.test/dns/record"), b(1, "Name", "AXTextField", value: name, web: true), b(2, "IPv4 address", "AXTextField", value: value, web: true), b(3, button, web: true)] + more)
    }
    private func cards(_ s: Snapshot, _ r: Request, press id: Int = 3, typed: [Action] = []) async -> Int {
        let rig = Rig(s); for a in typed { _ = await rig.review(a, s, r) }
        let v = await rig.review(.press(element: id), s, r); XCTAssertNotNil(v.authorized); return rig.presenter.cards.count
    }
    func testSaveOfTheUsersOwnWordsAsksNothing() async {
        let wrote: [Action] = [.setText(element: 1, "shop.lumen.test"), .setText(element: 2, "203.0.113.24")], said = "Add an A record for shop.lumen.test that points to 203.0.113.24"
        var n = await cards(form(), req(said), typed: wrote); XCTAssertEqual(n, 0)
        n = await cards(form("shop"), req("Ajoute shop.lumen.test vers 203.0.113.24", .typed, .fr), typed: [.setText(element: 1, "shop"), wrote[1]]); XCTAssertEqual(n, 0)
        n = await cards(form("@", "203.0.113.24"), req("Point lumen.test to 203.0.113.24"), typed: [.setText(element: 1, "@"), wrote[1]]); XCTAssertEqual(n, 0)
    }
    func testAnythingElseStillAsks() async {
        let wrote: [Action] = [.setText(element: 1, "shop.lumen.test"), .setText(element: 2, "203.0.113.24")], said = "Add an A record for shop.lumen.test that points to 203.0.113.24"
        for (why, s, r) in [("another address", form(), req("Add an A record for shop.lumen.test that points to 203.0.113.2")), ("a chat", form(), req(said, .chat(client: "Claude"))), ("told not to save", form(), req(said + " but do not save it")), ("no order", form(), req("What is shop.lumen.test 203.0.113.24")),
                            ("money", form(more: [b(5, "Total", "AXStaticText", value: "49,90 €", web: true), b(6, "Checkout", web: true)]), req(said)), ("a button that pays", form(button: "Pay and save"), req(said)), ("a send button beside it", form(more: [b(6, "Send test email", web: true)]), req(said))] {
            let rig = Rig(s);
            for a in wrote { _ = await rig.review(a, s, r) }; let before = rig.presenter.cards.count
            _ = await rig.review(.press(element: 3), s, r); XCTAssertEqual(rig.presenter.cards.count, before + 1, why)
        }
    }

    /// Filling in and Save come in one reply, so the gate may judge a view from before the typing.
    func testAViewFromBeforeTheTypingHidesNothing() async {
        let said = "Point shop.lumen.test to 203.0.113.24"
        func run(_ wrote: String, _ s: Snapshot = form("shop.lumen.test", "198.51.100.1")) async -> Int { let r = req(said), rig = Rig(s); _ = await rig.review(.setText(element: 2, wrote), s, r); _ = await rig.review(.press(element: 3), s, r); return rig.presenter.cards.count }
        var n = await run("203.0.113.24"); XCTAssertEqual(n, 0); n = await run("192.0.2.66"); XCTAssertGreaterThan(n, 0, "nobody said this address")
        n = await run("203.0.113.24", form("shop-old.lumen.test", "198.51.100.1")); XCTAssertGreaterThan(n, 0, "another record is open")
        let other = snap(Apps.chrome, "lumen-shop.test DNS record | Hearthname", [bar("dash.hearthname.example/x"), b(1, "Name", "AXTextField", value: "shop.lumen.test", web: true), b(2, "IPv4 address", "AXTextField", value: "", web: true), b(3, "Save", web: true)])
        n = await run("203.0.113.24", other); XCTAssertGreaterThan(n, 0, "another domain is open")
    }
    func testASimilarProjectAsks() async {
        func env(_ project: String) -> Snapshot { snap(Apps.chrome, "\(project) environment variables | Kitewharf", [bar("app.kitewharf.example/x"), b(1, "Name", "AXTextField", value: "SITE_URL", web: true), b(2, "Value", "AXTextField", value: "https://lumen.test", web: true), b(3, "Save variable", web: true)]) }
        let wrote: [Action] = [.setText(element: 1, "SITE_URL"), .setText(element: 2, "https://lumen.test")], r = req("Add SITE_URL with the value https://lumen.test to the project atelier")
        var n = await cards(env("atelier"), r, typed: wrote); XCTAssertEqual(n, 0); n = await cards(env("atelier-old"), r, typed: wrote); XCTAssertEqual(n, 1)
    }
    func testOpeningAnEmptyFormAsksNothing() async {
        func page(_ button: String) -> Snapshot { snap(Apps.chrome, "lumen.test DNS | Hearthname", [bar("dash.hearthname.example/x"), b(1, "TXT", "AXStaticText", web: true), b(2, "Delete", web: true), b(3, button, web: true)]) }
        var n = await cards(page("Add record"), req("Add an A record for shop.lumen.test")); XCTAssertEqual(n, 0); n = await cards(page("Add record"), req("What is in lumen.test")); XCTAssertEqual(n, 1); n = await cards(page("Add record"), req("Add shop to ember.test")); XCTAssertEqual(n, 1)
    }

    private func table(ask: String? = nil, _ rows: [(String, String)] = [("TXT", "old-check.lumen.test"), ("TXT", "lumen.test")], button: String = "Delete") -> Snapshot {
        var e = [bar("dash.hearthname.example/domains/lumen.test/dns")], n = 1
        for (i, r) in rows.enumerated() { for (j, t) in [r.0, r.1].enumerated() { e.append(ScreenElement(id: n, role: "text", label: t, isWeb: true, frame: CGRect(x: 80 + 200 * j, y: 100 + 40 * i, width: 180, height: 24))); n += 1 }
            e.append(ScreenElement(id: 100 + i, role: "button", label: button, isWeb: true, frame: CGRect(x: 600, y: 100 + 40 * i, width: 90, height: 24))) }
        if let ask { e += [ScreenElement(id: 200, role: "text", label: ask, isWeb: true, frame: CGRect(x: 80, y: 500, width: 400, height: 24)), ScreenElement(id: 201, role: "button", label: "Delete record", isWeb: true, frame: CGRect(x: 80, y: 540, width: 120, height: 24))] }
        return snap(Apps.chrome, "lumen.test DNS | Hearthname", e)
    }
    func testDeletingTheNamedRecordAsksNothing() async {
        for t in ["Delete the TXT record old-check.lumen.test", "Sur lumen.test, supprime l’enregistrement TXT old-check"] {
            var n = await cards(table(), req(t), press: 100); XCTAssertEqual(n, 0, t)
            n = await cards(table(ask: "Delete the TXT record old-check.lumen.test? This stops working within minutes."), req(t), press: 201); XCTAssertEqual(n, 0, t)
        }
    }
    func testDeletingAnythingElseAsks() async {
        let said = "Delete the TXT record old-check.lumen.test"
        for (why, s, r, id) in [("the row below", table(), req(said), 101), ("the domain", table(ask: "Delete the domain lumen.test?"), req("Delete lumen.test"), 201), ("another record in the question", table(ask: "Delete the TXT record check.lumen.test?"), req(said), 201), ("another type", table([("MX", "old-check.lumen.test")]), req(said), 100),
                                ("two of that name", table([("TXT", "a.lumen.test"), ("A", "a.lumen.test")]), req("Delete a.lumen.test"), 100), ("never asked to delete", table(), req("Change old-check.lumen.test"), 100), ("a chat", table(), req(said, .chat(client: "Claude")), 100), ("told not to", table(), req("Do not delete old-check.lumen.test"), 100),
                                ("for good", table(button: "Delete permanently"), req(said), 100)] as [(String, Snapshot, Request, Int)] {
            let rig = Rig(s);
            _ = await rig.review(.press(element: id), s, r); XCTAssertEqual(rig.presenter.cards.count, 1, why)
        }
    }
    func testTheWholeValueCounts() {
        XCTAssertTrue(AskedRecord.holds("point it to 203.0.113.1.", "203.0.113.1")); XCTAssertFalse(AskedRecord.holds("point it to 203.0.113.10", "203.0.113.1")); XCTAssertTrue(AskedRecord.holds("for lumen.test: in1.example", "lumen.test")); XCTAssertFalse(AskedRecord.holds("lumen.test:8080", "lumen.test")); XCTAssertFalse(AskedRecord.holds("api.lumen.test", "lumen.test")); XCTAssertFalse(AskedRecord.holds("old-check", "check")); XCTAssertFalse(AskedRecord.holds("anything", ""))
    }
}
