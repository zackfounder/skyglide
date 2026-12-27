import GlideKit
import XCTest
@testable import GlideBrain

final class LongTextTests: XCTestCase {
    private let log = (1...900).map { $0 == 400 ? "Error: connect ECONNREFUSED 127.0.0.1:6390" : "watching part \($0)" }.joined(separator: "\n")
    func testATerminalShowsItsEnd() {
        XCTAssertTrue(LongText.line(log, last: true).hasSuffix("watching part 900")); XCTAssertLessThanOrEqual(LongText.line(log, last: true).count, 3002); XCTAssertTrue(LongText.line(log, last: true).hasPrefix("… watching part ")); XCTAssertEqual(LongText.line(String(repeating: "a", count: 4000), last: true).count, 3002); XCTAssertEqual(LongText.line("short", last: true), "short"); XCTAssertTrue(LongText.line(log).hasPrefix("watching part 1\n"))
        XCTAssertTrue(LongText.isShell("com.apple.Terminal")); XCTAssertFalse(LongText.isShell("com.microsoft.VSCode")); XCTAssertFalse(LongText.isShell("com.apple.TextEdit"))
    }
    func testTheMiddleOfALongTextIsFound() {
        let app = AppRef(name: "Terminal", bundleID: "com.apple.Terminal", pid: 1), e = [ScreenElement(id: 1, role: "textarea", label: "shell", value: log)]
        let s = { (p: String) -> Snapshot in var s = Snapshot(app: app, window: "web", elements: e, text: "app Terminal, window \"web\"\ne1 textarea \"shell\" = \"\(LongText.line(self.log, last: true).replacingOccurrences(of: "\n", with: "\\n"))\""); s.page = p; return s }
        XCTAssertTrue(ScreenText.wrap(s(LongText.whole(e, shell: true)), about: "why did it fail", asked: false).contains("6390")); XCTAssertFalse(ScreenText.wrap(s(""), about: "why did it fail", asked: false).contains("6390"))
        XCTAssertTrue(LongText.whole([ScreenElement(id: 1, role: "textarea", label: "", value: "short"), ScreenElement(id: 2, role: "textarea", label: "", value: log, isWeb: true)], shell: false).isEmpty)
    }
}
