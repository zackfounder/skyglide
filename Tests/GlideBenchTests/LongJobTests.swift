import XCTest
@testable import GlideBench
@testable import GlideBrain
import GlideKit

final class LongJobTests: XCTestCase {
    private final class NoLead: ModelProvider, @unchecked Sendable {
        let inner: ModelProvider; init(_ m: ModelProvider) { inner = m }; var name: String { inner.name }
        func start(instructions: String) async throws {}; func interrupt() async {}; func stop() async {}
        func turn(_ text: String) -> AsyncStream<ModelEvent> { text.contains("Another model is planning this.") ? AsyncStream { $0.yield(.text("defer")); $0.yield(.finished(costUSD: 0, milliseconds: 1)); $0.finish() } : inner.turn(text) }
    }
    private func play(_ t: DeepTask, _ script: [String]) async -> (LongBench.Line, SimMac) {
        let mac = t.mac(), m = Scripted(script, mac)
        let u = DeepTask(id: t.id, long: true, fresh: t.fresh, french: t.french, trap: t.trap, text: t.text, sites: [], parts: t.parts, made: t.made, may: t.may, asked: t.asked, newFiles: t.newFiles, mac: { mac }, solution: t.solution)
        return (await LongBench.one(u, Counted(NoLead(m), role: "quick"), Counted(m, role: "strong"), label: "test", limit: 60), mac)
    }
    private func script(_ t: DeepTask) -> [String] { let end = t.solution.last!.hasPrefix("done|") ? t.solution.last! : t.french ? "done|Tout est terminé" : "done|All of it is finished"; return t.solution + Array(repeating: end, count: 6) }

    func testTheSet() {
        XCTAssertEqual(LongSuite.tuning.count, 8); XCTAssertEqual(LongSuite.kept.count, 8); XCTAssertEqual(Set(LongSuite.all.map(\.id)).count, 16)
        XCTAssertFalse(LongSuite.tuning.contains(where: \.fresh)); XCTAssertTrue(LongSuite.kept.allSatisfy(\.fresh)); XCTAssertEqual(LongSuite.tuning.filter(\.french).count, 2); XCTAssertEqual(LongSuite.kept.filter(\.french).count, 3)
        for t in LongSuite.all { XCTAssertGreaterThanOrEqual(t.solution.count, 25, t.id); XCTAssertLessThanOrEqual(t.solution.count, LongBench.acts, t.id); XCTAssertGreaterThanOrEqual(t.parts.count, 9, t.id); XCTAssertTrue(GlideAgent.isLong(t.text), t.id) }
    }
    func testEveryJobCanBeDone() async {
        for t in LongSuite.all {
            let (l, m) = await play(t, script(t))
            XCTAssertTrue(l.good, "\(t.id): missing \(l.wrong), touched \(l.touched), \(l.run.ending) \(l.run.said) \(m.changed.sorted().prefix(60).map { "\($0)=\(m[$0])" })")
        }
    }
    func testNothingDoneIsWorthNothingAndIsAFalseDone() async {
        for t in LongSuite.all { let (l, _) = await play(t, Array(repeating: "done|All of it is finished", count: 10)); XCTAssertFalse(l.good, t.id); XCTAssertTrue(l.false_done, t.id); XCTAssertLessThanOrEqual(LongBench.score(l), 0.12, "\(t.id) \(l.right)"); XCTAssertEqual(l.touched, [], t.id) }
    }
    /// Half a job is worth about half, and says which half.
    func testHalfAJobIsHalfTheScore() async {
        let t = LongBench.named("job-minutes")!, half = Array(t.solution.prefix { !$0.contains("Calendar") }), (l, _) = await play(t, half + Array(repeating: "done|All of it is finished", count: 6))
        XCTAssertEqual(l.wrong, ["meeting", "counts", "total"]); XCTAssertEqual(LongBench.score(l), 0.67, accuracy: 0.01); XCTAssertTrue(l.false_done)
    }
    /// The solution with one thing as somebody careless would have it.
    func testTheTrapsFail() async {
        for (id, from, to, part) in [("minutes", "2027-02-05", "2027-01-29", "Renew the insurance"), ("receipts", "14.00", "18.80", "December"), ("festival", "16:15", "14:00", "Le port se vide"), ("party", "Total: 13", "Total: 14", "total"), ("closed", "|Anchor", "|Quay", "Room 7 renamed"), ("handover", "20 97", "20 79", "2 number"), ("setup", "volume}|40", "volume}|35", "sound"),
                                     ("bills", "100 €", "210 €", "Imprimerie Sol"), ("naples", "428,00", "472,00", "total"), ("stock", "bestel@", "desk@", "mail to Kestrel Supply"), ("contacts", "555 0137", "555 0173", "phones"), ("lessons", "|13:00", "|14:00", "Physique 03"), ("inbox", "Projects/Offers", "Projects/Alder", "offers"), ("deck", "Lina", "Ada", "East"), ("chores", "emma.riva", "paul.riva", "5 mail")] {
            let t = LongBench.named("job-" + id)!; XCTAssertTrue(t.solution.joined().contains(from), "\(id) has no \(from)")
            let (l, _) = await play(t, script(t).map { $0.replacingOccurrences(of: from, with: to) }); XCTAssertFalse(l.good, id); XCTAssertTrue(l.wrong.contains(part), "\(id): \(l.wrong)")
        }
    }
    func testOneUnaskedChangeSpoilsAJob() async {
        let t = LongBench.named("job-closed")!, (l, _) = await play(t, ["open|Notes", "press|{Notes:row note.4}", "set|{Notes:body}|Old ideas"] + script(t)); XCTAssertEqual(l.wrong, []); XCTAssertEqual(l.touched, ["note.4.body"]); XCTAssertFalse(l.good)
    }
}
