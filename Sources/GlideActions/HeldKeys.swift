import CoreGraphics
import Foundation
import GlideKit

enum WorldInput: Hashable, Sendable { case key(WorldKey), button(WorldButton) }

/// Hands events to one app. Nothing here goes through the keyboard or the pointer of the Mac: the user's own stay theirs.
protocol WorldSink: AnyObject, Sendable {
    func set(_ i: WorldInput, down: Bool, with held: Set<WorldInput>)
    func turn(_ dx: Int, _ dy: Int)
    /// The same with the left button down, for pages that turn the view while the mouse is dragged.
    func drag(_ dx: Int, _ dy: Int)
    func type(_ s: String)
}
extension WorldSink { func drag(_ dx: Int, _ dy: Int) { turn(dx, dy) } }

final class MacWorldSink: WorldSink, @unchecked Sendable {
    private let pid: pid_t, window: CGWindowID, middle: CGPoint; private var pulled = CGPoint.zero; private let source = CGEventSource(stateID: .privateState)
    /// The second event of a process can come half a second late, so the first ones are spent on Skyglide itself: a key nobody has, going up.
    private static let warm: Void = { for _ in 0..<2 { CGEvent(keyboardEventSource: nil, virtualKey: 90, keyDown: false)?.postToPid(getpid()); usleep(2_000) } }()
    /// Where events go. Tests look at them instead of sending them.
    var post: (CGEvent) -> Void
    init(pid: pid_t, window: CGWindowID, middle: CGPoint) { post = { $0.postToPid(pid) }; _ = Self.warm; self.pid = pid; self.window = window; self.middle = middle }
    private static func flags(_ h: Set<WorldInput>) -> CGEventFlags {
        h.reduce(into: []) { f, i in if case .key(let k) = i { if k.name == "shift" { f.insert(.maskShift) } else if k.name == "ctrl" { f.insert(.maskControl) } } }
    }
    func set(_ i: WorldInput, down: Bool, with held: Set<WorldInput>) {
        switch i {
        case .key(let k):
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: k.code, keyDown: down) else { return }
            var f = Self.flags(held); if (123...126).contains(k.code) { f.formUnion([.maskSecondaryFn, .maskNumericPad]) }
            e.flags = f; post(e)
        case .button(let b):
            if down { pulled = .zero }; defer { if b == .left, !down { pulled = .zero } }      // it is let go where it was pulled to, and everything after begins in the middle
            let t: (CGEventType, CGMouseButton) = switch b { case .left: (down ? .leftMouseDown : .leftMouseUp, .left); case .right: (down ? .rightMouseDown : .rightMouseUp, .right); case .middle: (down ? .otherMouseDown : .otherMouseUp, .center) }
            mouse(t.0, t.1, held) { $0.setIntegerValueField(.mouseEventClickState, value: 1) }
        }
    }
    private func mouse(_ t: CGEventType, _ b: CGMouseButton, _ held: Set<WorldInput>, _ more: (CGEvent) -> Void) {
        guard let e = CGEvent(mouseEventSource: source, mouseType: t, mouseCursorPosition: CGPoint(x: middle.x + pulled.x, y: middle.y + pulled.y), mouseButton: b) else { return }
        for f in [CGEventField.mouseEventWindowUnderMousePointer, .mouseEventWindowUnderMousePointerThatCanHandleThisEvent] { e.setIntegerValueField(f, value: Int64(window)) }
        more(e); e.flags = Self.flags(held); post(e)
    }
    /// A game that has taken the pointer reads how far the mouse went, not where it is.
    func turn(_ dx: Int, _ dy: Int) { mouse(.mouseMoved, .left, []) { $0.setIntegerValueField(.mouseEventDeltaX, value: Int64(dx)); $0.setIntegerValueField(.mouseEventDeltaY, value: Int64(dy)) } }
    func drag(_ dx: Int, _ dy: Int) { pulled.x += CGFloat(dx); pulled.y += CGFloat(dy); mouse(.leftMouseDragged, .left, []) { $0.setIntegerValueField(.mouseEventDeltaX, value: Int64(dx)); $0.setIntegerValueField(.mouseEventDeltaY, value: Int64(dy)) } }
    /// The letters themselves, so every keyboard layout types the same.
    func type(_ s: String) {
        var u = Array(s.utf16)[...]
        while !u.isEmpty {
            let part = Array(u.prefix(16)); u = u.dropFirst(16)
            for d in [true, false] { guard let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: d) else { return }; e.keyboardSetUnicodeString(stringLength: part.count, unicodeString: part); e.flags = []; post(e) }
        }
    }
}

/// Knows every key and button that is down, and is the only one who may press one. Letting go happens once, at once, on whatever thread noticed the reason, and after it nothing can go down again.
final class HeldKeys: @unchecked Sendable {
    private let lock = NSLock(), sink: any WorldSink, keeper: (any KeyKeeping)?
    private var held: [WorldInput] = [], _end: WorldReport.End?, onClose: [@Sendable () -> Void] = []
    /// When everything was let go, on the clock of reflexNow.
    private(set) var closedAt = 0.0
    init(_ s: any WorldSink, keeper k: (any KeyKeeping)?) { sink = s; keeper = k }
    var end: WorldReport.End? { lock.withLock { _end } }
    var down: Set<WorldInput> { lock.withLock { Set(held) } }
    var keeping: (any KeyKeeping)? { keeper }

    @discardableResult func press(_ i: WorldInput) -> Bool {
        lock.withLock {
            guard _end == nil else { return false }; if held.contains(i) { return true }
            guard keeper?.note(i, down: true) ?? true else { return false }      // the keeper knows first, so a crash right after leaves nothing down
            held.append(i); sink.set(i, down: true, with: Set(held)); return true
        }
    }
    func release(_ i: WorldInput) { lock.withLock { drop(i) } }
    func releaseAll() { lock.withLock { held.reversed().forEach(drop) } }
    private func drop(_ i: WorldInput) { guard let n = held.firstIndex(of: i) else { return }; held.remove(at: n); sink.set(i, down: false, with: Set(held)); _ = keeper?.note(i, down: false) }
    func turn(_ dx: Int, _ dy: Int) -> Bool { lock.withLock { guard _end == nil else { return false }; if dx != 0 || dy != 0 { sink.turn(dx, dy) }; return true } }
    func drag(_ dx: Int, _ dy: Int) -> Bool { lock.withLock { guard _end == nil else { return false }; if dx != 0 || dy != 0 { sink.drag(dx, dy) }; return true } }
    func type(_ s: String) -> Bool { lock.withLock { guard _end == nil else { return false }; sink.type(s); return true } }

    /// The first reason counts. Every later one finds nothing left to do, and `first` says false.
    func close(_ why: WorldReport.End) { _ = first(why) }
    func first(_ why: WorldReport.End) -> Bool {
        let f = lock.withLock { () -> [@Sendable () -> Void]? in
            guard _end == nil else { return nil }
            _end = why; held.reversed().forEach(drop); closedAt = reflexNow(); defer { onClose = [] }; return onClose
        }
        f?.forEach { $0() }; return f != nil
    }
    func whenClosed(_ f: @escaping @Sendable () -> Void) { if lock.withLock({ if _end == nil { onClose.append(f); return false }; return true }) { f() } }
}

// MARK: The keeper
/// Someone outside this process who knows what is down.
protocol KeyKeeping: AnyObject, Sendable {
    /// False when the keeper is gone. Then nothing may go down.
    func note(_ i: WorldInput, down: Bool) -> Bool
    func beat()
    func finish()
}

/// A second, tiny process. A game never lets a key go by itself, so if Skyglide crashed with "forward" down the figure would walk on for ever.
/// The keeper reads what is down through a pipe. When the pipe ends, or Skyglide has not said a word for a while, it lets all of it go.
public final class KeyKeeper: KeyKeeping, @unchecked Sendable {
    public static let flag = "--let-keys-go"
    static let silence = 0.4
    private let lock = NSLock(), task = Process(), fd: Int32, pipe = Pipe(); private var gone = false
    /// Nil when it could not be started, and then nothing may be held.
    init?(pid: pid_t, window: CGWindowID, middle: CGPoint, program: URL? = Bundle.main.executableURL, onGone: @escaping @Sendable () -> Void) {
        guard let program else { return nil }
        let out = Pipe(); fd = pipe.fileHandleForWriting.fileDescriptor
        _ = fcntl(fd, F_SETNOSIGPIPE, 1); _ = fcntl(fd, F_SETFD, FD_CLOEXEC)      // no other child may keep this end open, or its end would never be seen
        task.executableURL = program; task.arguments = [Self.flag, "\(pid)", "\(window)", "\(Int(middle.x))", "\(Int(middle.y))"]
        task.qualityOfService = .userInteractive; task.standardInput = pipe; task.standardOutput = out; task.standardError = FileHandle.nullDevice; task.environment = [:]
        task.terminationHandler = { [weak self] _ in self.map { s in if !s.lock.withLock({ defer { s.gone = true }; return s.gone }) { onGone() } } }
        guard (try? task.run()) != nil else { return nil }
        var p = pollfd(fd: out.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0), c: UInt8 = 0
        guard poll(&p, 1, 3000) == 1, read(p.fd, &c, 1) == 1, c == 114 else { lock.withLock { gone = true }; task.terminate(); return nil }
    }
    private func send(_ s: String) -> Bool { lock.withLock { guard !gone else { return false }; let b = Array((s + "\n").utf8); return write(fd, b, b.count) == b.count } }
    static func name(_ i: WorldInput) -> String { switch i { case .key(let k): return "k\(k.code)"; case .button(let b): return "b\(b.rawValue)" } }
    func note(_ i: WorldInput, down: Bool) -> Bool { send((down ? "d " : "u ") + Self.name(i)) }
    func beat() { _ = send("b") }
    func finish() { _ = send("q"); lock.withLock { gone = true }; try? pipe.fileHandleForWriting.close() }

    /// The other side. Call it first in main: true means this process was the keeper and is done.
    public static func serve(_ args: [String] = CommandLine.arguments) -> Bool {
        guard args.count == 6, args[1] == flag, let pid = Int32(args[2]), pid > 1, let w = UInt32(args[3]), let x = Int(args[4]), let y = Int(args[5]) else { return args.contains(flag) }
        for s in [SIGINT, SIGTERM, SIGHUP, SIGPIPE] { signal(s, SIG_IGN) }      // whatever ends Skyglide must not end its keeper first. The end of the pipe does
        let sink = MacWorldSink(pid: pid, window: w, middle: CGPoint(x: x, y: y)); var held: [WorldInput] = [], rest = "", buffer = [UInt8](repeating: 0, count: 4096)
        func letGo() { guard !held.isEmpty else { return }; for i in held.reversed() { held.removeLast(); sink.set(i, down: false, with: Set(held)) }; usleep(300_000) }      // an event of a process that ends at once may come late or never
        pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0)
        var r: UInt8 = 114; write(1, &r, 1)
        while true {
            var p = pollfd(fd: 0, events: Int16(POLLIN), revents: 0)
            let n = poll(&p, 1, held.isEmpty ? 5000 : Int32(silence * 1000))
            if n == 0 { if !held.isEmpty { letGo(); return true }; if getppid() == 1 { return true }; continue }      // silent: Skyglide hangs. It will find its keeper gone
            if n < 0 { if errno == EINTR { continue }; letGo(); return true }
            let got = read(0, &buffer, buffer.count)
            guard got > 0 else { letGo(); return true }
            rest += String(decoding: buffer[0..<got], as: UTF8.self)
            while let e = rest.firstIndex(of: "\n") {
                let l = rest[..<e]; rest = String(rest[rest.index(after: e)...])
                if l == "q" { letGo(); return true }
                guard let i = l.count > 3 ? input(l.dropFirst(2)) : nil else { continue }
                if l.first == "d" { held.append(i) } else { held.removeAll { $0 == i } }
            }
        }
    }
    private static func input(_ s: Substring) -> WorldInput? {
        if s.first == "b" { return WorldButton(rawValue: String(s.dropFirst())).map { .button($0) } }
        return UInt16(s.dropFirst()).flatMap(WorldKey.init(code:)).map { .key($0) }
    }
}
