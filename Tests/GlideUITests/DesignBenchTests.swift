import PDFKit
import WebKit
import XCTest
import GlideKit
@testable import GlideUI

/// Designs on the page: what is kept of them, what is measured on them, and how they leave.
@MainActor final class DesignBenchTests: XCTestCase {
    private func block(_ html: String, _ w: Int = 1000, _ h: Int = 1000) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: ["t": "design", "kind": "poster", "w": w, "h": h, "title": "Fair", "html": html, "hint": "Say so", "live": false] as [String: Any]), as: UTF8.self) }
    @discardableResult private func js(_ p: PageWindow, _ s: String) async -> Any? { try? await p.web?.callAsyncJavaScript(s, arguments: [:], in: nil, contentWorld: .page) }
    private func page(_ html: String, _ w: Int = 1000, _ h: Int = 1000) async -> PageWindow { let p = PageWindow(); await p.load(); await js(p, "glide.begin('W', false)"); let ok = await p.add(block(html, w, h)); XCTAssertTrue(ok); return p }
    static let good = "<style>:root{--bg:#123}body{background:var(--bg);color:#fff}h1{font-size:120px;padding:100px}</style><h1>Spring Fair</h1>"

    func testNothingThatRunsLoadsOrLeadsAwayIsKept() async throws {
        let p = await page("""
        <style>@import url(https://e.example/a.css);h1{background:url(https://e.example/a.png);color:red}@font-face{font-family:x;src:url(https://e.example/f)}</style><script>window.hit=1</script><h1 onclick="window.hit=1" style="background:url('//e.example/b')">Hi</h1><img src="https://e.example/c.png" onerror="window.hit=1"><a href="glide:save">Go</a><a href="https://e.example">Out</a><iframe src="https://e.example"></iframe><form action="https://e.example"><input name=a></form>
        <svg viewBox="0 0 9 9"><script>window.hit=1</script><image href="https://e.example/d.png"/><foreignObject><img src=x onerror="window.hit=1"></foreignObject><use href="https://e.example/x.svg#a"/><use href="#ok"/><g id="ok" onload="window.hit=1"><animate attributeName="href" to="x"/><set attributeName="onclick" to="x"/><circle r="3" fill="url(#g)"/></g></svg><object data="x"></object><base href="https://e.example"><meta http-equiv="refresh" content="0;url=https://e.example">
        """)
        let kept = await js(p, "return glide.design().html") as? String ?? ""
        for bad in ["script", "e.example", "onclick", "onerror", "onload", "<img", "iframe", "<form", "<input", "foreignObject", "<image", "glide:", "<object", "<base", "<meta", "animate", "<set", "@import"] { XCTAssertFalse(kept.contains(bad), bad) }
        XCTAssertTrue(kept.contains("href=\"#ok\"")); XCTAssertTrue(kept.contains("url(#g)")); XCTAssertTrue(kept.contains(">Hi</h1>"))
        let hit = await js(p, "return String(window.hit)") as? String; XCTAssertEqual(hit, "undefined")
        let links = await js(p, "return [...document.querySelectorAll('a')].map(a => a.getAttribute('href')).join()") as? String; XCTAssertEqual(links, "glide:design-copy,glide:design-png,glide:design-pdf,glide:design-html")
        let room = await p.room(), doc = room?.document() ?? ""; XCTAssertTrue(doc.contains("default-src 'none'; style-src 'unsafe-inline'"))
    }
    func testADesignCannotReachThePageAroundIt() async {
        let p = await page("<style>h1,a{display:none!important}*{position:fixed;inset:0}</style><h1>X</h1><p>y</p>")
        let r = await js(p, "return [getComputedStyle(document.querySelector('.design h1')).display, getComputedStyle(document.querySelector('.btn')).position, document.querySelector('.room').shadowRoot.querySelectorAll('h1').length].join()") as? String
        XCTAssertEqual(r, "block,static,1")
    }
    func testAChangeTakesTheSamePlace() async {
        let p = await page(Self.good); _ = await p.add(block("<h1>New</h1>")); let r = await js(p, "return [document.querySelectorAll('.design').length, glide.design().html].join()") as? String; XCTAssertEqual(r, "1,<h1>New</h1>")
        let bad = await p.add(block("<script>1</script>")); XCTAssertFalse(bad); let still = await js(p, "return glide.design().html") as? String; XCTAssertEqual(still, "<h1>New</h1>", "a design that cannot be drawn leaves the one before")
    }
    func testVoiceOverReachesTheWords() async {
        for (html, role) in [(Self.good, "group"), ("<svg viewBox='0 0 9 9'><text x='1' y='5'>Miette</text></svg>", "group"), ("<svg viewBox='0 0 9 9'><style>circle{fill:red}</style><title>Dot</title><circle r='3'/></svg>", "img")] {
            let p = await page(html), r = await js(p, "const r = document.querySelector('.room'); return r.getAttribute('role') + ',' + r.getAttribute('aria-label')") as? String; XCTAssertEqual(r, role + ",Fair", html)
        }
    }
    /// A design is drawn again with every line while it is written. The page watches its own size once.
    func testDrawingAgainAddsNoWatcher() async throws {
        let p = PageWindow(); await p.load(); await js(p, "window.made = 0; const R = ResizeObserver; window.ResizeObserver = class extends R { constructor(f) { super(f); made++; } }; glide.begin('W', false)")
        for n in 0..<5 { let ok = await p.add(block("<h1>\(n)</h1>")); XCTAssertTrue(ok) }
        let made = await js(p, "return made") as? Int; XCTAssertEqual(made, 0)
        let win = NSWindow(contentRect: CGRect(x: -20000, y: 0, width: 880, height: 800), styleMask: .borderless, backing: .buffered, defer: false); win.isReleasedWhenClosed = false; win.contentView = p.web; win.orderBack(nil); defer { win.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(400)); let wide = await js(p, "return document.querySelector('.room').offsetWidth") as? Int ?? 0
        win.setContentSize(CGSize(width: 480, height: 800)); try await Task.sleep(for: .milliseconds(600)); let narrow = await js(p, "return document.querySelector('.room').offsetWidth") as? Int ?? 0
        XCTAssertGreaterThan(narrow, 80); XCTAssertLessThan(narrow, wide, "it still follows the window")
    }
    func testWhatIsMeasured() async throws {
        func faults(_ h: String, _ height: Int = 1000) async -> String { await page(h, 1000, height).faults().joined(separator: "\n") }
        let base = "<style>.canvas{background:#fff;color:#111}p{position:absolute;font-size:60px;white-space:nowrap}</style>"
        let a = await faults(Self.good); XCTAssertEqual(a, "")
        let cut = await faults(base + "<p style='left:700px;top:300px'>Far too long for this</p>"); XCTAssertTrue(cut.contains("right edge"), cut)
        let over = await faults(base + "<p style='left:100px;top:300px'>One line</p><p style='left:120px;top:320px'>Another</p>"); XCTAssertTrue(over.contains("overlap"), over)
        let near = await faults(base + "<p style='left:100px;top:300px'>One line<br>and the next, set tight</p>"); XCTAssertEqual(near, "", "lines of one text are no overlap")
        let small = await faults(base + "<p style='left:100px;top:300px;font-size:8px'>Tiny words</p>"); XCTAssertTrue(small.contains("too small"), small)
        let dim = await faults(base + "<p style='left:100px;top:300px;color:#ccc'>Pale words</p>"); XCTAssertTrue(dim.contains("hard to see"), dim)
        let picture = await faults(base + "<svg viewBox='0 0 1000 1000' style='position:absolute;inset:0'><rect x='300' y='200' width='600' height='300' fill='#181818'/></svg><p style='left:100px;top:300px'>Half on black ground</p>"); XCTAssertTrue(picture.contains("hard to see"), "what lies behind a part of it counts: \(picture)")
        let hidden = await faults(base + "<p style='left:100px;top:300px'>Covered</p><div style='position:absolute;inset:0;background:#eee'></div>"); XCTAssertTrue(hidden.contains("hard to see"), hidden)
        let box = await faults(base + "<div style='position:absolute;left:100px;top:100px;width:200px;height:200px;overflow:hidden'><p>Much wider than that</p></div>"); XCTAssertTrue(box.contains("box around it"), box)
        let deco = await faults(base + "<p aria-hidden='true' style='left:700px;top:300px;color:#eee;font-size:400px'>Ab</p><p style='left:100px;top:100px'>Real</p>"); XCTAssertEqual(deco, "", "letters used as decoration")
        let svg = await faults("<svg viewBox='0 0 500 500'><rect width='500' height='500' fill='#fff'/><text x='400' y='250' font-size='60'>Bakery</text></svg>"); XCTAssertTrue(svg.contains("right edge"), svg)
        let none = await faults("<div></div>"); XCTAssertTrue(none.contains("empty"), none)
    }
    func testLettersOfTwoLinesThatTouch() async throws {
        func faults(_ gap: String, _ words: String) async -> String { await page("<style>.canvas{background:#fff;color:#000}h1{position:absolute;left:100px;top:200px;margin:0;font:800 120px/\(gap) Futura}</style><h1>\(words)</h1>", 1000, 1000).faults().joined(separator: "\n") }
        let tight = await faults("0.8", "Northgate<br>Chess Open"), wide = await faults("1.2", "Northgate<br>Chess Open"), clear = await faults("0.8", "Hands<br>on us")
        XCTAssertTrue(tight.contains("the letters touch"), tight); XCTAssertFalse(wide.contains("touch"), wide); XCTAssertFalse(clear.contains("touch"), clear)
    }
    func testItLeavesAsPictureDocumentAndDrawing() async throws {
        let one = await page("<svg viewBox='0 0 1000 1000'><rect width='1000' height='1000' fill='#c33'/><text x='100' y='500' font-size='90' fill='#fff'>Miette</text></svg>").room(), r = try XCTUnwrap(one)
        let png = await r.png(), rep = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(png))); XCTAssertEqual(rep.pixelsWide, 2000); XCTAssertEqual(rep.pixelsHigh, 2000); let c = try XCTUnwrap(rep.colorAt(x: 1900, y: 1900)?.usingColorSpace(.sRGB)); XCTAssertGreaterThan(c.redComponent, 0.6); XCTAssertLessThan(c.greenComponent, 0.4)
        let pdf = await r.pdf(), doc = try XCTUnwrap(PDFDocument(data: XCTUnwrap(pdf))); XCTAssertEqual(doc.pageCount, 1); XCTAssertEqual(doc.page(at: 0)?.bounds(for: .mediaBox).width, 1000); XCTAssertTrue(doc.string?.contains("Miette") == true, "real text, not a picture")
        let svg = try XCTUnwrap(r.svg()); XCTAssertTrue(XMLParser(data: svg).parse()); XCTAssertTrue(String(decoding: svg, as: UTF8.self).contains("xmlns=\"http://www.w3.org/2000/svg\""))
        XCTAssertEqual(r.fileName(.png), "Fair.png")
        let tall = await page("<style>section{height:1500px;background:#246;color:#fff;font-size:60px;padding:80px}</style><section>Top</section><section>End</section>", 1280, 0).room(), t = try XCTUnwrap(tall), big = await t.picture(scale: 1); XCTAssertEqual(big?.pixelsWide, 1280); XCTAssertEqual(big?.pixelsHigh, 3000); XCTAssertNil(t.svg())
        XCTAssertTrue(t.document(saved: true).contains("width:100%"))
    }

    /// GLIDE_DESIGNS=folder of block files, GLIDE_DESIGN_SHOTS=folder: every design is opened, measured, saved in each form and photographed.
    /// A file `words.txt` beside them has `name|word|word` for what must be readable on each. Writes checks.json.
    func testBench() async throws {
        let env = ProcessInfo.processInfo.environment; guard let from = env["GLIDE_DESIGNS"], let to = env["GLIDE_DESIGN_SHOTS"] else { throw XCTSkip("GLIDE_DESIGNS=folder GLIDE_DESIGN_SHOTS=folder") }
        let must = Dictionary(((try? String(contentsOfFile: env["GLIDE_DESIGN_WORDS"] ?? "", encoding: .utf8)) ?? "").split(separator: "\n").map { l in let p = l.split(separator: "|").map(String.init); return (p[0], Array(p.dropFirst())) }, uniquingKeysWith: { $1 }); var all: [[String: Any]] = []
        func plain(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "\u{2019}", with: "'").filter { !$0.isWhitespace } }
        for f in try FileManager.default.contentsOfDirectory(atPath: from).sorted() where f.hasSuffix(".jsonl") {
            let name = String(f.dropLast(6)), text = try String(contentsOfFile: from + "/" + f, encoding: .utf8); guard let b = text.components(separatedBy: "\n").last(where: { $0.contains("\"t\":\"design\"") }) else { all.append(["name": name, "opens": false, "faults": ["no design came"]]); continue }
            let p = PageWindow(); await p.load(); await js(p, "window.bad = []; addEventListener('error', e => bad.push(e.message)); glide.begin('W', \(name.hasPrefix("fr-")))"); let ok = await p.add(b), errors = await js(p, "return bad.join()") as? String ?? "?"
            guard ok, let r = await p.room() else { all.append(["name": name, "opens": false, "faults": ["not drawn"]]); continue }
            let wrong = await r.faults(), seen = plain(await r.lines().map(\.text).joined(separator: " ")), lost = (must[name.replacingOccurrences(of: "fr-", with: "")] ?? []).filter { !seen.contains(plain($0)) }
            let png = await r.png(), pdf = await r.pdf(), html = r.document(saved: true); try png?.write(to: URL(fileURLWithPath: "\(to)/\(name).png")); try pdf?.write(to: URL(fileURLWithPath: "\(to)/\(name).pdf")); try html.write(toFile: "\(to)/\(name).html", atomically: true, encoding: .utf8); if let s = r.svg() { try s.write(to: URL(fileURLWithPath: "\(to)/\(name).svg")) }
            let exports = (png?.count ?? 0) > 5_000 && pdf.flatMap(PDFDocument.init(data:))?.pageCount == (r.deck ? max(1, r.html.components(separatedBy: "class=\"slide").count - 1) : 1) && (r.one == nil || XMLParser(data: r.svg()!).parse())
            all.append(["name": name, "opens": errors.isEmpty, "faults": wrong, "words_missing": lost, "export": exports, "passes": errors.isEmpty && wrong.isEmpty && lost.isEmpty && exports])
            print("DESIGN \(name) \(errors.isEmpty && wrong.isEmpty && lost.isEmpty && exports ? "ok" : "WRONG") \(wrong) missing \(lost) export \(exports) \(errors)")
        }
        try JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: to + "/checks.json"))
    }
}
