import ApplicationServices
import XCTest
@testable import GlideActions

/// Which controls are listed when a window holds too many. Made-up controls, no app is read.
final class RankingTests: XCTestCase {
    private let any = AXUIElementCreateApplication(getpid())
    private func entry(_ label: String, _ name: String = "button", score: Int = 50, row: String? = nil, web: Bool = true) -> Entry {
        Entry(element: any, axRole: "AXButton", name: name, label: label, value: nil, isOn: nil, web: web, frame: nil, row: row.map { (any, $0) }, score: score, tail: "")
    }
    private func pick(_ all: [Entry], _ words: Set<String>, limit: Int = 120) -> [String] { let focus = AXEyes.words(words); return AXEyes.choose(all, limit: limit, hits: all.map { $0.fits(focus) }).map(\.label) }

    func testTheMatchingOneOf400IsAlwaysListed() {
        for place in [0, 1, 119, 120, 250, 399] {
            var all = (0..<400).map { entry("Menu \($0)") }
            all[place] = entry("Bouilloires électriques", "link", score: 10)          // out of sight
            let out = pick(all, ["bouilloire"])
            XCTAssert(out.contains("Bouilloires électriques"), "\(place)")
            XCTAssertEqual(out.filter { $0 != "Bouilloires électriques" }, (0..<400).filter { $0 != place }.prefix(120).map { "Menu \($0)" })      // screen order kept
        }
    }
    func testACommonWordDoesNotPushOutTheRareOne() {
        var all = (0..<400).map { entry("Add item \($0) to cart") }
        all[390] = entry("Add kettle to cart", score: 10); all.append(entry("Email", "field")); all.append(entry("Search", "field", score: 150))
        let out = pick(all, ["add", "kettle", "cart"])
        XCTAssert(out.contains("Add kettle to cart") && out.contains("Search")); XCTAssertEqual(out.count, 121)
        // Unless none of them is listed.
        let far = (0..<130).map { entry("Menu \($0)") } + (0..<100).map { entry("Add item \($0)", score: 10) }
        XCTAssertEqual(pick(far, ["add"]).filter { $0.hasPrefix("Add") }.count, 30)
    }
    /// The safety rules read this list: fields, warnings and the address bar must not make room for matches.
    func testMatchesNeverTakeAPlace() {
        var all = [entry("Address and search bar", "field", web: false), entry("To", "field"), entry("Subject", "field")] + (0..<117).map { entry("Menu \($0)") }
        for w in ["blue", "red", "kettle", "mug"] { all += (0..<40).map { entry("\(w) \($0)") } }
        let plain = pick(all, []), out = pick(all, ["blue", "red", "kettle", "mug"])
        XCTAssertEqual(plain.count, 120); XCTAssertEqual(out.count, 150); XCTAssertEqual(Array(out.prefix(120)), plain)
    }
    func testACrowdedPageKeepsTheAddressBar() {
        for bar in [entry("Address and search bar", "field", web: false), entry("Address bar security bank.example / x", "button", web: false)] {
            XCTAssert(pick((0..<400).map { entry("Menu \($0)") } + [bar], []).contains(bar.label))
        }
    }
    /// Seen for real: 60 open tabs took half the list, the letters along a chess board were cut off, and the chess player never started.
    func testManyTabsDoNotPushOutThePage() {
        func tab(_ i: Int, _ on: Bool) -> Entry { Entry(element: any, axRole: "AXRadioButton", name: "tab", label: "Tab \(i)", value: nil, isOn: on, web: false, frame: nil, row: nil, score: 50, tail: on ? " selected" : "") }
        let marks = "abcdefgh12345678".map { entry(String($0), "text", score: 30) }
        let all = (0..<90).map { tab($0, $0 == 40) } + (0..<30).map { entry("Link \($0)", "link") } + marks + (0..<80).map { entry("move \($0)", "text", score: 30) }
        let out = pick(all, [])
        XCTAssert(marks.allSatisfy { out.contains($0.label) }); XCTAssert(out.contains("Tab 40") && out.contains("Tab 39") && out.contains("Link 29")); XCTAssertFalse(out.contains("Tab 5"))
        XCTAssert(pick(all, ["tab 5"]).contains("Tab 5"), "a tab the request names is still listed")
        XCTAssertEqual(pick((0..<90).map { tab($0, false) }, []).count, 90)
    }
    func testCountOfWhatIsLeftOut() {
        XCTAssertNil(AXEyes.leftOut(0, cutShort: false)); XCTAssertEqual(AXEyes.leftOut(1, cutShort: false), "1 more element not listed"); XCTAssertEqual(AXEyes.leftOut(37, cutShort: false), "37 more elements not listed")
        XCTAssertEqual(AXEyes.leftOut(0, cutShort: true), "more elements not listed"); XCTAssertEqual(AXEyes.leftOut(231, cutShort: true), AXEyes.leftOut(274, cutShort: true))
    }
    func testSecondLook() {
        let t = Date(), focus: Set = ["add", "cart", "kettle"]; var s = SecondLook()
        XCTAssertFalse(s.isDue("", focus: [], seen: [], now: t)); XCTAssertFalse(s.isDue("a", focus: focus, seen: focus, now: t))
        XCTAssert(s.isDue("a", focus: focus, seen: ["cart"], now: t), "one word in the header does not stand for the rest")
        s.note("a", gained: [], seen: ["cart"], now: t)
        XCTAssertFalse(s.helps("a")); XCTAssertFalse(s.isDue("a", focus: focus, seen: ["cart"], now: t + 9)); XCTAssert(s.isDue("a", focus: focus, seen: ["cart"], now: t + 10)); XCTAssert(s.isDue("b", focus: focus, seen: ["cart"], now: t))
        s.note("a", gained: ["kettle"], seen: ["cart"], now: t); XCTAssert(s.helps("a")); XCTAssertFalse(s.helps("b"))
        s.keep(["cart", "kettle"]); XCTAssert(s.helps("a")); s.keep(["cart"]); XCTAssertFalse(s.helps("a"))
        s.note("a", gained: [], seen: [], now: t); XCTAssert(s.isDue("a", focus: focus, seen: [], now: t + 2))
    }
    func testNoWordsKeepsTheOldOrder() {
        let all = (0..<200).map { entry("B \($0)", score: $0 % 2 == 0 ? 30 : 50) }
        XCTAssertEqual(pick(all, []), pick(all, ["nothing"])); XCTAssertEqual(pick(all, [], limit: 100), all.filter { $0.score == 50 }.map(\.label))
        XCTAssertEqual(pick(Array(all.prefix(50)), ["3"]).count, 50)
    }
    func testRowsCountAndPlainTextDoesNot() {
        var all = (0..<300).map { entry("Menu \($0)") }
        all.append(entry("Remove", score: 10, row: "Kettle | 29 €")); all.append(entry("Kettle news", "heading", score: 10))
        let out = pick(all, ["kettle"]); XCTAssert(out.contains("Remove")); XCTAssertFalse(out.contains("Kettle news"))
    }
    func testAddressHoldsNoQuery() {
        for (url, want) in [("https://shop.example/a/b?q=secret&key=1#part", "shop.example/a/b"), ("https://user:word@shop.example:8080/x", "shop.example/x"), ("https://shop.example/?s=1", "shop.example"),
                            ("https://shop.example/a%0Ae1%20b", "shop.example/a%0Ae1%20b"), ("https://bank.example/a;jsessionid=9F3/b%3Bkey=1", "bank.example/a/b"), ("about:blank", ""), ("file:///Users/me/private.html", ""), ("data:text/html,secret", ""), ("", "")] {
            XCTAssertEqual(AXEyes.address(url), want, url)
        }
        XCTAssertEqual(AXEyes.address(nil), "")
    }
}
