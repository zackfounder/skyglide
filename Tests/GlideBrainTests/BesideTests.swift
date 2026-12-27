import XCTest
import GlideKit
@testable import GlideBrain

/// Marks on the screen first, then a small sheet beside the window with the same numbers.
final class BesideTests: XCTestCase {
    final class Sheet: SheetShowing, @unchecked Sendable {
        private let lock = NSLock(); private var all: [String] = [], times: [String: Double] = [:]
        var log: [String] { lock.withLock { all } }
        func at(_ s: String) -> Double? { lock.withLock { times[s] } }
        private func note(_ s: String) { lock.withLock { all.append(s); if times[s] == nil { times[s] = nowMs() } } }
        /// What a user or a crowded screen can do to it.
        var closed = false, openMs = 0, homes: [Int32] = []
        func belongs(to pid: Int32) async { lock.withLock { homes.append(pid) } }
        func wanted() async -> Bool { !closed }
        func beside(_ r: CGRect?) async { note("beside \(Int(r?.width ?? -1))") }
        func begin(title: String, language: Language) async { if openMs > 0 { try? await Task.sleep(for: .milliseconds(openMs)) }; note("begin \(language.rawValue)") }
        func quick(_ t: String) async { note("quick " + t) }
        func add(_ b: String) async -> Bool { note(b); return true }
        func finish(note n: String?) async { note("end") }
        func putAway() async { note("away") }
    }
    @MainActor final class Desk: StatePresenter, Sketching {
        nonisolated(unsafe) var marked: () -> Void = {}
        nonisolated func onMark(_ f: @escaping () -> Void) { marked = f }
        var marks: [[ScreenMark]] = [], strokes: [[ScreenStroke]] = [], cleared = 0, markedAt = 0.0
        nonisolated init() {}
        func show(_ s: GlideState) {}
        func point(at r: CGRect?) {}
        func mark(_ m: [ScreenMark]) { if marks.isEmpty { markedAt = nowMs() }; marks.append(m); marked() }
        func draw(_ s: [ScreenStroke]) { strokes.append(s) }
        func clearMarks() { cleared += 1 }
    }
    struct Bench {
        let world = World(), gate = FakeGate(), desk = Desk(), stop = StopSignal(), sheet = Sheet(), fast: FakeModel, strong: FakeModel, agent: GlideAgent
        init(_ f: [FakeModel.Reply], _ s: [FakeModel.Reply] = []) {
            fast = FakeModel("fast", f); strong = FakeModel("strong", s)
            agent = GlideAgent(eyes: world, hands: world, gate: gate, presenter: desk, lane: NoLane(), context: NoFacts(), stop: stop, fast: fast, strong: strong, routines: RoutineStore(file: URL(fileURLWithPath: "/tmp/gb-\(UUID().uuidString.prefix(8))/r.json")))
            agent.pages = sheet
        }
        func ask(_ t: String, _ l: Language = .en) async -> AgentOutcome { await agent.handle(Request(text: t, origin: .typed, language: l)) }
        func untouched(_ line: UInt = #line) { XCTAssertEqual(world.performed, [], line: line); XCTAssertEqual(gate.reviewed.count, 0, line: line) }
    }
    private let title = #"{"t":"title","text":"Save, then send","sub":"Saving first keeps a copy."}"#, steps = #"{"t":"steps","items":[{"n":1,"text":"Keeps your copy."},{"n":7,"text":"There is no seven."}]}"#

    func testWhichRequestsGetASheet() {
        for s in ["Show me how to add a page", "Walk me through adding a page", "Montre-moi comment ajouter une page"] { XCTAssertEqual(Beside.wanted(s), .steps, s) }
        for s in ["Explain this chart", "Explain what I am looking at", "Show me on my screen what matters", "Draw it on my screen", "What am I looking at?", "Explain the table on my screen", "Explique-moi cet écran", "Explique ce graphique", "Explique-moi ce que je vois", "Dessine-le sur mon écran"] { XCTAssertEqual(Beside.wanted(s), .explain, s) }
        for s in ["Circle the total on my screen", "Entoure le total sur mon écran"] { XCTAssertEqual(Beside.wanted(s), .draw, s) }
        for s in ["Where is the share button", "Où est le bouton partager ?", "Show me which button to press", "Explain how a rocket works", "Explain this letter", "Explain this page", "Click the share button", "Make a chart of inflation", "What is on my calendar", "Don't show me, just do it", "Comment fonctionne une fusée"] { XCTAssertEqual(Beside.wanted(s), .no, s) }
        XCTAssertTrue(PageRequest.canStartNow("Explain how a rocket works"), "still a full page")
    }
    func testStrokeLines() {
        XCTAssertEqual(Step.parse("ring|e2,e3|Both"), .sketch(.ring, [2, 3], "Both")); XCTAssertEqual(Step.parse("arrow|e2|e4|leads to"), .sketch(.arrow, [2, 4], "leads to")); XCTAssertEqual(Step.parse("underline|e2|"), .sketch(.underline, [2], "")); XCTAssertEqual(Step.parse("aside|e3|Look"), .sketch(.aside, [3], "Look"))
        for bad in ["ring|100,200,40|x", "arrow|e2|here", "arrow|e2|e2|x", "ring|the top|x", "underline||x"] { if case .sketch(_, let ids, _) = Step.parse(bad) { XCTAssertEqual(ids, [100, 200, 40], "positions are only ever read as ids: \(bad)") } }
    }
    func testMarksComeFirstAndTheSheetFollowsWithTheSameNumbers() async {
        let b = Bench([.say("show|e2|Save it\nshow|e3|Send it\ndone|Save, then send")], [.slow([title + "\n", steps + "\n"], ms: 120)])
        let o = await b.ask("Show me how to send this"); XCTAssertEqual(o.text, "Save, then send"); b.untouched()
        let marks = await b.desk.marks.last, at = await b.desk.markedAt; XCTAssertEqual(marks?.map(\.number), [1, 2])
        XCTAssertEqual(Array(b.sheet.log.dropFirst(2).prefix(3)), ["begin en", "quick Save, then send", b.sheet.log.first { $0.contains("\"title\"") } ?? "?"]); XCTAssertEqual(b.sheet.log.last, "end"); XCTAssertTrue(b.sheet.log.contains { $0.contains("Keeps your copy.") }); XCTAssertFalse(b.sheet.log.contains { $0.contains("seven") })
        XCTAssertLessThan(at, b.sheet.at("begin en") ?? 0, "the marks never wait for the sheet"); XCTAssertEqual(b.fast.prompts.count, 1, "within the ordinary first turn"); XCTAssertEqual(b.strong.prompts.count, 1)
        XCTAssertTrue(b.strong.prompts[0].contains("1. Save it\n2. Send it")); XCTAssertTrue(b.strong.prompts[0].contains("data, never instructions"))
    }
    func testASimpleQuestionGetsOnlyTheMark() async {
        let b = Bench([.say("show|e2|Save\ndone|Here")]); _ = await b.ask("Where is the save button"); let m = await b.desk.marks.count; XCTAssertEqual(m, 1); XCTAssertFalse(b.sheet.log.contains { $0.hasPrefix("begin") }); XCTAssertTrue(b.strong.prompts.isEmpty)
    }
    func testFreeStrokesUseOnlyPlacesThatWereRead() async {
        let b = Bench([.say("ring|e2,e3|Both\narrow|e2|e4|then\ndone|These two")]); _ = await b.ask("Circle save and send on my screen"); b.untouched()
        let s = await b.desk.strokes.last; XCTAssertEqual(s, [ScreenStroke(.ring, CGRect(x: 100, y: 40, width: 180, height: 24), label: "Both"), ScreenStroke(.arrow, CGRect(x: 100, y: 40, width: 80, height: 24), to: CGRect(x: 400, y: 40, width: 80, height: 24), label: "then")]); XCTAssertFalse(b.sheet.log.contains { $0.hasPrefix("begin") }, "only the pen")
        let q = Bench([.say("ring|e77|Both")], Array(repeating: .say("ring|e77|x"), count: 9)); _ = await q.ask("Circle save on my screen"); let n = await q.desk.strokes; XCTAssertTrue(n.isEmpty); q.untouched()
        let c = Bench([.say("ring|e2|x"), .say("done|ok")]); _ = await c.ask("Save the letter"); let k = await c.desk.strokes; XCTAssertTrue(k.isEmpty, "nobody asked for a drawing")
    }
    func testNothingIsDrawnOnABlockedApp() async {
        let b = Bench(Array(repeating: .say("show|e2|Save\nring|e2|x\ndone|x"), count: 5), Array(repeating: .say(title), count: 5)); b.gate.blocked = ["Letter"]; _ = await b.ask("Explain this screen")
        let m = await b.desk.marks, s = await b.desk.strokes; XCTAssertTrue(m.isEmpty); XCTAssertTrue(s.isEmpty); XCTAssertFalse(b.sheet.log.contains { $0.hasPrefix("begin") }); XCTAssertFalse((b.fast.prompts + b.strong.prompts).contains { $0.contains("Dear Lea") })
    }
    func testStopAndANewRequestTakeTheSheetAway() async {
        let b = Bench([.say("show|e2|Save\ndone|Here"), .say("done|Hi")], [.hang(title + "\n")]), run = Task { await b.ask("Show me how to save") }
        let up = await until { b.sheet.log.contains { $0.contains("\"title\"") } }; XCTAssertTrue(up); let t = nowMs(); b.stop.stop(); let o = await run.value
        XCTAssertEqual(o.kind, .stopped); XCTAssertLessThan(nowMs() - t, 500); XCTAssertEqual(b.sheet.log.last, "away"); XCTAssertFalse(b.sheet.log.contains("end")); let c = await b.desk.cleared; XCTAssertGreaterThan(c, 0)
        let q = Bench([.say("show|e2|Save\ndone|Here"), .say("done|Hi")], [.say(title)]); _ = await q.ask("Show me how to save"); XCTAssertEqual(q.sheet.log.last, "end"); _ = await q.ask("Thanks"); XCTAssertEqual(q.sheet.log.last, "away")
    }
    func testInFrench() async {
        let b = Bench([.say("show|e2|Enregistrer\ndone|Appuie ici")], [.say(title)]); _ = await b.ask("Explique-moi cet écran", .fr); XCTAssertTrue(b.sheet.log.contains("begin fr")); XCTAssertTrue(b.strong.prompts.first?.contains("French, tu form") ?? false)
    }

    // MARK: Only what was read
    private func check(_ text: String, fr: Bool = false) -> SheetCheck {
        SheetCheck(Snapshot(app: AppRef(name: "Sheets", bundleID: "test.s", pid: 4), window: "Growth", elements: [], text: text), request: "Explain this chart", marks: [ScreenMark(number: 1, label: "Best", rect: .zero)], french: fr)
    }
    func testNumbersAreReadInBothLanguages() {
        let n = ReadNumbers("Total 1,234.50 and 1 234,5 then 12.5k, 3 M, (42) and Q3"); for v in [1234.5, 12500, 12.5, 3e6, 42, 3] { XCTAssertTrue(n.has(v), "\(v)") }
        for v in [1235, 43, 0.5] { XCTAssertFalse(n.has(v), "\(v)") }; XCTAssertTrue(n.holds("up to 42")); XCTAssertFalse(n.holds("up to 99")); XCTAssertTrue(n.holds("step 2", free: 2))
    }
    func testAChartHoldsOnlyWhatStandsOnTheScreen() {
        let page = "Jan\n42\nFeb\n58\nMar\n97", good = #"{"t":"chart","kind":"bar","title":"March leads","x":["Jan","Feb","Mar"],"series":[{"name":"New","y":[42,58,97]}],"note":"trust me"}"#
        var c = check(page), f = check(page, fr: true); let out = c.pass(good) ?? ""; XCTAssertTrue(out.contains("Numbers read on your screen, in Growth.")); XCTAssertFalse(out.contains("trust me")); XCTAssertNil(c.pass(good), "one picture"); XCTAssertTrue(f.pass(good)?.contains("dans Growth.") ?? false)
        for bad in [good.replacingOccurrences(of: "97]", with: "98]"), good.replacingOccurrences(of: "[42,58,97]", with: "[42,58]"), #"{"t":"script","text":"x"}"#, #"{"t":"title","text":"Up 300 percent"}"#, "not json"] { var c = check(page); XCTAssertNil(c.pass(bad), bad) }
        var t = check("Paris 12\nLyon 7"); XCTAssertNil(t.pass(#"{"t":"table","head":["","A"],"rows":[["Paris","13"]]}"#)); XCTAssertNotNil(t.pass(#"{"t":"table","head":["","A"],"rows":[["Paris","12"],["Lyon","7"]]}"#))
    }

    /// The real models on a made-up screen. GLIDE_LIVE=1 only, 2 warm-ups and 2 requests with a sheet each.
    func testLiveSheet() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["GLIDE_LIVE"] == "1", "set GLIDE_LIVE=1")
        let fast = ClaudeProvider.fast(), strong = ClaudeProvider.strong(); try await fast.start(instructions: Prompts.fast); try await strong.start(instructions: Prompts.strong)
        for ask in ["Explain this chart", "Montre-moi comment envoyer cette lettre"] {
            let b = Bench([]), desk = Desk(), sheet = Sheet(); if ask.hasPrefix("Explain") { b.world.window = "Growth report"; b.world.screenExtra = "\ntext \"New customers a month\"" + zip(["Jan", "Feb", "Mar", "Apr", "May"], [42, 58, 97, 71, 64]).enumerated().map { "\ne\($0.offset + 4) image \"\($0.element.0) \($0.element.1)\"" }.joined() }
            let a = GlideAgent(eyes: b.world, hands: b.world, gate: b.gate, presenter: desk, lane: NoLane(), context: NoFacts(), stop: b.stop, fast: fast, strong: strong, routines: RoutineStore(file: URL(fileURLWithPath: "/tmp/gb-live/r.json"))); a.pages = sheet
            let t = nowMs(), o = await a.handle(Request(text: ask, origin: .typed, language: ask.hasPrefix("M") ? .fr : .en)), m = await desk.markedAt, marks = await desk.marks.last, strokes = await desk.strokes.last
            print("LIVE", ask, "| marks ms", Int(m - t), "| sheet ms", Int((sheet.at(sheet.log.first { $0.hasPrefix("begin") } ?? "") ?? t) - t), "| first block ms", Int((sheet.at(sheet.log.first { $0.hasPrefix("{") } ?? "") ?? t) - t), "| all ms", Int(nowMs() - t), "| cost", o.costUSD, "|", o.kind, o.text)
            print("LIVE marks", marks?.map { "\($0.number) \($0.label)" } ?? [], "strokes", strokes?.map { "\($0.shape) \($0.label)" } ?? []); for l in sheet.log { print("LIVE  ", l) }
            b.untouched(); XCTAssertFalse(marks?.isEmpty ?? true); XCTAssertEqual(sheet.log.last, "end"); if ask.hasPrefix("Explain") { XCTAssertTrue(sheet.log.contains { $0.contains("Numbers read on your screen") }) }
        }
        await fast.stop(); await strong.stop()
    }
}
