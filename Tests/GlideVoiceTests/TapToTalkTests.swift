import XCTest
@testable import GlideVoice

final class TapToTalkTests: XCTestCase {
    func testATapGoesOnAndAHoldWithWordsDoesNot() {
        XCTAssertTrue(TapToTalk.goesOn(held: 0.1, heard: "", words: "")); XCTAssertTrue(TapToTalk.goesOn(held: 1, heard: "", words: ""))
        XCTAssertTrue(TapToTalk.goesOn(held: 2, heard: "Hey Glide", words: ""), "only the name was said")
        XCTAssertFalse(TapToTalk.goesOn(held: 0.8, heard: "mute", words: "mute")); XCTAssertFalse(TapToTalk.goesOn(held: 3, heard: "", words: ""), "held in silence: the user changed their mind")
    }
    func testItEndsAfterThePauseAndNotInTheMiddle() {
        var t = TapToTalk(at: 0)
        XCTAssertEqual(t.next("", at: 3), .wait); XCTAssertEqual(t.next("open", at: 4), .wait); XCTAssertEqual(t.next("open", at: 5), .wait)
        XCTAssertEqual(t.next("open Google", at: 5.2), .wait); XCTAssertEqual(t.next("open Google", at: 6.4), .wait); XCTAssertEqual(t.next("open Google", at: 6.6), .finish)
    }
    func testWithoutAWordItCloses() { var t = TapToTalk(at: 0); XCTAssertEqual(t.next("", at: 5.9), .wait); XCTAssertEqual(t.next("", at: 6.1), .cancel) }
    func testItNeverStaysOpen() { var t = TapToTalk(at: 0); for i in 1...59 { XCTAssertEqual(t.next("word \(i)", at: Double(i)), .wait) }; XCTAssertEqual(t.next("more", at: 60.5), .finish) }
    func testNotWhileTypingOrWithACardOpen() {
        let h = HeardSoFar(); h.begin(mayGoOn: false); XCTAssertFalse(h.goesOn(held: 0.1)); h.begin(mayGoOn: true); XCTAssertTrue(h.goesOn(held: 0.1))
        h.set("mute", words: "mute"); XCTAssertFalse(h.goesOn(held: 0.5)); h.begin(mayGoOn: true); XCTAssertTrue(h.goesOn(held: 0.5), "a new press starts empty")
    }
}
