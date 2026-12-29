import Foundation
import GlideKit

/// One warm Claude Code process per model, signed in the way the user already is, or with the person's own API key: see ClaudeAccess.
/// Login tokens are never read here: the binary finds its own sign-in, and its error output is discarded.
public final class ClaudeProvider: QuickProvider, @unchecked Sendable {
    public struct Config: Sendable {
        public var model: String, effort: String
        public var executable: String?          // nil finds the installed binary
        public var contextLimit = 40_000        // tokens before the session is replaced
        public var silenceLimit = 45.0          // seconds without any output before a turn is given up
        public var keepSpare: Bool              // a second idle process, so a restart costs no time
        public var tools = ""                   // built-in tools the model may use, none unless named
        public var access = ClaudeAccess.shared
        public var warmTurn = true              // one tiny turn at start opens the connection
        public init(model: String, effort: String, executable: String? = nil, keepSpare: Bool = true) {
            self.model = model; self.effort = effort; self.executable = executable; self.keepSpare = keepSpare
        }
    }
    public let name: String
    private let config: Config
    private let local = LocalTalk()             // answers instead, when the user chose an open model
    private let q = DispatchQueue(label: "glide.claude", qos: .userInteractive)

    // Everything below is only touched on q.
    private var instructions: String?
    private var active: ClaudeSession?, spare: ClaudeSession?
    private var turn: Turn?
    private var waiting: Turn?                  // asked for while the only session is still winding down
    private var guessing: Turn?, guessSession: ClaudeSession?, dropped: [ClaudeSession] = []    // a guess, and those still winding down
    private var owed = 0.0                      // real cost of interrupted turns, added to the next report
    private var crashes = 0, showed = false, wipe = false
    private var generation = 0
    private var blocked: ClaudeTrouble?         // with an own API key: why nothing may start

    private final class Turn: @unchecked Sendable {
        let id = UUID(), text: String, picture: Sight?, out: AsyncStream<ModelEvent>.Continuation, t0 = nowMs()
        weak var session: ClaudeSession?
        let thinking: Bool
        var cost: Double?                       // set once a guess has finished
        init(_ t: String, _ p: Sight?, _ o: AsyncStream<ModelEvent>.Continuation, thinking: Bool = true) { text = t; picture = p; out = o; self.thinking = thinking }
        func fail(_ why: String) { out.yield(.failed(why)); out.finish() }
    }

    public init(_ config: Config) { self.config = config; name = config.model }
    /// Acts at once.
    public static func fast(effort: String = "low") -> ClaudeProvider { ClaudeProvider(Config(model: "claude-haiku-5-5", effort: effort)) }
    /// Plans and checks. No spare process, to keep memory down.
    public static func strong(effort: String = "low") -> ClaudeProvider { ClaudeProvider(Config(model: "claude-opus-5-6", effort: effort, keepSpare: false)) }

    /// Plans and checks, faster: on 12 openings of hard requests its first step came after 1.0 s (median) against 1.6 s for Opus, and Opus was no faster at low effort.
    /// It keeps a spare process, so that it can start on a request while the user still talks.
    public static func planner(effort: String = "low") -> ClaudeProvider { ClaudeProvider(Config(model: "claude-sonnet-5-6", effort: effort)) }

    /// Looks at pictures of a window. Of 10 drawings it hit all, Haiku 9, for about 0.2 s more. No spare process either.
    public static func sharp(effort: String = "low") -> ClaudeProvider { ClaudeProvider(Config(model: "claude-sonnet-5-6", effort: effort, keepSpare: false)) }

    // MARK: ModelProvider

    public func start(instructions: String) async throws {
        if LocalModels.shared.model != nil {
            local.forget(); q.sync { generation += 1; retireAll(); self.instructions = instructions; crashes = 0 }
            return
        }
        let ready: Bool = await withCheckedContinuation { k in q.async {
            self.generation += 1
            self.retireAll(); self.instructions = instructions; self.crashes = 0
            guard let s = self.spawn() else { return k.resume(returning: false) }
            self.active = s
            s.whenReady(timeout: 20) { k.resume(returning: $0) }
        } }
        guard ready else { throw GlideError.unsupported(q.sync { blocked?.rawValue } ?? "Claude Code did not start. Is it installed and signed in?") }
        if config.warmTurn {
            for await e in turn(Self.warmUp) {
                if case .finished(let c, _) = e { q.async { self.owed += c } }   // report it with the first real turn
                if case .failed(let why) = e { throw GlideError.unsupported(why) }
            }
        }
        q.async { self.keepWarm() }
    }

    public func turn(_ text: String) -> AsyncStream<ModelEvent> { turn(text, picture: nil, thinking: true) }
    public func turn(_ text: String, thinking: Bool) -> AsyncStream<ModelEvent> { turn(text, picture: nil, thinking: thinking) }
    public func turn(_ text: String, picture: Sight?) -> AsyncStream<ModelEvent> { turn(text, picture: picture, thinking: true) }
    public func turn(_ text: String, picture: Sight?, thinking: Bool) -> AsyncStream<ModelEvent> {
        if let m = LocalModels.shared.model {
            // A switch in the middle of the day: what still runs for Claude is closed first.
            let rules = q.sync { () -> String? in release("replaced by a newer turn"); if active != nil || spare != nil || guessSession != nil { generation += 1; retireAll() }; return instructions }
            guard let rules, config.tools.isEmpty else { return AsyncStream { $0.yield(.failed(rules == nil ? "not started" : "This needs Claude, because an open model cannot search the web here. Choose Claude in Settings for it.")); $0.finish() } }
            return local.turn(m, Prompts.forOpen(rules), Prompts.plainer(text), picture)
        }
        return AsyncStream { out in
            let t = Turn(text, picture, out, thinking: thinking)
            out.onTermination = { [weak self] r in
                if case .cancelled = r { self?.q.async { if self?.turn === t || self?.waiting === t { self?.release("cancelled") } } }
            }
            q.async { self.begin(t) }
        }
    }

    /// Frees the caller first, then deals with the process.
    public func interrupt() async {
        local.interrupt()
        await withCheckedContinuation { (k: CheckedContinuation<Void, Never>) in q.async { self.release("interrupted"); k.resume() } }
    }

    public func stop() async {
        local.interrupt(); local.forget()
        await withCheckedContinuation { (k: CheckedContinuation<Void, Never>) in q.async {
            self.release("stopped"); self.instructions = nil; self.generation += 1; self.retireAll(); k.resume()
        } }
    }

    public var canGuess: Bool { config.keepSpare && LocalModels.shared.model == nil }
    public func guess(_ text: String) -> AsyncStream<ModelEvent> {
        AsyncStream { out in let t = Turn(text, nil, out, thinking: false); q.async { self.begin(guess: t) } }
    }
    public func keepGuess() async -> Bool { await withCheckedContinuation { k in q.async { k.resume(returning: self.keep()) } } }
    public func dropGuess() async { await withCheckedContinuation { (k: CheckedContinuation<Void, Never>) in q.async { self.drop(); k.resume() } } }

    /// A clean session once pictures were shown, so that none of them goes out again with a later task. The new one gets warm while nobody waits.
    public func forgetPictures() async {
        local.forgetPictures()
        await withCheckedContinuation { (k: CheckedContinuation<Void, Never>) in q.async {
            if self.turn == nil, self.waiting == nil, self.showed, let s = self.active { if s.draining { self.wipe = true } else { self.renew(s) } }      // one that is winding down still tells what it cost
            k.resume()
        } }
    }

    private func renew(_ s: ClaudeSession) { showed = false; wipe = false; retire(s); keepWarm() }

    /// What interrupted and failed turns cost, once the process has wound down. Asked for before stop, so the money is still counted.
    public func lateCost() async -> Double {
        for _ in 0..<160 where q.sync(execute: { active?.draining ?? false || !dropped.isEmpty }) { try? await Task.sleep(nanoseconds: 25_000_000) }
        return q.sync { defer { owed = 0 }; return owed }
    }

    /// Milliseconds the last interrupted process took to wind down. For diagnostics.
    public var lastSettleMs: Double { q.sync { settle } }
    private var settle = 0.0
    /// The one that has the turn under way, or the last one.
    public var session: Int { LocalModels.shared.model == nil ? q.sync { active?.number ?? 0 } : local.session }
    private var opened = 0
    var warmed: Int { q.sync { warmCount } }
    /// Every message sent to a model, warm ups and guesses included. For the benchmark.
    var sent: Int { q.sync { sentCount } }
    private var sentCount = 0
    private var warmCount = 0
    var processCount: Int { q.sync { [active, spare, guessSession].compactMap { $0 }.count } }

    // MARK: On q

    private func begin(_ t: Turn) {
        if turn != nil || waiting != nil { release("replaced by a newer turn") }
        guard instructions != nil else { return t.fail("not started") }
        if active?.isDead ?? true { active = spare; spare = nil }
        if active == nil { crashes = 0; active = spawn() }
        guard let s = active else { return t.fail(blocked?.rawValue ?? "Claude Code is not installed") }
        if s.warming, !s.draining { s.interrupt() }        // a real request never waits for a warm up
        if s.draining {
            // Normally over in about 20 ms, and the same process keeps its connection. If not, move to the spare.
            waiting = t
            q.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                guard let self, self.waiting === t, s.draining, let fresh = self.spare, !fresh.isDead else { return }
                self.active = fresh; self.spare = s; self.waiting = nil; self.begin(t)
            }
            return
        }
        turn = t; t.session = s
        if t.picture != nil { showed = true }
        s.think(t.thinking); sentCount += 1; s.send(t.text, t.picture)
        watch(t)
    }

    // MARK: A guess, on q. It takes the spare process, so the real session never sees it.
    private func begin(guess t: Turn) {
        drop(another: true)
        guard instructions != nil, config.keepSpare else { return t.fail("no session for a guess") }
        if let old = spare, old.isDead || old.draining { retire(old) }
        if spare == nil { spare = spawn() }
        guard let s = spare else { return t.fail("no session for a guess") }
        spare = nil; guessSession = s; guessing = t
        s.whenReady(timeout: 10) { [weak self, weak s] ok in
            guard let self, let s, self.guessing === t, self.guessSession === s else { return }
            if ok { self.send(guess: t, s) } else { self.drop() }
        }
        keepWarm(answered: false)        // for a second guess. When this one is right, the old session is the next spare and no warm up is paid
    }
    private func send(guess t: Turn, _ s: ClaudeSession) {
        if s.warming { s.interrupt(); return }       // `settled` sends it
        t.session = s; s.think(t.thinking); sentCount += 1; s.send(t.text)
    }
    private func keep() -> Bool {
        guard turn == nil, waiting == nil, let t = guessing, let s = guessSession, t.session === s, !s.isDead else { drop(); return false }
        let old = active
        active = s; guessing = nil; guessSession = nil
        if let old, !old.isDead { if let fresh = spare { retire(fresh) }; spare = old }
        if t.cost == nil { turn = t; watch(t) } else { keepWarm() }
        return true
    }
    /// With another guess right behind it the spare is about to be used, and a warm up would only stand in its way.
    private func drop(another: Bool = false) {
        guard let t = guessing else { return }
        let s = guessSession; guessing = nil; guessSession = nil; t.fail("dropped")
        defer { if !another { keepWarm(); warmWhenReady(spare) } }
        guard let s, !s.isDead else { return }
        if let c = t.cost { owed += c; retire(s) }
        else if t.session == nil, !s.draining, spare == nil { spare = s }       // it never heard the guess
        else { dropped.append(s); s.interrupt() }
    }

    static let warmUp = "<request>warm up: reply done|ready</request>"
    /// The first answer of a new process takes about half a second longer. It is paid here, while nobody waits.
    private func warm(_ s: ClaudeSession) {
        guard config.warmTurn, !s.isDead, !s.draining, !s.warming, s === active || s === spare, turn?.session !== s, waiting == nil || s !== active else { return }
        s.warming = true; warmCount += 1; sentCount += 1; s.send(Self.warmUp)              // no Turn belongs to it, so its text goes nowhere and its cost is owed
    }

    private func release(_ why: String) {
        if let w = waiting { waiting = nil; w.fail(why) }
        guard let t = turn else { return }
        turn = nil; t.fail(why)
        guard let s = t.session, !s.isDead else { return }
        s.interrupt()
    }

    private func watch(_ t: Turn) {
        q.asyncAfter(deadline: .now() + 2) { [weak self, weak t] in
            guard let self, let t, self.turn === t else { return }
            if let s = t.session, nowMs() - max(s.lastOutput, t.t0) > self.config.silenceLimit * 1000 {
                self.turn = nil; t.fail("Claude did not answer in time"); self.retire(s); self.keepWarm()
            } else { self.watch(t) }
        }
    }

    private func spawn() -> ClaudeSession? {
        guard let instructions, LocalModels.shared.model == nil else { return nil }      // with an open model nothing is sent to Claude, not even a warm up
        blocked = nil; let go: (bin: String, environment: [String: String])
        switch config.access.launch(config.executable) { case .success(let g): go = g; case .failure(let b): if config.access.ownKey { blocked = b.why }; return nil }
        let s = ClaudeSession(queue: q); opened += 1; s.number = opened
        s.onSearch = { [weak self, weak s] x in if let s, let t = self?.owner(s) { t.out.yield(.searching(x)) } }
        s.onText = { [weak self, weak s] x in if let s, let t = self?.owner(s) { t.out.yield(.text(x)) } }
        s.onResult = { [weak self, weak s] cost, tokens, error in if let self, let s { self.result(s, cost, tokens, error) } }
        s.onSettled = { [weak self, weak s] ms in if let self, let s { self.settled(s, ms) } }
        s.onExit = { [weak self, weak s] in if let self, let s { self.exited(s) } }
        do { try s.launch(go.bin, Self.arguments(config, Self.fitted(instructions, go.bin)), go.environment) } catch { return nil }
        return s
    }

    private func owner(_ s: ClaudeSession) -> Turn? { turn?.session === s ? turn : guessing?.session === s ? guessing : nil }
    private func result(_ s: ClaudeSession, _ cost: Double, _ tokens: Int, _ error: String?) {
        if let g = guessing, g.session === s {
            if let error { owed += cost; guessing = nil; guessSession = nil; g.fail(error); retire(s); keepWarm() }
            else { g.cost = cost; g.out.yield(.finished(costUSD: cost, milliseconds: nowMs() - g.t0)); g.out.finish() }
            return
        }
        guard let t = turn, t.session === s else { owed += cost; return }
        turn = nil
        if let error { owed += cost; t.fail(error) } else {
            crashes = 0
            let c = cost + owed; owed = 0
            t.out.yield(.finished(costUSD: c, milliseconds: nowMs() - t.t0)); t.out.finish()
        }
        if tokens > config.contextLimit { retire(s) }
        keepWarm()
    }

    private func settled(_ s: ClaudeSession, _ ms: Double) {
        if let i = dropped.firstIndex(where: { $0 === s }) { dropped.remove(at: i); s.onExit = {}; s.close(); return }
        if guessSession === s { if let g = guessing, g.session == nil { send(guess: g, s) }; return }
        settle = ms
        let mine = active === s
        if spare === s { retire(s); showed = false; wipe = false }        // the spare took over, start a clean one
        if wipe, mine { renew(s) }
        if let w = waiting, mine { waiting = nil; begin(w) }
        keepWarm()
    }

    private func exited(_ s: ClaudeSession) {
        if active === s { active = nil }
        if spare === s { spare = nil }
        if dropped.contains(where: { $0 === s }) { dropped.removeAll { $0 === s }; return }
        if guessSession === s { guessSession = nil; if let g = guessing { guessing = nil; g.fail("Claude Code stopped unexpectedly") } }
        crashes += 1
        if let t = turn, t.session === s { turn = nil; t.fail("Claude Code stopped unexpectedly") }
        if let w = waiting, active == nil { waiting = nil; crashes = 0; begin(w) }
        keepWarm()
    }

    private func keepWarm(answered: Bool = true) {
        guard instructions != nil, crashes < 3 else { return }   // a broken install must not respawn for ever
        if active == nil {
            if let s = spare { active = s; spare = nil } else { active = spawn(); warmWhenReady(active) }
        }
        guard config.keepSpare, spare == nil else { return }
        let g = generation
        q.asyncAfter(deadline: .now() + 0.4) { [weak self] in   // let the current work have the CPU first
            guard let self, self.generation == g, self.instructions != nil, self.spare == nil, self.crashes < 3 else { return }
            self.spare = self.spawn(); if answered || self.guessing == nil { self.warmWhenReady(self.spare) }
        }
    }
    private func warmWhenReady(_ s: ClaudeSession?) {
        s?.whenReady(timeout: 20) { [weak self, weak s] ok in if ok, let self, let s, !s.used { self.warm(s) } }
    }
    private func retire(_ s: ClaudeSession) { if active === s { active = nil }; if spare === s { spare = nil }; s.onExit = {}; s.close() }
    private func retireAll() { guessing?.fail("stopped"); guessing = nil; ([active, spare, guessSession] + dropped).forEach { $0?.onExit = {}; $0?.close() }; active = nil; spare = nil; guessSession = nil; dropped = [] }

    // MARK: Launching

    /// Claude Code 2.1.275 and later stores what is above the seam on its own. An older one, or one whose version cannot be told from its place, gets the plain text.
    static func fitted(_ rules: String, _ bin: String) -> String { rules.contains(Prompts.seam) && !knowsSeam(bin) ? rules.replacingOccurrences(of: Prompts.seam, with: "") : rules }
    static func knowsSeam(_ bin: String) -> Bool {
        let real = URL(fileURLWithPath: bin).resolvingSymlinksInPath().pathComponents
        guard let v = real.last(where: { $0.range(of: "^\\d+\\.\\d+\\.\\d+$", options: .regularExpression) != nil }) else { return false }
        return v.compare("2.1.275", options: .numeric) != .orderedAscending
    }
    static func arguments(_ c: Config, _ instructions: String) -> [String] {
        ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
         "--model", c.model, "--effort", c.effort, "--system-prompt", instructions, "--tools", c.tools, "--strict-mcp-config",
         "--setting-sources", "", "--disable-slash-commands", "--no-session-persistence"] + (c.tools.isEmpty ? [] : ["--allowedTools", c.tools])
    }
    static let allowedEnvironment: Set<String> = ["HOME", "PATH", "USER", "LOGNAME", "LANG", "TMPDIR", "SHELL"]
    static func environment(_ e: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] { e.filter { allowedEnvironment.contains($0.key) } }
    static func findBinary() -> String? {
        [NSHomeDirectory() + "/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}

/// One process. Only touched on the provider's queue, apart from the writer.
final class ClaudeSession {
    var onText: (String) -> Void = { _ in }, onSearch: (String) -> Void = { _ in }, onResult: (Double, Int, String?) -> Void = { _, _, _ in }
    var onSettled: (Double) -> Void = { _ in }, onExit: () -> Void = {}
    private(set) var isDead = false, draining = false, used = false, lastOutput = nowMs()
    var warming = false, number = 0
    private let q: DispatchQueue, writer = DispatchQueue(label: "glide.claude.write", qos: .userInteractive)
    private let proc = Process(), input = Pipe(), output = Pipe()
    private var parser = StreamParser(), meter = CostMeter()
    private var ready = false, readyWaiters: [(Bool) -> Void] = [], interruptedAt = 0.0

    init(queue: DispatchQueue) { q = queue }

    func launch(_ bin: String, _ args: [String], _ environment: [String: String]) throws {
        // An empty private folder, so no project files are ever in reach.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("glide-claude")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        proc.executableURL = URL(fileURLWithPath: bin); proc.arguments = args
        proc.currentDirectoryURL = dir; proc.environment = environment
        proc.standardInput = input; proc.standardOutput = output; proc.standardError = FileHandle.nullDevice
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)   // a dead child must not kill the app
        output.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil }
            self?.q.async { d.isEmpty ? self?.died() : self?.feed(d) }
        }
        proc.terminationHandler = { [weak self] _ in self?.q.asyncAfter(deadline: .now() + 0.2) { self?.died() } }
        try proc.run()
        write(["type": "control_request", "request_id": "init", "request": ["subtype": "initialize"]])   // free, no model call
    }
    func whenReady(timeout: Double, _ f: @escaping (Bool) -> Void) {
        if ready || isDead { return f(ready) }
        readyWaiters.append(f)
        q.asyncAfter(deadline: .now() + timeout) { [weak self] in self?.announce(false) }
    }
    private func announce(_ ok: Bool) { let w = readyWaiters; readyWaiters = []; w.forEach { $0(ok) } }

    func send(_ text: String, _ picture: Sight? = nil) {
        used = true
        write(["type": "user", "message": ["role": "user", "content": Self.content(Shield.shared.clean(text), picture)], "parent_tool_use_id": NSNull()])
    }
    /// The picture comes first, as the documentation of Claude advises. It goes down the pipe and nowhere else.
    static func content(_ text: String, _ p: Sight?) -> Any {
        guard let p else { return text }
        return [["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": p.jpeg.base64EncodedString()]], ["type": "text", "text": text]]
    }
    private var thinks = true
    /// Long thought before the first line costs a second or more. Asked for per turn, at no cost of its own.
    func think(_ on: Bool) {
        guard on != thinks else { return }
        thinks = on
        write(["type": "control_request", "request_id": "think", "request": ["subtype": "set_max_thinking_tokens", "max_thinking_tokens": on ? NSNull() : 0] as [String: Any]])
    }
    func interrupt() {
        guard !draining, !isDead else { return }
        draining = true; interruptedAt = nowMs()
        write(["type": "control_request", "request_id": UUID().uuidString, "request": ["subtype": "interrupt"]])
        q.asyncAfter(deadline: .now() + 3) { [weak self] in if let self, self.draining, !self.isDead { self.close(); self.died() } }
    }
    func close() {
        if proc.isRunning { proc.terminate() }
        let h = input.fileHandleForWriting
        writer.async { try? h.close() }     // after any write still in flight
    }
    private func feed(_ d: Data) {
        lastOutput = nowMs()
        for e in parser.feed(d) {
            switch e {
            case .text(let t): if !draining { onText(t) }
            case .searching(let s): if !draining { onSearch(s) }
            case .control(let id, let ok): if id == "init" { ready = ok; announce(ok) }
            case .result(let total, let tokens, let error):
                warming = false
                onResult(meter.turn(total: total), tokens, error)
                if draining { draining = false; onSettled(nowMs() - interruptedAt) }
            }
        }
    }
    private func died() {
        guard !isDead else { return }
        isDead = true; draining = false; output.fileHandleForReading.readabilityHandler = nil
        announce(false); onExit()
    }
    private func write(_ m: [String: Any]) {
        guard var d = try? JSONSerialization.data(withJSONObject: m) else { return }
        d.append(10)
        let h = input.fileHandleForWriting
        writer.async { try? h.write(contentsOf: d) }
    }
}
