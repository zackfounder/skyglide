import XCTest
import GlideKit
@testable import GlideSafety

/// Ways past the card for records that a second reader found. Each one must ask.
final class RecordReviewTests: XCTestCase {
    private let said = "Add an A record for shop.lumen.test that points to 203.0.113.24"
    private let wrote: [Action] = [.setText(element: 1, "shop.lumen.test"), .setText(element: 2, "203.0.113.24")]
    private func form(_ name: String = "shop.lumen.test", _ value: String = "203.0.113.24", window: String = "lumen.test DNS record | Hearthname", more: [ScreenElement] = []) -> Snapshot {
        snap(Apps.chrome, window, [bar("dash.hearthname.example/x"), b(1, "Name", "AXTextField", value: name, web: true), b(2, "IPv4 address", "AXTextField", value: value, web: true), b(3, "Save", web: true)] + more)
    }
    private func cards(_ s: Snapshot, _ r: Request, press id: Int = 3, _ before: [Action] = []) async -> Int {
        let rig = Rig(s); for a in before { _ = await rig.review(a, s, r) }; let n = rig.presenter.cards.count
        _ = await rig.review(.press(element: id), s, r); return rig.presenter.cards.count - n
    }
    private func table() -> Snapshot {
        var e = [bar("dash.hearthname.example/domains/lumen.test/dns")]
        for (i, n) in ["old-check.lumen.test", "a.lumen.test"].enumerated() {
            let y = 100 + 40 * i
            e += [ScreenElement(id: 10 * i + 1, role: "text", label: "TXT", isWeb: true, frame: CGRect(x: 80, y: y, width: 90, height: 24)), ScreenElement(id: 10 * i + 2, role: "text", label: n, isWeb: true, frame: CGRect(x: 280, y: y, width: 180, height: 24)), ScreenElement(id: 100 + i, role: "button", label: "Delete", isWeb: true, frame: CGRect(x: 600, y: y, width: 90, height: 24))]
        }
        return snap(Apps.chrome, "lumen.test DNS | Hearthname", e)
    }

    func testARecordThatMustStayIsNotDeletedWithoutAsking() async {
        for t in ["Delete all the TXT records except old-check.lumen.test", "Delete the TXT record a.lumen.test but keep old-check.lumen.test", "Leave the TXT record old-check.lumen.test as it is", "Delete the TXT record a.lumen.test, then add a note to old-check.lumen.test", "Supprime les TXT sauf old-check.lumen.test", "Supprime le TXT a.lumen.test et garde old-check.lumen.test",
                  "How do I delete the TXT record old-check.lumen.test?", "What happens if I delete the TXT record old-check.lumen.test", "Comment supprimer le TXT old-check.lumen.test ?", "Ask me before you delete the TXT record old-check.lumen.test"] {
            let n = await cards(table(), req(t), press: 100); XCTAssertEqual(n, 1, t)
        }
        for t in ["Delete the TXT record old-check.lumen.test.", "Remove the TXT record old-check.lumen.test from lumen.test, then tell me", "Supprime le TXT old-check.lumen.test et dis-moi quand c’est fait"] { let n = await cards(table(), req(t), press: 100); XCTAssertEqual(n, 0, t) }
    }
    func testWhatElseGoesWithItAsks() async {
        let said = "Delete the TXT record old-check.lumen.test"
        for (more, want) in [("", 0), (" This stops working within minutes.", 0), (" All records of this name go with it.", 1)] {
            let s = snap(Apps.chrome, "lumen.test DNS | Hearthname", [bar("dash.hearthname.example/x"), b(1, said + "?" + more, "AXStaticText", web: true), b(2, "Delete record", web: true)])
            let n = await cards(s, req(said), press: 2); XCTAssertEqual(n, want, more)
        }
    }
    func testAQuestionOrAWaitIsNoOrderToSave() async {
        for t in ["How do I add an A record for shop.lumen.test that points to 203.0.113.24?", said + " and ask me before you save", said + ", mais demande-moi avant d’enregistrer", "Should I point shop.lumen.test to 203.0.113.24"] { let n = await cards(form(), req(t), wrote); XCTAssertEqual(n, 1, t) }
        var r = req("Stop, cancel that"); r.before = [said]; let n = await cards(form(), r, wrote); XCTAssertEqual(n, 1)
    }
    func testWhatWasPastedIsNotTheUsersWords() async {
        for a in [Action.key("cmd+v"), .key("cmd+shift+v"), .menu(["Edit", "Paste"]), .menu(["Édition", "Coller"])] {
            let n = await cards(form("shop.lumen.test", ""), req("Point shop.lumen.test to 203.0.113.24"), [.setText(element: 1, "shop.lumen.test"), a]); XCTAssertEqual(n, 1, "\(a)")
        }
    }
    func testAValueNobodySaidIsSeen() async {
        var n = await cards(form("shop.lumen.test", "192.0.2.66"), req(said)); XCTAssertEqual(n, 1, "the page filled it in")
        n = await cards(form("shop.lumen.test", "192.0.2.66"), req(said), [wrote[0]]); XCTAssertEqual(n, 1, "only the name was written")
        var r = req("ok, save it for shop.lumen.test"); r.before = ["Point shop.lumen.test to the new address"]
        n = await cards(form("shop.lumen.test", "192.0.2.66"), r); XCTAssertEqual(n, 1, "it was written for the request before")
        n = await cards(form("shop.lumen.test", "198.51.100.1"), req("Point shop.lumen.test to 203.0.113.24 with priority 10"), [.appendText(element: 2, "10")]); XCTAssertEqual(n, 1, "198.51.100.110 was never said")
        n = await cards(form(more: [b(5, "TTL", "AXTextField", value: "3600", web: true)]), req(said), wrote); XCTAssertEqual(n, 0, "a number the form comes with")
        n = await cards(form("api.lumen.test", "198.51.100.20"), req("Set the TTL of api.lumen.test to 5 minutes")); XCTAssertEqual(n, 0, "what the record already held")
    }
    func testAnotherDomainInTheAddressAsks() async {
        var s = form("shop.lumen.test", window: "DNS record | Hearthname"); s.address = "dash.hearthname.example/domains/ember.test/dns"
        var n = await cards(s, req(said), wrote); XCTAssertEqual(n, 1); s.address = "dash.hearthname.example/domains/lumen.test/dns"; n = await cards(s, req(said), wrote); XCTAssertEqual(n, 0)
    }
    func testWhatTheFormAlsoDoesIsAskedAbout() async {
        for t in ["This will overwrite every record you have", "By saving you accept the new terms", "Saving resets the zone: replace all records"] { let n = await cards(form(more: [b(5, t, "AXStaticText", web: true)]), req(said), wrote); XCTAssertEqual(n, 1, t) }
        let n = await cards(form(more: [b(5, "Delete record", web: true)]), req(said), wrote); XCTAssertEqual(n, 0, "a button beside it is only a choice")
    }
    func testAProofOfWhoSomebodyIsStaysClosed() {
        for no in ["account-verification=", "email-verification=", "sms-verification=", "session-verification=", "auth-code-validation=", "wallet-seed-verify="] { XCTAssertFalse(PublicRecord.isPublic(no + "aB3xZk9QwErTy8uIoP1aSdFgHj"), no) }
        for ok in ["findlight-site-verification=", "roost-domain-verification="] { XCTAssertTrue(PublicRecord.isPublic(ok + "aB3xZk9QwErTy8uIoP1aSdFgHj"), ok) }
    }
    func testNeitherTheLogNorTheRefusalHoldsAValue() async throws {
        let dir = temp(), file = dir.appendingPathComponent("actions.log"), s = form("", ""), token = "findlight-site-verification=aB3xZk9QwErTy8uIoP1aSdF", rig = Rig(s, log: ActionLog(file: file))
        _ = await rig.review(.setText(element: 2, token), s, req("add it")); let v = await rig.review(.setText(element: 2, "aB3xZk9QwErTy8uIoP1aSdFgHj"), s, req("add it"))
        XCTAssertFalse(v.refusal!.contains("aB3x")); let log = try String(contentsOf: file, encoding: .utf8); XCTAssertFalse(log.isEmpty); XCTAssertFalse(log.contains("aB3x")); XCTAssertFalse(log.contains("findlight"))
    }
}
