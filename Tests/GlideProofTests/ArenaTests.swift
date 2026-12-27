import JavaScriptCore
import XCTest
import GlideKit
import GlideProofKit
@testable import GlideProof
@testable import GlideProofPage

final class ArenaTests: XCTestCase {
    func testAScoreIsReadOnlyWhenItIsClear() {
        XCTAssertEqual(Arena.score(["Final score", "768 / 1000"]), 768); XCTAssertEqual(Arena.score(["Score: 814.7 out of 1,000"]), 814.7); XCTAssertEqual(Arena.score(["1000/1000"]), 1000); XCTAssertEqual(Arena.score(["0 / 1000"]), 0); XCTAssertEqual(Arena.score(["120/1000", "Total 120 / 1000"]), 120)
        for no in [["Level 3 / 5"], ["200 / 1000", "768 / 1000"], ["13,000"], ["1200 / 1000"], ["5 / 10000"], []] { XCTAssertNil(Arena.score(no), "\(no)") }
        XCTAssertEqual(Arena.milliseconds(["Average time per target", "504ms"]), 504); XCTAssertEqual(Arena.milliseconds(["412 ms"]), 412); XCTAssertNil(Arena.milliseconds(["412 ms", "273 ms"])); XCTAssertNil(Arena.milliseconds(["30 remaining"]))
    }
    func testOnlyThePublicPagesOpen() {
        for ok in [Arena.site, Arena.aimSite, "https://humanbenchmark.com/"] { XCTAssertTrue(SitePage.isAllowed(URL(string: ok)), ok) }
        for no in ["http://humanbenchmark.com/tests/aim", "https://humanbenchmark.com.evil.example/", "https://evil.example/humanbenchmark.com", "https://a@humanbenchmark.com/", "https://humanbenchmark.com:8443/", "file:///etc/hosts", "https://huggingface.co/"] { XCTAssertFalse(SitePage.isAllowed(URL(string: no)), no) }
        XCTAssertFalse(SitePage.isAllowed(nil))
    }
    func testThirteenGamesAndNothingButTheirNames() { XCTAssertEqual(Arena.games.count, 13); XCTAssertEqual(Set(Arena.games.map(\.id)).count, 13); XCTAssertTrue(Arena.request("X").contains("never reload")) }
    private func play(_ n: String, _ move: String) -> PlayState {
        let c = JSContext()!; c.exceptionHandler = { _, e in XCTFail("\(e!)") }; c.evaluateScript(PlayGames.script + "\nvar g = make('\(n)', 5), i = 0; for (let t = 0; t < 120000 && !g.over(); t += 16.667) { g.tick(t); const s = g.shapes(); i++; (() => { \(move) })(); }")
        var p = PlayState(); PlayPage.read(c.evaluateScript("JSON.stringify(g.result())").toString(), into: &p); return p
    }
    func testTheChecksAreGradedFairly() {
        let a = play("squares", "if (i % 12 === 0) { const k = s.find(q => q.c === '#22a55b'); if (k) g.down(k.x + 50, k.y + 50, t); }"); XCTAssertEqual(a.reward, 1); XCTAssertEqual(Double(a.good), 300, accuracy: 3); XCTAssertEqual(a.bad, 0)
        XCTAssertEqual(play("squares", "if (i % 12 === 0) g.down(60, 40, t);").reward, 0); XCTAssertEqual(play("squares", "").reward, 0)
        XCTAssertEqual(play("bell", "if (g.sound()) g.key('space', t);").reward, 1); XCTAssertEqual(play("bell", "").reward, 0); XCTAssertEqual(play("bell", "if (i % 30 === 0) g.key('space', t);").reward, 0)
        for n in PlayGames.checks { let p = PlayGames.page(n, seed: 3); XCTAssertFalse(p.contains("http")); XCTAssertTrue(p.contains(PlayGames.how[n]!)) }
    }
}
