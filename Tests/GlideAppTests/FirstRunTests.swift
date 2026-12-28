import XCTest
@testable import Glide
@testable import GlideBrain
@testable import GlideKit
@testable import GlideSafety
@testable import GlideUI

/// In memory. The real Keychain is never touched by a test.
final class MemoryKeys: KeyStore, @unchecked Sendable {
    struct Full: Error {}
    let lock = NSLock(); private var k: String?, broken = false
    init(_ k: String? = nil, broken: Bool = false) { self.k = k; self.broken = broken }
    func read() -> String? { lock.withLock { k } }
    func save(_ key: String) throws { if broken { throw Full() }; lock.withLock { k = key } }
    func remove() throws { lock.withLock { k = nil } }
}

/// A person who has just opened Skyglide for the first time, on a Mac of their own.
@MainActor final class FirstRunTests: XCTestCase {
    /// Made up. It has the shape of a key and opens nothing.
    static let key = "sk-ant-test-not-a-real-key-0000000000"
    nonisolated static let open = Edition(["SkyglideEdition": "public", "CFBundleIdentifier": "app.example.test"]), mine = Edition(["CFBundleIdentifier": "local.glide.mac"])
    var home: URL!
    override func setUp() async throws { home = FileManager.default.temporaryDirectory.appendingPathComponent("fresh-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true) }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: home) }

    /// Stands in for Claude Code. Writes down how it was started, answers `--version`, and answers a turn or refuses it.
    func fake(refuse: String? = nil, version: String = "9.8.7 (Claude Code)") throws -> String {
        let f = home.appendingPathComponent("claude"), log = home.appendingPathComponent("starts.jsonl").path
        try """
        #!/usr/bin/python3
        import sys, json, os
        if "--version" in sys.argv: print("\(version)"); sys.exit(0)
        open("\(log)", "a").write(json.dumps({"args": sys.argv, "env": dict(os.environ)}) + "\\n")
        def out(o): sys.stdout.write(json.dumps(o) + "\\n"); sys.stdout.flush()
        for line in sys.stdin:
            m = json.loads(line)
            if m["type"] == "control_request": out({"type": "control_response", "response": {"subtype": "success", "request_id": m["request_id"]}})
            elif \(refuse == nil ? "False" : "True"): out({"type": "result", "is_error": True, "result": "\(refuse ?? "")", "total_cost_usd": 0, "usage": {}})
            else:
                out({"type": "stream_event", "event": {"delta": {"type": "text_delta", "text": "done|ready\\n"}}}); out({"type": "result", "is_error": False, "total_cost_usd": 0.0001, "usage": {"input_tokens": 9}})
        """.write(to: f, atomically: true, encoding: .utf8); chmod(f.path, 0o755); return f.path
    }
    func starts() -> [[String: Any]] {
        ((try? String(contentsOf: home.appendingPathComponent("starts.jsonl"), encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    }
    func run(_ store: KeyStore = MemoryKeys(), program: String? = nil, trusted: Bool = true, edition: Edition = open, mac: WelcomeModel.Mac = .fine("test")) -> (FirstRun, ClaudeAccess, ClaudeProvider) {
        let access = ClaudeAccess(ownKey: edition.isPublic, places: { [program].compactMap { $0 } }, trusted: { _ in trusted })
        let f = FirstRun(edition: edition, folder: home, store: store, access: access, mac: mac, places: { [program].compactMap { $0 } }, trusted: { _ in trusted })
        var c = ClaudeProvider.Config(model: "m", effort: "low", keepSpare: false); c.access = access; let p = ClaudeProvider(c)
        f.connect = { do { try await p.start(instructions: "x"); return nil } catch GlideError.unsupported(let w) { return ClaudeTrouble(rawValue: w) ?? ClaudeTrouble(error: w) } catch { return .unknown } }
        f.disconnect = { await p.stop() }
        return (f, access, p)
    }

    // MARK: The fresh Mac
    func testAnEmptyMacStartsNothingAndSaysWhatIsMissing() async throws {
        let (f, access, p) = run(); let w = try XCTUnwrap(f.welcome)
        XCTAssertFalse(f.mayStart); XCTAssertFalse(w.passed); XCTAssertEqual(f.trouble, .noKey)
        await f.check(); XCTAssertEqual(w.program, .missing); XCTAssertEqual(w.next, .program)
        do { try await p.start(instructions: "x"); XCTFail("must not start") } catch GlideError.unsupported(let why) { XCTAssertEqual(why, "noKey") }
        if case .failure(let b) = access.launch(nil) { XCTAssertEqual(b.why, .noKey) } else { XCTFail() }
        access.set(key: Self.key, agreed: true, program: nil); if case .failure(let b) = access.launch(nil) { XCTAssertEqual(b.why, .noProgram) } else { XCTFail("the real program may never be found by a test") }
        await f.agree(); XCTAssertEqual(w.link, .idle, "a yes without a key changes nothing"); XCTAssertEqual(f.saved.agreed, 0)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: home.path), [], "looking leaves nothing behind")
    }
    func testTheWholeWayFromNothingToConnected() async throws {
        let bin = try fake(), store = MemoryKeys(), (f, _, p) = run(store, program: bin), w = f.welcome!
        await f.check(); XCTAssertEqual(w.program, .works("9.8.7")); XCTAssertEqual(w.next, .key)
        await f.take("  \(Self.key)\n"); XCTAssertEqual(store.read(), Self.key); XCTAssertTrue(w.hasKey); XCTAssertEqual(w.next, .cost); XCTAssertEqual(f.trouble, .notAgreed)
        // A key alone is not a yes. No process, so no cost.
        do { try await p.start(instructions: "x"); XCTFail() } catch GlideError.unsupported(let why) { XCTAssertEqual(why, "notAgreed") }
        XCTAssertEqual(starts().count, 0)
        await f.agree(); XCTAssertEqual(w.link, .works); XCTAssertNil(w.next); XCTAssertTrue(f.mayStart); XCTAssertNil(f.trouble)
        await p.stop()
        let s = try XCTUnwrap(starts().first), env = try XCTUnwrap(s["env"] as? [String: String]), args = try XCTUnwrap(s["args"] as? [String])
        XCTAssertEqual(env["ANTHROPIC_API_KEY"], Self.key); XCTAssertEqual(env["DISABLE_TELEMETRY"], "1")
        XCTAssertFalse(args.contains { $0.contains("sk-ant") }, "never on a command line")
        for u in try FileManager.default.contentsOfDirectory(at: home, includingPropertiesForKeys: nil) where !["starts.jsonl", "claude"].contains(u.lastPathComponent) {
            XCTAssertFalse(try String(contentsOf: u, encoding: .utf8).contains("sk-ant"), "\(u.lastPathComponent) may not hold the key")
        }
        // The next launch goes straight on.
        let (again, _, _) = run(store, program: bin); XCTAssertTrue(again.mayStart); XCTAssertTrue(again.welcome!.passed)
    }
    func testAnotherKeyOrNoKeyAsksAgainAndEndsTheOldOne() async throws {
        let store = MemoryKeys(), (f, access, p) = run(store, program: try fake()), w = f.welcome!
        await f.check(); await f.take(Self.key); await f.agree(); w.passed = true; XCTAssertEqual(p.processCount, 1)
        await f.take(Self.key + "2"); XCTAssertFalse(f.mayStart); XCTAssertFalse(w.passed); XCTAssertEqual(p.processCount, 0, "nothing goes on with the old key")
        await f.agree(); XCTAssertTrue(f.mayStart)
        await f.forget(); XCTAssertNil(store.read()); XCTAssertFalse(w.hasKey); XCTAssertEqual(p.processCount, 0)
        if case .success = access.launch(nil) { XCTFail() }
    }
    func testAProgramThatIsNotAnthropicsNeverGetsTheKey() async throws {
        let (f, _, p) = run(MemoryKeys(), program: try fake(), trusted: false), w = f.welcome!
        await f.check(); XCTAssertEqual(w.program, .stranger); await f.take(Self.key); await f.agree(); XCTAssertEqual(w.link, .idle)
        // Swapped after the page was passed.
        let (g, _, q) = run(MemoryKeys(Self.key), program: home.appendingPathComponent("claude").path, trusted: false); g.welcome!.program = .works("1"); await g.agree(); XCTAssertEqual(g.welcome!.link, .failed(.strangeProgram))
        XCTAssertEqual(starts().count, 0); await p.stop(); await q.stop()
    }
    func testRefusalsAreSaidPlainly() async throws {
        for (said, want) in [("Invalid API key · Fix external API key", ClaudeTrouble.badKey), ("Credit balance is too low", .noCredit), ("API Error: Connection error.", .offline)] {
            let (f, _, p) = run(MemoryKeys(Self.key), program: try fake(refuse: said)); await f.check(); await f.agree()
            XCTAssertEqual(f.welcome!.link, .failed(want), said); await p.stop()
        }
    }
    func testTypedMistakesAndAFullKeychain() async throws {
        let store = MemoryKeys(), (f, _, _) = run(store), w = f.welcome!
        for (t, k) in [("", KeyCheck.empty), ("hello", .notAKey), ("sk-ant-with a space in it 000000", .notAKey), ("sk-ant-oat01-0000000000000000", .signInToken), ("sk-ant-admin01-00000000000000", .adminKey)] {
            await f.take(t); XCTAssertEqual(w.keyNote, .typed(k)); XCTAssertNil(store.read())
        }
        let (g, _, _) = run(MemoryKeys(broken: true)); await g.take(Self.key); XCTAssertEqual(g.welcome!.keyNote, .notStored); XCTAssertFalse(g.welcome!.hasKey); XCTAssertFalse(g.mayStart)
    }
    func testAnUnfitMacStopsBeforeAnyCost() async throws {
        XCTAssertEqual(Machine.judge(apple: false, major: 26, minor: 0), .intel); XCTAssertEqual(Machine.judge(apple: true, major: 13, minor: 6), .old("macOS 13.6")); XCTAssertEqual(Machine.judge(apple: true, major: 14, minor: 0), .fine("Apple silicon, macOS 14.0"))
        let (f, _, _) = run(MemoryKeys(Self.key), program: try fake(), mac: .intel); await f.check(); await f.agree(); XCTAssertEqual(f.welcome!.link, .idle); XCTAssertEqual(f.welcome!.next, .mac); XCTAssertEqual(starts().count, 0)
    }
    func testAChosenProgramIsRemembered() async throws {
        let bin = try fake(), (f, access, _) = run(MemoryKeys(Self.key)); f.welcome!.onChoose(URL(fileURLWithPath: bin))
        for _ in 0..<200 where f.welcome!.program == .checking { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(f.welcome!.program, .works("9.8.7")); access.set(key: Self.key, agreed: true, program: f.saved.program)
        if case .success(let g) = access.launch(nil) { XCTAssertEqual(g.bin, bin) } else { XCTFail() }
        let (g, _, _) = run(MemoryKeys(Self.key)); XCTAssertEqual(g.saved.program, bin)
    }

    // MARK: The maker's own copy stays as it was
    func testTheMakersCopyHasNoPageAndNoKey() throws {
        let (f, access, _) = run(MemoryKeys(Self.key), edition: Self.mine)
        XCTAssertNil(f.welcome); XCTAssertTrue(f.mayStart); XCTAssertNil(f.trouble)
        if case .success(let g) = access.launch("/bin/echo") { XCTAssertEqual(g.bin, "/bin/echo"); XCTAssertNil(g.environment["ANTHROPIC_API_KEY"]); XCTAssertNil(g.environment["DISABLE_TELEMETRY"]) } else { XCTFail() }
        XCTAssertNil(access.trouble("Not logged in")); XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: home.path), [])
    }
    func testEditions() {
        XCTAssertEqual(Edition().folder, "Glide"); XCTAssertFalse(Edition().isPublic); XCTAssertFalse(Edition.current.isPublic, "a build that says nothing is the maker's")
        XCTAssertEqual(Self.mine.data.path, NSHomeDirectory() + "/Library/Application Support/Glide"); XCTAssertEqual(ChatBridge.defaultSocket.path, NSHomeDirectory() + "/Library/Application Support/Glide/glide.sock")
        XCTAssertEqual(RoutineStore.defaultFile.path, NSHomeDirectory() + "/Library/Application Support/Glide/routines.json"); XCTAssertEqual(Gate.defaultFolder.path, NSHomeDirectory() + "/Library/Application Support/Glide/Safety")
        XCTAssertEqual(Self.open.folder, "Skyglide"); XCTAssertEqual(Edition(["SkyglideEdition": "public", "SkyglideFolder": "../x"]).folder, "Skyglide"); XCTAssertEqual(Edition(["SkyglideFolder": "Other"]).folder, "Other")
    }
}

/// The person's own Claude chats do the thinking: no key, and no model is started.
@MainActor final class FromChatsTests: XCTestCase {
    func testItPassesTheFirstPageAndStartsNothing() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fc-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: dir) }
        final class Empty: KeyStore, @unchecked Sendable { func read() -> String? { nil }; func save(_ k: String) throws {}; func remove() throws {} }
        func make() -> FirstRun { let f = FirstRun(edition: FirstRunTests.open, folder: dir, store: Empty(), mac: .fine("M1"), places: { [] }, trusted: { _ in false }); f.open = { false }; return f }
        let a = make(); XCTAssertFalse(a.onlyChats); XCTAssertFalse(a.welcome!.passed); a.welcome!.fromChats = true; a.welcome!.onFromChats(true)
        XCTAssertTrue(a.onlyChats); XCTAssertFalse(a.mayStart); XCTAssertEqual(a.trouble, .noKey)
        let b = make(); XCTAssertTrue(b.onlyChats, "kept"); XCTAssertTrue(b.welcome!.passed); XCTAssertFalse(b.mayStart); b.welcome!.onFromChats(false); XCTAssertFalse(make().onlyChats)
    }
}
