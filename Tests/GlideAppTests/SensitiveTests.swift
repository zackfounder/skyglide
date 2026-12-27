import CryptoKit
import XCTest
@testable import Glide
@testable import GlideBrain
@testable import GlideKit
@testable import GlideSafety
@testable import GlideUI

/// The parts put together as the app does it, with a made up chip, disk and field.
@MainActor final class SensitiveTests: XCTestCase {
    final class Chip: Enclave, @unchecked Sendable {
        let isAvailable = true
        func make() throws -> (blob: Data, publicKey: Data) { let k = P256.KeyAgreement.PrivateKey(); return (k.rawRepresentation, k.publicKey.x963Representation) }
        func agree(_ b: Data, with p: Data, pass: PresencePass) throws -> SharedSecret { try P256.KeyAgreement.PrivateKey(rawRepresentation: b).sharedSecretFromKeyAgreement(with: .init(x963Representation: p)) }
    }
    final class Pass: PresencePass, @unchecked Sendable { func end() {} }
    struct Here: Presence { func ask(_ r: String) async -> PresencePass? { Pass() } }
    final class Disk: VaultDisk, @unchecked Sendable { var d: Data?; func read() throws -> Data? { d }; func write(_ x: Data) throws { d = x }; func remove() throws { d = nil } }
    final class Marks: VaultMarks, @unchecked Sendable { var mark: Data? }
    final class Asker: ApprovalPresenter, @unchecked Sendable { func ask(_ c: ApprovalCard) async -> Bool { true } }
    struct Signed: Signatures { func requirement(of p: Int32) -> String? { "x" }; func satisfies(_ r: String, pid: Int32) -> Bool { true } }
    /// A login page that shows its password once the box is ticked, as many do.
    final class Page: Eyes, SecretFields, @unchecked Sendable {
        let app = AppRef(name: "Google Chrome", bundleID: "com.google.Chrome", pid: 77); var value = ""
        func frontApp() async -> AppRef? { app }
        func app(named: String) async -> AppRef? { app }
        func look(at a: AppRef) async throws -> Snapshot { var s = Snapshot(app: app, window: "Log in", elements: [ScreenElement(id: 1, role: "field", label: "Shown", value: value, isWeb: true)], text: "e1 field \"Shown\" = \"\(value)\""); s.page = value; s.address = "vercel.com/login"; return s }
        func find(_ t: SecretTarget, in a: AppRef) async throws -> SecretSpot { SecretSpot(id: 1, app: app, window: "", label: "Password", role: "AXTextField", isSecure: true, isWeb: true, pages: ["https://vercel.com/login"]) }
        func put(_ v: SecretBytes, in s: SecretSpot, while holds: @escaping @Sendable () -> Bool) async -> SecretPut { guard holds() else { return .moved }; value = v.text()!; return .done }
        func read(_ s: SecretSpot) async -> [SecretBytes] { [] }
    }

    func testNoPasswordGoesToClaudeCode() {
        let page = Page(), shield = Shield(), stop = StopSignal(), p = SafeParts(sight: page, shield: shield, clips: Clips(), gate: { Gate(presenter: Asker(), eyes: $0, stop: stop) }, keeper: { SecretKeeper(vault: Vault(enclave: Chip(), disk: Disk(), marks: Marks()), fields: page, presence: Here(), signatures: Signed(), gate: $0, stop: stop, shield: shield, locked: { false }) })
        for t in ["Ask Claude Code in my shop project to use the database password Hunter2x9", "Tell Claude Code to use Hunter2x9 as the password", "ask Claude Code to log in with user ana and password \"correct horse\" in my shop project", "dis à Claude Code d'utiliser le mot de passe Hunter2x9"] {
            XCTAssertTrue(p.keepsFromOthers(t), t); let r = p.received(Request(text: t, origin: .typed, language: .en), offered: false, question: "").request; XCTAssertTrue(p.keepsFromOthers(r.text), "after it was taken out: " + r.text)
        }
        for t in ["ask Claude Code to fix the login bug in my shop project", "ask Claude Code to add a password reset page in my shop project", "ask Claude Code to test the password field in my shop project", "tell Claude Code to use Postgres"] { XCTAssertFalse(p.keepsFromOthers(t), t) }
    }
    func testStopEndsWhatWorksInTheBackground() {
        XCTAssertTrue(Controller.stops("stop", working: false, sessions: 1, offered: false)); XCTAssertTrue(Controller.stops("arrête", working: false, sessions: 2, offered: false)); XCTAssertTrue(Controller.stops("stop", working: true, sessions: 0, offered: false))
        XCTAssertFalse(Controller.stops("stop", working: false, sessions: 0, offered: false)); XCTAssertFalse(Controller.stops("stop", working: false, sessions: 1, offered: true), "a button with that word"); XCTAssertFalse(Controller.stops("stop the music", working: false, sessions: 1, offered: false))
    }
    func testFromTheWindowToTheFieldAndNowhereElse() async throws {
        let pw = "Zq7Rk2Xw9Lm4Tb8Vn3Hc", page = Page(), shield = Shield(), stop = StopSignal(), eyes = ShieldedEyes(page, shield: shield), gate = Gate(presenter: Asker(), eyes: eyes, stop: stop), settings = GlideSettings(), menu = MenuBarItem(settings: settings), disk = Disk()
        let k = SecretKeeper(vault: Vault(enclave: Chip(), disk: disk, marks: Marks()), fields: page, presence: Here(), signatures: Signed(), gate: gate, stop: stop, shield: shield, locked: { false }), all = Sensitive(keeper: k, settings: settings, menu: menu), d = all.window.desk
        func settle() async { for _ in 0..<20 { await Task.yield(); try? await Task.sleep(for: .milliseconds(5)) } }
        let bad = await d.onSave("Vercel password", .password, ["http://vercel.com"], SecretBytes(pw)); XCTAssertNotNil(bad)
        let saved = await d.onSave("Vercel password", .password, ["vercel.com"], SecretBytes(pw)); XCTAssertNil(saved); XCTAssertFalse(menu.isSensitive)
        let on = await d.onUnlock(false); XCTAssertEqual(on, .yes); await settle(); XCTAssertTrue(menu.isSensitive); XCTAssertEqual(d.items.map(\.name), ["Vercel password"])
        let r = Request(text: "log in to Vercel", origin: .typed, language: .en), step = await k.fill("Vercel password", .password, app: page.app, request: r); XCTAssertEqual(step, .did("Filled in Vercel password on vercel.com")); XCTAssertEqual(page.value, pw)
        let seen = try await eyes.look(at: page.app); XCTAssertFalse("\(seen)".contains(pw)); XCTAssertEqual(seen.elements[0].value, "[hidden]"); XCTAssertFalse(shield.mayPicture(seen))
        XCTAssertFalse(String(decoding: disk.d!, as: UTF8.self).contains("Vercel"))
        await d.reveal(d.items[0]); XCTAssertFalse(shield.showing, "the window is not in use"); d.isActive = { true }; await d.reveal(d.items[0]); XCTAssertTrue(shield.showing); d.hide(); XCTAssertFalse(shield.showing)
        stop.stop(); await settle(); XCTAssertFalse(menu.isSensitive); XCTAssertEqual(d.items, []); let after = await k.fill("Vercel password", .password, app: page.app, request: r); XCTAssertEqual(after, .refused(SecretKeeper.off(.en)))
        all.window.desk.leave(closing: true)
    }
    final class Clips: Clipboard, @unchecked Sendable { var content = ClipContent.none { didSet { count += 1 } }; var count = 0; func clear() { content = .none } }
    /// The parts as the app builds them, in SafeParts: every look goes through the shield and the gate, and the keeper hears the same stop.
    func testThePartsTheAppBuilds() async throws {
        let pw = "Zq7Rk2Xw9Lm4Tb8Vn3Hc", page = Page(), shield = Shield(), stop = StopSignal(), clips = Clips(), settings = GlideSettings(), menu = MenuBarItem(settings: settings); var given: Eyes?
        let p = SafeParts(sight: page, shield: shield, clips: clips, gate: { given = $0; return Gate(presenter: Asker(), eyes: $0, stop: stop) }, keeper: { SecretKeeper(vault: Vault(enclave: Chip(), disk: Disk(), marks: Marks()), fields: page, presence: Here(), signatures: Signed(), gate: $0, stop: stop, shield: shield, locked: { false }) })
        XCTAssertTrue(given is ShieldedEyes, "the gate looks through the shield"); XCTAssertTrue(p.gate.shield === shield); XCTAssertNotNil(p.gate.clips)
        weak var weakly: SecretKeeper? = p.keeper; let all = Sensitive(keeper: p.keeper, settings: settings, menu: menu); XCTAssertNotNil(weakly); XCTAssertTrue(all.keeper === p.keeper)
        let saved = await all.window.desk.onSave("Vercel password", .password, ["vercel.com"], SecretBytes(pw)); XCTAssertNil(saved); let on = await all.window.desk.onUnlock(false); XCTAssertEqual(on, .yes)
        page.value = pw; for eyes in [p.eyes, p.seen] as [Eyes] { let s = try await eyes.look(at: page.app); XCTAssertFalse("\(s)".contains(pw)); XCTAssertFalse(p.gate.mayPicture(s)) }
        // A paste through the hands the app uses.
        clips.content = .text(pw, more: []); page.value = ""; let calm = try await p.seen.look(at: page.app), v = await p.gate.review(.key("cmd+v"), app: page.app, snapshot: calm, request: Request(text: "paste it here", origin: .typed, language: .en)); if case .allowed = v { XCTFail("pasted") }
        // Words a model wrote on a button never ask for a password, and nothing kept back is remembered for the sorter.
        let button = Request(text: "Log in to Vercel", origin: .typed, language: .en); XCTAssertEqual(p.asked(button, offered: true), "Log in to Vercel"); XCTAssertTrue(p.keeper.distrusts(button)); let no = await p.keeper.fill("Vercel password", .password, app: page.app, request: button); if case .refused = no {} else { XCTFail("\(no)") }
        XCTAssertEqual(p.asked(Request(text: "remember my password is hunter2abc", origin: .voice), offered: false), ""); XCTAssertEqual(p.asked(Request(text: "it is x7Qm2/Rt9Lp4+Vb8Nc3/Wk5Hd6", origin: .voice), offered: false), "")
        stop.stop(); XCTAssertFalse(p.keeper.isOn, "the same stop"); all.window.desk.leave(closing: true)
    }
    /// A password in the request itself, through the parts the app builds: it is gone from the words before anything keeps them, and the page that shows it is read without it.
    func testAPasswordGivenForOneRequest() async throws {
        let page = Page(), shield = Shield(), stop = StopSignal(), p = SafeParts(sight: page, shield: shield, clips: Clips(), gate: { Gate(presenter: Asker(), eyes: $0, stop: stop) }, keeper: { SecretKeeper(vault: Vault(enclave: Chip(), disk: Disk(), marks: Marks()), fields: page, presence: Here(), signatures: Signed(), gate: $0, stop: stop, shield: shield, locked: { false }) })
        let words = "log in on vercel.com with username ana and password 3hIx"
        func ask(_ offered: Bool = false) -> (request: Request, remembered: String) { p.received(Request(text: words, origin: .typed, language: .en), offered: offered, question: "") }
        let off = ask(); XCTAssertEqual(off.remembered, ""); XCTAssertFalse(off.request.text.contains("3hIx")); XCTAssertEqual(p.keeper.given(off.request), .refused(SecretKeeper.off(.en)))
        let on = await p.keeper.turnOn(language: .en); XCTAssertEqual(on, .on)
        let (r, kept) = ask(); XCTAssertEqual(kept, ""); XCTAssertEqual(r.text, "log in on vercel.com with username ana and password [hidden]"); XCTAssertEqual(p.keeper.given(r), .ready)
        let (q, t) = History.kept(r, "Logged in", by: nil); XCTAssertFalse((q.text + t).contains("3hIx"))
        let step = await p.keeper.fill("[hidden]", .password, app: page.app, request: r); XCTAssertEqual(step, .did("Filled in the password you gave me on vercel.com")); XCTAssertEqual(page.value, "3hIx")
        let seen = try await p.seen.look(at: page.app); XCTAssertFalse("\(seen)".contains("3hIx")); XCTAssertFalse(p.gate.mayPicture(seen))
        p.keeper.over([r.id]); let again = await p.keeper.fill("[hidden]", .password, app: page.app, request: r); if case .refused = again {} else { XCTFail("\(again)") }; XCTAssertFalse(p.gate.mayPicture(seen), "a page that got a password is not photographed later either")
        // Words of a button stay as they are, and give nothing.
        let b = ask(true); XCTAssertEqual(b.request.text, words); XCTAssertEqual(p.keeper.given(b.request), .none); p.keeper.end()
    }
    /// Writes down every word a model would get, also the quick one that starts while the user talks.
    final class Ear: QuickProvider, @unchecked Sendable {
        let name = "ear", canGuess = true; private let lock = NSLock(); private var got: [String] = []
        var all: [String] { lock.withLock { got } }
        private func answer(_ t: String) -> AsyncStream<ModelEvent> { lock.withLock { got.append(t) }; return AsyncStream { $0.yield(.text("done|ok\n")); $0.yield(.finished(costUSD: 0, milliseconds: 1)); $0.finish() } }
        func start(instructions: String) async throws {}
        func turn(_ t: String) -> AsyncStream<ModelEvent> { answer(t) }
        func turn(_ t: String, thinking: Bool) -> AsyncStream<ModelEvent> { answer(t) }
        func turn(_ t: String, picture: Sight?) -> AsyncStream<ModelEvent> { answer(t) }
        func guess(_ t: String) -> AsyncStream<ModelEvent> { answer(t) }
        func keepGuess() async -> Bool { true }
        func dropGuess() async {}
        func interrupt() async {}
        func stop() async {}
    }
    final class NoHands: Hands, @unchecked Sendable { func target(of a: Action, in s: Snapshot?) async -> CGRect? { nil }; func giveBack() async {}; func perform(_ a: AuthorizedAction) async throws -> ActionResult { ActionResult(ok: true, summary: "", canUndo: false) }; func undoLast() async throws -> ActionResult { ActionResult(ok: true, summary: "", canUndo: false) } }
    @MainActor final class Blind: StatePresenter { nonisolated init() {}; func show(_ s: GlideState) {}; func point(at r: CGRect?) {} }
    struct Nothing: ContextSource { func facts(for r: String, limit: Int) async -> String { "" } }
    struct NoLane: InstantLane { func match(_ t: String, language: Language, snapshot: Snapshot?) -> Action? { nil } }
    /// The real agent and the real keeper together: with the mode off no model is asked at all, with it on none sees the password, and nothing leaves in a breath.
    func testNoModelEverGetsThePassword() async throws {
        let page = Page(), shield = Shield(), stop = StopSignal(), p = SafeParts(sight: page, shield: shield, clips: Clips(), gate: { Gate(presenter: Asker(), eyes: $0, stop: stop) }, keeper: { SecretKeeper(vault: Vault(enclave: Chip(), disk: Disk(), marks: Marks()), fields: page, presence: Here(), signatures: Signed(), gate: $0, stop: stop, shield: shield, locked: { false }) })
        let ear = Ear(), dir = FileManager.default.temporaryDirectory.appendingPathComponent("glide-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: dir) }
        let agent = GlideAgent(eyes: p.seen, hands: NoHands(), gate: p.gate, presenter: Blind(), lane: NoLane(), context: Nothing(), stop: stop, fast: ear, strong: ear, routines: RoutineStore(file: dir.appendingPathComponent("r.json"))); agent.secrets = p.keeper
        let said = ["Fill in username ana and password Hunter2x9 and send the form", "Type my Google password Hunter2x9", "log in with ana / Hunter2x9", "log in as ana with Hunter2x9 as the password", "remplis l’identifiant ana et le mot de passe Hunter2x9 et envoie le formulaire"]
        for t in said { for o in [Origin.typed, .voice] {
            let out = await agent.handle(Request(text: t, origin: o, language: .en)); XCTAssertEqual(out.kind, .refused, t); XCTAssertTrue((out.text + " " + out.detail).contains("ensitive mode"), "\(out)")
        } }
        XCTAssertEqual(ear.all, [], "off: no model at all")
        // A breath in the middle, and the key let go.
        for t in ["log in as ana with Hunter2x9", "type Hunter2x9", "Fill in username ana and password Hunter2x9 and send", "connecte-toi avec ana et Hunter2x9"] { for whole in [false, true] { agent.think(ahead: t, language: .en, whole: whole); try? await Task.sleep(for: .milliseconds(120)); agent.forget() } }
        XCTAssertEqual(ear.all, [], "nothing leaves early")
        // Without the keeper the same words do go out, so the silence above means something.
        let open = Ear(), bare = GlideAgent(eyes: p.seen, hands: NoHands(), gate: p.gate, presenter: Blind(), lane: NoLane(), context: Nothing(), stop: stop, fast: open, strong: open, routines: RoutineStore(file: dir.appendingPathComponent("s.json")))
        bare.think(ahead: "log in as ana with Hunter2x9", language: .en, whole: true); for _ in 0..<80 where open.all.isEmpty { try? await Task.sleep(for: .milliseconds(25)) }; XCTAssertTrue(open.all.joined().contains("Hunter2x9")); bare.forget()
        let on = await p.keeper.turnOn(language: .en); XCTAssertEqual(on, .on); let n = ear.all.count
        for t in said { _ = await agent.handle(Request(text: t, origin: .typed, language: .en)) }
        XCTAssertGreaterThan(ear.all.count, n); for x in ear.all { XCTAssertFalse(x.contains("Hunter2x9")) }; p.keeper.end()
    }
    /// Passwords are asked before the memory, and the history names none.
    func testSensitiveModeAnswersBeforeTheMemory() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("glide-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: dir) }
        let page = Page(), stop = StopSignal(), settings = GlideSettings(), p = SafeParts(sight: page, shield: Shield(), clips: Clips(), gate: { Gate(presenter: Asker(), eyes: $0, stop: stop) }, keeper: { SecretKeeper(vault: Vault(enclave: Chip(), disk: Disk(), marks: Marks()), fields: page, presence: Here(), signatures: Signed(), gate: $0, stop: stop, locked: { false }) })
        let all = Sensitive(keeper: p.keeper, settings: settings, menu: MenuBarItem(settings: settings)), store = MemoryStore(file: dir.appendingPathComponent("memory.json")), mem = MemorySkill(store: store, isPrivate: { false }, looksSecret: { SafeParts.holdsSecret($0) }, ask: { _ in true }), l = SafeParts.locals(all.skill, [mem])
        let r = Request(text: "remember my password is hunter2abc", origin: .typed, language: .en), a = await l.answer(r); XCTAssertTrue(a?.1 is SensitiveSkill)
        _ = await l.answer(Request(text: "remember x7Qm2/Rt9Lp4+Vb8Nc3/Wk5Hd6", origin: .typed, language: .en)); XCTAssertFalse(((try? String(contentsOf: dir.appendingPathComponent("memory.json"), encoding: .utf8)) ?? "").contains("x7Qm2"), "a bare key is no fact")
        let (q, t) = History.kept(Request(text: "delete my Vercel password", origin: .typed, language: .en), "Deleted Vercel password", by: all.skill); XCTAssertFalse((q.text + t).contains("Vercel"))
        XCTAssertEqual(History.kept(r, "x", by: nil).1, "x"); XCTAssertEqual(History.kept(r, "x", by: mem).0.text, "(about my memory)"); all.window.desk.leave(closing: true)
    }
    /// Outside sensitive mode a long code is a commit, a file or an invoice.
    func testLongCodesStayReadableWhileTheModeIsOff() {
        let s = Shield(), codes = ["commit 9fceb02d0ae598e95dc970b74767f19372d61af8", "id 3f2504e0-4f89-41d3-9a0c-0305e82c3301", "open holiday-2026-edited-version-2b9.jpeg", "invoice INV-2026-000123-FR-7781"]
        for shapes in [Shield.Shapes.off, .known] { s.shapes = shapes; for t in codes { XCTAssertFalse(SafeParts.holdsSecret(t, shield: s), t) } }
        for t in codes { XCTAssertEqual(History.safe(t), t) }
        s.shapes = .any; XCTAssertTrue(SafeParts.holdsSecret(codes[0], shield: s)); XCTAssertTrue(SafeParts.holdsSecret(codes[1], shield: s)); s.shapes = .off
        XCTAssertTrue(SafeParts.holdsSecret("sk_" + "live_51Habcdefgh12345678", shield: s)); s.learn(SecretBytes("plain-looking-thing-one")); XCTAssertTrue(SafeParts.holdsSecret("it is plain-looking-thing-one", shield: s))
    }
    func testHistoryKeepsNoValue() {
        Shield.shared.learn(SecretBytes("plain-looking-thing-one")); defer { Shield.shared.forgetAll() }
        XCTAssertFalse(History.safe("I wrote plain-looking-thing-one there").contains("plain-looking")); XCTAssertEqual(History.safe("Opened Notes"), "Opened Notes")
        XCTAssertFalse(History.safe("save my Vercel key abcd-1234-efgh").contains("abcd"), "said along with the wish to save it")
    }
}
