import XCTest
@_spi(GlideSafety) import GlideKit
@testable import GlideBrain

/// The last 30 pages on disk: what is kept, what never is, and what brings one back.
final class ShelfTests: XCTestCase {
    private var dir: URL!
    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent("glide-shelf-\(UUID().uuidString)") }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }
    final class Mode: @unchecked Sendable { var keeps = true, apps: [String]? = ["com.apple.Safari"], blocked: Set<String> = [] }
    final class Desk: PageShowing, @unchecked Sendable {
        var brought: [KeptPage] = [], memory: String?, busy = false
        func begin(title: String, language: Language) async {}; func quick(_ t: String) async {}; func add(_ b: String) async -> Bool { true }; func finish(note: String?) async {}
        func again() async -> String? { memory }; func lastTitleOnly() async -> String? { memory }
        func bring(_ p: KeptPage) async -> Bool { if !busy { brought.append(p) }; return !busy }
    }
    private func shelf(_ m: Mode) -> PageShelf { let s = PageShelf(folder: dir); s.rule = KeepRule(isOpen: { m.keeps }, isBlocked: { m.blocked.contains($0) }, holdsSecret: { $0.contains("sk-live") }); s.source = { m.apps }; return s }
    private func draw(_ s: PageShelf, _ title: String, _ blocks: [String]? = nil) { s.began(title, .en); for b in blocks ?? [#"{"t":"title","text":"\#(title)"}"#, #"{"t":"text","text":"x"}"#] { s.drew(b) }; s.finished(nil) }
    private var files: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasSuffix(".json") } }

    func testComesBackAfterARestartAndOnlyTheUserCanReadIt() async throws {
        let s = shelf(Mode()); draw(s, "Flights to Lisbon", [#"{"t":"title","text":"Flights to Lisbon"}"#, #"{"t":"table","head":["a"],"rows":[["1"]]}"#]); await s.settled()
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: dir.path)[.posixPermissions] as? Int, 0o700)
        XCTAssertEqual(files.count, 1); XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent(files[0]).path)[.posixPermissions] as? Int, 0o600)
        let again = shelf(Mode()), d = Desk(), k = LastPageSkill(d, shelf: again)
        for t in ["show me that table again", "the flights table", "rouvre le tableau des vols vers Lisbon"] { let a = await k.answer(Request(text: t, origin: .voice, language: .en)); if t.hasPrefix("rouvre") { continue }; XCTAssertEqual(a?.ok, true, t) }
        XCTAssertGreaterThanOrEqual(d.brought.count, 2); XCTAssertEqual(d.brought[0].blocks.count, 2)
        for t in ["open the table", "show me the kitchen table", "make a table of flights to Lisbon", "show me flights to Lisbon", "show me a table of flights"] { let a = await k.answer(Request(text: t, origin: .voice, language: .en)); XCTAssertNil(a, t) }
        let c = await k.answer(Request(text: "the flights table", origin: .chat(client: "x"), language: .en)); XCTAssertNil(c)
    }
    func testNothingIsKeptFromPrivateOrSensitiveModeOrABlockedAppOrWithASecret() async {
        let m = Mode(), s = shelf(m)
        m.keeps = false; draw(s, "Private"); m.keeps = true
        // Switched on, or off, while the page was written.
        s.began("Half", .en); s.drew(#"{"t":"text","text":"a"}"#); m.keeps = false; s.finished(nil); m.keeps = true
        m.keeps = false; s.began("Other half", .en); m.keeps = true; s.drew(#"{"t":"text","text":"a"}"#); s.finished(nil)
        m.apps = nil; draw(s, "Unknown maker"); m.apps = ["com.bank.app"]; m.blocked = ["com.bank.app"]; draw(s, "Bank"); m.blocked = []; m.apps = []
        draw(s, "Key", [#"{"t":"text","text":"sk-live-1"}"#]); await s.settled(); XCTAssertEqual(s.titles, []); XCTAssertEqual(files, [])
        // Blocked later: the page goes too.
        m.apps = ["com.mail.app"]; draw(s, "Mail"); await s.settled(); XCTAssertEqual(files.count, 1); m.blocked = ["com.mail.app"]; s.check(); await s.settled(); XCTAssertEqual(files, []); XCTAssertEqual(s.titles, [])
        // What skills of this Mac draw is kept only when they say so.
        m.apps = nil; s.next("My memory", keep: false); draw(s, "My memory"); s.next("Sums", keep: true); draw(s, "Sums"); draw(s, "After"); XCTAssertEqual(s.titles.map(\.text), ["Sums"])
    }
    func testAtMostThirtyAndForgetAll() async {
        let s = shelf(Mode()); for i in 0..<33 { draw(s, "Page \(i)") }; await s.settled()
        XCTAssertEqual(s.titles.count, 30); XCTAssertEqual(files.count, 30); XCTAssertEqual(s.titles.first?.text, "Page 32"); XCTAssertEqual(s.titles.last?.text, "Page 3")
        let k = LastPageSkill(Desk(), shelf: s) { _ in false }; _ = await k.answer(Request(text: "forget all my pages", origin: .voice, language: .en)); XCTAssertEqual(s.titles.count, 30, "it asks first")
        let y = LastPageSkill(Desk(), shelf: s) { _ in true }, a = await y.answer(Request(text: "Oublie toutes les pages", origin: .voice, language: .fr)); XCTAssertEqual(a?.ok, true); await s.settled(); XCTAssertEqual(s.titles, []); XCTAssertEqual(files, [])
        s.drew(#"{"t":"text","text":"late"}"#); s.finished(nil); await s.settled(); XCTAssertEqual(files, [], "a page that was open is not written again")
    }
    func testAChangedDesignTakesTheFirstOnesPlace() async {
        let s = shelf(Mode()); draw(s, "Poster", [#"{"t":"design","live":true,"html":"a"}"#, #"{"t":"design","live":false,"html":"b"}"#]); s.drew(#"{"t":"design","live":false,"html":"c"}"#); await s.settled()
        XCTAssertEqual(s.titles.count, 1); let p = await s.page(s.titles[0].id); XCTAssertEqual(p?.blocks, [#"{"t":"design","live":false,"html":"c"}"#])
    }
    func testWhileAnotherIsWritten() async {
        let s = shelf(Mode()); draw(s, "Flights to Lisbon", [#"{"t":"table","head":["a"],"rows":[["1"]]}"#]); let d = Desk(); d.busy = true
        let a = await LastPageSkill(d, shelf: s).answer(Request(text: "the flights table", origin: .voice, language: .en)); XCTAssertEqual(a?.ok, false)
    }
    func testTimes() {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Paris")!; c.firstWeekday = 2
        func d(_ day: Int, _ h: Int) -> Date { c.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h))! }
        func hit(_ s: String, _ day: Int, _ h: Int) -> Bool { var t = " \(PageFind.fold(s).joined(separator: " ")) "; return PageTime.take(&t, now: d(26, 16), calendar: c)?.contains(d(day, h)) == true }
        for (s, day, h) in [("yesterday's report", 25, 15), ("the page from this morning", 26, 9), ("hier soir", 25, 20), ("avant-hier", 24, 12), ("la page de lundi", 21, 10), ("last week", 16, 10), ("la semaine dernière", 18, 10), ("two days ago", 24, 10), ("il y a trois jours", 23, 10), ("Thursday morning", 24, 9), ("last night", 25, 22)] { XCTAssertTrue(hit(s, day, h), s) }
        for (s, day, h) in [("yesterday", 26, 9), ("hier matin", 25, 18), ("this morning", 25, 9), ("last week", 26, 9), ("lundi", 22, 9)] { XCTAssertFalse(hit(s, day, h), s) }
    }
    // MARK: What a second reader found
    func testSlidesPostersAndLogosAreFound() async {
        for (asked, said) in [("Make a presentation about volcanoes", "show me the presentation about volcanoes"), ("Make slides about volcanoes", "reopen the volcanoes slides"), ("Design a slide deck about volcanoes", "bring back the deck about volcanoes"), ("Make a slideshow about volcanoes", "show me the volcanoes slideshow again"),
                              ("Fais un diaporama sur les volcans", "remontre-moi le diaporama sur les volcans"), ("Fais des diapos sur les volcans", "rouvre les diapos sur les volcans"), ("Fais une présentation sur les volcans", "montre-moi la présentation sur les volcans"),
                              ("Design a poster for the jazz concert", "the jazz concert poster"), ("Dessine un logo pour la boulangerie", "remontre le logo de la boulangerie"), ("Crée une affiche pour le concert", "montre-moi l'affiche du concert")] {
            let s = PageShelf(folder: dir.appendingPathComponent(UUID().uuidString)); s.source = { [] }; draw(s, asked, [#"{"t":"text","text":"x"}"#]); await s.settled()
            let d = Desk(); _ = await LastPageSkill(d, shelf: s).answer(Request(text: said, origin: .voice, language: .en)); XCTAssertEqual(d.brought.count, 1, said)
        }
    }
    /// A report, a list or a presentation may be a file of the user's. Only words that mean a page from before bring one of ours.
    func testFindTheReportMayMeanAFile() async {
        let s = shelf(Mode()); draw(s, "Report about electric scooters"); await s.settled()
        func got(_ t: String) async -> Int { let d = Desk(); _ = await LastPageSkill(d, shelf: s).answer(Request(text: t, origin: .voice, language: .en)); return d.brought.count }
        for t in ["find the report about scooters", "open the report about scooters", "where is the scooters report", "retrouve le rapport sur les scooters", "ouvre le rapport scooters"] { let n = await got(t); XCTAssertEqual(n, 0, t) }
        for t in ["find the report you made about scooters", "reopen the report about scooters", "show me the report about scooters", "today's report about scooters", "find the page about scooters"] { let n = await got(t); XCTAssertEqual(n, 1, t) }
    }
    /// The window was closed before a page of this Mac began, so the word about it waits for nobody.
    func testWhatWasSaidAboutOnePageIsNotUsedForTheNext() async {
        let m = Mode(), s = shelf(m); m.apps = nil; s.next("Sums", keep: true); draw(s, "Made from a private window"); s.next("Sums", keep: true); s.begun(); draw(s, "Sums"); await s.settled(); XCTAssertEqual(s.titles.map(\.text), [])
    }
}
