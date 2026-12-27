import XCTest
import GlideKit
@testable import GlideBrain

/// Long values travel by reference and are compared by code.
final class ExactTests: XCTestCase {
    private let key = "v=DKIM1; k=rsa; p=MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQ" + String(repeating: "aB3x/Zk9+Qw", count: 14) + "QIDAQAB"
    private let ref = AppRef(name: "Browser", bundleID: "test.browser", pid: 1)
    private func shot(_ e: [ScreenElement], window: String = "Records", page: String = "", address: String = "") -> Snapshot { var s = Snapshot(app: ref, window: window, elements: e, text: "", takenAt: Date()); s.page = page; s.address = address; return s }
    private func text(_ id: Int, _ t: String) -> ScreenElement { ScreenElement(id: id, role: "text", label: t, isWeb: true) }

    func testTheLines() {
        XCTAssertEqual(Step.parse("keep|e4|mail key"), .keep(4, "mail key")); XCTAssertEqual(Step.parse("put|e9|Mail Key"), .put(9, "mail key"))
        for bad in ["keep|e4", "keep|e4|", "put|e4|", "put|x|a", "keep|e4|a|b", "put|e4|v=DKIM1; k=rsa; p=abc"] { if case .invalid = Step.parse(bad) {} else { XCTFail(bad) } }
    }
    func testACutTextIsNeverTakenForTheWhole() {
        let cut = String(key.prefix(48)) + "…"
        if case .cut = Carried.text(of: 1, on: shot([text(1, cut)])) {} else { XCTFail() }
        if case .whole(let t) = Carried.text(of: 1, on: shot([text(1, cut)], page: "TXT\n\(key)\nCopy")) { XCTAssertEqual(t, key) } else { XCTFail() }
        // Two values that begin alike: nobody can tell which one it is.
        if case .cut = Carried.text(of: 1, on: shot([text(1, cut)], page: key + "\n" + key.dropLast(3) + "xyz")) {} else { XCTFail() }
        if case .cut = Carried.text(of: 1, on: shot([text(1, cut)], page: cut)) {} else { XCTFail() }
        if case .whole(let t) = Carried.text(of: 1, on: shot([ScreenElement(id: 1, role: "field", label: "Value", value: "abc")])) { XCTAssertEqual(t, "abc") } else { XCTFail() }
    }
    func testASlipOfThePenIsSeen() {
        let c = Carried(); c.see(shot([text(1, key)]))
        let wrong = key.replacingOccurrences(of: "QIDAQAB", with: "QlDAQAB")
        XCTAssertNil(c.slip(key, asked: "")); XCTAssertNotNil(c.slip(wrong, asked: "")); XCTAssertNil(c.slip(wrong, asked: ""), "said once, then it may be meant")
        XCTAssertNotNil(c.slip(String(key.dropLast(30)), asked: "")); XCTAssertNil(c.slip("p=" + String(repeating: "zY8w", count: 12), asked: "")); XCTAssertNil(c.slip("203.0.113.7", asked: ""))
        let own = Carried(); own.see(shot([text(1, key)])); XCTAssertNil(own.slip(wrong, asked: "Set it to \(wrong)"), "the user's own words are never corrected")
        XCTAssertFalse(c.slip(key + "x", asked: "")?.contains(String(key.suffix(40))) ?? false)
    }
    func testADomainWrittenTwice() {
        XCTAssertEqual(Exact.doubled("shop.lumen.test", on: ["A shop.lumen.test.lumen.test 1.2.3.4"])?.part, "shop"); XCTAssertEqual(Exact.doubled("lumen.test", on: ["lumen.test.lumen.test"])?.part, "@"); XCTAssertEqual(Exact.doubled("_dmarc.a.co.uk", on: ["_dmarc.a.co.uk.a.co.uk"])?.part, "_dmarc")
        XCTAssertNil(Exact.doubled("shop.lumen.test", on: ["shop.lumen.test"])); XCTAssertNil(Exact.doubled("203.0.113.7", on: ["203.0.113.7"])); XCTAssertNil(Exact.doubled("hello", on: ["hello hello"]))
    }
    func testAnotherDomain() {
        func at(_ w: String, _ a: String, _ asked: String) -> String? { Place.wrong(shot([], window: w, address: a), asked: asked)?.here }
        XCTAssertEqual(at("lumen-shop.test DNS | Hearthname", "dash.hearthname.example/domains/lumen-shop.test/dns", "On lumen.test, point api to 203.0.113.66"), "lumen-shop.test")
        XCTAssertNil(at("lumen.test DNS", "dash.hearthname.example/domains/lumen.test/dns", "point api.lumen.test to edge.host.example")); XCTAssertNil(at("Records", "dash.hearthname.example/dns", "On lumen.test, add a record"))
        XCTAssertNil(at("lumen-shop.test DNS", "dash.hearthname.example/domains/lumen-shop.test", "Add a record for the shop")); XCTAssertNil(at("notes.md", "code.example/a/notes.md", "On lumen.test, change the readme")); XCTAssertNil(at("Deals | booking.example", "booking.example/x", "Find lumen.test"))
    }

    /// Kept on one page, put on another: what is typed is the text itself, and no prompt after it holds the name and the text together.
    func testKeepAndPut() async {
        let r = Rig(fast: [.say("keep|e20|mail key\nurl|https://dash.example"), .say("put|e1|mail key"), .say("done|Added the key."), .say("done|Added the key.")], strong: [.say("done|Added the key.")])
        r.world.added = [text(20, key)]
        let out = await r.ask("Put the mail key into the record")
        XCTAssertEqual(out.kind, .done, out.text); XCTAssertTrue(r.gate.reviewed.contains { $0.0 == .setText(element: 1, key) }); XCTAssertEqual(r.world.text["Letter"], key)
        XCTAssertTrue(r.fast.prompts.dropFirst().contains { $0.contains("mail key (\(key.count) characters") })
        XCTAssertTrue((r.fast.prompts + r.strong.prompts).contains { $0.contains("Compared character by character: mail key") })
    }
    func testWhatWasNeverKeptIsNotTyped() async {
        let r = Rig(fast: [.say("put|e1|mail key"), .say("cannot|There is no key here.")], strong: [.say("cannot|There is no key here.")])
        _ = await r.ask("Put the mail key into the record"); XCTAssertEqual(r.world.text["Letter"], "Dear Lea"); XCTAssertTrue(r.gate.reviewed.isEmpty)
    }
    func testNothingIsChangedOnAnotherDomainsPage() async {
        let r = Rig(fast: [.say("set|e1|203.0.113.66"), .say("cannot|lumen.test is not here.")], strong: [.say("cannot|lumen.test is not here.")])
        r.world.window = "lumen-shop.test DNS"; r.world.address = "dash.example/domains/lumen-shop.test"; r.world.web = true
        _ = await r.ask("On lumen.test, point api to 203.0.113.66"); XCTAssertTrue(r.gate.reviewed.isEmpty); XCTAssertEqual(r.world.text["Letter"], "Dear Lea")
        XCTAssertTrue((r.fast.prompts + r.strong.prompts).contains { $0.contains("this page is about lumen-shop.test") })
    }
    func testAQuestionOfThePageIsNotTheEnd() {
        func button(_ id: Int, _ l: String) -> ScreenElement { ScreenElement(id: id, role: "button", label: l, isWeb: true) }
        let before = shot([text(1, "old-check.lumen.test"), button(2, "Delete")])
        XCTAssertTrue(Lines.opened(shot([text(1, "old-check.lumen.test"), button(2, "Delete"), text(3, "Delete the TXT record?"), button(4, "Delete record")]), from: before, pressed: "Delete"))
        XCTAssertFalse(Lines.opened(shot([text(3, "Record deleted")]), from: before, pressed: "Delete"))
        XCTAssertFalse(Lines.opened(shot([text(1, "Need help?"), button(2, "Pause")]), from: shot([text(1, "Need help?"), button(2, "Play")]), pressed: "Play"), "a question that was there before means nothing")
    }
    func testDeleteIsDoneOnlyAfterTheQuestion() async {
        let r = Rig(fast: [.say("press|e40\ndone|The record is deleted."), .say("press|e41\ndone|The record is deleted."), .say("done|The record is deleted."), .say("done|The record is deleted.")], strong: [.say("done|The record is deleted."), .say("done|The record is deleted.")])
        r.world.web = true; r.world.added = [text(39, "old-check.lumen.test"), ScreenElement(id: 40, role: "button", label: "Delete", isWeb: true)]
        r.world.onPerform = { [w = r.world, t = text(42, "Delete the TXT record old-check.lumen.test?")] a in
            w.lock.withLock { if a == .press(element: 40) { w.added += [t, ScreenElement(id: 41, role: "button", label: "Delete record", isWeb: true)] } else if a == .press(element: 41) { w.added = [] } }
        }
        let out = await r.ask("Delete the record old-check.lumen.test"); XCTAssertEqual(out.kind, .done, out.text)
        XCTAssertEqual(r.world.performed.filter { $0 == .press(element: 41) }.count, 1, "the page's question was answered before it was called done")
    }
}
