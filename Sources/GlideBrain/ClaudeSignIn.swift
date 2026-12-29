import Foundation

/// Connects the person's own Claude with one button. The sign in is Anthropic's from start to end: Claude Code opens Anthropic's page in the browser and keeps the result itself.
/// Skyglide learns only whether it worked. It never sees, reads, asks for or keeps a password, a code or a token.
public struct ClaudeSignIn: Sendable {
    public enum Step: Sendable, Equatable { case installing, browser }
    public enum Trouble: Error, Sendable, Equatable { case notInstalled, stranger, notSignedIn }
    /// The line from code.claude.com/docs/en/setup, unchanged. Run only after the person pressed the button that says so.
    static let installer = "set -o pipefail; curl -fsSL https://claude.ai/install.sh | bash"

    let find: @Sendable () -> String?, trusted: @Sendable (String) -> Bool, install: @Sendable () async -> Bool, patience: Double
    public init(find: @escaping @Sendable () -> String?, trusted: @escaping @Sendable (String) -> Bool, install: (@Sendable () async -> Bool)? = nil, patience: Double = 300) {
        self.find = find; self.trusted = trusted; self.patience = patience
        self.install = install ?? { await Self.run("/bin/bash", ["-c", Self.installer], patience: 600)?.code == 0 }
    }
    public func connect(_ on: @escaping @Sendable (Step) -> Void) async -> Trouble? {
        if find() == nil { on(.installing); guard await install(), find() != nil else { return .notInstalled } }
        guard let bin = find() else { return .notInstalled }
        guard trusted(bin) else { return .stranger }
        if await Self.isSignedIn(bin) { return nil }
        on(.browser)
        _ = await Self.run(bin, ["auth", "login", "--claudeai"], patience: patience)
        return await Self.isSignedIn(bin) ? nil : .notSignedIn
    }
    /// Asks Claude Code itself. Of its answer only two words are looked at; the name and the address of the account are not kept.
    static func isSignedIn(_ bin: String) async -> Bool {
        struct Answer: Decodable { let loggedIn: Bool, authMethod: String? }
        guard let r = await run(bin, ["auth", "status"], patience: 20), let a = try? JSONDecoder().decode(Answer.self, from: r.said) else { return false }
        return a.loggedIn && a.authMethod == "claude.ai"
    }
    /// Nil when it did not start or took too long. A task that is cancelled ends the program.
    static func run(_ bin: String, _ args: [String], patience: Double) async -> (code: Int32, said: Data)? {
        let p = Process(), file = FileManager.default.temporaryDirectory.appendingPathComponent("skyglide-\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]), let out = try? FileHandle(forWritingTo: file) else { return nil }
        defer { try? out.close(); try? FileManager.default.removeItem(at: file) }
        p.executableURL = URL(fileURLWithPath: bin); p.arguments = args; p.environment = ClaudeProvider.environment()
        p.standardInput = FileHandle.nullDevice; p.standardOutput = out; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let end = Date().addingTimeInterval(patience)
        while p.isRunning { if Task.isCancelled || Date() > end { p.terminate(); return nil }; try? await Task.sleep(for: .milliseconds(100)) }
        return (p.terminationStatus, (try? Data(contentsOf: file)) ?? Data())
    }
}
