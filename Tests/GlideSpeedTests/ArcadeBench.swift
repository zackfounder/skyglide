import AppKit
@_spi(GlideSafety) import GlideKit
import XCTest
@testable import GlideActions
@testable import GlideBrain
@testable import GlideSafety

/// Skyglide on ten small games drawn in memory. GLIDE_ARCADE=tune|aside|all plays them with the real models, GLIDE_GAMES names some, GLIDE_SEED picks other rounds.
/// The frames, the gate, the loop and the agent are the app's own. Only the last step, the window and the mouse of macOS, is replaced.
final class ArcadeBench: XCTestCase {
    private func middle(_ v: [Double]) -> Int { v.isEmpty ? 0 : Int(v.sorted()[v.count / 2]) }
    func testAgent() async throws {
        let env = ProcessInfo.processInfo.environment; guard let which = env["GLIDE_ARCADE"] else { throw XCTSkip("set GLIDE_ARCADE=tune, aside or all") }
        let names = env["GLIDE_GAMES"].map { Set($0.split(separator: ",").map(String.init)) }, seed = Int(env["GLIDE_SEED"] ?? "11") ?? 11, all = which == "tune" ? Arcade.tune : which == "aside" ? Arcade.aside : Arcade.tune + Arcade.aside
        let m = (fast: Counted(ClaudeProvider.fast()), strong: Counted(ClaudeProvider.strong(effort: "medium")), sharp: Counted(ClaudeProvider.sharp())); var sum = 0, n = 0
        for (name, make) in all where names?.contains(name) ?? true {
            let g = make(seed), p = try Player(g), before = Counted.all, loud = env["GLIDE_LOUD"] != nil
            if n == 0 { let a = p.agent(m); try await a.start() }      // the models once, as in the app
            let began0 = reflexNow(), o = try await p.play(m, seconds: 110) { s in if loud || s.hasPrefix("reflex") { print("   ", s.prefix(700)) } }
            let (s, r, over, began) = p.room.lk { (g.began == nil ? 0 : g.score, g.reactions, g.over, g.began) }; sum += s; n += 1
            print("ARCADE \(name) \(s)/1000, \(Int((reflexNow() - began0) / 1000)) s, \(Counted.all - before) model turns, began after \(began.map { "\(Int($0)) ms" } ?? "never"), \(over ? "to the end" : "cut off"), reaction \(middle(r)) ms of \(r.count), cards \(p.yes.cards), \(o.kind.rawValue): \(o.text) \(o.detail)")
            for x in o.steps { print("    step", x.prefix(300)) }; if loud { print("    trail", p.room.trail.prefix(60).joined(separator: "; ")) }
            p.room.close()
        }
        print("ARCADE " + Self.limits); print("ARCADE \(which) mean \(n == 0 ? 0 : sum / n), model turns \(Counted.all)")
        for x in [m.fast, m.strong, m.sharp] { await x.stop() }
    }
    /// What the loop makes of rules written by hand, with no model: how good the rules can be, apart from who writes them. Only the games to tune on.
    static let byHand: [String: String] = [
        "lanterns": "110s; 100 presses; when order in 0,20,100,100 then repeat; stop when text \"Game over\"",
        "watch": "60s; 40 presses; when green circle in 0,10,100,90 then key space; when sound unless red square in page then key space; stop when text \"Game over\"",
        "hose": "80s; 60 presses; when blue circle then draw to yellow circle around grey; stop when text \"Game over\"",
        "shelf": "70s; 60 presses; when thing in 0,65,100,95 then drag to same in 0,10,100,45; stop when text \"Game over\"",
        "rails": "60s; 90 presses; when moving thing in 28,9,37,86 reaches 28,78,37,82 then key d; when moving thing in 41,9,50,86 reaches 41,78,50,82 then key f; when moving thing in 53,9,62,86 reaches 53,78,62,82 then key j; when moving thing in 66,9,75,86 reaches 66,78,75,82 then key k; stop when text \"Game over\"",
    ]
    func testRulesByHand() async throws {
        let env = ProcessInfo.processInfo.environment; guard env["GLIDE_BYHAND"] != nil else { throw XCTSkip("set GLIDE_BYHAND=1") }
        let names = env["GLIDE_GAMES"].map { Set($0.split(separator: ",").map(String.init)) }
        for (name, make) in Arcade.tune where names?.contains(name) ?? true { for seed in [11, 12] {
            let g = make(seed), p = try Player(g); let line = env["GLIDE_RULES"] ?? Self.byHand[name]!, r = try await p.rules(line), (s, x) = p.room.lk { (g.score, g.reactions) }
            print(Self.limits); print("BYHAND \(name) seed \(seed): \(s)/1000, reaction \(middle(x)) ms of \(x.count), \(r.line())"); if env["GLIDE_LOUD"] != nil { print("    trail", p.room.trail.prefix(80).joined(separator: "; ")) }; p.room.close()
        } }
    }
    /// Pictures of every page, to see what a player sees.
    func testPictures() throws {
        guard let to = ProcessInfo.processInfo.environment["GLIDE_ARCADE_PICTURES"] else { throw XCTSkip("set GLIDE_ARCADE_PICTURES") }
        for (name, make) in Arcade.tune + Arcade.aside { let g = make(3); g.advance(to: 10); g.press(CGPoint(x: 400, y: 500)); for i in 1...130 { g.advance(to: 10 + Double(i) * 16) }
            let c = CGContext(data: nil, width: 800, height: 600, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            c.translateBy(x: 0, y: 600); c.scaleBy(x: 1, y: -1); g.draw(Pen(c: c)); try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: to).appendingPathComponent(name + ".png")) }
    }
    private static func draw(_ g: Cabinet, _ p: [CGPoint]) { g.press(p[0]); for q in p.dropFirst() { g.drag(q) }; g.lift(p[p.count - 1]) }
    /// Step by step over a grid of ten points, clear of everything by nine.
    private static func way(_ a: CGPoint, _ b: CGPoint, _ walls: [CGRect]) -> [CGPoint] {
        func at(_ i: Int) -> CGPoint { CGPoint(x: CGFloat(i % 80) * 10 + 5, y: CGFloat(i / 80) * 10 + 5) }; func cell(_ p: CGPoint) -> Int { Int(p.y / 10) * 80 + Int(p.x / 10) }
        var from = [Int](repeating: -1, count: 4_800), line = [cell(a)], k = 0; from[line[0]] = line[0]
        while k < line.count, from[cell(b)] < 0 { let c = line[k]; k += 1; for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] { let x = c % 80 + dx, y = c / 80 + dy; guard (0..<80).contains(x), (0..<60).contains(y), from[y * 80 + x] < 0, !walls.contains(where: { $0.insetBy(dx: -9, dy: -9).contains(at(y * 80 + x)) }) else { continue }; from[y * 80 + x] = c; line.append(y * 80 + x) } }
        guard from[cell(b)] >= 0 else { return [a, b] }; var out = [b], c = cell(b); while from[c] != c { c = from[c]; out.append(at(c)) }; return out.reversed().dropFirst().isEmpty ? [a, b] : [a] + out.reversed().dropFirst()
    }
    /// What these scores do not show, printed beside every one of them.
    static let limits = "LIMITS: pages painted in memory; the page never names a button under a click, and every card is answered with yes"
    /// Every game can be won, and only by playing it right.
    func testAPerfectPlayerWinsEveryGame() {
        func run(_ g: Cabinet, _ most: Double = 95_000, _ act: (Double) -> Void) -> Int { g.advance(to: 1); g.press(CGPoint(x: 400, y: 500)); g.lift(CGPoint(x: 400, y: 500)); var n = 1.0; while n < most, !g.over { n += 8; g.advance(to: n); if !g.over { act(n) } }; return g.score }
        for s in 1...4 {
            let l = Lanterns(s); XCTAssertEqual(run(l) { _ in if !l.shows, l.t - l.since > 200 { l.press(Lanterns.at(l.order[l.given])) } }, 1000)
            let w = NightWatch(s); XCTAssertEqual(run(w) { _ in if w.i >= 0, !w.answered, w.t - w.since > 250, [.go, .beep].contains(w.signs[w.i]) { w.type("space", true) } }, 1000)
            let h = SortingShelf(s); XCTAssertEqual(run(h) { _ in if let p = h.parcels.first(where: { !$0.done }) { h.press(p.at); let i = h.shelves.firstIndex(of: p.k)!, q = SortingShelf.shelf(i); h.drag(CGPoint(x: q.midX, y: q.midY)); h.lift(CGPoint(x: q.midX, y: q.midY)) } }, 1000)
            let r = Rails(s); XCTAssertEqual(run(r) { _ in for n in r.notes where !n.hit && abs(n.at - r.t) < 6 { r.type(Rails.keys[n.lane], true); r.type(Rails.keys[n.lane], false) } }, 1000)
            let b = Beetles(s); XCTAssertEqual(run(b) { _ in let e = b.t - b.since - 1_700; if e > Double(4 + b.level) * max(420, 900 - Double(b.level) * 110) + 100 { b.press(b.at[b.mark]) } }, 1000)
            let f = Flashes(s); XCTAssertEqual(run(f) { _ in if f.t - f.since > 1_000 + Double(f.digits.count) * 900 { f.type("\(f.digits[f.given])", true) } }, 1000)
            let y = Fireflies(s); XCTAssertEqual(run(y) { _ in if y.rest { y.press(CGPoint(x: 400, y: 400)) } else if let k = y.flies.first(where: { $0.good && $0.at.x > 20 && $0.at.x < 780 }) { y.press(k.at) } }, 1000)
            // The two with a path to draw are played too, along a way found from where the stones and walls lie, not from the picture.
            let q = GardenHose(s); XCTAssertEqual(run(q) { _ in if q.t > q.pause { Self.draw(q, Self.way(q.tap, q.flower, q.stones)) } }, 1000)
            let z = Maze(s); XCTAssertEqual(run(z) { _ in Self.draw(z, Self.way(z.a, z.b, z.walls)) }, 1000)
            // And a straight line does not win them.
            let q2 = GardenHose(s); XCTAssertLessThan(run(q2) { _ in Self.draw(q2, [q2.tap, q2.flower]) }, 1000); let z2 = Maze(s); XCTAssertLessThan(run(z2) { _ in Self.draw(z2, [z2.a, z2.b]) }, 1000)
            let idle: [Cabinet] = [Lanterns(s), GardenHose(s), SortingShelf(s), Rails(s), Beetles(s), Flashes(s), Fireflies(s), Maze(s)]; for g in idle { XCTAssertLessThan(run(g) { _ in }, 100, g.title) }
        }
    }
}
