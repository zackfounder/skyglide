@_spi(GlideSafety) import GlideKit
import XCTest
@testable import GlideBrain

/// The page Skyglide made last comes back on plain words, without a model.
final class LastPageTests: XCTestCase {
    private final class Pages: PageShowing, @unchecked Sendable {
        var title: String?, shown = 0
        init(_ t: String?) { title = t }
        func begin(title: String, language: Language) async {}
        func quick(_ t: String) async {}
        func add(_ b: String) async -> Bool { true }
        func finish(note: String?) async {}
        func again() async -> String? { if title != nil { shown += 1 }; return title }
        func lastTitleOnly() async -> String? { title }
    }
    func testAskedForAgain() {
        for s in ["reopen the last one, the comparative table you did with all the flights", "show me that table again", "Show me the table again please", "bring back the table", "Can you bring that comparison back?", "reopen the chart you made", "show me the page you just made", "Show the last page", "open the table you made for me with the hotels", "show me your table again"] {
            XCTAssertEqual(PageAgain.read(s)?.french, false, s)
        }
        for s in ["remets le tableau", "Remets-moi le tableau", "rouvre le tableau comparatif que tu as fait avec tous les vols", "remontre-moi le tableau", "montre-moi encore ce tableau", "réaffiche le graphique", "Montre la dernière page", "Revoir la dernière page", "montre-moi le tableau que tu m'as fait", "remets la comparaison s'il te plaît", "tu peux rouvrir ton tableau ?", "remontre le tableau de tout à l'heure"] {
            XCTAssertEqual(PageAgain.read(s)?.french, true, s)
        }
    }
    func testAnotherRequest() {
        for s in ["reopen the last tab", "reopen the last one", "reopen the last page", "go back to the previous page", "open the last page of the pdf", "show me the table", "bring that table", "put the table back", "show me the table with the prices", "show me that table again and sort it by price", "show me that table again without the trains", "bring back the window", "open the page", "show me the Excel table again", "reopen the file you made", "make a comparison table of flights", "add a column to the table", "make that table again", "show me how the table was made",
                  "remets la musique", "rouvre l'onglet", "remets la page précédente", "rouvre la dernière page", "montre le tableau", "refais le tableau", "remets le tableau mais sans les trains", "ouvre la page", "rouvre le fichier", "remets le tableau dans Excel", "montre la table des matières", "affiche le tableau de bord"] { XCTAssertNil(PageAgain.read(s), s) }
    }
    func testItComesBackWithItsName() async {
        let p = Pages("Flights to Lisbon"), k = LastPageSkill(p)
        let a = await k.answer(Request(text: "show me that table again", origin: .voice)); XCTAssertEqual(a?.text, "Here is the last page: Flights to Lisbon"); XCTAssertEqual(a?.ok, true); XCTAssertEqual(p.shown, 1)
        let b = await k.answer(Request(text: "remets le tableau", origin: .typed)); XCTAssertEqual(b?.text, "Voici la dernière page\u{00A0}: Flights to Lisbon"); XCTAssertEqual(p.shown, 2)
        let c = await k.answer(Request(text: "open Safari", origin: .typed)); XCTAssertNil(c); XCTAssertEqual(p.shown, 2)
    }
    func testNoPageAnyMore() async {
        let k = LastPageSkill(Pages(nil))
        let a = await k.answer(Request(text: "reopen the last one, the comparative table you did with all the flights", origin: .voice)); XCTAssertEqual(a?.ok, false)
        let b = await k.answer(Request(text: "show me that table again", origin: .voice)); XCTAssertNil(b, "it may be a table on the screen")
    }
    /// The user's own words, and the page may have been made in the other language.
    func testTheFlightsComparisonComesBack() async {
        for title in ["Flights from Lyon to Porto, compared", "Comparatif des vols Lyon Porto"] {
            let p = Pages(title), k = LastPageSkill(p)
            for s in ["reopen the last flights comparison", "Reopen the last flight comparison please", "remets le comparatif des vols de tout à l'heure", "rouvre le tableau des vols"] { let a = await k.answer(Request(text: s, origin: .voice)); XCTAssertEqual(a?.ok, true, "\(s) for \(title)") }
            for s in ["reopen the last hotels comparison", "remets le comparatif des voitures de tout à l'heure"] { let a = await k.answer(Request(text: s, origin: .voice)); XCTAssertNil(a, s) }
        }
    }
    /// Ordinary requests that name "your" chart or overview of something. The last page must not take their place.
    func testOrdinaryRequestsAreNotTheLastPage() async {
        let p = Pages("Flights to Lisbon"), k = LastPageSkill(p)
        let new = ["give me your overview of the housing market", "show me your chart of oil prices", "give me your overview", "show me your comparison of iPhone and Pixel", "give me your comparison of the two offers", "can you show me your graph of the inflation in France", "show me your table of the planets", "give me a table of the planets", "show me your infographic about sleep", "I want to see your diagram of the water cycle", "please give me your overview of my week", "show me your oil chart", "get me your overview on electric cars", "bring me your comparison of the best laptops", "show me your page about Rome", "show me your pricing page", "display your chart for the last ten years", "could you show me your table with the train times", "show me the latest sales chart", "show me the last chart of gold", "pull up your overview of the news", "show me your diagram of a heart please",
                   "show me the chart of oil prices again", "bring back the overview of the housing market", "reopen the table about hotels in Rome", "show me the chart you made about inflation", "show me your chart of oil prices again",
                   "montre-moi ton graphique des prix du pétrole", "montre-moi ton comparatif des voitures électriques", "affiche ton tableau des planètes", "montre ton infographie sur le sommeil", "tu peux me faire un tableau des vols", "montre-moi votre schéma du cycle de l'eau", "affiche-moi ton graphique sur l'inflation", "je voudrais ton comparatif des deux offres", "ouvre ta page sur Rome", "montre-moi ton diagramme du cœur", "donne-moi ton avis sur le marché immobilier", "affiche le graphique des ventes", "montrez-moi votre tableau des horaires de train", "montre-moi ta comparaison des téléphones s'il te plaît",
                   "remets le graphique du pétrole", "rouvre le tableau des hôtels à Rome", "remontre-moi le graphique que tu as fait sur l'inflation", "réaffiche ton tableau des planètes"]
        XCTAssertGreaterThanOrEqual(new.count, 40)
        for s in new { let a = await k.answer(Request(text: s, origin: .voice)); XCTAssertNil(a, s) }
        XCTAssertEqual(p.shown, 0)
    }
    func testTheLastPageStillComesBackByItsSubject() async {
        let p = Pages("Flights to Lisbon"), k = LastPageSkill(p)
        let same = ["show me your table again", "show me your table", "show me that table again", "show me your table of flights again", "bring back your comparison of the flights to Lisbon", "reopen the table you made with all the flights", "show me the Lisbon table again", "show me the table with the prices again", "reopen the last one, the comparative table you did with all the hotels", "show me the table you made", "remontre-moi le tableau pour Lisbon", "remets ton tableau", "montre-moi ton tableau", "montre-moi encore ton tableau avec les prix"]
        for s in same { let a = await k.answer(Request(text: s, origin: .voice)); XCTAssertEqual(a?.ok, true, s) }
        XCTAssertEqual(p.shown, same.count)
        let q = Pages("Comparatif des vols Paris-Lisbonne"), vols = LastPageSkill(q); for s in ["rouvre le tableau comparatif que tu as fait avec tous les vols", "remets le tableau des vols"] { let a = await vols.answer(Request(text: s, origin: .voice)); XCTAssertEqual(a?.ok, true, s) }
        XCTAssertEqual(q.shown, 2); XCTAssertTrue(PageAgain.fits(["flight"], "Flights to Lisbon")); XCTAssertFalse(PageAgain.fits(["housing", "market"], "Stock market today")); XCTAssertTrue(PageAgain.fits(["oil"], ""))
    }
}
