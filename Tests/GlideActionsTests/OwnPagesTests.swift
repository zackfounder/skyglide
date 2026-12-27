import XCTest
import GlideKit
@testable import GlideActions

final class OwnPagesTests: XCTestCase {
    private typealias I = OwnPages.Item
    private func title(_ m: [[I]], _ p: BrowserPage, _ f: OwnPages.Family) -> String? { OwnPages.pick(m, p, f).map { m[$0.menu][$0.item].title } }
    /// The titles are the ones in Chrome's own language files, the keys the ones on its help page.
    func testChrome() {
        for fr in [false, true] {
            let m = [[I(title: fr ? "À propos de Google Chrome" : "About Google Chrome", key: "", modifiers: 0), I(title: fr ? "Paramètres…" : "Settings…", key: ",", modifiers: 0), I(title: fr ? "Effacer les données de navigation…" : "Delete Browsing Data…", key: "\u{8}", modifiers: 1)],
                     [I(title: fr ? "Afficher l'historique complet" : "Show Full History", key: "Y", modifiers: 0), I(title: "Downloads, a page I visited", key: "", modifiers: 0), I(title: "Extensions", key: "", modifiers: 0)].dropLast(1).map { $0 },
                     [I(title: fr ? "Gestionnaire de favoris" : "Bookmark Manager", key: "B", modifiers: 2)], [I(title: fr ? "Téléchargements" : "Downloads", key: "J", modifiers: 1), I(title: "Extensions", key: "", modifiers: 0)]]
            XCTAssertEqual(title(m, .history, .chromium), m[1][0].title); XCTAssertEqual(title(m, .downloads, .chromium), m[3][0].title); XCTAssertEqual(title(m, .bookmarks, .chromium), m[2][0].title)
            XCTAssertEqual(title(m, .extensions, .chromium), "Extensions"); XCTAssertEqual(title(m, .settings, .chromium), m[0][1].title)
        }
    }
    func testSafariAndNothingThatClears() {
        let m = [[I(title: "Settings…", key: ",", modifiers: 0)], [I(title: "Show All History", key: "y", modifiers: 0), I(title: "Clear History…", key: "", modifiers: 0)], [I(title: "Show Downloads", key: "l", modifiers: 2)], [I(title: "Show Bookmarks", key: "", modifiers: 0)]]
        XCTAssertEqual(title(m, .history, .safari), "Show All History"); XCTAssertEqual(title(m, .downloads, .safari), "Show Downloads"); XCTAssertEqual(title(m, .bookmarks, .safari), "Show Bookmarks"); XCTAssertEqual(title(m, .extensions, .safari), "Settings…")
        XCTAssertNil(title([[I(title: "Clear History…", key: "y", modifiers: 0)]], .history, .chromium)); XCTAssertNil(title([[I(title: "Something", key: "", modifiers: 0)]], .history, .firefox))
    }
}
