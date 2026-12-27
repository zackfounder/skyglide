import AppKit
import GlideKit
import XCTest
@testable import GlideActions

/// Exact places from a picture. All pages are drawn in memory.
final class GeometryTests: XCTestCase {
    private let black: UInt32 = 0x000000
    private func dot(_ x: Double, _ y: Double, _ r: Double, _ c: UInt32 = 0x000000) -> (Paint.Shape, CGRect, UInt32) { (.circle, CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r), c) }
    private func near(_ a: CGPoint?, _ x: Double, _ y: Double, _ e: Double = 0.51, line: UInt = #line) { guard let a else { return XCTFail("nothing found", line: line) }; XCTAssertEqual(a.x, x, accuracy: e, line: line); XCTAssertEqual(a.y, y, accuracy: e, line: line) }
    /// A page with lines, which `Paint` cannot draw.
    private func page(_ draw: (CGContext) -> Void) -> Geometry {
        Geometry(ReflexFrame(width: 600, height: 400, shown: 0) { d in
            let c = CGContext(data: d, width: 600, height: 400, bitsPerComponent: 8, bytesPerRow: 2400, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: 600, height: 400)); c.translateBy(x: 0, y: 400); c.scaleBy(x: 1, y: -1); c.setFillColor(.black); c.setStrokeColor(.black); draw(c)
        })
    }
    func testTheMiddleOfADotFromAnAimThatIsOff() {
        var p = Paint(); p.shapes = [dot(301, 207, 9, 0x2255CC)]; let g = Geometry(p.frame())
        for q in [CGPoint(x: 301, y: 207), CGPoint(x: 295, y: 212), CGPoint(x: 313, y: 205)] { near(g.middle(near: q), 301, 207) }
        XCTAssertNil(g.middle(near: CGPoint(x: 500, y: 450)), "empty ground is no thing"); XCTAssertNil(g.middle(near: CGPoint(x: -4, y: 10)))
    }
    func testADotWithLinesInIt() {
        let g = page { c in c.setLineWidth(2); c.move(to: CGPoint(x: 150, y: 250)); c.addLine(to: CGPoint(x: 400, y: 120)); c.move(to: CGPoint(x: 150, y: 250)); c.addLine(to: CGPoint(x: 420, y: 330)); c.strokePath(); c.fillEllipse(in: CGRect(x: 140, y: 240, width: 20, height: 20)) }
        near(g.middle(near: CGPoint(x: 152, y: 247)), 150, 250, 1.1)
    }
    func testTheMiddleOfAnOutline() {
        let g = page { c in c.setLineWidth(2); c.strokeEllipse(in: CGRect(x: 200, y: 100, width: 160, height: 160)) }
        near(g.place(Figure(.center, [CGPoint(x: 260, y: 150)])!), 280, 180); XCTAssertNil(g.place(Figure(.center, [CGPoint(x: 60, y: 350)])!), "outside there is only the page")
    }
    func testHalfwayIsExactForRandomDots() {
        var worst = 0.0
        for i in 0..<60 {
            let a = CGPoint(x: Double(40 + i * 37 % 300), y: Double(60 + i * 53 % 400)), b = CGPoint(x: Double(420 + i * 29 % 280), y: Double(50 + i * 71 % 480)); var p = Paint(); p.shapes = [dot(a.x, a.y, 8, black), dot(b.x, b.y, 8, black)]
            guard let m = Geometry(p.frame()).place(Figure(.mid, [CGPoint(x: a.x + 4, y: a.y - 3), CGPoint(x: b.x - 5, y: b.y + 2)])!) else { return XCTFail() }
            worst = max(worst, hypot(m.x - (a.x + b.x) / 2, m.y - (a.y + b.y) / 2))
        }
        print("halfway, worst error in pixels over 60 pages:", worst); XCTAssertLessThan(worst, 0.51)
    }
    func testARightAngleIsRight() throws {
        let s = CGSize(width: 600, height: 400), v = CGPoint(x: 200, y: 220), a = CGPoint(x: 290, y: 180), p = try XCTUnwrap(Geometry.right(v, a, toward: nil, in: s))
        XCTAssertEqual((a.x - v.x) * (p.x - v.x) + (a.y - v.y) * (p.y - v.y), 0, accuracy: 1e-9); XCTAssertEqual(p.x, p.x.rounded()); XCTAssertEqual(p.y, p.y.rounded())
        let up = try XCTUnwrap(Geometry.right(v, a, toward: CGPoint(x: 160, y: 20), in: s)), down = try XCTUnwrap(Geometry.right(v, a, toward: CGPoint(x: 240, y: 390), in: s)); XCTAssertLessThan(up.y, v.y); XCTAssertGreaterThan(down.y, v.y)
        XCTAssertNil(Geometry.right(v, v, toward: nil, in: s))
    }
    func testHalvingAnAngle() throws {
        let s = CGSize(width: 600, height: 400), v = CGPoint(x: 100, y: 200), p = try XCTUnwrap(Geometry.bisect(v, CGPoint(x: 300, y: 200), CGPoint(x: 100, y: 350), in: s))
        XCTAssertEqual(atan2(p.y - v.y, p.x - v.x) * 180 / .pi, 45, accuracy: 0.001); XCTAssertTrue(p.x < 600 && p.y < 400)
    }
    /// A button that lies over the drawing is no free room: a click there would press it.
    func testAPlaceWithAChoiceIsNeverOnAControl() throws {
        let s = CGSize(width: 600, height: 400), v = CGPoint(x: 200, y: 220), a = CGPoint(x: 290, y: 180), p = try XCTUnwrap(Geometry.right(v, a, toward: nil, in: s)), b = CGRect(x: p.x - 30, y: p.y - 12, width: 60, height: 24)
        let q = try XCTUnwrap(Geometry.right(v, a, toward: nil, in: s) { !b.contains($0) }); XCTAssertFalse(b.contains(q)); XCTAssertEqual((a.x - v.x) * (q.x - v.x) + (a.y - v.y) * (q.y - v.y), 0, accuracy: 1e-6)
        let c = CGPoint(x: 100, y: 200), h = try XCTUnwrap(Geometry.bisect(c, CGPoint(x: 300, y: 200), CGPoint(x: 100, y: 350), in: s)), o = h.x - 20
        let k = try XCTUnwrap(Geometry.bisect(c, CGPoint(x: 300, y: 200), CGPoint(x: 100, y: 350), in: s) { $0.x < o }); XCTAssertLessThan(k.x, o); XCTAssertEqual(k.x - 100, k.y - 200, accuracy: 1e-6)
    }
    /// Only whole steps can be clicked, so the best of them counts and not the exact line rounded somewhere.
    func testHalvingOnWholeSteps() throws {
        var worst = 0.0, sum = 0.0, n = 0.0
        for i in 0..<60 {
            let t = Double(i) * 0.1, w = 0.5 + Double(i % 7) * 0.3, v = CGPoint(x: 300, y: 200), a = CGPoint(x: 300 + 120 * cos(t), y: 200 + 120 * sin(t)), b = CGPoint(x: 300 + 90 * cos(t + w), y: 200 + 90 * sin(t + w)), p = try XCTUnwrap(Geometry.bisect(v, a, b, in: CGSize(width: 600, height: 400)))
            XCTAssertEqual(p.x, p.x.rounded()); XCTAssertEqual(p.y, p.y.rounded()); let off = abs(remainder(atan2(p.y - 200, p.x - 300) - t - w / 2, 2 * .pi)) * 180 / .pi; worst = max(worst, off); sum += off; n += 1
        }
        print("HALVING on whole steps: mean \(sum / n), worst \(worst) degrees"); XCTAssertLessThan(worst, 0.48, "a line that runs almost along a row of steps cannot be hit better: one step in 120"); XCTAssertLessThan(sum / n, 0.1)
    }
    func testFiguresNeedTheirNumberOfPlaces() { let q = CGPoint(x: 1, y: 1); XCTAssertNil(Figure(.mid, [q])); XCTAssertNil(Figure(.center, [q, q])); XCTAssertNil(Figure(.bisect, [q, q])); XCTAssertNil(Figure(.right, [q])); XCTAssertNotNil(Figure(.right, [q, q, q])) }
    func testTheColourThatIsDrawn() {
        var p = Paint(); p.shapes = [(.rect, CGRect(x: 100, y: 100, width: 60, height: 60), 0x3FA27B)]; let g = Geometry(p.frame())
        XCTAssertEqual(g.ink(CGPoint(x: 130, y: 130)), "3FA27B"); XCTAssertEqual(g.ink(CGPoint(x: 700, y: 20)), "FFFDF8")
    }
}

final class RecallTests: XCTestCase {
    private let dim: [UInt32] = [0x773333, 0x337733, 0x333377, 0x777733], bright: [UInt32] = [0xFF4444, 0x44FF44, 0x4444FF, 0xFFFF44]
    private func boxes(_ lit: Int?, clock: Bool = false, dark: Bool = false) -> Paint {
        var p = Paint(); p.shapes = (0..<4).map { (.rect, CGRect(x: 180 + $0 % 2 * 200, y: 120 + $0 / 2 * 200, width: 180, height: 180), lit == $0 ? bright[$0] : dim[$0]) }
        if clock { p.shapes.append((.rect, CGRect(x: 20, y: 20, width: 34, height: 34), 0x000000)) }; if dark { p.shapes = [(.rect, CGRect(x: 0, y: 0, width: 760, height: 600), 0x101010)] }
        return p
    }
    private func watch(_ order: [Int], on: Double = 400, off: Double = 200, clock: Bool = false) -> [Int] {
        var t = 1000.0, r = Recall(boxes(nil).frame(t), page: CGRect(x: 0, y: 0, width: 1, height: 1)); t += 500
        for (i, n) in order.enumerated() { for k in 0..<4 { r.add(boxes(n, clock: clock && i % 2 == 0).frame(t + Double(k) * on / 4)) }; t += on; r.add(boxes(nil).frame(t)); t += off }
        return r.flashes(until: t + 1300).map { f in (f.box.midX > 0.5 ? 1 : 0) + (f.box.midY > 0.52 ? 2 : 0) }
    }
    func testTheOrderIsKept() { for o in [[2], [0, 3], [1, 1, 1], [3, 0, 2, 2, 1, 0]] { XCTAssertEqual(watch(o), o) } }
    func testQuickFlashes() { XCTAssertEqual(watch([0, 1, 0, 3], on: 90, off: 60), [0, 1, 0, 3]) }
    func testALongFlashIsStillAFlash() { XCTAssertEqual(watch([2, 0], on: 900, off: 100), [2, 0]) }
    func testASmallClockBesideThemIsNoButton() { XCTAssertEqual(watch([1, 2, 3], clock: true), [1, 2, 3]) }
    func testEachFlashKnowsWhenItWentDark() {
        var r = Recall(boxes(nil).frame(0), page: CGRect(x: 0, y: 0, width: 1, height: 1)); r.add(boxes(1).frame(3000)); r.add(boxes(nil).frame(3250)); r.add(boxes(2).frame(3500))
        XCTAssertEqual(r.flashes(until: 3900).map(\.until), [3250, 3900], "the second one is still lit")
    }
    func testNothingOrTheWholePageIsNoOrder() {
        var r = Recall(boxes(nil).frame(0), page: CGRect(x: 0, y: 0, width: 1, height: 1)); for i in 1..<5 { r.add(boxes(nil).frame(Double(i) * 100)) }; XCTAssertEqual(r.flashes(until: 2000), []); XCTAssertEqual(r.changed, 0)
        r.add(boxes(nil, dark: true).frame(600)); r.add(boxes(nil).frame(700)); XCTAssertEqual(r.flashes(until: 5000), [], "the whole page going dark")
    }
}

final class DateKeysTests: XCTestCase {
    private func keys(_ s: String, _ l: String) -> String? { DateKeys.of(s, locale: Locale(identifier: l))?.keys.joined(separator: " ") }
    func testInTheOrderOfTheRegion() {
        XCTAssertEqual(keys("2012-10-09", "fr_FR"), "0 9 1 0 2 0 1 2"); XCTAssertEqual(keys("2012-10-09", "en_US"), "1 0 0 9 2 0 1 2"); XCTAssertEqual(keys("2012-10-09", "en_US@rg=frzzzz"), "0 9 1 0 2 0 1 2")
        XCTAssertEqual(keys("2012-10-09", "ja_JP"), "2 0 1 2 right 1 0 0 9")
        XCTAssertEqual(keys("09:22", "fr_FR"), "0 9 2 2"); XCTAssertEqual(keys("21:05", "en_US"), "0 9 0 5 p"); XCTAssertEqual(keys("00:30", "en_US"), "1 2 3 0 a"); XCTAssertEqual(keys("12:00", "en_US"), "1 2 0 0 p")
        XCTAssertEqual(keys("2012-10-09T21:05", "fr_FR"), "0 9 1 0 2 0 1 2 right 2 1 0 5")
        for (s, k) in [("9:22 PM", "2 1 2 2"), ("09:22 PM", "2 1 2 2"), ("9:22pm", "2 1 2 2"), ("12:05 am", "0 0 0 5"), ("12:00 PM", "1 2 0 0"), ("2012-10-09 9:22 PM", "0 9 1 0 2 0 1 2 right 2 1 2 2")] { XCTAssertEqual(keys(s, "fr_FR"), k, s) }
    }
    func testNothingElse() { for s in ["", "tomorrow", "10/09/2012", "2012-02-30", "2012-13-01", "24:00", "9", "12:75", "12-10-09", "2012-10-09 x", "13:00 PM", "pm", "I am", "0:10 am"] { XCTAssertNil(keys(s, "en_US"), s) } }
}

/// The new abilities in the fast loop: following, and remembering what was shown.
final class FollowRuleTests: XCTestCase {
    func testTheRuleIsRead() throws {
        let p = try ReflexPlan("20s; 300 presses; when blue circle then follow"); XCTAssertTrue(p.follows && p.clicks); XCTAssertEqual(p.rules[0].act, .follow); XCTAssertFalse(try ReflexPlan("5s; 5 presses; when red then click").follows)
        XCTAssertThrowsError(try ReflexPlan("20s; 5 presses; when change then follow")); XCTAssertThrowsError(try ReflexPlan("20s; 5 presses; when text \"go\" then follow"))
    }
}

final class DatePartTests: XCTestCase {
    func testPartsAreKnownByName() {
        for (l, k) in [("month", DatePart.month), ("day", .day), ("year", .year), ("hour", .hour), ("minutes", .minute), ("Month Date of birth", .month), ("Day Start day", .day), ("année", .year), ("Mois", .month), ("jour", .day), ("heure", .hour), ("AM/PM", .half)] { XCTAssertEqual(DatePart.of(l, says: "0"), k, l) }
        XCTAssertEqual(DatePart.of("", says: "PM"), .half); XCTAssertNil(DatePart.of("", says: "0")); XCTAssertNil(DatePart.of("seconds", says: "0")); XCTAssertNil(DatePart.of("Amount", says: "3"))
    }
    func testWhatEachPartGets() throws {
        let m = try XCTUnwrap(DateKeys.moment("2012-10-09T21:05"))
        func k(_ p: DatePart, _ half: Bool) -> String? { DateField.value(p, m, halves: half)?.1 }
        XCTAssertEqual([k(.year, true), k(.month, true), k(.day, true), k(.hour, true), k(.minute, true), k(.half, true)], ["2012", "10", "09", "09", "05", "p"]); XCTAssertEqual(k(.hour, false), "21")
        let night = try XCTUnwrap(DateKeys.moment("12:30 AM")); XCTAssertEqual(DateField.value(.hour, night, halves: true)?.0, 12); XCTAssertEqual(DateField.value(.hour, night, halves: false)?.0, 0); XCTAssertEqual(DateField.value(.half, night, halves: true)?.1, "a"); XCTAssertNil(DateField.value(.day, night, halves: true))
        XCTAssertNil(DateKeys.moment("10/09/2012")); XCTAssertNil(DateKeys.moment("tomorrow")); XCTAssertEqual(m.words, "9 October 2012 21:05")
    }
    func testWhatTheWholeFieldSays() throws {
        let paris = try XCTUnwrap(TimeZone(identifier: "Europe/Paris")), winter = Date(timeIntervalSince1970: 1_798_300_000), m = try XCTUnwrap(DateKeys.moment("2012-09-10")), f = ISO8601DateFormatter()
        for (s, ok) in [("2012-09-09T23:00:00Z", true), ("2012-09-09T22:00:00Z", true), ("2012-09-08T23:00:00Z", false), ("2012-10-08T23:00:00Z", false)] { XCTAssertEqual(m.isSaid(by: f.date(from: s)! as NSDate, zone: paris, now: winter), ok, s) }
        XCTAssertNil(m.isSaid(by: "10/09/2012" as NSString, zone: paris, now: winter)); XCTAssertNil(m.isSaid(by: nil))
    }
}

final class PartsAndKeysTests: XCTestCase {
    func testAPartOfADateField() {
        let f = CGRect(x: 100, y: 100, width: 160, height: 24)
        XCTAssertTrue(AXHands.isPart("AXIncrementor", CGRect(x: 104, y: 103, width: 20, height: 18), of: f)); XCTAssertFalse(AXHands.isPart("AXIncrementor", CGRect(x: 300, y: 103, width: 20, height: 18), of: f), "another field")
        XCTAssertFalse(AXHands.isPart("AXTextField", CGRect(x: 104, y: 103, width: 20, height: 18), of: f), "something to type in is no part of a date"); XCTAssertFalse(AXHands.isPart("AXGroup", CGRect(x: 0, y: 0, width: 900, height: 600), of: f)); XCTAssertFalse(AXHands.isPart("AXIncrementor", nil, of: f)); XCTAssertFalse(AXHands.isPart("AXIncrementor", .zero, of: f))
    }
    func testCommandIsHeldOnlyForAnotherOption() {
        XCTAssertEqual(AXHands.mouse(.leftMouseDown, .zero, nil)?.flags.contains(.maskCommand), false); XCTAssertEqual(AXHands.mouse(.leftMouseDown, .zero, nil, adding: true)?.flags.contains(.maskCommand), true); XCTAssertEqual(AXHands.mouse(.mouseMoved, .zero, nil, adding: true)?.flags.contains(.maskCommand), false)
    }
}
