import GlideKit
import XCTest
@testable import GlideVoice

final class FastInstantLaneTests: XCTestCase {
    static let apps = ["Notes", "Mail", "Safari", "Google Chrome", "Visual Studio Code", "Calendar", "Finder", "System Settings", "WhatsApp", "zoom.us",
                       "Music", "Messages", "Final Cut Pro", "Final-Cut Pro", "Terminal", "Post"]
    let lane = FastInstantLane(apps: { FastInstantLaneTests.apps })
    let screen = Snapshot(app: AppRef(name: "Test", bundleID: "test.app", pid: 1), window: "Main", elements: [
        ScreenElement(id: 1, role: "button", label: "Reply"),
        ScreenElement(id: 2, role: "AXButton", label: "New Note"),
        ScreenElement(id: 3, role: "button", label: "Open"),
        ScreenElement(id: 4, role: "button", label: "Open"),
        ScreenElement(id: 5, role: "text", label: "Welcome"),
        ScreenElement(id: 6, role: "button", label: "Send"),
        ScreenElement(id: 7, role: "link", label: "Details"),
        ScreenElement(id: 8, role: "button", label: "Details"),
        ScreenElement(id: 9, role: "button", label: "Aperçu…"),
        ScreenElement(id: 10, role: "button", label: "Don't Save"),
        ScreenElement(id: 11, role: "button", label: "Space"),
        ScreenElement(id: 12, role: "button", label: "Terms and Conditions"),
        ScreenElement(id: 13, role: "button", label: "C++"),
        ScreenElement(id: 14, role: "button", label: "?"),
        ScreenElement(id: 15, role: "checkbox", label: "Mode sombre"),
        ScreenElement(id: 16, role: "field", label: "Search"),
        ScreenElement(id: 17, role: "button", label: "Delete Account"),
        ScreenElement(id: 18, role: "button", label: "Home"),
        ScreenElement(id: 19, role: "button", label: "Home Button"),
    ], text: "")

    private func check(_ cases: [(String, Action)], _ l: Language, line: UInt = #line) {
        for (said, want) in cases { XCTAssertEqual(lane.match(said, language: l, snapshot: screen), want, "\"\(said)\"", line: line) }
    }
    private func checkNil(_ cases: [String], _ l: Language, line: UInt = #line) {
        for said in cases { XCTAssertNil(lane.match(said, language: l, snapshot: screen), "\"\(said)\"", line: line) }
    }

    func testEnglishMatches() {
        check([
            ("scroll down", .scroll(element: nil, lines: 10)), ("Scroll down.", .scroll(element: nil, lines: 10)),
            ("Can you scroll down a bit, please?", .scroll(element: nil, lines: 4)), ("scroll up a lot", .scroll(element: nil, lines: -25)),
            ("scroll up again", .scroll(element: nil, lines: -10)), ("scroll down 20 lines", .scroll(element: nil, lines: 20)),
            ("scroll down by two pages", .scroll(element: nil, lines: 50)), ("page down", .scroll(element: nil, lines: 10)),
            ("scroll to the bottom", .scroll(element: nil, lines: 1000)), ("Scroll to the top.", .scroll(element: nil, lines: -1000)),
            ("open Notes", .openApp("Notes")), ("Please open the Notes app.", .openApp("Notes")), ("open chrome", .openApp("Google Chrome")),
            ("Launch VS Code", .openApp("Visual Studio Code")), ("open whats app", .openApp("WhatsApp")), ("open what's app", .openApp("WhatsApp")),
            ("open zoom", .openApp("zoom.us")), ("open Zoom.us", .openApp("zoom.us")), ("open system settings", .openApp("System Settings")),
            ("Okay, open Safari, thank you!", .openApp("Safari")), ("um, open mail for me", .openApp("Mail")),
            ("switch to Safari", .switchTo("Safari")), ("switch back to the terminal", .switchTo("Terminal")),
            ("press escape", .key("escape")), ("hit enter", .key("return")), ("press the tab key", .key("tab")), ("press the down arrow", .key("down")),
            ("press command N", .key("cmd+n")), ("press Command-Shift-Z", .key("cmd+shift+z")), ("press cmd+c", .key("cmd+c")), ("press ⌘V", .key("cmd+v")),
            ("click Reply", .press(element: 1)), ("Click on the reply button.", .press(element: 1)), ("click new note", .press(element: 2)),
            ("press reply", .press(element: 1)), ("click the details link", .press(element: 7)), ("click the details button", .press(element: 8)),
            ("click C++", .press(element: 13)), ("click Terms and Conditions", .press(element: 12)),
        ], .en)
    }

    func testFrenchMatches() {
        check([
            ("défile vers le bas", .scroll(element: nil, lines: 10)), ("Descends un peu.", .scroll(element: nil, lines: 4)),
            ("Descends la page, s'il te plaît.", .scroll(element: nil, lines: 10)), ("remonte beaucoup", .scroll(element: nil, lines: -25)),
            ("fais défiler vers le haut", .scroll(element: nil, lines: -10)), ("descends de vingt lignes", .scroll(element: nil, lines: 20)),
            ("descends tout en bas", .scroll(element: nil, lines: 1000)), ("Remonte tout en haut", .scroll(element: nil, lines: -1000)),
            ("ouvre Notes", .openApp("Notes")), ("Peux-tu ouvrir Notes ?", .openApp("Notes")), ("Ouvre l'application Safari.", .openApp("Safari")),
            ("ouvre l’app Safari", .openApp("Safari")), ("lance Chrome s’il te plaît", .openApp("Google Chrome")), ("ouvre le calendrier", .openApp("Calendar")),
            ("ouvre réglages système", .openApp("System Settings")), ("est-ce que tu peux ouvrir Mail, merci", .openApp("Mail")),
            ("passe à Safari", .switchTo("Safari")), ("bascule sur Mail", .switchTo("Mail")),
            ("appuie sur échap", .key("escape")), ("appuie sur espace", .key("space")), ("appuie sur la touche entrée", .key("return")), ("appuie sur commande C", .key("cmd+c")),
            ("Appuyez sur la flèche du bas.", .key("down")), ("appuie sur commande majuscule Z", .key("cmd+shift+z")),
            ("clique sur aperçu", .press(element: 9)), ("Clique sur le bouton Aperçu.", .press(element: 9)), ("clique sur la case mode sombre", .press(element: 15)),
        ], .fr)
    }

    func testEnglishNearMissesReturnNil() {
        checkNil([
            "", " ", ".", "please", "scroll", "scroll down and click reply", "scroll down then stop", "open Notes and then write hello", "open Notes, then Mail",
            "open Notes and Mail", "open Notes. Open Mail.", "Open Notes, Mail", "open notes or mail", "open note", "open my notes from yesterday", "open the file report", "open it",
            "open settings", "open Final Cut Pro", "open Post", "open Photoshop", "don't open Notes", "do not open Notes", "should I open Notes", "how do I open Notes",
            "write open Notes", "I opened Notes", "when I open Notes it crashes", "scroll down on the left panel", "scroll down 5000 lines", "scroll down until you see the price",
            "scroll sideways", "switch to", "switch to dark mode", "switch to the other window", "go to Mail",
            "click", "click it", "click here", "click the button", "click open", "click details", "click welcome", "click search", "click send", "press send", "press the send button",
            "click delete account", "click don't save", "click replay", "click repl", "click reply twice", "click reply and send", "click reply; close", "click the home button",
            "click c", "click ?", "press space", "press command Q", "press command W", "press command delete", "press command return", "press option F4", "press tab three times", "press delete",
            "send the email", "delete this", "buy it", "click OK", "click yes", "sign in", "close the window", "quit Notes", "never click reply", "click reply if it is Marie",
        ], .en)
    }

    func testFrenchNearMissesReturnNil() {
        checkNil([
            "défile", "monte le son", "descends et clique sur aperçu", "descends puis clique sur aperçu", "ouvre Notes et écris bonjour", "ouvre Notes et puis Mail", "ouvre Notes ensuite Mail",
            "ouvre Notes, écris bonjour", "ouvre Notes. Ouvre Mail.", "n'ouvre pas Notes", "ne clique pas sur aperçu", "ouvre le fichier", "ouvre-le", "ouvre mes notes d'hier", "ouvre réglages",
            "comment ouvrir Notes", "j'ai ouvert Notes", "passe à la suite", "passe à autre chose", "va sur Mail", "clique ici", "clique dessus", "clique sur le bouton", "clique sur envoyer",
            "clique sur supprimer", "clique sur valider", "envoie le mail", "supprime ça", "achète-le", "ferme la fenêtre", "quitte Notes", "appuie sur envoyer", "appuie sur supprimer",
            "appuie sur commande Q", "clique sur aperçus", "descends jusqu'au prix", "descends dans la liste de gauche",
        ], .fr)
    }

    func testClickNeedsASnapshotAndEitherLanguageWorks() {
        XCTAssertNil(lane.match("click Reply", language: .en, snapshot: nil))
        XCTAssertEqual(lane.match("press space", language: .en, snapshot: nil), .key("space"))
        XCTAssertEqual(lane.match("ouvre Notes", language: .en, snapshot: nil), .openApp("Notes"))
        XCTAssertEqual(lane.match("open Notes", language: .fr, snapshot: nil), .openApp("Notes"))
    }

    func testEverySensitiveWordBlocksAButtonWithThatName() {
        for word in FastInstantLane.sensitive {
            let s = Snapshot(app: screen.app, window: "", elements: [ScreenElement(id: 1, role: "button", label: word)], text: "")
            for verb in ["click", "press", "clique sur", "appuie sur"] { XCTAssertNil(lane.match("\(verb) \(word)", language: .en, snapshot: s), word) }
        }
    }

    func testOnlyHarmlessCommandsMayStartEarly() {
        for s in ["Open Notes.", "switch to Safari", "scroll down", "ouvre Notes", "Passe à Safari.", "descends un peu"] { XCTAssertTrue(lane.isHarmless(s, language: .en), s) }
        for s in ["open Notes and", "open Notes and write hello", "ouvre Notes et", "ouvre Notes et écris bonjour", "press enter", "appuie sur entrée", "press command Z", "click Reply",
                  "send it", "envoie le mail", "open", "ouvre", ""] { XCTAssertFalse(lane.isHarmless(s, language: .en), s) }
        XCTAssertFalse(FastInstantLane(apps: { ["Migration Assistant"] }).isHarmless("open Migration Assistant", language: .en))
    }

    func testInstalledAppScan() {
        let names = InstalledApps().scan()
        XCTAssertTrue(names.contains("Safari") || names.contains("Notes"))
        XCTAssertFalse(names.contains { $0.hasSuffix(".app") })
    }

    func testMatchIsFast() {
        let start = Date()
        for _ in 0..<200 { _ = lane.match("Can you click on the reply button, please?", language: .en, snapshot: screen) }
        let ms = Date().timeIntervalSince(start) * 1000 / 200
        print("MEASURED lane match: \(String(format: "%.3f", ms)) ms")
        XCTAssertLessThan(ms, 20)
    }
}
