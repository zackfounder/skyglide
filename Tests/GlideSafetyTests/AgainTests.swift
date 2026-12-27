import XCTest
@_spi(GlideSafety) import GlideKit
@testable import GlideSafety

/// Only a screen that moved on may be tried again. Everything else stays a refusal.
final class AgainTests: XCTestCase {
    let ask = b(1, "Delete")
    func testTheFourPassingCases() async {
        let old = Rig(snap(Apps.generic, "Window", [b(1, "Next")])); old.clock.move(61)
        var v = await old.review(.press(element: 1), snap(Apps.generic, "Window", [b(1, "Next")])); XCTAssertTrue(v.isAgain, "too old")
        v = await Rig(nil).review(.press(element: 1), snap(Apps.generic, "Window", [b(1, "Next")]), app: app("com.example.tool", "Tool", pid: 9)); XCTAssertTrue(v.isAgain, "another app")
        let gone = Rig(snap(Apps.generic, "Window", [b(2, "Other")])); v = await gone.review(.press(element: 1), snap(Apps.generic, "Window", [ask])); XCTAssertTrue(v.isAgain, "button gone"); XCTAssertEqual(gone.presenter.cards.count, 1)
        let r = Rig(snap(Apps.generic, "Window", [ask])); let first = snap(Apps.chrome, "Checkout - Shop", Scenes.shop.elements, text: Scenes.shop.text)
        r.eyes.snap = snap(Apps.chrome, "Help", [bar("help.example/a"), b(2, "Continue", web: true)]); v = await r.review(.press(element: 2), first)
        XCTAssertTrue(v.isAgain, "the window changed after the answer: \(v)"); XCTAssertEqual(r.presenter.cards.count, 1)
    }
    func testEverythingElseIsFinal() async {
        let s = snap(Apps.generic, "Window", [ask])
        var v = await Rig(s, answer: { _ in false }).review(.press(element: 1), s); XCTAssertNotNil(v.refusal); XCTAssertFalse(v.isAgain, "a No")
        v = await Rig(s, answer: { _ in try? await Task.sleep(nanoseconds: 300_000_000); return true }, change: { $0.approvalSeconds = 0.05 }).review(.press(element: 1), s); XCTAssertNotNil(v.refusal); XCTAssertFalse(v.isAgain, "an answer that came too late")
        let p = AppPolicy(); try? p.set(.block, for: Apps.generic.bundleID); v = await Rig(s, policy: p).review(.press(element: 1), s); XCTAssertNotNil(v.refusal); XCTAssertFalse(v.isAgain, "blocked")
        let r = Rig(s); r.stop.stop(); v = await r.review(.press(element: 1), s); XCTAssertFalse(v.isAgain, "stopped")
    }
    /// The agent knows this refusal by its first words and waits for the minute to pass. The limit itself is unchanged.
    func testAGameHasNoLimitAndCostsTheNextTaskNothing() async {
        let r = Rig(nil); func go(_ s: String, before: [String] = []) async -> Verdict { var q = req(s, .voice, .en); q.before = before; return await r.gate.review(.openApp("Notes"), app: nil, snapshot: nil, request: q) }
        for _ in 0..<1000 { let v = await go("Play 2048"); XCTAssertNotNil(v.authorized) }
        for _ in 0..<400 { let v = await go("Try again", before: ["Play 2048"]); XCTAssertNotNil(v.authorized) }
        let v = await go("open notes"); XCTAssertNotNil(v.authorized)
    }
    func testOnlyARunAwayLoopWaitsForTheMinute() async {
        let r = Rig(nil); func go(_ l: Language = .en) async -> Verdict { await r.gate.review(.openApp("Notes"), app: nil, snapshot: nil, request: req("open notes", .voice, l)) }
        for _ in 0..<300 { let v = await go(); XCTAssertNotNil(v.authorized) }
        var v = await go(); XCTAssertNil(v.authorized); XCTAssertFalse(v.isAgain); XCTAssertTrue(v.refusal!.hasPrefix("Too many actions in a minute"))
        v = await go(.fr); XCTAssertTrue(v.refusal!.hasPrefix("Trop d'actions en une minute"))
        r.clock.move(59); v = await go(); XCTAssertNil(v.authorized); r.clock.move(60.5); v = await go(); XCTAssertNotNil(v.authorized)
    }
}
