import AppKit
import GlideKit
import XCTest
@testable import GlideActions

private final class Tree: Surveying, WakingEyes, @unchecked Sendable {
    let app = AppRef(name: "Game", bundleID: "com.game", pid: 4242); var poor = true, secret = false, next = 1, asked = 0
    func frontApp() async -> AppRef? { app }
    func app(named: String) async -> AppRef? { app }
    func look(at app: AppRef) async throws -> Snapshot { try await surveyed(at: app).0 }
    func surveyed(at app: AppRef) async throws -> (Snapshot, Survey?) { (Snapshot(app: app, window: "Game", elements: [], text: "app Game, window \"Game\""), Survey(window: CGRect(x: 100, y: 80, width: 900, height: 600), useful: poor ? 0 : 5, holdsSecret: secret)) }
    func freshID() -> Int { defer { next += 1 }; return next }
    func change(in app: AppRef, within ms: Double, naming: String?) async { asked += 1; await AXEyes.nap(ms) }
}
private final class Warm: WarmCamera, @unchecked Sendable {
    var picture = Drawings.menu().picture(2), on = false, warmed = 0, changed = 0.0
    var isAllowed: Bool { true }
    func take(pid: pid_t, frame: CGRect) async -> WindowPicture? { WindowPicture(image: picture.image, frame: picture.frame, window: picture.window, live: on) }
    func window(pid: pid_t, frame: CGRect) -> CGWindowID? { picture.window }
    func warm(pid: pid_t, frame: CGRect) { on = true; warmed += 1 }
    func changedAt(_ pid: pid_t) -> Double? { on ? changed : nil }
    func cool() { on = false }
}

/// The camera stays on only while a task waits in a window that has to be read from a picture.
final class WarmTests: XCTestCase {
    private let ax = Tree(), cam = Warm(); private var may = true
    private lazy var eyes = PictureEyes(ax: ax, camera: cam, mayPicture: { [unowned self] _ in may }, screens: { [] })
    private func words(_ s: Snapshot) -> [String] { s.elements.map(\.label) }

    func testALookAloneNeverTurnsItOn() async throws { _ = try await eyes.look(at: ax.app); _ = try await eyes.look(at: ax.app); XCTAssertEqual(cam.warmed, 0) }
    func testAnOrdinaryWindowIsWatchedWithoutAPicture() async throws {
        ax.poor = false; _ = try await eyes.look(at: ax.app); await eyes.change(in: ax.app, within: 5, naming: nil)
        XCTAssertEqual(cam.warmed, 0); XCTAssertEqual(ax.asked, 1)
    }
    func testNotWhereNoPictureIsAllowedAndNotBesideAPassword() async throws {
        may = false; _ = try await eyes.look(at: ax.app); await eyes.change(in: ax.app, within: 5, naming: nil); XCTAssertEqual(cam.warmed, 0)
        may = true; ax.secret = true; _ = try await eyes.look(at: ax.app); await eyes.change(in: ax.app, within: 5, naming: nil); XCTAssertEqual(cam.warmed, 0)
    }
    func testGoesOffWhenTheWindowMayNoLongerBeSeen() async throws {
        for turn in [{ self.may = false }, { self.may = true; self.ax.secret = true }, { self.ax.secret = false; self.ax.poor = false }] as [() -> Void] {
            may = true; ax.secret = false; ax.poor = true; _ = try await eyes.look(at: ax.app); await eyes.change(in: ax.app, within: 5, naming: nil); XCTAssertTrue(cam.on)
            turn(); _ = try await eyes.look(at: ax.app); XCTAssertFalse(cam.on)
        }
        may = true; ax.secret = false; ax.poor = true; _ = try await eyes.look(at: ax.app); await eyes.change(in: ax.app, within: 5, naming: nil)
        var d = Drawings.menu(); d.button("Password", CGRect(x: 40, y: 200, width: 160, height: 40)); cam.picture = d.picture(2)
        let s = try await eyes.look(at: ax.app); XCTAssertFalse(cam.on, "a drawn password field"); XCTAssertEqual(words(s), [])
    }
    func testGoesOffWithTheTask() async throws { _ = try await eyes.look(at: ax.app); await eyes.change(in: ax.app, within: 5, naming: nil); XCTAssertTrue(cam.on); eyes.forget(); XCTAssertFalse(cam.on); await eyes.change(in: ax.app, within: 5, naming: nil); XCTAssertFalse(cam.on, "only a new look may turn it on") }
    func testAChangeEndsTheWaitAndAStillWindowDoesNot() async throws {
        _ = try await eyes.look(at: ax.app); await AXEyes.nap(700)
        var t = reflexNow(); await eyes.change(in: ax.app, within: 5000, naming: nil); XCTAssertGreaterThan(reflexNow() - t, PictureEyes.glimpse - 5, "still"); XCTAssertLessThan(reflexNow() - t, 1500, "the rules are asked again soon")
        _ = try await eyes.look(at: ax.app); cam.changed = reflexNow() + 1; await AXEyes.nap(700)
        t = reflexNow(); await eyes.change(in: ax.app, within: 5000, naming: nil); XCTAssertLessThan(reflexNow() - t, 150)
    }
    func testOnlyTheNewPartIsReadAndTheRestStays() async throws {
        var after = Drawings.menu(); after.button("Join", CGRect(x: 40, y: 300, width: 160, height: 40))
        _ = try await eyes.look(at: ax.app); await eyes.change(in: ax.app, within: 5, naming: nil); cam.picture = Drawings.menu(dark: true).picture(2); _ = try await eyes.look(at: ax.app)
        cam.picture = Drawings.menu().picture(2); _ = try await eyes.look(at: ax.app); cam.picture = after.picture(2)
        let s = try await eyes.look(at: ax.app); XCTAssertTrue(words(s).contains("Join")); XCTAssertEqual(Set(words(s)), Set(Drawings.menu().items.map(\.text) + ["Join"]))
    }

    func testAPartReadGivesWhatAWholeReadGives() async throws {
        let all = CGRect(x: 0, y: 0, width: 1, height: 1); var same = 0, n = 0, parts: [Double] = [], wholes: [Double] = []
        for (name, d) in [("menu", Drawings.menu()), ("dark", Drawings.menu(dark: true)), ("french", Drawings.french()), ("board", Drawings.board())] {
            for (label, r) in [("Join", CGRect(x: 700, y: 300, width: 160, height: 40)), ("Terminé", CGRect(x: 700, y: 440, width: 150, height: 36))] {
                for scale in [2, 1] as [CGFloat] {
                    var e = d; e.button(label, r); let a = d.picture(scale), b = e.picture(scale), first = await PictureReader.read(a), old = try XCTUnwrap(first)
                    var t = reflexNow(); let part = await PartRead.texts(b, since: (a, old), area: all); parts.append(reflexNow() - t)
                    t = reflexNow(); let whole = await PictureReader.read(b); wholes.append(reflexNow() - t)
                    let x = try XCTUnwrap(part).all, y = try XCTUnwrap(whole); n += 1; if x.map(\.label) == y.map(\.label) { same += 1 } else { print("PART differs \(name) \(label) \(scale):", x.map(\.label), y.map(\.label)) }
                    XCTAssertTrue(x.contains { $0.label == label }, "\(name) \(label) \(scale)")
                }
            }
        }
        parts.sort(); wholes.sort(); print("PART \(same) of \(n) the same as a whole read; p50 part \(Int(parts[n / 2])) ms, whole \(Int(wholes[n / 2])) ms")
        XCTAssertGreaterThanOrEqual(same, n - 2)
    }
    func testWhatChanged() {
        let a = Drawings.menu(), p = a.picture(1); XCTAssertEqual(PartRead.changed(p, a.picture(1)), .zero)
        var b = a; b.button("Join", CGRect(x: 40, y: 300, width: 160, height: 40)); let c = PartRead.changed(p, b.picture(1))!
        XCTAssertEqual(c.minX * 900, 40, accuracy: 2); XCTAssertEqual(c.maxX * 900, 200, accuracy: 2); XCTAssertEqual(c.minY * 600, 300, accuracy: 2); XCTAssertEqual(c.maxY * 600, 340, accuracy: 2)
        XCTAssertNil(PartRead.changed(p, a.picture(2))); XCTAssertNil(PartRead.changed(p, a.picture(1, window: 8)), "another window")
        XCTAssertNil(PartRead.box(CGRect(x: 0, y: 0, width: 0.9, height: 0.9), [], in: p, area: CGRect(x: 0, y: 0, width: 1, height: 1)), "then all of it is read")
    }
    func testWhatFadesInIsReadInTheEnd() async throws {
        await WorkingFor.$origin.withValue(.typed) {
            var seen: [String] = []
            for k in 0...12 { var d = Drawings.menu(); d.extra = { c in c.setFillColor(gray: 0.97 - 0.03 * CGFloat(k), alpha: 1); c.fill(CGRect(x: 40, y: 200, width: 200, height: 60)); let (l, _) = Drawing.line("Join", 30, .init(white: 0.97, alpha: 1)); c.textPosition = CGPoint(x: 90, y: 220); CTLineDraw(l, c) }
                cam.picture = d.picture(2); seen = ((try? await eyes.look(at: ax.app)).map(words)) ?? [] }
            XCTAssertTrue(seen.contains("Join"), "\(seen)"); XCTAssertLessThan(eyes.read, 13)
        }
    }
    func testALivePictureAndASingleOneOfAStillWindowAreTheSame() {
        func veil(_ d: Drawing, _ gray: CGFloat, _ live: Bool) -> WindowPicture { var d = d; let old = d.extra; d.extra = { c in old?(c); c.setFillColor(gray: gray, alpha: 1); c.fill(CGRect(x: 0, y: 580, width: 900, height: 20)) }; let p = d.picture(1); return WindowPicture(image: p.image, frame: p.frame, window: p.window, live: live) }
        let a = Drawings.menu(), shot = veil(a, 0.50, false); XCTAssertEqual(PartRead.changed(shot, veil(a, 0.52, true)), .zero); XCTAssertNotEqual(PartRead.changed(shot, veil(a, 0.60, true)), .zero)
        var line = a; line.extra = { c in c.setFillColor(gray: 0, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: 300, height: 2)) }; XCTAssertEqual(PartRead.changed(a.picture(1), line.picture(1)), .zero, "a line is no text")
        var b = a; b.button("Join", CGRect(x: 40, y: 300, width: 160, height: 40)); let c = PartRead.changed(shot, veil(b, 0.52, true))!
        XCTAssertEqual(c.minX * 900, 40, accuracy: 2); XCTAssertEqual(c.maxX * 900, 200, accuracy: 2); XCTAssertEqual(c.minY * 600, 300, accuracy: 2); XCTAssertEqual(c.maxY * 600, 340, accuracy: 2)
    }
    func testABlockedAppIsNeverListenedTo() async {
        let e = AXEyes(isBlocked: { _ in true }), me = AppRef(name: "x", bundleID: Bundle.main.bundleIdentifier ?? "", pid: getppid()), t = reflexNow()
        await e.change(in: me, within: 40, naming: nil); XCTAssertGreaterThan(reflexNow() - t, 38); XCTAssertFalse(AXNews.shared.listening.contains(getppid())); XCTAssertFalse(e.wake.isOn(getppid()))
    }
    /// All words of a page are asked for once in a look at most, and not at all where nobody needs them.
    func testAPageIsReadOnceAtMost() {
        for (filled, waits, before, times) in [(false, false, nil, 0), (true, false, nil, 1), (false, true, nil, 1), (true, true, nil, 1), (true, true, "old", 0)] as [(Bool, Bool, String?, Int)] {
            var n = 0; let w = Wake.words(filled: filled, waits: waits, before: before) { n += 1; return "new" }; XCTAssertEqual(n, times); XCTAssertEqual(w, before ?? (times == 1 ? "new" : ""))
        }
    }
    func testATickerIsLeftAloneUntilTheNameIsThere() {
        XCTAssertTrue(Glance.says("Pay now\nCONTINUÉ", "continue")); XCTAssertFalse(Glance.says("12:00:01", "Continue"))
    }
}
