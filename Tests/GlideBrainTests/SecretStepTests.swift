import XCTest
import GlideKit
@testable import GlideBrain

/// The agent works with names. No value ever reaches a model, whatever it writes.
final class SecretStepTests: XCTestCase {
    final class Keeper: SecretKeeping, @unchecked Sendable {
        let value = "Zq7Rk2Xw9Lm4Tb8Vn3Hc"; var fills: [String] = [], takes: [String] = [], answer = SecretStep.did("Filled in Vercel password on vercel.com")
        var hinted: [Request] = [], left: Set<UUID> = []
        func over(_ r: Set<UUID>) { left.formUnion(r) }
        func hint(for r: Request) -> String { hinted.append(r); return r.origin.isChat ? "" : "\nSaved in Skyglide, by name only: \"Vercel password\"\n" }
        func fill(_ n: String, _ t: SecretTarget, app: AppRef?, request: Request) async -> SecretStep { fills.append("\(n) \(t) \(app?.name ?? "-")"); return answer }
        var buttons: Set<UUID> = [], calls: (@Sendable () async -> Void)?
        func distrusts(_ r: Request) -> Bool { buttons.contains(r.id) }
        func keepsBack(_ t: String) -> Bool { t.contains("remember my password") }
        func take(_ n: String, _ e: Int, app: AppRef?, request: Request) async -> SecretStep { takes.append("\(n) \(e)"); await calls?(); return .did("Saved \(n) in Skyglide") }
    }
    let keeper = Keeper()
    func rig(_ f: [FakeModel.Reply], strong: [FakeModel.Reply] = []) -> Rig { let r = Rig(fast: f, strong: strong); r.agent.secrets = keeper; return r }

    func testGrammar() {
        XCTAssertEqual(Step.parse("secret|Vercel password|password"), .secret("Vercel password", .password)); XCTAssertEqual(Step.parse("secret|Stripe test key|e14"), .secret("Stripe test key", .element(14)))
        XCTAssertEqual(Step.parse("savesecret|Vercel API key|e7"), .saveSecret("Vercel API key", 7))
        for bad in ["secret|Vercel password", "secret||e3", "secret|a|b", "secret|a|e3|the value", "savesecret|a|", "savesecret|a|e1|value"] { XCTAssertEqual(Step.parse(bad), .invalid(bad), bad) }
    }
    func testFillsByNameAndGoesOn() async {
        let r = rig([.say("secret|Vercel password|password\npress|e2"), .say("press|e2\ndone|Logged in to Vercel"), .say("done|Logged in to Vercel")]), o = await r.ask("log in to Vercel")
        XCTAssertEqual(o.kind, .done); XCTAssertEqual(keeper.fills, ["Vercel password password Letter"]); XCTAssertTrue(o.steps.contains("Filled in Vercel password on vercel.com"))
        XCTAssertEqual(r.world.performed, [.press(element: 2)], "nothing after the fill runs before the next look")
        XCTAssertTrue(r.fast.prompts[0].contains("by name only")); for p in r.fast.prompts + r.strong.prompts { XCTAssertFalse(p.contains(keeper.value)) }
        let s = await r.ask("save this as a routine called login"); XCTAssertNotEqual(s.kind, .done, "a routine would miss the fill")
    }
    func testARefusalEndsTheTask() async {
        keeper.answer = .refused("You didn’t ask me to use it here."); let r = rig([.say("secret|Vercel password|password\npress|e3")]), o = await r.ask("press send")
        XCTAssertEqual(o.kind, .refused); XCTAssertEqual(r.world.performed, [])
    }
    func testTakesAKeyIn() async { let r = rig([.say("savesecret|Vercel API key|e1"), .say("done|Saved it"), .say("done|Saved it")]); let o = await r.ask("save this key in Skyglide"); XCTAssertEqual(o.kind, .done); XCTAssertEqual(keeper.takes, ["Vercel API key 1"]) }
    func testAButtonThatChangesARunningTaskEndsTheUseOfPasswords() async {
        for button in [true, false] {
            let k = Keeper(), r = Rig(fast: [.say("savesecret|Vercel API key|e1"), .say("secret|Vercel password|password"), .say("done|ok"), .say("done|ok")]), add = Request(text: "and also log in to Vercel", origin: .typed); r.agent.secrets = k
            if button { k.buttons = [add.id] }
            k.calls = { [agent = r.agent] in let o = await agent.steer(add); XCTAssertEqual(o?.kind, .done) }
            _ = await r.ask("save this key in Skyglide"); XCTAssertEqual(k.takes.count, 1); XCTAssertEqual(k.fills.isEmpty, button, "button: \(button)")
        }
    }
    func testAPasswordSaidByMistakeIsNotThoughtAheadNorSteers() async {
        let r = rig([.say("done|x")]); r.agent.think(ahead: "remember my password is hunter2abc", language: .en); try? await Task.sleep(for: .milliseconds(200)); XCTAssertEqual(r.fast.prompts, [])
        let s = await r.agent.steer(Request(text: "actually remember my password is hunter2abc", origin: .typed)); XCTAssertNil(s); XCTAssertFalse(r.agent.steers("actually remember my password is hunter2abc"))
    }
    func testTheKeeperHearsWhenATaskIsOver() async {
        let r = rig([.say("savesecret|Vercel API key|e1"), .say("done|Saved it"), .say("done|Saved it")]); var during: Set<UUID> = [UUID()]; keeper.calls = { [keeper] in during = keeper.left }
        _ = await r.ask("save this key in Skyglide"); XCTAssertEqual(during, [], "not before its end"); XCTAssertFalse(keeper.hinted.isEmpty); XCTAssertEqual(Set(keeper.hinted.map(\.id)), keeper.left)
        let f = rig([.fail("no")], strong: [.fail("no")]); _ = await f.ask("save this key in Skyglide"); XCTAssertEqual(Set(keeper.hinted.map(\.id)), keeper.left, "also when it failed")
    }
    /// What a routine said stays its own, however many short answers follow.
    func testWordsOfARoutineKeepTheirOrigin() async {
        let r = rig([.say("ask|Which one?"), .say("ask|Sure?"), .say("done|ok")], strong: [.say("done|ok"), .say("done|ok")])
        _ = await r.agent.run(Request(text: "log in to Vercel", origin: .routine("morning"), language: .en)) as Void
        _ = await r.ask("go on"); _ = await r.ask("continue")
        let said = keeper.hinted.filter { ["go on", "continue"].contains($0.text) }; XCTAssertEqual(Set(said.map(\.text)), ["go on", "continue"])
        for q in said { XCTAssertTrue(q.before.contains("log in to Vercel"), "it still says what the task is about: \(q.before)"); XCTAssertEqual(q.borrowed, ["log in to Vercel"], q.text) }
        // The user's own words before are the user's.
        _ = await r.ask("log in to Stripe"); XCTAssertFalse(keeper.hinted.last!.borrowed.contains("log in to Stripe"))
    }
    func testAStepFromAClaudeSessionNever() async {
        let r = rig([.say("secret|Vercel password|password")]); let o = await Handed.$now.withValue(Handed()) { await r.ask("log in to Vercel") }
        XCTAssertEqual(o.kind, .refused); XCTAssertEqual(keeper.fills, []); XCTAssertFalse(r.fast.prompts.joined().contains("by name only"))
    }
    /// The keeper takes the password out before the agent does anything with the words, and hears the end of the request however it goes.
    final class Taker: SecretKeeping, @unchecked Sendable {
        let value = "3hIx"; var asked: [String] = [], began: [String] = [], left: Set<UUID> = [], ready: Set<UUID> = [], no: String?, fills = 0, onFill: (@Sendable () async -> Void)?
        func hint(for r: Request) -> String { ready.contains(r.id) ? "\nsecret|[hidden]|password\n" : "" }
        func receive(_ r: Request, question: String) -> Request { asked.append(question); guard r.text.contains(value) else { return r }; ready.insert(r.id); return Request(id: r.id, text: r.text.replacingOccurrences(of: value, with: "[hidden]"), origin: r.origin, language: r.language, at: r.at) }
        func given(_ r: Request) -> GivenSecret { ready.contains(r.id) ? no.map { .refused($0) } ?? .ready : .none }
        func began(_ r: Request, in f: AppRef?) async { began.append(f?.name ?? "-") }
        func over(_ r: Set<UUID>) { left.formUnion(r) }
        func keepsBack(_ t: String) -> Bool { t.contains("password") }
        func fill(_ n: String, _ t: SecretTarget, app: AppRef?, request: Request) async -> SecretStep { fills += 1; await onFill?(); return n == "[hidden]" && !left.contains(request.id) ? .did("Filled in the password you gave me") : .refused("gone") }
        func take(_ n: String, _ e: Int, app: AppRef?, request: Request) async -> SecretStep { .refused("no") }
    }
    func testAGivenPasswordNeverReachesAModel() async {
        let t = Taker(), r = Rig(fast: [.say("secret|[hidden]|password\npress|e2"), .say("press|e2\ndone|Logged in"), .say("done|Logged in")], strong: [.say("done|Logged in")]); r.agent.secrets = t
        let o = await r.ask("log in with username ana and password 3hIx"); XCTAssertEqual(o.kind, .done); XCTAssertEqual(t.fills, 1); XCTAssertEqual(t.began, ["Letter"]); XCTAssertEqual(t.left, t.ready)
        let all = (r.fast.prompts + r.strong.prompts).joined(); XCTAssertFalse(all.contains("3hIx")); XCTAssertTrue(all.contains("password [hidden]")); XCTAssertFalse("\(o)".contains("3hIx"))
        // What comes after knows the words, not the value.
        _ = await r.ask("do the same again"); XCTAssertFalse((r.fast.prompts + r.strong.prompts).joined().contains("3hIx")); _ = await r.ask("save this as a routine called login")
        let files = (try? FileManager.default.subpathsOfDirectory(atPath: r.dir.path)) ?? []; for f in files { XCTAssertFalse(((try? String(contentsOf: r.dir.appendingPathComponent(f), encoding: .utf8)) ?? "").contains("3hIx"), f) }
    }
    func testARefusedPasswordAsksNoModel() async {
        let t = Taker(), r = Rig(fast: [.say("done|x")]); t.no = "Sensitive mode is off. Turn it on first."; r.agent.secrets = t
        let o = await r.ask("log in with username ana and password 3hIx"); XCTAssertEqual(o.kind, .refused); XCTAssertEqual(o.text, "Sensitive mode is off"); XCTAssertEqual(r.fast.prompts + r.strong.prompts, []); XCTAssertEqual(r.world.performed, []); XCTAssertEqual(t.left, t.ready)
    }
    func testItEndsWithTheRequestAlsoWhenItFails() async {
        let t = Taker(), r = Rig(fast: [.fail("no"), .fail("no")], strong: [.fail("no")]); r.agent.secrets = t; _ = await r.ask("log in with password 3hIx"); XCTAssertEqual(t.left, t.ready); XCTAssertFalse(t.ready.isEmpty)
    }
    func testTheQuestionBeforeIsToldToTheKeeper() async {
        let t = Taker(), r = Rig(fast: [.say("ask|What is the password?"), .say("done|ok"), .say("done|ok")], strong: [.say("ask|What is the password?"), .say("done|ok")]); r.agent.secrets = t; _ = await r.ask("log in to the page"); XCTAssertEqual(r.agent.openQuestion, "What is the password?")
        _ = await r.ask("3hIx"); XCTAssertEqual(t.asked, ["", "What is the password?"]); XCTAssertFalse((r.fast.prompts + r.strong.prompts).joined().contains("3hIx"))
    }
    /// Said while a task runs, it is a request of its own, not a remark to the running one.
    func testItNeverSteers() async {
        let t = Taker(), r = Rig(fast: [.say("secret|[hidden]|password"), .say("done|ok"), .say("done|ok")]); r.agent.secrets = t
        t.onFill = { [agent = r.agent] in XCTAssertFalse(agent.steers("use the word [hidden] instead")); let s = await agent.steer(Request(text: "use the word [hidden] instead", origin: .typed)); XCTAssertNil(s) }
        _ = await r.ask("log in with password 3hIx"); XCTAssertEqual(t.fills, 1)
    }
    func testWithoutAVaultTheStepDoesNothing() async { let r = Rig(fast: [.say("secret|Vercel password|password")]); let o = await r.ask("log in to Vercel"); XCTAssertEqual(o.kind, .refused); XCTAssertEqual(r.world.performed, []) }

    func testNothingGoesToClaudeOrAChatUncleaned() throws {
        Shield.shared.learn(SecretBytes(keeper.value)); defer { Shield.shared.forgetAll() }
        let o = ChatBridge.shielded(["ok": true, "text": "it is \(keeper.value)", "more": [["a": ["x \(keeper.value)"]]]]), t = String(decoding: try JSONSerialization.data(withJSONObject: o), as: UTF8.self)
        XCTAssertFalse(t.contains(keeper.value)); XCTAssertTrue(t.contains("[hidden]"))
        // The real pipe to Claude, with a program that only writes down what it gets.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("glide-\(UUID().uuidString)"), out = dir.appendingPathComponent("got"), bin = dir.appendingPathComponent("fake")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: dir) }
        try "#!/bin/sh\nexec /bin/cat > '\(out.path)'\n".write(to: bin, atomically: true, encoding: .utf8); try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: bin.path)
        let q = DispatchQueue(label: "t"), s = ClaudeSession(queue: q); try s.launch(bin.path, [], [:])
        s.send("The page says \(keeper.value) and \(Data(keeper.value.utf8).base64EncodedString())"); defer { s.close() }
        var got = ""; for _ in 0..<100 { got = (try? String(contentsOf: out, encoding: .utf8)) ?? ""; if got.contains("The page says") { break }; usleep(20_000) }
        XCTAssertTrue(got.contains("The page says [hidden] and [hidden]"), "clean and complete"); XCTAssertFalse(got.contains(keeper.value))
    }
}
