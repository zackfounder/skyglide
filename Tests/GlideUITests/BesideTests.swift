import AppKit
import GlideKit
import Metal
import QuartzCore
import SwiftUI
import WebKit
import XCTest
@testable import GlideUI

/// The small sheet beside the user's window, and what ties it to the marks. Nothing here opens a window the user could see.
@MainActor final class BesideTests: XCTestCase {
    override func setUp() async throws { NSApplication.shared.setActivationPolicy(.prohibited) }
    private let desk = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private func mark(_ n: Int, _ s: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 90, _ h: CGFloat = 28) -> ScreenMark { ScreenMark(number: n, label: s, rect: CGRect(x: x, y: y, width: w, height: h)) }

    // MARK: Place
    func testTheSheetLiesBesideTheWindowWhereThereIsRoom() throws {
        let right = try XCTUnwrap(SheetPlace.find(window: CGRect(x: 60, y: 100, width: 800, height: 700), screen: desk, marked: []))
        XCTAssertEqual(right.room.minX, 874); XCTAssertEqual(right.hinge, .minXEdge); XCTAssertTrue((380...440).contains(right.room.width))
        let left = try XCTUnwrap(SheetPlace.find(window: CGRect(x: 600, y: 100, width: 830, height: 700), screen: desk, marked: []))
        XCTAssertEqual(left.room.maxX, 586); XCTAssertEqual(left.hinge, .maxXEdge)
        let f = right.frame(height: 300, top: 800); XCTAssertEqual(f.maxY, 800); XCTAssertEqual(f.height, 300)
        XCTAssertTrue(desk.contains(right.frame(height: 5000, top: 800)), "never taller than the screen"); XCTAssertGreaterThan(right.frame(height: 860, top: 800).maxY, 800, "it moves up when it needs more height")
    }
    func testOverAFullWindowItNeverCoversAMark() throws {
        var seed = SystemRandomNumberGenerator(), found = 0
        for _ in 0..<400 {
            let marks = (0..<Int.random(in: 1...5, using: &seed)).map { _ in CGRect(x: .random(in: 0...1340, using: &seed), y: .random(in: 0...870, using: &seed), width: .random(in: 20...300, using: &seed), height: .random(in: 20...60, using: &seed)) }
            guard let p = SheetPlace.find(window: desk, screen: desk, marked: marks) else { continue }
            found += 1; for m in marks { XCTAssertFalse(p.frame(height: 5000, top: 900).intersects(m)) }; XCTAssertTrue(desk.contains(p.room))
        }
        XCTAssertGreaterThan(found, 380)
        XCTAssertNil(SheetPlace.find(window: desk, screen: desk, marked: [desk]), "with a mark everywhere there is no sheet")
    }
    // MARK: Unfolding
    func testItOpensOnItsHingeInHalfASecond() {
        XCTAssertLessThanOrEqual(Unfold.time, 0.5); let z = CGSize(width: 400, height: 500)
        for (anchor, hinge) in [(CGPoint(x: 0.5, y: 0.5), CGRectEdge.minXEdge), (.zero, .maxXEdge), (.zero, .minXEdge)] {
            let f = Unfold.frames(z, anchor: anchor, hinge: hinge), x = (hinge == .minXEdge ? 0 : z.width) - anchor.x * z.width, far = (hinge == .minXEdge ? z.width : 0) - anchor.x * z.width, y = z.height / 2 - anchor.y * z.height
            func at(_ t: CATransform3D, _ x: CGFloat) -> CGFloat { (x * t.m11 + y * t.m21 + t.m41) / (x * t.m14 + y * t.m24 + t.m44) }
            for t in f { XCTAssertEqual(at(t, x), x, accuracy: 0.01, "the hinge stays") }
            XCTAssertEqual(at(f[0], far), x, accuracy: 30, "it starts folded away"); XCTAssertEqual(at(f.last!, far), far, accuracy: 0.01, "and ends flat")
            let way = f.map { abs(at($0, far) - x) }; for (a, b) in zip(way, way.dropFirst()) { XCTAssertGreaterThanOrEqual(b, a - 0.5) }
        }
    }
    func testThePaperNeverTakesTheKeyboard() { let p = SheetPanel(); XCTAssertFalse(p.canBecomeKey); XCTAssertFalse(p.canBecomeMain); XCTAssertTrue(p.styleMask.contains(.nonactivatingPanel)); XCTAssertFalse(p.isVisible) }

    // MARK: Line and strokes
    func testTheLineRunsFromTheMarkToItsStep() {
        let sheet = CGRect(x: 900, y: 200, width: 400, height: 500), plan = MarkPlan([mark(1, "Open Share", 100, 100), mark(2, "Copy link", 420, 420), mark(3, "Done", 700, 600)], mainHeight: 900, screens: [desk], numbered: true)
        for i in plan.items {
            let l = SheetLine(i, others: plan.items.filter { $0.number != i.number }, sheet: sheet, y: 640)
            XCTAssertEqual(l.pts.last?.x, 900); XCTAssertEqual(l.pts.last?.y ?? 0, 640, accuracy: 0.01)
            XCTAssertFalse(l.pts.contains { i.tag.contains($0) || i.target.contains($0) || sheet.insetBy(dx: 1, dy: 1).contains($0) })
        }
        XCTAssertEqual(SheetLine(plan.items[0], others: [], sheet: sheet, y: 5000).pts.last?.y, 684, "never past the corner of the sheet")
    }
    func testOneMarkHasANumberOnlyWithASheet() {
        XCTAssertEqual(MarkPlan([mark(1, "Share", 100, 100)], mainHeight: 900, screens: [desk]).items[0].number, "")
        XCTAssertEqual(MarkPlan([mark(1, "Share", 100, 100)], mainHeight: 900, screens: [desk], numbered: true).items[0].number, "1")
    }
    func testFreeStrokesStayOnTheDeskAndClearOfEachOther() {
        let a = CGRect(x: 100, y: 100, width: 200, height: 40), b = CGRect(x: 700, y: 500, width: 90, height: 30)
        let p = SketchPlan([ScreenStroke(.ring, a, label: "Main menu"), ScreenStroke(.arrow, a, to: b, label: "leads to"), ScreenStroke(.underline, b, label: "Total"), ScreenStroke(.aside, CGRect(x: 1300, y: 860, width: 130, height: 30), label: "Look here")], mainHeight: 900, screens: [desk])
        XCTAssertEqual(p.items.count, 4); XCTAssertEqual(p.items[1].strokes.count, 3, "a line and its head"); XCTAssertTrue(desk.contains(p.box))
        let slips = p.items.compactMap(\.slip); for i in slips.indices { for j in slips.indices where j > i { XCTAssertFalse(slips[i].intersects(slips[j])) } }
        XCTAssertTrue(SketchPlan([ScreenStroke(.arrow, a, to: a.offsetBy(dx: 20, dy: 0)), ScreenStroke(.aside, a), ScreenStroke(.ring, CGRect(x: 9000, y: 0, width: 5, height: 5)), ScreenStroke(.ring, CGRect(x: CGFloat.nan, y: 0, width: 5, height: 5))], mainHeight: 900, screens: [desk]).items.isEmpty)
    }

    // MARK: The page
    private func lesson(_ marks: [ScreenMark], fr: Bool = false, title: String = "Share this") async -> PageWindow {
        let p = PageWindow(); await p.load(); await p.call("glide.beside(true); glide.begin('w', f, t)", ["f": fr, "t": title]); await p.beside.marked(marks); return p
    }
    private func number(_ p: PageWindow, _ js: String) async -> Double? { (await p.call(js) as? NSNumber)?.doubleValue }
    func testStepsAreTheMarksAndTheWriterOnlyAddsWords() async throws {
        let p = await lesson([mark(1, "Open Share", 10, 10), mark(2, "Copy <b>link</b>", 10, 90)])
        await p.quick("Two presses."); var ok = await p.add(#"{"t":"steps","items":[{"n":1,"text":"The menu opens."},{"n":9,"text":"No such mark"}]}"#); XCTAssertTrue(ok)
        ok = await p.add(#"{"t":"title","text":"Share a page","sub":"Anyone with the link can read."}"#); XCTAssertTrue(ok); ok = await p.add(#"{"t":"nope"}"#); XCTAssertFalse(ok)
        let r = await p.call("return [...document.querySelectorAll('.lesson li')].map(l => l.dataset.n + l.textContent).concat([...document.querySelector('#page').children].map(e => e.dataset.t || e.className), String(document.querySelectorAll('.lesson b, .quick').length))") as? [String]
        XCTAssertEqual(r, ["1Open ShareThe menu opens.", "2Copy <b>link</b>", "title", "block lesson", "desk", "0"])
        // The page answers with numbers only.
        for q in ["return glide.at(glide.row(2) + 2)", "return glide.at(-5)", "return glide.row(1)", "return glide.row(77)", "return glide.height()"] { let n = await number(p, q); XCTAssertNotNil(n, q) }
        let at = await number(p, "return glide.at(glide.row(2) + 2)"); XCTAssertEqual(at, 2)
    }
    func testAPressedMarkGetsItsTickAndTheNextIsCurrent() async throws {
        let marks = [mark(1, "One", 100, 100), mark(2, "Two", 300, 100)], p = await lesson(marks), plan = MarkPlan(marks, mainHeight: 900, screens: [desk], numbered: true); p.beside.items = { plan.items }
        XCTAssertEqual(p.beside.now, 1)
        p.beside.pressed(at: CGPoint(x: 900, y: 10)); p.beside.pressed(at: plan.items[0].target.center); try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(p.beside.ticked, [1]); XCTAssertEqual(p.beside.now, 2); let did = await number(p, "return document.querySelectorAll('.did').length"); XCTAssertEqual(did, 1)
        // The next screen goes on with the numbers. What was before is done.
        await p.beside.marked([mark(3, "Three", 10, 10)]); XCTAssertEqual(p.beside.ticked, [1, 2]); XCTAssertEqual(p.beside.now, 3); let all = await number(p, "return document.querySelectorAll('.lesson li').length"); XCTAssertEqual(all, 3)
        var drawn: [Int] = []; p.beside.redraw = { drawn.append($0) }; await p.beside.go(to: 2, again: true); XCTAssertEqual(drawn, [2], "pointing at a step draws its mark again")
    }
    func testAFullPageIsAsBefore() async throws {
        let p = PageWindow(); await p.load(); await p.call("glide.beside(true); glide.begin('w', false); glide.beside(false); glide.begin('w', false)"); let ok = await p.add(#"{"t":"steps","items":[{"title":"A"}]}"#); XCTAssertTrue(ok)
        let n = await number(p, "return document.querySelectorAll('.beside, .lesson').length"); XCTAssertEqual(n, 0); XCTAssertFalse(p.isBeside); XCTAssertNil(p.window); await p.putAway()
        XCTAssertTrue(PageWindow.html().contains("default-src 'none'")); XCTAssertFalse(PageWindow.html().contains("messageHandlers"), "the page cannot call Skyglide")
    }
    func testStrokesFollowTheRulesOfMarks() {
        let p = PillPresenter(settings: GlideSettings(), windows: false); var drawn = 0; p.drawStrokes = { _ in drawn += 1 }; let s = [ScreenStroke(.ring, desk)]
        (p as StatePresenter).sketch(s); XCTAssertEqual(drawn, 1); XCTAssertTrue(p.marking); XCTAssertTrue(p.key(.escape)); XCTAssertFalse(p.marking)
        p.stopped(); p.sketch(s); XCTAssertEqual(drawn, 1, "nothing is drawn after a stop"); p.show(.thinking("new")); p.sketch(s); XCTAssertEqual(drawn, 2); p.show(.hidden); p.show(.thinking("next")); XCTAssertFalse(p.marking, "a new request takes them away")
    }

    /// The whole way of one lesson, laid out but never put on the screen.
    func testALessonOpensGrowsAndLeaves() async throws {
        let main = try XCTUnwrap(NSScreen.screens.first).frame, p = PageWindow(); p.beside.onScreen = false; var seen: [Bool] = [], redrawn: [Int] = []; p.onBeside = { seen.append($0) }
        let marks = [mark(1, "Open Share", 120, 120), mark(2, "Copy link", 200, 300)], plan = MarkPlan(marks, mainHeight: main.height, screens: [main], numbered: true); p.beside.items = { plan.items }; p.beside.redraw = { redrawn.append($0) }
        p.marked(marks); await p.beside(CGRect(x: 60, y: 60, width: 500, height: 500)); await p.begin(title: "Show me how to share", language: .en)
        XCTAssertTrue(p.isBeside); XCTAssertNil(p.window, "no full page opens"); XCTAssertEqual(seen, [true]); XCTAssertEqual(redrawn, [1]); XCTAssertFalse(p.beside.panel?.isVisible ?? true)
        let small = try XCTUnwrap(p.beside.frame); XCTAssertTrue((380...440).contains(small.width)); for i in plan.items { XCTAssertFalse(small.intersects(i.loop.box)) }
        XCTAssertEqual(p.beside.way?.pts.last?.x, small.minX, "the line reaches the sheet")
        let ok = await p.add(Self.chart); XCTAssertTrue(ok); await p.finish(note: nil); try await Task.sleep(for: .milliseconds(400))
        let big = try XCTUnwrap(p.beside.frame), h = await number(p, "return glide.height()") ?? 0; XCTAssertGreaterThan(big.height, small.height + 100); XCTAssertEqual(big.height, min(CGFloat(h) + SheetPaper.strip, p.beside.place?.room.height ?? 0), accuracy: 2)
        await p.putAway(); XCTAssertFalse(p.isBeside); XCTAssertEqual(seen, [true, false]); XCTAssertNil(p.beside.panel)
        // Marks that are gone are not listed on a later sheet.
        p.unmarked(); await p.beside(CGRect(x: 60, y: 60, width: 500, height: 500)); await p.begin(title: "Explain this screen", language: .en); let n = await number(p, "return document.querySelectorAll('.lesson li').length"); XCTAssertEqual(n, 0); await p.putAway()
    }

    // MARK: What a second reader found
    private let share = [ScreenMark(number: 1, label: "Open Share", rect: CGRect(x: 120, y: 120, width: 90, height: 28)), ScreenMark(number: 2, label: "Copy link", rect: CGRect(x: 200, y: 300, width: 90, height: 28))], place = CGRect(x: 60, y: 60, width: 500, height: 500)
    private func opened(home: pid_t = 7001, front: pid_t = 7001) async -> PageWindow {
        let p = PageWindow(); p.beside.onScreen = false; p.beside.frontmost = { front }; p.marked(share); await p.belongs(to: home); await p.beside(place); await p.begin(title: "Show me how", language: .en); return p
    }
    func testTheSheetBelongsToTheAppItExplains() async throws {
        let main = try XCTUnwrap(NSScreen.screens.first).frame, plan = MarkPlan(share, mainHeight: main.height, screens: [main], numbered: true)
        // The user went to another app, say one that is blocked, while the sheet was opening.
        let p = await opened(front: 7002); XCTAssertTrue(p.isBeside); XCTAssertTrue(p.beside.isAway); XCTAssertNil(p.beside.way, "no line over the other app")
        p.beside.items = { plan.items }; XCTAssertFalse(p.takesEscape, "Escape is the other app's own"); await p.beside.marked(share); XCTAssertNil(p.beside.way); XCTAssertTrue(p.beside.isAway, "new marks do not make the other app its home")
        p.beside.pressed(at: plan.items[0].target.center); try await Task.sleep(for: .milliseconds(100)); XCTAssertEqual(p.beside.ticked, [])
        p.beside.front(7001); XCTAssertFalse(p.beside.isAway); XCTAssertTrue(p.takesEscape); try await Task.sleep(for: .milliseconds(150)); XCTAssertNotNil(p.beside.way)
        p.beside.front(7002); XCTAssertTrue(p.beside.isAway); p.beside.frontmost = { 7002 }; await p.belongs(to: 7002); XCTAssertFalse(p.beside.isAway, "the lesson went on there"); await p.putAway()
    }
    func testEscapeIsGivenBackWhileTheSheetIsAway() async {
        let pill = PillPresenter(settings: GlideSettings(), windows: false), p = await opened(); pill.sheet = p; pill.drawMarks = { _ in }; pill.mark(share); XCTAssertTrue(pill.holdsEscape)
        p.beside.front(7002); XCTAssertFalse(pill.holdsEscape); p.beside.front(7001); XCTAssertTrue(pill.holdsEscape); XCTAssertTrue(pill.key(.escape)); XCTAssertFalse(p.isBeside); XCTAssertFalse(pill.marking)
    }
    func testWhatIsClosedWhileItOpensStaysClosed() async {
        let p = PageWindow(); p.beside.onScreen = false; p.marked(share); await p.beside(place); async let a: Void = p.begin(title: "Show me how", language: .en); await Task.yield(); try? await Task.sleep(for: .milliseconds(5)); p.close(); await a
        XCTAssertFalse(p.isBeside); let w = await p.wanted(); XCTAssertFalse(w)
        // Stopped between the two calls: no sheet, and above all no full page in the user's face.
        let q = PageWindow(); q.beside.onScreen = false; await q.beside(place); await q.putAway(); await q.begin(title: "Show me how", language: .en); XCTAssertNil(q.window); XCTAssertFalse(q.isBeside)
    }
    func testASheetWithNoRoomIsNotWanted() async throws {
        let main = try XCTUnwrap(NSScreen.screens.first).frame, p = PageWindow(); p.beside.onScreen = false; let all = MarkPlan([ScreenMark(number: 1, label: "All", rect: CGRect(origin: .zero, size: main.size))], mainHeight: main.height, screens: [main]); p.beside.items = { all.items }
        await p.beside(place); await p.begin(title: "Explain", language: .en); XCTAssertFalse(p.isBeside); let w = await p.wanted(); XCTAssertFalse(w)
    }
    /// "Open as a page" while it is still being written: the words that come later still go under their own steps.
    func testAPageMadeFromASheetIsWrittenToTheEnd() async throws {
        let p = await lesson(share); await p.call("glide.beside(false)"); let ok = await p.add(#"{"t":"steps","items":[{"n":1,"text":"The menu opens."}]}"#); XCTAssertTrue(ok)
        let n = await number(p, "return document.querySelectorAll('ol.steps').length"), li = await number(p, "return [...document.querySelectorAll('li p')].length"); XCTAssertEqual(n, 1); XCTAssertEqual(li, 1)
    }
    func testAClosedSheetIsFinished() async {
        let p = await opened(); var busy = await number(p, "return document.querySelectorAll('.desk .now').length"); XCTAssertEqual(busy, 1); await p.putAway(); busy = await number(p, "return document.querySelectorAll('.desk .now').length"); XCTAssertEqual(busy, 0, "the menu can show it again, and it must not say it is still writing")
    }
    func testATagUnderTheSheetMoves() {
        let m = [mark(1, "Open Share", 700, 100), mark(2, "Copy link", 300, 400)], was = MarkPlan(m, mainHeight: 900, screens: [desk]), sheet = CGRect(x: 812, y: 100, width: 408, height: 780); XCTAssertTrue(was.items.contains { $0.tag.intersects(sheet) })
        var now = MarkPlan(m, mainHeight: 900, screens: [desk], avoid: [sheet], numbered: true); now.keep(was, clearOf: [sheet]); XCTAssertFalse(now.items.contains { $0.tag.intersects(sheet) })
        var same = MarkPlan(m, mainHeight: 900, screens: [desk], numbered: true); same.keep(was, clearOf: [CGRect(x: 1300, y: 0, width: 9, height: 9)]); XCTAssertEqual(same.items.map(\.tag), was.items.map(\.tag))
    }

    // MARK: Pictures
    private func render(_ name: String, _ size: CGSize, dark: Bool, at t: CFTimeInterval, _ layers: [CALayer]) throws {
        let dir = ProcessInfo.processInfo.environment["GLIDE_BESIDE_SHOTS"]!, k: CGFloat = 2, W = Int(size.width * k), H = Int(size.height * k)
        let dev = try XCTUnwrap(MTLCreateSystemDefaultDevice()), root = CALayer(), all = CALayer(); root.frame = CGRect(x: 0, y: 0, width: W, height: H); root.backgroundColor = NSColor(hex: dark ? 0x3A4046 : 0xB9C3CB).cgColor
        all.anchorPoint = .zero; all.bounds = CGRect(origin: .zero, size: size); all.transform = CATransform3DMakeScale(k, k, 1); layers.forEach(all.addSublayer); root.addSublayer(all)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: W, height: H, mipmapped: false); d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
        let tex = try XCTUnwrap(dev.makeTexture(descriptor: d)), r = CARenderer(mtlTexture: tex, options: nil); r.layer = root; r.bounds = root.frame; CATransaction.flush()
        r.beginFrame(atTime: t, timeStamp: nil); r.addUpdate(r.bounds); r.render(); r.endFrame()
        let q = dev.makeCommandQueue()!.makeCommandBuffer()!; q.commit(); q.waitUntilCompleted(); usleep(80_000)
        var px = [UInt8](repeating: 0, count: W * H * 4); tex.getBytes(&px, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue, space = CGColorSpace(name: CGColorSpace.sRGB)!
        let c = CGContext(data: &px, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: space, bitmapInfo: info)!, up = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info)!
        up.translateBy(x: 0, y: CGFloat(H)); up.scaleBy(x: 1, y: -1); up.draw(c.makeImage()!, in: CGRect(x: 0, y: 0, width: W, height: H))
        try NSBitmapImageRep(cgImage: up.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }
    /// A made-up app window. Items are drawn where the marks think they are, counted from the top left of the desk.
    private func app(_ frame: CGRect, high: CGFloat, dark: Bool, _ items: [(String, CGRect)], bars: [(String, CGFloat)] = [], plot: CGRect = .zero) -> CALayer {
        let l = CALayer(); l.frame = frame; l.backgroundColor = NSColor(hex: dark ? 0x2B2C30 : 0xFFFFFF).cgColor; l.cornerRadius = 10; l.shadowOpacity = 0.3; l.shadowRadius = 18; l.shadowOffset = CGSize(width: 0, height: -8)
        let head = CALayer(); head.frame = CGRect(x: 0, y: frame.height - 44, width: frame.width, height: 44); head.backgroundColor = NSColor(hex: dark ? 0x36373C : 0xF0F0F2).cgColor; head.cornerRadius = 10; head.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]; l.addSublayer(head)
        for (i, c) in [0xEC6A5E, 0xF4BF4F, 0x61C554].enumerated() { let d = CALayer(); d.frame = CGRect(x: 16 + CGFloat(i) * 20, y: frame.height - 28, width: 12, height: 12); d.cornerRadius = 6; d.backgroundColor = NSColor(hex: UInt(c)).cgColor; l.addSublayer(d) }
        func words(_ s: String, _ r: CGRect, _ size: CGFloat, box: Bool) {
            let b = CALayer(); b.frame = CGRect(x: r.minX - frame.minX, y: high - r.maxY - frame.minY, width: r.width, height: r.height)
            if box { b.backgroundColor = NSColor(hex: dark ? 0x55565C : 0xFFFFFF).cgColor; b.cornerRadius = 6; b.borderWidth = 1; b.borderColor = NSColor(hex: dark ? 0x6A6B72 : 0xC9C9CE).cgColor }
            let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: NSColor(hex: dark ? 0xE6E6E8 : 0x333336)]), z = a.size()
            b.addSublayer(CALayer.words(a, CGRect(x: box ? (r.width - z.width) / 2 : 0, y: (r.height - z.height) / 2, width: ceil(z.width) + 2, height: ceil(z.height)), scale: 2)); l.addSublayer(b)
        }
        for (s, r) in items { words(s, r, r.height > 34 ? 22 : 13, box: r.height < 34) }
        let top = bars.map(\.1).max() ?? 1, step = plot.width / CGFloat(max(1, bars.count))
        for (i, b) in bars.enumerated() {
            let h = b.1 / top * (plot.height - 50), x = plot.minX + step * CGFloat(i) + step * 0.2, bar = CALayer(); bar.frame = CGRect(x: x - frame.minX, y: high - plot.maxY - frame.minY + 26, width: step * 0.6, height: h); bar.backgroundColor = NSColor(hex: 0x5B8DEF).cgColor; l.addSublayer(bar)
            words(b.0, CGRect(x: x, y: plot.maxY - 22, width: step * 0.6, height: 35), 12, box: false); words("\(Int(b.1))", CGRect(x: x + step * 0.18, y: plot.maxY - 26 - h - 22, width: 30, height: 35), 12, box: false)
        }
        return l
    }
    /// The real page on the real paper, as one picture that can be turned.
    private func paper(_ p: PageWindow, _ place: SheetPlace, top: CGFloat, dark: Bool, fr: Bool, unfold t0: CFTimeInterval? = nil) async throws -> (CALayer, CGRect) {
        let web = p.web!, look = NSAppearance(named: dark ? .darkAqua : .aqua), pal = dark ? Palette.dark : Palette.light; web.setValue(false, forKey: "windowOcclusionDetectionEnabled"); web.appearance = look
        let win = NSWindow(contentRect: CGRect(x: -20000, y: 0, width: place.room.width, height: 900), styleMask: .borderless, backing: .buffered, defer: false); win.isReleasedWhenClosed = false; win.contentView = web; win.orderBack(nil); defer { win.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(200)); await p.call("window.dispatchEvent(new Event('resize'))"); try await Task.sleep(for: .milliseconds(1400))
        let high = await number(p, "return glide.height()") ?? 300, f = place.frame(height: CGFloat(high) + SheetPaper.strip, top: top); win.setContentSize(CGSize(width: f.width, height: f.height - SheetPaper.strip)); try await Task.sleep(for: .milliseconds(500))
        let shot = try await web.takeSnapshot(configuration: nil), l = CALayer(), inner = CALayer(), page = CALayer(), shade = CALayer(), bar = CALayer()
        let host = NSHostingView(rootView: SheetBar(l: fr ? .fr : .en, full: {}, close: {})); host.appearance = look; host.frame = CGRect(x: 0, y: 0, width: f.width, height: SheetPaper.strip); host.layoutSubtreeIfNeeded()
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(f.width) * 2, pixelsHigh: Int(SheetPaper.strip) * 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!; rep.size = host.bounds.size; host.cacheDisplay(in: host.bounds, to: rep)
        l.frame = f; let shape = CGPath(roundedRect: l.bounds, cornerWidth: Radius.card, cornerHeight: Radius.card, transform: nil); l.shadowPath = shape; l.shadowColor = NSColor(hex: pal.shadow).cgColor; l.shadowOpacity = Float(pal.shadowOpacity) * 1.4; l.shadowRadius = 14; l.shadowOffset = CGSize(width: 0, height: -5)
        inner.frame = l.bounds; inner.cornerRadius = Radius.card; inner.masksToBounds = true; inner.backgroundColor = NSColor(hex: pal.paper).cgColor; inner.borderWidth = 1; inner.borderColor = NSColor(hex: pal.line).cgColor
        page.frame = CGRect(x: 0, y: 0, width: f.width, height: f.height - SheetPaper.strip); page.contents = shot.cgImage(forProposedRect: nil, context: nil, hints: nil); bar.frame = CGRect(x: 0, y: f.height - SheetPaper.strip, width: f.width, height: SheetPaper.strip); bar.contents = rep.cgImage
        shade.frame = l.bounds; shade.backgroundColor = NSColor(hex: pal.shadow).cgColor; shade.opacity = 0; [page, bar, shade].forEach(inner.addSublayer); l.addSublayer(inner)
        if let t0 { Unfold.play(l, shade: shade, hinge: place.hinge, at: t0) }; return (l, f)
    }
    static let chart = #"{"t":"chart","kind":"bar","title":"March brought in the most","sub":"New customers a month","x":["Jan","Feb","Mar","Apr","May"],"series":[{"name":"Customers","y":[42,58,97,71,64]}],"note":"Numbers read on your screen, in Growth report."}"#
    /// GLIDE_BESIDE_SHOTS=folder draws the window, the marks, the line and the sheet together.
    func testPictures() async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_BESIDE_SHOTS"] != nil else { throw XCTSkip("GLIDE_BESIDE_SHOTS=folder") }
        let wide = CGSize(width: 1440, height: 900), small = CGSize(width: 1024, height: 700)
        let share = [mark(1, "Open Share", 640, 96, 76, 26), mark(2, "Choose who can read", 250, 300, 210, 28), mark(3, "Copy the link", 520, 470, 104, 28)], shareFR = zip(share, ["Ouvre Partager", "Choisis qui peut lire", "Copie le lien"]).map { ScreenMark(number: $0.number, label: $1, rect: $0.rect) }
        let howItems: [(String, CGRect)] = [("Share", share[0].rect), ("Anyone with the link", share[1].rect), ("Copy link", share[2].rect), ("Project notes", CGRect(x: 110, y: 160, width: 300, height: 40)), ("Print", CGRect(x: 550, y: 96, width: 70, height: 26))]
        let months: [(String, CGFloat)] = [("Jan", 42), ("Feb", 58), ("Mar", 97), ("Apr", 71), ("May", 64)], plot = CGRect(x: 110, y: 230, width: 640, height: 400)
        struct Shot { let name: String, size: CGSize, window: CGRect, dark: Bool, fr: Bool, title: String, marks: [ScreenMark], items: [(String, CGRect)], bars: [(String, CGFloat)], plot: CGRect, blocks: [String], strokes: [ScreenStroke], ticks: [Int], unfold: Double? }
        let explain = [mark(1, "The best month", 390, 270, 80, 340), mark(2, "The slow start", 135, 430, 90, 180)], explainFR = zip(explain, ["Le meilleur mois", "Un début lent"]).map { ScreenMark(number: $0.number, label: $1, rect: $0.rect) }
        let how = [#"{"t":"title","text":"Share your notes","sub":"One link lets anyone read them. Choose who first, then copy."}"#, #"{"t":"steps","items":[{"n":1,"text":"A small panel opens under the button."},{"n":2,"text":"Pick this if they have no account."},{"n":3,"text":"The link is ready to paste in a message."}]}"#]
        let flow = #"{"t":"flow","title":"Who sees what","nodes":[{"id":"a","label":"You","note":"can edit"},{"id":"b","label":"The link"},{"id":"c","label":"Your friend","note":"can read"}],"links":[["a","b","copy"],["b","c","open"]]}"#
        let howFR = [#"{"t":"title","text":"Partage tes notes","sub":"Un seul lien suffit pour les lire. Choisis d’abord qui, puis copie."}"#, #"{"t":"steps","items":[{"n":1,"text":"Un petit panneau s’ouvre sous le bouton."},{"n":2,"text":"À prendre si la personne n’a pas de compte."},{"n":3,"text":"Le lien est prêt à coller dans un message."}]}"#]
        let what = [#"{"t":"title","text":"A strong March","sub":"New customers doubled from January to March, then slowed a little."}"#, #"{"t":"steps","items":[{"n":1,"text":"97 new customers, more than any other month."},{"n":2,"text":"Only 42 joined in January."}]}"#, Self.chart]
        let whatFR = [#"{"t":"title","text":"Un très bon mois de mars","sub":"Les nouveaux clients ont doublé entre janvier et mars, puis un peu ralenti."}"#, #"{"t":"steps","items":[{"n":1,"text":"97 nouveaux clients, plus que tout autre mois."},{"n":2,"text":"Seulement 42 en janvier."}]}"#,
                      Self.chart.replacingOccurrences(of: "March brought in the most", with: "Mars a rapporté le plus").replacingOccurrences(of: "New customers a month", with: "Nouveaux clients par mois").replacingOccurrences(of: "Numbers read on your screen, in Growth report.", with: "Chiffres lus à l’écran, dans Growth report.")]
        let scene = #"{"t":"scene","title":"The part you are holding","camera":[30,25],"objects":[{"shape":"cylinder","r":2,"h":0.5,"color":"muted","label":"Base"},{"shape":"cylinder","at":[0,1.2,0],"r":0.8,"h":2,"color":2,"label":"Shaft"},{"shape":"torus","at":[0,2.3,0],"r":1.1,"tube":0.2,"color":1,"label":"Ring"}],"note":"Turn it to see the ring from above."}"#
        let win = CGRect(x: 80, y: 180, width: 740, height: 660), big = CGRect(x: 0, y: 0, width: 1024, height: 676)
        let shots = [
            Shot(name: "how-light-en", size: wide, window: win, dark: false, fr: false, title: "Show me how to share", marks: share, items: howItems, bars: [], plot: .zero, blocks: how + [flow], strokes: [], ticks: [1], unfold: nil),
            Shot(name: "how-dark-fr", size: wide, window: win, dark: true, fr: true, title: "Montre-moi comment partager", marks: shareFR, items: howItems, bars: [], plot: .zero, blocks: howFR, strokes: [], ticks: [], unfold: nil),
            Shot(name: "start-light-en", size: wide, window: win, dark: false, fr: false, title: "Show me how to share", marks: share, items: howItems, bars: [], plot: .zero, blocks: [], strokes: [], ticks: [], unfold: nil),
            Shot(name: "chart-light-en", size: wide, window: win, dark: false, fr: false, title: "Explain this chart", marks: explain, items: [("Growth report", CGRect(x: 110, y: 130, width: 300, height: 40))], bars: months, plot: plot, blocks: what, strokes: [ScreenStroke(.arrow, explain[1].rect, to: explain[0].rect, label: "doubles"), ScreenStroke(.underline, CGRect(x: 110, y: 130, width: 150, height: 40))], ticks: [], unfold: nil),
            Shot(name: "chart-dark-fr", size: wide, window: CGRect(x: 80, y: 180, width: 740, height: 660), dark: true, fr: true, title: "Explique ce graphique", marks: explainFR, items: [("Growth report", CGRect(x: 110, y: 130, width: 300, height: 40))], bars: months, plot: plot, blocks: whatFR, strokes: [], ticks: [], unfold: nil),
            Shot(name: "narrow-light-en", size: small, window: big, dark: false, fr: false, title: "Show me how to share", marks: share, items: howItems, bars: [], plot: .zero, blocks: how, strokes: [], ticks: [], unfold: nil),
            Shot(name: "narrow-dark-fr", size: small, window: big, dark: true, fr: true, title: "Explique", marks: shareFR, items: howItems, bars: [], plot: .zero, blocks: howFR + [flow], strokes: [], ticks: [1, 2], unfold: nil),
            Shot(name: "scene-light-en", size: wide, window: win, dark: false, fr: false, title: "Explain this screen", marks: [share[1]].map { ScreenMark(number: 1, label: "The drawing", rect: $0.rect) }, items: howItems, bars: [], plot: .zero, blocks: [how[0], scene], strokes: [], ticks: [], unfold: nil),
            Shot(name: "pen-light-en", size: wide, window: win, dark: false, fr: false, title: "", marks: [], items: howItems, bars: [], plot: .zero, blocks: [], strokes: [ScreenStroke(.ring, CGRect(x: 550, y: 96, width: 166, height: 26), label: "Start here"), ScreenStroke(.arrow, share[1].rect, to: share[2].rect, label: "then"), ScreenStroke(.underline, CGRect(x: 110, y: 160, width: 140, height: 40)), ScreenStroke(.aside, CGRect(x: 110, y: 160, width: 140, height: 40), label: "Your title")], ticks: [], unfold: nil),
            Shot(name: "unfold-1", size: wide, window: win, dark: false, fr: false, title: "Show me how to share", marks: share, items: howItems, bars: [], plot: .zero, blocks: how, strokes: [], ticks: [], unfold: 0.05),
            Shot(name: "unfold-2", size: wide, window: win, dark: false, fr: false, title: "Show me how to share", marks: share, items: howItems, bars: [], plot: .zero, blocks: how, strokes: [], ticks: [], unfold: 0.13),
        ]
        let only = ProcessInfo.processInfo.environment["GLIDE_BESIDE_ONLY"]?.split(separator: ",").map(String.init)
        for s in shots where only.map({ $0.contains { s.name.hasPrefix($0) } }) ?? true {
            let high = s.size.height, screen = CGRect(origin: .zero, size: s.size), pal = s.dark ? Palette.dark : Palette.light; var layers = [app(s.window, high: high, dark: s.dark, s.items, bars: s.bars, plot: s.plot)]
            var plan = MarkPlan(s.marks, mainHeight: high, screens: [screen], numbered: true)
            if !s.title.isEmpty {
                let place = try XCTUnwrap(SheetPlace.find(window: s.window, screen: CGRect(x: 0, y: 0, width: s.size.width, height: high - 24), marked: plan.items.map(\.loop.box))), p = await lesson(s.marks, fr: s.fr, title: s.title)
                if s.blocks.isEmpty { await p.quick("Press Share, choose who can read, then copy the link.") }
                for b in s.blocks { let ok = await p.add(b); XCTAssertTrue(ok, b) }; if !s.blocks.isEmpty { await p.finish(note: nil) }
                for t in s.ticks { await p.beside.tick(t) }
                let t0 = CACurrentMediaTime(), (l, f) = try await paper(p, place, top: s.window.maxY, dark: s.dark, fr: s.fr, unfold: s.unfold.map { _ in 1000 })
                plan = MarkPlan(s.marks, mainHeight: high, screens: [screen], avoid: [f], numbered: true); _ = t0
                let now = plan.items.first { $0.number == "\(p.beside.now)" }, y = await number(p, "return glide.row(\(p.beside.now))") ?? 0
                layers += [MarkInk.layer(plan, pal, scale: 2, start: nil), l]
                if let now { layers.append(SheetLine.layer(SheetLine(now, others: plan.items.filter { $0.number != now.number }, sheet: f, y: f.maxY - SheetPaper.strip - CGFloat(y)), pal, scale: 2, start: nil)) }
            }
            if !s.strokes.isEmpty { layers.append(SketchInk.layer(SketchPlan(s.strokes, mainHeight: high, screens: [screen], avoid: plan.items.flatMap { [$0.tag, $0.loop.box] }, lines: plan.links), pal, scale: 2, start: nil)) }
            try render(s.name, s.size, dark: s.dark, at: s.unfold.map { 1000 + $0 } ?? CACurrentMediaTime(), layers)
        }
    }
}
