import CoreGraphics
@_spi(GlideSafety) import GlideKit
import XCTest
@testable import GlideActions

/// Sound made here in memory. Nothing is recorded and nothing is played.
final class HearingTests: XCTestCase {
    private func tone(_ s: Double, _ loud: Float = 0.2, rate: Double = 48_000) -> [Float] { (0..<Int(s * rate)).map { loud * Float(sin(Double($0) * 2 * .pi * 880 / rate)) } }
    private func quiet(_ s: Double, rate: Double = 48_000) -> [Float] { [Float](repeating: 0, count: Int(s * rate)) }
    /// In pieces of 20 ms, as macOS hands them out.
    private func feed(_ l: HeardLog, _ v: [Float], rate: Double = 48_000, from: Double = 0) { let n = Int(rate / 50); for i in stride(from: 0, to: v.count, by: n) { l.listen(SoundPiece(samples: Array(v[i..<min(v.count, i + n)]), rate: rate, at: from + Double(i) / rate * 1000)) } }

    func testEachToneIsOneSound() {
        let l = HeardLog(); feed(l, quiet(0.3) + tone(0.15) + quiet(0.5) + tone(0.15) + quiet(0.1))
        let e = l.events(nil, after: 0, now: 1_000); XCTAssertEqual(e.count, 2); XCTAssertEqual(e[0].at, 300, accuracy: 15); XCTAssertEqual(e[1].at, 950, accuracy: 15)
        XCTAssertEqual(l.events(nil, after: e[0].id, now: 1_000).count, 1); XCTAssertTrue(l.events(nil, after: 0, now: 5_000).isEmpty, "too old to act on")
    }
    func testASteadyHumIsOneSoundAndSilenceIsNone() {
        let l = HeardLog(); feed(l, quiet(1)); XCTAssertEqual(l.newest(nil), 0); feed(l, tone(2), from: 1_000); XCTAssertEqual(l.newest(nil), 1)
    }
    func testABeatOverAHumCounts() {
        let l = HeardLog(); feed(l, tone(0.6, 0.03) + tone(0.1, 0.4) + tone(0.5, 0.03) + tone(0.1, 0.4) + tone(0.2, 0.03)); XCTAssertEqual(l.newest(nil), 3)
    }
    func testWordsKeepTheirMomentWhenTheyAreCorrected() {
        let l = HeardLog(); l.hear("now pick", at: 100); l.hear("now pick the read", at: 300); l.hear("Now, pick the red one!", at: 500)
        XCTAssertEqual(l.events("PICK", after: 0, now: 600).map(\.at), [100]); XCTAssertEqual(l.events("the red", after: 0, now: 600).map(\.id), [4]); XCTAssertTrue(l.events("green", after: 0, now: 600).isEmpty)
        XCTAssertTrue(l.events("the red", after: 4, now: 600).isEmpty, "each time only once"); XCTAssertTrue(l.events("the red", after: 0, now: 2_000).isEmpty)
    }
    func testWhatWasSaidIsPartedByPauses() {
        let l = HeardLog(); l.hear("one two", at: 100); l.hear("one two three", at: 400); l.hear("one two three four", at: 2_000)
        XCTAssertEqual(l.said(within: 5_000, now: 2_100).map(\.text), ["one two three", "four"]); XCTAssertEqual(l.said(within: 500, now: 2_100).map(\.text), ["four"])
    }
    func testTheRulesAreRead() throws {
        let p = try ReflexPlan("20s; 5 presses; when heard \"stop now\" then key space; when sound then key a"); XCTAssertTrue(p.listens)
        guard case .heard("stop now") = p.rules[0].what, case .heard(nil) = p.rules[1].what else { return XCTFail("\(p.rules)") }
        XCTAssertFalse(try ReflexPlan("20s; 5 presses; when green then click").listens)
        for bad in ["when heard stop then key space", "when heard \"\" then key space", "when sound then click", "when heard \"a\" then drag to green"] { XCTAssertThrowsError(try ReflexPlan("20s; 5 presses; " + bad), bad) }
    }

    // MARK: The ear
    private final class Tap: SoundSource, @unchecked Sendable {
        let l = NSLock(); private var _send: (@Sendable (SoundPiece) -> Void)?, _end: (@Sendable () -> Void)?, _stops = 0; var works = true
        var send: (@Sendable (SoundPiece) -> Void)? { l.withLock { _send } }; var end: (@Sendable () -> Void)? { l.withLock { _end } }; var stops: Int { l.withLock { _stops } }
        func start(pid: pid_t, window: CGWindowID, onSound: @escaping @Sendable (SoundPiece) -> Void, onEnd: @escaping @Sendable () -> Void) async -> Bool { l.withLock { _send = onSound; _end = onEnd }; return works }
        func stop() async { l.withLock { _stops += 1; _send = nil } }
    }
    private final class Box: @unchecked Sendable { let l = NSLock(); private var _v = false; var v: Bool { get { l.withLock { _v } } set { l.withLock { _v = newValue } } } }
    private func until(_ f: () -> Bool) async -> Bool { for _ in 0..<200 { if f() { return true }; try? await Task.sleep(nanoseconds: 10_000_000) }; return f() }
    private let silent: SoundReader = { s, _, _ in for await _ in s {} }

    func testItHearsWordsAndForgetsThemWhenItCloses() async {
        let t = Tap(), e = Ear(source: t, reader: { s, _, tell in for await _ in s { tell("go") } }, isBusy: { false })
        let no = await e.open(pid: 1, window: 7, language: .en) { nil }; XCTAssertNil(no); t.send?(SoundPiece(samples: [0], rate: 48_000, at: 0))
        let heard = await until { e.log?.count == 1 }; XCTAssertTrue(heard); let before = t.stops; await e.close(); XCTAssertNil(e.log); XCTAssertEqual(t.stops, before + 1); XCTAssertNil(t.send)
    }
    func testNeverDuringACall() async {
        let t = Tap(), busy = Box(), e = Ear(source: t, reader: silent, isBusy: { busy.v }); e.checkEvery = 0.02; busy.v = true
        let a = await e.open(pid: 1, window: 7, language: .en) { nil }; XCTAssertEqual(a, Ear.call); XCTAssertNil(t.send)
        busy.v = false; let b = await e.open(pid: 1, window: 7, language: .en) { nil }; XCTAssertNil(b); XCTAssertNotNil(e.log); busy.v = true
        let shut = await until { e.log == nil && t.stops > 0 }; XCTAssertTrue(shut, "a call that begins closes it")
    }
    func testItClosesWhenThePageMayNoLongerBeHeardOrTheStreamEnds() async {
        let t = Tap(), gone = Box(), e = Ear(source: t, reader: silent, isBusy: { false }); e.checkEvery = 0.02
        _ = await e.open(pid: 1, window: 7, language: .en) { gone.v ? "another page" : nil }; XCTAssertNotNil(e.log); gone.v = true; let a = await until { e.log == nil }; XCTAssertTrue(a)
        gone.v = false; _ = await e.open(pid: 1, window: 7, language: .en) { nil }; t.end?(); let b = await until { e.log == nil }; XCTAssertTrue(b)
        t.works = false; let no = await e.open(pid: 1, window: 7, language: .en) { nil }; XCTAssertNotNil(no); XCTAssertNil(e.log)
    }

    // MARK: Only what a person sees
    private final class Page: Surveying, @unchecked Sendable {
        let app = AppRef(name: "Browser", bundleID: "com.google.chrome", pid: 1); var secret = false
        func frontApp() async -> AppRef? { app }; func app(named: String) async -> AppRef? { app }; func freshID() -> Int { 9 }
        func look(at a: AppRef) async throws -> Snapshot { try await surveyed(at: a).0 }
        func surveyed(at a: AppRef) async throws -> (Snapshot, Survey?) {
            let web = ScreenElement(id: 2, role: "button", label: "Hidden answer", isWeb: true, frame: CGRect(x: 0, y: 0, width: 9, height: 9)), bar = ScreenElement(id: 1, role: "button", label: "Reload", frame: CGRect(x: 0, y: 0, width: 9, height: 9))
            var s = Snapshot(app: app, window: "Test", elements: [bar, web], text: "Hidden answer", takenAt: Date()); s.address = "https://a.example"; s.page = "Hidden answer"
            var v = Survey(window: CGRect(x: 0, y: 0, width: 900, height: 700)); v.useful = 12; v.holdsSecret = secret; return (s, v)
        }
    }
    func testBareEyesTakeThePageOut() async throws {
        let (s, v) = try await BareEyes(ax: Page(), mayPicture: { _ in true }).surveyed(at: Page().app)
        XCTAssertEqual(s.elements.map(\.label), ["Reload"]); XCTAssertFalse(s.text.contains("Hidden")); XCTAssertTrue(s.page.isEmpty); XCTAssertEqual(s.address, "https://a.example"); XCTAssertEqual(v?.isPoor, true); XCTAssertEqual(v?.holdsSecret, false)
    }
    func testBareEyesStillKnowASecretPage() async throws {
        let p = Page(); p.secret = true; let a = try await BareEyes(ax: p, mayPicture: { _ in true }).surveyed(at: p.app).1; XCTAssertEqual(a?.holdsSecret, true)
        let b = try await BareEyes(ax: Page(), mayPicture: { !$0.elements.contains { $0.isWeb } }).surveyed(at: p.app).1; XCTAssertEqual(b?.holdsSecret, true, "judged by the whole page")
    }
}
