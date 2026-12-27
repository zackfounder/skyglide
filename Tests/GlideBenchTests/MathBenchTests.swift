import XCTest
@testable import GlideBench

final class MathBenchTests: XCTestCase {
    func testTheSuite() { XCTAssertEqual(MathSuite.first.count, 40); XCTAssertEqual(MathSuite.fresh.count, 20); XCTAssertEqual(Set(MathSuite.all.map(\.id)).count, 60); XCTAssertTrue(MathSuite.all.allSatisfy { $0.proof == $0.want.isEmpty }) }
    func testTheJudge() {
        let t = MathTask(id: "a", topic: "", text: "", french: false, fresh: false, want: [["1/6", "16.7"]]); XCTAssertTrue(MathBench.right("It is \\frac{1}{6}", t)); XCTAssertTrue(MathBench.right("16,7 %", t)); XCTAssertFalse(MathBench.right("11/6", t)); XCTAssertFalse(MathBench.right("1/60", t))
        XCTAssertTrue(MathBench.isSure("done", "x = 2")); XCTAssertFalse(MathBench.isSure("done", "x = 2 (not checked by a second calculation)")); XCTAssertFalse(MathBench.isSure("done", "3 (pas vérifié par un second calcul)")); XCTAssertFalse(MathBench.isSure("needsHelp", "x"))
    }
}
