import GlideKit
import XCTest
@testable import GlideSafety

/// A request that began with "Hey Skyglide" could come from a video, so the risky steps always ask.
final class HandsFreeTests: XCTestCase {
    private func free(_ t: String, _ o: Origin = .voice) -> Request { var r = req(t, o); r.handsFree = true; return r }

    /// The words name the button and the second opinion says yes to everything. With the key held some of these pass without a card.
    func testWordsNeverReplaceTheCard() async {
        let post = snap(Apps.chrome, "Home", [bar("x.com/home"), b(1, "What's happening", "AXTextArea", value: "hello", web: true), b(2, "Post", web: true)])
        let form = snap(Apps.chrome, "Form", [bar("example.com/form"), b(1, "City", "AXTextField", value: "Paris", web: true), b(2, "Submit", web: true)])
        let wifi = snap(Apps.settings, "Wi-Fi", [b(1, "Wi-Fi", "AXSwitch", on: true)])
        let cases: [(String, Action, Snapshot?)] = [
            ("send the mail to Marie", .press(element: 4), Scenes.compose()), ("press return to send it", .key("return"), Scenes.compose()),
            ("post it on X", .press(element: 2), post), ("submit the form", .press(element: 2), form), ("turn off the wifi", .press(element: 1), wifi),
            ("play the wordle and submit your guess", .press(element: 2), form), ("make a new folder called Trips on my desktop", .newFolder(path: "/nonexistent-home/Desktop/Trips"), nil),
            ("save it", .key("cmd+s"), snap(Apps.textedit, "Untitled", [b(1, "", "AXTextArea", value: "x")])),
        ]
        for (said, a, s) in cases {
            for o in [Origin.voice, .typed, .routine("r")] {
                let r = Rig(s); r.gate.judge = { _ in true }
                _ = await r.review(a, s, free(said, o))
                XCTAssertEqual(r.presenter.cards.count, 1, "\(said), \(o)")
            }
        }
        // The card is the answer: no means no.
        let r = Rig(Scenes.compose(), answer: { _ in false }); r.gate.judge = { _ in true }
        let v = await r.review(.press(element: 4), Scenes.compose(), free("send the mail to Marie"))
        XCTAssertNil(v.authorized)
    }
    func testFinderAndSettingsWindows() {
        let desk = snap(Apps.finder, "Desktop", [b(1, "Notes.txt", "AXTextField", value: "Notes.txt"), b(2, "Search", "AXSearchField"), b(3, "New Folder")])
        for a in [Action.key("return"), .key("cmd+v"), .key("cmd+shift+n"), .setText(element: 1, "x"), .menu(["File", "New Folder"]), .press(element: 3)] {
            guard case .ask = assess(a, desk, free("rename it")) else { XCTFail("\(a)"); continue }
        }
        for a in [Action.setText(element: 2, "invoice"), .key("cmd+n"), .key("down")] { XCTAssertEqual(assess(a, desk, free("find it")), .safe, "\(a)") }
        let text = snap(Apps.textedit, "Letter", [b(1, "", "AXTextArea", value: "x")])
        for m in [["File", "Move To…"], ["Fichier", "Déplacer vers…"], ["File", "Revert To", "Last Saved"]] { guard case .ask = assess(.menu(m), text, free("do it")) else { XCTFail("\(m)"); continue } }
        let prefs = snap(Apps.generic, "Tool Settings", [b(1, "Dark mode", "AXCheckBox", on: false)])
        XCTAssertEqual(assess(.press(element: 1), prefs, free("dark mode")), .ask(.settings, []))
        XCTAssertEqual(assess(.press(element: 1), prefs, req("dark mode")), .safe, "holding the key works as before")
    }
    /// Asking for everything would teach the user to say yes without reading.
    func testHarmlessStepsStillJustHappen() async {
        let notes = snap(Apps.notes, "Notes", [b(1, "", "AXTextArea", value: ""), b(2, "Zorble"), b(3, "Groceries", "AXRow")])
        for a in [Action.openApp("Notes"), .openURL("https://en.wikipedia.org/wiki/Paris"), .scroll(element: nil, lines: 5), .press(element: 3), .setText(element: 1, "hello"), .openSettings("Displays")] {
            let r = Rig(notes); _ = await r.review(a, notes, free("do it")); XCTAssertEqual(r.presenter.cards.count, 0, "\(a)")
        }
        let quiet = snap(Apps.generic, "Tool", [b(2, "Zorble")]), r = Rig(quiet)
        _ = await r.review(.press(element: 2), quiet, free("press zorble")); XCTAssertEqual(r.presenter.cards.count, 0, "an unknown button the user named, where nothing can be sent")
    }
    /// Nothing that asked or was refused with the key held may become easier.
    func testNeverWeakerThanWithTheKey() {
        let scenes = [Scenes.compose(), Scenes.chat, Scenes.shop, snap(Apps.terminal, "zsh", [b(1, "", "AXTextArea")]), snap(Apps.finder, "Desktop", [b(1, "a.pkg", "AXRow")]), snap(Apps.settings, "General", [b(1, "Reset", "AXButton"), b(2, "x", "AXPopUpButton")])]
        let keys = ["return", "cmd+s", "delete", "space", "cmd+q", "cmd+v", "a", "cmd+shift+d"].map { Action.key($0) }, presses = (1...5).map { Action.press(element: $0) }, rest: [Action] = [.setText(element: 1, "hi"), .menu(["File", "Save"]), .menu(["Edit", "Delete"]), .trash(path: "/nonexistent-home/Desktop/a"), .openURL("https://a.example/?q=1")]
        func rank(_ a: Assessment) -> Int { switch a { case .safe: 0; case .ask: 1; case .refuse: 2 } }
        for s in scenes { for a in presses + keys + rest { XCTAssertGreaterThanOrEqual(rank(assess(a, s, free("go"))), rank(assess(a, s, req("go"))), "\(a) in \(s.window)") } }
    }
}
