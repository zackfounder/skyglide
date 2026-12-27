import CoreGraphics
@_spi(GlideSafety) import GlideKit
import XCTest
@testable import GlideActions
@testable import GlideBrain
@testable import GlideSafety

/// A small 3D world drawn in memory: a yard with patterned walls, a tree to walk to, rocks, and sometimes a step to jump over. No window, no key and no mouse of the user is involved.
private final class Yard: Surveying, ReflexSource, Camera, WorldBody, WorldGate, WorldSink, KeyKeeping, @unchecked Sendable {
    struct Block { let x: ClosedRange<Double>, z: ClosedRange<Double>, y: ClosedRange<Double>, c: (Int, Int, Int) }
    let l = NSLock(), app = AppRef(name: "java", bundleID: "", pid: 77), frame = CGRect(x: 0, y: 0, width: 800, height: 450), tree: CGPoint, blocks: [Block], sensitivity: Double
    var x = 0.0, z = 0.0, y = 0.0, vy = 0.0, yaw: Double, down: Set<WorldInput> = [], on: (@Sendable (ReflexFrame) -> Void)?, timer: DispatchSourceTimer?, walked = 0.0, last = reflexNow()
    static let w = 192, h = 108, fov = 100 * Double.pi / 180
    init(seed: Int, step: Bool) {
        var r = UInt64(seed) &* 6364136223846793005 &+ 1442695040888963407; func rnd(_ a: Double, _ b: Double) -> Double { r = r &* 6364136223846793005 &+ 1442695040888963407; return a + (b - a) * Double(r >> 33) / Double(1 << 31) }
        let a = rnd(-.pi, .pi), d = rnd(8, 15), t = CGPoint(x: sin(a) * d, y: cos(a) * d); tree = t; yaw = a + rnd(-2.4, 2.4); sensitivity = rnd(0.0015, 0.006)
        var b = [Block(x: t.x - 0.5...t.x + 0.5, z: t.y - 0.5...t.y + 0.5, y: 0...3, c: (110, 78, 44)), Block(x: t.x - 1.5...t.x + 1.5, z: t.y - 1.5...t.y + 1.5, y: 3...5, c: (52, 140, 48))]
        for _ in 0..<3 { let q = a + (rnd(0, 1) < 0.5 ? -1 : 1) * rnd(0.6, 2.6), e = rnd(6, 14); b.append(Block(x: sin(q) * e - 1...sin(q) * e + 1, z: cos(q) * e - 1...cos(q) * e + 1, y: 0...2, c: (120, 120, 125))) }
        if step { let e = d * 0.45, mx = sin(a) * e, mz = cos(a) * e; b.append(Block(x: mx - 1...mx + 1, z: mz - 1...mz + 1, y: 0...1, c: (150, 120, 80))) }
        blocks = b
    }
    func lk<T>(_ f: () -> T) -> T { l.withLock(f) }
    var distance: Double { lk { hypot(tree.x - x, tree.y - z) } }
    /// Where the tree is in the picture, as a perfect eye would say it.
    func truth() -> (share: CGPoint, distance: Double)? {
        lk { let dx = tree.x - x, dz = tree.y - z, d = hypot(dx, dz); var a = atan2(dx, dz) - yaw; while a > .pi { a -= 2 * .pi }; while a < -.pi { a += 2 * .pi }
            guard abs(a) < Self.fov / 2 * 0.92 else { return nil }; return (CGPoint(x: 0.5 + tan(a) / (2 * tan(Self.fov / 2)), y: 0.5), d) }
    }
    private func move() {
        l.withLock {
            let t = reflexNow(), dt = min(0.1, (t - last) / 1000); last = t
            let f = (down.contains(.key(.forward)) ? 1.0 : 0) - (down.contains(.key(.back)) ? 1.0 : 0), floor = blocks.filter { $0.y.upperBound <= 1 && $0.x.contains(x) && $0.z.contains(z) }.isEmpty ? 0.0 : 1.0
            if down.contains(.key(.jump)), y <= floor + 0.001, vy <= 0 { vy = 8.4 }
            y += vy * dt; vy -= 28 * dt; if y <= floor { y = floor; vy = 0 }
            let s = 4.3 * f * dt, nx = x + sin(yaw) * s, nz = z + cos(yaw) * s
            func free(_ a: Double, _ b: Double) -> Bool { abs(a) < 19 && abs(b) < 19 && !blocks.contains { k in k.y.lowerBound < y + 1.8 && k.y.upperBound > y + 0.01 && a > k.x.lowerBound - 0.3 && a < k.x.upperBound + 0.3 && b > k.z.lowerBound - 0.3 && b < k.z.upperBound + 0.3 } }
            if free(nx, z) { walked += abs(nx - x); x = nx }; if free(x, nz) { walked += abs(nz - z); z = nz }
        }
    }
    static func grain(_ a: Int, _ b: Int) -> Int { var h = UInt32(truncatingIfNeeded: a &* 374761393 &+ b &* 668265263); h = (h ^ (h >> 13)) &* 1274126177; return Int((h >> 16) & 63) }
    func paint() -> ReflexFrame {
        let (px, pz, eye, a0) = lk { (x, z, y + 1.62, yaw) }, w = Self.w, h = Self.h, f = Double(w) / (2 * tan(Self.fov / 2))
        return ReflexFrame(width: w, height: h, shown: reflexNow()) { p in
            for c in 0..<w {
                let u = (Double(c) + 0.5 - Double(w) / 2) / f, dx = sin(a0) + cos(a0) * u, dz = cos(a0) - sin(a0) * u
                for r in 0..<h { let i = (r * w + c) * 4, sky = r < h / 2; p[i] = sky ? 225 : 70; p[i + 1] = sky ? 180 : UInt8(125 + r / 8); p[i + 2] = sky ? 130 : 90; p[i + 3] = 255 }
                let all = [Block(x: -20...20, z: -20...20, y: 0...4, c: (140, 105, 95))] + blocks; var hits: [(Double, Block, Bool)] = []
                for (n, b) in all.enumerated() {
                    let t1 = (b.x.lowerBound - px) / dx, t2 = (b.x.upperBound - px) / dx, t3 = (b.z.lowerBound - pz) / dz, t4 = (b.z.upperBound - pz) / dz, near = max(min(t1, t2), min(t3, t4)), far = min(max(t1, t2), max(t3, t4))
                    if n == 0 { hits.append((far, b, max(t1, t2) < max(t3, t4))) } else if near < far, near > 0.05 { hits.append((near, b, min(t1, t2) > min(t3, t4))) }
                }
                for (t, b, side) in hits.sorted(by: { $0.0 > $1.0 }) {
                    let top = max(0, Int(Double(h) / 2 - (b.y.upperBound - eye) / t * f)), low = min(h, Int(Double(h) / 2 - (b.y.lowerBound - eye) / t * f)); guard top < low else { continue }
                    let along = Int(((side ? pz + dz * t : px + dx * t) * 2).rounded(.down)), dark = side ? 10 : 0
                    for r in top..<low { let up = Int(((eye + (Double(h) / 2 - Double(r)) / f * t) * 2).rounded(.down)), g = Self.grain(along, up) / 3 + (Self.grain(along >> 3, (up >> 2) + 7) - 32) - 10 - dark, i = (r * w + c) * 4; p[i] = UInt8(max(0, min(255, b.c.2 + g))); p[i + 1] = UInt8(max(0, min(255, b.c.1 + g))); p[i + 2] = UInt8(max(0, min(255, b.c.0 + g))) }
                }
            }
        }
    }
    func frontApp() async -> AppRef? { app }
    func app(named: String) async -> AppRef? { app }
    func look(at a: AppRef) async throws -> Snapshot { Snapshot(app: a, window: "Minecraft 26.1 - Singleplayer", elements: [], text: "", takenAt: Date()) }
    func surveyed(at a: AppRef) async throws -> (Snapshot, Survey?) { var v = Survey(window: frame); v.window = frame; v.area = frame; return (try await look(at: a), v) }
    func freshID() -> Int { 1 }
    var isAllowed: Bool { true }
    func take(pid: pid_t, frame: CGRect) async -> WindowPicture? { nil }
    func start(pid: pid_t, window: CGWindowID, frame: CGRect, onFrame: @escaping @Sendable (ReflexFrame) -> Void, onEnd: @escaping @Sendable () -> Void) async -> Bool {
        lk { on = onFrame; last = reflexNow() }; let t = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "yard", qos: .userInitiated)); t.schedule(deadline: .now(), repeating: .milliseconds(34))
        t.setEventHandler { [weak self] in guard let self else { return }; self.move(); let f = self.paint(); self.lk { self.on }?(f) }; t.resume(); lk { timer = t }; return true
    }
    func stop() async { lk { timer?.cancel(); timer = nil; on = nil } }
    func place(of w: CGWindowID, pid: pid_t) -> CGRect? { frame }
    var front: pid_t? { app.pid }
    func bringForward(_ a: AuthorizedAction) async throws -> ActionResult? { nil }
    func under(_ p: CGPoint, pid: pid_t, page: CGRect) -> ReflexUnder { .nothing }
    func focused(pid: pid_t, window: CGRect) -> ReflexUnder { .nothing }
    func stroke(_ p: [CGPoint], _ a: AuthorizedAction) async throws -> ActionResult { ActionResult(ok: true, summary: "", canUndo: false) }
    func sink(pid: pid_t, window: CGWindowID, frame: CGRect) -> any WorldSink { self }
    func keeper(pid: pid_t, window: CGWindowID, frame: CGRect, onGone: @escaping @Sendable () -> Void) -> (any KeyKeeping)? { self }
    func hand() -> (moves: UInt32, presses: UInt32) { (0, 0) }
    func set(_ i: WorldInput, down d: Bool, with held: Set<WorldInput>) { lk { if d { down.insert(i) } else { down.remove(i) } } }
    func turn(_ dx: Int, _ dy: Int) { lk { yaw += Double(dx) * sensitivity } }
    func type(_ s: String) {}
    func note(_ i: WorldInput, down: Bool) -> Bool { true }
    func beat() {}
    func finish() {}
    func begin(_ plan: WorldPlan, app: AppRef, snapshot: Snapshot, window: UInt32, request: Request) async -> Result<WorldPass, WorldProblem> { .success(WorldPass(app: app, requestID: request.id, window: window, place: .own, plan: plan)) }
    func still(_ s: Snapshot, _ pass: WorldPass) -> String? { nil }
    func leave(for i: Int, under: [ScreenElement], isSecret: Bool, _ pass: WorldPass) -> Result<AuthorizedAction, WorldProblem> { .success(AuthorizedAction(action: .switchTo("x"), app: pass.app, snapshot: nil, requestID: pass.requestID, approvedByUser: false)) }
    func end(_ pass: WorldPass, _ line: String) {}
    func run(_ line: String, _ scout: (any WorldScout)?) async throws -> WorldReport {
        let r = WorldRunner(ax: self, gate: self, stop: StopSignal(), camera: self, still: self, body: self, scout: scout, mayPicture: { _ in true }, windows: { [frame] _ in [.init(id: 7, bounds: frame)] }, read: { _, _, _ in [] })
        return await r.run(try WorldPlan(line), app: app, snapshot: try await look(at: app), request: Request(text: "walk to the tree", origin: .typed), live: { true }, show: { _ in true })
    }
}
/// Answers like the model: right on average, a little off, and late.
private final class SlowEye: WorldScout, @unchecked Sendable {
    let yard: Yard, delay: Double, off: Double; var asked = 0; init(_ y: Yard, delay: Double, off: Double) { yard = y; self.delay = delay; self.off = off }
    func see(_ what: String, _ p: Sight) async -> WorldAdvice? {
        let t = yard.truth(); asked += 1; try? await Task.sleep(nanoseconds: UInt64(delay * 1e9)); guard let t else { return .turn(45) }
        return t.distance < 2.2 ? .there : .at(CGPoint(x: min(1, max(0, t.share.x + .random(in: -off...off))), y: t.share.y), t.distance > 10 ? .far : t.distance > 4 ? .mid : .near)
    }
}
private final class Watched: WorldScout, @unchecked Sendable {
    let inner: any WorldScout, yard: Yard, l = NSLock(); var ms: [Double] = [], off: [Double] = [], bad = 0; init(_ i: any WorldScout, _ y: Yard) { inner = i; yard = y }
    func see(_ what: String, _ p: Sight) async -> WorldAdvice? {
        let t0 = reflexNow(), t = yard.truth(), a = await inner.see(what, p), d = reflexNow() - t0; l.withLock { ms.append(d); if a == nil { bad += 1 }; if case .at(let q, _)? = a, let t { off.append(abs(q.x - t.share.x)) } }; return a
    }
}

final class WorldSceneTests: XCTestCase {
    private func middle(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.sorted()[v.count / 2] }

    func testWalkingToATreeWithAnEyeThatIsLate() async throws {
        for (delay, off) in [(1.0, 0.02), (2.5, 0.03)] {
            var ok = 0, secs: [Double] = [], said: [String] = []; let n = 12
            for k in 0..<(n / 4) {
                try await withThrowingTaskGroup(of: (Bool, Double, String).self) { g in
                    for i in 0..<4 { g.addTask { let y = Yard(seed: k * 4 + i + 1, step: i % 2 == 1), r = try await y.run("reach \"the tree\" 60s", SlowEye(y, delay: delay, off: off)); XCTAssertTrue(y.lk { y.down.isEmpty }); return (y.distance < 3, r.seconds, r.line()) } }
                    for try await (a, s, w) in g { if a { ok += 1; secs.append(s) } else { said.append(w) } }
                }
            }
            print("WORLD reach, answers after \(delay) s: \(ok) of \(n), middle \(String(format: "%.1f", middle(secs))) s, else \(said)"); XCTAssertGreaterThanOrEqual(ok, n * 3 / 4)
        }
    }
    func testDriftOverManyTurns() async throws {
        var off: [Double] = []
        for s in 1...3 { let y = Yard(seed: s, step: false), a = y.yaw, r = try await y.run(Array(repeating: "turn right 90; turn left 90", count: 5).joined(separator: ";"), nil); XCTAssertEqual(r.end, .done); off.append(abs(y.yaw - a) * 180 / .pi) }
        var one: [Double] = []; for s in 4...7 { let y = Yard(seed: s, step: false), a = y.yaw; _ = try await y.run("turn right 90", nil); one.append((y.yaw - a) * 180 / .pi - 90) }
        print("WORLD drift after ten quarter turns, degrees: \(off.map { String(format: "%.2f", $0) }), one quarter turn off by \(one.map { String(format: "%.1f", $0) })"); XCTAssertLessThan(off.max()!, 3); XCTAssertLessThan(one.map(abs).max()!, 15)
    }
    /// The real picture model, only when asked for: WORLD_LIVE=1. The pictures are of the made up yard.
    func testLiveModel() async throws {
        guard ProcessInfo.processInfo.environment["WORLD_LIVE"] == "1" else { throw XCTSkip("needs WORLD_LIVE=1") }
        let m = ClaudeProvider.sharp(); var ok = 0; let n = 4
        for i in 1...n {
            let y = Yard(seed: 20 + i, step: false), e = Watched(PictureScout(m), y), r = try await y.run("reach \"the tree with the brown trunk and green top\" 60s", e); if y.distance < 3 { ok += 1 }
            print("WORLD LIVE \(i): \(r.line()), \(String(format: "%.1f", y.distance)) blocks away, \(String(format: "%.0f", r.seconds)) s, answers ms \(e.ms.map { Int($0) }), off \(e.off.map { String(format: "%.3f", $0) }), unread \(e.bad)")
        }
        print("WORLD LIVE reached \(ok) of \(n)"); await m.stop()
    }

    // MARK: Building, checked block by block
    private struct P: Hashable { let x: Int, y: Int, z: Int }
    private static let soft: Set<String> = ["air", "short_grass", "water", "snow"]
    /// Does what the game's own commands do, for the few that are used.
    private func play(_ all: [String], _ w: inout [P: String]) -> Int {
        var changed = 0
        for c in all where !c.hasPrefix("/tp") {
            let a = c.split(separator: " ").map(String.init), fill = a[0] == "/fill", v = a[1...(fill ? 6 : 3)].map { Int($0.dropFirst())! }, q = fill ? Array(v[3...5]) : v, rest = Array(a[(fill ? 7 : 4)...])
            for x in v[0]...q[0] { for y in v[1]...q[1] { for z in v[2]...q[2] {
                let p = P(x: x, y: y, z: z), old = w[p] ?? "air", may = rest[1] == "keep" ? old == "air" : rest[2] == "#minecraft:replaceable" ? Self.soft.contains(old) : rest[2] == "#minecraft:dirt" ? ["dirt", "coarse_dirt"].contains(old) : old == rest[2]
                if may { let n = String(rest[0].prefix { $0 != "[" }); if n != old { changed += 1 }; w[p] = n == "air" ? nil : rest[0] }
            } } }
        }
        return changed
    }
    private func ground(_ seed: Int) -> [P: String] { var w: [P: String] = [:]; for x in -45...45 { for z in -5...48 { w[P(x: x, y: -1, z: z)] = Yard.grain(x + seed, z) < 6 ? "sand" : "grass_block"; w[P(x: x, y: -2, z: z)] = "dirt"; if Yard.grain(z, x + seed) < 12 { w[P(x: x, y: 0, z: z)] = "short_grass" } } }; return w }

    func testEveryPlanIsAllowedAndBuildsWhatItSays() throws {
        let words = ["small", "", "big"].flatMap { s in ["house", "tower", "wall", "bridge", "pyramid", "pen", "platform"].flatMap { k in ["", "stone", "birch"].map { "build me a \(s) \($0) \(k)" } } } + ["construis-moi une petite maison ici", "a wall 40 long 24 high", "tower 24 high"]
        var most = 0
        for t in words {
            let b = try XCTUnwrap(Blueprint(t), t), r = Request(text: "build " + t, origin: .typed); most = max(most, b.commands.count)
            XCTAssertNil(WorldCommands.problem(b.commands, r).map { $0.0 }, t); XCTAssertNoThrow(try WorldPlan(b.commands.map { .command($0) }).check(), "\(t) \(b.commands.count)")
            // Something the user built, right in the way, stays as it is.
            let theirs = (0..<40).map { P(x: Yard.grain($0, 1) % 13 - 6, y: Yard.grain($0, 2) % 4, z: 3 + Yard.grain($0, 3) % 12) }
            var w = ground(3); for p in theirs { w[p] = "diamond_block" }; let before = w; let n = play(b.commands, &w); XCTAssertGreaterThan(n, 10, t)
            for p in theirs { XCTAssertEqual(w[p], "diamond_block", t) }
            for x in -1...1 { for z in -1...1 { for y in -2...3 { let p = P(x: x, y: y, z: z); XCTAssertEqual(w[p], before[p], "\(t): the player's place") } } }
            for (p, o) in before where !Self.soft.contains(o) && !["grass_block", "dirt", "sand"].contains(o) { XCTAssertEqual(w[p], o) }
        }
        print("WORLD plans: \(words.count), at most \(most) commands")
    }
    func testAHouseIsClosedAndHasADoor() throws {
        for t in ["small house", "house", "big stone house", "small tower", "tower 20 high"] {
            let b = try XCTUnwrap(Blueprint(t)); var w = ground(5); _ = play(b.commands, &w); let z0 = 3, inside = P(x: b.kind == .tower ? 1 : 0, y: 0, z: z0 + 2)
            func open(_ p: P) -> Bool { let v = w[p] ?? "air"; return Self.soft.contains(v) || v.hasPrefix("lantern") || v.hasPrefix("ladder") }
            XCTAssertTrue(open(inside), t); XCTAssertTrue(w[P(x: 0, y: 0, z: z0)]?.contains("half=lower") == true); XCTAssertTrue(w[P(x: 0, y: 1, z: z0)]?.contains("half=upper") == true); XCTAssertTrue(open(P(x: 0, y: 0, z: z0 + 1)) && open(P(x: 0, y: 1, z: z0 + 1)), "\(t): the way in is free"); XCTAssertTrue(open(P(x: 0, y: 0, z: z0 - 1)))
            var seen: Set<P> = [inside], todo = [inside], out = false
            while let p = todo.popLast() { if p.z < z0 - 2 || p.y > 40 || seen.count > 6_000 { out = true; break }; for (a, c, d) in [(1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)] { let q = P(x: p.x + a, y: p.y + c, z: p.z + d); if open(q), seen.insert(q).inserted { todo.append(q) } } }
            if b.kind == .house { XCTAssertFalse(out, "\(t) has a hole"); XCTAssertGreaterThan(seen.count, b.wide * b.deep) } else { XCTAssertTrue(out, "a tower has a way up to its top"); XCTAssertTrue(w[P(x: 0, y: b.high, z: z0 + b.deep - 2)]?.hasPrefix("ladder") == true) }
        }
    }
}
