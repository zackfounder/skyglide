import XCTest
@testable import Glide
@testable import GlideBrain
@testable import GlideKit
@testable import GlideUI

/// "Connect your Claude", with a made up program in the place of Claude Code. No real account and no network.
@MainActor final class ConnectOwnTests: XCTestCase {
    nonisolated static let may = Edition(["SkyglideEdition": "public", "SkyglideSignIn": "yes", "CFBundleIdentifier": "app.example.test"])
    var home: URL!
    override func setUp() async throws { home = FileManager.default.temporaryDirectory.appendingPathComponent("own-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true) }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: home) }
    var bin: String { home.appendingPathComponent("claude").path }
    var calls: [String] { ((try? String(contentsOf: home.appendingPathComponent("calls"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }

    func fake(signsIn: Bool = true, method: String = "claude.ai") throws {
        try """
        #!/bin/zsh
        D="\(home.path)"; echo "$@" >> $D/calls; [[ -n "$ANTHROPIC_API_KEY" ]] && echo "had a key" >> $D/calls
        case "$1 $2" in
        "auth login") \(signsIn ? "touch $D/in" : "exit 1");;
        "auth status") [[ -f $D/in ]] && { echo '{"loggedIn":true,"authMethod":"\(method)","email":"someone@example.com"}'; exit 0; }; echo '{"loggedIn":false,"authMethod":"none"}'; exit 1;;
        esac
        """.write(toFile: bin, atomically: true, encoding: .utf8); chmod(bin, 0o755)
    }
    func run(_ e: Edition = may, trusted: Bool = true, answers: ClaudeTrouble? = nil) -> (FirstRun, ClaudeAccess) {
        let b = bin, places: @Sendable () -> [String] = { [b] }, access = ClaudeAccess(ownKey: true, places: places, trusted: { _ in trusted })
        let f = FirstRun(edition: e, folder: home, store: MemoryKeys(), access: access, mac: .fine("test"), places: places, trusted: { _ in trusted })
        f.connect = { answers }; return (f, access)
    }
    func testOneButtonFromSignedOutToConnected() async throws {
        try fake(); let (f, access) = run(), w = f.welcome!
        XCTAssertTrue(w.canSignIn); XCTAssertFalse(f.mayStart); if case .success = access.launch(nil) { XCTFail("nothing may start before") }
        await f.connectOwn()
        XCTAssertEqual(w.sign, .works); XCTAssertNil(w.next); XCTAssertTrue(f.mayStart); XCTAssertNil(f.trouble)
        XCTAssertEqual(calls, ["auth status", "auth login --claudeai", "auth status"])
        guard case .success(let go) = access.launch(nil) else { return XCTFail() }; XCTAssertEqual(go.bin, bin); XCTAssertNil(go.environment["ANTHROPIC_API_KEY"])
        for u in try FileManager.default.contentsOfDirectory(at: home, includingPropertiesForKeys: nil) where !["claude", "calls"].contains(u.lastPathComponent) { XCTAssertFalse(try String(contentsOf: u, encoding: .utf8).contains("example.com"), "the account is nobody's business") }
        let (again, _) = run(); XCTAssertTrue(again.mayStart && again.welcome!.passed); await again.leaveOwn(); XCTAssertFalse(again.mayStart); XCTAssertFalse(calls.contains { $0.contains("logout") }, "Claude Code itself stays signed in")
    }
    func testWhoIsSignedInAlreadySeesNoPage() async throws { try fake(); try Data().write(to: home.appendingPathComponent("in")); let (f, _) = run(); await f.connectOwn(); XCTAssertEqual(f.welcome!.sign, .works); XCTAssertEqual(calls, ["auth status"]) }
    func testAProgramThatIsNotAnthropicsIsNeverStarted() async throws { try fake(); let (f, _) = run(trusted: false); await f.connectOwn(); XCTAssertEqual(f.welcome!.sign, .failed(.strangeProgram)); XCTAssertEqual(calls, []); XCTAssertFalse(f.mayStart) }
    func testNotSignedInOrBilledByKeyIsNotConnected() async throws {
        try fake(signsIn: false); let (f, _) = run(); await f.connectOwn(); XCTAssertEqual(f.welcome!.sign, .failed(.notSignedIn)); XCTAssertFalse(f.mayStart)
        try fake(method: "console"); let (g, _) = run(); await g.connectOwn(); XCTAssertEqual(g.welcome!.sign, .failed(.notSignedIn), "an account that pays per use is not a plan")
    }
    func testWhenClaudeDoesNotAnswerNothingIsKept() async throws { try fake(); let (f, _) = run(answers: .offline); await f.connectOwn(); XCTAssertEqual(f.welcome!.sign, .failed(.offline)); XCTAssertFalse(f.mayStart); let (g, _) = run(); XCTAssertFalse(g.mayStart) }
    func testWithoutTheSwitchThereIsNoButtonAndAnOldFileOpensNothing() async throws {
        try fake(); let (f, _) = run(); await f.connectOwn(); XCTAssertTrue(f.mayStart)
        let (g, access) = run(FirstRunTests.open); XCTAssertFalse(g.welcome!.canSignIn); XCTAssertFalse(g.mayStart); if case .success = access.launch(nil) { XCTFail() }
        let n = calls.count; await g.connectOwn(); XCTAssertEqual(calls.count, n)
    }
    func testItInstallsOnlyWhenThereIsNone() async throws {
        let b = bin, there: @Sendable () -> String? = { FileManager.default.fileExists(atPath: b) ? b : nil }
        let none = ClaudeSignIn(find: there, trusted: { _ in true }, install: { false }); let r = await none.connect { _ in }; XCTAssertEqual(r, .notInstalled)
        try fake(); let has = ClaudeSignIn(find: there, trusted: { _ in true }, install: { XCTFail("it is there already"); return false }); let q = await has.connect { _ in }; XCTAssertNil(q)
    }
}
