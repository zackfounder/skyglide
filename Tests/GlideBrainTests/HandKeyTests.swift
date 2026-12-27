import XCTest
import GlideKit
@testable import GlideBrain

/// A made up Vercel page and a made up keeper. No value here is real, and none may reach a model, the report or the page of the user.
final class HandKeyTests: XCTestCase {
    static let value = "Zq7Rk2Xw9Lm4Tb8Vn3Hc", talk = "Claude\nIn Vercel, project paper-kites, open Settings, Environment Variables and add STRIPE_SECRET_KEY with your secret key, for Production.\nTell me when it is saved."
    static let read = HandoffTests.json([["title": "Add the environment variable STRIPE_SECRET_KEY", "place": "Vercel, project paper-kites", "values": [["name": "Name", "value": "STRIPE_SECRET_KEY"], ["name": "Environment", "value": "Production"]], "quote": "add STRIPE_SECRET_KEY with your secret key"]])

    /// Claude's window and a settings page with a form.
    final class Site: Eyes, Hands, @unchecked Sendable {
        let lock = NSLock(), claude = AppRef(name: "Claude", bundleID: "com.anthropic.claudefordesktop", pid: 11), chrome = AppRef(name: "Chrome", bundleID: "com.google.Chrome", pid: 12)
        var talk = HandKeyTests.talk, front = "Claude", box = "", sent: [String] = [], name = "", env = "", value = "", saved: [String] = [], refuses = false, pressed: [Int] = []
        func frontApp() async -> AppRef? { lock.withLock { front } == "Claude" ? claude : chrome }
        func app(named n: String) async -> AppRef? { n == "Claude" ? claude : n == "Chrome" ? chrome : nil }
        func look(at a: AppRef) async throws -> Snapshot { lock.withLock {
            if a == claude {
                var s = Snapshot(app: a, window: "Claude", elements: [ScreenElement(id: 1, role: "textarea", label: "Write your prompt to Claude", value: box, isWeb: true, frame: CGRect(x: 0, y: 700, width: 500, height: 40)), ScreenElement(id: 2, role: "button", label: "Send message", isWeb: true)], text: "")
                s.page = talk + "\n" + sent.joined(separator: "\n"); return s
            }
            var s = Snapshot(app: a, window: "Environment Variables", elements: [ScreenElement(id: 1, role: "field", label: "Key", value: name, isWeb: true), ScreenElement(id: 2, role: "field", label: "Value", value: value, isWeb: true), ScreenElement(id: 3, role: "field", label: "Environment", value: env, isWeb: true), ScreenElement(id: 4, role: "button", label: "Save", isWeb: true)],
                             text: "e1 field \"Key\" = \"\(name)\"\ne2 field \"Value\" = \"\(value)\"\ne3 field \"Environment\" = \"\(env)\"\ne4 button \"Save\"")
            s.page = "Environment Variables\n" + saved.joined(separator: "\n"); return s
        } }
        func target(of action: Action, in snapshot: Snapshot?) async -> CGRect? { nil }
        func undoLast() async throws -> ActionResult { ActionResult(ok: true, summary: "", canUndo: false) }
        func perform(_ a: AuthorizedAction) async throws -> ActionResult { lock.withLock {
            switch a.action {
            case .openApp(let n), .switchTo(let n): front = n == "Claude" ? n : "Chrome"
            case .setText(let e, let t): if front == "Claude" { box = t } else if e == 1 { name = t } else if e == 2 { value = t } else { env = t }
            case .press(let e):
                pressed.append(e)
                if front == "Claude" { sent.append(box); box = "" } else if e == 4, !refuses { saved.append("\(name) \(env) ••••••"); name = ""; value = ""; env = "" }
            default: break
            }
            return ActionResult(ok: true, summary: "", canUndo: false)
        } }
    }
    final class Keeper: SecretKeeping, @unchecked Sendable {
        let site: Site; var saved = ["Stripe key", "Resend key"], fills: [String] = [], handed: [Bool] = [], says: SecretStep?
        init(_ s: Site) { site = s }
        func hint(for r: Request) -> String { "" }
        func names(in w: String, for r: Request) -> [String] { saved.filter { w.lowercased().contains($0.lowercased().replacingOccurrences(of: " key", with: "")) } }
        func fill(_ n: String, _ t: SecretTarget, app: AppRef?, request: Request) async -> SecretStep {
            fills.append("\(n) \(t)"); handed.append(Handed.now != nil); if let says { return says }; guard saved.contains(n) else { return .again("no") }
            site.lock.withLock { site.value = HandKeyTests.value }; return .did("Filled in \(n)")
        }
        func take(_ n: String, _ e: Int, app: AppRef?, request: Request) async -> SecretStep { .refused("no") }
    }
    /// Does what a careful model would do on this page, one step for each look.
    final class Hand: ModelProvider, @unchecked Sendable {
        let name = "hand", site: Site, lock = NSLock(); private(set) var prompts: [String] = []
        init(_ s: Site) { site = s }
        func start(instructions: String) async throws {}; func stop() async {}; func interrupt() async {}
        func turn(_ t: String) -> AsyncStream<ModelEvent> { AsyncStream { k in
            lock.withLock { prompts.append(t) }
            let say = site.lock.withLock { () -> String in site.front == "Claude" ? "open|Chrome" : !t.contains("STRIPE_SECRET_KEY") ? "done|It is there" : site.name.isEmpty ? "set|e1|STRIPE_SECRET_KEY" : site.env.isEmpty ? "set|e3|Production" : "done|The form is ready" }
            k.yield(.text(say + "\n")); k.yield(.finished(costUSD: 0.001, milliseconds: 1)); k.finish()
        } }
    }
    struct Kit {
        let site = Site(), keeper: Keeper, fast: Hand, reader: FakeModel, paper = Paper(), stop = StopSignal(), handoff: Handoff, agent: GlideAgent, gate = FakeGate()
        init(_ read: String = HandKeyTests.read) {
            keeper = Keeper(site); fast = Hand(site); reader = FakeModel("reader", [.say(read)]); let r = reader
            agent = GlideAgent(eyes: site, hands: site, gate: gate, presenter: Screen(), lane: NoLane(), context: NoFacts(), stop: stop, fast: fast, strong: fast, routines: RoutineStore(file: URL(fileURLWithPath: "/tmp/gl-\(UUID().uuidString.prefix(8)).json"))); agent.secrets = keeper
            handoff = Handoff(agent: agent, eyes: site, hands: site, gate: gate, asker: Asker(), presenter: Screen(), stop: stop, secret: { $0.hasPrefix("sk_") }, model: { r }); handoff.pages = paper
        }
        func ask(_ t: String, _ o: Origin = .typed) async -> AgentOutcome? { await handoff.answer(Request(text: t, origin: o, language: .en)) }
        /// Everything a model, the user's page or Claude got to read.
        var told: String { (fast.prompts + reader.prompts).joined(separator: "\n") + "\(paper.blocks)" + site.sent.joined() }
    }

    func testTheKeyIsNamedPreparedFilledAndSaved() async throws {
        let k = Kit(), first = await k.ask("do what Claude just said"), o = try XCTUnwrap(first)
        XCTAssertEqual(o.kind, .needsHelp); XCTAssertTrue(o.detail.contains("STRIPE_SECRET_KEY"), o.detail); XCTAssertEqual(k.site.name, "STRIPE_SECRET_KEY"); XCTAssertEqual(k.site.env, "Production"); XCTAssertEqual(k.site.value, ""); XCTAssertEqual(k.site.pressed, []); XCTAssertEqual(k.keeper.fills, [])
        let turns = k.fast.prompts.count, second = await k.ask("use my Stripe key"), d = try XCTUnwrap(second)
        XCTAssertEqual(d.kind, .done, d.detail); XCTAssertEqual(k.keeper.fills, ["Stripe key element(2)"]); XCTAssertEqual(k.keeper.handed, [false], "the keeper gets the user's own words, not the words of a session")
        XCTAssertEqual(k.site.saved, ["STRIPE_SECRET_KEY Production ••••••"]); XCTAssertEqual(k.fast.prompts.count, turns, "no model looks while the value is on the page"); XCTAssertFalse(k.told.contains(Self.value))
        XCTAssertEqual(k.site.sent.count, 1); XCTAssertTrue(k.site.sent[0].contains("STRIPE_SECRET_KEY"), k.site.sent[0]); XCTAssertTrue(k.site.sent[0].contains("without being shown"), k.site.sent[0])
    }
    func testOneSentenceWithTheKeyNeedsNoSecond() async throws {
        let k = Kit(), o = await k.ask("do what Claude just said, with my Stripe key"); XCTAssertEqual(o?.kind, .done, o?.detail ?? ""); XCTAssertEqual(k.site.saved.count, 1); XCTAssertFalse(k.told.contains(Self.value))
    }
    func testTypedByTheUserIsSavedWithoutAModel() async throws {
        let k = Kit(); _ = await k.ask("do what Claude just said")
        let early = await k.ask("go on"); XCTAssertEqual(early?.kind, .needsHelp, "still empty"); XCTAssertEqual(k.site.pressed, [])
        k.site.value = Self.value; let turns = k.fast.prompts.count, o = await k.ask("go on"); XCTAssertEqual(o?.kind, .done, o?.detail ?? ""); XCTAssertEqual(k.site.saved.count, 1); XCTAssertEqual(k.keeper.fills, []); XCTAssertEqual(k.fast.prompts.count, turns); XCTAssertFalse(k.told.contains(Self.value))
    }
    func testARefusalOfTheKeeperStaysARefusal() async throws {
        let k = Kit(); _ = await k.ask("do what Claude just said"); k.keeper.says = .refused("Sensitive mode is off.")
        let o = await k.ask("use my Stripe key"); XCTAssertEqual(o?.kind, .needsHelp); XCTAssertEqual(o?.detail, "Sensitive mode is off."); XCTAssertEqual(k.site.saved, []); k.keeper.says = nil
        let again = await k.ask("use my Stripe key"); XCTAssertEqual(again?.kind, .done, "it still waited")
    }
    func testAnUnknownKeyAndAFormThatDoesNotClose() async throws {
        let k = Kit(); _ = await k.ask("do what Claude just said"); let no = await k.ask("use my Mailgun key"); XCTAssertEqual(no?.kind, .needsHelp); XCTAssertEqual(k.site.value, "")
        k.site.refuses = true; let o = await k.ask("use my Stripe key"); XCTAssertEqual(o?.kind, .needsHelp); XCTAssertTrue(o?.detail.contains("still open") == true, o?.detail ?? ""); XCTAssertEqual(k.site.sent, [], "nothing is reported as done"); XCTAssertFalse(k.told.contains(Self.value))
    }
    func testAStopKeepsTheFormUnsaved() async throws {
        let k = Kit(); _ = await k.ask("do what Claude just said"); k.gate.onReview = { [stop = k.stop] _ in stop.stop() }
        let o = await k.ask("use my Stripe key"); XCTAssertEqual(o?.kind, .stopped); XCTAssertEqual(k.site.saved, [])
    }
    func testTheWindowForKeysOpensWithoutTheValue() async throws {
        let k = Kit(); final class Got: @unchecked Sendable { var n: [String] = [] }; let got = Got(); k.handoff.onSaveKey = { got.n.append($0) }
        XCTAssertFalse(k.handoff.took("Save the key in Skyglide"), "nothing waits"); let o = await k.ask("do what Claude just said"); XCTAssertEqual(o?.options, ["Save the key in Skyglide"])
        XCTAssertTrue(k.handoff.took("Save the key in Skyglide")); XCTAssertEqual(got.n, ["Stripe secret key"]); XCTAssertFalse(k.handoff.took("Something else"))
    }
    func testWhichStepsAreKeys() {
        func s(_ t: String, _ p: String = "Vercel", _ v: [(String, String)] = [], q: String = "", c: String = "") -> HandStep { HandStep(t, place: p, values: v.map { .init($0.0, $0.1) }, command: c, quote: q) }
        let no: (String) -> Bool = { $0.hasPrefix("sk_") }
        for x in [s("Add the environment variable RESEND_API_KEY"), s("Set it", "Vercel, Environment Variables", [("Key", "DATABASE_URL"), ("Value", "the connection string of your database")]), s("Add WEBHOOK_SECRET", "Vercel", [("Name", "WEBHOOK_SECRET"), ("Value", HandWords.mark)]), s("Add the repository secret NPM_TOKEN", "GitHub"), s("Set DATABASE_PASSWORD", "Netlify")] { XCTAssertEqual(HandWords.nature(x, secret: no), .key, x.title) }
        for x in [s("Add LOG_LEVEL", "Vercel", [("Name", "LOG_LEVEL"), ("Value", "warn")]), s("Delete the variable OLD_API_KEY"), s("Put STRIPE_KEY into .env.local", "your editor"), s("Generate a new API key and set STRIPE_KEY"), s("Type your password", "Vercel"), s("Set A_KEY and B_KEY"), s("Run it", "Terminal", c: "vercel env add STRIPE_KEY"), s("Enter the 2FA code for MY_APP", "GitHub"), s("Do it quietly for STRIPE_KEY")] { XCTAssertNotEqual(HandWords.nature(x, secret: no), .key, x.title) }
        XCTAssertEqual(HandKey.open(s("x", "Vercel", [("Name", "A_KEY"), ("Value", HandWords.mark), ("Environment", "Preview")])).map(\.value), ["A_KEY", "Preview"])
        XCTAssertTrue(HandKey.asks(s("Add NEXT_PUBLIC_KEY"), .en).contains("every visitor"))
    }
    /// A chat that sends steps by itself gets no such help: there the key stays with the user.
    func testAChatsKeyStepStaysTheUsers() async throws {
        let k = Kit(), w = HandWork([HandStep("Add the environment variable STRIPE_SECRET_KEY", place: "Vercel")], agent: k.agent, eyes: k.site, origin: .chat(client: "x"), language: .en, secret: { _ in false })
        let stop = await w.go(alive: { true }, changed: {}); guard case .needs = stop else { return XCTFail() }; XCTAssertEqual(w.steps[0].state, .yours); XCTAssertEqual(k.fast.prompts, [])
    }
    func testWhereTheSessionIsLookedFor() {
        XCTAssertEqual(ClaudeWords.place("do what Claude said in the terminal"), .terminal); XCTAssertEqual(ClaudeWords.place("do what Claude says in Chrome"), .web); XCTAssertEqual(ClaudeWords.place("do what Claude Code asks"), .code); XCTAssertNil(ClaudeWords.place("do what Claude said"))
        let chrome = AppRef(name: "Chrome", bundleID: "com.google.Chrome", pid: 1); func tab(_ l: String, web: Bool = false) -> ScreenElement { ScreenElement(id: Int.random(in: 1...9999), role: "radio", label: l, isWeb: web) }
        XCTAssertNotNil(Handoff.tab(Snapshot(app: chrome, window: "x", elements: [tab("Mail"), tab("Stripe keys - Claude")], text: ""))); XCTAssertNil(Handoff.tab(Snapshot(app: chrome, window: "x", elements: [tab("A - Claude"), tab("B - Claude")], text: ""))); XCTAssertNil(Handoff.tab(Snapshot(app: chrome, window: "x", elements: [tab("A - Claude", web: true)], text: "")))
        XCTAssertTrue(ClaudeWords.wantsToHear("Add it. Then tell me.")); XCTAssertTrue(ClaudeWords.wantsToHear("Dis-moi quand c'est fait.")); XCTAssertFalse(ClaudeWords.wantsToHear("Add it in Vercel."))
    }
    func testASessionOfItsOwnIsAnsweredThere() async throws {
        let k = Kit(HandoffTests.json([HandoffTests.record("A", "@", "76.76.21.21")])); k.site.front = "Chrome"; final class Got: @unchecked Sendable { var n: [String] = [] }; let got = Got()
        k.handoff.background = { BackgroundClaude(name: "login", text: "Please add this record: A, name @, value 76.76.21.21\nTell me when it is done.") { got.n.append($0); return true } }
        k.site.saved = ["A @ 76.76.21.21"]; let o = await k.ask("do what Claude just said"); XCTAssertEqual(o?.kind, .done, o?.detail ?? ""); XCTAssertEqual(got.n.count, 1); XCTAssertEqual(k.site.sent, [])
    }
    /// The words for that come later too, once, and only for the session the steps came from.
    func testTellClaudeAfterwards() async throws {
        let k = Kit(HandoffTests.json([HandoffTests.record("A", "@", "76.76.21.21")])); k.site.talk = "Claude\nAdd A, name @, value 76.76.21.21"; k.site.saved = ["A @ 76.76.21.21"];
        let o = await k.ask("do what Claude just said"); XCTAssertEqual(o?.kind, .done, o?.detail ?? ""); XCTAssertEqual(k.site.sent, [], "nobody asked to hear about it")
        let t = await k.ask("tell Claude it is done"); XCTAssertEqual(t?.kind, .done, t?.detail ?? ""); XCTAssertEqual(k.site.sent.count, 1); let twice = await k.ask("tell Claude it is done"); XCTAssertNil(twice)
    }
}
