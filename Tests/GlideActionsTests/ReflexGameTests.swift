import CoreGraphics
import GlideKit
import XCTest
@testable import GlideActions

/// Paddles, runners, gaps and snakes, on painted frames.
final class ReflexGameTests: XCTestCase {
    private func problem(_ s: String) -> String { do { _ = try ReflexPlan(s); return "accepted" } catch { return (error as! ReflexProblem).text } }
    /// A snake game is not cut off after two minutes. Everything else is.
    func testASnakeMayGoOnUntilItsEnd() throws {
        for t in ["900s; 6000 presses", "120s; 300 presses"] { let p = try ReflexPlan(t + "; when red nears green then steer"); XCTAssertEqual(p.seconds, 900); XCTAssertEqual(p.presses, 6_000); XCTAssertTrue(p.isWithinLimits) }
        XCTAssertEqual(try ReflexPlan("30s; 40 presses; when red nears green then steer").seconds, 30, "as long as was asked")
        for t in ["900s; 40 presses; when red then click", "30s; 1801 presses; when red then click", "121s; 40 presses; when red nears green then steer; when red then click", "901s; 40 presses; when red nears green then steer"] { XCTAssertThrowsError(try ReflexPlan(t), t) }
        XCTAssertFalse(ReflexPlan(seconds: 900, presses: 40, rules: [.init(.change, .key("space"))]).isWithinLimits)
    }
    func testTheNewWords() throws {
        let p = try ReflexPlan("9s; 9 presses; when red nears blue then catch left right; when green nears blue then key space; when no brown in 40,80,50,90 then key up; when red nears green then steer")
        XCTAssertEqual(p.rules[0].act, .catching("left", "right")); XCTAssertEqual(p.rules[1].act, .key("space")); XCTAssertEqual(p.rules[2].what, .gone(.init(.named(.brown)))); XCTAssertEqual(p.rules[3].act, .steer)
        XCTAssertEqual(p.keysUsed, ["left", "right", "up", "down", "space"])
        for (l, w) in [("when red then catch left right", "who is who"), ("when red then steer", "who is who"), ("when red nears blue then catch left up", "opposite keys"), ("when no red then click", "has no place"), ("when no then key a", "I do not know"), ("when red nears blue then drag to page", "goes with dodge"), ("when no red in 0,0,9,9 then key return", "not allowed")] { XCTAssertTrue(problem("9s; 9 presses; " + l).contains(w), "\(l): \(problem("9s; 9 presses; " + l))") }
    }
    private func see(_ line: String, _ frames: [ReflexFrame], _ areas: [ReflexPlan.Area: CGRect] = [:]) async throws -> ReflexSeen {
        let s = LocalPerception(read: { _, _ in [] }); s.begin(try setting(line, areas), frames[0]); var out = ReflexSeen(rules: [], endings: []); for f in frames { out = await s.see(f) }; return out
    }
    func testCatchGoesToWhereTheBallWillLand() async throws {
        func key(_ x: Double, _ dx: Double, me: Double, up: Bool = false) async throws -> String? {
            try await see("9s; 9 presses; when red nears blue then catch left right", (0..<20).map { i in var p = Paint(); p.shapes = [(.circle, CGRect(x: x + Double(i) * dx, y: 150 + Double(up ? -i : i) * 5, width: 24, height: 24), 0xD93A34), (.rect, CGRect(x: me, y: 560, width: 110, height: 16), 0x2F6FDE)]; return p.frame(1000 + Double(i) * 16.667) }).rules[0].first?.key
        }
        var k = try await key(200, 0, me: 500); XCTAssertEqual(k, "left"); k = try await key(600, 0, me: 100); XCTAssertEqual(k, "right"); k = try await key(330, 0, me: 290); XCTAssertNil(k, "already there")
        k = try await key(500, 6, me: 600); XCTAssertEqual(k, "left", "it bounces off the right side"); k = try await key(200, 0, me: 500, up: true); XCTAssertNil(k, "it goes away")
    }
    func testJumpsInTimeAndNotBefore() async throws {
        func fires(_ x: Double, y: Double = 460) async throws -> Bool {
            try await !see("9s; 9 presses; when green nears blue then key space", (0..<8).map { i in var p = Paint(); p.shapes = [(.rect, CGRect(x: x - Double(i) * 6, y: y, width: 24, height: 50), 0x22A55B), (.rect, CGRect(x: 100, y: 450, width: 40, height: 60), 0x2F6FDE)]; return p.frame(1000 + Double(i) * 16.667) }).rules[0].isEmpty
        }
        // 360 points a second: a third of a second is about 120.
        var f = try await fires(260); XCTAssertTrue(f); f = try await fires(500); XCTAssertFalse(f, "too far"); f = try await fires(260, y: 200); XCTAssertFalse(f, "another lane")
    }
    func testAGapIsSeen() async throws {
        func fires(_ hole: Bool) async throws -> Bool { var p = Paint(); p.shapes = [(.rect, CGRect(x: 0, y: 500, width: hole ? 300 : 760, height: 60), 0x8B5A2B)]; return try await !see("9s; 9 presses; when no brown in e1 then key space", [p.frame()], [.element(1): CGRect(x: 0.45, y: 0.84, width: 0.07, height: 0.08)]).rules[0].isEmpty }
        var f = try await fires(true); XCTAssertTrue(f); f = try await fires(false); XCTAssertFalse(f)
    }
    /// A whole game on painted frames, 60 a second, the snake one cell every 100 ms, each key 30 ms late.
    func testSteersASnake() async throws {
        var lengths: [Int] = []
        for seed in 1...1 {
            let n = 15, k = 20.0; var body = [7 * n + 4, 7 * n + 3, 7 * n + 2], way = 0, food = 7 * n + 10, d = UInt64(seed), late: [(Double, Int)] = [], dead = false, turned = false
            func drop() { repeat { d = d &* 6364136223846793005 &+ 1442695040888963407; food = Int(d >> 33) % (n * n) } while body.contains(food) }
            func frame(_ t: Double) -> ReflexFrame { var p = Paint(w: 420, h: 360, ground: 0x222222); p.shapes = [(.rect, CGRect(x: 60, y: 30, width: k * 15, height: k * 15), 0xF1EFE4), (.rect, CGRect(x: 60 + Double(food % n) * k + 4, y: 30 + Double(food / n) * k + 4, width: k - 8, height: k - 8), 0xD93A34)] + body.map { (.rect, CGRect(x: 60 + Double($0 % n) * k + 1, y: 30 + Double($0 / n) * k + 1, width: k - 2, height: k - 2), 0x22A55B) }; return p.frame(t) }
            let s = LocalPerception(read: { _, _ in [] }); s.begin(try setting("99s; 300 presses; when red nears green in e1 then steer", [.element(1): CGRect(x: 60.0 / 420, y: 30.0 / 360, width: k * 15 / 420, height: k * 15 / 360)]), frame(0))
            var t = 0.0, next = 100.0, steps = 0
            while !dead, steps < 220 {
                t += 20
                if let (at, w) = late.first, at <= t { late.removeFirst(); if !turned, SnakeBrain.steps[w].x != -SnakeBrain.steps[way].x || SnakeBrain.steps[w].y != -SnakeBrain.steps[way].y { way = w; turned = true } }
                if t >= next {
                    next += 100; steps += 1; turned = false; let q = SnakeBrain.steps[way], x = body[0] % n + q.x, y = body[0] / n + q.y
                    if x < 0 || y < 0 || x >= n || y >= n || body.dropLast().contains(y * n + x) { dead = true; break }
                    body.insert(y * n + x, at: 0); if y * n + x == food { drop() } else { body.removeLast() }
                }
                if let key = await s.see(frame(t)).rules[0].first?.key { late.append((t + 30, SnakeBrain.steps.firstIndex { $0.key == key }!)) }
            }
            lengths.append(body.count)
        }
        print("MEASURED snake on frames, 15 by 15, up to 220 steps: lengths \(lengths)"); XCTAssertGreaterThan(lengths.min()!, 12)
    }
    func testSnakeNeverTurnsIntoItself() {
        let b = SnakeBrain(wide: 6, high: 6); XCTAssertEqual(b.key([14, 13, 12], food: 16), "right"); XCTAssertNotEqual(b.key([14, 13, 12], food: 12), "left"); XCTAssertNil(b.key([], food: 3)); XCTAssertNotNil(b.key([0, 1, 7], food: nil))
        XCTAssertNotEqual(b.key([7, 8, 14, 13], food: nil), "down", "the tail is there, and other ways are free")
    }
}
