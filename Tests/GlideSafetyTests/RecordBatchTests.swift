import GlideKit
import XCTest
@testable import GlideSafety

/// Three records, one card. And the fourth, or one with another letter, asks again.
final class RecordBatchTests: XCTestCase {
    private let want = [("TXT", "send.lumen.test", "v=spf1 include:_spf.mailroost.example ~all", ""), ("MX", "send.lumen.test", "mx.mailroost.example", "10"), ("TXT", "_dmarc.lumen.test", "v=DMARC1; p=none", "")]
    private func table(_ rows: [(String, String, String, String)], host: String = "app.mailroost.example", window: String = "lumen.test | Mailroost") -> Snapshot {
        var e = [bar(host + "/domains/lumen.test")], n = 10
        for r in rows { for t in [r.0, r.1, (r.3.isEmpty ? "" : "Priority \(r.3), ") + r.2] { e.append(b(n, t, "AXStaticText", web: true)); n += 1 } }
        return snap(Apps.chrome, window, e)
    }
    private func form(_ r: (String, String, String, String), heading: String = "Add a record to lumen.test", more: [ScreenElement] = [], host: String = "dash.hearthname.example", window: String = "lumen.test DNS record | Hearthname", button: String = "Save") -> Snapshot {
        snap(Apps.chrome, window, [bar(host + "/domains/lumen.test/dns/record"), b(1, heading, "AXHeading", web: true), b(2, "Type", "AXPopUpButton", value: r.0, web: true), b(3, "Name", "AXTextField", value: r.1, web: true), b(4, "Content", "AXTextField", value: r.2, web: true), b(5, "Priority", "AXTextField", value: r.3, web: true), b(6, "TTL", "AXPopUpButton", value: "Auto", web: true), b(7, button, web: true)] + more)
    }
    private func rig(answer: Bool = true, _ seen: [Snapshot]) -> Rig { let r = Rig(form(want[0]), answer: { _ in answer }); r.gate.judge = { _ in false }; seen.forEach(r.gate.observe); return r }
    private func save(_ r: Rig, _ s: Snapshot, _ q: Request) async -> Bool { r.eyes.snap = s; return await r.gate.review(.press(element: 7), app: Apps.chrome, snapshot: s, request: q).authorized != nil }
    private let ask = req("Set up Mailroost for lumen.test: add the three records it shows to my DNS at Hearthname")

    func testOneCardForAllThree() async {
        let r = rig([table(want)]); for w in want { let ok = await save(r, form(w), ask); XCTAssertTrue(ok, w.0) }
        XCTAssertEqual(r.presenter.cards.count, 1); let c = r.presenter.cards[0]
        XCTAssertEqual(c.title, "Add these 3 DNS records?"); for w in want { XCTAssertTrue(c.rows.contains { $0.value.contains(w.0) && $0.value.contains(w.1) && $0.value.contains(w.2) }, w.2) }
        XCTAssertNil(c.warning); XCTAssertTrue(c.rows.contains { $0.label == "Site" && $0.value == "dash.hearthname.example" })
    }
    func testTheShortNameIsTheSameRecord() async {
        let r = rig([table(want)]); for (w, n) in zip(want, ["send", "send", "_dmarc"]) { let ok = await save(r, form((w.0, n, w.2, w.3)), ask); XCTAssertTrue(ok) }; XCTAssertEqual(r.presenter.cards.count, 1)
    }
    func testWhatWasNotOnTheCardAsksAgain() async {
        let others = [("TXT", "send.lumen.test", "v=spf1 include:_spf.evil.example ~all", ""), ("MX", "send.lumen.test", "mx.mailroost.example", "20"), ("CNAME", "send.lumen.test", "mx.mailroost.example", ""), ("TXT", "lumen.test", want[2].2, ""), ("A", "www.lumen.test", "203.0.113.9", "")]
        for o in others { let r = rig([table(want)]); let a = await save(r, form(want[0]), ask); XCTAssertTrue(a); _ = await save(r, form(o), ask); XCTAssertEqual(r.presenter.cards.count, 2, "\(o)") }
        // Another site, another request, an existing record being changed, one more filled field.
        for (s, q, why) in [(form(want[1], host: "dash.other.example"), ask, "site"), (form(want[1]), req("and now the rest"), "request"), (form(want[1], heading: "Edit a record of lumen.test"), ask, "edit"), (form(want[1], more: [b(9, "Forward copies to", "AXTextField", value: "x", web: true)]), ask, "field"), (form(want[1], window: "lumen.example DNS record | Hearthname"), ask, "zone")] {
            let r = rig([table(want)]); let a = await save(r, form(want[0]), ask); XCTAssertTrue(a)
            let n = r.presenter.cards.count; _ = await save(r, s, q); XCTAssertEqual(r.presenter.cards.count, n + 1, why)
        }
    }
    func testANoIsANoForAll() async {
        let r = rig(answer: false, [table(want)]); for w in want { let ok = await save(r, form(w), ask); XCTAssertFalse(ok) }
    }
    func testAloneItIsTheUsualCard() async {
        for seen in [[], [table([want[0]])], [table(Array(want[1...]))]] as [[Snapshot]] { let r = rig(seen); _ = await save(r, form(want[0]), ask); XCTAssertEqual(r.presenter.cards.map(\.title), ["Submit this?"]) }
        // What is in the DNS already is not listed, and neither is a value that was cut off.
        let r = rig([table(want + [("TXT", "k1._domainkey.lumen.test", "v=DKIM1; k=rsa; p=MIGfMA0…", "")]), table([want[1]], host: "dash.hearthname.example", window: "lumen.test DNS | Hearthname")]); _ = await save(r, form(want[0]), ask)
        XCTAssertEqual(r.presenter.cards.map(\.title), ["Add these 2 DNS records?"])
    }
    func testRulesOfTheUserStay() async {
        let p = AppPolicy(); try? p.set(.ask, for: Apps.chrome.bundleID); let r = Rig(form(want[0]), policy: p); r.gate.observe(table(want))
        for w in want { let ok = await save(r, form(w), ask); XCTAssertTrue(ok) }; XCTAssertEqual(r.presenter.cards.count, 3)
        let q = rig([table(want)]); let a = await save(q, form(want[0]), ask); XCTAssertTrue(a); q.eyes.snap = form(want[1])
        let del = snap(Apps.chrome, "lumen.test DNS | Hearthname", [bar("dash.hearthname.example/domains/lumen.test/dns"), b(1, "Delete record", web: true)]); q.eyes.snap = del
        _ = await q.gate.review(.press(element: 1), app: Apps.chrome, snapshot: del, request: ask); XCTAssertEqual(q.presenter.cards.count, 2)
    }
    /// Steps from a Claude session: each is a request of its own, and they share one job.
    func testStepsFromClaudeShareOneCard() async {
        let r = rig([]), job = UUID(), plan = want.compactMap { DNSRecord(type: $0.0, name: $0.1, value: $0.2, priority: $0.3) }; XCTAssertEqual(plan.count, 3)
        for w in want {
            var h = Handed(values: [w.2], records: [w.2], careful: true); h.job = job; h.plan = plan
            let ok = await Handed.$now.withValue(h) { await save(r, form(w), req("Add the record")) }; XCTAssertTrue(ok)
        }
        XCTAssertEqual(r.presenter.cards.count, 1)
    }
}
