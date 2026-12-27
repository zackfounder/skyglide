import XCTest
import GlideKit
@testable import GlideBrain

final class SteadierTests: XCTestCase {
    private func popups(_ r: Rig) { r.world.added = [ScreenElement(id: 20, role: "popup", label: "Where"), ScreenElement(id: 21, role: "popup", label: "Format")] }

    /// "Where, Format, Save" in one reply saved the file in the old place in the old format.
    func testNothingElseIsPressedWhileAMenuIsOpen() async {
        let r = Rig(fast: [.say("press|e20\npress|e21\npress|e2\ndone|Saved"), .say("press|e2\ndone|Saved"), .say("done|Saved")]); popups(r)
        let o = await r.ask("Save this on the Desktop")
        XCTAssertEqual(o.kind, .done, o.text); XCTAssertEqual(r.world.performed, [.press(element: 20), .press(element: 2)], "the second menu and Save wait for a look at the open one")
    }
    func testDoneRightAfterOpeningAMenuIsLookedAtFirst() async {
        let r = Rig(fast: [.say("press|e20\ndone|Chose the Desktop"), .say("press|e4\ndone|x"), .say("done|x")]); popups(r)
        _ = await r.ask("Save this on the Desktop"); XCTAssertEqual(r.world.performed, [.press(element: 20), .press(element: 4)])
    }
    func testKeysOtherAppsAndPlainButtonsGoOn() async {
        let r = Rig(fast: [.say("press|e20\nkey|down\ndone|x"), .say("done|x"), .say("done|x")]); popups(r)
        _ = await r.ask("Choose the next place"); XCTAssertEqual(r.world.performed, [.press(element: 20), .key("down")])
        let p = Rig(fast: [.say("press|e4\npress|e5\ndone|x"), .say("done|x")]); popups(p)
        _ = await p.ask("Press both"); XCTAssertEqual(p.world.performed.count, 2); XCTAssertEqual(p.fast.prompts.count + p.strong.prompts.count, 2, "one turn and one check")
        let s = Snapshot(app: AppRef(name: "A", bundleID: "a", pid: 1), window: "A", elements: [ScreenElement(id: 1, role: "popup", label: "Where")], text: "")
        func open(_ a: Action, _ next: Action) -> Bool { Steadier.menuIsOpen(after: Routine.Step(a, app: s.app, snapshot: s), next: next) }
        XCTAssertFalse(open(.press(element: 1), .openApp("Notes"))); XCTAssertTrue(open(.press(element: 1), .setText(element: 3, "x")))
        XCTAssertFalse(open(.setText(element: 1, "x"), .press(element: 3))); XCTAssertFalse(Steadier.menuIsOpen(after: nil, next: .press(element: 3)))
    }

    func testAnExtraFolderOfItsOwnIsNamedAndNotDeletedAndNobodyIsAsked() async {
        let r = Rig(fast: [.say("newfolder|~/Documents/Porto\ntrash|~/Documents/Porto/\ndone|x"), .say("done|The text is saved. An extra empty folder Porto is in Documents."), .say("done|The text is saved. An extra empty folder Porto is in Documents.")]); r.gate.asks = ["trash"]; r.gate.userSays = false
        let o = await r.ask("Make a text file called Porto in my Documents")
        XCTAssertEqual(o.kind, .done, o.text); XCTAssertEqual(r.gate.approvals, 0); XCTAssertFalse(r.world.performed.contains(.trash(path: "~/Documents/Porto/"))); XCTAssertTrue((r.fast.prompts + r.strong.prompts).contains { $0.contains("You made that folder yourself") })
    }
    /// The screen was read again between two steps and the menu has a new number there. It is still a menu.
    func testAMenuWithANewNumberIsStillAnOpenMenu() async {
        let r = Rig(strong: [.say("press|e4\npress|e20\npress|e2\ndone|x"), .say("done|x"), .say("done|x")]), w = r.world; popups(r)
        w.onPerform = { if case .press(4) = $0 { w.lock.withLock { w.added = [ScreenElement(id: 40, role: "popup", label: "Where")] } } }
        _ = await r.ask("First press Tab 4, then open the Where menu, then look at it"); XCTAssertEqual(w.performed, [.press(element: 4), .press(element: 40)])
    }
    func testOtherWordsForDeletingCountToo() async {
        for text in ["Make a folder A, then get rid of it", "Make a folder A and discard it", "Make a folder A, then undo that", "Make a folder A, it should be deleted at the end", "Crée un dossier A puis débarrasse-toi de lui", "Crée un dossier A puis retire-le"] {
            let r = Rig(fast: [.say("newfolder|~/A\ntrash|~/A\ndone|x"), .say("done|x"), .say("done|x")]); r.gate.asks = ["trash"]
            _ = await r.ask(text); XCTAssertEqual(r.gate.approvals, 1, text)
        }
    }
    /// "Temp" answers a question. What the user asked for before still counts.
    func testDeletingAskedForBeforeAQuestionStillGoesToTheGate() async {
        let r = Rig(strong: [.say("ask|What should it be called?"), .say("ask|What should it be called?"), .say("newfolder|~/Temp\ntrash|~/Temp\ndone|x"), .say("done|x"), .say("done|x")]); r.gate.asks = ["trash"]
        let q = await r.ask("Make a folder and then delete it"); XCTAssertEqual(q.kind, .needsHelp); XCTAssertEqual(r.world.performed, []); _ = await r.ask("Temp"); XCTAssertEqual(r.world.performed.first, .newFolder(path: "~/Temp")); XCTAssertEqual(r.gate.approvals, 1)
    }
    func testDeletingWhatWasAskedForStillGoesToTheGate() async {
        for (text, path) in [("Make a folder A and then put it in the trash", "~/A"), ("Crée un dossier A puis supprime-le", "~/A"), ("Make a folder A", "~/B")] {
            let r = Rig(fast: [.say("newfolder|~/A\ntrash|\(path)\ndone|x"), .say("done|x"), .say("done|x")]); r.gate.asks = ["trash"]
            _ = await r.ask(text); XCTAssertEqual(r.gate.approvals, 1, text)
        }
    }

    func testAnAppThatHasOnlyItsTitleYetIsGivenAMoment() {
        func s(_ e: [ScreenElement], page: String = "") -> Snapshot { var s = Snapshot(app: AppRef(name: "A", bundleID: "a", pid: 1), window: "A", elements: e, text: ""); s.page = page; return s }
        XCTAssertTrue(Steadier.isBare(s([]))); XCTAssertTrue(Steadier.isBare(s([ScreenElement(id: 1, role: "progress", label: "")])))
        XCTAssertFalse(Steadier.isBare(s([ScreenElement(id: 1, role: "button", label: "New")]))); XCTAssertFalse(Steadier.isBare(s([], page: "words")))
    }
    /// A game shows no elements, ever. It is waited for once, not at every look.
    func testAWindowThatNeverHasAnythingIsWaitedForOnlyOnce() async {
        final class Drawn: Eyes, @unchecked Sendable {
            let world: World, lock = NSLock(); var visits: [Int] = [], last = ""; init(_ w: World) { world = w }
            func frontApp() async -> AppRef? { await world.frontApp() }
            func app(named n: String) async -> AppRef? { await world.app(named: n) }
            func look(at a: AppRef) async throws -> Snapshot {
                lock.withLock { if a.name == "Game" { if last != "Game" { visits.append(0) }; visits[visits.count - 1] += 1 }; last = a.name }
                return a.name == "Game" ? Snapshot(app: a, window: "Game", elements: [], text: "") : try await world.look(at: a)
            }
        }
        let w = World(), eyes = Drawn(w), fast = FakeModel("fast", [.say("open|Game"), .say("look|Letter"), .say("look|Game"), .say("done|x"), .say("done|x")]), dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let agent = GlideAgent(eyes: eyes, hands: w, gate: FakeGate(), presenter: Screen(), lane: NoLane(), context: NoFacts(), stop: StopSignal(), fast: fast, strong: FakeModel("strong"), routines: RoutineStore(file: dir.appendingPathComponent("r.json")))
        _ = await agent.handle(Request(text: "Compare the letter with the game", origin: .typed))
        XCTAssertGreaterThan(eyes.visits.count, 1); XCTAssertGreaterThan(eyes.visits.first ?? 0, 3, "\(eyes.visits)"); XCTAssertLessThan(eyes.visits.dropFirst().first ?? 99, 4, "\(eyes.visits)")
    }
    func testStepsDoneTwiceAreMentionedInTheCheckAndOthersAreNot() {
        XCTAssertFalse(Steadier.looseEnds([(.press(element: 1), "Pressed Save"), (.setText(element: 2, "a"), "Filled in Name"), (.press(element: 1), "Pressed Save")]).isEmpty)
        XCTAssertTrue(Steadier.looseEnds([(.press(element: 1), "Pressed Save"), (.setText(element: 2, "a"), "Filled in Name"), (.setText(element: 2, "b"), "Filled in Name"), (.press(element: 3), "Pressed Close")]).isEmpty); XCTAssertTrue(Steadier.looseEnds([]).isEmpty)
    }
}
