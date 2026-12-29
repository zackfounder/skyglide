import XCTest
@testable import GlideKit

final class BackstageTests: XCTestCase {
    func testAsks() {
        for (said, left) in [("In the background, open Notes and write hello", "open Notes and write hello"), ("open Notes and write hello in the background", "open Notes and write hello"),
                             ("Sort my invoices, do it in the background.", "Sort my invoices"), ("Compare three scooters while I keep working", "Compare three scooters"),
                             ("work in the background: rename the files", "rename the files"), ("Range mes factures en arrière-plan", "Range mes factures"),
                             ("En arrière-plan, ouvre Notes", "ouvre Notes"), ("cherche un câble pendant que je travaille", "cherche un câble"), ("search for a cable without taking my mouse", "search for a cable"),
                             ("Put the files in a folder, do it in the background", "Put the files in a folder"), ("Make a poster while I work", "Make a poster")] {
            XCTAssertEqual(Backstage.read(said), left, said)
        }
    }
    /// The background of a picture, a page or a story is no wish to work behind the user's back.
    func testDoesNotAsk() {
        for s in ["Change the background to blue", "Draw a house with a mountain in the background", "Put a tree in the background", "Remove the background of this image", "Set a photo as my desktop background",
                  "In the background of the slide, use a light grey", "Mets un arbre en arrière-plan", "Change l'arrière-plan en bleu", "in the background", "Open Notes", "What is the background of this company?"] {
            XCTAssertNil(Backstage.read(s), s)
        }
    }
    func testOnlyItsOwnTaskEndsIt() {
        let b = Backstage(), one = UUID(), two = UUID(), a = AppRef(name: "A", bundleID: "a", pid: 1), n = AppRef(name: "N", bundleID: "n", pid: 2)
        b.move(to: a); XCTAssertNil(b.at); XCTAssertFalse(b.isOn)
        b.begin(one, in: a); b.move(to: n); XCTAssertEqual(b.at, n)
        b.begin(two, in: a); b.end(one); XCTAssertEqual(b.at, a); b.end(two); XCTAssertNil(b.at); XCTAssertFalse(b.isOn)
    }
}
