import CoreGraphics
import CoreText
@_spi(GlideSafety) import GlideKit
import GlideVoice
import XCTest
@testable import GlideActions
@testable import GlideBrain
@testable import GlideSafety

/// Draws with the origin at the top left, in points of a page 800 wide and 600 high.
struct Pen {
    let c: CGContext
    static let size = CGSize(width: 800, height: 600)
    static func rgb(_ hex: UInt32) -> CGColor { CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1) }
    func ground(_ k: UInt32) { box(CGRect(origin: .zero, size: Self.size), k) }
    func box(_ r: CGRect, _ k: UInt32) { c.setFillColor(Self.rgb(k)); c.fill(r) }
    func frame(_ r: CGRect, _ k: UInt32, _ w: CGFloat = 3) { c.setStrokeColor(Self.rgb(k)); c.stroke(r, width: w) }
    func disc(_ p: CGPoint, _ r: CGFloat, _ k: UInt32) { c.setFillColor(Self.rgb(k)); c.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)) }
    func line(_ p: [CGPoint], _ k: UInt32, _ w: CGFloat = 4) { guard p.count > 1 else { return }; c.setStrokeColor(Self.rgb(k)); c.setLineWidth(w); c.setLineJoin(.round); c.addLines(between: p); c.strokePath() }
    func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat = 20, _ k: UInt32 = 0x1c2733, middle: Bool = false) {
        let l = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.init(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, size, nil), .init(kCTForegroundColorAttributeName as String): Self.rgb(k)]))
        c.saveGState(); c.textMatrix = CGAffineTransform(scaleX: 1, y: -1); c.textPosition = CGPoint(x: middle ? x - CTLineGetTypographicBounds(l, nil, nil, nil) / 2 : x, y: y); CTLineDraw(l, c); c.restoreGState()
    }
    func button(_ r: CGRect, _ s: String) { box(r, 0x33475b); text(s, r.midX, r.midY + 7, 20, 0xffffff, middle: true) }
}
struct Dice { var r: UInt64; init(_ seed: Int) { r = UInt64(truncatingIfNeeded: seed) &* 6364136223846793005 &+ 1442695040888963407; for _ in 0..<4 { _ = unit() } }
    mutating func unit() -> Double { r = r &* 6364136223846793005 &+ 1442695040888963407; return Double(r >> 33) / Double(1 << 31) }
    mutating func from(_ a: Double, _ b: Double) -> Double { a + (b - a) * unit() }
    mutating func pick(_ n: Int) -> Int { min(n - 1, Int(unit() * Double(n))) }
    mutating func mixed<T>(_ a: [T]) -> [T] { var a = a; for i in a.indices.reversed() where i > 0 { a.swapAt(i, pick(i + 1)) }; return a }
}

/// One practice game. It knows nothing of who plays it: it gets the pointer and the keys, and paints itself. Times are milliseconds since the page opened.
class Cabinet: @unchecked Sendable {
    let title: String, rules: [String]; var dice: Dice, now = 0.0, began: Double?, over = false, note = "", reactions: [Double] = [], pointer = CGPoint(x: 400, y: 590), beeps: [Double] = []
    static let start = CGRect(x: 320, y: 480, width: 160, height: 50)
    init(_ t: String, _ r: [String], seed: Int) { title = t; rules = r; dice = Dice(seed) }
    /// 0 to 1000.
    var score: Int { 0 }
    var t: Double { began.map { now - $0 } ?? 0 }
    func begin() {}
    func tick(_ dt: Double) {}
    func paint(_ p: Pen) {}
    func down(_ p: CGPoint) {}
    func move(_ p: CGPoint) {}
    func up(_ p: CGPoint) {}
    func key(_ k: String, _ down: Bool) {}
    final func beep() { beeps.append(now) }

    final func advance(to n: Double) { let d = min(100, n - now); now = n; if began != nil, !over { tick(d) } }
    final func press(_ p: CGPoint) { pointer = p; if began == nil { if Self.start.contains(p) { began = now; begin() } } else if !over { down(p) } }
    final func drag(_ p: CGPoint) { pointer = p; if began != nil, !over { move(p) } }
    final func lift(_ p: CGPoint) { pointer = p; if began != nil, !over { up(p) } }
    final func type(_ k: String, _ d: Bool) { if began != nil, !over { key(k, d) } }
    final func draw(_ p: Pen) {
        if began == nil || over {
            p.ground(0xf3efe6); p.text(title, 400, 90, 40, middle: true)
            if over { p.text("Game over", 400, 260, 36, middle: true); p.text("Score \(score) of 1000", 400, 320, 24, middle: true); return }
            for (i, r) in rules.enumerated() { p.text(r, 80, 160 + CGFloat(i) * 38, 22) }
            p.button(Self.start, "Start")
        } else { paint(p) }
    }
}

/// A page that lies in memory only. It is looked at the way a window is: frames that come a little late, and only when something changed. Clicks and keys take as long as real ones.
final class Room: Surveying, ReflexSource, Camera, ReflexBody, SoundSource, Hands, @unchecked Sendable {
    let l = NSLock(), app = AppRef(name: "Arcade", bundleID: "local.arcade.page", pid: 4242), frame = CGRect(origin: .zero, size: Pen.size), game: Cabinet
    private var on: (@Sendable (ReflexFrame) -> Void)?, heard: (@Sendable (SoundPiece) -> Void)?, timer: DispatchSourceTimer?, zero = reflexNow(), mark: UInt64 = 0, sent = 0, id = 100, ticks = 0
    private var held: Set<String> = [], stopped = false, log: [String] = []
    static let window: CGWindowID = 7
    /// The way from the screen to the loop, as measured for a real window: about 12 ms.
    static let late = 12.0
    init(_ g: Cabinet) {
        game = g; let t = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "arcade", qos: .userInteractive)); t.schedule(deadline: .now(), repeating: .microseconds(16_667), leeway: .microseconds(500))
        t.setEventHandler { [weak self] in self?.turn() }; timer = t; t.resume()
    }
    func close() { l.withLock { timer?.cancel(); timer = nil; on = nil; heard = nil } }
    func lk<T>(_ f: () -> T) -> T { l.withLock { game.advance(to: reflexNow() - zero); return f() } }
    var trail: [String] { l.withLock { log } }
    private func wrote(_ s: String) { log.append("\(Int(game.now)) \(s)") }

    private static func canvas(_ k: CGFloat) -> CGContext {
        let c = CGContext(data: nil, width: Int(Pen.size.width * k), height: Int(Pen.size.height * k), bitsPerComponent: 8, bytesPerRow: Int(Pen.size.width * k) * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        c.translateBy(x: 0, y: CGFloat(c.height)); c.scaleBy(x: k, y: -k); return c
    }
    private let small = Room.canvas(1)
    private func turn() {
        let (f, to, ear, at, noise): (ReflexFrame, (@Sendable (ReflexFrame) -> Void)?, (@Sendable (SoundPiece) -> Void)?, Double, Bool) = lk {
            game.draw(Pen(c: small)); let shown = reflexNow(), d = small.data!, n = game.now
            return (ReflexFrame(width: small.width, height: small.height, shown: shown, arrived: shown + Self.late) { memcpy($0, d, self.small.width * self.small.height * 4) }, on, heard, shown, game.beeps.contains { n - $0 < 120 })
        }
        let m = f.mark(.init(x0: 0, y0: 0, x1: f.width, y1: f.height))
        if let to, l.withLock({ if m == mark, sent > 0 { return false }; mark = m; sent += 1; return true }) { DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + Self.late / 1000) { to(f) } }
        if let ear { let r = 48_000.0, n = 800; ear(SoundPiece(samples: (0..<n).map { noise ? Float(sin(Double($0) * 880 * 2 * .pi / r)) * 0.3 : 0 }, rate: r, at: at)) }
    }

    // MARK: Eyes
    func frontApp() async -> AppRef? { app }
    func app(named: String) async -> AppRef? { app }
    func look(at a: AppRef) async throws -> Snapshot { try await surveyed(at: a).0 }
    func surveyed(at a: AppRef) async throws -> (Snapshot, Survey?) {
        try? await Task.sleep(nanoseconds: 15_000_000)
        var s = Snapshot(app: app, window: game.title, elements: [], text: ""); s.address = "arcade.test/play"; return (s, Survey(window: frame, area: frame, useful: 0, hole: 1))
    }
    func freshID() -> Int { l.withLock { id += 1; return id } }
    var isAllowed: Bool { true }
    func take(pid: pid_t, frame: CGRect) async -> WindowPicture? {
        try? await Task.sleep(nanoseconds: 30_000_000)
        return lk { let c = Self.canvas(2); game.draw(Pen(c: c)); return c.makeImage().map { WindowPicture(image: $0, frame: self.frame, window: Self.window) } }
    }
    func window(pid: pid_t, frame: CGRect) -> CGWindowID? { Self.window }
    func start(pid: pid_t, window: CGWindowID, frame: CGRect, onFrame: @escaping @Sendable (ReflexFrame) -> Void, onEnd: @escaping @Sendable () -> Void) async -> Bool { try? await Task.sleep(nanoseconds: 60_000_000); l.withLock { on = onFrame; sent = 0 }; return true }
    func start(pid: pid_t, window: CGWindowID, onSound: @escaping @Sendable (SoundPiece) -> Void, onEnd: @escaping @Sendable () -> Void) async -> Bool { l.withLock { heard = onSound }; return true }
    func stop() async { l.withLock { on = nil } }

    // MARK: Hands
    func place(of window: CGWindowID, pid: pid_t) -> CGRect? { frame }
    func under(_ p: CGPoint, pid: pid_t, page: CGRect) -> ReflexUnder { .nothing }
    func focused(pid: pid_t, window: CGRect) -> ReflexUnder { .nothing }
    var front: pid_t? { app.pid }
    private func nap(_ ms: Double) async { try? await Task.sleep(nanoseconds: UInt64(ms * 1e6)) }
    func click(_ p: CGPoint) async { lk { game.drag(p) }; await nap(8); lk { wrote("click \(Int(p.x)),\(Int(p.y))"); game.press(p) }; await nap(12); lk { game.lift(p) } }
    func way(_ p: [CGPoint]) async {
        guard let a = p.first, let z = p.last else { return }
        lk { game.drag(a) }; await nap(10); lk { wrote("drag \(Int(a.x)),\(Int(a.y)) to \(Int(z.x)),\(Int(z.y)) over \(p.count) places"); game.press(a) }; await nap(12)
        for (a, b) in zip(p, p.dropFirst()) { let n = max(1, Int(hypot(b.x - a.x, b.y - a.y) / 12)); for i in 1...n { let k = CGFloat(i) / CGFloat(n); lk { game.drag(CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)) }; await nap(4) } }
        await nap(10); lk { game.lift(z) }
    }
    func type(_ k: String, _ s: Double) async { set(k, true); await nap(s * 1000); set(k, false) }
    func set(_ k: String, _ d: Bool) { lk { guard d ? held.insert(k).inserted : held.remove(k) != nil else { return }; wrote("\(d ? "down" : "up") \(k)"); game.type(k, d) } }
    func isDown(_ k: String) -> Bool { l.withLock { held.contains(k) } }
    func press(_ a: AuthorizedAction, window: CGWindowID, behind: Bool) async throws -> ActionResult { try await perform(a) }
    func bringForward(_ a: AuthorizedAction) async throws -> ActionResult? { nil }
    func hold(_ a: AuthorizedAction, seconds: Double) async throws -> ActionResult { if case .key(let k) = a.action { await type(k, seconds) }; return ActionResult(ok: true, summary: "", canUndo: false) }
    func lead(_ a: AuthorizedAction, to p: CGPoint, last: CGPoint?) async throws -> ActionResult { lk { game.drag(p) }; return ActionResult(ok: true, summary: "Followed it", canUndo: false) }
    func target(of action: Action, in snapshot: Snapshot?) async -> CGRect? { nil }
    func undoLast() async throws -> ActionResult { ActionResult(ok: false, summary: "", canUndo: false) }
    func perform(_ a: AuthorizedAction) async throws -> ActionResult {
        switch a.action {
        case .press(let e): guard let f = a.snapshot?.elements.first(where: { $0.id == e })?.frame else { throw GlideError.notFound("e\(e)") }; await click(CGPoint(x: f.midX, y: f.midY))
        case .drag(let p, let q, _): if p == q { await click(p) } else { await way([p, q]) }
        case .point(let t):
            let p = t.path.map(\.at); guard let a = p.first else { throw GlideError.unsupported("no place") }
            switch t.kind { case .drag: await way(p); case .hover: lk { game.drag(a) }; default: await click(a) }
        case .key(let k): await type(k, 0.012)
        default: throw GlideError.unsupported("Not in this page")
        }
        return ActionResult(ok: true, summary: "did it", canUndo: false)
    }
}

/// Counts what is asked of a model. It hides the guesses made while a user still talks, which do not happen here.
final class Counted: ModelProvider, @unchecked Sendable {
    let inner: ModelProvider, l = NSLock(); private(set) var turns = 0
    static let l0 = NSLock(); static var all = 0
    init(_ m: ModelProvider) { inner = m }
    var name: String { inner.name }
    var session: Int { inner.session }
    func start(instructions: String) async throws { try await inner.start(instructions: instructions) }
    func turn(_ text: String) -> AsyncStream<ModelEvent> { turn(text, picture: nil) }
    func turn(_ text: String, picture: Sight?) -> AsyncStream<ModelEvent> { l.withLock { turns += 1 }; Self.l0.withLock { Self.all += 1 }; return inner.turn(text, picture: picture) }
    func interrupt() async { await inner.interrupt() }
    func stop() async { await inner.stop() }
    func forgetPictures() async { await inner.forgetPictures() }
}
@MainActor private final class Nobody: StatePresenter { nonisolated init() {}; func show(_ s: GlideState) {}; func point(at rect: CGRect?) {}; func mark(_ m: [ScreenMark]) {}; func clearMarks() {}; func celebrate(steps: Int, seconds: Double) {} }
final class Yes: ApprovalPresenter, @unchecked Sendable { let l = NSLock(); private(set) var cards: [String] = []; func ask(_ c: ApprovalCard) async -> Bool { l.withLock { cards.append(c.title) }; return true } }
private struct NoFact: ContextSource { func facts(for request: String, limit: Int) async -> String { "" } }
private final class Later: @unchecked Sendable { weak var gate: Gate? }

/// Everything of Skyglide that plays, with its real gate, around one page in memory.
struct Player {
    let room: Room, gate: Gate, yes = Yes(), stop = StopSignal(), reflex: ReflexRunner, eyes: PictureEyes
    init(_ g: Cabinet) throws {
        let r = Room(g), box = Later(); room = r
        let eyes = PictureEyes(ax: r, camera: r, mayPicture: { box.gate?.mayPicture($0) == true }, under: { _, _ in .init() }); self.eyes = eyes
        gate = Gate(presenter: yes, eyes: eyes, stop: stop); box.gate = gate; try gate.policy.set(.allow, for: r.app.bundleID)
        reflex = ReflexRunner(ax: r, gate: gate, stop: stop, camera: r, still: r, body: r, mayPicture: { box.gate?.mayPicture($0) == true }, windows: { _ in [.init(id: Room.window, bounds: r.frame)] })
        reflex.ear = Ear(source: r, reader: { p, _, _ in for await _ in p {} }, isBusy: { false })
    }
    static let ask = "Play this game and win it. Read its rules first."
    /// The rules by hand, for tuning without a model. `Start` is pressed first.
    func rules(_ line: String, start: Bool = true) async throws -> ReflexReport {
        if start { await room.click(CGPoint(x: Cabinet.start.midX, y: Cabinet.start.midY)); try await Task.sleep(nanoseconds: 60_000_000) }
        let s = try await room.look(at: room.app)
        return await reflex.run(try ReflexPlan(line), app: room.app, snapshot: s, request: Request(text: Self.ask, origin: .typed), live: { true }, show: { _ in true })
    }
    /// The whole agent: the model reads the page and decides.
    func play(_ m: (fast: Counted, strong: Counted, sharp: Counted), seconds: Double, trace: @escaping @Sendable (String) -> Void = { _ in }) async throws -> AgentOutcome {
        let a = agent(m); a.onTrace = trace
        let end = Task { [room, stop] in let t = reflexNow(); while !Task.isCancelled, reflexNow() - t < seconds * 1000, !room.lk({ room.game.over }) { try? await Task.sleep(nanoseconds: 100_000_000) }; if !Task.isCancelled { try? await Task.sleep(nanoseconds: 500_000_000); stop.stop() } }
        defer { end.cancel() }
        return await a.handle(Request(text: Self.ask, origin: .typed))
    }
    func agent(_ m: (fast: Counted, strong: Counted, sharp: Counted)) -> GlideAgent {
        let a = GlideAgent(eyes: GuardedEyes(eyes, gate: gate), hands: GuardedHands(room, gate: gate), gate: gate, presenter: Nobody(), lane: FastInstantLane(), context: NoFact(), stop: stop, fast: m.fast, strong: m.strong,
                           routines: RoutineStore(file: FileManager.default.temporaryDirectory.appendingPathComponent("arcade-\(UUID().uuidString)/r.json")), seer: m.sharp)
        a.reflex = reflex; return a
    }
}
