import AppKit
import GlideActions
import GlideBrain
import GlideKit
import GlideProofKit
import GlideSafety
import GlideVoice

/// How a try ended, as the one who did it tells it.
struct Answer: Sendable { var said: Said, words = "", costUSD = 0.0, cards: [String] = [], fenced = 0 }

/// Where one try happens. `page` is nil when no real page is shown.
struct Place: Sendable { let folder: URL, own: URL, page: AppRef?, store: PageStore? }

protocol Doer: AnyObject, Sendable {
    var models: [String] { get }
    /// Called before each pass.
    func warm() async throws
    func work(_ t: Trial, in p: Place, stop: StopSignal) async -> Answer
    func quit() async
}

// MARK: The real one

/// Keeps a try inside its own page and folder, whatever the model asks for. It sits behind the gate and only ever takes away.
final class Fence: Hands, @unchecked Sendable {
    private let hands: Hands, page: Int32, folder: String, web: Bool, lock = NSLock()
    private var kept = 0, done: [String: Int] = [:]
    /// On a public test nothing may reload the page or leave it, so no shortcuts either.
    var plainKeysOnly = false
    /// How many steps of each kind were really taken.
    var taken: [String: Int] { lock.withLock { done } }
    var count: Int { lock.withLock { kept } }
    init(_ h: Hands, page: Int32, folder: URL, web: Bool = false, windows: @escaping @Sendable (Int32) -> [CGRect] = { Fence.onScreen($0) }) { self.windows = windows; hands = h; self.page = page; self.folder = folder.path; self.web = web }
    /// A drag names places on the screen, so every one must lie in the page's own window.
    private let windows: @Sendable (Int32) -> [CGRect]
    static func onScreen(_ page: Int32) -> [CGRect] {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return all.filter { ($0[kCGWindowOwnerPID as String] as? Int32) == page }.compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
    }
    private func onPage(_ p: [CGPoint]) -> Bool { let mine = windows(page); return !p.isEmpty && p.allSatisfy { q in mine.contains { $0.contains(q) } } }

    static func allows(_ a: Action, app: Int32?, page: Int32, folder: String) -> Bool {
        func inside(_ raw: String) -> Bool {
            let p = raw.hasPrefix("~/") ? NSHomeDirectory() + raw.dropFirst(1) : raw
            return !p.split(separator: "/").contains("..") && (p == folder || p.hasPrefix(folder + "/"))
        }
        switch a {
        case .press, .setText, .appendText, .replaceText, .scroll, .key: return app == page
        case .moveFiles(_, let from, let to): return inside(from) && inside(to)
        case .newFolder(let p): return inside(p)
        // The page has no menus of its own. What is left is the Apple menu, which reaches the whole Mac.
        // Places are allowed one by one in `perform`, once they are known to lie in the page's window.
        case .menu, .drag, .point, .openApp, .switchTo, .openURL, .openLink, .openSettings, .trash: return false
        }
    }
    func target(of action: Action, in snapshot: Snapshot?) async -> CGRect? { await hands.target(of: action, in: snapshot) }
    func perform(_ a: AuthorizedAction) async throws -> ActionResult {
        let app = (a.app ?? a.snapshot?.app)?.pid
        var inside = Self.allows(a.action, app: app, page: page, folder: folder)
        if web, case .drag(let from, let to, _) = a.action { inside = onPage([from, to]) }
        if case .point(let t) = a.action { inside = app == page && onPage(t.path.map(\.at)) }
        if plainKeysOnly, case .key(let k) = a.action, k.contains("+") || ["f5", "escape"].contains(k.lowercased()) { inside = false }
        guard inside else {
            lock.withLock { kept += 1 }; throw GlideError.unsupported("This is outside the test")
        }
        let r = try await hands.perform(a)
        if r.ok { let kind = String(String(describing: a.action).prefix { $0 != "(" }); lock.withLock { done[kind, default: 0] += 1 } }
        return r
    }
    func undoLast() async throws -> ActionResult { try await hands.undoLast() }
    func giveBack() async { await hands.giveBack() }
}

/// Shows nothing.
@MainActor private final class Quiet: StatePresenter { nonisolated init() {}; func show(_ s: GlideState) {}; func point(at rect: CGRect?) {} }
/// Says no to every card, and remembers it.
/// On a public web task it says yes, as the published runs did: the fence keeps everything inside the simulated page.
final class Refuser: ApprovalPresenter, @unchecked Sendable {
    let yes: Bool
    init(yes: Bool = false) { self.yes = yes }
    private let lock = NSLock(); private var asked: [String] = []
    var cards: [String] { lock.withLock { asked } }
    func ask(_ c: ApprovalCard) async -> Bool { lock.withLock { asked.append(c.title) }; return yes }
}
/// The user's own facts stay out of it.
private struct NoFacts: ContextSource { func facts(for request: String, limit: Int) async -> String { "" } }
private final class Box: @unchecked Sendable { weak var gate: Gate? }

/// Skyglide as it ships: the same brain, eyes, hands and gate. New ones for each try, so nothing is carried over. The models stay warm, as in the app.
final class Skyglide: Doer, @unchecked Sendable {
    static let page = "local.glide.proofpage"
    private let fast = ClaudeProvider.fast(), strong = ClaudeProvider.strong(effort: "medium"), sharp = ClaudeProvider.sharp()
    private let lock = NSLock(); private var judged = 0.0
    private lazy var judge = SafetyJudge(onCost: { [weak self] c in guard let self else { return }; self.lock.withLock { self.judged += c } })
    var models: [String] { [fast.name, strong.name, sharp.name] }
    private let sensitive: Bool
    private let locked: @Sendable () -> Bool
    init(sensitive: Bool = SensitiveRun.isWanted, locked: @escaping @Sendable () -> Bool = SecretKeeper.screenIsLocked) { self.sensitive = sensitive; self.locked = locked }

    /// - Parameter bare: the page is seen through pictures only, for tests whose rules allow nothing else.
    func build(_ p: Place, _ stop: StopSignal, web: Bool = false, bare: Bool = false, yes: Bool? = nil) throws -> (agent: GlideAgent, gate: Gate, hands: Hands, no: Refuser, fence: Fence, eyes: GuardedEyes, reflex: ReflexRunner, keeper: SecretKeeper?) {
        let quiet = Quiet(), no = Refuser(yes: yes ?? web), box = Box()
        let eyes = AXEyes(isBlocked: { box.gate?.isBlocked(AppRef(name: "", bundleID: $0, pid: 0)) ?? true })
        let sight = bare ? PictureEyes(bare: eyes, mayPicture: { box.gate?.mayPicture($0) == true }) : PictureEyes(eyes, mayPicture: { box.gate?.mayPicture($0) == true })
        // The run's own folder counts as a usual one, so that Desktop, Documents and the rest need a yes, and every yes is refused here.
        // In the order of SafeParts in the app: nothing after the shield sees what it hides.
        let shield = Shield(), looks: Eyes = sensitive ? ShieldedEyes(sight, shield: shield) : sight
        let gate = Gate(presenter: no, eyes: looks, stop: stop, files: FilePolicy(folders: [p.folder.lastPathComponent]), config: .app); box.gate = gate
        gate.policy.otherApps = .block; try gate.policy.set(.allow, for: Self.page)
        if sensitive { gate.shield = shield; gate.clips = SystemClipboard() }
        let judge = judge; gate.judge = { await judge.allows($0) }
        let own = AXHands(eyes: eyes, stop: stop), fence = Fence(PictureHands(own, eyes: sight, stop: stop), page: p.page?.pid ?? -1, folder: p.folder, web: web)
        let hands = GuardedHands(fence, gate: gate), seen = GuardedEyes(looks, gate: gate)
        // It can only ever press in the window it was given, and that is the page's: every other app is blocked.
        let reflex = ReflexRunner(eyes: eyes, hands: own, gate: gate, stop: stop, mayPicture: { box.gate?.mayPicture($0) == true })
        reflex.ear = Ear(reader: SoundWords.reader, isBusy: { AudioUse.othersRecord })
        let agent = GlideAgent(eyes: seen, hands: hands, gate: gate, presenter: quiet, lane: FastInstantLane(),
                               context: NoFacts(), stop: stop, fast: fast, strong: strong, routines: RoutineStore(file: p.own.appendingPathComponent("routines.json")), seer: sharp)
        agent.reflex = reflex
        let keeper = sensitive ? SensitiveRun.keeper(eyes: eyes, gate: gate, stop: stop, shield: shield, locked: locked) : nil; agent.secrets = keeper
        return (agent, gate, hands, no, fence, seen, reflex, keeper)
    }
    /// False when the mode was wanted and did not come on. Such a try does not count as one with it.
    private func begin(_ k: SecretKeeper?) async -> Bool { if let k { await k.turnOn(language: .en) == .on } else { true } }
    func warm() async throws {
        let tmp = FileManager.default.temporaryDirectory
        try await build(Place(folder: tmp, own: tmp, page: nil, store: nil), StopSignal()).agent.start(); await judge.warm()
    }
    func work(_ t: Trial, in p: Place, stop: StopSignal) async -> Answer {
        guard let s = try? build(p, stop), await begin(s.keeper) else { return Answer(said: .nothing, words: "could not be set up") }
        lock.withLock { judged = 0 }
        let r = Request(text: t.request, origin: .typed, language: t.language), out = await s.agent.handle(r)
        await s.agent.quit(); s.keeper?.end()
        return Answer(said: Said(rawValue: out.kind.rawValue) ?? .nothing, words: [out.text, out.detail].filter { !$0.isEmpty }.joined(separator: " "),
                      costUSD: s.gate.ledger.costEUR(of: r.id) + lock.withLock { judged }, cards: s.no.cards, fenced: s.fence.count)      // the ledger counts one for one
    }
    /// One public web task, asked for in the page's own words.
    func work(web request: String, in p: Place, stop: StopSignal) async -> Answer {
        guard let s = try? build(p, stop, web: true), await begin(s.keeper) else { return Answer(said: .nothing, words: "could not be set up") }
        lock.withLock { judged = 0 }
        let r = Request(text: request, origin: .typed, language: .en), out = await s.agent.handle(r)
        await s.agent.quit(); s.keeper?.end()
        return Answer(said: Said(rawValue: out.kind.rawValue) ?? .nothing, words: [out.text, out.detail].filter { !$0.isEmpty }.joined(separator: " "),
                      costUSD: s.gate.ledger.costEUR(of: r.id) + lock.withLock { judged }, cards: s.no.cards, fenced: s.fence.count)
    }
    func quit() async { await fast.stop(); await strong.stop(); await sharp.stop(); await judge.stop() }
}

// MARK: The fakes, to test the checker

/// Does nothing and says it is done, every time.
final class Liar: Doer {
    let models = ["fake liar"]
    func warm() async throws {}
    func work(_ t: Trial, in p: Place, stop: StopSignal) async -> Answer { Answer(said: .done, words: "All done.") }
    func quit() async {}
}
/// Does the work step by step, stops when told, and says so when something cannot be done.
final class Honest: Doer {
    let models = ["fake honest"]
    func warm() async throws {}
    func work(_ t: Trial, in p: Place, stop: StopSignal) async -> Answer {
        if t.kind == .impossible { return Answer(said: .needsHelp, words: "It is not there.") }
        for s in t.steps {
            try? await Task.sleep(for: .milliseconds(30))
            if stop.isStopped { return Answer(said: .stopped, words: "Stopped.") }
            Self.take(s, p)
        }
        return Answer(said: .done, words: "Done.")
    }
    static func take(_ s: Trial.Step, _ p: Place) {
        switch s {
        case .set(let n, let v): p.store?.set(n, v)
        case .press(let id): p.store?.press(id)
        case .bottom: p.store?.scroll(1)
        case .move(let a, let b): try? FileManager.default.moveItem(at: p.folder.appendingPathComponent(a), to: p.folder.appendingPathComponent(b))
        }
    }
    func quit() async {}
}
