import AppKit
import ImageIO
@_spi(GlideSafety) import GlideKit
import XCTest
@testable import GlideActions

private final class AXDouble: Surveying, @unchecked Sendable {
    let app = AppRef(name: "Browser", bundleID: "com.example.browser", pid: 4242)
    var survey = Survey(window: CGRect(x: 100, y: 80, width: 900, height: 600), useful: 9), elements: [ScreenElement] = [], address = "", next = 500, looks = 0, onLook: (Int) -> Void = { _ in }
    func frontApp() async -> AppRef? { app }
    func app(named: String) async -> AppRef? { app }
    func look(at app: AppRef) async throws -> Snapshot { try await surveyed(at: app).0 }
    func surveyed(at app: AppRef) async throws -> (Snapshot, Survey?) { looks += 1; onLook(looks); var s = Snapshot(app: app, window: "Page", elements: elements, text: "page"); s.address = address; return (s, survey) }
    func freshID() -> Int { defer { next += 1 }; return next }
}
private final class CameraDouble: Camera, @unchecked Sendable {
    var isAllowed = true, shots = 0, picture: WindowPicture?
    func take(pid: pid_t, frame: CGRect) async -> WindowPicture? { shots += 1; return picture.flatMap { WindowCamera.isSame($0.frame, frame) ? $0 : nil } }
    func window(pid: pid_t, frame: CGRect) -> CGWindowID? { 7 }
}
private final class Probe: @unchecked Sendable { var found = Under.Found() }
private final class Pokes: @unchecked Sendable { var all: [(Pointing.Kind, [CGPoint])] = [], answers: [ActionResult] = [], clicks: [CGPoint] = [], after: () -> Void = {}, still = true, given = 0, now: CGRect?, inFront = true, opened = 0, opens = false }

final class SightTests: XCTestCase {
    private let ax = AXDouble(), camera = CameraDouble(), probe = Probe(), pokes = Pokes(), stop = StopSignal()
    private var may = true, top: CGWindowID = 7, plain: ActionResult?
    private lazy var eyes = PictureEyes(ax: ax, camera: camera, mayPicture: { [unowned self] _ in may }, under: { [probe] _, _ in probe.found })
    private lazy var hands = PictureHands(Plain(now: { [pokes] in pokes.now }) { [unowned self] in plain }, eyes: eyes, stop: stop, click: { [pokes] p, n, _ in pokes.clicks.append(p); return ActionResult(ok: true, summary: "Clicked \(n)", canUndo: false) }, front: { [unowned self] _, _ in top },
        poke: { [pokes] t, p, _ in pokes.all.append((t.kind, p)); pokes.after(); return pokes.answers.isEmpty ? ActionResult(ok: true, summary: "did it", canUndo: false) : pokes.answers.removeFirst() }, still: { [pokes] _ in pokes.still },
        isFront: { [pokes] _ in pokes.inFront }, address: { [pokes] _ in guard pokes.opens else { return nil }; pokes.opened += 1; return ActionResult(ok: true, summary: "Opened", canUndo: false) })

    /// A blue disc, a red box and a word. Their places are in points of the window.
    private func drawing(disc: CGPoint = CGPoint(x: 300, y: 200), box: NSColor = .red, word: String = "Thursday") -> Drawing {
        var d = Drawing(); d.text(word, 600, 400, 20)
        d.extra = { c in
            c.setFillColor(NSColor.blue.cgColor); c.fillEllipse(in: CGRect(x: disc.x - 15, y: 600 - disc.y - 15, width: 30, height: 30))
            c.setFillColor(box.cgColor); c.fill(CGRect(x: 100, y: 600 - 420, width: 40, height: 40))
        }
        return d
    }
    override func setUp() { camera.picture = drawing().picture(2) }
    private func aim(_ kind: Pointing.Kind, _ p: [Aim], _ what: String = "blue circle") async throws -> (Pointing, Snapshot) {
        let g = try await eyes.see(ax.app), s = try await eyes.look(at: ax.app)
        return (try await eyes.aim(kind, p, what: what, sight: g.id, in: s), s)
    }
    /// The middle of the disc in the 900 x 600 picture that is sent.
    private let disc = Aim.pixel(CGPoint(x: 300, y: 200))

    // MARK: The picture
    /// A window that is away for a moment gives no picture once. One more try, and no third.
    func testAPictureIsAskedForOnceMore() async throws {
        let p = camera.picture; camera.picture = nil
        await XCTAssertThrowsAsync({ _ = try await self.eyes.see(self.ax.app) }, { "\($0)".contains("No picture can be taken") }); XCTAssertEqual(camera.shots, 2)
        let back = Task { [camera] in try? await Task.sleep(nanoseconds: 150_000_000); camera.picture = p }
        let g = try await eyes.see(ax.app); XCTAssertGreaterThan(g.width, 0); await back.value
    }
    func testOneSmallPictureOfTheWindow() async throws {
        let g = try await eyes.see(ax.app); XCTAssertEqual([g.width, g.height], [1100, 733]); XCTAssertEqual(Array(g.jpeg.prefix(2)), [0xFF, 0xD8]); XCTAssertLessThan(g.jpeg.count, 200_000)
        let src = try XCTUnwrap(CGImageSourceCreateWithData(g.jpeg as CFData, nil)), i = try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil)); XCTAssertEqual([i.width, i.height], [1100, 733])
        camera.picture = drawing().picture(1); let h = try await eyes.see(ax.app); XCTAssertEqual([h.width, h.height], [900, 600], "never made larger")
    }
    func testNeverWhereItIsNotAllowed() async throws {
        func refused(_ why: String, line: UInt = #line) async { do { _ = try await eyes.see(ax.app); XCTFail(why, line: line) } catch {} }
        may = false; await refused("blocked or private"); may = true
        ax.survey.holdsSecret = true; await refused("password field"); ax.survey.holdsSecret = false
        camera.isAllowed = false; await refused("no permission"); camera.isAllowed = true
        XCTAssertEqual(camera.shots, 0)
        var d = drawing(); d.text("Enter your password", 60, 40, 18); camera.picture = d.picture(2); await refused("a drawn password field"); camera.picture = drawing().picture(2)
        let n = ax.looks; ax.onLook = { [ax] k in if k == n + 2 { ax.survey.holdsSecret = true } }; await refused("it came between the look and the picture"); ax.survey.holdsSecret = false
        let m = ax.looks; ax.onLook = { [ax] k in if k == m + 2 { ax.address = "https://bank.example" } }; await refused("another page came")
    }

    /// Of a browser only the page. When it cannot be cut out, the tabs and bookmarks would be in the picture.
    func testABrowserWindowIsNeverSentWhole() async throws {
        ax.address = "shapes.example"; await XCTAssertThrowsAsync({ _ = try await self.eyes.see(self.ax.app) }, { _ in true })
        ax.survey.area = CGRect(x: 100, y: 80, width: 900, height: 30); await XCTAssertThrowsAsync({ _ = try await self.eyes.see(self.ax.app) }, { _ in true })
        ax.survey.area = CGRect(x: 100, y: 180, width: 900, height: 500); let g = try await eyes.see(ax.app); XCTAssertEqual([g.width, g.height], [1100, 611])
    }

    /// What lights up under the pointer and goes dark again when it leaves is not what the click did.
    func testAGlowUnderThePointerIsNoAnswer() async throws {
        let (t, s) = try await aim(.tap, [disc]), calm = camera.picture
        pokes.after = { [camera, self] in camera.picture = drawing(box: .green).picture(2); Task { try? await Task.sleep(nanoseconds: 90_000_000); camera.picture = calm } }
        let r = try await hands.perform(allow(.point(t), s)); XCTAssertEqual(r.summary, "did it, no change seen yet")
        let (u, v) = try await aim(.tap, [disc]); pokes.after = { [camera, self] in camera.picture = drawing(box: .green).picture(2) }
        let q = try await hands.perform(allow(.point(u), v)); XCTAssertEqual(q.summary, "did it")
    }
    /// A worked out place with a choice keeps off the buttons of the page.
    func testAFigureKeepsOffTheControls() async throws {
        func corner() async throws -> CGPoint { let g = try await eyes.see(ax.app), k = CGFloat(g.width) / 900, s = try await eyes.look(at: ax.app), f = try XCTUnwrap(Figure(.right, [CGPoint(x: 300 * k, y: 200 * k), CGPoint(x: 120 * k, y: 400 * k)])); return try await eyes.aim(.tap, [.made(f)], what: "third point", sight: g.id, in: s).path[0].at }
        let free = try await corner(), b = CGRect(x: free.x - 40, y: free.y - 12, width: 80, height: 24); ax.elements = [ScreenElement(id: 4, role: "button", label: "Submit", isWeb: true, frame: b)]
        let now = try await corner(); XCTAssertFalse(b.contains(now), "\(now) lies on \(b)"); ax.elements = [ScreenElement(id: 4, role: "text", label: "words", isWeb: true, frame: b)]; let same = try await corner(); XCTAssertEqual(same, free)
    }

    // MARK: From pixels to the screen
    func testPlacesForEveryScaleScreenAndPageArea() async throws {
        for scale in [1, 2] as [CGFloat] { for origin in [CGPoint(x: 100, y: 80), CGPoint(x: -1700, y: -420), .zero] { for area in [nil, CGRect(x: 0, y: 100, width: 900, height: 500), CGRect(x: 200, y: 100, width: 300, height: 400)] as [CGRect?] {
            ax.survey.window.origin = origin; ax.survey.area = area?.offsetBy(dx: origin.x, dy: origin.y); camera.picture = drawing().picture(scale, at: origin)
            let g = try await eyes.see(ax.app), s = try await eyes.look(at: ax.app), a = area ?? CGRect(x: 0, y: 0, width: 900, height: 600)
            let q = CGPoint(x: (300 - a.minX) / a.width * CGFloat(g.width), y: (200 - a.minY) / a.height * CGFloat(g.height))
            let t = try await eyes.aim(.tap, [.pixel(q)], what: "disc", sight: g.id, in: s)
            XCTAssertEqual(t.path[0].at.x, origin.x + 300, accuracy: 0.6); XCTAssertEqual(t.path[0].at.y, origin.y + 200, accuracy: 0.6)
        } } }
    }
    func testOnlyPlacesInTheLatestPicture() async throws {
        let old = try await eyes.see(ax.app), g = try await eyes.see(ax.app), s = try await eyes.look(at: ax.app)
        for (p, id) in [(CGPoint(x: 300, y: 200), old.id), (CGPoint(x: 1200, y: 200), g.id), (CGPoint(x: 10, y: 900), g.id)] {
            await XCTAssertThrowsAsync({ _ = try await self.eyes.aim(.tap, [.pixel(p)], what: "", sight: id, in: s) }, { _ in true })
        }
        await XCTAssertThrowsAsync({ _ = try await self.eyes.aim(.drag, [self.disc], what: "", sight: g.id, in: s) }, { _ in true })
        eyes.forget(); await XCTAssertThrowsAsync({ _ = try await self.eyes.aim(.tap, [self.disc], what: "", sight: g.id, in: s) }, { _ in true })
    }
    func testWhatLiesThereIsRead() async throws {
        camera.picture = drawing().picture(1); probe.found = .init(words: ["trash"])
        ax.elements = [ScreenElement(id: 4, role: "button", label: "Reply", isWeb: true, frame: CGRect(x: 100 + 330, y: 80 + 190, width: 50, height: 20)), ScreenElement(id: 5, role: "group", label: "Everything", isWeb: true, frame: ax.survey.window)]
        let (t, _) = try await aim(.tap, [disc]); XCTAssertEqual(t.path[0].words, ["trash"]); XCTAssertEqual(t.path[0].near, ["Reply"])
        let (u, _) = try await aim(.tap, [.pixel(CGPoint(x: 640, y: 412))]); XCTAssert(u.path[0].words.contains("Thursday"))
        probe.found = .init(isSecure: true); let (v, _) = try await aim(.tap, [disc]); XCTAssert(v.path[0].secret)
    }

    func testADragKnowsWhatItPassesOver() async throws {
        camera.picture = drawing().picture(1)
        ax.elements = [ScreenElement(id: 4, role: "text", label: "Slide to pay", isWeb: true, frame: CGRect(x: 100 + 420, y: 80 + 190, width: 90, height: 20)), ScreenElement(id: 5, role: "text", label: "Elsewhere", isWeb: true, frame: CGRect(x: 100 + 420, y: 80 + 300, width: 90, height: 20))]
        let (t, _) = try await aim(.drag, [disc, .pixel(CGPoint(x: 700, y: 200))]); XCTAssertEqual(t.path[0].near, []); XCTAssertEqual(t.path[1].near, ["Slide to pay"])
    }

    // MARK: Figures and places that are remembered
    func testAFigureLandsOnAWholePointOfTheScreen() async throws {
        camera.picture = drawing().picture(2); let k = 1100.0 / 900
        let (t, _) = try await aim(.tap, [.made(Figure(.mid, [CGPoint(x: 303 * k, y: 196 * k), CGPoint(x: 118 * k, y: 402 * k)])!)], "the middle"); XCTAssertEqual(t.path[0].at.x, 100 + 210, accuracy: 0.01); XCTAssertEqual(t.path[0].at.y, 80 + 300, accuracy: 0.01)
        await XCTAssertThrowsAsync({ _ = try await self.aim(.tap, [.made(Figure(.mid, [CGPoint(x: 300 * k, y: 200 * k), CGPoint(x: 800, y: 60)])!)]) }, { _ in true })
        let g = try await eyes.see(ax.app); XCTAssertEqual(g.ink?(CGPoint(x: 120 * k, y: 400 * k)).map { $0.hasPrefix("F") }, true)
    }
    func testARememberedPlaceMayBeEmptiedAndNothingElse() async throws {
        ax.elements = [ScreenElement(id: 4, role: "button", label: "3", isWeb: true, frame: CGRect(x: 100 + 280, y: 80 + 180, width: 40, height: 40))]
        camera.picture = drawing().picture(1); let (p, s) = try await aim(.tap, [disc]), t = Pointing(id: p.id, .tap, p.path, what: "3", remembered: true)
        ax.elements = []; camera.picture = drawing(disc: CGPoint(x: 700, y: 100)).picture(1)
        await XCTAssertThrowsAsync({ _ = try await self.go(p, s) }, { _ in true }); XCTAssertTrue(pokes.all.isEmpty, "an ordinary aim still wants the same thing there")
        let r = try await go(t, s); XCTAssertTrue(r.ok); XCTAssertEqual(pokes.all.count, 1); XCTAssertEqual(pokes.all[0].1[0].x, 400, accuracy: 0.6)
        func refused(_ why: String, line: UInt = #line) async { await XCTAssertThrowsAsync({ _ = try await self.go(t, s) }, { _ in true }); XCTAssertEqual(pokes.all.count, 1, why, line: line) }
        ax.elements = [ScreenElement(id: 9, role: "button", label: "Buy now", isWeb: true, frame: CGRect(x: 100 + 280, y: 80 + 180, width: 40, height: 40))]; await refused("a new button there"); ax.elements = []
        ax.elements = [ScreenElement(id: 9, role: "AXSheet", label: "Sure?", frame: CGRect(x: 600, y: 500, width: 90, height: 40))]; await refused("a dialog"); ax.elements = []
        probe.found = .init(isSecure: true); await refused("a password field"); probe.found = .init()
        ax.survey.window.size.width = 700; await refused("another size")
    }

    // MARK: The mouse
    private func go(_ t: Pointing, _ s: Snapshot) async throws -> ActionResult { try await hands.perform(allow(.point(t), s)) }
    func testTapsTheSamePlaceAndSaysWhetherAnythingMoved() async throws {
        camera.picture = drawing().picture(1); let (t, s) = try await aim(.tap, [disc])
        let r = try await go(t, s); XCTAssert(r.ok); XCTAssertEqual(r.summary, "did it, no change seen yet"); XCTAssertEqual(pokes.all[0].1[0].x, 400, accuracy: 0.6); XCTAssertEqual(pokes.all[0].1[0].y, 280, accuracy: 0.6)
        pokes.after = { [camera, self] in camera.picture = drawing(box: .green).picture(1) }
        let q = try await go(t, s); XCTAssertEqual(q.summary, "did it")
    }
    func testFollowsAWindowThatMoved() async throws {
        camera.picture = drawing().picture(1); let (t, s) = try await aim(.drag, [disc, .pixel(CGPoint(x: 500, y: 300)), .pixel(CGPoint(x: 700, y: 500))])
        ax.survey.window.origin = CGPoint(x: 20, y: 40); camera.picture = drawing().picture(1, at: CGPoint(x: 20, y: 40))
        _ = try await go(t, s); XCTAssertEqual(pokes.all[0].0, .drag); XCTAssertEqual(pokes.all[0].1.map { [$0.x.rounded(), $0.y.rounded()] }, [[320, 240], [520, 340], [720, 540]])
    }
    func testNeverActsOnSomethingElse() async throws {
        camera.picture = drawing().picture(1); let (t, s) = try await aim(.tap, [disc]), (w, _) = try await aim(.tap, [.pixel(CGPoint(x: 640, y: 412))], "Thursday")
        func none(_ t: Pointing, _ why: String, line: UInt = #line) async { do { let r = try await go(t, s); XCTAssertFalse(r.ok, why, line: line) } catch {}; XCTAssert(pokes.all.isEmpty, why, line: line) }
        camera.picture = drawing(disc: CGPoint(x: 340, y: 230)).picture(1); await none(t, "the disc moved")
        camera.picture = drawing(word: "Saturday").picture(1); await none(w, "another word")
        camera.picture = drawing().picture(1); probe.found = .init(words: ["Delete"]); await none(t, "the page says something new about it"); probe.found = .init(isSecure: true); await none(t, "a password field"); probe.found = .init()
        camera.picture = drawing().picture(1, window: 9); await none(t, "another window"); camera.picture = drawing().picture(1)
        top = 8; await none(t, "covered"); top = 7
        may = false; await none(t, "private now"); may = true
        ax.survey.holdsSecret = true; await none(t, "a password is asked for"); ax.survey.holdsSecret = false
        ax.address = "https://other.example"; await none(t, "another page"); ax.address = ""
        await none(Pointing(id: 9999, .tap, t.path, what: "made up"), "never aimed")
        pokes.still = false; await none(t, "the user's hand is on the mouse"); pokes.still = true
        stop.stop(); await none(t, "stopped")
    }
    func testAHoverFollowsNothingAndStillRespectsTheRest() async throws {
        camera.picture = drawing().picture(1); let (t, s) = try await aim(.hover, [disc]); camera.picture = drawing(disc: CGPoint(x: 340, y: 230)).picture(1)
        let r = try await go(t, s); XCTAssert(r.ok); probe.found = .init(isSecure: true); do { _ = try await go(t, s); XCTFail() } catch {}; probe.found = .init(); top = 8; let c = try await go(t, s); XCTAssertFalse(c.ok); XCTAssertEqual(pokes.all.count, 1)
    }
    /// A pencil that became a bin: few dots, no words, and still another thing.
    func testAThinIconThatBecameAnotherIsNoticed() async throws {
        func icon(_ lines: [[CGPoint]], shade: CGFloat = 0.25) -> WindowPicture {
            var d = Drawing(); d.extra = { c in c.setStrokeColor(CGColor(gray: shade, alpha: 1)); c.setLineWidth(1.5); for l in lines { c.addLines(between: l.map { CGPoint(x: 292 + $0.x, y: 392 + $0.y) }) }; c.strokePath() }; return d.picture(2)
        }
        let pencil = [[CGPoint(x: 1, y: 1), CGPoint(x: 3, y: 6), CGPoint(x: 12, y: 15), CGPoint(x: 15, y: 12), CGPoint(x: 6, y: 3), CGPoint(x: 1, y: 1)]]
        let bin = [[CGPoint(x: 1, y: 13), CGPoint(x: 15, y: 13)], [CGPoint(x: 3, y: 13), CGPoint(x: 4, y: 1), CGPoint(x: 12, y: 1), CGPoint(x: 13, y: 13)], [CGPoint(x: 6, y: 13), CGPoint(x: 6, y: 16), CGPoint(x: 10, y: 16), CGPoint(x: 10, y: 13)], [CGPoint(x: 6, y: 4), CGPoint(x: 6, y: 10)], [CGPoint(x: 10, y: 4), CGPoint(x: 10, y: 10)]]
        camera.picture = icon(pencil); let g = try await eyes.see(ax.app), s = try await eyes.look(at: ax.app), t = try await eyes.aim(.tap, [.pixel(CGPoint(x: 300 / 900 * CGFloat(g.width), y: 200 / 600 * CGFloat(g.height)))], what: "pencil", sight: g.id, in: s)
        camera.picture = icon(pencil, shade: 0.3); let r = try await go(t, s); XCTAssert(r.ok, "only a shade lighter")
        camera.picture = icon(bin); await XCTAssertThrowsAsync({ _ = try await self.go(t, s) }, notFound); XCTAssertEqual(pokes.all.count, 1)
    }
    func testAChangeElsewhereIsNoReasonToStop() async throws {
        camera.picture = drawing().picture(1); let (t, s) = try await aim(.tap, [disc]); camera.picture = drawing(box: .green, word: "Friday").picture(1)
        let r = try await go(t, s); XCTAssert(r.ok)
    }
    func testTriesAgainWhenTheUserMovedTheMouse() async throws {
        camera.picture = drawing().picture(1); let (t, s) = try await aim(.tap, [disc]), moved = ActionResult(ok: false, summary: AXHands.userMoved, canUndo: false)
        pokes.answers = [moved]; let r = try await go(t, s); XCTAssert(r.ok); XCTAssertEqual(pokes.all.count, 2)
        pokes.answers = [moved, moved, moved]; let q = try await go(t, s); XCTAssertFalse(q.ok); XCTAssertEqual(pokes.all.count, 5)
    }
    func testNamedControlsNeedNoPicture() async throws {
        camera.isAllowed = false
        func at(_ y: CGFloat) -> [ScreenElement] { [ScreenElement(id: 4, role: "row", label: "First", isWeb: true, frame: CGRect(x: 200, y: 200, width: 100, height: 20)), ScreenElement(id: 7, role: "row", label: "Last", isWeb: true, frame: CGRect(x: 200, y: y, width: 100, height: 20))] }
        ax.elements = at(300); let s = try await eyes.look(at: ax.app), t = try await eyes.aim(.drag, [.element(4), .element(7)], what: "First", sight: nil, in: s)
        XCTAssertEqual(t.path.map(\.words), [["First"], ["Last"]]); ax.elements = at(400)
        _ = try await go(t, s); XCTAssertEqual(pokes.all[0].1, [CGPoint(x: 250, y: 210), CGPoint(x: 250, y: 415)], "where they are now, and past the middle of the last"); XCTAssertEqual(camera.shots, 0)
        ax.elements.removeLast(); await XCTAssertThrowsAsync({ _ = try await self.go(t, s) }, notFound)
    }
    func testWebTextThatCannotBePressedIsClicked() async throws {
        ax.elements = [ScreenElement(id: 4, role: "text", label: "", value: "tab", isWeb: true, frame: CGRect(x: 200, y: 200, width: 100, height: 20)), ScreenElement(id: 5, role: "button", label: "Native", frame: CGRect(x: 200, y: 200, width: 100, height: 20))]
        let s = try await eyes.look(at: ax.app); plain = ActionResult(ok: false, summary: "“tab” cannot be pressed", canUndo: false)
        let r = try await hands.perform(allow(.press(element: 4), s)); XCTAssert(r.ok); XCTAssertEqual(pokes.clicks, [CGPoint(x: 250, y: 210)])
        // A bin in the middle of a row is not the row that was judged.
        probe.found = .init(words: ["Delete"]); let b = try await hands.perform(allow(.press(element: 4), s)); XCTAssertFalse(b.ok); probe.found = .init(isSecure: true); let q = try await hands.perform(allow(.press(element: 4), s)); XCTAssertFalse(q.ok); probe.found = .init(words: ["Tab"])
        let n = try await hands.perform(allow(.press(element: 5), s)); XCTAssertFalse(n.ok); top = 8; let c = try await hands.perform(allow(.press(element: 4), s)); XCTAssertFalse(c.ok); top = 7
        plain = ActionResult(ok: false, summary: "“tab” is disabled", canUndo: false); let d = try await hands.perform(allow(.press(element: 4), s)); XCTAssertFalse(d.ok); XCTAssertEqual(pokes.clicks.count, 1)
    }
    /// The page scrolled when the field took the cursor. A button lies where the field was.
    func testAFieldIsClickedWhereItIsNow() async throws {
        ax.elements = [ScreenElement(id: 4, role: "field", label: "Date", isWeb: true, frame: CGRect(x: 200, y: 600, width: 100, height: 20))]
        let s = try await eyes.look(at: ax.app); func go() async throws { let r = try await hands.perform(allow(.press(element: 4), s)); XCTAssert(r.ok); XCTAssertEqual(r.summary, "ordinary") }
        pokes.now = CGRect(x: 200, y: 300, width: 100, height: 20); try await go(); XCTAssertEqual(pokes.clicks, [CGPoint(x: 250, y: 310)])
        // No click when something else lies there, the user is in another app, or the mouse is in use.
        probe.found = .init(words: ["Accept"]); try await go(); probe.found = .init(); pokes.inFront = false; try await go(); pokes.inFront = true; pokes.still = false; try await go(); pokes.still = true; top = 8; try await go(); XCTAssertEqual(pokes.clicks.count, 1)
    }
    /// A selected text opened a bar and moved the page. The next press goes to the new place, or nowhere.
    func testAPressAfterAHoverFindsThePlaceAgain() async throws {
        camera.picture = drawing().picture(1); ax.elements = [ScreenElement(id: 4, role: "button", label: "Bold", isWeb: true, frame: CGRect(x: 200, y: 200, width: 100, height: 20))]
        let (t, s) = try await aim(.hover, [disc]); func hover() async throws { _ = try await go(t, s) }
        pokes.now = CGRect(x: 200, y: 300, width: 100, height: 20); try await hover(); _ = try await hands.perform(allow(.press(element: 4), s)); XCTAssertEqual(pokes.clicks, [CGPoint(x: 250, y: 310)])
        try await hover(); probe.found = .init(words: ["Delete"]); await XCTAssertThrowsAsync({ _ = try await self.hands.perform(allow(.press(element: 4), s)) }, notFound); probe.found = .init(); XCTAssertEqual(pokes.clicks.count, 1)
        try await hover(); await hands.giveBack(); let r = try await hands.perform(allow(.press(element: 4), s)); XCTAssertEqual(r.summary, "ordinary", "the pointer was given back, so nothing is open any more"); XCTAssertEqual(pokes.clicks.count, 1)
    }
    /// A link that takes no key is clicked. Its address is opened only when it cannot be clicked either.
    func testALinkIsClickedBeforeItsAddressIsOpened() async throws {
        ax.elements = [ScreenElement(id: 4, role: "link", label: "Show more", isWeb: true, frame: CGRect(x: 200, y: 200, width: 100, height: 20))]; pokes.opens = true
        let s = try await eyes.look(at: ax.app); plain = ActionResult(ok: false, summary: "Show more cannot be pressed", canUndo: false)
        let r = try await hands.perform(allow(.press(element: 4), s)); XCTAssert(r.ok); XCTAssertEqual(pokes.clicks.count, 1); XCTAssertEqual(pokes.opened, 0)
        top = 8; let o = try await hands.perform(allow(.press(element: 4), s)); XCTAssert(o.ok); XCTAssertEqual(pokes.opened, 1); pokes.opens = false; let n = try await hands.perform(allow(.press(element: 4), s)); XCTAssertFalse(n.ok); top = 7
        XCTAssertTrue(AXHands.isSamePage("https://a.example/list?x=1#", "https://a.example/list?x=1")); XCTAssertTrue(AXHands.isSamePage("https://a.example/#top", "https://a.example/#end")); XCTAssertFalse(AXHands.isSamePage("https://a.example/two", "https://a.example/one"))
    }
    /// A row of a page opens on a click, but never through a button that lies in its middle, whose words are part of the row's label.
    func testARowIsNotClickedThroughItsButton() async throws {
        ax.elements = [ScreenElement(id: 4, role: "row", label: "Invoice Dupont | Delete", isWeb: true, frame: CGRect(x: 200, y: 200, width: 100, height: 20))]
        let s = try await eyes.look(at: ax.app); plain = ActionResult(ok: false, summary: "Invoice Dupont | Delete cannot be pressed", canUndo: false)
        probe.found = .init(words: ["Delete"], isControl: true); let b = try await hands.perform(allow(.press(element: 4), s)); XCTAssertFalse(b.ok); XCTAssertEqual(pokes.clicks.count, 0)
        probe.found = .init(words: ["Invoice Dupont"]); let r = try await hands.perform(allow(.press(element: 4), s)); XCTAssert(r.ok); XCTAssertEqual(pokes.clicks.count, 1)
    }
    /// Right Option is the talk key, and an Option click downloads a link.
    func testOurMouseHoldsNoKeys() throws {
        let s = CGEventSource(stateID: .hidSystemState)
        for k in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp] { let e = try XCTUnwrap(AXHands.mouse(k, .zero, s, clicks: 2)); XCTAssertTrue(e.flags.isEmpty); XCTAssertEqual(e.getIntegerValueField(.mouseEventClickState), 2) }
    }
    func testTheUsersHandIsToldFromOurOwnMoves() {
        let way = AXHands.way([.zero, CGPoint(x: 300, y: 0)])
        func lost(_ seen: (Int, CGPoint) -> CGPoint) -> Int? { var g = AXHands.Grip(.zero); for (i, p) in way.enumerated() { let old = i > 0 ? way[i - 1] : .zero; if g.isLost(seen(i, old)) { return i }; g.went(p) }; return nil }
        XCTAssertNil(lost { $1 }); XCTAssertNil(lost { CGPoint(x: $1.x.rounded(), y: 1) }, "rounded"); XCTAssertNil(lost { i, _ in i > 4 ? way[i - 5] : .zero }, "the pointer lags")
        XCTAssertEqual(lost { i, p in i == 3 ? CGPoint(x: p.x, y: 40) : p }, 3, "a jerk"); XCTAssertLessThan(lost { CGPoint(x: $1.x, y: 4) } ?? 99, 8, "a slow hand, put back each time")
    }
    /// Quick, but not a jump, and through every named place.
    func testTheWayOfADrag() {
        let straight = AXHands.way([CGPoint(x: 0, y: 0), CGPoint(x: 400, y: 0)]); XCTAssertEqual(straight.last, CGPoint(x: 400, y: 0)); XCTAssert((18...38).contains(straight.count)); XCTAssertLessThan(straight[0].x, 10)
        XCTAssertEqual(straight.map(\.x), straight.map(\.x).sorted()); XCTAssert((18...20).contains(AXHands.way([.zero, CGPoint(x: 5, y: 0)]).count))
        let corner = AXHands.way([.zero, CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100), CGPoint(x: 0, y: 100)]); XCTAssert(corner.contains(CGPoint(x: 100, y: 0)) && corner.contains(CGPoint(x: 100, y: 100))); XCTAssertEqual(corner.last, CGPoint(x: 0, y: 100))
        XCTAssertEqual(AXHands.way([.zero, .zero]), [.zero])
    }
    func testUnnamedPartsAreCounted() async throws { ax.survey.unnamed = 12; let s = try await eyes.look(at: ax.app); XCTAssertEqual(s.unnamed, 12); XCTAssertFalse(s.isDrawing) }
}
private final class Plain: Hands, Sendable {
    let answer: @Sendable () -> ActionResult?, now: @Sendable () -> CGRect?; init(now: @escaping @Sendable () -> CGRect? = { nil }, _ a: @escaping @Sendable () -> ActionResult?) { answer = a; self.now = now }
    func target(of action: Action, in s: Snapshot?) async -> CGRect? { if case .press(let id) = action { return now() ?? s?.elements.first { $0.id == id }?.frame }; return nil }
    func perform(_ action: AuthorizedAction) async throws -> ActionResult { answer() ?? ActionResult(ok: true, summary: "ordinary", canUndo: false) }
    func undoLast() async throws -> ActionResult { ActionResult(ok: true, summary: "", canUndo: false) }
}
