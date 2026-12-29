import XCTest
@testable import GlideBrain

final class SharedRulesTests: XCTestCase {
    func testTheSeamGoesOnlyToAClaudeCodeThatKnowsIt() {
        for (path, knows) in [("/x/claude/versions/2.1.358", true), ("/x/claude/versions/2.1.275", true), ("/x/claude/versions/2.1.274", false), ("/x/claude/versions/2.0.900", false), ("/x/bin/claude", false)] { XCTAssertEqual(ClaudeProvider.knowsSeam(path), knows, path) }
        let marker = "__SYSTEM_PROMPT_DYNAMIC_BOUNDARY__"
        for p in [Prompts.strong, Prompts.sharp] {
            XCTAssertEqual(p.components(separatedBy: "\n").filter { $0 == marker }.count, 1); XCTAssertTrue(p.hasPrefix(Prompts.grammar))
            XCTAssertFalse(ClaudeProvider.fitted(p, "/x/bin/claude").contains(marker)); XCTAssertEqual(Prompts.forOpen(p), Prompts.open)
        }
        XCTAssertFalse(Prompts.fast.contains(marker))
    }
}
