import XCTest
@testable import GlideActions
import GlideKit

final class FieldMapTests: XCTestCase {
    private func f(_ p: [Int], secret: Bool = false, web: Bool = true, search: Bool = false) -> FieldMap.Field { .init(path: p, secret: secret, web: web, search: search) }
    func testWhichFormAsks() {
        let login = [f([0], web: false), f([1, 0, 0]), f([1, 0, 1], secret: true)], club = [f([1, 3, 0]), f([1, 3, 1])]
        let alone = FieldMap(fields: login, web: true), both = FieldMap(fields: login + club, web: true)
        XCTAssertEqual(alone.asks(at: nil), .field); XCTAssertEqual(alone.asks(at: 1), .field); XCTAssertEqual(alone.asks(at: 2), .cursor); XCTAssertEqual(alone.asks(at: 0), .field, "the address bar is no form")
        XCTAssertEqual(both.asks(at: nil), .elsewhere); XCTAssertEqual(both.asks(at: 3), PageAsk.none); XCTAssertEqual(both.asks(at: 1), .field)
        XCTAssertEqual(FieldMap(fields: login + [f([1, 9], search: true)], web: true).asks(at: nil), .field, "a search box is no other form")
    }
    func testCutShortIsNeverNone() {
        XCTAssertEqual(FieldMap(fields: [], web: true, whole: false).asks(at: nil), .unknown); XCTAssertEqual(FieldMap(fields: [], web: true).asks(at: nil), PageAsk.none); XCTAssertEqual(FieldMap(fields: [], web: false, whole: false).asks(at: nil), PageAsk.none)
        XCTAssertEqual(FieldMap(fields: [f([1, 0], secret: true), f([2, 0])], web: true, whole: false).asks(at: nil), .field)
    }
}
