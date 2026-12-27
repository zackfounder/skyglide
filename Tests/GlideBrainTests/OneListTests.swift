import XCTest
@_spi(GlideSafety) import GlideKit
@testable import GlideBrain

/// One list of routines, for those kept by voice and those written in Settings.
final class OneListTests: XCTestCase {
    private var dir: URL!
    private var file: URL { dir.appendingPathComponent("routines.json") }
    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent("glide-list-\(UUID().uuidString)"); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }
    private func written(_ n: String, _ q: String, at: Int? = nil) -> Routine { Routine(name: n, request: q, dailyAt: at) }

    func testTheOldFilesMoveInAndNothingIsLost() throws {
        let was = try JSONEncoder().encode([Routine(name: "Morning mail", request: "Open Notes", steps: [.init(app: "Notes", action: .openApp("Notes"), target: nil)])])
        // As the old version wrote it: without the new fields.
        let plain = try JSONSerialization.data(withJSONObject: (try JSONSerialization.jsonObject(with: was) as! [[String: Any]]).map { $0.filter { ["name", "request", "steps", "savedAt"].contains($0.key) } }); try plain.write(to: file)
        let s = RoutineStore(file: file); XCTAssertEqual(s.routines.map(\.name), ["Morning mail"]); XCTAssertEqual(s.routines[0].steps.count, 1)
        let a = written("Morning mail", "Read me my mail", at: 480), b = written("Tidy", "Tidy my downloads")
        try s.moveIn([a, b]); try s.moveIn([a, b])      // a second time changes nothing
        XCTAssertEqual(s.routines.map(\.name), ["Morning mail", "Morning mail 2", "Tidy"]); XCTAssertEqual(s.named("morning mail 2")?.id, a.id); XCTAssertEqual(s.named("Morning mail 2")?.dailyAt, 480)
        XCTAssertEqual(s.named("Morning mail")?.steps.count, 1)
        XCTAssertEqual(try Data(contentsOf: RoutineStore.copy(of: file)), plain, "the old file stays as it was")
        XCTAssertEqual(RoutineStore(file: file).routines, s.routines)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600); XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: RoutineStore.copy(of: file).path)[.posixPermissions] as? Int, 0o600)
        try s.delete("Tidy"); XCTAssertEqual(try Data(contentsOf: RoutineStore.copy(of: file)), plain, "the copy is made once")
    }
    func testOneRoutineThatCannotBeReadDoesNotHideTheOthers() throws {
        let good = try JSONSerialization.jsonObject(with: JSONEncoder().encode([written("Tidy", "Tidy up")])) as! [Any]
        let d = try JSONSerialization.data(withJSONObject: good + [["name": "From the future", "steps": "?"]]); try d.write(to: file)
        let s = RoutineStore(file: file); XCTAssertEqual(s.routines.map(\.name), ["Tidy"])
        let kept = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.contains("damaged") }; XCTAssertEqual(kept.count, 1); XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent(kept[0])), d)
    }
    func testSavingByVoiceNeverReplacesWordsWrittenInSettings() throws {
        let s = RoutineStore(file: file); try s.moveIn([written("Mail", "Read me my mail", at: 480)])
        let step = Routine.Step(app: "Notes", action: .openApp("Notes"), target: nil)
        XCTAssertEqual(try s.save(Routine(name: "Mail", request: "Open Notes", steps: [step])).name, "Mail 2"); XCTAssertEqual(s.named("Mail")?.request, "Read me my mail")
        // One that was kept by voice is replaced as before, and stays daily.
        let id = s.named("Mail 2")!.id; try s.edit { l in l[1].dailyAt = 600 }
        try s.save(Routine(name: "mail 2", request: "Open Safari", steps: [step])); XCTAssertEqual(s.routines.count, 2); XCTAssertEqual(s.named("Mail 2")?.id, id); XCTAssertEqual(s.named("Mail 2")?.dailyAt, 600); XCTAssertEqual(s.named("Mail 2")?.request, "Open Safari")
    }
    func testWords() {
        func p(_ t: String) -> RoutineWords.Ask? { RoutineWords.parse(t) }
        XCTAssertEqual(p("What are my routines?"), .list); XCTAssertEqual(p("montre-moi mes routines"), .list); XCTAssertEqual(p("quelles sont mes routines"), .list); XCTAssertEqual(p("show me my routines please"), .list)
        XCTAssertEqual(p("Rename the routine Morning mail to Early mail"), .rename("Morning mail", "Early mail")); XCTAssertEqual(p("renomme la routine Courrier en Courrier du matin."), .rename("Courrier", "Courrier du matin")); XCTAssertEqual(p("rename my Tidy routine to Clean up"), .rename("Tidy", "Clean up"))
        XCTAssertEqual(p("delete the routine Tidy"), .delete("Tidy")); XCTAssertEqual(p("supprime ma routine Courrier"), .delete("Courrier")); XCTAssertEqual(p("delete the Tidy routine"), .delete("Tidy"))
        XCTAssertEqual(p("Run Morning mail every day at 8:30"), .daily("Morning mail", 510)); XCTAssertEqual(p("run Tidy every evening at 7"), .daily("Tidy", 1140)); XCTAssertEqual(p("every morning at 8 run Tidy"), .daily("Tidy", 480))
        XCTAssertEqual(p("Lance Courrier tous les jours à 8h30"), .daily("Courrier", 510)); XCTAssertEqual(p("programme la routine Courrier tous les soirs à 7 heures"), .daily("Courrier", 1140)); XCTAssertEqual(p("schedule Tidy daily at 6 pm"), .daily("Tidy", 1080)); XCTAssertEqual(p("tous les matins à 9h lance Courrier"), .daily("Courrier", 540))
        XCTAssertEqual(p("stop running Tidy every day"), .onlyWhenAsked("Tidy")); XCTAssertEqual(p("don't run Tidy every day anymore"), .onlyWhenAsked("Tidy")); XCTAssertEqual(p("ne lance plus Courrier tous les jours"), .onlyWhenAsked("Courrier")); XCTAssertEqual(p("arrête de lancer Courrier tous les jours"), .onlyWhenAsked("Courrier"))
        XCTAssertEqual(p("run Tidy every Monday at 8"), .otherDays("Tidy")); XCTAssertEqual(p("lance Courrier tous les lundis à 8h"), .otherDays("Courrier"))
        for no in ["run Tidy", "delete the file Tidy", "rename report.txt to notes.txt", "what is a routine", "open Notes", "play music every day at 8 in the kitchen", "supprime le dossier routines", "write a routine for the gym"] { XCTAssertNil(p(no), no) }
    }
    private final class Asked: @unchecked Sendable { var cards: [ApprovalCard] = [], yes = true }
    func testByVoice() async throws {
        let s = RoutineStore(file: file), asked = Asked(), k = RoutineSkill(s) { asked.cards.append($0); return asked.yes }
        try s.moveIn([written("Tidy", "Tidy my downloads"), written("Courrier", "Lis-moi mon courrier")])
        func say(_ t: String, _ l: Language = .en, free: Bool = false, _ o: Origin = .voice) async -> LocalAnswer? { var r = Request(text: t, origin: o, language: l); r.handsFree = free; return await k.answer(r) }
        let a = await say("run Tidy every day at 8"); XCTAssertEqual(a?.ok, true); XCTAssertEqual(s.named("Tidy")?.dailyAt, 480); XCTAssertEqual(s.named("Tidy")?.isOn, true); XCTAssertTrue(a?.text.contains("8:00") == true, a?.text ?? "")
        let b = await say("renomme la routine Courrier en Tidy", .fr); XCTAssertEqual(b?.ok, false, "the name is taken"); XCTAssertNotNil(s.named("Courrier"))
        let c = await say("renomme la routine courrier en Lettres", .fr); XCTAssertEqual(c?.ok, true); XCTAssertNotNil(s.named("Lettres")); XCTAssertTrue(asked.cards.isEmpty)
        let d = await say("stop running Tidy every day"); XCTAssertEqual(d?.ok, true); XCTAssertNil(s.named("Tidy")?.dailyAt)
        // Deleting for good asks, and a no keeps it.
        asked.yes = false; _ = await say("delete the routine Tidy"); XCTAssertEqual(asked.cards.count, 1); XCTAssertNotNil(s.named("Tidy"))
        asked.yes = true; let e = await say("delete the routine Tidy"); XCTAssertEqual(e?.ok, true); XCTAssertNil(s.named("Tidy"))
        // Without the key held, every change asks.
        asked.yes = false; _ = await say("run Lettres every day at 8", free: true); XCTAssertEqual(asked.cards.count, 3); XCTAssertNil(s.named("Lettres")?.dailyAt)
        let f = await say("delete the routine Nothing"); XCTAssertEqual(f?.ok, false)
        // Words about something that is no routine go on to the agent. A chat or a routine changes nothing.
        let g = await say("run the dishwasher every day at 8"); XCTAssertNil(g)
        for o in [Origin.chat(client: "x"), .routine("x")] { let x = await say("delete the routine Lettres", o == .routine("x") ? .en : .en, o); XCTAssertNil(x) }
    }
    func testRunTakesBothKindsFromOneList() async throws {
        let r = Rig(fast: [.say("done|Tidied"), .say("done|Tidied")]); try r.agent.routines.moveIn([written("Tidy", "Tidy my downloads"), written("Loop", "run Loop"), written("The report", "x")])
        XCTAssertNotNil(r.agent.routines.named("report"))
        let o = await r.ask("run Tidy"); XCTAssertEqual(o.kind, .done, o.text); XCTAssertTrue(r.fast.prompts.joined().contains("Tidy my downloads"))
        let l = await r.ask("run Loop"); XCTAssertNotEqual(l.kind, .done, "a routine that only starts itself ends")
        // A daily start replays the steps that were kept, with no model.
        try r.agent.routines.save(Routine(name: "Notes", request: "Open my notes", steps: [.init(app: nil, action: .openApp("Notes"), target: nil)]))
        let n = r.fast.prompts.count + r.strong.prompts.count
        let d = await r.agent.handle(Request(text: "Open my notes", origin: .routine("Notes"), language: .en)); XCTAssertEqual(d.kind, .done, d.text); XCTAssertEqual(r.fast.prompts.count + r.strong.prompts.count, n); XCTAssertEqual(r.gate.reviewed.last?.1.origin, .routine("Notes"))
    }
}
