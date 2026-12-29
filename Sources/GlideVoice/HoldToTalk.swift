import AppKit
import CoreGraphics
import Foundation
import GlideKit

/// The key the user holds to talk.
public enum HoldKey: String, Codable, Sendable, CaseIterable {
    case rightOption, leftOption, rightCommand, rightControl, rightShift, function

    /// Virtual key codes from Carbon HIToolbox Events.h.
    var keyCode: Int64 {
        switch self {
        case .rightOption: 0x3D
        case .leftOption: 0x3A
        case .rightCommand: 0x36
        case .rightControl: 0x3E
        case .rightShift: 0x3C
        case .function: 0x3F
        }
    }
    /// Side specific bit from IOKit IOLLEvent.h, so left and right are never confused. Fn only has the generic bit.
    var deviceMask: UInt64 {
        switch self {
        case .rightOption: 0x40
        case .leftOption: 0x20
        case .rightCommand: 0x10
        case .rightControl: 0x2000
        case .rightShift: 0x04
        case .function: CGEventFlags.maskSecondaryFn.rawValue
        }
    }
    var genericFlag: CGEventFlags {
        switch self {
        case .rightOption, .leftOption: .maskAlternate
        case .rightCommand: .maskCommand
        case .rightControl: .maskControl
        case .rightShift: .maskShift
        case .function: .maskSecondaryFn
        }
    }
}

/// Two Escape presses within `window` seconds. A third press never fires a second time on its own.
struct DoubleEscape {
    var window: TimeInterval = 0.6
    private var last: TimeInterval?
    init(window: TimeInterval = 0.6) { self.window = window }
    mutating func press(at now: TimeInterval) -> Bool {
        if let l = last, now >= l, now - l <= window { last = nil; return true }
        last = now
        return false
    }
}

/// Everything decided from keyboard events, with no system calls so it can be tested.
/// It keeps only: is the hold key down, since when, was it used as a shortcut, and when Escape was last pressed.
struct KeyMachine {
    enum Output: Equatable { case press, release(TimeInterval), interrupted, doubleEscape, doubleTap }
    /// A tap this short, and the next one this soon after it.
    static let tap = 0.3, gap = 0.35
    static let escape: Int64 = 0x35

    var key: HoldKey
    private(set) var heldSince: TimeInterval?
    private var interrupted = false
    private var escapes = DoubleEscape()
    private var tapped = -Double.infinity, other: TimeInterval?, otherTapped = -Double.infinity      // `other`: an Option key that is not the talk key
    init(key: HoldKey) { self.key = key }

    mutating func flagsChanged(keyCode: Int64, flags: UInt64, at now: TimeInterval) -> Output? {
        guard keyCode == key.keyCode else { return option(keyCode, flags, now) }
        let down = flags & key.deviceMask != 0
        if down, heldSince == nil {
            let second = now - tapped <= Self.gap; tapped = -.infinity
            heldSince = now; interrupted = second; return second ? .doubleTap : .press      // the second tap is no talk, and neither is its release
        }
        if !down { return release(at: now) }
        return nil
    }
    /// Two taps on either Option key do the same as on the talk key.
    private mutating func option(_ code: Int64, _ flags: UInt64, _ now: TimeInterval) -> Output? {
        guard let k = [HoldKey.leftOption, .rightOption].first(where: { $0.keyCode == code }) else { return nil }
        if flags & k.deviceMask != 0 {
            guard now - otherTapped <= Self.gap else { other = now; return nil }
            otherTapped = -.infinity; other = nil; return .doubleTap
        }
        if let since = other { otherTapped = now - since <= Self.tap ? now : -.infinity; other = nil }
        return nil
    }
    mutating func keyDown(isEscape: Bool, isRepeat: Bool, at now: TimeInterval) -> [Output] {
        guard !isRepeat else { return [] }
        tapped = -.infinity; otherTapped = -.infinity; other = nil
        var out: [Output] = []
        if heldSince != nil, !interrupted { interrupted = true; out.append(.interrupted) }
        if isEscape, escapes.press(at: now) { out.append(.doubleEscape) }
        return out
    }
    /// Also called when the system says the key is up but the event never reached us.
    mutating func release(at now: TimeInterval) -> Output? {
        guard let since = heldSince else { return nil }
        heldSince = nil
        defer { interrupted = false }
        tapped = !interrupted && now - since <= Self.tap ? now : -.infinity
        return interrupted ? nil : .release(now - since)
    }
}

/// Fires once the pointer really travelled, so a nudge of the desk is not a takeover.
struct MouseMotion {
    var threshold = 12.0, window = 0.4, cooldown = 1.0
    private var travelled = 0.0, startedAt = 0.0, firedAt = -Double.infinity
    init() {}
    mutating func move(dx: Double, dy: Double, at now: TimeInterval) -> Bool {
        if now - startedAt > window { travelled = 0; startedAt = now }
        travelled += (dx * dx + dy * dy).squareRoot()
        guard travelled >= threshold, now - firedAt >= cooldown else { return false }
        firedAt = now; travelled = 0
        return true
    }
}

/// Global hold to talk key, double Escape, and physical mouse movement.
///
/// Permission: Input Monitoring (System Settings, Privacy and Security). The event taps are listen only: they cannot
/// change or block anything the user types. `start()` never triggers the system prompt, `requestPermission()` does.
///
/// Privacy: every key press is reduced at once to "is it Escape, is it a repeat". Nothing else is read, kept or logged.
///
/// Callbacks run in order on a private high priority queue, never on the main thread.
public final class HoldToTalk: @unchecked Sendable {
    public struct Callbacks: Sendable {
        /// Key went down. Start listening here.
        public var onPress: @Sendable () -> Void
        /// Key went up, with the seconds it was held (use it to ignore accidental taps).
        public var onRelease: @Sendable (TimeInterval) -> Void
        /// Another key was pressed during the hold: the user is typing a shortcut or a special character. Cancel listening.
        /// No `onRelease` follows.
        public var onInterrupted: @Sendable () -> Void
        /// Escape twice within 0.6 s. Wire to `StopSignal.stop()`.
        public var onDoubleEscape: @Sendable () -> Void
        /// Two short taps on Option, or on the talk key. The first one has already begun to listen. No `onPress` and no `onRelease` for the second.
        public var onDoubleTap: @Sendable () -> Void
        /// The user physically moved the mouse. Only fires while `watchesMouse` is true.
        public var onMouseMoved: @Sendable () -> Void
        public init(onPress: @escaping @Sendable () -> Void, onRelease: @escaping @Sendable (TimeInterval) -> Void,
                    onInterrupted: @escaping @Sendable () -> Void = {}, onDoubleEscape: @escaping @Sendable () -> Void = {}, onDoubleTap: @escaping @Sendable () -> Void = {},
                    onMouseMoved: @escaping @Sendable () -> Void = {}) {
            self.onPress = onPress; self.onRelease = onRelease; self.onInterrupted = onInterrupted
            self.onDoubleEscape = onDoubleEscape; self.onDoubleTap = onDoubleTap; self.onMouseMoved = onMouseMoved
        }
    }

    private let callbacks: Callbacks
    private let clock: @Sendable () -> TimeInterval
    private let queue = DispatchQueue(label: "glide.holdtotalk", qos: .userInteractive)
    private let lock = NSLock()
    private var machine: KeyMachine
    private var motion = MouseMotion()
    private var watching = false
    private var keyTap: CFMachPort?, mouseTap: CFMachPort?
    private var runLoop: CFRunLoop?
    private var watchdog: DispatchSourceTimer?

    public init(key: HoldKey = .rightOption, callbacks: Callbacks,
                clock: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        machine = KeyMachine(key: key); self.callbacks = callbacks; self.clock = clock
    }
    deinit { stop() }

    /// True when the taps may be created without a system prompt.
    public static var hasPermission: Bool { CGPreflightListenEventAccess() }
    /// May show the Input Monitoring prompt. Call it from onboarding only.
    @discardableResult public static func requestPermission() -> Bool { CGRequestListenEventAccess() }

    public var key: HoldKey {
        get { lock.withLock { machine.key } }
        set { let out = lock.withLock { let o = machine.release(at: clock()); machine = KeyMachine(key: newValue); return o }; send(out) }
    }
    /// Turn on while Skyglide acts and off after: an idle Mac should not wake us for every mouse move.
    public var watchesMouse: Bool {
        get { lock.withLock { watching } }
        set {
            let tap = lock.withLock { () -> CFMachPort? in watching = newValue; motion = MouseMotion(); return mouseTap }
            if let tap { CGEvent.tapEnable(tap: tap, enable: newValue) }
        }
    }

    public func start() throws {
        guard Self.hasPermission else { throw GlideError.noPermission("Input Monitoring") }
        guard lock.withLock({ keyTap == nil }) else { return }
        let me = Unmanaged.passUnretained(self).toOpaque()
        let keyMask = CGEventMask(1 << CGEventType.keyDown.rawValue | 1 << CGEventType.flagsChanged.rawValue)
        let types: [CGEventType] = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        let mouseMask = types.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        guard let keys = Self.tap(keyMask, me), let mouse = Self.tap(mouseMask, me) else {
            throw GlideError.noPermission("Input Monitoring")
        }
        lock.withLock { keyTap = keys; mouseTap = mouse }
        CGEvent.tapEnable(tap: mouse, enable: watchesMouse)

        // Its own thread, so a busy main thread never delays the key.
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            let loop = CFRunLoopGetCurrent()
            for tap in [keys, mouse] {
                CFRunLoopAddSource(loop, CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
            }
            self?.lock.withLock { self?.runLoop = loop }
            // Hold no reference to self while the loop runs, or it could never be released.
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "glide.eventtap"; thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
    }

    public func stop() {
        let (taps, loop, dog, out) = lock.withLock { () -> ([CFMachPort], CFRunLoop?, DispatchSourceTimer?, KeyMachine.Output?) in
            let r = ([keyTap, mouseTap].compactMap { $0 }, runLoop, watchdog, machine.release(at: clock()))
            keyTap = nil; mouseTap = nil; runLoop = nil; watchdog = nil
            return r
        }
        dog?.cancel()
        for tap in taps { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let loop { CFRunLoopStop(loop) }
        send(out)
    }

    private static func tap(_ mask: CGEventMask, _ info: UnsafeMutableRawPointer) -> CFMachPort? {
        CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly, eventsOfInterest: mask,
                          callback: { _, type, event, info in
            if let info { Unmanaged<HoldToTalk>.fromOpaque(info).takeUnretainedValue().handle(type, event) }
            return Unmanaged.passUnretained(event)
        }, userInfo: info)
    }

    /// Internal so tests can feed made up events without a tap.
    func handle(_ type: CGEventType, _ event: CGEvent) {
        let now = clock()
        let sender = event.getIntegerValueField(.eventSourceUnixProcessID)   // 0 for real hardware
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            let (keys, mouse, on) = lock.withLock { (keyTap, mouseTap, watching) }
            if let keys { CGEvent.tapEnable(tap: keys, enable: true) }
            if let mouse, on { CGEvent.tapEnable(tap: mouse, enable: true) }
            releaseIfReallyUp()
        case .flagsChanged where sender != Int64(getpid()):
            let code = event.getIntegerValueField(.keyboardEventKeycode), flags = event.flags.rawValue
            send(lock.withLock { machine.flagsChanged(keyCode: code, flags: flags, at: now) })
        case .keyDown where sender != Int64(getpid()):                        // Skyglide's own keys never stop Skyglide
            let isEscape = event.getIntegerValueField(.keyboardEventKeycode) == KeyMachine.escape
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            lock.withLock { machine.keyDown(isEscape: isEscape, isRepeat: isRepeat, at: now) }.forEach { send($0) }
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            guard sender == 0 else { return }
            let dx = event.getDoubleValueField(.mouseEventDeltaX), dy = event.getDoubleValueField(.mouseEventDeltaY)
            if lock.withLock({ watching && motion.move(dx: dx, dy: dy, at: now) }) { queue.async(execute: callbacks.onMouseMoved) }
        default: break
        }
    }

    private func send(_ out: KeyMachine.Output?) {
        guard let out else { return }
        let c = callbacks
        switch out {
        case .press: queue.async(execute: c.onPress); setWatchdog(true)
        case .release(let held): queue.async { c.onRelease(held) }; setWatchdog(false)
        case .interrupted: queue.async(execute: c.onInterrupted)
        case .doubleEscape: queue.async(execute: c.onDoubleEscape)
        case .doubleTap: queue.async(execute: c.onDoubleTap); setWatchdog(true)
        }
    }

    /// A release can be missed (tap paused, screen locked). The microphone must never stay on because of that.
    private func setWatchdog(_ on: Bool) {
        lock.withLock {
            watchdog?.cancel(); watchdog = nil
            guard on, keyTap != nil else { return }
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now() + 0.5, repeating: 0.5)
            t.setEventHandler { [weak self] in self?.releaseIfReallyUp() }
            watchdog = t
            t.resume()
        }
    }
    private func releaseIfReallyUp() {
        send(lock.withLock {
            guard machine.heldSince != nil,
                  !CGEventSource.flagsState(.combinedSessionState).contains(machine.key.genericFlag) else { return nil }
            return machine.release(at: clock())
        })
    }
}
