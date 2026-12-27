import XCTest
import GlideKit
@testable import GlideBrain

/// What a second reader found about exact values: nothing may be called exact that is not.
final class ExactReviewTests: XCTestCase {
    private func shot(_ e: [ScreenElement], window: String = "Records", page: String = "", address: String = "") -> Snapshot { var s = Snapshot(app: AppRef(name: "Browser", bundleID: "test.browser", pid: 1), window: window, elements: e, text: "", takenAt: Date()); s.page = page; s.address = address; return s }
    private func whole(_ id: Int, _ s: Snapshot) -> String? { if case .whole(let t) = Carried.text(of: id, on: s) { return t }; return nil }

    func testAnEmptyFieldHoldsNothing() {
        let s = shot([ScreenElement(id: 1, role: "field", label: "Value", value: "", isWeb: true), ScreenElement(id: 2, role: "textarea", label: "Content", isWeb: true)])
        XCTAssertNil(whole(1, s), "the name of a field is not its text"); XCTAssertNil(whole(2, s))
    }
    func testAFieldIsNeverCut() {
        XCTAssertEqual(whole(1, shot([ScreenElement(id: 1, role: "textarea", label: "Note", value: "To be continued...")])), "To be continued...")
    }
    func testTheNextCellIsNotPartOfTheValue() {
        let cut = shot([ScreenElement(id: 1, role: "text", label: "findlight-proof=aB3x…", isWeb: true)], page: "TXT\tfindlight\nfindlight-proof=aB3xZk9Qw\t3600\tEdit")
        XCTAssertNil(whole(1, cut)); let clean = shot([ScreenElement(id: 1, role: "text", label: "findlight-proof=aB3x…", isWeb: true)], page: "findlight-proof=aB3xZk9Qw\n3600"); XCTAssertEqual(whole(1, clean), "findlight-proof=aB3xZk9Qw")
        XCTAssertNil(whole(1, shot([ScreenElement(id: 1, role: "text", label: "findlight-proof=aB3x…", isWeb: true)], page: "findlight-proof=aB3xZk9Qw Copy")))
        let mail = "v=DKIM1; k=rsa; p=MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQ"; func at(_ page: String) -> String? { whole(1, shot([ScreenElement(id: 1, role: "text", label: mail + "…", isWeb: true)], page: page)) }
        XCTAssertNil(at(mail + "KBgQabc Copy")); XCTAssertEqual(at(mail + "KBgQabc"), mail + "KBgQabc")
        XCTAssertEqual(whole(1, shot([ScreenElement(id: 1, role: "text", label: "The first words of…", isWeb: true)], page: "The first words of a longer line")), "The first words of a longer line")
    }
    func testAPartOfALongerValueIsNotTheSame() {
        let c = Carried(); XCTAssertNil(c.keep(1, as: "address", on: shot([ScreenElement(id: 1, role: "text", label: "203.0.113.2")]))); c.wrote("203.0.113.2")
        XCTAssertEqual(c.compared(shot([], page: "A shop.lumen.test 203.0.113.24")), []); XCTAssertEqual(c.compared(shot([], page: "A shop.lumen.test 1203.0.113.2")), [])
        XCTAssertEqual(c.compared(shot([], page: "A shop.lumen.test 203.0.113.2 Auto")).count, 1); XCTAssertEqual(c.compared(shot([], page: "\"203.0.113.2\"")).count, 1)
    }
    func testAnAddressForMailIsNoDomain() {
        XCTAssertEqual(Place.domains("Write to bob.smith@acme.example and first.last.name@acme.example"), []); XCTAssertEqual(Place.domains("Point api.lumen.test."), ["api.lumen.test"])
        XCTAssertNil(Place.wrong(shot([], window: "ember.test | Contact", address: "forms.example/x"), asked: "Fill in bob.smith@acme.example"))
    }
    /// A game presses many keys, and each goes through the same check. A long page may not be read again for every one.
    func testTheSamePageIsReadOnce() {
        let line = "Record aB3xZk9QwErTy8uIoP1aSdFgH points to edge.kitewharf.example and more words here\n", s = shot([], page: String(repeating: line, count: 200_000 / line.count)), c = Carried()
        func ms(_ f: () -> Void) -> Double { let t = nowMs(); f(); return nowMs() - t }
        let first = ms { c.see(s) }, more = ms { for _ in 0..<50 { c.see(s) } }; print("SEE first \(first) ms, fifty more \(more) ms"); XCTAssertLessThan(more, max(first, 5))
    }
}
