import Foundation
import GlideKit
import Security

/// Finds the person's own Claude Code and says whether it can be used. Skyglide never installs, changes or carries it.
public enum ClaudeProgram {
    public enum State: Sendable, Equatable { case missing, broken, stranger, works(String) }

    /// Where the official installers and the usual package managers put it. The app has no shell, so PATH says nothing here.
    public static func places(home: String = NSHomeDirectory()) -> [String] {
        let nvm = home + "/.nvm/versions/node", versions = ((try? FileManager.default.contentsOfDirectory(atPath: nvm)) ?? []).sorted { $0.compare($1, options: .numeric) == .orderedDescending }
        return [home + "/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            + ["/.claude/local/claude", "/.npm-global/bin/claude", "/.volta/bin/claude", "/.bun/bin/claude"].map { home + $0 } + versions.map { "\(nvm)/\($0)/bin/claude" }
    }
    /// The one the person chose, when it is still there, else the first that is found.
    public static func find(chosen: String? = nil, places: [String] = places()) -> String? {
        ([chosen].compactMap { $0 } + places).first { var d: ObjCBool = false; return FileManager.default.fileExists(atPath: $0, isDirectory: &d) && !d.boolValue && FileManager.default.isExecutableFile(atPath: $0) }
    }
    /// Asks only for the version: free, no account and no network needed.
    public static func check(_ path: String?, trusted: @escaping @Sendable (String) -> Bool = isAnthropics, patience: Double = 15) async -> State {
        guard let path else { return .missing }
        return await withCheckedContinuation { k in DispatchQueue.global(qos: .userInitiated).async {
            guard trusted(path) else { return k.resume(returning: .stranger) }
            let p = Process(), out = Pipe(), ended = DispatchSemaphore(value: 0)
            p.executableURL = URL(fileURLWithPath: path); p.arguments = ["--version"]; p.environment = ClaudeProvider.environment()
            p.standardInput = FileHandle.nullDevice; p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.terminationHandler = { _ in ended.signal() }
            guard (try? p.run()) != nil else { return k.resume(returning: .broken) }
            guard ended.wait(timeout: .now() + patience) == .success else { p.terminate(); return k.resume(returning: .broken) }
            // What is there now, never a wait for more: a child it left behind could hold the pipe open.
            let fd = out.fileHandleForReading.fileDescriptor; _ = fcntl(fd, F_SETFL, O_NONBLOCK)
            var b = [UInt8](repeating: 0, count: 400); let n = max(0, read(fd, &b, b.count)), said = String(decoding: b.prefix(n), as: UTF8.self)
            guard p.terminationStatus == 0, let r = said.range(of: "^[0-9]+(\\.[0-9]+)+", options: .regularExpression) else { return k.resume(returning: .broken) }
            k.resume(returning: .works(String(said[r])))
        } }
    }

    /// The key is only ever handed to a program that Anthropic signed. Team and identifier are the ones on code.claude.com/docs/en/setup.
    static let signature = "anchor apple generic and certificate leaf[subject.OU] = \"Q6L2SF6YDW\" and identifier \"com.anthropic.claude-code\""
    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [String: Bool] = [:]
    /// Takes about a second for a new version, so the answer is kept until the file changes.
    public static func isAnthropics(_ path: String) -> Bool {
        let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        guard let a = try? FileManager.default.attributesOfItem(atPath: real) else { return false }
        let id = "\(real)|\(a[.modificationDate] ?? "")|\(a[.size] ?? "")|\(a[.systemFileNumber] ?? "")"
        if let k = lock.withLock({ known[id] }) { return k }
        var code: SecStaticCode?, need: SecRequirement?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: real) as CFURL, [], &code) == errSecSuccess, let code, SecRequirementCreateWithString(signature as CFString, [], &need) == errSecSuccess else { return false }
        let ok = SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), need) == errSecSuccess
        lock.withLock { if known.count > 20 { known = [:] }; known[id] = ok }
        return ok
    }
}

/// How the model program is started: signed in by its owner, as on the maker's Mac, or with the person's own API key.
/// With a key, nothing starts until there is a key, the person agreed to pay, and the program is Anthropic's.
public final class ClaudeAccess: @unchecked Sendable {
    /// Every provider asks this one, unless a test gives it another. The public copy begins locked.
    public static let shared = ClaudeAccess(ownKey: Edition.current.isPublic)
    public let ownKey: Bool
    private let lock = NSLock(), places: @Sendable () -> [String], trusted: @Sendable (String) -> Bool
    private var key: String?, agreed = false, chosen: String?, signedIn = false
    public init(ownKey: Bool, places: @escaping @Sendable () -> [String] = { ClaudeProgram.places() }, trusted: @escaping @Sendable (String) -> Bool = { ClaudeProgram.isAnthropics($0) }) { self.ownKey = ownKey; self.places = places; self.trusted = trusted }
    /// - Parameter signedIn: the person connected their own Claude, by Anthropic's own sign in inside Claude Code. Then no key is used, even if there is one.
    public func set(key: String?, agreed: Bool, program: String?, signedIn: Bool = false) { lock.withLock { self.key = key; self.agreed = agreed; chosen = program; self.signedIn = signedIn } }

    /// The program and what it may know, or the reason why nothing may start.
    func launch(_ fixed: String?) -> Result<(bin: String, environment: [String: String]), Blocked> {
        let (key, agreed, chosen, signedIn) = lock.withLock { (self.key, self.agreed, self.chosen, self.signedIn) }
        guard ownKey else { return (fixed ?? ClaudeProvider.findBinary()).map { .success(($0, ClaudeProvider.environment())) } ?? .failure(.init(why: .noProgram)) }
        let quiet = ["DISABLE_TELEMETRY": "1", "DISABLE_ERROR_REPORTING": "1"]
        if signedIn {
            guard let bin = fixed ?? ClaudeProgram.find(chosen: chosen, places: places()) else { return .failure(.init(why: .noProgram)) }
            guard trusted(bin) else { return .failure(.init(why: .strangeProgram)) }
            return .success((bin, ClaudeProvider.environment().merging(quiet) { $1 }))
        }
        guard let key else { return .failure(.init(why: .noKey)) }
        guard agreed else { return .failure(.init(why: .notAgreed)) }
        guard let bin = fixed ?? ClaudeProgram.find(chosen: chosen, places: places()) else { return .failure(.init(why: .noProgram)) }
        guard trusted(bin) else { return .failure(.init(why: .strangeProgram)) }
        return .success((bin, ClaudeProvider.environment().merging(quiet) { $1 }.merging(["ANTHROPIC_API_KEY": key]) { $1 }))
    }
    struct Blocked: Error { let why: ClaudeTrouble }
    /// Nil on the maker's copy, whose own words stay as they are.
    func trouble(_ error: String) -> ClaudeTrouble? { ownKey ? ClaudeTrouble(rawValue: error) ?? ClaudeTrouble(error: error) : nil }
}
