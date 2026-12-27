import CoreGraphics
import XCTest
@_spi(GlideSafety) import GlideKit
@testable import GlideBrain

final class SeekTests: XCTestCase {
    /// How many stops it takes to a round place, when the page says in steps how near the pointer is.
    private func stops(_ goal: CGPoint, _ rings: [CGFloat], _ size: CGSize = CGSize(width: 1100, height: 810)) -> Int? {
        var s = Seek(size, step: 12 * size.width / 760), n = 0
        while let p = s.next(after: n) { n += 1; let d = hypot(p.x - goal.x, p.y - goal.y), r = rings.firstIndex { d <= $0 } ?? rings.count; if r == 0 { return n }; s.saw(r, at: p) }
        return nil
    }
    func testASmallPlaceIsFoundFromSteps() {
        var g = SeededGenerator(7)
        for rings in [[15, 60, 130, 230], [15, 90, 300], [22, 200], [14, 40, 80, 160, 320, 640]] as [[CGFloat]] {
            var all: [Int] = [], missed = 0
            for _ in 0..<60 { if let n = stops(CGPoint(x: .random(in: 20...1080, using: &g), y: .random(in: 20...790, using: &g)), rings) { all.append(n) } else { missed += 1 } }
            all.sort(); print("SEEK \(rings): median \(all.isEmpty ? 0 : all[all.count / 2]), most \(all.last ?? 0), missed \(missed) of 60"); XCTAssertLessThanOrEqual(missed, 3, "\(rings)")
        }
    }
    func testItEnds() {
        var s = Seek(CGSize(width: 400, height: 300), step: 6), n = 0; while let p = s.next(after: n) { n += 1; s.saw(1, at: p); XCTAssertTrue(CGRect(x: 0, y: 0, width: 400, height: 300).contains(p)) }; XCTAssertEqual(n, Seek.most)
        var t = Seek(CGSize(width: 40, height: 40), step: 10), m = 0; while let p = t.next(after: m) { m += 1; t.saw(m % 3, at: p) }; XCTAssertLessThanOrEqual(m, Seek.most, "words without sense")
        var u = Seek(CGSize(width: 40, height: 40), step: 10), k = 0; while let p = u.next(after: k) { k += 1; u.skip(p) }; XCTAssertEqual(k, 16)
    }
    func testOneWordGoesOverThePageAndThenBetween() { let g = Seek.grid(CGSize(width: 600, height: 600)); XCTAssertEqual(g.count, 61); XCTAssertEqual(g[0], CGPoint(x: 50, y: 50)); XCTAssertEqual(g[36], CGPoint(x: 100, y: 100)); XCTAssertEqual(Set(g.map { "\($0)" }).count, 61) }
}
private struct SeededGenerator: RandomNumberGenerator { var s: UInt64; init(_ x: UInt64) { s = x }; mutating func next() -> UInt64 { s = s &* 6364136223846793005 &+ 1442695040888963407; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; return z ^ (z >> 27) } }

final class NumberOrderTests: XCTestCase {
    func testWhichOrder() {
        for s in ["Click on the numbers in ascending order", "press them from the smallest to the largest", "tap low to high", "Clique les nombres dans l'ordre croissant", "in increasing order"] { XCTAssertEqual(NumberOrder.wanted(s), true, s) }
        for s in ["Click the numbers in descending order", "largest to smallest", "highest first", "dans l'ordre décroissant", "from the highest to the lowest"] { XCTAssertEqual(NumberOrder.wanted(s), false, s) }
        for s in ["Click 3, then 1", "not in ascending order", "ascending, then descending", "Click the smallest number", "press the buttons in the order shown", "Increase the volume"] { XCTAssertNil(NumberOrder.wanted(s), s) }
    }
    func testSorting() {
        let up = "in ascending order"
        XCTAssertEqual(NumberOrder.sorted(["12", "-3", "4.5"], request: up), [1, 2, 0]); XCTAssertNil(NumberOrder.sorted(["1", "2", "3"], request: up), "right already"); XCTAssertNil(NumberOrder.sorted(["3", "1", "2"], request: "click 3, 1 and 2"))
        XCTAssertNil(NumberOrder.sorted(["3", "Tea", "1"], request: up)); XCTAssertNil(NumberOrder.sorted(["3 €", "1 €"], request: up)); XCTAssertNil(NumberOrder.sorted(["1,000", "5"], request: up), "a comma can mean two things"); XCTAssertEqual(NumberOrder.sorted(["1", "10", "9"], request: "in descending order"), [1, 2, 0])
    }
}

final class NoAnswerTests: XCTestCase {
    func testAStepWithoutAnAnswerIsNamedInTheCheck() {
        let t = Action.point(Pointing(.tap, [.init(at: .zero)], what: "x"))
        XCTAssertTrue(Steadier.noAnswer((t, "Clicked “x”, no change seen yet")).contains("may have missed")); XCTAssertEqual(Steadier.noAnswer((t, "Clicked “x”")), ""); XCTAssertEqual(Steadier.noAnswer(nil), ""); XCTAssertEqual(Steadier.noAnswer((.setText(element: 1, "a"), "Typed, no change seen yet")), "")
    }
}
