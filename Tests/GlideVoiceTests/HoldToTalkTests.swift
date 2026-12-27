import CoreGraphics
import XCTest
@testable import GlideVoice

private final class Clock: @unchecked Sendable { var now = 100.0 }
private final class Log: @unchecked Sendable {
    private let lock = NSLock(); private var items: [String] = []
    func add(_ s: String) { lock.withLock { items.append(s) } }
    var all: [String] { lock.withLock { items } }
}

/// No event tap is ever created here: events are made up and handed straight to the handler.
final class HoldToTalkTests: XCTestCase {
    private let clock = Clock(), log = Log()
    private func make(_ key: HoldKey = .rightOption) -> HoldToTalk {
        let log = log, clock = clock
        return HoldToTalk(key: key, callbacks: .init(onPress: { log.add("press") }, onRelease: { log.add(String(format: "release %.1f", $0)) },
                                                     onInterrupted: { log.add("interrupted") }, onDoubleEscape: { log.add("stop") }, onMouseMoved: { log.add("mouse") }),
                          clock: { clock.now })
    }
    private func modifier(_ h: HoldToTalk, _ code: CGKeyCode, _ flags: UInt64) {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!
        e.setIntegerValueField(.eventSourceUnixProcessID, value: 0)
        e.flags = CGEventFlags(rawValue: flags)
        h.handle(.flagsChanged, e)
    }
    private func key(_ h: HoldToTalk, _ code: CGKeyCode, isRepeat: Bool = false, pid: Int64 = 0) {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!
        e.setIntegerValueField(.eventSourceUnixProcessID, value: pid)
        e.setIntegerValueField(.keyboardEventAutorepeat, value: isRepeat ? 1 : 0)
        h.handle(.keyDown, e)
    }
    private func expect(_ want: [String], line: UInt = #line) {
        let done = expectation(description: "queue"); DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { done.fulfill() }
        wait(for: [done], timeout: 2)
        XCTAssertEqual(log.all, want, line: line)
    }

    func testPressAndRelease() {
        let h = make()
        modifier(h, 0x3D, 0x80040); clock.now += 1.5; modifier(h, 0x3D, 0)
        expect(["press", "release 1.5"])
    }
    func testLeftOptionIsNotRightOption() {
        let h = make()
        modifier(h, 0x3A, 0x80020); modifier(h, 0x3A, 0)
        expect([])
    }
    func testReleasingRightWhileLeftIsStillHeld() {
        let h = make()
        modifier(h, 0x3A, 0x80020); modifier(h, 0x3D, 0x80060); clock.now += 1; modifier(h, 0x3D, 0x80020)
        expect(["press", "release 1.0"])
    }
    func testTypingASpecialCharacterCancels() {
        let h = make()
        modifier(h, 0x3D, 0x80040); key(h, 0x00); key(h, 0x01); modifier(h, 0x3D, 0)
        modifier(h, 0x3D, 0x80040); clock.now += 1; modifier(h, 0x3D, 0)
        expect(["press", "interrupted", "press", "release 1.0"])
    }
    func testOtherHoldKeys() {
        for k in HoldKey.allCases {
            var m = KeyMachine(key: k)
            XCTAssertEqual(m.flagsChanged(keyCode: k.keyCode, flags: k.deviceMask, at: 1), .press)
            XCTAssertNil(m.flagsChanged(keyCode: k.keyCode, flags: k.deviceMask, at: 1.1))
            XCTAssertEqual(m.flagsChanged(keyCode: k.keyCode, flags: 0, at: 2), .release(1))
        }
    }
    func testDoubleEscapeInsideTheWindow() {
        let h = make()
        key(h, 0x35); clock.now += 0.59; key(h, 0x35)
        expect(["stop"])
    }
    func testDoubleEscapeTooSlow() {
        let h = make()
        key(h, 0x35); clock.now += 0.61; key(h, 0x35)
        expect([])
        clock.now += 0.3; key(h, 0x35)          // the second press starts a new pair
        expect(["stop"])
    }
    func testTripleEscapeStopsOnceAndHoldingDoesNotCount() {
        let h = make()
        key(h, 0x35); clock.now += 0.1; key(h, 0x35); clock.now += 0.1; key(h, 0x35)
        expect(["stop"])
        clock.now += 5
        key(h, 0x35); for _ in 0..<5 { clock.now += 0.05; key(h, 0x35, isRepeat: true) }
        expect(["stop"])
    }
    func testGlidesOwnEscapeNeverStopsGlide() {
        let h = make()
        key(h, 0x35, pid: Int64(getpid())); clock.now += 0.1; key(h, 0x35, pid: Int64(getpid()))
        expect([])
    }
    func testMouse() {
        let h = make()
        func move(_ d: Double, pid: Int64 = 0) {
            let e = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: .zero, mouseButton: .left)!
            e.setIntegerValueField(.eventSourceUnixProcessID, value: pid)
            e.setDoubleValueField(.mouseEventDeltaX, value: d)
            h.handle(.mouseMoved, e)
        }
        move(50); expect([])                              // not watching
        h.watchesMouse = true
        move(50, pid: 999); move(3); expect([])           // made by software, then a nudge
        move(20); move(50); expect(["mouse"])             // once, then a pause
        clock.now += 1.1; move(50); expect(["mouse", "mouse"])
    }
    func testKeyToCallbackDelay() {
        let done = expectation(description: "press"), t = Log()
        let h = HoldToTalk(callbacks: .init(onPress: { t.add("\(DispatchTime.now().uptimeNanoseconds)"); done.fulfill() }, onRelease: { _ in }))
        let start = DispatchTime.now().uptimeNanoseconds
        modifier(h, 0x3D, 0x80040)
        wait(for: [done], timeout: 1)
        let ms = Double(UInt64(t.all[0])! - start) / 1e6
        print("MEASURED event handler to onPress: \(String(format: "%.3f", ms)) ms")
        XCTAssertLessThan(ms, 50)
    }
}
