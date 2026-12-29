import AppKit
import XCTest
@testable import GlideUI

@MainActor final class PillLevelTests: XCTestCase {
    func testThePillStaysAboveFullScreenPagesAndFloatingWindows() {
        let p = PillPanel()
        XCTAssertEqual(p.level, .statusBar); XCTAssertGreaterThan(p.level.rawValue, NSWindow.Level.modalPanel.rawValue)
        XCTAssertTrue(p.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary]))
    }
}
