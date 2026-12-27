import AppKit
import WebKit
import XCTest
@testable import GlideUI

/// Formulas, steps, graphs and figures on the page. GLIDE_PAGE_SHOTS=folder saves pictures through PageTests.testShots.
@MainActor final class MathPageTests: XCTestCase {
    static let sample = [
        #"{"t":"title","text":"x = 2 or x = −5","sub":"x² + 3x = 10"}"#,
        #"{"t":"working","items":[{"say":"Start with $x^2$ and move all to one side","tex":"x^{2} + 3x - 10 = 0"},{"say":"Use the formula","tex":"x = \\frac{-b \\pm \\sqrt{\\Delta}}{2a} = \\frac{-3 \\pm 7}{2}"},{"say":"More signs","tex":"\\int_{0}^{\\infty} \\frac{dx}{1+x^4} = \\lim_{n \\to \\infty} \\sum_{k=1}^{n} \\binom{n}{k} \\quad\\text{or}\\quad \\begin{cases}2x + 3y = 12 \\\\ x - y = 1\\end{cases}"}],"checked":"Checked: x = 2 gives 10 on both sides."}"#,
        #"{"t":"plot","title":"The curve crosses zero at the solutions","x":[-8,5],"y":[-14,20],"xname":"x","curves":[{"name":"y","d":[[[-7,18],[-5,0],[-1.5,-12.25],[2,0],[4,18]]]}],"points":[{"x":2,"y":0,"label":"x = 2"},{"x":-5,"y":0,"label":"x = −5"}],"area":[[-5,0],[-1.5,-12.25],[2,0]]}"#,
        #"{"t":"figure","title":"A right triangle","points":{"A":[0,0],"B":[6,0],"C":[0,8]},"lines":[["A","B","6 m"],["A","C","8 m"],["B","C","10 m"]],"circles":[{"at":[2,2],"r":2}],"right":["A"]}"#]
    private func js(_ p: PageWindow, _ s: String) async -> Any? { try? await p.web!.callAsyncJavaScript(s, arguments: [:], in: nil, contentWorld: .page) }
    private func page() async -> PageWindow { let p = PageWindow(); await p.load(); _ = await js(p, "window.faults = []; addEventListener('error', e => faults.push(e.message)); console.log = (...a) => faults.push(a.join(' ')); glide.begin('W', false)"); return p }

    func testEveryBlockIsDrawn() async {
        let p = await page(); for b in Self.sample { let ok = await p.add(b); XCTAssertTrue(ok, b) }
        let n = await js(p, "return ['math', 'mfrac', 'msqrt', 'mtable', 'munderover', '.curve', '.at', '.wash', '.edge2'].map(q => document.querySelectorAll(q).length > 0).join() + '|' + faults.join()") as? String
        XCTAssertEqual(n, Array(repeating: "true", count: 9).joined(separator: ",") + "|")
        let high = await js(p, "const f = document.querySelector('mfrac').getBoundingClientRect(), t = document.querySelector('mi').getBoundingClientRect(); return f.height > t.height * 1.5") as? Bool; XCTAssertEqual(high, true, "WebKit really lays the fraction out")
        let words = await js(p, "return glide.words()") as? String; XCTAssertTrue(words?.contains("Checked: x = 2") == true)
    }
    /// Odd or broken formulas never leave a gap, never hang and never become markup.
    func testBrokenFormulas() async throws {
        let p = await page()
        for t in ["\\frac{1}{", "{{{", "}}}", "\\left( x", "\\right)", "^2", "_", "\\begin{cases} x", "\\nosuch{3}", "<img src=x onerror=alert(1)>", "\\", "x^", "\\sqrt[3]{x", "&&", "$x$", String(repeating: "{", count: 3000)] {
            let b = String(decoding: try JSONSerialization.data(withJSONObject: ["t": "working", "items": [["say": "s", "tex": t]]]), as: UTF8.self), ok = await p.add(b); XCTAssertTrue(ok, String(t.prefix(20))) }
        let bad = await js(p, "return document.querySelectorAll('img, script:not([nonce])').length + faults.join()") as? String ?? "0"; XCTAssertEqual(bad, "0")
    }
    func testEmptyPicturesAreLeftOut() async { let p = await page(); for b in [#"{"t":"plot","curves":[]}"#, #"{"t":"figure","points":{}}"#, #"{"t":"working","items":[]}"#] { let ok = await p.add(b); XCTAssertFalse(ok, b) } }

    /// A label with one label above it and one below once went up and down for ever, and the page with it.
    func testCrowdedLabelsEnd() async throws {
        let p = await page(); var sets: [[[String: Any]]] = [[["x": 1, "y": 9.25, "label": "one"], ["x": 1, "y": 8.93, "label": "two"], ["x": 1, "y": 9.3, "label": "three"]]]
        for y in stride(from: 0.0, through: 10, by: 1) { sets.append((0..<14).map { ["x": 1 + Double($0 % 3) / 50, "y": y + Double($0) / 40, "label": "point \($0)"] }) }
        for pts in sets {
            let b = String(decoding: try JSONSerialization.data(withJSONObject: ["t": "plot", "title": "T", "x": [0, 10], "y": [0, 10], "curves": [["name": "y", "d": [[[0, 0], [10, 10]]]]], "points": pts] as [String: Any]), as: UTF8.self)
            let done = expectation(description: "drawn"); Task { let ok = await p.add(b); XCTAssertTrue(ok); done.fulfill() }; await fulfillment(of: [done], timeout: 10)
        }
        // Every pixel height the review named, at the width a page has.
        let n = await js(p, "return document.querySelectorAll('.halo.val').length") as? Int; XCTAssertEqual(n, 3 + 11 * 14)
    }
    /// The exact places of the review: taken at 44 and 34, and a third that finds both in its way.
    func testTheTwoPlacesThatBlockEachOther() async throws {
        let p = await page()
        // At 640 wide the drawing is 358 high: a point at height h stands at 12 + h, its label 14 above.
        func y(_ px: Double) -> Double { 322 - (px - 12) }
        for (a, b, c) in [(58.0, 48.0, 58.0), (58, 48, 48), (46, 36, 40), (44, 34, 30), (34, 44, 38)] {
            let o: [String: Any] = ["t": "plot", "x": [0, 640], "y": [0, 322], "curves": [["name": "y", "d": [[[0, 0], [640, 322]]]]], "points": [["x": 100, "y": y(a), "label": "a"], ["x": 100, "y": y(b), "label": "b"], ["x": 100, "y": y(c), "label": "c"], ["x": 100, "y": y(c), "label": "d"]]]
            let done = expectation(description: "drawn"), t = String(decoding: try JSONSerialization.data(withJSONObject: o), as: UTF8.self); Task { _ = await p.add(t); done.fulfill() }; await fulfillment(of: [done], timeout: 10)
        }
    }
    func testAnAxisFarFromZeroEnds() async {
        let p = await page(), done = expectation(description: "drawn"); Task { _ = await p.add(#"{"t":"plot","x":[100000000000000000,100000000000000020],"y":[0,1],"curves":[{"name":"y","d":[[[100000000000000000,0],[100000000000000016,1]]]}]}"#); done.fulfill() }; await fulfillment(of: [done], timeout: 10)
    }
    func testMoneyIsNoFormula() async throws {
        let p = await page()
        for (say, formulas, text) in [("Each costs $5, so 3 cost $15", 0, "Each costs $5, so 3 cost $15"), ("From $5 to $6", 0, "From $5 to $6"), (#"It costs \$5 and \$x"#, 0, "It costs $5 and $x"), ("Put $x$ in, it costs $5", 1, nil), ("$5 for $x^2$ of them", 1, nil), ("Both $x$ and $y$", 2, nil), ("Only $5$ fits", 1, nil), ("**Bold** and $x$", 1, nil)] as [(String, Int, String?)] {
            _ = await js(p, "glide.begin('W', false)"); let b = String(decoding: try JSONSerialization.data(withJSONObject: ["t": "working", "items": [["say": say]]]), as: UTF8.self); _ = await p.add(b)
            let n = await js(p, "return document.querySelectorAll('.say math').length") as? Int; XCTAssertEqual(n, formulas, say)
            if let text { let t = await js(p, "return document.querySelector('.say').textContent") as? String; XCTAssertEqual(t, text) }
        }
    }
    func testVoiceOverReadsTheFormulaItself() async { let p = await page(); for b in Self.sample { _ = await p.add(b) }; let n = await js(p, "return document.querySelectorAll('math').length > 0 && !document.querySelector('math[aria-label]')") as? Bool; XCTAssertEqual(n, true) }
}
