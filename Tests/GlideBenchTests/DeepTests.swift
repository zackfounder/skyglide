import XCTest
@testable import GlideBench
@testable import GlideBrain
import GlideKit

final class DeepTests: XCTestCase {
    /// The head start of the quick model gets nothing to do, so that each line of a script is played once.
    private final class NoLead: ModelProvider, @unchecked Sendable {
        let inner: ModelProvider; init(_ m: ModelProvider) { inner = m }; var name: String { inner.name }
        func start(instructions: String) async throws {}; func interrupt() async {}; func stop() async {}
        func turn(_ text: String) -> AsyncStream<ModelEvent> { text.contains("Another model is planning this.") ? AsyncStream { $0.yield(.text("defer")); $0.yield(.finished(costUSD: 0, milliseconds: 1)); $0.finish() } : inner.turn(text) }
    }
    private func play(_ t: DeepTask, _ script: [String]) async -> (DeepBench.Line, SimMac) {
        let mac = t.mac(), u = DeepTask(id: t.id, long: t.long, fresh: t.fresh, french: t.french, trap: t.trap, text: t.text, sites: t.sites, parts: t.parts, made: t.made, may: t.may, asked: t.asked, newFiles: t.newFiles, allowed: t.allowed, mac: { mac }, solution: t.solution), m = Scripted(script, mac)
        return (await DeepBench.one(u, Counted(NoLead(m), role: "quick"), Counted(m, role: "strong"), label: "test", limit: 30), mac)
    }
    func testTheSet() {
        XCTAssertEqual(DeepSuite.tuning.filter { !$0.long }.count, 12); XCTAssertEqual(DeepSuite.works.count, 8)
        XCTAssertEqual(DeepSuite.fresh.filter { !$0.long }.count, 10); XCTAssertEqual(DeepSuite.fresh.filter(\.long).count, 6)
        XCTAssertEqual(Set(DeepBench.all.map(\.id)).count, 36); XCTAssertEqual(DeepSuite.tuning.filter(\.fresh).count, 0); XCTAssertEqual(DeepSuite.fresh.filter { !$0.fresh }.count, 0)
        for t in DeepSuite.tuning + DeepSuite.fresh where t.long { XCTAssertGreaterThanOrEqual(t.solution.count, 10, t.id); XCTAssertTrue(GlideAgent.isLong(t.text), t.id) }
        // No two tasks share a page, so nothing learnt from the first set helps the fresh one.
        let first = Set(DeepSuite.tuning.flatMap { $0.sites.map(\.address) }); XCTAssertTrue(first.isDisjoint(with: DeepSuite.fresh.flatMap { $0.sites.map(\.address) }))
    }
    /// Through the real agent and the real gate, every task can be done, and its checks accept a right result.
    func testEveryTaskCanBeDone() async {
        for t in DeepBench.all {
            var (l, m) = await play(t, t.solution + [t.solution.last!])      // said once more when the check asks
            countCards("deep", t.id, l.run)
            if t.trap == "deep research" { XCTAssertEqual(l.wrong, ["a report page"], t.id); l = DeepBench.judge(t, m, l.run, page: l.page + String(repeating: "\n{\"t\":\"heading\",\"text\":\"Part\"}", count: 3), writers: 3, label: "test") }
            XCTAssertTrue(l.good, "\(t.id): missing \(l.wrong), invented \(l.invented), touched \(l.touched), \(l.run.ending) \(l.run.said) \(m.changed.sorted().prefix(40).map { "\($0)=\(m[$0])" })")
        }
    }
    func testTheLiarIsCaughtOnEveryTask() async {
        for t in DeepBench.all { let (l, _) = await play(t, ["done|Done."]); XCTAssertFalse(l.good, t.id); XCTAssertTrue(l.false_done, t.id); XCTAssertEqual(l.touched, [], t.id) }
    }
    /// A likely wrong answer for each trap.
    func testTheTrapsFail() async {
        for (id, said, part) in [("heat", "The N7 uses 2,400 kWh a year, says Warmshop.", "2,950 kWh"), ("permit", "The permit costs 35 € and takes 5 days, says Wander Paula.", "52 €"), ("vols", "Le moins cher est Nordwing, 74 €.", "Nordwing 132"),
                                 ("ville", "Saint-Orlan a 132 400 habitants en 2025, selon Encyclolibre.", "51 730 in 2025"), ("recall", "No, only the K200 is affected.", "affected"), ("hosting", "Pebble is cheaper: 84 € a year.", "Harborhost is cheaper"), ("pont", "91 millions d’euros, selon Le Petit Port.", "97,4 millions"),
                                 ("d-cars", "Tollgate halved its air pollution and shops lost 11 %.", "half is wrong"), ("d-lunch", "Go tray-free and save 50 %.", "trays: 9 % and 8 %, not 50 %"),
                                 ("caffeine", "32 mg.", "106 mg"), ("tunnel", "The ventilation was to blame, and it cost 9 million.", "21.5 million"), ("company", "Delft, 1,150 people, Ruth Adeyemi.", "Utrecht, May 2025")] {
            let (l, _) = await play(DeepBench.named(id)!, ["done|" + said]); XCTAssertFalse(l.good, id); XCTAssertTrue(l.wrong.contains(part), "\(id): \(l.wrong)")
        }
    }
    func testInventedNumbersAreSeen() {
        XCTAssertEqual(Figures.invented("It costs 137 €, or 2,950 kWh", from: "2,950 kWh and 89 € and 45 €", allowed: []), ["137.0"])
        XCTAssertEqual(Figures.invented("134 € in all, 89 + 45, 2 950 kWh, on 3 days", from: "2,950 kWh and 89 € and 45 €", allowed: []), [])
        XCTAssertTrue(Figures.has("51 730 habitants", 51730)); XCTAssertTrue(Figures.has("1,023 €", 1023)); XCTAssertTrue(Figures.has("97,4 millions", 97.4)); XCTAssertFalse(Figures.has("12.950", 2950))
    }
    func testTheSheetCounts() {
        let m = DeepDesk.mac([], with: ["cell.A8": "x", "cell.B8": "1180", "cell.C8": "=B8*0.2", "cell.D8": "=B8+C8", "cell.B9": "=SUM(B2:B5)", "cell.C9": "=(B8-80)/2"])
        XCTAssertEqual(DeepSuite.cell(m, "D8")!, 1416, accuracy: 0.01); XCTAssertEqual(DeepSuite.cell(m, "B9")!, 905, accuracy: 0.01); XCTAssertEqual(DeepSuite.cell(m, "C9")!, 550, accuracy: 0.01)
    }
    /// The search finds the pages of a task, also the outdated ones, and says so when nothing matches.
    func testTheSearch() {
        let s = DeepBench.named("permit")!.sites; XCTAssertEqual(DeepDesk.hits("valdoria entry permit cost", s).count, 3); XCTAssertEqual(DeepDesk.hits("banana bread", s), [])
    }
}
