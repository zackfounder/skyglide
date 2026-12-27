import XCTest
import GlideKit
@testable import GlideUI

/// A kept page is drawn under the same limits as a new one.
@MainActor final class BringBackTests: XCTestCase {
    final class Shelf: PageKeeping, @unchecked Sendable { var said: [String] = []; func began(_ t: String, _ l: Language) { said.append("began " + t) }; func drew(_ b: String) { said.append(b) }; func finished(_ n: String?) { said.append("finished") } }
    @discardableResult private func js(_ p: PageWindow, _ s: String) async -> Any? { try? await p.web?.callAsyncJavaScript(s, arguments: [:], in: nil, contentWorld: .page) }

    func testItRunsNothingAndLoadsNothing() async throws {
        let p = PageWindow(); p.opens = false; let s = Shelf(); p.shelf = s
        // What a file on disk could hold if somebody had changed it.
        let bad = [##"{"t":"title","text":"Old <script>window.hit=1</script>"}"##, ##"{"t":"text","text":"<img src=x onerror=\"window.hit=1\">"}"##, ##"{"t":"design","live":false,"width":400,"height":300,"html":"<div onclick=\"window.hit=1\"><script>window.hit=1</script><img src=\"https://example.com/a.png\"><p style=\"background:url(https://example.com/b.png)\">Hello</p></div>"}"##, ##"{"t":"constructor"}"##, "not json"]
        let ok = await p.bring(KeptPage(asked: "Old", language: .en, blocks: bad)); XCTAssertTrue(ok)
        let r = await js(p, "return [String(window.hit), document.querySelectorAll('img[src^=http]').length, document.querySelectorAll('main script').length, document.querySelector('h1').textContent, performance.getEntriesByType('resource').filter(e => e.name.startsWith('http')).length]") as? [Any]
        XCTAssertEqual(r?[0] as? String, "undefined"); XCTAssertEqual(r?[1] as? Int, 0); XCTAssertEqual(r?[2] as? Int, 0); XCTAssertEqual(r?[3] as? String, "Old <script>window.hit=1</script>"); XCTAssertEqual(r?[4] as? Int, 0)
        let net = await js(p, "try { await fetch('https://example.com'); return 'open' } catch (e) { return 'closed' }") as? String; XCTAssertEqual(net, "closed")
        XCTAssertEqual(s.said, [], "a page that comes back is not a new one"); let t = await p.lastTitleOnly(); XCTAssertEqual(t, "Old"); XCTAssertNil(p.window)
    }
    func testItLooksAsItDid() async throws {
        let a = PageWindow(), b = PageWindow(); b.opens = false; await a.load(); await js(a, "glide.begin('x', false, 'Interest')"); for x in PageTests.sample { _ = await a.add(x) }; await js(a, "glide.done('')")
        let ok = await b.bring(KeptPage(asked: "Interest", language: .en, blocks: PageTests.sample)); XCTAssertTrue(ok)
        let q = "return [...document.querySelectorAll('.block')].map(e => e.dataset.t + ':' + e.textContent.length).join(' ')"
        let x = await js(a, q) as? String, y = await js(b, q) as? String; XCTAssertEqual(x, y); XCTAssertFalse((y ?? "").isEmpty)
        b.forgetLast(); XCTAssertFalse(b.hasPage)
    }
    /// Two choices in the menu, one right after the other.
    func testTwoQuickChoicesDoNotMix() async throws {
        let p = PageWindow(); p.opens = false
        func page(_ n: String) -> KeptPage { KeptPage(asked: n, language: .en, blocks: (0..<12).map { ##"{"t":"text","text":"\##(n)\##($0)"}"## }) }
        let a = Task { await p.bring(page("A")) }, b = Task { await p.bring(page("B")) }; _ = await a.value; _ = await b.value
        let t = await js(p, "return [...document.querySelectorAll('.block')].map(e => e.textContent).join(' ')") as? String ?? ""
        XCTAssertFalse(t.contains("A0") || t.contains("A11"), t); XCTAssertEqual(t.components(separatedBy: "B").count, 13, t); let last = await p.lastTitleOnly(); XCTAssertEqual(last, "B")
    }
}
