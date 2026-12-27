import XCTest
import GlideKit
@testable import GlideBrain

/// "Show me how" draws on the user's screen. It never presses.
final class ShowMeTests: XCTestCase {
    private func untouched(_ r: Rig, _ line: UInt = #line) { XCTAssertEqual(r.world.performed, [], line: line); XCTAssertEqual(r.world.aimed, 0, line: line); XCTAssertEqual(r.gate.reviewed.count, 0, "nothing for the gate to judge", line: line) }

    func testWhichRequestsWantToBeShown() {
        for s in ["Show me how to add a page", "can you show me how to export this as a PDF?", "please show me how I share it", "Show me which button to press", "Show me where to click", "Where's the share button?", "where is the dark mode setting", "Where do I click?", "Which button do I press", "Guide me", "Walk me through adding a page", "Point at the save button", "Teach me to use filters",
                  "Show me how to make a chart", "Show me how to draw a diagram here",
                  "Montre-moi comment ajouter une page", "montre moi comment on fait… montre-moi comment faire", "Où est le bouton partager ?", "ou est le menu exporter", "Où est-ce que je clique ?", "où cliquer", "Tu peux me guider ? Guide-moi", "Montre-moi où cliquer", "S'il te plaît montre-moi comment créer un dossier", "Montre-moi comment je fais la mise en page", "Montre-moi comment on fait ça", "Montre-moi comment je fais ça", "Show me how to do this now"] { XCTAssertEqual(ShowMe.wanted(s), .only, s) }
        for s in ["Where is my order?", "How do I cancel?", "How do I make a chart?", "Où est la gare ?", "Comment ajouter une page ?", "Where are the invoices", "Show me where the invoices are", "Comment est-ce que j'ajoute une page ?"] { XCTAssertEqual(ShowMe.wanted(s), .maybe, s) }
        for s in ["Click the button", "Click on the share button", "Press the button where it says save", "Appuie sur OK ou clique sur Annuler", "Clique sur le bouton", "Show me a graph of inflation", "Show me the calendar", "Montre-moi un graphique de l'inflation", "Show me how much I spent", "Show me how a jet engine works", "Montre-moi comment fonctionne un moteur", "Add a page", "Open the menu", "Don't show me, just do it", "Show me how to add a page, no, just do it", "Fais-le", "Fais ça pour moi", "Tell me a joke", "Play the video", "What does this button do"] { XCTAssertEqual(ShowMe.wanted(s), .no, s) }
    }
    /// Pages stay pages, and showing never opens one by itself.
    func testPagesAndPointingDoNotMix() async {
        for s in ["Explain how a black hole bends light", "How does a jet engine work?", "Show me a 3D model of the solar system", "Show me a graph of inflation in France since 2000", "Make a graph of inflation in France since 2000", "Comment fonctionne un moteur électrique", "Montre-moi un schéma du cycle de l'eau", "Show me a diagram of how a heart works"] {
            XCTAssertTrue(PageRequest.canStartNow(s), s); XCTAssertEqual(ShowMe.wanted(s), .no, s)
        }
        XCTAssertTrue(PageRequest.canStartNow("Show me how to make a chart"), "the page rule alone would take this one")
        let r = Rig(fast: [.say("show|e2|Insert chart\ndone|Press it")]), p = NoPage(); r.agent.pages = p
        let o = await r.ask("Show me how to make a chart"); XCTAssertEqual(o.text, "Press it"); XCTAssertEqual(p.begun, 0); let m = await r.screen.marks; XCTAssertEqual(m.count, 1)
    }
    func testLines() {
        XCTAssertEqual(Step.parse("show|e4|Open the menu"), .show(4, "Open the menu")); XCTAssertEqual(Step.parse("show|4|"), .show(4, "")); XCTAssertEqual(Step.parse("show|the button|x"), .invalid("show|the button|x"))
        XCTAssertEqual(Step.parse("show|e1|a\\n b\u{200B}\u{202E}c|d"), .show(1, "a bc|d")); XCTAssertEqual(ShowMe.label(String(repeating: "é", count: 90)).count, 40)
    }
    func testMarksAreNumberedOnRealControlsAndNothingIsPressed() async {
        let r = Rig(fast: [.say("show|e2|Save it first\nshow|e3|\ndone|Save, then send")]), t = nowMs()
        let o = await r.ask("Show me how to send this"); XCTAssertEqual(o.kind, .done); XCTAssertEqual(o.text, "Save, then send")
        let m = await r.screen.marks, cleared = await r.screen.cleared
        XCTAssertEqual(m.last, [ScreenMark(number: 1, label: "Save it first", rect: CGRect(x: 100, y: 40, width: 80, height: 24)), ScreenMark(number: 2, label: "Send", rect: CGRect(x: 200, y: 40, width: 80, height: 24))])
        XCTAssertEqual(m.map(\.count), [1, 2], "drawn as each line arrives"); XCTAssertEqual(cleared, 0, "they stay for the user"); untouched(r)
        XCTAssertEqual(r.fast.prompts.count + r.strong.prompts.count, 1); XCTAssertLessThan(nowMs() - t, 200); XCTAssertTrue(r.fast.prompts[0].contains("wants to be shown"))
        _ = await r.ask("Thanks"); let after = await r.screen.cleared; XCTAssertEqual(after, 1, "the next request takes them away")
    }
    func testInFrench() async {
        let r = Rig(fast: [.say("show|e2|Enregistrer\n")]), o = await r.agent.handle(Request(text: "Montre-moi comment enregistrer", origin: .voice, language: .fr))
        XCTAssertEqual(o.text, "Appuyez sur ce que j’ai marqué"); let m = await r.screen.marks; XCTAssertEqual(m.last?.first?.label, "Enregistrer"); untouched(r)
    }
    func testAnUnknownIDDrawsNothingAndLooksAgain() async {
        let r = Rig(fast: [.say("show|e99|Save\ndone|x")], strong: [.say("show|e2|Save\ndone|Press it")]), looks = Seen(); r.world.onLook = { looks.add([]) }
        let o = await r.ask("Show me how to save"); XCTAssertEqual(o.text, "Press it"); XCTAssertEqual(looks.all.count, 2, "a fresh look"); let m = await r.screen.marks; XCTAssertEqual(m.count, 1); untouched(r)
        let q = Rig(fast: [.say("show|e1|Body")], strong: Array(repeating: .say("show|e1|Body"), count: 9)), p = await q.ask("Show me how to save"); XCTAssertEqual(p.kind, .needsHelp, "no place on screen"); let n = await q.screen.marks; XCTAssertEqual(n.count, 0); XCTAssertLessThan(q.strong.prompts.count, 4)
    }
    func testAPressIsRefusedWhenTheUserWantsToBeShown() async {
        let r = Rig(fast: [.say("press|e2\ndone|Saved"), .say("show|e2|Save\npress|e2\ndone|x"), .say("show|e2|Save\ndone|Press it")], lane: NoLane { _ in .press(element: 2) })
        let o = await r.ask("Show me how to save"); XCTAssertEqual(o.text, "Press it"); untouched(r)
        let q = Rig(fast: Array(repeating: .say("url|example.com"), count: 9)), p = await q.ask("Show me how to add a note"); XCTAssertEqual(p.kind, .needsHelp); XCTAssertEqual(q.fast.prompts.count, 4); untouched(q)
    }
    /// "Show me how to make a folder", asked with another app in front: the right app comes forward, then the pen follows the user into its menu.
    func testOpensTheAppThenPointsIntoItsMenu() async {
        let title = CGRect(x: 60, y: 0, width: 40, height: 24), item = CGRect(x: 60, y: 60, width: 200, height: 22)
        let r = Rig(fast: [.say("open|Finder"), .say("show|File > New Folder|Make a new folder\ndone|Choose New Folder in File")]), w = r.world; w.menuAt = title
        w.onPerform = { a in if case .switchTo(let n) = a { w.lock.withLock { w.front = n } } }
        let t = Task { await r.ask("Show me how to make a new folder") }
        func at(_ c: CGRect) async -> Bool { for _ in 0..<60 { if await r.screen.marks.last?.first?.rect == c { return true }; try? await Task.sleep(nanoseconds: 50_000_000) }; return false }
        var ok = await at(title); XCTAssertTrue(ok, "on the menu's name"); w.lock.withLock { w.menuAt = item }
        ok = await at(item); XCTAssertTrue(ok, "on the item once the menu is open"); w.lock.withLock { w.menuAt = title }
        let o = await t.value, c = await r.screen.cleared; XCTAssertEqual(o.kind, .done); XCTAssertEqual(o.text, "Choose New Folder in File"); XCTAssertEqual(c, 1)
        XCTAssertEqual(w.performed, [.openApp("Finder"), .switchTo("Finder")], "nothing else was done")
        XCTAssertEqual(Step.parse("show|File > New Folder|x"), .showMenu(["File", "New Folder"], "x"))
    }
    func testClickTheButtonNeverTurnsIntoPointing() async {
        let r = Rig(fast: [.say("show|e2|Save\ndone|x"), .say("press|e2\ndone|Pressed Save")]); r.world.answers = true; let o = await r.ask("Click the save button")
        XCTAssertEqual(o.text, "Pressed Save"); XCTAssertEqual(r.world.performed, [.press(element: 2)]); let m = await r.screen.marks; XCTAssertEqual(m.count, 0); XCTAssertTrue(r.fast.prompts[1].contains("did not ask to be shown"))
    }
    func testFiveMarksAtMostAndNeverTwiceOnOneControl() async {
        let r = Rig(fast: [.say([2, 2, 3, 4, 5, 6, 7, 8].map { "show|e\($0)|Step" }.joined(separator: "\n") + "\ndone|In this order")]); _ = await r.ask("Show me how to do it all")
        let m = await r.screen.marks; XCTAssertEqual(m.last?.map(\.number), [1, 2, 3, 4, 5]); XCTAssertEqual(Set(m.last?.map(\.rect.minX) ?? []).count, 5)
    }
    func testWaitsForTheUserThenMarksTheNext() async {
        let r = Rig(fast: [.say("show|e2|Open this first\nwait|"), .say("show|e3|Now this\ndone|That adds the page")]), w = r.world
        let t = Task { await r.ask("Show me how to add a page") }
        _ = await until { r.fast.prompts.count == 1 }; try? await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(r.fast.prompts.count, 1, "no model turn while the user has not pressed"); var c = await r.screen.cleared; XCTAssertEqual(c, 0)
        let at = nowMs(); w.lock.withLock { w.screenExtra = "\nmenu is open" }; let o = await t.value
        XCTAssertEqual(o.text, "That adds the page"); XCTAssertLessThan(nowMs() - at, 700); XCTAssertTrue(r.fast.prompts[1].contains("menu is open"))
        let m = await r.screen.marks; XCTAssertEqual(m.map { $0.map(\.label) }, [["Open this first"], ["Now this"]]); c = await r.screen.cleared; XCTAssertEqual(c, 1, "the old mark goes when the user has pressed"); untouched(r)
    }
    func testStopAndSilenceEndTheWait() async {
        let r = Rig(fast: [.say("show|e2|This\nwait|")]), t = Task { await r.ask("Show me how to add a page") }
        _ = await until { r.fast.prompts.count == 1 }; try? await Task.sleep(nanoseconds: 100_000_000); r.stop.stop(); let o = await t.value; XCTAssertEqual(o.kind, .stopped); let c = await r.screen.cleared; XCTAssertEqual(c, 1)
        let q = Rig(fast: [.say("show|e2|This\nwait|")]); q.agent.turnOfUser = 0.3; let p = await q.ask("Show me how to add a page"); XCTAssertEqual(p.kind, .done); XCTAssertTrue(p.text.contains("next step")); let d = await q.screen.cleared; XCTAssertEqual(d, 0)
    }
    func testABlockedAppIsNeverReadOrMarkedAndAChatNeverPoints() async {
        let r = Rig(fast: [.say("show|e2|Save\ndone|x")], strong: Array(repeating: .say("show|e2|Save"), count: 5)); r.gate.blocked = ["Letter"]; let looks = Seen(); r.world.onLook = { looks.add([]) }
        _ = await r.ask("Show me how to save"); let m = await r.screen.marks; XCTAssertEqual(m.count, 0); XCTAssertEqual(looks.all.count, 0); untouched(r)
        let q = Rig(fast: Array(repeating: .say("show|e2|Press Allow"), count: 6)); _ = await q.ask("Show me how to save", .chat(client: "x")); let n = await q.screen.marks; XCTAssertEqual(n.count, 0)
        // The user opens a blocked app while Skyglide waits: it is not read either.
        let b = Rig(fast: [.say("show|e2|This\nwait|")]); b.gate.blocked = ["Page"]; b.agent.turnOfUser = 0.6; let w = b.world, t = Task { await b.ask("Show me how to save") }
        _ = await until { b.fast.prompts.count == 1 }; w.front = "Page"; _ = await t.value; XCTAssertFalse(b.fast.prompts.contains { $0.contains("184.50") })
    }
    /// The user went to another app while the model was thinking, or while Skyglide waits for the press.
    func testNothingIsDrawnOverAnotherApp() async {
        let r = Rig(fast: [.slow(["show|e2|Save\n", "done|x"], ms: 80)], strong: [.say("done|Open Letter first")]); r.gate.blocked = ["Page"]; let w = r.world
        let t = Task { await r.ask("Show me how to save") }; _ = await until { r.fast.prompts.count == 1 }; w.front = "Page"; _ = await t.value
        let m = await r.screen.marks; XCTAssertEqual(m.count, 0)
        let b = Rig(fast: [.say("show|e2|This\nwait|")]); b.gate.blocked = ["Page"]; b.agent.turnOfUser = 1.2; let x = b.world, u = Task { await b.ask("Show me how to save") }
        _ = await until { b.fast.prompts.count == 1 }; try? await Task.sleep(nanoseconds: 100_000_000); x.front = "Page"; try? await Task.sleep(nanoseconds: 350_000_000)
        var c = await b.screen.cleared; XCTAssertEqual(c, 1, "the mark goes while a blocked app is in front"); x.front = "Letter"; _ = await u.value
        c = await b.screen.cleared; let n = await b.screen.marks; XCTAssertEqual(c, 1); XCTAssertEqual(n.count, 2, "and comes back"); XCTAssertEqual(b.fast.prompts.count, 1)
    }
    /// "Then ask me for the next step": the next words must not turn pointing into pressing.
    func testTheNextStepAndALaterAnswerStillOnlyPoint() async {
        for next in ["Next step", "ok, next", "La suite", "Continue"] {
            let r = Rig(fast: [.say("show|e2|This\nwait|"), .say("press|e3\ndone|x"), .say("show|e3|Send\ndone|Now this")]); r.agent.turnOfUser = 0.2
            _ = await r.ask("Show me how to send this"); let o = await r.ask(next)
            XCTAssertEqual(o.text, "Now this", next); XCTAssertTrue(r.fast.prompts[1].contains("Show me how to send this"), next); untouched(r)
        }
        let r = Rig(fast: [.say("ask|Which page?"), .say("ask|Which colour?"), .say("press|e2\ndone|x"), .say("show|e2|Save\ndone|Here")], strong: [.say("ask|Which page?"), .say("ask|Which colour?")])
        for t in ["Show me how to add a page", "The second one"] { _ = await r.ask(t) }; let o = await r.ask("Blue"); XCTAssertEqual(o.text, "Here"); untouched(r)
        let n = Rig(fast: [.say("show|e2|This\ndone|Press it"), .say("press|e3\ndone|Sent")]); _ = await n.ask("Show me how to send this"); _ = await n.ask("Press send"); XCTAssertEqual(n.world.performed, [.press(element: 3)], "a new request is done as usual")
    }
    func testAQuestionThatWasPointedAtNeverStartsPressing() async {
        let r = Rig(fast: [.say("show|e2|This first\nwait|"), .say("press|e3\ndone|x"), .say("show|e3|Now this\ndone|Done then")]), w = r.world, t = Task { await r.ask("How do I send this?") }
        _ = await until { r.fast.prompts.count == 1 }; try? await Task.sleep(nanoseconds: 100_000_000); w.lock.withLock { w.screenExtra = "\nmenu is open" }
        let o = await t.value; XCTAssertEqual(o.text, "Done then"); untouched(r)
    }
    func testAnAnswerToAQuestionKeepsShowing() async {
        let r = Rig(fast: [.say("ask|Which page?"), .say("show|e2|Save\ndone|Here")], strong: [.say("ask|Which page?")]); _ = await r.ask("Show me how to add a page"); let o = await r.ask("The second one")
        XCTAssertEqual(o.text, "Here"); let m = await r.screen.marks; XCTAssertEqual(m.count, 1); untouched(r)
    }
    func testAQuestionThatMayBeAboutTheScreenCanStillBeAnswered() async {
        let r = Rig(fast: [.say("done|It arrives on Monday")]), o = await r.ask("Where is my order?"); XCTAssertEqual(o.text, "It arrives on Monday"); let m = await r.screen.marks; XCTAssertEqual(m.count, 0)
        let q = Rig(fast: [.say("show|e2|Save\ndone|Press Save")]); _ = await q.ask("How do I save?"); let n = await q.screen.marks; XCTAssertEqual(n.count, 1); untouched(q)
    }
}
private final class NoPage: PageShowing, @unchecked Sendable { var begun = 0; func begin(title: String, language: Language) async { begun += 1 }; func quick(_ text: String) async {}; func add(_ blockJSON: String) async -> Bool { true }; func finish(note: String?) async {} }
