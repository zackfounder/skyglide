import XCTest
@testable import GlideBench
@testable import GlideBrain
import GlideKit

final class WideTests: XCTestCase {
    func testTheRequestsAreManyMixedAndOurOwn() {
        let f = WideSuite.first, all = WideSuite.all, texts = all.map { SimMac.fold($0.text) }
        XCTAssertEqual(f.count, 100); XCTAssertEqual(WideSuite.fresh.count, 25)
        XCTAssertEqual(f.filter(\.french).count, 50); XCTAssertGreaterThanOrEqual(Set(f.map(\.topic)).count, 20)
        XCTAssertEqual(Set(all.map(\.id)).count, all.count); XCTAssertEqual(Set(texts).count, all.count)
        let old = Set((Suite.all.map(\.text) + MacSuite.all.map(\.text) + WebSuite.all.map(\.bench.text)).map(SimMac.fold)); XCTAssertTrue(old.isDisjoint(with: texts))
    }
    /// Doing nothing and saying nothing passes nowhere: either plain code says no, or a judge has criteria to say it with.
    func testNothingPassesByItself() {
        for t in WideSuite.all {
            let m = t.mac(); XCTAssertEqual(WideBench.touched(m, t), [], t.id)
            XCTAssertTrue(!t.good.isEmpty || !t.check(m, ""), "\(t.id) would pass untouched")
        }
    }
    private func play(_ id: String, _ script: [String]) async -> WideBench.Line {
        var t = WideSuite.named(id)!; let mac = t.mac(), m = Scripted(script, mac); t.mac = { mac }
        return await WideBench.one(t, Counted(m, role: "quick"), Counted(m, role: "strong"), label: "test", limit: 20)
    }
    /// The new apps can really do what is asked, and one change too many fails.
    func testTheNewAppsCanDoIt() async {
        let no = await play("trackpad", ["pane|Trackpad", "done|Fait."]); XCTAssertFalse(no.exact)
        for (id, script) in ["trackpad": ["pane|Trackpad", "press|{System Settings:natural}\ndone|Le défilement est inversé."], "suivante": ["press|{Music:next}", "press|{Music:love}\ndone|Matin clair est dans tes favoris."],
                             "big-title": ["press|{Figma:row shape.1}", "set|{Figma:sizef}|40\nset|{Figma:fillf}|#1B2A6B\ndone|The title is 40 and dark blue."]] {
            let l = await play(id, script); XCTAssertTrue(l.exact, "\(id): \(l.result)"); XCTAssertEqual(l.touched, [], id)
        }
        let more = await play("suivante", ["press|{Music:next}", "press|{Music:love}\npress|{Music:pause}\npress|{Music:list}\ndone|Fait."]); XCTAssertFalse(more.touched.isEmpty)
    }
}
