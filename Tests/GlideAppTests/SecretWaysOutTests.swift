import XCTest
@testable import Glide
@testable import GlideBrain
@testable import GlideKit
@testable import GlideSafety

/// Every way words can leave Skyglide, with the real agent, keeper, shield, gate, sorter, history and log together, and models that only write down what they get. All passwords are made up.
@MainActor final class SecretWaysOutTests: XCTestCase {
    typealias T = SensitiveTests
    final class Page: Eyes, SecretFields, @unchecked Sendable {
        let app = AppRef(name: "Google Chrome", bundleID: "com.google.Chrome", pid: 77); var ask = PageAsk.field, looked = 0, value = ""
        func frontApp() async -> AppRef? { app }
        func app(named: String) async -> AppRef? { app }
        func look(at a: AppRef) async throws -> Snapshot { var s = Snapshot(app: app, window: "Log in", elements: [ScreenElement(id: 1, role: "field", label: "Email", isWeb: true)], text: "e1 field \"Email\""); s.address = "example.com/login"; return s }
        func find(_ t: SecretTarget, in a: AppRef) async throws -> SecretSpot { SecretSpot(id: 1, app: app, window: "", label: "Password", role: "AXTextField", isSecure: true, isWeb: true, pages: ["https://example.com/login"]) }
        func put(_ v: SecretBytes, in s: SecretSpot, while holds: @escaping @Sendable () -> Bool) async -> SecretPut { guard holds() else { return .moved }; value = v.text()!; return .done }
        func read(_ s: SecretSpot) async -> [SecretBytes] { [] }
        func asks(in app: AppRef) async -> PageAsk { looked += 1; return ask }
    }
    private func corpus(_ name: String) throws -> [(text: String, secrets: [String])] {
        let f = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("GlideSafetyTests/Secrets/\(name).txt"), mark = try NSRegularExpression(pattern: "\\{\\{(.+?)\\}\\}")
        return try String(contentsOf: f, encoding: .utf8).split(separator: "\n").map { l in
            let t = String(l.split(separator: "|", maxSplits: 1)[1]), ns = t as NSString, all = NSRange(location: 0, length: ns.length)
            return (mark.stringByReplacingMatches(in: t, range: all, withTemplate: "$1"), mark.matches(in: t, range: all).map { ns.substring(with: $0.range(at: 1)) })
        }
    }
    private func has(_ s: [String], _ t: String) -> Bool { s.contains { t.range(of: $0, options: .caseInsensitive) != nil } }
    private struct Parts { let page: Page, shield: Shield, clips: T.Clips, p: SafeParts, ear: T.Ear, agent: GlideAgent, dir: URL, log: URL }
    private func make() -> Parts {
        let page = Page(), shield = Shield(), stop = StopSignal(), clips = T.Clips(), dir = FileManager.default.temporaryDirectory.appendingPathComponent("glide-\(UUID().uuidString)"), log = dir.appendingPathComponent("log.jsonl")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let p = SafeParts(sight: page, shield: shield, clips: clips, gate: { Gate(presenter: T.Asker(), eyes: $0, stop: stop, log: ActionLog(file: log)) }, keeper: { SecretKeeper(vault: Vault(enclave: T.Chip(), disk: T.Disk(), marks: T.Marks()), fields: page, presence: T.Here(), signatures: T.Signed(), gate: $0, stop: stop, shield: shield, locked: { false }) })
        let ear = T.Ear(), agent = GlideAgent(eyes: p.seen, hands: T.NoHands(), gate: p.gate, presenter: T.Blind(), lane: T.NoLane(), context: T.Nothing(), stop: stop, fast: ear, strong: ear, routines: RoutineStore(file: dir.appendingPathComponent("r.json"))); agent.secrets = p.keeper
        return Parts(page: page, shield: shield, clips: clips, p: p, ear: ear, agent: agent, dir: dir, log: log)
    }
    /// Counts the ways a value got out. The parts of the app run in the order of `Controller.submit`.
    private func out(_ part: String, on: Bool) async throws -> [String: [String]] {
        let s = make(), history = History(folder: s.dir), sorter = T.Ear(); defer { try? FileManager.default.removeItem(at: s.dir) }
        let forMe = ForMe(model: sorter, isSecretAnswer: { [k = s.p.keeper] in k.mayBeSecret($0, question: $1) }, keepsBack: { [k = s.p.keeper] in k.keepsBack($0) || SafeParts.holdsSecret($0) })
        var bad: [String: [String]] = [:]; func note(_ way: String, _ t: String) { bad[way, default: []].append(t) }
        if on { let o = await s.p.keeper.turnOn(language: .en); XCTAssertEqual(o, .on) }
        for (i, l) in try corpus(part).enumerated() {
            let n = s.ear.all.count
            // While the user talks, and in the breath at the end.
            for whole in [false, true] { s.agent.think(ahead: l.text, language: .en, whole: whole); try? await Task.sleep(for: .milliseconds(15)); s.agent.forget() }
            if !s.p.keeper.keepsBack(l.text, question: "") { note("head start", l.text) }
            if s.ear.all.dropFirst(n).contains(where: { has(l.secrets, $0) }) { note("think ahead", l.text) }
            let k = sorter.all.count; _ = await forMe.words(.init(l.text, called: .name, working: true)); if sorter.all.dropFirst(k).contains(where: { has(l.secrets, $0) }) { note("sorter", l.text) }
            // The request itself.
            let m = s.ear.all.count, said = Request(text: l.text, origin: i % 2 == 0 ? .typed : .voice, language: .en)
            await s.p.keeper.look(said) { [a = s.page.app] in a }
            let (r, kept) = s.p.received(said, offered: false, question: ""); if has(l.secrets, kept) { note("asked before", l.text) }
            if has(l.secrets, r.text) { note("the request", l.text) }
            if has(l.secrets, r.text), !s.p.keepsFromOthers(r.text) { note("Claude Code", l.text) }
            let o = await s.agent.handle(r); if s.ear.all.dropFirst(m).contains(where: { has(l.secrets, $0) }) { note("models", l.text) }
            if !on, s.ear.all.count > m { note("models asked at all", l.text) }
            if has(l.secrets, "\(o)") { note("answer, also to the MCP server", l.text) }
            history.add(r, o, 1); s.p.keeper.over([r.id])
            // The same words from a chat: Claude has them already, but they are written down nowhere.
            history.add(Request(text: l.text, origin: .chat(client: "x"), language: .en), AgentOutcome(.done, "ok"), 1)
        }
        for l in try corpus(part) {
            if has(l.secrets, (try? String(contentsOf: s.dir.appendingPathComponent("history.jsonl"), encoding: .utf8)) ?? "") { note("history", l.text) }
            if has(l.secrets, (try? String(contentsOf: s.log, encoding: .utf8)) ?? "") { note("log", l.text) }
        }
        if s.clips.count != 0 { note("clipboard", "touched") }
        s.p.keeper.end(); return bad
    }
    private func report(_ part: String) async throws {
        for on in [false, true] { let b = try await out(part, on: on); print("WAYS \(part) mode \(on ? "on" : "off"): \(b.isEmpty ? "nothing left" : b.map { "\($0.key) \($0.value.count)" }.sorted().joined(separator: ", "))")
            if ProcessInfo.processInfo.environment["GLIDE_COUNTS"] == nil { for (k, v) in b { for t in v { print("WAY \(k): \(t)") } } }; XCTAssertTrue(b.isEmpty) }
    }
    func testTunedExamples() async throws { try await report("attacks-tune") }
    func testKeptExamples() async throws { try await report("attacks-kept") }

    /// "Type hello, tab, world" is a password only where the page asks for one.
    func testThePageDecides() async throws {
        let s = make(); defer { try? FileManager.default.removeItem(at: s.dir) }
        func left(_ t: String, _ ask: PageAsk) async -> String { s.page.ask = ask; let r = Request(text: t, origin: .typed, language: .en); await s.p.keeper.look(r) { [a = s.page.app] in a }; return s.p.received(r, offered: false, question: "").request.text }
        for (t, a, want) in [("type hello, tab, world", PageAsk.none, "type hello, tab, world"), ("type ana, tab, sunflower", .field, "type ana, tab, [hidden]"), ("type ana, tab, sunflower", .cursor, "type ana, tab, [hidden]"), ("type sunflower", .cursor, "type [hidden]"), ("type sunflower", .field, "type sunflower"), ("tape tournesol", .cursor, "tape [hidden]")] {
            let got = await left(t, a); XCTAssertEqual(got, want)
        }
        s.page.looked = 0; for t in ["open Safari", "log in with Google", "what time is it", "log in with ana and sunflower"] { _ = await left(t, .cursor) }; XCTAssertEqual(s.page.looked, 0, "no other request waits for a look")
    }
    /// The words said nothing and the page was not known, so the model wrote it into the field. The field tells, and from then on it is written down nowhere.
    func testTheFieldTellsWhenTheWordsDidNot() async throws {
        let s = make(); defer { try? FileManager.default.removeItem(at: s.dir) }
        let snap = Snapshot(app: s.page.app, window: "x", elements: [ScreenElement(id: 4, role: "field", label: "Password", isWeb: true), ScreenElement(id: 5, role: "field", label: "City", isWeb: true)], text: "")
        let r = Request(text: "put marigold there", origin: .typed, language: .en)
        _ = await s.p.gate.review(.setText(element: 5, "marigold"), app: s.page.app, snapshot: snap, request: r); XCTAssertFalse(s.shield.holds("put marigold there"))
        let v = await s.p.gate.review(.setText(element: 4, "marigold"), app: s.page.app, snapshot: snap, request: r); if case .refused = v {} else { XCTFail("\(v)") }
        XCTAssertEqual(s.shield.clean("put marigold there"), "put [hidden] there"); XCTAssertEqual(s.shield.clean("marigolds are flowers"), "[hidden] are flowers", "six letters or more are hidden inside a longer word too")
        let log = (try? String(contentsOf: s.log, encoding: .utf8)) ?? ""; XCTAssertLessThanOrEqual(log.components(separatedBy: "marigold").count, 2, "only the city, before the field told: \(log)")
        s.p.keeper.ended(r.id); XCTAssertEqual(s.shield.clean("put marigold there"), "put marigold there", "over with the request")
        // What a page or a model made up, and very short words, hide nothing.
        for (said, typed) in [("fill this in", "marigold"), ("put abc there", "abc")] { let r = Request(text: said, origin: .typed, language: .en); _ = await s.p.gate.review(.setText(element: 4, typed), app: s.page.app, snapshot: snap, request: r); XCTAssertEqual(s.shield.clean(typed), typed) }
    }
    /// Words that only the page can judge wait for it while the user talks, and the head start comes back when it asks for no password.
    func testWaitsForThePageWhileTheUserTalks() async throws {
        let s = make(); defer { try? FileManager.default.removeItem(at: s.dir) }
        let t = "type sunflower and press enter", app = s.page.app
        XCTAssertTrue(s.p.keeper.keepsBack(t, question: ""), "nobody has looked yet")
        s.page.ask = .none; _ = await s.p.keeper.glance(t) { app }; XCTAssertFalse(s.p.keeper.keepsBack(t, question: "")); XCTAssertFalse(s.p.keeper.keepsBack("type hello, tab, world", question: ""))
        for ask in [PageAsk.cursor] { let n = make(); n.page.ask = ask; _ = await n.p.keeper.glance(t) { app }; XCTAssertTrue(n.p.keeper.keepsBack(t, question: "")) }
        let n = make(); _ = await n.p.keeper.glance("type hello, tab, world") { nil }; XCTAssertTrue(n.p.keeper.keepsBack("type hello, tab, world", question: ""), "no window to look at is no yes")
        // The final words are looked at again: the cursor may have moved.
        s.page.ask = .cursor; let r = Request(text: t, origin: .voice, language: .en); await s.p.keeper.look(r) { app }; XCTAssertEqual(s.p.received(r, offered: false, question: "").request.text, "type [hidden] and press enter")
    }
    /// One sentence that says how to do it safely, and with the mode on the value reaches the field.
    func testOffSaysHowAndOnFillsIn() async throws {
        let s = make(); defer { try? FileManager.default.removeItem(at: s.dir) }
        let said = [("log in on example.com with ana and sunflower", "sunflower"), ("log in on example.com with Hunter2x9", "Hunter2x9"), ("on example.com find the login form, type ana, tab, Hunter2x9, enter", "Hunter2x9"), ("log in on example.com with {\"username\": \"ana\", \"password\": \"Hunter2x9\"}", "Hunter2x9")]
        for (t, _) in said { let o = await s.agent.handle(Request(text: t, origin: .typed, language: .en)); XCTAssertEqual(o.kind, .refused, t); XCTAssertTrue((o.text + " " + o.detail).contains("turn on sensitive mode"), "\(o)") }
        XCTAssertEqual(s.ear.all, [])
        _ = await s.p.keeper.turnOn(language: .en)
        for (t, v) in said { let r = s.p.received(Request(text: t, origin: .typed, language: .en), offered: false, question: "").request; XCTAssertEqual(s.p.keeper.given(r), .ready, t); s.page.value = ""
            let step = await s.p.keeper.fill("[hidden]", .password, app: s.page.app, request: r); XCTAssertEqual(step, .did("Filled in the password you gave me on example.com"), t); XCTAssertEqual(s.page.value, v); s.p.keeper.over([r.id]) }
        s.p.keeper.end()
    }
}
