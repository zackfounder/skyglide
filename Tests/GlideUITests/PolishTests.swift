import AppKit
import GlideKit
import SwiftUI
import WebKit
import XCTest
@testable import GlideUI

/// The finish of things: words that can be read, figures that settle, rows that arrive, and nothing that makes anybody wait.
@MainActor final class PolishTests: XCTestCase {
    private let facts = #"{"t":"facts","items":[{"label":"Put in","value":"€1,000"},{"label":"After 30 years","value":"€7,612.40","note":"at 7%"},{"label":"Best month","value":"September to October 2026"},{"label":"Winner","value":"Lisbon"}]}"#
    private func page(still: Bool = false, dark: Bool = false) async -> (PageWindow, NSWindow) {
        let p = PageWindow(); await p.load(); let w = p.web!; w.setValue(false, forKey: "windowOcclusionDetectionEnabled"); w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        if still {
            w.configuration.userContentController.addUserScript(.init(source: "const m = window.matchMedia.bind(window); window.matchMedia = q => q.includes('reduced-motion') ? { matches: true, addEventListener() {} } : m(q)", injectionTime: .atDocumentStart, forMainFrameOnly: true))
            p.webViewWebContentProcessDidTerminate(w); await p.load()
        }
        let win = NSWindow(contentRect: CGRect(x: -20000, y: 0, width: 880, height: 800), styleMask: .borderless, backing: .buffered, defer: false); win.isReleasedWhenClosed = false; win.contentView = w; win.orderBack(nil); return (p, win)
    }
    @discardableResult private func js(_ p: PageWindow, _ s: String) async -> Any? {
        do { return try await p.web?.callAsyncJavaScript(s, arguments: [:], in: nil, contentWorld: .page) } catch { XCTFail("\(error)"); return nil }
    }
    private func save(_ p: PageWindow, _ n: String) async throws {
        guard let f = ProcessInfo.processInfo.environment["GLIDE_PAGE_SHOTS"] else { return }
        let i = try await p.web!.takeSnapshot(configuration: nil); try NSBitmapImageRep(data: i.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(f)/\(n).png"))
    }

    func testWordsCanBeReadOnEveryGround() {
        for (n, p) in [("light", Palette.light), ("dark", .dark), ("light, more contrast", .current(dark: false, moreContrast: true)), ("dark, more contrast", .current(dark: true, moreContrast: true))] {
            for g in [p.paper, p.surface] { for (w, c) in [("ink", p.ink), ("muted", p.muted), ("clay words", p.fill)] { XCTAssertGreaterThanOrEqual(Palette.ratio(c, g), 4.5, "\(w), \(n)") } }
            XCTAssertGreaterThanOrEqual(Palette.ratio(p.onFill, p.fill), 4.5, n)
        }
        XCTAssertLessThan(Palette.ratio(Palette.light.accent, Palette.light.paper), 4.5, "why the clay of the lines is not used for small words")
    }
    func testThePageWritesItsClayWordsDeepEnough() async throws {
        for dark in [false, true] {
            let (p, win) = await page(still: true, dark: dark); defer { win.orderOut(nil) }
            let v = await js(p, "const s = getComputedStyle(document.documentElement); return ['--accent-text', '--paper', '--surface', '--muted', '--ink'].map(n => parseInt(s.getPropertyValue(n).trim().slice(1), 16))") as? [Int] ?? []
            XCTAssertEqual(v.count, 5); guard v.count == 5 else { return }; let q = dark ? Palette.dark : .light
            XCTAssertEqual(v.map(UInt.init), [q.fill, q.paper, q.surface, q.muted, q.ink], "the page and the app share one palette")
            XCTAssertGreaterThanOrEqual(Palette.ratio(UInt(v[0]), UInt(v[1])), 4.5)
        }
    }

    /// The right value is on the page at every moment, its place does not change, and the plain text is back at the end.
    func testFiguresSettleWithoutEverBeingWrong() async throws {
        let (p, win) = await page(); defer { win.orderOut(nil) }; await js(p, "glide.begin('W', false)"); _ = await p.add(facts)
        let read = "[...document.querySelectorAll('.facts dd')].map(d => d.textContent).join('|')", want = "€1,000|€7,612.40|September to October 2026|Lisbon"
        let r = await js(p, "const t = []; let rolled = 0; for (let i = 0; i < 70; i++) { t.push(\(read)); rolled = Math.max(rolled, document.querySelectorAll('.rolling').length); await new Promise(r => setTimeout(r, 15)); } return [[...new Set(t)].join('#'), String(rolled), String(document.querySelectorAll('.rolling, .facts dd i').length)]") as? [String] ?? []
        XCTAssertEqual(r.first, want, "one text, all the time"); XCTAssertEqual(r.last, "0", "the plain text is back"); XCTAssertEqual(r.dropFirst().first, "2", "only short figures roll, never names or long words")
        let w = await js(p, "const s = document.querySelectorAll('.facts dd span')[1], d = s.parentNode, m = () => { const g = document.createRange(); g.selectNodeContents(s); return g.getBoundingClientRect().width; }, a = m(), t = s.textContent; s.replaceChildren(...[...t].map(c => { const i = document.createElement('i'); i.textContent = c; return i; })); d.classList.add('rolling'); const z = m(); s.textContent = t; d.classList.remove('rolling'); return Math.abs(a - z)") as? Double ?? 99
        print("width of a rolling figure differs by \(w) px"); XCTAssertLessThan(w, 1.5)
        try await save(p, "polish-facts")
    }
    func testTheFirstKeyPutsEverythingInItsPlace() async throws {
        for (n, e) in [("wheel", "new WheelEvent('wheel')"), ("press", "new PointerEvent('pointerdown')"), ("key", "new KeyboardEvent('keydown', { key: 'a' })")] {
            let (p, win) = await page(); defer { win.orderOut(nil) }; await js(p, "glide.begin('W', false)"); for b in PageTests.sample.prefix(3) { _ = await p.add(b) }
            let run = "document.getAnimations().filter(a => a.playState === 'running' && a.effect.getTiming().iterations !== Infinity).length"
            let r = await js(p, "for (let i = 0; i < 100 && !\(run); i++) await new Promise(r => setTimeout(r, 5)); const a = \(run); dispatchEvent(\(e)); return [a, \(run)]") as? [Int] ?? []
            XCTAssertGreaterThan(r.first ?? 0, 0, n); XCTAssertEqual(r.last, 0, n)
        }
    }
    func testNothingBouncesAndReduceMotionIsStill() async throws {
        let css = String(decoding: PackageResources.page_css, as: UTF8.self), script = String(decoding: PackageResources.page_js, as: UTF8.self)
        for banned in ["hop", "bounce", "linear-gradient", "radial-gradient", "backdrop-filter"] { XCTAssertFalse(css.contains(banned) || script.contains(banned), banned) }
        XCTAssertNil(css.range(of: "cubic-bezier\\([^)]*,\\s*(1\\.[1-9]|-)", options: .regularExpression), "no overshoot")
        let (p, win) = await page(still: true); defer { win.orderOut(nil) }; await js(p, "glide.begin('W', false)"); _ = await p.add(facts)
        let n = await js(p, "glide.done(''); return document.getAnimations().length + document.querySelectorAll('.rolling').length") as? Int; XCTAssertEqual(n, 0)
    }

    /// Rows arrive one by one under the pen, and a long table costs the same per row as a short one.
    func testATableFillsRowByRow() async throws {
        let (p, win) = await page(); defer { win.orderOut(nil) }; await js(p, "glide.begin('W', false)")
        _ = await p.add(#"{"t":"grid","title":"Flights","cols":[{"name":"Airline","kind":"text"},{"name":"Price","kind":"price"},{"name":"Time","kind":"duration"}]}"#)
        for i in 0..<3 { _ = await p.add(#"{"t":"row","c":["Air \#(i)","€\#(90 + i)","2h 1\#(i)m"]}"#); try await Task.sleep(for: .milliseconds(40)) }
        let r = await js(p, "return [document.querySelectorAll('.sheet tbody tr').length, [...document.querySelectorAll('.sheet tbody tr')].filter(t => t.getAnimations().length).length, new DOMMatrix(getComputedStyle(document.querySelector('.writer')).transform).m42 > 0 ? 1 : 0]") as? [Int] ?? []
        XCTAssertEqual(r.first, 3); XCTAssertGreaterThan(r.dropFirst().first ?? 0, 0, "the newest is still arriving"); XCTAssertEqual(r.last, 1, "the pen follows"); try await save(p, "polish-rows")
        // An animation without any keyframes moves nothing, so the fade itself is read.
        let fade = await js(p, "glide.add({ t: 'row', c: ['New', '€99', '2h'] }); const a = document.querySelector('.sheet tbody tr:last-child').getAnimations()[0]; return a ? a.effect.getKeyframes().map(k => k.opacity).join() : ''") as? String; XCTAssertEqual(fade, "0,1")
        // The filter also holds for a row that comes later.
        let hid = await js(p, "const f = document.querySelector('.bar input'); f.value = 'swiss'; f.dispatchEvent(new Event('input')); glide.add({ t: 'row', c: ['Swiss', '€80', '2h'] }); glide.add({ t: 'row', c: ['Other', '€70', '2h'] }); const n = [...document.querySelectorAll('.sheet tbody tr')].filter(t => !t.hidden).length, c = document.querySelector('.count').textContent; f.value = ''; f.dispatchEvent(new Event('input')); return n + ' ' + c") as? String
        XCTAssertEqual(hid, "1 1 of 6")
        let t = await js(p, "const go = n => { const a = performance.now(); for (let i = 0; i < n; i++) glide.add({ t: 'row', c: ['Air ' + i, '€' + (100 + i), '3h'] }); return (performance.now() - a) / n; }; const a = go(100); go(300); return [a, go(100)]") as? [Double] ?? []
        print("ms per new row: first hundred \(t.first ?? -1), after four hundred \(t.last ?? -1)"); XCTAssertLessThan(t.last ?? 99, 2)
    }

    /// Nothing that moves may push other things around: only movements the compositor can do alone, or a line being drawn.
    func testMovementNeverLaysThePageOutAgain() async throws {
        let (p, win) = await page(); defer { win.orderOut(nil) }; await js(p, "glide.begin('W', false)")
        let r = await js(p, "const kinds = new Set(), slow = new Set(), look = () => document.getAnimations().forEach(a => { a.effect.getKeyframes().forEach(k => Object.keys(k).filter(n => !['offset', 'computedOffset', 'easing', 'composite'].includes(n)).forEach(n => kinds.add(n))); const t = a.effect.getTiming(); if (t.iterations !== Infinity && t.duration > 250) slow.add(a.animationName || a.effect.target.getAttribute('class') || a.effect.target.tagName); }); const t0 = performance.now(); for (const b of \("[" + PageTests.sample.filter { !$0.contains(#""t":"scene""#) }.joined(separator: ",") + "]")) glide.add(b); const built = performance.now() - t0; for (let i = 0; i < 40; i++) { look(); if (i == 20) scrollTo(0, 900); await new Promise(r => setTimeout(r, 20)); } glide.done(''); await new Promise(r => setTimeout(r, 30)); look(); return [[...kinds].sort().join(), [...slow].sort().join(), built.toFixed(1)]") as? [String] ?? []
        print("page moves only: \(r.first ?? "?"); longer than 250 ms: \(r.dropFirst().first ?? "?"); whole sample put on the page in \(r.last ?? "?") ms")
        XCTAssertTrue(Set((r.first ?? "x").split(separator: ",").map(String.init)).isSubset(of: ["opacity", "transform", "strokeDashoffset", "strokeDasharray"]), r.first ?? "")
        XCTAssertTrue(Set((r.dropFirst().first ?? "x").split(separator: ",").map(String.init)).isSubset(of: ["fade", "pull", "carry", "ink", "line", "wire", "desk"]), "only ink lines and the last goodbye take longer: \(r)")
    }
    /// The pen of the table stands on the table's edge and never makes it scroll.
    func testThePenDoesNotPushTheTable() async throws {
        let (p, win) = await page(); defer { win.orderOut(nil) }; await js(p, "glide.begin('W', false)"); _ = await p.add(#"{"t":"grid","title":"Flights","cols":[{"name":"Airline","kind":"text"},{"name":"Price","kind":"price"}]}"#)
        for i in 0..<4 { _ = await p.add(#"{"t":"row","c":["Air \#(i)","€\#(90 + i)"]}"#) }; try await Task.sleep(for: .milliseconds(600))
        let r = await js(p, "const s = document.querySelector('.sheet .scroll'), w = document.querySelector('.writer').getBoundingClientRect(), b = s.getBoundingClientRect(); return [s.scrollHeight - s.clientHeight, Math.abs(w.top - b.bottom)]") as? [Double] ?? [99, 99]
        XCTAssertEqual(r[0], 0, "no scroll bar"); XCTAssertLessThan(r[1], 4, "the pen is under the last row")
    }
    /// The line that bends into the tick when a task is done.
    func testTheTickIsCheapToDraw() {
        let c = CGContext(data: nil, width: 144, height: 68, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.scaleBy(x: 2, y: 2)
        let hand = InkHand(), trail = VoiceTrail(); _ = hand.pose(.init(kind: .acting, step: 2), level: 0, trail: trail, now: 0, still: false); _ = hand.pose(.init(kind: .acting, step: 2), level: 0, trail: trail, now: 5, still: false)
        let t = CACurrentMediaTime(); for i in 0..<600 { let q = hand.pose(.init(kind: .done, ticks: true), level: 0, trail: trail, now: 5 + Double(i) / 600 * 0.7, still: false); c.addPath(q.stroke.cgPath); c.fillPath() }
        let ms = (CACurrentMediaTime() - t) / 600 * 1000; print(String(format: "the line that bends into the tick: %.3f ms per frame", ms)); XCTAssertLessThan(ms, 30, "without the optimiser and on a busy Mac")
    }

    /// A refusal in the pill: what happened as the heading, what to do under it, nothing cut in either language.
    func testARefusalFitsThePill() async throws {
        for (l, why, so) in [(Language.en, "I only play chess against the computer. Open a game against the computer in your browser, then say \u{201C}play chess\u{201D}.", "Nothing was changed."), (.fr, "Je joue aux échecs seulement contre l’ordinateur. Ouvrez une partie contre l’ordinateur dans votre navigateur, puis dites «\u{202F}joue aux échecs\u{202F}».", "Rien n’a été modifié.")] {
            let r = Refusal(why), m = PillModel(); m.language = l; m.content = PillContent(.needsHelp(title: r.title, detail: r.next + " " + so, options: []), l); m.focus = m.content.firstFocus; m.opened = true
            let z = NSHostingController(rootView: Pill(model: m, frozen: true)).sizeThatFits(in: CGSize(width: Pill.width, height: 10_000)); XCTAssertLessThanOrEqual(z.width, Pill.card); XCTAssertLessThan(z.height, 240)
            guard let f = ProcessInfo.processInfo.environment["GLIDE_PAGE_SHOTS"] else { continue }
            let h = NSHostingView(rootView: Pill(model: m, frozen: true).padding(32).background(Color(hex: Palette.light.paper))); h.appearance = NSAppearance(named: .aqua); h.frame = CGRect(origin: .zero, size: h.fittingSize); h.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(100))
            let rep = try XCTUnwrap(h.bitmapImageRepForCachingDisplay(in: h.bounds)); h.cacheDisplay(in: h.bounds, to: rep); try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(f)/refusal-\(l.rawValue).png"))
        }
    }
}
