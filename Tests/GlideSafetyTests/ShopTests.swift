import CoreGraphics
import XCTest
import GlideKit
@testable import GlideSafety

/// "Find me a cable on Amazon" brought up "Pay or order this?" for the search button.
final class ShopTests: XCTestCase {
    private func at(_ id: Int, _ label: String, _ role: String, _ x: CGFloat, _ y: CGFloat = 60, w: CGFloat = 45, value: String? = nil) -> ScreenElement {
        ScreenElement(id: id, role: shortRole(role), label: label, value: value, isWeb: true, frame: CGRect(x: x, y: y, width: w, height: 40))
    }
    /// A shop's results page, with prices and the small cart at the side.
    private func shop(_ query: String = "usb c charger", title: String = "Amazon.fr : usb c", url: String = "amazon.fr/s?k=usb", extra: [ScreenElement] = [], focused: Bool = true, text: String = "Livraison gratuite\nPanier\nSous-total 24,99 €\nChargeur 19,99 €") -> Snapshot {
        snap(Apps.chrome, title, [bar(url), at(1, "Rechercher Amazon.fr", "AXTextField", 200, w: 600, value: query), at(2, "Go", "AXButton", 800), at(3, "Go", "AXButton", 800, 500), at(4, "", "AXButton", 500, 600), at(5, "Acheter maintenant", "AXButton", 900, 400, w: 160), at(6, "Continue", "AXButton", 900, 460, w: 160)] + extra, text: text + "\ne1 field \"Rechercher Amazon.fr\" = \"\(query)\"" + (focused ? " focused" : ""))
    }
    private let want = req("Find me a pack of USB C cables with a charger, under 30 euros")

    func testSearchingInAShopNeverAsks() async {
        let s = shop(), r = Rig(s, answer: { _ in false })
        for a in [Action.press(element: 2), .key("return"), .press(element: 1), .setText(element: 1, "usb c charger 65w")] { let v = await r.review(a, s, want); XCTAssertNotNil(v.authorized, "\(a) \(v)") }
        for u in ["https://www.amazon.fr/s?k=usb+c+charger+pack+europe", "https://www.ebay.fr/sch/i.html?_nkw=usb+c+charger", "https://www.etsy.com/search?q=lamp"] { XCTAssertEqual(assess(.openURL(u), s, want), .safe, u) }
        XCTAssertEqual(r.presenter.cards.count, 0)
    }
    func testBuyingStillAsks() async {
        let s = shop(), r = Rig(s, answer: { _ in false })
        let buy = await r.review(.press(element: 5), s, want); XCTAssertNil(buy.authorized); XCTAssertEqual(r.presenter.cards.count, 1)
        XCTAssertEqual(r.presenter.cards.first?.title, "Pay or order this?")
    }
    func testAtTheTillTheSameWordsAsk() {
        // Even with words left in the search box, a cart or a checkout page is about money.
        for s in [shop(title: "Votre panier"), shop(url: "amazon.fr/gp/buy/spc"), shop(text: "Total 24,99 €\nLivraison"), shop(text: "Mode de paiement\n24,99 €\nLivraison")] {
            guard case .ask(.pay, _) = assess(.press(element: 6), s, want) else { XCTFail("continue at \(s.window)"); continue }
            guard case .ask(.pay, _) = assess(.key("return"), s, want) else { XCTFail("return at \(s.window)"); continue }
        }
    }
    func testOnlyTheButtonBesideAFilledSearchBoxCounts() {
        func ask(_ a: Action, _ s: Snapshot) -> Bool { if case .ask = assess(a, s, want) { return true }; return false }
        XCTAssertTrue(ask(.press(element: 3), shop()), "the same word far away"); XCTAssertTrue(ask(.press(element: 4), shop()), "a button without a name")
        XCTAssertTrue(ask(.press(element: 2), shop("")), "an empty box")
        XCTAssertTrue(ask(.press(element: 2), shop(extra: [at(9, "Card number", "AXTextField", 200, 700, w: 300, value: "x")])), "something else is filled in")
        XCTAssertTrue(ask(.key("return"), shop(focused: false)), "the cursor may be on Buy now"); XCTAssertTrue(ask(.key("return"), shop("x\" focused", focused: false)), "a page cannot claim the focus")
        XCTAssertTrue(ask(.key("return"), shop(extra: [at(9, "Promo code", "AXTextField", 200, 700, w: 300, value: "WINTER")])))
    }
    func testAShopLinkCarriesNoWordsFromOtherApps() async {
        let r = Rig(shop()); _ = await r.review(.scroll(element: nil, lines: 1), snap(Apps.notes, "Notes", [], text: "code 482913"), req("scroll"))
        let v = await r.review(.openURL("https://www.amazon.fr/s?k=482913"), shop(), want); XCTAssertEqual(r.presenter.cards.count, 1, "\(v)")
    }
}
