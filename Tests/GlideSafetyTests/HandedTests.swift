import XCTest
import GlideKit
@testable import GlideSafety

/// What a step from Claude may do at the gate, and above all what it still may not.
final class HandedTests: XCTestCase {
    let dkim = "v=DKIM1; k=rsa; p=MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQC7vQ0mT2xYb9Lr4ZkPq81sNwEo5uJdHc3RfGa6KtXyVi0Bn"
    func form(_ v: String = "", _ label: String = "Value") -> Snapshot { snap(Apps.chrome, "DNS records", [bar("registrar.example/dns"), b(1, label, "AXTextField", value: v, web: true), b(2, "Save", web: true)]) }
    func gate(_ h: Handed?, _ a: Action, _ s: Snapshot, _ r: Request = req("Add the TXT record"), rig: Rig? = nil) async -> (Verdict, Int) { let g = rig ?? Rig(s, answer: { _ in false }); let v = await Handed.$now.withValue(h) { await g.review(a, s, r) }; return (v, g.presenter.cards.count) }

    func testAPublicRecordMayBeWrittenAndNothingThatIsAKey() async {
        let h = Handed(values: [dkim], records: [dkim])
        var (v, n) = await gate(h, .setText(element: 1, dkim), form()); XCTAssertNotNil(v.authorized, v.refusal ?? ""); XCTAssertEqual(n, 0)
        (v, n) = await gate(nil, .setText(element: 1, dkim), form()); XCTAssertNotNil(v.authorized, "asked by the user, the public half of a mail key is no secret"); XCTAssertEqual(n, 0)
        (v, n) = await gate(Handed(values: [], records: []), .setText(element: 1, dkim), form()); XCTAssertNil(v.authorized, "from a session, only a record that stands in it")
        (v, n) = await gate(h, .setText(element: 1, dkim + "x"), form()); XCTAssertNil(v.authorized, "only the very same letters")
        (v, n) = await gate(h, .setText(element: 1, dkim), form("", "Password")); XCTAssertNil(v.authorized, "never into a password field")
        (v, n) = await gate(h, .appendText(element: 1, dkim), form("before ")); XCTAssertNil(v.authorized)
        for key in ["x-verification=sk_\("live")_madeupmadeupmadeup12", "ghp_madeupmadeupmadeupmadeup123456", "x-verify=0x" + String(repeating: "a1", count: 32)] { (v, n) = await gate(Handed(values: [key], records: [key]), .setText(element: 1, key), form()); XCTAssertNil(v.authorized, key) }
    }
    func testAChatIsAskedAboutALongCode() async {
        let (v, n) = await gate(Handed(values: [dkim], records: [dkim]), .setText(element: 1, dkim), form(), req("Add the TXT record", .chat(client: "claude-code"))); XCTAssertNil(v.authorized); XCTAssertEqual(n, 1)
    }
    func testValuesFromTheSessionNeedNoCardAndOthersDo() async {
        let session = snap(app("com.anthropic.claudefordesktop", "Claude"), "Claude", [], text: "value 203.0.113.42 and order ab12cd34ef")
        for (h, free) in [(Handed(values: ["ab12cd34ef"]), true), (Handed(values: ["other"]), false), (nil, false)] as [(Handed?, Bool)] {
            let g = Rig(form(), answer: { _ in false }); g.gate.observe(session); let (v, n) = await gate(h, .setText(element: 1, "ab12cd34ef"), form(), rig: g); XCTAssertEqual(v.authorized != nil, free); XCTAssertEqual(n, free ? 0 : 1)
        }
        // Without the mark the words of a request are the user's own. With it they came from a screen, and do not count.
        let g = Rig(form(), answer: { _ in false }); g.gate.observe(session); let (v, _) = await gate(Handed(), .setText(element: 1, "ab12cd34ef"), form(), req("type ab12cd34ef"), rig: g); XCTAssertNil(v.authorized)
        let f = Rig(form(), answer: { _ in false }); f.gate.observe(session); var r = req(); r.handsFree = true; let (w, _) = await gate(Handed(values: ["ab12cd34ef"]), .setText(element: 1, "ab12cd34ef"), form(), r, rig: f); XCTAssertNil(w.authorized)
    }
    func testACarefulStepIsNeverWavedThrough() async {
        let s = snap(Apps.chrome, "DNS", [bar("registrar.example/dns"), b(1, "Delete record", web: true), b(2, "Pay now", web: true)])
        // The very same words clear it when the user says them, and never when they came from a session, whatever the step was taken for.
        for (h, cards) in [(Handed(careful: true), 1), (Handed(), 1), (nil, 0)] as [(Handed?, Int)] { let g = Rig(s, answer: { _ in false }); g.gate.judge = { _ in true }; let (v, n) = await gate(h, .press(element: 1), s, req("Delete the record"), rig: g); XCTAssertEqual(n, cards); XCTAssertEqual(v.authorized != nil, cards == 0) }
        let odd = snap(Apps.chrome, "DNS", [bar("registrar.example/dns"), b(1, "Frobnicate zone", web: true)]), o = Rig(odd, answer: { _ in false }); o.gate.judge = { _ in true }
        let (w, none) = await gate(Handed(), .press(element: 1), odd, req("Add the A record"), rig: o); XCTAssertNotNil(w.authorized, "an ordinary button still needs no card"); XCTAssertEqual(none, 0)
        let g = Rig(s, answer: { _ in false }); g.gate.judge = { _ in true }; let (v, n) = await gate(Handed(), .press(element: 2), s, req("Pay the domain"), rig: g); XCTAssertNil(v.authorized); XCTAssertEqual(n, 1, "paying always asks")
    }
    func testAPlainStepCannotSendOrDelete() async {
        let s = snap(Apps.chrome, "DNS", [bar("registrar.example/dns"), b(1, "Delete record", web: true), b(2, "Send", web: true)])
        for id in [1, 2] { let g = Rig(s, answer: { _ in false }); g.gate.judge = { _ in true }; let (v, n) = await gate(Handed(), .press(element: id), s, req("Add the A record. Exact values: Type = A"), rig: g); XCTAssertNil(v.authorized); XCTAssertEqual(n, 1) }
    }

    // MARK: the report
    let report = "Report from Skyglide. 1) Add the A record: done."
    func chat(_ a: AppRef, _ v: String, url: String? = nil, more: [ScreenElement] = []) -> Snapshot { snap(a, "Claude", (url.map { [bar($0)] } ?? []) + [b(1, "Write your prompt to Claude", "AXTextArea", value: v, web: true), b(2, "Send message", web: true), b(3, "Share", web: true)] + more) }
    func testTheReportGoesOnlyWhereItBelongs() async {
        let claude = app("com.anthropic.claudefordesktop", "Claude"), h = Handed(report: report), r = req("do what Claude asks")
        func free(_ s: Snapshot, _ a: Action, _ h: Handed?, _ r: Request) async -> Bool { let g = Rig(s, answer: { _ in false }); g.gate.judge = { _ in false }; let (v, n) = await gate(h, a, s, r, rig: g); return v.authorized != nil && n == 0 }
        var ok = await free(chat(claude, report), .press(element: 2), h, r); XCTAssertTrue(ok); ok = await free(chat(claude, report), .key("return"), h, r); XCTAssertTrue(ok)
        ok = await free(chat(Apps.chrome, report, url: "https://claude.ai/chat/1"), .press(element: 2), h, r); XCTAssertTrue(ok)
        for (why, s, a, hh, rr) in [
            ("no report", chat(claude, report), .press(element: 2), nil, r), ("other words", chat(claude, report + " and more"), .press(element: 2), h, r), ("another button", chat(claude, report), .press(element: 3), h, r),
            ("another site", chat(Apps.chrome, report, url: "https://claude.ai.evil.example/chat"), .press(element: 2), h, r), ("another chat app", chat(Apps.slack, report), .press(element: 2), h, r),
            ("a second filled field", chat(claude, report, more: [b(4, "Notes", "AXTextField", value: "x")]), .press(element: 2), h, r), ("a chat", chat(claude, report), .press(element: 2), h, req("x", .chat(client: "c"))),
            ("hands free", chat(claude, report), .press(element: 2), h, { var q = r; q.handsFree = true; return q }()), ("a terminal", snap(Apps.terminal, "claude", [b(1, "shell", "AXTextArea", value: report)]), .key("return"), h, r),
        ] as [(String, Snapshot, Action, Handed?, Request)] { let x = await free(s, a, hh, rr); XCTAssertFalse(x, why) }
    }
}
