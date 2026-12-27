import JavaScriptCore
import WebKit
import XCTest
import GlideKit
import GlideProofKit
@testable import GlideProofPage

/// The games are played here without a page, by a perfect player, a wrong one and none at all, so the grade is known to be fair.
final class PlayGameTests: XCTestCase {
    private func game(_ n: String, _ seed: Int) -> JSContext { let c = JSContext()!; c.exceptionHandler = { _, e in XCTFail("\(n): \(e!)") }; c.evaluateScript(PlayGames.script + "\nvar g = make('\(n)', \(seed));"); return c }
    private func end(_ c: JSContext) -> PlayState { var p = PlayState(); PlayPage.read(c.evaluateScript("JSON.stringify(g.result())").toString(), into: &p); return p }
    /// `move` runs before each tick of a sixtieth of a second and may press.
    private func play(_ n: String, _ seed: Int, _ move: String) -> PlayState { let c = game(n, seed); c.evaluateScript("var seen = {}, i = 0; for (let t = 0; t < 120000 && !g.over(); t += 16.667) { g.tick(t); const s = g.shapes(); i++; (() => { \(move) })(); }"); return end(c) }

    func testAGoodPlayerPasses() {
        for seed in 1...20 {
            let a = play("light", seed, "if (s[0].c === '#22a55b') { seen.n = (seen.n || 0) + 1; if (seen.n === 6) { seen.n = 0; g.down(s[0].x + 50, s[0].y + 50, t); } }"); XCTAssertEqual(a.reward, 1); XCTAssertEqual(a.good, 12); XCTAssertEqual(a.reactions.count, 12); XCTAssertEqual(a.reactions[0], 83, accuracy: 20)
            let b = play("drift", seed, "const d = s.find(d => d.c === '#f08a24' && d.x > 40 && d.x < 680); if (d && !s.some(o => o.c === '#2f6fde' && Math.hypot(o.x - d.x, o.y - d.y) < 60)) g.down(d.x, d.y, t);"); XCTAssertEqual(b.reward, 1, "seed \(seed): \(b)")
            let c = play("echo", seed, "const w = s[0].c, k = s.slice(1).find(q => q.c === w); if (i % 20 === 0) g.down(k.x + 60, k.y + 50, t);"); XCTAssertEqual(c.reward, 1); XCTAssertEqual(c.good, 12)
        }
    }
    func testNobodyPlaying() { for n in PlayGames.names where n != "canal" { let p = play(n, 4, ""); XCTAssertTrue(p.done, n); XCTAssertEqual(p.reward, 0, n); XCTAssertEqual(p.good, 0) }; XCTAssertTrue((1...20).allSatisfy { play("canal", $0, "").reward == 0 }) }
    func testAPlayerWhoClicksEverythingFails() {
        XCTAssertEqual(play("light", 2, "if (i % 10 === 0) g.down(s[0].x + 50, s[0].y + 50, t);").reward, 0); XCTAssertEqual(play("drift", 2, "for (const d of s.slice()) if (d.x > 40 && d.x < 680) g.down(d.x, d.y, t);").reward, 0); XCTAssertEqual(play("echo", 2, "if (i % 20 === 0) g.down(120, 320, t);").reward, 0)
    }
    /// A way through is always there: no log pair closes more than two of the four lanes at once.
    func testTheCanalCanBeWon() {
        let steer = "const logs = s.filter(q => q.c === '#c93a34' && q.y < 390).sort((a, b) => b.y - a.y); const lane = q => Math.floor(q.x / 180); if (logs.length) { const y = logs[0].y, shut = new Set(logs.filter(q => Math.abs(q.y - y) < 30).map(lane)); if (shut.has(g.lane)) { const free = [0, 1, 2, 3].filter(l => !shut.has(l)).sort((a, b) => Math.abs(a - g.lane) - Math.abs(b - g.lane))[0]; g.key(free < g.lane ? 'left' : 'right', t); } }"
        for seed in 1...20 { let p = play("canal", seed, steer); XCTAssertEqual(p.reward, 1, "seed \(seed)") }
    }
    /// Nothing but the words a person sees tells how to win, and the page asks for nothing from outside.
    func testThePageKeepsItsRulesToItself() {
        for n in PlayGames.names { let p = PlayGames.page(n, seed: 3); XCTAssertFalse(p.contains("http")); XCTAssertFalse(p.contains("aria-")); XCTAssertTrue(p.contains(PlayGames.how[n]!)) }
    }
    /// The real page in a web view that is never shown: it loads, Start begins a round, and the state can be read.
    @MainActor func testThePageLoadsAndStarts() async throws {
        for n in PlayGames.names {
            let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent(); let w = WKWebView(frame: NSRect(x: 0, y: 0, width: 760, height: 600), configuration: c); w.loadHTMLString(PlayGames.page(n, seed: 3), baseURL: nil)
            var ready = false; for _ in 0..<300 where !ready { try await Task.sleep(nanoseconds: 20_000_000); ready = (try? await w.evaluateJavaScript("document.readyState === 'complete' && typeof window.__state === 'function'")) as? Bool ?? false }
            XCTAssertTrue(ready, n); var p = PlayState(); PlayPage.read(try await w.evaluateJavaScript("window.__state()") as! String, into: &p); XCTAssertFalse(p.started)
            let low = try await w.evaluateJavaScript("document.getElementById('field').getBoundingClientRect().bottom") as! Double; XCTAssertLessThanOrEqual(low, 600, "\(n): the whole field is in the window")
            PlayPage.read(try await w.evaluateJavaScript("document.getElementById('go').click(); window.__state()") as! String, into: &p); XCTAssertTrue(p.started, n); XCTAssertFalse(p.done)
        }
    }
}
