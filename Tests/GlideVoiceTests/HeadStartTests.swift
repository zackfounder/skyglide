import XCTest
import GlideKit
@testable import GlideVoice

final class HeadStartTests: XCTestCase {
    private let lane = FastInstantLane(apps: { ["Notes", "Mail", "Safari", "Google Chrome", "Calendar", "Spotify", "Migration Assistant"] })
    private func opens(_ s: String, _ settled: Bool = false, _ l: Language = .en) -> Action? { lane.opening(of: s, settled: settled, language: l) }

    func testTheFirstClauseIsTheHeadStart() {
        for s in ["open Notes and write", "Open Notes, then", "Hey Skyglide, open Notes and", "please open Notes then write", "Ouvre Notes et écris", "ouvre Notes puis"] { XCTAssertEqual(opens(s), .openApp("Notes"), s) }
        XCTAssertEqual(opens("open Google Chrome as a guest and go"), .openApp("Google Chrome"))
        XCTAssertEqual(opens("go on lichess and start"), .openURL("https://lichess.org")); XCTAssertEqual(opens("va sur YouTube et cherche"), .openURL("https://www.youtube.com"))
        XCTAssertEqual(opens("open Notes", true), .openApp("Notes"))
    }
    func testAnyDoubtWaits() {
        for s in ["don't open Notes and", "open Notes, no, Mail", "open Notes and actually Mail", "n'ouvre pas Notes et", "how do I open Notes and", "show me how to open Notes, then", "if it rains open Notes and", "open Notes and Mail?",
                  "ouvre Notes non plutôt Mail et", "open Notes, or Mail and", "ouvre Notes, ou Mail et", "évite Notes, ouvre Mail et", "tell Bob to open Notes and", "write open Notes and", "open Notes tomorrow and", "delete Notes and", "press save and", "open Migration Assistant and", "search cats on google and",
                  "find the file and open Notes and", "go to Mail and", "open the settings and", "open Photoshop and"] { XCTAssertNil(opens(s, true), s) }
        XCTAssertNil(opens("open Notes"), "without a pause the name may not be over"); XCTAssertNil(opens("open Google", true), "it may become Google Chrome"); XCTAssertNil(opens("open Notes in", true))
    }
    /// "Open up Google" is sure once the voice has rested, and so is "Can you go on Google?".
    func testALongPauseEndsTheName() {
        func long(_ s: String, _ l: Language = .en) -> Action? { lane.opening(of: s, settled: true, long: true, language: l) }
        for s in ["Open up Google", "open Google.", "Can you go on Google?", "Can you open Google and search up the last video from MrBeast?", "Tu peux ouvrir Google ?"] { XCTAssertEqual(long(s, s.hasPrefix("Tu") ? .fr : .en), .openURL("https://www.google.com"), s) }
        for s in ["don't open Google", "should I open Google?", "open Google or", "how can you open Google?", "open Notes in", "open Photoshop"] { XCTAssertNil(long(s), s) }
        let h = HeadStart(lane); XCTAssertNil(h.next("open up Google", settled: true, language: .en)); XCTAssertNotNil(h.next("open up Google", settled: true, long: true, language: .en)); XCTAssertNil(h.next("open up Google", settled: true, long: true, language: .en), "once"); XCTAssertEqual(h.next("open up Google and Mail and", settled: true, long: true, language: .en), .openApp("Mail"))
    }
    func testOnceAndOnlyWhenSettledOrSeenTwice() {
        let h = HeadStart(lane)
        XCTAssertNil(h.next("open Notes and", settled: false, language: .en)); XCTAssertEqual(h.next("open Notes and write", settled: false, language: .en), .openApp("Notes"))
        XCTAssertNil(h.next("open Notes and write a", settled: true, language: .en)); h.reset()
        XCTAssertEqual(h.next("open Mail and", settled: true, language: .en), .openApp("Mail")); h.reset()
        XCTAssertNil(h.next("open Mail and", settled: false, language: .en)); XCTAssertNil(h.next("open Notes and", settled: false, language: .en), "two drafts that disagree")
    }
    func testAllOfItHasBegun() {
        let h = HeadStart(lane); XCTAssertFalse(h.hasBegunAll(of: "open Notes", language: .en)); _ = h.next("open Notes", settled: true, language: .en)
        XCTAssertTrue(h.hasBegunAll(of: "Open Notes.", language: .en)); for s in ["open Notes and write", "open Mail", "open Notes and Mail"] { XCTAssertFalse(h.hasBegunAll(of: s, language: .en), s) }
        while h.next("open Notes and Mail", settled: true, long: true, language: .en) != nil {}; XCTAssertTrue(h.hasBegunAll(of: "open Notes and Mail", language: .en))
    }
    func testSeveralOpenings() {
        XCTAssertEqual(lane.several("Open Notes and Mail", language: .en), [.openApp("Notes"), .openApp("Mail")])
        XCTAssertEqual(lane.several("Hey Skyglide, open YouTube, Gmail and go on lichess, please.", language: .en), [.openURL("https://www.youtube.com"), .openURL("https://mail.google.com"), .openURL("https://lichess.org")])
        XCTAssertEqual(lane.several("Ouvre Notes et YouTube", language: .fr), [.openApp("Notes"), .openURL("https://www.youtube.com")])
        for s in ["Open Notes", "Open Notes and write a poem", "Open Notes and Photoshop", "Don't open Notes and Mail", "Open Notes and Notes", "Open Notes and delete Mail", "Notes and Mail", "Open Notes and Mail?", "Open Notes, Mail, Safari, YouTube and Gmail"] { XCTAssertEqual(lane.several(s, language: .en), [], s) }
        XCTAssertNil(lane.match("open Notes and Mail", language: .en, snapshot: nil))
    }
    func testSitesAndSearches() {
        func m(_ s: String) -> Action? { lane.match(s, language: .en, snapshot: nil) }
        XCTAssertEqual(m("Go on lichess"), .openURL("https://lichess.org")); XCTAssertEqual(m("open YouTube"), .openURL("https://www.youtube.com"))
        XCTAssertEqual(m("Search lo-fi beats on YouTube"), .openURL("https://www.youtube.com/results?search_query=lo+fi+beats")); XCTAssertEqual(m("google best pasta recipe"), .openURL("https://www.google.com/search?q=best+pasta+recipe"))
        XCTAssertEqual(m("Cherche recette de crêpes sur Google"), .openURL("https://www.google.com/search?q=recette+de+crepes")); XCTAssertEqual(m("search YouTube for cats"), .openURL("https://www.youtube.com/results?search_query=cats"))
        XCTAssertNotNil(m("search home decor on google")); XCTAssertEqual(m("open Spotify"), .openApp("Spotify")); XCTAssertEqual(m("open Google Chrome"), .openApp("Google Chrome"))
        for s in ["search this on google", "search cats on google and open the first one", "search for cats", "google chrome", "search 3.5 euros on google", "open some website", "go to the page", "search my mail on google", "google photos", "Google Meet", "open youtube in Safari", "search how to delete a file on google"] { XCTAssertNil(m(s), s) }
        XCTAssertTrue(lane.isHarmless("open YouTube", language: .en)); XCTAssertFalse(lane.isHarmless("google cats", language: .en))
    }
    func testBrowserPhrasesOnlyInABrowser() {
        func snap(_ id: String, _ labels: [String] = []) -> Snapshot { Snapshot(app: AppRef(name: "x", bundleID: id, pid: 1), window: "w", elements: labels.enumerated().map { ScreenElement(id: $0.offset + 1, role: "AXButton", label: $0.element) }, text: "") }
        let chrome = snap("com.google.Chrome")
        for (s, k) in [("new tab", "cmd+t"), ("Close this tab", "cmd+w"), ("ferme l'onglet", "cmd+w"), ("go back", "cmd+["), ("Reload the page", "cmd+r"), ("recharge la page", "cmd+r"), ("ouvre un nouvel onglet", "cmd+t")] {
            XCTAssertEqual(lane.match(s, language: .en, snapshot: chrome), .key(k), s); XCTAssertNil(lane.match(s, language: .en, snapshot: nil), s); XCTAssertNil(lane.match(s, language: .en, snapshot: snap("com.apple.mail")), s)
        }
        for s in ["close the window", "close all tabs", "close the other tab", "close", "don't close this tab", "press command W"] { XCTAssertNil(lane.match(s, language: .en, snapshot: chrome), s) }
        XCTAssertEqual(lane.match("pause the video", language: .en, snapshot: snap("com.google.Chrome", ["Mute", "Pause (k)"])), .press(element: 2)); XCTAssertNil(lane.match("pause", language: .en, snapshot: snap("com.google.Chrome", ["Pause", "Pause"])))
        XCTAssertNil(lane.match("play", language: .en, snapshot: chrome))
    }

    // MARK: More than the first
    private func all(_ s: String, long: Bool = false, _ l: Language = .en) -> [Action] { lane.openings(of: s, settled: true, long: long, language: l) }
    func testTheSecondAndTheThird() {
        let notes = Action.openApp("Notes"), mail = Action.openApp("Mail"), tube = Action.openURL("https://www.youtube.com")
        XCTAssertEqual(all("open Notes and Mail and"), [notes, mail]); XCTAssertEqual(all("open Notes, Mail and YouTube and write"), [notes, mail, tube])
        XCTAssertEqual(all("ouvre Notes et puis ouvre Mail et", .fr), [notes, mail]); XCTAssertEqual(all("open Notes then go on YouTube, then"), [notes, tube])
        XCTAssertEqual(all("open Safari and go on YouTube and"), [.openApp("Safari"), .openLink("https://www.youtube.com", app: "Safari")], "in the browser that was named")
        let h = HeadStart(lane); var got: [Action] = []
        for s in ["open Notes", "open Notes and", "open Notes and Mail", "open Notes and Mail and", "open Notes and Mail and YouTube and", "open Notes and Mail and YouTube and Calendar and"] { while let a = h.next(s, settled: true, language: .en) { got.append(a) } }
        XCTAssertEqual(got, [notes, mail, tube], "three, each once, in order")
    }
    func testAfterWhatIsNotCertainNothingStarts() {
        XCTAssertEqual(all("open Notes and write open Mail and"), [.openApp("Notes")]); XCTAssertEqual(all("open Notes and Photoshop and Mail and"), [.openApp("Notes")])
        for s in ["open Notes and don't open Mail and", "open Notes and Mail, no", "open Notes and if it rains Mail and", "open Notes and Mail or", "ouvre Notes et Mail, non"] { XCTAssertEqual(all(s, long: true), [], s) }
        let h = HeadStart(lane); XCTAssertEqual(h.next("open Notes and", settled: true, language: .en), .openApp("Notes"))
        XCTAssertNil(h.next("open Mail and Safari and", settled: true, language: .en), "the words before it changed")
    }
    func testInAnApp() {
        for (s, l) in [("in Chrome, open", Language.en), ("In Google Chrome open a new tab and", .en), ("dans Chrome, ouvre", .fr), ("using Google Chrome, find", .en)] { XCTAssertEqual(all(s, l), [.openApp("Google Chrome")], s) }
        XCTAssertEqual(all("in Notes, write a poem and open Mail and"), [.openApp("Notes")])
        for s in ["in two minutes, open", "in the morning, open Notes and", "in Photoshop, open", "in Notes or Mail, write", "with my brother, open Notes and", "in Notes"] { XCTAssertFalse(all(s).contains { if case .openApp = $0 { true } else { false } }, s) }
    }
    func testASearchStartsOnceItsWordsAreOver() {
        let cats = Action.openURL("https://www.google.com/search?q=cats")
        XCTAssertEqual(all("search cats on google", long: true), [cats]); XCTAssertEqual(all("search cats on google and then"), [cats]); XCTAssertEqual(all("search cats on google and open the first"), [cats]); XCTAssertEqual(all("cherche cats sur google puis", .fr), [cats])
        XCTAssertEqual(all("open Google and search for cats", long: true), [.openURL("https://www.google.com"), cats])
        for s in ["search cats on google", "search cats on google and", "search cats", "search cats on google and dogs"] { XCTAssertEqual(all(s), [], s) }
        for s in ["search 4242 4242 on google", "search my password on google", "don't search cats on google", "search cats on google, no", "search cats on google or", "search how to delete a file on google"] { XCTAssertEqual(all(s, long: true), [], s) }
    }
    func testScrollingWaitsForTheNextWords() {
        guard case .scroll(nil, let n)? = all("scroll down and").first else { return XCTFail("scrolls") }; XCTAssertLessThan(abs(n), 1000)
        XCTAssertEqual(all("scroll down, then").count, 1); XCTAssertEqual(all("descends et", .fr).count, 1)
        for s in ["scroll down", "scroll to the bottom and", "don't scroll down and", "scroll down, no"] { XCTAssertEqual(all(s), [], s) }
    }
}
