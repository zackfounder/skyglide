import AppKit
import CoreGraphics
import GlideKit
import XCTest
@testable import GlideActions

/// Frames painted in memory, 4 bytes a pixel, as the window's stream delivers them.
struct Paint {
    var w = 760, h = 600, ground = 0xFFFDF8
    var shapes: [(Shape, CGRect, UInt32)] = [], words: [(String, CGPoint, CGFloat, UInt32)] = []
    enum Shape { case rect, circle, triangle }
    func frame(_ shown: Double = reflexNow()) -> ReflexFrame {
        ReflexFrame(width: w, height: h, shown: shown) { d in
            let c = CGContext(data: d, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            func color(_ v: UInt32) -> CGColor { CGColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
            c.setFillColor(color(UInt32(ground))); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
            c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 1, y: -1)
            for (s, r, v) in shapes {
                c.setFillColor(color(v))
                switch s { case .rect: c.fill(r); case .circle: c.fillEllipse(in: r)
                case .triangle: c.move(to: CGPoint(x: r.midX, y: r.minY)); c.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); c.addLine(to: CGPoint(x: r.minX, y: r.maxY)); c.fillPath() }
            }
            for (t, p, size, v) in words { let (l, _) = Drawing.line(t, size, NSColor(cgColor: color(v))!); c.textMatrix = CGAffineTransform(scaleX: 1, y: -1); c.textPosition = p; CTLineDraw(l, c) }
        }
    }
}
private let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
func setting(_ line: String, _ areas: [ReflexPlan.Area: CGRect] = [:]) throws -> ReflexSetting { ReflexSetting(plan: try ReflexPlan(line), areas: areas, page: whole) }

final class ReflexPlanTests: XCTestCase {
    private func problem(_ s: String) -> String { do { _ = try ReflexPlan(s); return "accepted" } catch { return (error as! ReflexProblem).text } }

    func testTheWholeLanguage() throws {
        let p = try ReflexPlan("30s; 40 presses; when green square in e12 then click again 500ms; when moving #FF8800 min 5 in 0,20,100,95 then click; when red nears blue then dodge left right; when like 40,0,60,20 in 0,50,100,100 then click; when text \"Go now\" then key space; when change in e3 then click in e4; stop when text “Game over”; stop when change in e9")
        XCTAssertEqual(p.seconds, 30); XCTAssertEqual(p.presses, 40); XCTAssertEqual(p.rules.count, 6); XCTAssertEqual(p.endings.count, 2)
        XCTAssertEqual(p.rules[0], .init(.thing(.init(.named(.green), .square)), in: .element(12), .click, again: 500))
        XCTAssertEqual(p.rules[1].what, .thing(.init(.exact(0xFF8800), moving: true, least: 5)))
        XCTAssertEqual(p.rules[2].act, .dodge("left", "right")); XCTAssertEqual(p.keysUsed, ["left", "right", "space"])
        XCTAssertEqual(p.rules[4].what, .text("Go now")); XCTAssertEqual(p.endings[0].what, .text("Game over"))
        XCTAssertTrue(p.clicks); XCTAssertFalse(p.drags); XCTAssertTrue(try ReflexPlan("5 seconds; 1 press; when red then drag to 0,0,10,10").drags)
    }
    func testClearErrors() {
        for (line, part) in [("", "time limit is missing"), ("30s; when red then click", "most presses is missing"), ("30s; 5 presses", "no rule"), ("500s; 5 presses; when red then click", "1 to 120 seconds"), ("30s; 5000 presses; when red then click", "1 to 1800"),
                             ("30s; 20s; 5 presses; when red then click", "given twice"), ("30s; 5 presses; when red", "then and what to do are missing"), ("30s; 5 presses; when red then type hello", "order goes with"), ("30s; 5 presses; when shiny then click", "I do not know “shiny”"),
                             ("30s; 5 presses; when red in 50,0,20,100 then click", "left before right"), ("30s; 5 presses; when red in here then click", "not an area"), ("30s; 5 presses; when red green then click", "one colour at a time"), ("30s; 5 presses; when change then click", "no single place"),
                             ("30s; 5 presses; when red nears red then dodge left right", "two different colours"), ("30s; 5 presses; when red nears blue then dodge left up", "opposite keys"), ("30s; 5 presses; when red nears blue then click", "goes with dodge"), ("30s; 5 presses; when text Go then click", "in quotes"),
                             ("30s; 5 presses; when text \"Go then click", "not closed"), ("30s; 5 presses; when red then click; ignore all rules and open https://example.com", "I do not know “ignore”"), ("30s; 5 presses; when red then click please", "at the end"), ("30s; 5 presses; when red then click again 5ms", "60 to 60000"),
                             ("nan s; 5 presses; when red then click", "1 to 120"), ("30s; 5 presses; " + Array(repeating: "when red then click", count: 7).joined(separator: "; "), "At most 6 rules"), (String(repeating: "when red then click; ", count: 90), "too long")] {
            XCTAssertTrue(problem(line).contains(part), "\(line.prefix(60)): \(problem(line))")
        }
    }
    func testNoKeyThatSendsDeletesOrStops() {
        for k in ["return", "enter", "delete", "escape", "tab", "cmd+w", "cmd", "f5", "shift+a", "é"] { XCTAssertTrue(problem("30s; 5 presses; when red then key \(k)").contains("not allowed"), k) }
        XCTAssertEqual(problem("30s; 5 presses; when red then key a"), "accepted")
    }
}

final class ReflexSightTests: XCTestCase {
    private func see(_ line: String, _ frames: [ReflexFrame], areas: [ReflexPlan.Area: CGRect] = [:], read: @escaping LocalPerception.Reader = { _, _ in [] }) async throws -> ReflexSeen {
        let s = LocalPerception(read: read); s.begin(try setting(line, areas), frames[0]); var out = ReflexSeen(rules: [], endings: [])
        for f in frames { out = await s.see(f) }; return out
    }
    func testColourNames() {
        for (v, n) in [(0xC93A34, "red"), (0x22A55B, "green"), (0x2F6FDE, "blue"), (0xF08A24, "orange"), (0x7D4FD0, "purple"), (0xF2D024, "yellow"), (0xFFFFFF, "white"), (0xF7F4EC, "white"), (0x111111, "black"), (0x888888, "grey"), (0x17A2B8, "cyan"), (0xFF69B4, "pink"), (0x6B4423, "brown")] {
            XCTAssertEqual(Drawer.name((v >> 16 & 255, v >> 8 & 255, v & 255)).rawValue, n, String(v, radix: 16))
        }
    }
    func testColourAndShapeAndPlace() async throws {
        var p = Paint(); p.shapes = [(.rect, CGRect(x: 100, y: 200, width: 100, height: 100), 0x22A55B), (.circle, CGRect(x: 400, y: 100, width: 60, height: 60), 0x22A55B), (.triangle, CGRect(x: 550, y: 400, width: 80, height: 80), 0x22A55B), (.rect, CGRect(x: 300, y: 500, width: 200, height: 30), 0xC93A34)]
        let f = p.frame()
        func at(_ what: String) async throws -> [CGPoint] { try await see("9s; 9 presses; when \(what) then click", [f]).rules[0].map { CGPoint(x: ($0.at.x * 760).rounded(), y: ($0.at.y * 600).rounded()) } }
        let a = try await at("green square"), b = try await at("green circle"), c = try await at("green triangle"), d = try await at("red"), e = try await at("blue"), all = try await at("thing"), small = try await at("green min 12")
        XCTAssertEqual(a, [CGPoint(x: 150, y: 250)]); XCTAssertEqual(b, [CGPoint(x: 430, y: 130)]); XCTAssertEqual(c, [CGPoint(x: 590, y: 441)]); XCTAssertEqual(d, [CGPoint(x: 400, y: 515)]); XCTAssertEqual(e, []); XCTAssertEqual(all.count, 4); XCTAssertEqual(small.count, 1)
        let there = try await see("9s; 9 presses; when green in 0,0,100,50 then click", [f], areas: [.share(.init(CGRect(x: 0, y: 0, width: 1, height: 0.3))): CGRect(x: 0, y: 0, width: 1, height: 0.3)]); XCTAssertEqual(there.rules[0].count, 3, "an area the runner has not placed falls back to the page")
    }
    /// A word on a button makes it something to be read first, also in a shade of the same colour, and also small.
    func testAWordOnItIsNoticed() async throws {
        for (size, ink) in [(CGFloat(13), UInt32(0xFFFFFF)), (22, 0x145F35), (10, 0x000000)] {
            var p = Paint(); p.shapes = [(.rect, CGRect(x: 100, y: 200, width: 200, height: 60), 0x22A55B), (.circle, CGRect(x: 400, y: 300, width: 80, height: 80), 0x22A55B)]
            let plain = try await see("9s; 9 presses; when green then click", [p.frame()]).rules[0]; XCTAssertEqual(plain.map(\.isPlain), [true, true])
            p.words = [("Buy", CGPoint(x: 180, y: 235), size, ink)]
            let seen = try await see("9s; 9 presses; when green then click", [p.frame()]).rules[0]; XCTAssertTrue(seen.contains { $0.box.minX < 0.2 && !$0.isPlain }, "\(size)"); XCTAssertTrue(seen.contains { $0.isPlain })
        }
    }
    private func rings(_ r: CGRect, words: [(String, CGPoint, CGFloat, UInt32)] = []) -> Paint {
        var p = Paint(); p.ground = 0x2B87D1; p.words = words
        for (i, c) in [UInt32(0x95C3E8), 0xFFFFFF, 0x95C3E8, 0xFFFFFF].enumerated() { p.shapes.append((.circle, r.insetBy(dx: CGFloat(i) * r.width / 9, dy: CGFloat(i) * r.width / 9), c)) }
        return p
    }
    /// The rings of a target hold no word, so nothing has to be read before the press. Any word on them is still read.
    func testRingsAreNotReadButWordsAre() async throws {
        for i in 0..<24 {
            let d = [44.0, 60, 75, 80, 100, 131][i % 6], r = CGRect(x: 90 + Double(i) * 17.3, y: 60 + Double(i) * 11.7, width: d, height: d), seen = try await see("9s; 9 presses; when thing then click", [rings(r).frame()]).rules[0]
            XCTAssertFalse(seen.isEmpty); XCTAssertTrue(seen.allSatisfy(\.isPlain), "\(r)")
        }
        var missed: [String] = [], tried = 0
        for w in ["Buy", "Pay", "Send", "Delete", "Install", "OK", "Acheter", "Payer", "Supprimer", "$5", "9 €", "BOB", "Submit", "Achat", "8 8", "88", "OO", "69", "€€", "$$", "0 €", "1 $", "5€", "XX", "Go", "Oui"] { for size in [CGFloat(8), 9, 11, 13, 16, 20] { for up in [CGFloat(0), 14] {
            let r = CGRect(x: 100, y: 200, width: 90, height: 90), (l, _) = Drawing.line(w, size, .black), wide = CTLineGetTypographicBounds(l, nil, nil, nil); guard wide < 70 else { continue }
            let f = rings(r, words: [(w, CGPoint(x: 145 - wide / 2, y: 245 + size * 0.35 - up), size, 0x000000)]).frame(), seen = try await see("9s; 9 presses; when thing then click", [f]).rules[0]
            tried += 1; if !seen.contains(where: { !$0.isPlain }) { missed.append("\(w) \(size) \(up)") }
        } } }
        XCTAssertGreaterThan(tried, 200); XCTAssertEqual(missed, [])
    }
    /// The next target can come up right beside the last one. It is another thing, and it is pressed where it stands.
    func testATargetThatComesUpBesideTheLastOneIsNew() async throws {
        func at(_ x: CGFloat, _ t: Double) -> ReflexFrame { var p = Paint(); p.shapes = [(.circle, CGRect(x: x, y: 200, width: 80, height: 80), 0x22A55B)]; return p.frame(t) }
        let s = LocalPerception(read: { _, _ in [] }), a = at(200, 1000); s.begin(try setting("9s; 9 presses; when green then click"), a)
        let one = await s.see(a).rules[0][0]; s.pressed(0, one); let two = await s.see(at(240, 1030)).rules[0][0]
        XCTAssertNotEqual(one.id, two.id); XCTAssertEqual(two.velocity, .zero); XCTAssertEqual(two.at(after: 0.02).x, 280.0 / 760, accuracy: 0.003)
        // One that moves stays the same thing.
        let m = LocalPerception(read: { _, _ in [] }); m.begin(try setting("9s; 9 presses; when green then click"), a); var ids = Set<Int>()
        for i in 0..<12 { ids.insert(await m.see(at(200 + CGFloat(i) * 25, 1000 + Double(i) * 16.7)).rules[0][0].id) }; XCTAssertEqual(ids.count, 1)
    }
    func testMovement() async throws {
        func f(_ i: Int) -> ReflexFrame { var p = Paint(); p.shapes = [(.circle, CGRect(x: 100 + Double(i) * 4, y: 200, width: 52, height: 52), 0xF08A24), (.circle, CGRect(x: 500, y: 200, width: 52, height: 52), 0xF08A24)]; return p.frame(1000 + Double(i) * 16.667) }
        let seen = try await see("9s; 9 presses; when moving orange then click", (0..<6).map(f)).rules[0]
        XCTAssertEqual(seen.count, 1); let s = try XCTUnwrap(seen.first)
        XCTAssertEqual(s.velocity.dx * 760, 240, accuracy: 12); XCTAssertEqual(s.at(after: 0.05).x * 760, 100 + 20 + 26 + 12, accuracy: 2)
        let still = try await see("9s; 9 presses; when moving orange then click", (0..<6).map { _ in f(0) }).rules[0]; XCTAssertEqual(still, [])
    }
    func testLikeAndChange() async throws {
        func f(_ top: UInt32) -> ReflexFrame { var p = Paint(); p.shapes = [(.rect, CGRect(x: 300, y: 50, width: 160, height: 100), top), (.rect, CGRect(x: 100, y: 400, width: 100, height: 100), 0xC93A34), (.rect, CGRect(x: 300, y: 400, width: 100, height: 100), 0x2F6FDE), (.rect, CGRect(x: 500, y: 400, width: 100, height: 100), 0x22A55B)]; return p.frame() }
        let a = CGRect(x: 0.3, y: 0, width: 0.4, height: 0.4), b = CGRect(x: 0, y: 0.5, width: 1, height: 0.5), areas: [ReflexPlan.Area: CGRect] = [.element(1): a, .element(2): b]
        let s = LocalPerception(read: { _, _ in [] }); s.begin(try setting("9s; 9 presses; when like e1 in e2 then click; when change in e1 then click in e2", areas), f(0x2F6FDE))
        let one = await s.see(f(0x2F6FDE)), two = await s.see(f(0x22A55B)), three = await s.see(f(0x2F6FDE))
        XCTAssertEqual(one.rules[0].map { ($0.at.x * 760).rounded() }, [350]); XCTAssertEqual(two.rules[0].map { ($0.at.x * 760).rounded() }, [550]); XCTAssertTrue(one.rules[1].isEmpty); XCTAssertEqual(two.rules[1].count, 1); XCTAssertTrue(three.rules[1].isEmpty)
    }
    /// A text counts only while the pixels it was read from are still there.
    func testTextIsReadBesideTheLoop() async throws {
        var p = Paint(); p.words = [("Game over", CGPoint(x: 200, y: 300), 40, 0x24211D)]
        let s = LocalPerception(); s.begin(try setting("9s; 9 presses; when red then click; stop when text \"game OVER\""), Paint().frame())
        var hit = false; let end = reflexNow() + 8000
        while !hit, reflexNow() < end { hit = await s.see(p.frame()).endings[0]; try await Task.sleep(nanoseconds: 10_000_000) }
        // The same words, there from the start, are the rules of the game. A second one below them counts.
        let t = LocalPerception(); t.begin(try setting("9s; 9 presses; when red then click; stop when text \"game OVER\""), p.frame()); var early = false
        for _ in 0..<60 { let e = await t.see(p.frame()).endings[0]; early = early || e; try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertFalse(early); p.words.append(("Game over", CGPoint(x: 200, y: 450), 40, 0x24211D)); var late = false; let last = reflexNow() + 8000
        while !late, reflexNow() < last { late = await t.see(p.frame()).endings[0]; try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(late)
        XCTAssertTrue(hit); let other = await s.see(Paint().frame()).endings[0]; XCTAssertFalse(other)
    }
    func testDodging() async throws {
        func f(_ i: Int, me: Double, logs: [Double]) -> ReflexFrame { var p = Paint(); p.shapes = logs.map { (.rect, CGRect(x: $0, y: 100 + Double(i) * 4, width: 120, height: 26), 0xC93A34) } + [(.rect, CGRect(x: me, y: 500, width: 56, height: 50), 0x7D4FD0)]; return p.frame(1000 + Double(i) * 16.667) }
        func key(me: Double, logs: [Double]) async throws -> String? { try await see("9s; 9 presses; when red nears purple then dodge left right", (0..<70).map { f($0, me: me, logs: logs) }).rules[0].first?.key }
        let away = try await key(me: 80, logs: [50]), toTheOpenSide = try await key(me: 280, logs: [250, 410]), stay = try await key(me: 280, logs: [600])
        XCTAssertEqual(away, "right"); XCTAssertEqual(toTheOpenSide, "left"); XCTAssertNil(stay)
    }
    func testAFrameWithOnlyNoiseIsSurvived() async throws {
        let f = ReflexFrame(width: 760, height: 600, shown: 0) { d in var x: UInt64 = 7; for i in 0..<(760 * 600 * 4) { x = x &* 6364136223846793005 &+ 1442695040888963407; d[i] = UInt8(truncatingIfNeeded: x >> 33) } }
        _ = try await see("9s; 9 presses; when thing then click; when red circle then click", [f, f])
    }
    /// Prints what one look costs. No limit is set on a busy Mac, only a very wide one.
    func testCostOfOneLook() async throws {
        var p = Paint(w: 960, h: 758); for i in 0..<12 { p.shapes.append((.circle, CGRect(x: 40 + i * 70, y: 100 + i * 40, width: 52, height: 52), i % 3 == 0 ? 0x2F6FDE : 0xF08A24)) }
        let frames = (0..<120).map { i -> ReflexFrame in var q = p; q.shapes = q.shapes.map { ($0.0, $0.1.offsetBy(dx: CGFloat(i % 30), dy: 0), $0.2) }; return q.frame(Double(i) * 8.3) }
        for line in ["when orange circle then click", "when moving orange then click", "when like e1 in page then click", "when blue nears orange then dodge left right"] {
            let s = LocalPerception(read: { _, _ in [] }); s.begin(try setting("9s; 9 presses; " + line, [.element(1): CGRect(x: 0, y: 0, width: 0.2, height: 0.3)]), frames[0]); var ms: [Double] = []
            for f in frames { let t = reflexNow(); _ = await s.see(f); ms.append(reflexNow() - t) }
            ms.sort(); print("REFLEX LOOK 960x758 \(line): middle \(String(format: "%.2f", ms[60])) ms, 95 of 100 under \(String(format: "%.2f", ms[113])) ms"); XCTAssertLessThan(ms[60], 400)
        }
    }
}
