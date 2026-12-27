import Foundation
@_spi(GlideSafety) import GlideKit
@testable import GlideBrain

/// A model that says exactly what a test tells it to.
final class FakeModel: ModelProvider, @unchecked Sendable {
    enum Reply { case say(String, cost: Double = 0.001), hang(String), fail(String), slow([String], ms: UInt64) }
    let name: String
    private let lock = NSLock(); private var script: [Reply], open: AsyncStream<ModelEvent>.Continuation?
    private(set) var prompts: [String] = [], at: [Double] = [], interrupts = 0
    init(_ n: String, _ s: [Reply] = []) { name = n; script = s }
    func start(instructions: String) async throws {}
    func turn(_ text: String) -> AsyncStream<ModelEvent> {
        AsyncStream { k in
            let r: Reply = lock.withLock { prompts.append(text); at.append(nowMs()); open = k; return script.isEmpty ? .say("defer", cost: 0) : script.removeFirst() }
            switch r {
            case .say(let t, let c):
                for ch in t.split(by: 3) { k.yield(.text(ch)) }     // lines arrive in pieces, as they really do
                k.yield(.finished(costUSD: c, milliseconds: 1)); k.finish()
            case .hang(let t): k.yield(.text(t))
            case .fail(let w): k.yield(.failed(w)); k.finish()
            case .slow(let parts, let ms): Task { for p in parts { try? await Task.sleep(nanoseconds: ms * 1_000_000); k.yield(.text(p)) }; k.yield(.finished(costUSD: 0.001, milliseconds: 1)); k.finish() }
            }
        }
    }
    func interrupt() async { let k = lock.withLock { interrupts += 1; defer { open = nil }; return open }; k?.yield(.failed("interrupted")); k?.finish() }
    func stop() async {}
}
extension String {
    func split(by n: Int) -> [String] { stride(from: 0, to: count, by: n).map { String(dropFirst($0).prefix(n)) } }
}

/// Small apps in memory. Element 1 is a text field, the others are buttons.
final class World: Eyes, Hands, @unchecked Sendable {
    let lock = NSLock()
    var text = ["Letter": "Dear Lea", "Page": "Total 184.50"], opened: Set<String> = ["Letter", "Page"], front = "Letter"
    var performed: [Action] = [], undone = 0, aimed = 0, failing: Set<String> = [], failTimes = Int.max, screenExtra = "", shown = 0, shift = 0, launchMs: UInt64 = 0, neverOpens = false
    var onPerform: (@Sendable (Action) -> Void)?, onLook: (@Sendable () -> Void)?, window: String?, address = "", labels: [Int: String] = [:], gone = 0, menuAt: CGRect?, added: [ScreenElement] = [], web = false, says: String?, answers = false       // `answers`: a press shows on the screen, as it does in a real app
    func ref(_ n: String) -> AppRef { AppRef(name: n, bundleID: "test." + n, pid: Int32(n.count)) }
    func frontApp() async -> AppRef? { ref(front) }
    func app(named n: String) async -> AppRef? { lock.withLock { opened.contains(n) } ? ref(n) : nil }
    func look(at a: AppRef) async throws -> Snapshot {
        onLook?()
        let (v, s, x, title) = lock.withLock { (text[a.name] ?? "", shift, screenExtra, window ?? a.name) }
        func at(_ n: Int) -> CGRect? { CGRect(x: 100 * n, y: 40, width: 80, height: 24) }
        let e = [ScreenElement(id: 1 + s, role: "AXTextArea", label: "Body", value: v), ScreenElement(id: 2 + s, role: "AXButton", label: "Save", frame: at(1)), ScreenElement(id: 3 + s, role: "AXButton", label: "Send", frame: at(2))] + (4..<9).map { ScreenElement(id: $0 + s, role: "AXButton", label: "Tab \($0)", frame: at($0)) }
        let names = lock.withLock { labels }, list = names.isEmpty ? e : e.map { ScreenElement(id: $0.id, role: $0.role, label: names[$0.id] ?? $0.label, value: $0.value, frame: $0.frame) }
        let (more, isWeb) = lock.withLock { (added, web) }
        var out = Snapshot(app: a, window: title, elements: (isWeb ? list.map { ScreenElement(id: $0.id, role: $0.role, label: $0.label, value: $0.value, isWeb: true, frame: $0.frame) } : list) + more, text: "e\(1 + s) textarea \"Body\" = \"\(v)\"\ne\(2 + s) button \"Save\"\ne\(3 + s) button \"Send\"" + x)
        out.address = lock.withLock { address }; return out
    }
    func target(of action: Action, in snapshot: Snapshot?) async -> CGRect? { if case .menu = action, let r = lock.withLock({ menuAt }) { return r }; lock.withLock { aimed += 1 }; return nil }
    func perform(_ a: AuthorizedAction) async throws -> ActionResult {
        if lock.withLock({ gone > 0 ? { gone -= 1; return true }() : false }) { onPerform?(a.action); throw GlideError.notFound("button") }
        let bad: Bool = lock.withLock {
            performed.append(a.action); let n = a.app?.name ?? ""
            if failing.contains(a.action.kind), failTimes > 0 { failTimes -= 1; return true }
            switch a.action {
            case .setText(_, let t): text[n] = t
            case .appendText(_, let t): text[n, default: ""] += t
            case .replaceText(_, let o, let w): text[n] = text[n]?.replacingOccurrences(of: o, with: w)
            case .openApp(let x):
                if neverOpens { break }
                if launchMs == 0 { opened.insert(x) } else { let ms = launchMs; Task { try? await Task.sleep(nanoseconds: ms * 1_000_000); self.lock.withLock { _ = self.opened.insert(x) } } }
            case .press where answers: screenExtra += "\ntext \"Pressed \(performed.count)\""
            default: break
            }
            return false
        }
        onPerform?(a.action)
        return ActionResult(ok: !bad, summary: bad ? "it did not react" : lock.withLock { says } ?? "did \(a.action.kind)", canUndo: true)
    }
    func undoLast() async throws -> ActionResult { lock.withLock { undone += 1 }; return ActionResult(ok: true, summary: "back", canUndo: false) }
}

final class FakeGate: SafetyGate, @unchecked Sendable {
    let lock = NSLock()
    var reviewed: [(Action, Request)] = [], asks: Set<String> = [], userSays = true, approvals = 0, blocked: Set<String> = [], spent = 0.0, limit = 2.0, dry = false
    /// Said once each, in order, in place of a review: the screen moved on.
    var agains: [String] = []
    /// The real gate's limit per minute, with a short minute.
    var perMinute = Int.max, minute = 0.5, times: [Double] = [], tooMany = 0
    var delay: UInt64 = 0, onReview: (@Sendable (Action) -> Void)?
    func review(_ a: Action, app: AppRef?, snapshot: Snapshot?, request: Request) async -> Verdict {
        lock.withLock { reviewed.append((a, request)) }
        onReview?(a)
        let early: Verdict? = lock.withLock {
            let t = nowMs(); times.removeAll { t - $0 >= minute * 1000 }; times.append(t)
            if times.count > perMinute { tooMany += 1; return .refused("Too many actions in a minute. Skyglide paused to be safe.") }
            return agains.isEmpty ? nil : .again(agains.removeFirst())
        }
        if let early { return early }
        if delay > 0 { try? await Task.sleep(nanoseconds: delay * 1_000_000) }
        var ok = false
        if asks.contains(a.kind) { lock.withLock { approvals += 1 }; if !userSays { return .refused("you said no") }; ok = true }
        if dry { return .dryRun(a.kind) }
        return .allowed(AuthorizedAction(action: a, app: app, snapshot: snapshot, requestID: request.id, approvedByUser: ok))
    }
    func isBlocked(_ app: AppRef) -> Bool { blocked.contains(app.name) }
    func record(costUSD: Double, for request: UUID) throws { try lock.withLock { spent += costUSD; if spent > limit { throw GlideError.dailyLimit } } }
    func log(_ line: String, request: UUID) {}
}
@MainActor final class Screen: StatePresenter {
    var states: [GlideState] = [], parties: [(steps: Int, seconds: Double)] = [], marks: [[ScreenMark]] = [], cleared = 0
    nonisolated init() {}
    func show(_ s: GlideState) { states.append(s) }
    func point(at rect: CGRect?) {}
    func mark(_ m: [ScreenMark]) { marks.append(m) }
    func clearMarks() { cleared += 1 }
    func celebrate(steps: Int, seconds: Double) { parties.append((steps, seconds)) }
}
struct NoLane: InstantLane { var f: @Sendable (String) -> Action? = { _ in nil }; func match(_ t: String, language: Language, snapshot: Snapshot?) -> Action? { f(t) } }
struct NoFacts: ContextSource { func facts(for request: String, limit: Int) async -> String { "" } }

struct Rig {
    let world = World(), gate = FakeGate(), screen = Screen(), stop = StopSignal()
    let fast: FakeModel, strong: FakeModel, agent: GlideAgent, dir: URL
    init(fast f: [FakeModel.Reply] = [], strong s: [FakeModel.Reply] = [], lane: NoLane = NoLane()) {
        fast = FakeModel("fast", f); strong = FakeModel("strong", s)
        dir = URL(fileURLWithPath: "/tmp/gl-\(UUID().uuidString.prefix(8))")
        agent = GlideAgent(eyes: world, hands: world, gate: gate, presenter: screen, lane: lane, context: NoFacts(), stop: stop, fast: fast, strong: strong, routines: RoutineStore(file: dir.appendingPathComponent("r.json")))
    }
    func ask(_ t: String, _ o: Origin = .typed) async -> AgentOutcome { await agent.handle(Request(text: t, origin: o)) }
}
/// Waits for something another task does.
func until(_ s: Double = 3, _ f: () -> Bool) async -> Bool {
    let e = nowMs() + s * 1000
    while nowMs() < e { if f() { return true }; try? await Task.sleep(nanoseconds: 3_000_000) }
    return f()
}
