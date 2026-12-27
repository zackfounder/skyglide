import XCTest
@testable import GlideActions

/// What would be sent to a terminal. That it arrives in a real one is not tested here.
final class ShellTypingTests: XCTestCase {
    func testOnlyOnePlainLine() {
        XCTAssertEqual(AXHands.shellLine("npm test\n"), "npm test"); XCTAssertEqual(AXHands.shellLine("echo é"), "echo é")
        for t in ["", "\n", "a\nb", "a\rb", "a\u{3}", "a\u{1B}[A", "a\tb", "a\u{202E}b", String(repeating: "a", count: 1001)] { XCTAssertNil(AXHands.shellLine(t), t.debugDescription) }
    }
    func testThePiecesMakeTheLineAgain() {
        for t in ["npm run dev -- --port 4400", "git commit -m \"Été 👩‍💻 fini\"", "a"] {
            let p = AXHands.shellPieces(t); XCTAssertEqual(String(decoding: p.joined(), as: UTF16.self), t); XCTAssertTrue(p.allSatisfy { $0.count <= 16 })
        }
    }
}
