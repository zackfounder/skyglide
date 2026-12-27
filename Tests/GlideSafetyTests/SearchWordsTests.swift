import XCTest
@testable import GlideSafety

/// An ordinary search is not a key, and a key does not pass as a search.
final class SearchWordsTests: XCTestCase {
    func testOrdinarySearchesAreNoKeys() {
        for q in ["q=Volt+kettle+K210+recall", "q=Best+iPhone+17+Pro+price+Paris", "search_query=McLaren+F1+2026+season+review", "q=train+Paris+Lyon+27+December+2026"] {
            XCTAssertNil(Secrets.find(in: "https://www.google.com/search?" + q), q); XCTAssertNil(Secrets.find(in: "https://www.google.com/search?hl=en&" + q), q)
        }
    }
    func testKeysAreStillFound() {
        for q in ["q=aB3dE5gH7jK9mN1pQ3rS5tU7", "q=aB3dE5gH7+jK9mN1pQ3+rS5tU7vW9", "q=A7f9+K2mQ+9xLp+3RtZ+Wq8e", "code=Volt+kettle+K210+recall", "q=my+key+aB3dE5gH7jK9mN1pQ3", "q=xJk9Lm+Pq2RsT4u+Vw6XyZ8a+Bc1", "q=wJalrXUtnFEMIK7MDENGbPx+RfiCYEXAMPLEKEY+a1", "q=sk-ant-api03+Volt+kettle+aBcDeFgHiJkLmNoPqRsT12"] {
            XCTAssertEqual(Secrets.find(in: "https://www.google.com/search?" + q), .key, q)
        }
        // Outside the words of an address, nothing changes.
        XCTAssertEqual(Secrets.find(in: "q=Volt+kettle+K210+recall"), .key); XCTAssertEqual(Secrets.find(in: "Volt+kettle+K210+recall"), .password, "a lone word of every class, as before")
    }
    /// Random keys with pluses in them, as base64 has.
    func testRandomKeysNeverPassAsSearches() {
        var g = SystemRandomNumberGenerator(); let a = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+")
        var passed = 0
        for _ in 0..<20000 { let k = String((0..<40).map { _ in a.randomElement(using: &g)! }); if Secrets.isSearch("q=" + k, in: "https://x.com/?q=" + k) { passed += 1 } }
        XCTAssertEqual(passed, 0)
    }
}
