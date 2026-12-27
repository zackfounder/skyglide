import XCTest
@_spi(GlideSafety) import GlideKit
@testable import GlideBrain

/// Sixty made-up follow-ups about ten pages and ten tasks of one day, written and labelled by two models that saw none of this code. Half are kept aside: FOLLOW=kept shows only counts.
/// The day itself is in `Recall/day.txt`. A third of the sentences are requests of their own and must bring nothing back.
final class FollowUpBench: XCTestCase {
    static let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Recall")
    static func sentences(_ set: String) throws -> [(want: String, l: Language, said: String)] {
        try String(contentsOf: dir.appendingPathComponent("follow-\(set).txt"), encoding: .utf8).split(separator: "\n").map { let p = $0.components(separatedBy: "\t"); return (p[0], p[1] == "fr" ? .fr : .en, p[2]) }
    }
    static let tasks: [(ask: String, end: String, l: Language, done: Bool)] = [
        ("check the weather in Paris this weekend", "9 degrees on Saturday, 11 on Sunday", .en, true), ("write an email to Lea about the December invoices", "Draft written in Mail, not sent", .en, true),
        ("crée une note avec les courses de la semaine", "La note Courses est créée", .fr, true), ("write the budget report for the school fair in Pages", "Pages stopped answering", .en, false),
        ("trouve l'adresse du dentiste, le docteur Roux", "12 rue Victor Hugo, Lyon", .fr, true), ("find a train from Paris to Lyon on Friday evening", "TGV at 18:04 for 45 euros", .en, true),
        ("renomme les photos de vacances par date", "42 photos renommées", .fr, true), ("message Sam that the meeting moved to Monday", "Message sent to Sam", .en, true),
        ("traduis le texte de la lettre en anglais", "La lettre est traduite", .fr, true), ("look up the price of the iPhone 17 at the Apple Store", "It costs 969 euros", .en, true)]
    /// The agent after those ten tasks, all of them longer ago than the few minutes it always remembered.
    static func dayOfTasks(later: Bool = false) async -> Rig {
        let script = tasks.map { FakeModel.Reply.say($0.done ? "append|e1|x\ndone|\($0.end)" : "cannot|\($0.end)") }, rest = Array(repeating: FakeModel.Reply.say("done|ok"), count: 40)
        let r = Rig(fast: script + rest, strong: rest); r.agent.remembers = 0; if later { r.agent.today.fresh = 0 }
        for t in tasks { _ = await r.agent.handle(Request(text: t.ask, origin: .typed, language: t.l)) }
        return r
    }
    /// Which task of the day the models were told about, T1 to T10, or NONE.
    static func recalled(_ r: Rig, _ said: String, _ l: Language) async -> String {
        let a = r.fast.prompts.count, b = r.strong.prompts.count
        _ = await r.agent.handle(Request(text: said, origin: .typed, language: l))
        let told = (r.fast.prompts.dropFirst(a) + r.strong.prompts.dropFirst(b)).joined(separator: "\n"), hits = tasks.indices.filter { told.contains(tasks[$0].ask) || told.contains(tasks[$0].end) }
        return hits.isEmpty ? "NONE" : hits.map { "T\($0 + 1)" }.joined(separator: "+")
    }
}

extension FollowUpBench {
    static var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.firstWeekday = 2; return c }
    static let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 16))!
    static let pages: [(day: Int, h: Int, m: Int, l: Language, kind: String, title: String, ask: String)] = [
        (26, 9, 10, .en, "table", "Flights from Paris to Lisbon", "compare flights from Paris to Lisbon in March"), (25, 15, 0, .en, "text", "Electric scooters compared", "write a report comparing electric scooters"),
        (25, 18, 30, .fr, "text", "Comment marche un moteur à explosion", "explique-moi comment marche un moteur à explosion avec des schémas"), (22, 12, 0, .en, "chart", "Oil prices since 2015", "make a chart of oil prices since 2015"),
        (21, 12, 0, .fr, "table", "Hôtels à Rome", "trouve des hôtels à Rome pour deux et fais un tableau"), (24, 12, 0, .en, "design", "Poster for the school fair", "design a poster for the school fair"),
        (16, 12, 0, .fr, "scene", "Le système solaire", "montre-moi le système solaire en 3D"), (18, 12, 0, .en, "table", "Laptops under 1000 euros", "compare laptops under 1000 euros"),
        (26, 10, 30, .fr, "text", "Recettes de crêpes", "donne-moi trois recettes de crêpes sur une page"), (26, 11, 45, .en, "text", "How vaccines work", "explain how vaccines work with drawings")]
    /// The ten pages on disk, as a restart finds them.
    static func shelf() throws -> (PageShelf, [UUID]) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("glide-follow-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let ids = pages.map { _ in UUID() }
        for (i, p) in pages.enumerated() {
            let at = calendar.date(from: DateComponents(year: 2026, month: 12, day: p.day, hour: p.h, minute: p.m))!
            try JSONEncoder().encode(KeptPage(id: ids[i], asked: PageRequest.title(p.ask), language: p.l, at: at, blocks: [#"{"t":"title","text":"\#(p.title)"}"#, #"{"t":"\#(p.kind)"}"#])).write(to: dir.appendingPathComponent(ids[i].uuidString + ".json"))
        }
        return (PageShelf(folder: dir), ids)
    }
    /// "soon": the last task ended just before. "later": it is longer ago than the few minutes in which "send that to him" still means it.
    func testNow() async throws {
        let (shelf, ids) = try Self.shelf()
        for later in [false, true] { for set in ["tune", "kept"] {
            var right: [Character: Int] = [:], of: [Character: Int] = [:], wrong = 0
            for s in try Self.sentences(set) {
                let desk = ShelfTests.Desk(), k = LastPageSkill(desk, shelf: shelf); k.clock = { Self.now }
                _ = await k.answer(Request(text: s.said, origin: .voice, language: s.l))
                let got = desk.brought.first.flatMap { b in ids.firstIndex(of: b.id).map { "P\($0 + 1)" } }, g: String; if let got { g = got } else { g = await Self.recalled(await Self.dayOfTasks(later: later), s.said, s.l) }
                let c = s.want.first!; of[c, default: 0] += 1; if g == s.want { right[c, default: 0] += 1 } else { if g != "NONE" { wrong += 1 }; if set == "tune" || ProcessInfo.processInfo.environment["FOLLOW"] == "kept" { print("now", s.want, g, s.said) } }
            }
            XCTAssertEqual(right["N"], of["N"], set); XCTAssertGreaterThanOrEqual(right["P"] ?? 0, 7, set); XCTAssertGreaterThanOrEqual(right["T"] ?? 0, later ? 4 : 6, set); XCTAssertLessThanOrEqual(wrong, 1, set)
            print("NOW \(set) \(later ? "later" : "soon"): pages \(right["P"] ?? 0)/\(of["P"]!), tasks \(right["T"] ?? 0)/\(of["T"]!), unrelated \(right["N"] ?? 0)/\(of["N"]!), something wrong brought back \(wrong)")
        } }
    }
    /// Forty-two requests of their own that share a place, a day, a person or a thing with an earlier page or task, a third kept aside. None may bring anything back.
    func testSharedWordsBringNothingBack() async throws {
        let (shelf, ids) = try Self.shelf()
        for set in ["shared-tune", "shared-kept"] {
            var right = 0; let all = try Self.sentences(set)
            for s in all {
                let desk = ShelfTests.Desk(), k = LastPageSkill(desk, shelf: shelf); k.clock = { Self.now }
                _ = await k.answer(Request(text: s.said, origin: .voice, language: s.l))
                var g = desk.brought.first.flatMap { b in ids.firstIndex(of: b.id).map { "P\($0 + 1)" } } ?? "NONE"; if g == "NONE" { g = await Self.recalled(await Self.dayOfTasks(), s.said, s.l) }
                if g == "NONE" { right += 1 } else if set == "shared-tune" || ProcessInfo.processInfo.environment["FOLLOW"] == "kept" { print("now", s.want, g, s.said) }
            }
            print("NOW \(set): unrelated \(right)/\(all.count)"); XCTAssertEqual(right, all.count, set)
        }
    }
}
