import XCTest
@testable import GlideVoice

final class ChosenNameTests: XCTestCase {
    override func tearDown() { WakeName.choose("Glide") }
    func testTheUsualNameKeepsItsSpellings() {
        for n in ["Glide", "glide", "Skyglide", "Sky Glide", ""] { WakeName.choose(n); XCTAssertEqual(WakeName.cut("Hey sky glide, open Notes"), "open Notes", n); XCTAssertEqual(WakeName.cut("Glide open Notes"), "open Notes", n) }
    }
    func testAChosenName() {
        WakeName.choose("Jarvis")
        for t in ["Hey Jarvis, open Notes", "Jarvis open Notes", "um, jarvis: open Notes", "Hey Jarvi open Notes", "Jarvis, Jarvis, open Notes"] { XCTAssertEqual(WakeName.cut(t), "open Notes", t) }
        for t in ["Hey glide open Notes", "Jarvis is a film", "Open Jarvis", "Harvest the notes"] { XCTAssertEqual(WakeName.cut(t), t) }
        XCTAssertTrue(WakeName.mayFollow("Hey Ja")); XCTAssertFalse(WakeName.mayFollow("Open Notes"))
    }
    /// One letter from the name, but the first word of an order: it keeps its verb, and nobody was called.
    func testAnOrderIsNotTheName() {
        for (name, t) in [("Owen", "Open Google"), ("Marc", "Mark all as read"), ("Cloé", "Close the window"), ("Louvre", "Ouvre Notes")] { WakeName.choose(name); XCTAssertEqual(WakeName.cut(t), t, name); XCTAssertNil(WakeName.find(t), name) }
        WakeName.choose("Marc"); for t in ["Hey Mark open Notes", "Mark, open Notes", "Marc open Notes"] { XCTAssertEqual(WakeName.cut(t), "open Notes", t) }
    }
    func testTwoWordsAndAccents() {
        WakeName.choose("Éclair Bleu"); XCTAssertEqual(WakeName.cut("hey eclair bleu ouvre Notes"), "ouvre Notes"); XCTAssertEqual(WakeName.cut("éclair ouvre Notes"), "éclair ouvre Notes")
        WakeName.choose("Max"); XCTAssertEqual(WakeName.cut("Mac open Notes"), "Mac open Notes")      // a short name must be exact
    }
}
