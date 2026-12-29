import AppKit
import GlideKit
import SwiftUI
import XCTest
@testable import GlideUI

@MainActor final class GlideUITests: XCTestCase {
    let card = ApprovalCard(title: "Send this email?", rows: [.init("To", "lea@example.com")], warning: "You can’t unsend it.", confirm: "Send email", refuse: "Don’t send")
    var time = 100.0
    override func setUp() async throws { NSApplication.shared.setActivationPolicy(.prohibited) }

    func presenter() -> PillPresenter { let p = PillPresenter(settings: GlideSettings(), windows: false); p.desk.clock = { [unowned self] in self.time }; return p }
    /// Starts a question and waits until it is on screen.
    func ask(_ p: PillPresenter, _ c: ApprovalCard? = nil) async -> Task<Bool, Never> {
        let c = c ?? card, before = p.desk.pending?.id, t = Task { await p.ask(c) }
        while p.desk.pending == nil || p.desk.pending?.id == before { await Task.yield() }
        return t
    }

    // MARK: Approval
    func testConfirmArmsAfter600ms() async {
        let p = presenter(), t = await ask(p)
        p.press(.confirm); time += 0.59; p.press(.confirm)
        XCTAssertNotNil(p.desk.pending, "an early click must do nothing")
        time += 0.02; p.press(.confirm)
        let yes = await t.value; XCTAssertTrue(yes)
    }
    func testReplacedQuestionIsRefusedAndArmsAgain() async {
        let p = presenter(), first = await ask(p); time += 5
        let second = await ask(p) // identical words, still a new question
        let a = await first.value; XCTAssertFalse(a)
        p.press(.confirm); XCTAssertNotNil(p.desk.pending, "the new card must arm from zero")
        p.press(.refuse); let b = await second.value; XCTAssertFalse(b)
    }
    func testEveryWayOutIsNo() async {
        let ways: [(String, (PillPresenter, Task<Bool, Never>) -> Void)] = [
            ("escape", { p, _ in XCTAssertTrue(p.key(.escape)) }), ("refuse", { p, _ in p.press(.refuse) }), ("dismiss", { p, _ in p.dismiss() }),
            ("hidden", { p, _ in p.show(.hidden) }), ("new request", { p, _ in p.show(.listening(transcript: "", level: 0)) }),
            ("done", { p, _ in p.show(.done("Stopped", canUndo: false, costUSD: 0)) }), ("cancelled", { _, t in t.cancel() }),
            ("space on the focused button", { p, _ in XCTAssertTrue(p.key(.space)) }), ("return", { p, _ in XCTAssertTrue(p.key(.enter)) }),
        ]
        for (name, act) in ways {
            let p = presenter(), t = await ask(p); time += 1; act(p, t)
            let answer = await t.value; XCTAssertFalse(answer, name); XCTAssertNil(p.desk.pending, name)
        }
    }
    func testReturnNeverConfirmsButSpaceDoes() async {
        let p = presenter(), t = await ask(p); time += 1
        XCTAssertEqual(p.model.focus, .refuse)
        _ = p.key(.previous); XCTAssertEqual(p.model.focus, .confirm)
        _ = p.key(.enter); XCTAssertNotNil(p.desk.pending)
        _ = p.key(.space); let yes = await t.value; XCTAssertTrue(yes)
    }
    func testProgressWaitsBehindTheQuestion() async {
        let p = presenter(); p.show(.thinking("Writing")); let t = await ask(p)
        p.show(.acting("Late update", step: 2, of: 3))
        XCTAssertEqual(p.model.content.kind, .approval)
        p.press(.refuse); _ = await t.value
        XCTAssertEqual(p.model.content.line, "Late update")
    }
    func testShowCannotOpenAQuestionNobodyAsked() { let p = presenter(); p.show(.approval(card)); XCTAssertEqual(p.model.content.kind, .hidden) }
    func testRowsKeepEveryCharacterAndRevealHiddenOnes() {
        let long = String(repeating: "x y\n", count: 4000)
        XCTAssertEqual(PillContent(.approval(.init(title: "t", rows: [.init("Message", long)], warning: nil, confirm: "a", refuse: "b")), .en).rows[0].value, long)
        XCTAssertEqual(revealed(long), long); XCTAssertEqual(revealed("👩‍👧 été"), "👩‍👧 été")
        XCTAssertEqual(revealed("a\u{202E}b"), "a[U+202E]b")
    }

    // MARK: Pill
    func testDoneFadesUnlessHovered() async throws {
        let p = presenter(); p.linger = (0.05, 0.05, 0.05)
        p.show(.done("Moved", canUndo: false, costUSD: 0)); p.model.hover(true)
        try await Task.sleep(for: .milliseconds(150)); XCTAssertEqual(p.model.content.kind, .done)
        p.model.hover(false); try await Task.sleep(for: .milliseconds(150)); XCTAssertEqual(p.model.content.kind, .hidden)
    }
    func testOptionsFireOnceAndCallbacksWork() {
        let p = presenter(); var got: [String] = []
        p.onOption = { got.append($0) }; p.onStop = { got.append("stop") }; p.onUndo = { got.append("undo") }; p.onClose = { got.append("close") }
        p.show(.needsHelp(title: "t", detail: "", options: ["A", "B"])); p.press(.option(1)); XCTAssertEqual(got, [], "not armed yet")
        time += 1; p.press(.option(1)); p.press(.option(1))
        p.show(.needsHelp(title: "t", detail: "", options: [])); _ = p.key(.escape)
        p.show(.thinking("x")); p.press(.stop); p.show(.done("x", canUndo: true, costUSD: 0)); p.press(.undo)
        XCTAssertEqual(got, ["B", "close", "stop", "undo"])
    }
    func testTypingSubmitsKeepsDraftAndYieldsToQuestions() async {
        let p = presenter(); var sent: [String] = []; p.onSubmit = { sent.append($0) }
        p.startTyping(); p.model.submit("  "); XCTAssertTrue(p.typing)
        p.model.draft = "half a th"; let t = await ask(p); XCTAssertEqual(p.model.content.kind, .approval)
        p.press(.refuse); _ = await t.value
        p.startTyping(); XCTAssertEqual(p.model.draft, "half a th"); p.model.submit(" open notes ")
        XCTAssertEqual(sent, ["open notes"]); XCTAssertEqual(p.model.draft, ""); XCTAssertFalse(p.typing)
    }

    /// A click into another app closes the line, or it would hide every answer. What was typed is kept.
    func testTheTypingLineGoesWithTheKeyboard() {
        let p = presenter(); p.show(.acting("Reading", step: 1, of: nil)); p.startTyping(); p.lostKeyboard()
        XCTAssertFalse(p.typing); XCTAssertEqual(p.model.content.kind, .acting, "the work shows again")
        p.startTyping(); p.model.draft = "find a hotel"; p.lostKeyboard(); p.startTyping(); XCTAssertEqual(p.model.draft, "find a hotel"); XCTAssertEqual(p.model.content.kind, .typing)
        let q = presenter(); q.startTyping(); q.lostKeyboard(); XCTAssertEqual(q.model.content.kind, .hidden)
    }
    func testSendingDoesNotFlashTheOldCard() {
        let p = presenter(); p.show(.needsHelp(title: "Which one?", detail: "", options: ["A"])); p.startTyping()
        var seen: PillContent?; p.onSubmit = { _ in seen = p.model.content }; p.model.submit("open Notes")
        XCTAssertEqual(seen?.kind, .thinking); XCTAssertEqual(seen?.line, "open Notes"); XCTAssertNil(p.question)
    }
    /// "Listening" only once the microphone gives sound.
    func testThePillDoesNotSayItListensTooEarly() {
        let p = presenter(); p.isHearing = false; p.show(.listening(transcript: "", level: 0))
        XCTAssertEqual(p.model.content.word, .gettingReady); XCTAssertEqual(p.model.content.line, "One moment")
        p.isHearing = true; XCTAssertEqual(p.model.content.word, .listening); XCTAssertEqual(p.model.content.line, "Go ahead")
    }
    func testCommandKeysHaveAMenu() {
        for l in Language.allCases {
            let all = EditMenu.make(l).items.compactMap(\.submenu).flatMap(\.items).filter { !$0.isSeparatorItem }
            XCTAssertEqual(all.map { "\($0.action.map(NSStringFromSelector) ?? "")\($0.keyEquivalent)" }, ["undo:z", "redo:z", "cut:x", "copy:c", "paste:v", "selectAll:a", "performClose:w"])
            XCTAssertEqual(all[1].keyEquivalentModifierMask, [.command, .shift]); XCTAssertTrue(all.allSatisfy { !$0.title.isEmpty })
        }
    }

    // MARK: The line
    /// Stopped work and practice runs reach the pill as `.done`. Only real work may show the tick.
    func testStoppedNeverShowsTheTick() throws {
        for l in Language.allCases {
            let s = GlideSettings(); s.values.language = l; let p = PillPresenter(settings: s, windows: false)
            func ticks(_ t: String) -> Bool { p.show(.acting("x", step: 1, of: nil)); p.show(.done(t, canUndo: false, costUSD: 0)); XCTAssertEqual(p.model.content.kind, .done); return p.model.content.ticks }
            for t in ["Stopped. Nothing was changed.", "Arrêté. Déjà fait : Notes ouverte.", "Stopped.", "Practice run, nothing changed. I would: open Notes", "Essai, rien n'a changé. Je ferais : ouvrir Notes"] {
                XCTAssertFalse(ticks(t), t); XCTAssertNil(p.model.content.word, "the pill must not say done")
                XCTAssertEqual(InkHand.rest(.init(kind: .done, ticks: p.model.content.ticks), level: 0), .flat(InkPose.short))
            }
            XCTAssertTrue(ticks("Moved 12 files")); XCTAssertTrue(ticks("Essai de mail ouvert")); XCTAssertNotNil(p.model.content.word)
        }
        // The first words come from the agent. If they change there, this fails here.
        let agent = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/GlideBrain/GlideAgent.swift").standardized
        let code = try String(contentsOf: agent, encoding: .utf8)
        for w in PillContent.unfinished { XCTAssertTrue(code.contains("\"" + w), w) }
    }
    func testTheLineFollowsTheVoice() {
        let p = presenter(), trail = p.model.trail
        p.show(.listening(transcript: "", level: 0)); trail.roll(to: 0)
        XCTAssertEqual(trail.levels, .init(repeating: 0, count: 48)); XCTAssertTrue(InkPose.voice(trail.levels, count: trail.count).points.allSatisfy { $0.y == 17 }, "silence is flat")
        p.show(.listening(transcript: "", level: 0.7)); trail.roll(to: 1.0 / 30)
        XCTAssertGreaterThan(trail.levels[47], 0.8, "the newest level is at the tip, at once"); XCTAssertEqual(trail.levels[46], 0)
        p.show(.listening(transcript: "", level: 0.1)); trail.roll(to: 2.0 / 30)
        XCTAssertGreaterThan(trail.levels[46], 0.8, "an older level moves left and keeps its height"); XCTAssertLessThan(trail.levels[47], trail.levels[46])
        p.show(.listening(transcript: "hello", level: 0.1)); trail.roll(to: 2.0 / 30); XCTAssertEqual(trail.count, 3, "new words are not new sound")
        for i in 0..<40 { trail.hear(Double(i) / 40) }; trail.roll(to: 3.0 / 30); XCTAssertGreaterThan(trail.levels[47], 0.9, "a burst may not leave the line behind the voice")
        trail.hear(.nan); trail.hear(9); trail.roll(to: 99); XCTAssertTrue(trail.levels.allSatisfy { (0...1).contains($0) })
        p.show(.hidden); p.show(.listening(transcript: "", level: 0)); XCTAssertEqual(trail.levels.max(), 0, "every request starts on clean paper")
    }
    func testEveryNewStepPressesTheCircle() {
        let hand = InkHand(), trail = VoiceTrail(); var now = 0.0
        func at(_ step: Int, _ t: Double, still: Bool = false) -> InkPose { hand.pose(.init(kind: .acting, step: step), level: 0, trail: trail, now: now + t, still: still) }
        for step in [1, 2, 3, 20, 21] {
            _ = at(step, 0); now += step == 1 ? InkHand.hold : 0
            XCTAssertLessThan(at(step, 0.1).points.last!.x, 55, "sets off again on step \(step)")
            XCTAssertLessThan(at(step, 0.37).squeeze, 0.65, "presses on step \(step)")
            XCTAssertEqual(at(step, 1), .reaching(1, clay: 1)); XCTAssertEqual(at(step, 3), .reaching(1, clay: 1), "only once for a step")
            now += 5
        }
        XCTAssertEqual(at(22, 0, still: true), .reaching(1, clay: 1), "Reduce Motion: no movement")
        XCTAssertEqual(PillContent(.acting("x", step: 7, of: nil), .en).detail, "Step 7", "a total is never made up")
    }
    func testTheSameLineBendsIntoTheTick() {
        let hand = InkHand(), trail = VoiceTrail(), work = InkHand.Key(kind: .acting, step: 3), done = InkHand.Key(kind: .done, ticks: true)
        _ = hand.pose(work, level: 0, trail: trail, now: 0, still: false); let before = hand.pose(work, level: 0, trail: trail, now: 5, still: false)
        XCTAssertEqual(hand.pose(done, level: 0, trail: trail, now: 9, still: false).points, before.points, "starts from the line that was there")
        XCTAssertNotEqual(hand.pose(done, level: 0, trail: trail, now: 9.2, still: false).points, InkPose.tick.points)
        XCTAssertEqual(hand.pose(done, level: 0, trail: trail, now: 9.46, still: false).points, InkPose.tick.points)
        XCTAssertEqual(hand.pose(done, level: 0, trail: trail, now: 9 + InkHand.settled, still: false).clay, 0)
        XCTAssertEqual(InkHand().pose(done, level: 0, trail: trail, now: 0, still: true), .tick)
        for k in PillKind.allCases { let p = InkHand.rest(.init(kind: k, step: 1, ticks: true), level: 1); XCTAssertEqual(p.points.count, InkPose.n)
            XCTAssertTrue(p.points.allSatisfy { (1...71).contains($0.x) && (1.5...32.5).contains($0.y) }, "\(k) leaves its box") }
    }
    func testThePillOpensFromADotOnlyWhenItAppears() {
        let p = presenter(); XCTAssertTrue(p.model.opened)
        p.show(.listening(transcript: "", level: 0)); XCTAssertFalse(p.model.opened); XCTAssertLessThan(Pill.opening, 0.3)
        p.model.opened = true; p.show(.thinking("x")); p.show(.done("x", canUndo: false, costUSD: 0)); XCTAssertTrue(p.model.opened)
        XCTAssertEqual(InkHand().pose(.init(kind: .listening), level: 0, trail: VoiceTrail(), now: 0, still: false).points, InkPose.start.points)
        // Away and back before the empty pill was ever drawn: still from the dot, not from the old tick.
        let n = p.model.openings; p.show(.hidden); p.show(.listening(transcript: "", level: 0)); XCTAssertEqual(p.model.openings, n + 1)
        let hand = InkHand(), trail = VoiceTrail(); _ = hand.pose(.init(kind: .done, ticks: true, opening: 1), level: 0, trail: trail, now: 0, still: false); _ = hand.pose(.init(kind: .done, ticks: true, opening: 1), level: 0, trail: trail, now: 9, still: false)
        XCTAssertEqual(hand.pose(.init(kind: .listening, opening: 2), level: 0, trail: trail, now: 10, still: false).points, InkPose.start.points)
    }

    /// Hidden and shown again before the view was drawn once in between: the pill may not stay a dot.
    func testAQuickReturnStillOpens() async throws {
        let m = PillModel(), host = NSHostingView(rootView: Pill(model: m)); host.setFrameSize(CGSize(width: Pill.width, height: 80))
        let w = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.contentView = host
        let on = PillContent(.listening(transcript: "", level: 0), .en)
        m.content = on; host.layoutSubtreeIfNeeded()
        DispatchQueue.main.async { m.content = PillContent(); m.content = on; XCTAssertFalse(m.opened) }      // right behind the opening itself
        try await Task.sleep(for: .milliseconds(50)); host.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(m.opened)
    }
    /// A card that appears from nothing is a question to read. Opening it from a dot would show a tall thin strip.
    func testCardsDoNotOpenFromADot() {
        let p = presenter(); p.show(.needsHelp(title: "x", detail: "", options: [])); XCTAssertTrue(p.model.opened)
    }
    /// After the key goes up no more levels arrive, while the words are still being worked out.
    func testTheLineCalmsDownWhenTheSoundEnds() {
        let trail = VoiceTrail(); trail.roll(to: 0); trail.hear(0.9)
        trail.roll(to: 0.1); XCTAssertGreaterThan(trail.levels[47], 0.9, "the gap between two bursts is not silence")
        trail.roll(to: 2); XCTAssertLessThan(trail.levels[47], 0.01)
    }
    func testAnAnswerAboutPracticeRunsIsNotAPracticeRun() {
        XCTAssertTrue(PillContent(.done("Practice runs are on Tuesday", canUndo: false, costUSD: 0), .en).ticks)
    }

    // MARK: Words
    func testFrenchIsCompleteAndCopyFollowsTheRules() {
        let same: Set<Copy> = [.apps, .routines, .keyFn, .brainClaude]
        // These rows have to name what they are about.
        let named: Set<Copy> = [.privateWhy, .brainClaude, .brainWhy]
        for c in Copy.allCases {
            let (en, fr) = c.pair
            XCTAssertFalse(en.isEmpty || fr.isEmpty, "\(c)")
            if !same.contains(c) { XCTAssertNotEqual(en, fr, "\(c)") }
            XCTAssertEqual(en.contains("%@"), fr.contains("%@"), "\(c)")
            for s in [en, fr] {
                XCTAssertFalse(s.contains("\u{2014}") || s.contains("\u{2013}") || s.contains("'") || s.contains("!"), s)
                if !named.contains(c) { XCTAssertFalse(s.localizedCaseInsensitiveContains("claude") || s.localizedCaseInsensitiveContains("anthropic"), s) }
            }
            XCTAssertNil(fr.range(of: "[^\u{202F}\u{00A0}][?;]", options: .regularExpression), fr)
        }
    }
    func testNumbers() {
        XCTAssertEqual(Say.euros(0.004, .en), "Less than €0.01"); XCTAssertEqual(Say.euros(0.129, .fr), "0,13\u{00A0}€"); XCTAssertEqual(Say.euros(0, .en), "€0.00")
        XCTAssertEqual(Say.time(0, .en), "12:00 AM"); XCTAssertEqual(Say.time(750, .en), "12:30 PM"); XCTAssertEqual(Say.time(485, .fr), "8:05")
        XCTAssertEqual(Say.step(2, of: 3, .fr), "2 sur 3"); XCTAssertEqual(Say.step(4, of: nil, .en), "Step 4")
    }
    func testContrast() {
        for dark in [false, true] { for more in [false, true] {
            let p = Palette.current(dark: dark, moreContrast: more)
            for bg in [p.surface, p.paper] { XCTAssertGreaterThanOrEqual(Palette.ratio(p.ink, bg), 7); XCTAssertGreaterThanOrEqual(Palette.ratio(p.muted, bg), 4.5); XCTAssertGreaterThanOrEqual(Palette.ratio(p.edge, bg), 3) }
            XCTAssertGreaterThanOrEqual(Palette.ratio(p.onFill, p.fill), 4.5); XCTAssertGreaterThanOrEqual(Palette.ratio(p.accent, p.surface), 3)
        } }
    }

    // MARK: Pointer
    func testCoordinatesOnSeveralDisplays() {
        // Main 1440x900. Every display counts from the main one, whatever its own size or scale.
        XCTAssertEqual(PointerGeometry.cocoa(fromAX: .init(x: 10, y: 20, width: 100, height: 30), mainHeight: 900), .init(x: 10, y: 850, width: 100, height: 30))
        // A taller display on the right, top edges aligned: Cocoa origin is (1440, -540).
        let right = CGRect(x: 1440, y: 900 - 1440, width: 2560, height: 1440)
        XCTAssertEqual(PointerGeometry.cocoa(fromAX: .init(x: 1440, y: 1400, width: 50, height: 40), mainHeight: 900), .init(x: right.minX, y: right.minY, width: 50, height: 40))
        // A display above and to the left has negative Accessibility coordinates.
        let above = CGRect(x: -200, y: 900, width: 1920, height: 1080)
        XCTAssertEqual(PointerGeometry.cocoa(fromAX: .init(x: -200, y: -1080, width: 60, height: 20), mainHeight: 900), .init(x: above.minX, y: above.maxY - 20, width: 60, height: 20))
    }
    func testLineStopsAtTheRingAndIsFast() {
        let r = CGRect(x: 100, y: 100, width: 80, height: 20)
        XCTAssertEqual(PointerGeometry.entry(from: .init(x: 140, y: 0), into: r), .init(x: 140, y: 100))
        XCTAssertEqual(PointerGeometry.entry(from: .init(x: 500, y: 110), into: r), .init(x: 180, y: 110))
        XCTAssertNil(PointerGeometry.entry(from: .init(x: 140, y: 110), into: r))
        XCTAssertEqual(PointerGeometry.line(from: .zero, to: .init(x: 50, y: 70)).currentPoint, .init(x: 50, y: 70))
        XCTAssertLessThan(PointerOverlay.lineTime + PointerOverlay.ringTime, 0.5)
    }

    // MARK: Settings, setup, icons
    func testSettingsSaveAndLoadOlderFiles() throws {
        let s = GlideSettings(); var saved: GlideSettings.Values?; s.onChange = { saved = $0 }
        s.values.apps = [.init(bundleID: "com.apple.mail", name: "Mail", rule: .block)]; s.values.routines = [.init(name: "a", request: "b", dailyAt: 480)]
        XCTAssertEqual(saved, s.values)
        XCTAssertEqual(try JSONDecoder().decode(GlideSettings.Values.self, from: JSONEncoder().encode(s.values)), s.values)
        let old = try JSONDecoder().decode(GlideSettings.Values.self, from: Data(#"{"language":"fr","talkKey":"gone"}"#.utf8))
        XCTAssertEqual(old.language, .fr); XCTAssertEqual(old.talkKey, .rightOption); XCTAssertEqual(old.otherApps, .ask); XCTAssertFalse(old.listensForName)
        XCTAssertEqual(s.rule(for: "com.apple.mail"), .block); XCTAssertEqual(s.rule(for: "other"), .ask)
    }
    func testSetupFollowsLiveStatus() {
        let f = FakePermissions(), m = SetupModel(checker: f); XCTAssertEqual(m.next, .accessibility); XCTAssertFalse(m.ready)
        f.all = [.accessibility: .allowed, .microphone: .allowed, .speech: .allowed]; m.refresh()
        XCTAssertTrue(m.ready, "screen recording is optional"); XCTAssertNil(m.next)
    }
    // MARK: The first page of the public copy
    func testWelcomeLeadsOneStepAtATime() {
        let w = WelcomeModel(mac: .old("macOS 13.6")); XCTAssertEqual(w.next, .mac)
        w.mac = .fine("x"); XCTAssertEqual(w.next, .program); w.program = .stranger; XCTAssertEqual(w.next, .program); w.program = .works("2.1"); XCTAssertEqual(w.next, .key)
        w.hasKey = true; XCTAssertEqual(w.next, .cost); w.link = .failed(.noCredit); XCTAssertEqual(w.next, .cost); w.link = .works; XCTAssertNil(w.next)
        XCTAssertNil(SetupModel(checker: FakePermissions()).welcome, "the maker's copy never shows it"); XCTAssertFalse(GlideSettings().ownKey)
    }
    func testWelcomeWordsFollowTheRules() {
        for c in WelcomeCopy.allCases {
            let (en, fr) = c.pair; if c != .program { XCTAssertNotEqual(en, fr, "\(c)") }
            XCTAssertEqual(en.contains("%@"), fr.contains("%@"), "\(c)")
            for s in [en, fr] { XCTAssertFalse(s.isEmpty || s.contains("\u{2014}") || s.contains("\u{2013}") || s.contains("'") || s.contains("!"), s) }
            XCTAssertNil(fr.range(of: "[^\u{202F}\u{00A0}][?;:]", options: .regularExpression), fr)
        }
        XCTAssertEqual(Say.cost(0.129, .fr, own: true), "0,13\u{00A0}$"); XCTAssertEqual(Say.cost(0.004, .en, own: true), "Less than $0.01"); XCTAssertEqual(Say.cost(0.129, .en, own: false), "€0.13")
    }
    func testMenu() {
        let s = GlideSettings(), m = MenuBarItem(settings: s); s.values.language = .fr; m.needsAnswer = true; m.isWorking = true; m.rebuild()
        XCTAssertEqual(m.menu.items.filter { !$0.isSeparatorItem && !$0.title.hasPrefix("Skyglide ") }.map(\.title), ["Répondre à Skyglide", "Écrire une demande", "Écrire une grande tâche", "Arrêter", "Annuler la dernière action", "Mode privé", "Écouter «\u{202F}Hey Skyglide\u{202F}»", "Réglages", "Vérifier les autorisations", "Quitter Skyglide"])
        m.menu.performActionForItem(at: 6); XCTAssertTrue(s.values.privateMode)
        XCTAssertFalse(s.values.listensForName, "off until the user turns it on"); m.menu.performActionForItem(at: 7); XCTAssertTrue(s.values.listensForName)
        m.rebuild(); XCTAssertEqual(m.menu.items[7].state, .on)
    }
    func testIcons() {
        XCTAssertNotEqual(GlideIcon.menuBar(hearing: true).tiffRepresentation, GlideIcon.menuBar().tiffRepresentation); XCTAssertTrue(GlideIcon.menuBar(hearing: true).isTemplate)
        XCTAssertTrue(GlideIcon.menuBar().isTemplate); XCTAssertEqual(GlideIcon.app(pixels: 1024).width, 1024)
        XCTAssertNotNil(NSImage(data: GlideIcon.icns())); XCTAssertEqual(NSImage(data: GlideIcon.icns())?.representations.count, 10)
    }

    /// Opens the real panel for a moment. GLIDE_LIVE=1 only, because someone is using this Mac.
    func testLiveWindowsNeverTakeFocus() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["GLIDE_LIVE"] == "1")
        NSApplication.shared.setActivationPolicy(.accessory)
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let p = PillPresenter(settings: GlideSettings()); p.show(.acting("Checking the pill", step: 1, of: 2))
        let s = NSScreen.screens[0].frame; p.point(at: CGRect(x: s.midX - 60, y: 200, width: 120, height: 32))
        try await Task.sleep(for: .milliseconds(500))
        let panel = p.panel!
        XCTAssertTrue(panel.isVisible); XCTAssertEqual(panel.alphaValue, 1); XCTAssertEqual(panel.frame.height, Pill.compact + 2 * PillPanel.rim); XCTAssertFalse(panel.canBecomeKey)
        let t = await ask(p); try await Task.sleep(for: .milliseconds(400))
        XCTAssertGreaterThan(panel.frame.height, 200); XCTAssertFalse(panel.isKeyWindow); XCTAssertFalse(NSApp.isActive)
        XCTAssertEqual(NSWorkspace.shared.frontmostApplication?.processIdentifier, front)
        panel.close(); let a = await t.value; XCTAssertFalse(a)
        try await Task.sleep(for: .milliseconds(400)); XCTAssertFalse(panel.isVisible)
    }
}

@MainActor final class FakePermissions: PermissionChecking {
    var all: [Permission: PermissionStatus] = [:]
    func status(_ p: Permission) -> PermissionStatus { all[p] ?? .notAsked }
    func request(_ p: Permission) {}
}
