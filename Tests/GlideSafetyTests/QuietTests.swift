import XCTest
@_spi(GlideSafety) import GlideKit
@testable import GlideSafety

/// While the user is still talking the gate never asks. It refuses instead, and nothing it refuses otherwise gets through.
final class QuietTests: XCTestCase {
    func testWhatWouldAskIsRefusedWithoutACard() async {
        let p = AppPolicy(); try? p.set(.ask, for: "Mail"); try? p.set(.block, for: "Notes")
        let r = Rig(nil, policy: p), judged = Counter(); r.gate.judge = { _ in judged.add(); return true }
        func quiet(_ a: Action) async -> Verdict { await Gate.$quiet.withValue(true) { await r.gate.review(a, app: nil, snapshot: nil, request: req("open it", .voice)) } }
        for a in [Action.openApp("Mail"), .openApp("Notes"), .openApp("Migration Assistant"), .openURL("http://a.example"), .openURL("https://a.example/?token=abc"), .key("return"), .trash(path: "/tmp/a")] { let v = await quiet(a); XCTAssertNil(v.authorized, "\(a)") }
        XCTAssertEqual(r.presenter.cards.count, 0); XCTAssertEqual(judged.n, 0, "no second opinion either")
        let v = await quiet(.openApp("Safari")); XCTAssertNotNil(v.authorized)
        r.stop.stop(); let w = await quiet(.openApp("Safari")); XCTAssertNil(w.authorized)
    }
}
private final class Counter: @unchecked Sendable { private let l = NSLock(); private(set) var n = 0; func add() { l.withLock { n += 1 } } }
