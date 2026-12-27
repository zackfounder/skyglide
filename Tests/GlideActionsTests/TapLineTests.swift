import CoreGraphics
import Foundation
import GlideKit
import XCTest
@testable import GlideActions

/// Clicks in the fast loop, with a made up mouse. Nothing on the user's screen moves.
final class TapLineTests: XCTestCase {
    private final class Fake: @unchecked Sendable {
        let l = NSLock(); private var _log: [(k: CGEventType, p: CGPoint, t: Double)] = [], _at = CGPoint(x: 5, y: 5), _down = false
        var log: [(k: CGEventType, p: CGPoint, t: Double)] { l.withLock { _log } }
        var at: CGPoint { get { l.withLock { _at } } set { l.withLock { _at = newValue } } }
        var down: Bool { get { l.withLock { _down } } set { l.withLock { _down = newValue } } }
        func mouse() -> TapLine.Mouse { .init(post: { k, p in self.l.withLock { self._log.append((k, p, reflexNow())); self._at = p; if k == .leftMouseDown { self._down = true }; if k == .leftMouseUp { self._down = false } } }, here: { self.at }, isDown: { self.down }) }
    }
    private let q = DispatchQueue(label: "test.hands"), a = CGPoint(x: 100, y: 100), b = CGPoint(x: 300, y: 200)

    func testItComesBackWhileTheButtonIsDownAndTheNextOneWaitsForTheRelease() {
        let f = Fake(), line = TapLine(f.mouse); let t = reflexNow()
        XCTAssertTrue(q.sync { line.tap(a, on: q) }); XCTAssertEqual(f.log.map(\.k), [.mouseMoved, .leftMouseDown]); XCTAssertLessThan(f.log[1].t - t, 5, "no wait before the press")
        XCTAssertTrue(q.sync { line.tap(b, on: q) }); q.sync {}
        XCTAssertEqual(f.log.map(\.k), [.mouseMoved, .leftMouseDown, .leftMouseUp, .mouseMoved, .leftMouseDown, .leftMouseUp]); XCTAssertEqual(f.log.map(\.p), [a, a, a, b, b, b])
        XCTAssertGreaterThanOrEqual(f.log[2].t - f.log[1].t, TapLine.held * 1000 - 0.5); XCTAssertFalse(line.isFirst)
    }
    func testThePointerGoesHomeOnceNoOtherClickFollows() {
        let f = Fake(), line = TapLine(f.mouse); for p in [a, b, a] { _ = q.sync { line.tap(p, on: q) }; usleep(40_000) }
        XCTAssertFalse(f.log.contains { $0.p == CGPoint(x: 5, y: 5) }); usleep(250_000); q.sync {}; XCTAssertEqual(f.log.last?.p, CGPoint(x: 5, y: 5)); XCTAssertEqual(f.log.filter { $0.p == CGPoint(x: 5, y: 5) }.count, 1); XCTAssertTrue(line.isFirst)
    }
    func testTheUsersHandKeepsThePointer() {
        let f = Fake(), line = TapLine(f.mouse); _ = q.sync { line.tap(a, on: q) }; q.sync {}; f.at = CGPoint(x: 700, y: 700); usleep(250_000); q.sync {}; XCTAssertEqual(f.at, CGPoint(x: 700, y: 700))
        _ = q.sync { line.tap(b, on: q) }; usleep(250_000); q.sync {}; XCTAssertEqual(f.at, CGPoint(x: 700, y: 700), "home is where the user had it last")
    }
    func testNothingWhileTheUserHoldsTheButton() { let f = Fake(), line = TapLine(f.mouse); f.down = true; XCTAssertFalse(q.sync { line.tap(a, on: q) }); q.sync {}; XCTAssertTrue(f.log.isEmpty) }
}
