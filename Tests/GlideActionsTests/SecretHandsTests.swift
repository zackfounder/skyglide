import XCTest
import GlideKit
@testable import GlideActions

final class SecretHandsTests: XCTestCase {
    let v = SecretBytes("Zq7Rk2Xw9Lm4")
    func testReadBack() {
        let f = AXSecretFields.holds
        XCTAssertTrue(f(v, String(repeating: "•", count: 12), true)); XCTAssertFalse(f(v, String(repeating: "•", count: 11), true)); XCTAssertFalse(f(v, "", true)); XCTAssertFalse(f(v, "abcdefghijkl", true), "other text of the same length")
        XCTAssertTrue(f(v, "Zq7Rk2Xw9Lm4", false)); XCTAssertFalse(f(v, "Zq7Rk2Xw9Lm5", false)); XCTAssertFalse(f(v, String(repeating: "•", count: 12), false))
    }
    /// No answer in time does not mean that nothing was written.
    func testOnlyAClearNoMeansUntouched() {
        XCTAssertEqual(AXSecretFields.wrote(.success), .yes); for e in [AXError.cannotComplete, .failure] { XCTAssertEqual(AXSecretFields.wrote(e), .unsure) }
        for e in [AXError.attributeUnsupported, .illegalArgument, .invalidUIElement, .notImplemented, .apiDisabled] { XCTAssertEqual(AXSecretFields.wrote(e), .no) }
    }
    func testASearchThatWasCutShortIsNoAnswer() {
        XCTAssertNil(AXSecretFields.trouble(1, whole: true)); XCTAssertEqual(AXSecretFields.trouble(1, whole: false), .unsure); XCTAssertEqual(AXSecretFields.trouble(0, whole: false), .unsure); XCTAssertEqual(AXSecretFields.trouble(0, whole: true), .noField); XCTAssertEqual(AXSecretFields.trouble(2, whole: false), .manyFields)
    }
    func testAPageMayMoveButASiteMayNot() {
        let s = AXSecretFields.sites
        XCTAssertEqual(s(["https://a.com/x?y=1"]), s(["https://A.com/z"]))
        for o in ["http://a.com/x", "https://b.com/x", "https://a.com:444/x", ""] { XCTAssertNotEqual(s(["https://a.com/x"]), s([o]), o) }
        XCTAssertNotEqual(s(["https://a.com", "https://a.com"]), s(["https://a.com"]))
    }
    func testNothingIsFoundInAnAppThatIsGoneOrBlocked() async {
        let gone = AppRef(name: "Gone", bundleID: "com.example.gone", pid: 999_999), f = AXSecretFields(AXEyes(isBlocked: { _ in false })), blocked = AXSecretFields(AXEyes(isBlocked: { _ in true }))
        for x in [f, blocked] { do { _ = try await x.find(.password, in: gone); XCTFail() } catch {} }
        let spot = SecretSpot(id: 3, app: gone, window: "", label: "", role: "AXTextField", isSecure: true, isWeb: false, pages: [])
        let put = await f.put(v, in: spot, while: { true }), read = await f.read(spot); XCTAssertEqual(put, .moved); XCTAssertEqual(read.count, 0)
    }
}
