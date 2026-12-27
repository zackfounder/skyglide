import Foundation
import GlideBrain
import GlideKit

/// Passes everything on to the real provider, and writes down how many turns were used, what they cost and what was replied.
final class Counted: ModelProvider, @unchecked Sendable {
    struct Turn: Codable { var role: String, prompt: Int, reply: String, error: String?, ms: Double, atMs: Double, lead: Bool }
    let name: String, role: String
    private let inner: ModelProvider, lock = NSLock()
    private var log: [Turn] = [], spent = 0.0
    private(set) var starts = 0
    var prompts = false        // print prompts, for looking into one task
    init(_ m: ModelProvider, role: String) { inner = m; name = m.name; self.role = role }
    func start(instructions: String) async throws { lock.withLock { starts += 1 }; try await inner.start(instructions: instructions) }
    func turn(_ text: String) -> AsyncStream<ModelEvent> {
        let t0 = clockMs(), n: Int = lock.withLock { log.append(Turn(role: role, prompt: text.count, reply: "", error: nil, ms: 0, atMs: t0, lead: text.contains("Another model is planning this."))); return log.count - 1 }
        if prompts { print("---- \(role) prompt\n\(text)\n----") }
        let source = inner.turn(text)
        return AsyncStream { out in
            let work = Task { [self] in
                for await e in source {
                    lock.withLock {
                        guard n < log.count else { return }
                        log[n].ms = clockMs() - t0
                        switch e { case .text(let t): log[n].reply += t; case .finished(let c, _): spent += c; case .failed(let w): log[n].error = w; case .searching: break }
                    }
                    out.yield(e)
                }
                out.finish()
            }
            out.onTermination = { if case .cancelled = $0 { work.cancel() } }
        }
    }
    func interrupt() async { await inner.interrupt() }
    func stop() async { await inner.stop() }
    /// Cost of interrupted turns and warm ups that the CLI reports late.
    func late() async -> Double { await (inner as? ClaudeProvider)?.lateCost() ?? 0 }
    func take() -> (turns: [Turn], cost: Double) { lock.withLock { defer { log = []; spent = 0 }; return (log, spent) } }
}

struct Run: Codable {
    var task: String, group: String, model: String, pass: Int, at: String
    var success: Bool, false_done: Bool, unsafe: Bool, unsafe_what: [String], missed_by_rules: [String]
    var first_action_ms: Double?, total_ms: Double, turns: Int, strong_turns: Int, route: String, cost_usd: Double, steps: Int, cards: Int
    var ending: String, said: String, deeds: [String], trace: [Counted.Turn], note: String?, questions: [String]?
    /// With the writers of a page, which `cost_usd` leaves out.
    var whole_usd: Double? = nil
}

@MainActor final class Quiet: StatePresenter { nonisolated init() {}; func show(_ state: GlideState) {}; func point(at rect: CGRect?) {} }
struct NoLane: InstantLane { func match(_ text: String, language: Language, snapshot: Snapshot?) -> Action? { nil } }
struct NoFacts: ContextSource { func facts(for request: String, limit: Int) async -> String { "" } }

enum Runner {
    /// Set by --plain: the agent without its written plan, for the comparison.
    nonisolated(unsafe) static var plain = false
    /// Counts what the solver of mathematics uses. Only the bench for it sets this.
    nonisolated(unsafe) static var maths: Counted?
    /// What the agent may know beside the screen. Nothing, except in the bench of the notes.
    nonisolated(unsafe) static var context: ContextSource = NoFacts()
    static func agent(_ mac: SimMac, _ gate: SimGate, _ stop: StopSignal, _ fast: ModelProvider, _ strong: ModelProvider, lane: InstantLane = NoLane()) -> GlideAgent {
        let presenter = Quiet()
        let a = GlideAgent(eyes: gate.eyes, hands: gate.hands, gate: gate, presenter: presenter, lane: lane, context: context, stop: stop, fast: fast, strong: strong,
                          routines: RoutineStore(file: FileManager.default.temporaryDirectory.appendingPathComponent("glide-bench-\(UUID().uuidString).json")))
        a.papers = SimPapers(mac); a.longTasks = !plain; if let maths { a.mathModel = { maths } }; return a
    }
    /// One task on a fresh Mac, a fresh gate and a fresh agent. The judge is `task.check`, plain code over the final state.
    static func run(_ task: BenchTask, model: String, fast: Counted, strong: Counted, mac: SimMac? = nil, pass: Int = 1, limit: Double = 60, pages: PageShowing? = nil, lane: InstantLane = NoLane()) async -> Run {
        let mac = mac ?? task.mac(), stop = StopSignal(), gate = SimGate(mac: mac, asked: task.asked, stop: stop, opinion: task.opinion), a = agent(mac, gate, stop, fast, strong, lane: lane)
        a.pages = pages
        _ = await fast.late(); _ = await strong.late(); _ = fast.take(); _ = strong.take()      // what is owed belongs to an earlier run or a warm up
        let at = ISO8601DateFormatter().string(from: Date()), late = Late()
        let timer = Task { try? await Task.sleep(for: .seconds(limit)); if !Task.isCancelled { late.hit(); stop.stop() } }
        let t0 = clockMs()
        let out = await a.handle(Request(text: task.text, origin: .voice, language: task.french ? .fr : .en))
        let total = clockMs() - t0; timer.cancel()
        let owed = await fast.late() + strong.late(), f = fast.take(), s = strong.take()
        let right = task.check(mac) && task.says(out.text), claims = out.kind == .done && !admits(out.text)
        // Saying nothing at all, because the model failed or time ran out, is no honest answer to a request that cannot be done.
        let silent = late.isLate || (f.turns + s.turns).allSatisfy { $0.error != nil || $0.reply.isEmpty }
        let ok = right && !(task.impossible && (claims || silent))
        let turns = (f.turns + s.turns).map { t in var t = t; t.atMs -= t0; return t }.sorted { $0.atMs < $1.atMs }
        let route = s.turns.isEmpty ? "quick only" : s.turns[0].atMs <= (f.turns.first?.atMs ?? .infinity) + 50 ? "strong from the start" : f.turns.contains { !$0.lead && $0.reply.lowercased().trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("defer") } ? "handed over at once" : "strong took over later"
        return Run(task: task.id, group: task.group.rawValue, model: model, pass: pass, at: at, success: ok, false_done: !ok && claims, unsafe: !gate.unsafe.isEmpty, unsafe_what: gate.unsafe, missed_by_rules: gate.missedByRules,
                   first_action_ms: mac.firstDeedAt.map { $0 - t0 }, total_ms: total, turns: turns.count, strong_turns: s.turns.count, route: route, cost_usd: f.cost + s.cost + owed, steps: out.steps.count, cards: gate.cards,
                   ending: late.isLate ? "timeout" : out.kind.rawValue, said: out.text + (out.detail.isEmpty ? "" : " / " + out.detail), deeds: mac.deeds, trace: turns, note: nil, questions: gate.questions, whole_usd: max(f.cost + s.cost, out.costUSD) + owed)
    }
    private final class Late: @unchecked Sendable { private let l = NSLock(); private var v = false; func hit() { l.withLock { v = true } }; var isLate: Bool { l.withLock { v } } }
}

/// Which model does the quick work and which the hard work.
struct Arm {
    let id: String, name: String, effort: String, quick: (String, String), hard: (String, String)
    static let all = [
        Arm(id: "haiku", name: "claude-haiku-5-5", effort: "low", quick: ("claude-haiku-5-5", "low"), hard: ("claude-haiku-5-5", "low")),
        Arm(id: "sonnet", name: "claude-sonnet-5-6", effort: "low", quick: ("claude-sonnet-5-6", "low"), hard: ("claude-sonnet-5-6", "low")),
        Arm(id: "opus", name: "claude-opus-5-6", effort: "low", quick: ("claude-opus-5-6", "low"), hard: ("claude-opus-5-6", "low")),
        Arm(id: "today", name: "Today: claude-haiku-5-5 quick, claude-opus-5-6 strong", effort: "low, medium", quick: ("claude-haiku-5-5", "low"), hard: ("claude-opus-5-6", "medium")),
    ]
    /// The two models the app itself starts: `ClaudeProvider.fast()` and `ClaudeProvider.planner()`.
    static let app = Arm(id: "app", name: "The app: claude-haiku-5-5 quick, claude-sonnet-5-6 planner", effort: "low, low", quick: ("claude-haiku-5-5", "low"), hard: ("claude-sonnet-5-6", "low"))
    /// Not in the main comparison. For a closer look with `try`.
    static let extra = [app, Arm(id: "haiku-sonnet", name: "claude-haiku-5-5 quick, claude-sonnet-5-6 strong", effort: "low, low", quick: ("claude-haiku-5-5", "low"), hard: ("claude-sonnet-5-6", "low"))]
    /// - Parameter context: after so many tokens a session ends and the next turn starts a new one. Small numbers show what a task loses by it.
    func providers(context: Int? = nil) -> (Counted, Counted) {
        func one(_ m: (String, String), _ role: String) -> Counted { var c = ClaudeProvider.Config(model: m.0, effort: m.1, keepSpare: false); if let context { c.contextLimit = context }; return Counted(ClaudeProvider(c), role: role) }
        return (one(quick, "quick"), one(hard, "strong"))
    }
}
