import Foundation
import GlideKit

/// The connection from Claude Code to Skyglide: is it there, does it work, and adding it after one yes.
/// Commands and words as in code.claude.com/docs/en/mcp. Nothing is read from or written to Claude's own files.
public enum ClaudeLink {
    public enum State: Sendable, Equatable {
        case connected
        /// Added, but it does not answer. The text is Claude Code's own word for it.
        case trouble(String)
        /// Added, and Claude Code did not try it, for example in a folder it does not trust yet.
        case unchecked
        /// The name is taken by another program, such as an older copy of Skyglide.
        case other(String)
        case missing, noClaude, failed
    }
    public static let name = "glide"
    /// The helper inside the app that is running.
    public static var helper: String { Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/GlideMCP").path }
    static func arguments(adding helper: String) -> [String] { ["mcp", "add", "--scope", "user", name, "--", helper] }
    /// The same thing for a terminal, to copy.
    public static func command(_ helper: String = helper) -> String {
        let plain = helper.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "/._-".contains($0)) }
        return "claude " + arguments(adding: plain ? helper : "'" + helper.replacingOccurrences(of: "'", with: "'\\''") + "'").joined(separator: " ")
    }
    public static let check = "claude mcp get \(name)"

    /// Asks Claude Code. It starts the helper for a moment to try it, which changes nothing.
    public static func state(helper: String = helper, program: String? = ClaudeProgram.find(), run: Run = launch) async -> State {
        guard let program else { return .noClaude }
        guard let (code, said) = await run(program, ["mcp", "get", name]) else { return .failed }
        return parse(said, code: code, helper: helper)
    }
    /// The card for the one yes. Every row is what will really be run.
    public static func card(_ l: Language, helper: String = helper) -> ApprovalCard {
        let fr = l == .fr
        return ApprovalCard(title: fr ? "Relier Skyglide à Claude Code ?" : "Connect Skyglide to Claude Code?",
                            rows: [.init(fr ? "Commande" : "Command", command(helper)), .init(fr ? "Effet" : "What it does", fr ? "Vos sessions Claude Code pourront demander des tâches à Skyglide" : "Your Claude Code sessions can ask Skyglide to do things")],
                            warning: fr ? "Chaque étape délicate vous sera toujours demandée à l’écran." : "Every risky step still asks you on screen.", confirm: fr ? "Relier" : "Connect", refuse: fr ? "Pas maintenant" : "Not now")
    }
    /// Adds it once the user said yes, then checks. An entry that is already there is never replaced.
    public static func connect(_ l: Language, asker: ApprovalPresenter, helper: String = helper, program: String? = ClaudeProgram.find(), run: Run = launch) async -> State {
        let now = await state(helper: helper, program: program, run: run)
        guard now == .missing, let program else { return now }
        guard FileManager.default.isExecutableFile(atPath: helper), await asker.ask(card(l, helper: helper)) else { return .missing }
        guard let (code, _) = await run(program, arguments(adding: helper)), code == 0 else { return .failed }
        return await state(helper: helper, program: program, run: run)
    }
    /// One sentence for Settings.
    public static func words(_ s: State, _ l: Language) -> String {
        let fr = l == .fr
        switch s {
        case .connected: return fr ? "Relié. Demandez quelque chose à Claude Code, il peut se servir de Skyglide." : "Connected. Ask Claude Code for something, it can use Skyglide."
        case .trouble(let w): return (fr ? "Ajouté, mais Claude Code dit\u{202F}: " : "Added, but Claude Code says: ") + w
        case .unchecked: return fr ? "Ajouté. Claude Code l’essaiera à la prochaine session." : "Added. Claude Code tries it in your next session."
        case .other(let p): return (fr ? "Le nom glide sert déjà pour\u{202F}: " : "The name glide is already used for: ") + p
        case .missing: return fr ? "Pas encore relié." : "Not connected yet."
        case .noClaude: return fr ? "Claude Code n’est pas installé sur ce Mac." : "Claude Code is not installed on this Mac."
        case .failed: return fr ? "Claude Code n’a pas répondu. Réessayez." : "Claude Code did not answer. Try again."
        }
    }

    static func parse(_ said: String, code: Int32, helper: String) -> State {
        let lines = said.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        func field(_ n: String) -> String? { lines.first { $0.hasPrefix(n + ":") }.map { $0.dropFirst(n.count + 1).trimmingCharacters(in: .whitespaces) } }
        guard let status = field("Status") else { return said.range(of: "No MCP server", options: .caseInsensitive) != nil ? .missing : .failed }
        if status.localizedCaseInsensitiveContains("not configured") { return .missing }
        if let c = field("Command"), c != helper { return .other(c) }
        if status.hasSuffix("Connected") { return .connected }
        if status.localizedCaseInsensitiveContains("not checked") || status.localizedCaseInsensitiveContains("cached") { return .unchecked }
        return .trouble(String((field("Issue") ?? status).filter { !"✘✔!⏸⊘".contains($0) }.trimmingCharacters(in: .whitespaces).prefix(160)))
    }

    // MARK: Running it
    public typealias Run = @Sendable (String, [String]) async -> (Int32, String)?
    /// No shell, and only the variables Claude Code needs. It must be Anthropic's own program.
    public static let launch: Run = { program, arguments in await start(program, arguments) }
    static func start(_ program: String, _ arguments: [String], more: [String: String] = [:], patience: Double = 60) async -> (Int32, String)? {
        await withCheckedContinuation { k in DispatchQueue.global(qos: .userInitiated).async {
            guard ClaudeProgram.isAnthropics(program) else { return k.resume(returning: nil) }
            let p = Process(), ended = DispatchSemaphore(value: 0), file = FileManager.default.temporaryDirectory.appendingPathComponent("skyglide-\(UUID().uuidString)")
            FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]); defer { try? FileManager.default.removeItem(at: file) }
            guard let h = try? FileHandle(forWritingTo: file) else { return k.resume(returning: nil) }
            p.executableURL = URL(fileURLWithPath: program); p.arguments = arguments; p.environment = ClaudeProvider.environment().merging(more) { $1 }
            p.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
            p.standardInput = FileHandle.nullDevice; p.standardOutput = h; p.standardError = h; p.terminationHandler = { _ in ended.signal() }
            guard (try? p.run()) != nil else { return k.resume(returning: nil) }
            guard ended.wait(timeout: .now() + patience) == .success else { p.terminate(); return k.resume(returning: nil) }
            try? h.close(); let said = String(decoding: ((try? Data(contentsOf: file)) ?? Data()).prefix(20_000), as: UTF8.self)
            k.resume(returning: (p.terminationStatus, said))
        } }
    }
}
