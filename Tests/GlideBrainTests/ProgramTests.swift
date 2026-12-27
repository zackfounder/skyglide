import XCTest
import Security
@testable import GlideKit
@testable import GlideBrain

final class ProgramTests: XCTestCase {
    var dir: URL!
    override func setUpWithError() throws { dir = FileManager.default.temporaryDirectory.appendingPathComponent("prog-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }
    func script(_ at: String, _ body: String, mode: mode_t = 0o755) throws -> String {
        let u = dir.appendingPathComponent(at); try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try ("#!/bin/sh\n" + body).write(to: u, atomically: true, encoding: .utf8); chmod(u.path, mode); return u.path
    }
    func testFindsEveryUsualPlace() throws {
        let h = dir.path; XCTAssertNil(ClaudeProgram.find(places: ClaudeProgram.places(home: h).filter { $0.hasPrefix(h) }))
        func found() -> String? { ClaudeProgram.find(places: ClaudeProgram.places(home: h).filter { $0.hasPrefix(h) }) }
        _ = try script(".nvm/versions/node/v9.1.0/bin/claude", "exit 0"); let new = try script(".nvm/versions/node/v22.3.0/bin/claude", "exit 0"); XCTAssertEqual(found(), new, "the newest node first")
        for p in [".bun/bin/claude", ".volta/bin/claude", ".npm-global/bin/claude", ".claude/local/claude", ".local/bin/claude"] { let s = try script(p, "exit 0"); XCTAssertEqual(found(), s) }
        XCTAssertEqual(Array(ClaudeProgram.places(home: h).prefix(3)), [h + "/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"], "the maker's order")
        let mine = try script("my tools/claude", "exit 0"); XCTAssertEqual(ClaudeProgram.find(chosen: mine, places: [new]), mine); XCTAssertEqual(ClaudeProgram.find(chosen: "/gone", places: [new]), new)
        let flat = try script("flat", "exit 0", mode: 0o644); XCTAssertNil(ClaudeProgram.find(chosen: flat, places: [dir.path]), "neither a plain file nor a folder")
    }
    func testTheVersionSaysWhetherItWorks() async throws {
        let yes: @Sendable (String) -> Bool = { _ in true }
        func state(_ p: String?, _ s: Double = 15) async -> ClaudeProgram.State { await ClaudeProgram.check(p, trusted: yes, patience: s) }
        let none = await state(nil); XCTAssertEqual(none, .missing)
        let ok = await state(try script("a", "echo '2.1.211 (Claude Code)'")); XCTAssertEqual(ok, .works("2.1.211"))
        let crash = await state(try script("b", "echo 2.1.2; exit 3")); XCTAssertEqual(crash, .broken)
        let other = await state(try script("c", "echo hello")); XCTAssertEqual(other, .broken)
        let t = nowMs(), slow = await state(try script("d", "exec sleep 20"), 0.4); XCTAssertEqual(slow, .broken); XCTAssertLessThan(nowMs() - t, 5000)
        let stranger = await ClaudeProgram.check(try script("e", "touch '\(dir.path)/ran'"), trusted: { _ in false }); XCTAssertEqual(stranger, .stranger)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path + "/ran"), "an unknown program is not even asked for its version")
    }
    /// Signed by Apple, or not at all, is not signed by Anthropic.
    func testOnlyAnthropicsSignatureCounts() throws {
        XCTAssertFalse(ClaudeProgram.isAnthropics("/bin/ls")); XCTAssertFalse(ClaudeProgram.isAnthropics(try script("x", "exit 0"))); XCTAssertFalse(ClaudeProgram.isAnthropics("/nothing"))
        var r: SecRequirement?; XCTAssertEqual(SecRequirementCreateWithString(ClaudeProgram.signature as CFString, [], &r), errSecSuccess)
    }
    func testTheKeychainEntryStaysOnThisMacAndHasTheAppsOwnName() {
        let k = KeychainKeyStore(service: "app.example.anthropic-api-key").place
        XCTAssertEqual(k[kSecAttrSynchronizable] as? Bool, false); XCTAssertEqual(k[kSecAttrService] as? String, "app.example.anthropic-api-key"); XCTAssertNil(k[kSecValueData])
    }
    func testErrorsBecomeOneOfAFewPlainReasons() {
        for (s, t) in [("Invalid API key · Fix external API key", ClaudeTrouble.badKey), ("API Error: 401 Invalid authentication credentials", .badKey), ("Not logged in · Please run /login", .badKey), ("Credit balance is too low", .noCredit),
                       ("Your organization has disabled API key authentication", .notAllowed), ("API Error: 529 Overloaded", .busy), ("Claude did not answer in time", .offline), ("getaddrinfo ENOTFOUND api.anthropic.com", .offline), ("odd", .unknown)] { XCTAssertEqual(ClaudeTrouble(error: s), t, s) }
        for t in ClaudeTrouble.allCases { for l in Language.allCases { for w in [t.title(l), t.next(l)] {
            XCTAssertFalse(w.isEmpty); XCTAssertFalse(w.contains("\u{2014}") || w.contains("\u{2013}") || w.contains("'") || w.contains("sk-ant"), w) } }; XCTAssertNotEqual(t.next(.en), t.next(.fr)) }
    }
    func testPersonalContextIsOptionalAndOffForThePublic() async throws {
        let open = Edition(["SkyglideEdition": "public"])
        XCTAssertTrue(ContextOSSource.ifPresent(root: dir.appendingPathComponent("no"), edition: Edition()) is NoContext)
        XCTAssertTrue(ContextOSSource.ifPresent(root: dir, edition: Edition()) is ContextOSSource); XCTAssertTrue(ContextOSSource.ifPresent(root: dir, edition: open) is NoContext)
        XCTAssertEqual(ContextOSSource(root: dir, owner: "Léa Martin").markdown, ["src/dossier.md", "src/page-lea.md", "Agentic OS/Decisions.md"]); XCTAssertEqual(ContextOSSource(root: dir, owner: "").markdown.count, 2)
        let none = await NoContext().facts(for: "anything", limit: 800); XCTAssertEqual(none, "")
    }
}
