import XCTest
import GlideKit
@testable import GlideBrain

final class ArithmeticTests: XCTestCase {
    func testReadsPlainSums() {
        for (s, l, want) in [("What is 48 times 17? Work it out in Calculator", Language.en, 816.0), ("6 times 5 divided by 3", .en, 10), ("calculate 12 plus 30.", .en, 42), ("what's 2 + 3 × 4?", .en, 14),
                             ("20 percent of 1200", .en, 240), ("What is 1,200 minus 1", .en, 1199), ("six times five", .en, 30), ("10/4", .en, 2.5), ("how much is 7x8 please", .en, 56),
                             ("combien font 6 fois 7 ?", .fr, 42), ("calcule 3,5 plus 1", .fr, 4.5), ("20 % de 1 200 dans la calculatrice", .fr, 240), ("neuf moins deux", .fr, 7)] {
            guard let a = Arithmetic.parse(s, l) else { XCTFail(s); continue }
            XCTAssertEqual(a.result, want, accuracy: 1e-9, s)
        }
    }
    func testLeavesEverythingElseToTheModel() {
        for s in ["what is 24/12/2026", "call 06-12-34-56", "what is the budget plus 20", "add 5 to the list", "10 divided by 0", "what is 5", "write 2 plus 2 in TextEdit", "open Calculator", "200 plus 10 percent", "times 4", "how many times 4"] {
            XCTAssertNil(Arithmetic.parse(s, .en), s)
        }
    }
    func testComparesWithTheDisplay() {
        let a = Arithmetic.parse("42 times 53", .en)!
        XCTAssertTrue(a.matches("\u{200E}2\u{202F}226")); XCTAssertTrue(a.matches("2,226")); XCTAssertTrue(a.matches("2.226")); XCTAssertFalse(a.matches("2227")); XCTAssertFalse(a.matches("42×53")); XCTAssertFalse(a.matches(""))
        XCTAssertTrue(Arithmetic.parse("10 divided by 3", .en)!.matches("3,33333333333")); XCTAssertEqual(a.sentence(.en), "42 × 53 = 2,226")
        XCTAssertEqual(Arithmetic.parse("20% of 1200", .en)!.keys.last?.first, "percent")
    }
}
