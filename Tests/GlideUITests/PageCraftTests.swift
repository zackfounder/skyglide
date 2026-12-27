import PDFKit
import WebKit
import XCTest
import GlideKit
@testable import GlideUI

/// What a critical eye found on real pages: each fault is drawn again here, off the screen.
@MainActor final class PageCraftTests: XCTestCase {
    @discardableResult private func js(_ p: PageWindow, _ s: String) async -> Any? { try? await p.web?.callAsyncJavaScript(s, arguments: [:], in: nil, contentWorld: .page) }
    private func page(_ blocks: [String], french: Bool = false, still: Bool = true, width: Double = 880) async -> (PageWindow, NSWindow) {
        let p = PageWindow(); await p.load(); let w = p.web!; w.setValue(false, forKey: "windowOcclusionDetectionEnabled"); w.appearance = NSAppearance(named: .aqua)
        if still {
            w.configuration.userContentController.addUserScript(.init(source: "const m = window.matchMedia.bind(window); window.matchMedia = q => q.includes('reduced-motion') ? { matches: true, addEventListener() {} } : m(q)", injectionTime: .atDocumentStart, forMainFrameOnly: true))
            p.webViewWebContentProcessDidTerminate(w); await p.load()
        }
        let win = NSWindow(contentRect: CGRect(x: -20000, y: 0, width: width, height: 800), styleMask: .borderless, backing: .buffered, defer: false); win.isReleasedWhenClosed = false; win.contentView = w; win.orderBack(nil)
        await js(p, "glide.begin('W', \(french))"); for b in blocks { let ok = await p.add(b); XCTAssertTrue(ok, String(b.prefix(80))) }
        try? await Task.sleep(for: .milliseconds(400)); return (p, win)
    }
    private static let clash = "const all = [...document.querySelectorAll('.plot svg text')].map(t => [t.textContent, t.getBoundingClientRect()]), out = []; all.forEach(([s, a], i) => all.slice(i + 1).forEach(([z, b]) => { if (Math.min(a.right, b.right) - Math.max(a.left, b.left) > 1 && Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top) > 4) out.push(s + '/' + z); })); return out.join()"

    /// Numbers that stand close together on the scale leave their words out before two of them touch.
    func testWordsUnderAChartNeverTouch() async {
        for b in [#"{"t":"chart","kind":"line","title":"Clock","unit":"s","x":[1,1.01,1.05,1.1,1.25,1.5,2,3,4,6,8,10],"series":[{"name":"C","y":[0,6,13,18,27,35,42,49,52,55,56,57]}]}"#,
                  #"{"t":"chart","kind":"line","title":"Power","unit":"kW","x":[200,290,337,340,345,355],"series":[{"name":"Normal running","y":[350,350,115,100,0,0]},{"name":"Overtake mode","y":[350,350,350,300,200,0]}]}"#] {
            let (p, win) = await page([b]); defer { win.orderOut(nil) }; let r = await js(p, Self.clash) as? String; XCTAssertEqual(r, "")
            let ends = await js(p, "return [...document.querySelectorAll('.plot svg .tick')].map(t => t.textContent).join('|')") as? String ?? ""; XCTAssertTrue(ends.hasSuffix("10") || ends.hasSuffix("355"), "the end of the scale is always named: \(ends)")
        }
    }
    func testMoneyBelowZeroHasItsSignInFront() async {
        let (p, win) = await page([#"{"t":"chart","kind":"line","title":"Payback","unit":"$","x":[0,1,2],"series":[{"name":"C","y":[-600,-100,500]}]}"#]); defer { win.orderOut(nil) }
        let r = await js(p, "return document.querySelector('.plot').textContent") as? String ?? ""; XCTAssertFalse(r.contains("$-"), r); XCTAssertTrue(r.contains("-$500"), r)
    }
    /// French signs stay with the word before them, in titles, tables and boxes, and powers are written as powers.
    func testFrenchSignsAndPowers() async {
        let (p, win) = await page([#"{"t":"title","text":"Nucléaire ou éolien : lequel choisir ?","sub":"Un « vrai » choix !"}"#, #"{"t":"flow","title":"F","nodes":[{"id":"a","label":"Oui, mais modestement en moyenne : le moment et le lieu comptent"},{"id":"b","label":"Fin"}],"links":[["a","b","donc ?"]]}"#, #"{"t":"facts","items":[{"label":"Durée","value":"10^67 ans"}]}"#], french: true); defer { win.orderOut(nil) }
        let r = await js(p, "return [document.querySelector('h1').textContent, document.querySelector('.lede').textContent, [...document.querySelectorAll('.nl')].map(t => t.textContent).join('|'), document.querySelector('dd').textContent]") as? [String]
        XCTAssertEqual(r?[0], "Nucléaire ou éolien\u{a0}: lequel choisir\u{202f}?"); XCTAssertEqual(r?[1], "Un «\u{a0}vrai\u{a0}» choix\u{202f}!"); XCTAssertFalse(r?[2].contains("|:") ?? true, r?[2] ?? ""); XCTAssertEqual(r?[3], "10⁶⁷ ans")
        let (e, w2) = await page([#"{"t":"title","text":"Which one : this ?"}"#, #"{"t":"code","text":"x ? 1 : 2^3"}"#]); defer { w2.orderOut(nil) }; let t = await js(e, "return document.querySelector('h1').textContent + document.querySelector('pre').textContent") as? String; XCTAssertEqual(t, "Which one : this ?x ? 1 : 2^3")
    }
    /// The middle box of a row that leads two rows down: its line goes round the others, never behind them.
    func testALineNeverRunsBehindAnotherBox() async {
        let (p, win) = await page([#"{"t":"flow","title":"F","nodes":[{"id":"a","label":"England"},{"id":"b","label":"Norway"},{"id":"c","label":"UK"},{"id":"d","label":"Lowest"},{"id":"e","label":"Sweden"},{"id":"z","label":"Small gains"}],"links":[["a","d","who"],["a","e","again"],["b","z","some gain"],["c","z","tempers"],["d","z"],["e","z"]]}"#]); defer { win.orderOut(nil) }
        let r = await js(p, "const box = [...document.querySelectorAll('.node')].map(n => n.getBBox()), out = []; document.querySelectorAll('.wire').forEach((w, k) => { const n = w.getTotalLength(); for (let i = 2; i < 98; i++) { const q = w.getPointAtLength(n * i / 100); if (box.some(b => q.x > b.x + 3 && q.x < b.x + b.width - 3 && q.y > b.y + 3 && q.y < b.y + b.height - 3)) { out.push(k); break; } } }); return out.join()") as? String
        XCTAssertEqual(r, "")
    }
    func testAColumnOfQuestionsIsWideEnoughToRead() async {
        let row = #"["Ont-ils plus de mal à s'endormir le soir ?","Oui, plus souvent, leur cote de sommeil insuffisant est multipliée par deux dans une analyse de vingt études","Carter et al., 2016, vingt études et plus de 125 000 enfants","Cohorte américaine : sommeil hebdomadaire plus court un an après, chiffre absent"]"#
        let (p, win) = await page([#"{"t":"table","title":"T","head":["Question","Constat","Source","Vérifié avec"],"rows":[\#(row),\#(row)]}"#], french: true); defer { win.orderOut(nil) }
        let w = await js(p, "return document.querySelector('tbody th').getBoundingClientRect().width") as? Double ?? 0; XCTAssertGreaterThan(w, 145)
    }

    // MARK: Shapes that real things need
    private static func scene(_ o: String) -> String { #"{"t":"scene","title":"M","camera":[0,10],"objects":[\#(o)]}"# }
    private static let lit = "const c = document.querySelector('canvas'), g = c.getContext('webgl'), a = new Uint8Array(c.width * c.height * 4); g.readPixels(0, 0, c.width, c.height, g.RGBA, g.UNSIGNED_BYTE, a); const at = (x, y) => { const i = (Math.round((1 - y) * (c.height - 1)) * c.width + Math.round(x * (c.width - 1))) * 4; return [...a.slice(i, i + 4)]; };"
    /// A profile turned round its axis, cut open to show its inside; a flat outline with a thickness; a cone cut short; a coil; copies that climb.
    func testTurnedCutFlatAndCoiledShapes() async throws {
        let (p, win) = await page([Self.scene(#"{"shape":"lathe","profile":[[0,-1],[1,-1],[1.6,0],[0.6,2],[0,2]],"open":120,"color":1,"label":"Cone"},{"shape":"plate","outline":[[3,0],[5,0],[5,1],[4,2]],"h":0.4,"color":2,"label":"Wing"},{"shape":"cylinder","at":[-4,0,0],"r":1,"r2":0.4,"h":2,"color":3},{"shape":"path","helix":{"r":0.5,"h":3,"turns":4},"at":[7,0,0],"r":0.08,"color":5},{"shape":"tube","from":[-1,0,0],"to":[1,0,0],"r":0.1,"color":4,"copies":{"n":10,"axis":"y","rise":0.3,"angle":36}},{"shape":"box","size":[1,1,1],"round":0.2,"at":[0,4,0]}"#)]); defer { win.orderOut(nil) }
        let s = await js(p, "return document.querySelector('.model').solids()") as? [[String: Any]] ?? []
        XCTAssertEqual(s.compactMap { $0["shape"] as? String }, ["lathe", "plate", "lathe", "sweep"] + Array(repeating: "cylinder", count: 10) + ["plate"])
        let ys = s.dropFirst(4).prefix(10).compactMap { ($0["at"] as? [Double])?[1] }; XCTAssertEqual(ys.count, 10); XCTAssertEqual((ys.last ?? 0) - (ys.first ?? 0), 2.7, accuracy: 0.01)
        // A coil climbs like a real screw and like DNA: going up, it turns from x to minus z.
        let q = s.count > 3 ? s[3]["points"] as? [[Double]] ?? [] : []; XCTAssertGreaterThan(q.count, 40); guard q.count > 40 else { return }
        XCTAssertEqual(q[0][0], 0.5, accuracy: 0.01); XCTAssertGreaterThan(q[3][1], q[0][1]); XCTAssertLessThan(q[3][2], -0.05)
        let share = await js(p, Self.lit + "let n = 0; for (let i = 3; i < a.length; i += 4) if (a[i] > 250) n++; return n / (a.length / 4)") as? Double ?? 0; XCTAssertGreaterThan(share, 0.03)
    }
    /// A smooth line is one skin: no rings of ink at its joints.
    func testALineThroughPointsIsOneSkin() async {
        let (p, win) = await page([Self.scene(#"{"shape":"path","points":[[-3,0,0],[-1,1.5,0],[1,-1.5,0],[3,0,0]],"r":0.4,"color":1}"#)]); defer { win.orderOut(nil) }
        let n = await js(p, "return document.querySelector('.model').solids().length") as? Int; XCTAssertEqual(n, 1)
    }
    func testBrokenShapesAreLeftOutAndTheRestIsDrawn() async {
        let (p, win) = await page([Self.scene(#"{"shape":"lathe","profile":"x"},{"shape":"plate","outline":[[0,0],[1,1]]},{"shape":"path","helix":{"turns":1e9,"r":"no"}},{"shape":"lathe","profile":[[0,0],[1e9,null],[1,1]]},{"shape":"sphere","r":1,"color":1}"#)]); defer { win.orderOut(nil) }
        let s = await js(p, "return document.querySelector('.model').solids().map(o => o.shape).join()") as? String ?? ""; XCTAssertTrue(s.hasSuffix("sphere"), s); XCTAssertFalse(s.contains("plate"), s)
        let sum = await js(p, "return document.querySelector('.model').solids().flatMap(o => o.at).every(Number.isFinite)") as? Bool; XCTAssertEqual(sum, true)
    }
    /// The dot at the end of a name stands well inside its part, not on the edge where another part begins.
    func testADotStandsInsideItsPart() async {
        let (p, win) = await page([Self.scene(#"{"shape":"cylinder","rot":[0,0,90],"r":2,"h":6,"color":"white","alpha":0.25,"label":"Casing"},{"shape":"box","at":[0,0,0],"size":[0.3,3.4,0.3],"color":2,"copies":{"n":8,"axis":"x"},"label":"Blade"},{"shape":"box","at":[1.6,0,1.9],"size":[1.2,3,0.2],"color":1,"label":"Door"}"#)]); defer { win.orderOut(nil) }
        let r = await js(p, Self.lit + """
        const w = document.querySelector('.scene').clientWidth, h = document.querySelector('.scene canvas').clientHeight, tags = [...document.querySelectorAll('.tag')].map(t => t.textContent);
        return [...document.querySelectorAll('.end')].map((e, i) => { const x = +e.getAttribute('cx'), y = +e.getAttribute('cy'), c = [[0, 0], [5, 0], [-5, 0], [0, 5], [0, -5]].map(([u, v]) => at((x + u) / w, (y + v) / h)); return tags[i] + (c.every(q => Math.hypot(q[0] - c[0][0], q[1] - c[0][1], q[2] - c[0][2]) < 60) ? ' in' : ' edge ' + JSON.stringify(c)); }).join()
        """) as? String; XCTAssertEqual(r, "Casing in,Blade in,Door in")
    }
    /// A model that was cut open shows its inside: it sways instead of turning its back.
    func testACutModelSways() async {
        let (p, win) = await page([Self.scene(#"{"shape":"lathe","profile":[[0,-1],[1,-1],[1,1],[0,1]],"open":120,"color":1}"#)], still: false); defer { win.orderOut(nil) }
        let r = await js(p, "window.requestAnimationFrame = () => 0; await new Promise(r => setTimeout(r, 60)); const f = document.querySelector('.model'), y = []; for (let i = 0; i < 4000; i++) { f.frame(1e7 + i * 40); y.push(f.view().yaw); } return [Math.min(...y), Math.max(...y)]") as? [Double] ?? [0, 0]
        XCTAssertGreaterThan(r[1] - r[0], 0.4); XCTAssertLessThan(r[1] - r[0], 1.6)
    }

    // MARK: Slides
    private static func deck(_ n: Int) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: ["t": "design", "kind": "deck", "w": 1920, "h": 0, "title": "Crumb", "hint": "", "live": false, "html": "<style>.canvas{--ink:#123}.slide{background:#fff;color:var(--ink);padding:120px}h2{font-size:96px}</style>" + (1...n).map { "<section class=\"slide\"><h2>Slide \($0)</h2></section>" }.joined()] as [String: Any]), as: UTF8.self) }
    func testADeckKeepsTheSizeOfEverySlideAndLeavesAsOnePageEach() async throws {
        let (p, win) = await page([Self.deck(3)]); defer { win.orderOut(nil) }
        let r = await js(p, "return [...document.querySelector('.room').shadowRoot.querySelectorAll('.slide')].map(s => s.offsetWidth + 'x' + s.offsetHeight).join()") as? String; XCTAssertEqual(r, "1920x1080,1920x1080,1920x1080")
        let one = await p.room(), room = try XCTUnwrap(one), data = await room.pdf(), pdf = try XCTUnwrap(PDFDocument(data: XCTUnwrap(data))); XCTAssertEqual(pdf.pageCount, 3)
        XCTAssertEqual(pdf.page(at: 1)?.bounds(for: .mediaBox).size, CGSize(width: 1920, height: 1080)); XCTAssertTrue(pdf.page(at: 1)?.string?.contains("Slide 2") == true); XCTAssertFalse(pdf.page(at: 1)?.string?.contains("Slide 3") == true)
        let faults = await room.faults(); XCTAssertEqual(faults, [])
    }
    func testWordsThatLeaveTheirSlideAreFound() async throws {
        let (p, win) = await page([Self.deck(2).replacingOccurrences(of: "<h2>Slide 2", with: "<h2 style=\\\"position:absolute;top:1040px\\\">Slide 2")]); defer { win.orderOut(nil) }
        let one = await p.room(), f = await one?.faults() ?? []; XCTAssertTrue(f.contains { $0.contains("Slide 2") && $0.contains("cut off") }, f.joined())
    }
    /// Words that touch a picture with their feet, or lie half on one band and half on another.
    func testWordsAcrossAnEdgeAreFound() async throws {
        func faults(_ top: Int, _ size: Int, _ edge: Int) async throws -> String {
            let html = "<style>.canvas{background:#f4d6a4;color:#101d28}</style><div style=\"position:absolute;left:0;top:\(edge)px;width:1920px;height:300px;background:#c8752c\"></div><p style=\"position:absolute;left:120px;top:\(top)px;font:700 \(size)px/1 Helvetica\">Nothing but crumbs</p>"
            let b = String(decoding: try JSONSerialization.data(withJSONObject: ["t": "design", "kind": "slide", "w": 1920, "h": 1080, "title": "x", "html": html] as [String: Any]), as: UTF8.self)
            let (p, win) = await page([b]); defer { win.orderOut(nil) }; let r = await p.room(); return await (r?.faults() ?? ["?"]).joined()
        }
        let feet = try await faults(400, 160, 540), half = try await faults(400, 40, 420), clear = try await faults(300, 160, 540), on = try await faults(500, 160, 440)
        XCTAssertTrue(feet.contains("across the edge"), feet); XCTAssertTrue(half.contains("across the edge"), half); XCTAssertEqual(clear, ""); XCTAssertEqual(on, "")
    }
}
