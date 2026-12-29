import XCTest
@testable import GlideVoice

final class DoubleTapTests: XCTestCase {
    private let right: (Int64, UInt64) = (0x3D, 0x40), left: (Int64, UInt64) = (0x3A, 0x20)
    private func tap(_ m: inout KeyMachine, _ k: (Int64, UInt64), at t: Double, held: Double = 0.08) -> [KeyMachine.Output?] {
        [m.flagsChanged(keyCode: k.0, flags: k.1, at: t), m.flagsChanged(keyCode: k.0, flags: 0, at: t + held)]
    }
    func testTwoTapsOnTheTalkKey() {
        var m = KeyMachine(key: .rightOption)
        XCTAssertEqual(tap(&m, right, at: 1).first, .press); XCTAssertEqual(tap(&m, right, at: 1.25), [.doubleTap, nil])
        XCTAssertEqual(tap(&m, right, at: 1.5).first, .press)      // a third tap begins again
    }
    func testTwoTapsOnTheOtherOption() {
        var m = KeyMachine(key: .rightOption)
        XCTAssertEqual(tap(&m, left, at: 1), [nil, nil]); XCTAssertEqual(tap(&m, left, at: 1.2), [.doubleTap, nil]); XCTAssertEqual(tap(&m, left, at: 1.4), [nil, nil])
    }
    func testNoDoubleTap() {
        var m = KeyMachine(key: .rightOption)
        _ = tap(&m, right, at: 1); XCTAssertEqual(tap(&m, right, at: 2).first, .press)                     // too late: a second tap still ends the listening
        _ = tap(&m, right, at: 5, held: 0.9); XCTAssertEqual(tap(&m, right, at: 6).first, .press)          // a hold and a tap
        _ = tap(&m, left, at: 9); _ = m.keyDown(isEscape: false, isRepeat: false, at: 9.15); XCTAssertEqual(tap(&m, left, at: 9.2), [nil, nil])      // typing
        _ = tap(&m, left, at: 12, held: 0.6); XCTAssertEqual(tap(&m, left, at: 12.7), [nil, nil])
        var f = KeyMachine(key: .function); XCTAssertEqual(tap(&f, (0x36, 0x10), at: 1), [nil, nil]); XCTAssertEqual(tap(&f, (0x36, 0x10), at: 1.2), [nil, nil])
    }
}
