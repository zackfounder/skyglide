import Foundation
import GlideKit

/// Hears a request, acts, looks again, checks, and says what really happened.
/// Every action, from either model or a routine, passes SafetyGate.review, and only what it returns reaches Hands.
public final class GlideAgent: Agent, @unchecked Sendable {
    let eyes: Eyes; private let lane: InstantLane, context: ContextSource
    let gate: SafetyGate, hands: Hands, presenter: StatePresenter, stop: StopSignal, fast: ModelProvider, strong: ModelProvider, seer: ModelProvider?
    public let routines: RoutineStore
    /// The request, how it ended and how many milliseconds it took. Set once, before start.
    public var onFinish: (@Sendable (Request, AgentOutcome, Double) -> Void)?

    /// Stage names and numbers only, never words from the screen or the request. For GlideTry. Set once, before start.
    public var onTrace: (@Sendable (String) -> Void)?
    func trace(_ s: @autoclosure () -> String) { onTrace?(s()) }

    /// Shows illustrated pages. Set once, before start. Without it, answers stay in the pill.
    public weak var pages: PageShowing?
    private weak var pageOf: Job?      // whose page is in the window
    /// The fast loop that presses when something shows up, without a model. Set once, before start.
    public var reflex: (any Reflexes)?
    /// The user's saved passwords and keys, by name. Set once, before start.
    public var secrets: (any SecretKeeping)?
    /// Games and drawings that are one big picture. Nil turns `world|` off.
    public var worlds: (any Worlds)?
    /// True when nothing may be searched on the web.
    public var isPrivate: @Sendable () -> Bool = { false }
    /// Reads files for a long task without opening a window for each. Nil: only what is on the screen is read.
    public var papers: PaperReading?
    /// Where a long task writes down how far it is, in case the app ends in the middle of it.
    public var progress: ProgressKeeping?
    /// False in sensitive mode. Private mode writes nothing down either.
    public var keepsProgress: @Sendable () -> Bool = { true }
    let writer: PageWriter, designer: DesignWriter
    private var deepMaker: (@Sendable () -> ModelProvider)?, deepOn: ModelProvider?      // under the lock
    /// Long tasks keep a written plan outside the conversation. Set once, before start.
    public var longTasks = true
    public static func isLong(_ request: String) -> Bool { Course.isLong(request) }
    public static func isHuge(_ request: String) -> Bool { Course.isHuge(request) }

    let lock = NSLock()
    var current: Job?
    private var previous: Past?
    private var completed: (request: String, steps: [Routine.Step])?
    private var undoable: (count: Int, fromChat: Bool, cut: Bool) = (0, false, false)      // cut: the steps of a task that was interrupted
    private static func undoable(_ job: Job, cut: Bool = true) -> (count: Int, fromChat: Bool, cut: Bool) { (job.did.reversed().prefix { $0.canUndo }.count, job.request.origin.isChat, cut) }
    private var userStoppedAt: Date?, chatIsStopping = false, marksUp = false

    struct Past { var asks: String, lines: [String], ending: String, question: String?, unfinished: Bool; var wants: [String]; let complex: Bool, isChat: Bool, shown: Bool, handsFree: Bool, at: Date; var course: Course?; var late = false; var borrowed: [String] = []; var id = UUID(), recalled = false; var isUnkept = false }
    /// Short summaries of today's tasks. One is used only when the words refer to it.
    let today = DayTasks()
    /// What may stay after a task. Private mode is asked for here as well.
    public var keeping = KeepRule()
    private var remembersTasks: Bool { !isPrivate() && keeping.isOpen() }
    /// Whether something is selected in the app in front. Asked only for words such as "translate this".
    public var hasSelection: @Sendable () -> Bool = { false }
    /// A mode was switched on: what is under way is kept nowhere, also when the mode is off again before it ends.
    public func unkeep() { lock.withLock { current?.isUnkept = true } }
    /// The apps the page in the window is made from. Nil: it must not be kept, as for a chat, with a saved password, or when a mode was on.
    public var pageSource: [String]? {
        lock.withLock { guard let j = pageOf, j === current, remembersTasks, !j.usedSecret, !j.isUnkept, !j.handed, !j.request.origin.isChat else { return nil }; return Array(Set((j.touched + [j.app, j.snapshot?.app].compactMap { $0 }).map(\.bundleID))) }
    }
    /// Newest first, for Settings. None while private or sensitive mode is on.
    public var tasksOfToday: [DayTask] { guard remembersTasks else { return [] }; return lock.withLock { today.tasks.reversed().map { DayTask(id: $0.id, asked: $0.asked, ended: $0.past.ending.split(separator: "\n").first.map { String($0.drop { $0 != ":" }.dropFirst(2)) } ?? "", at: $0.past.at) } } }
    public func forgetTasks() { lock.withLock { today.clear(); if current == nil, previous?.question == nil { previous = nil } } }

    /// No budget: a task goes on while it gets somewhere. These two only end a task that runs away with nobody watching.
    static let maxTurns = 500, maxActs = 2_000, maxMoves = 60_000, maxChecks = 3
    /// The longest a quiet screen is watched, in seconds. The first wait takes a fifth of it, the second half.
    var patience = 10.0
    /// How many milliseconds a web button, Return or a menu item gets to show an effect.
    static let answerWithin = 700.0
    /// The gate allows so many actions a minute. After that a task pauses this many seconds, at most twice.
    var minute = 60.5
    /// How many seconds the task before is remembered. What still waits for the user, with its card on the screen, is remembered much longer.
    var remembers = 300.0
    static let remembersOpen = 6 * 3600.0
    /// How many seconds a screen is watched when the user asked to wait for the end of something.
    var longest = 1800.0
    /// How many seconds the user has to press what is pointed out, before the task ends and leaves the mark.
    var turnOfUser = 120.0
    /// After the user stops everything, chats must wait this long before they may start work again.
    static let quietAfterStop = 30.0

    var solver = MathWriter()
    init(eyes: Eyes, hands: Hands, gate: SafetyGate, presenter: StatePresenter, lane: InstantLane, context: ContextSource,
                stop: StopSignal, fast: ModelProvider, strong: ModelProvider, routines: RoutineStore, seer: ModelProvider? = nil, pageWriter: PageWriter?, designer: DesignWriter = DesignWriter()) {
        writer = pageWriter ?? PageWriter(); self.designer = designer
        self.eyes = eyes; self.hands = hands; self.gate = gate; self.presenter = presenter; self.lane = lane; self.context = context
        self.stop = stop; self.fast = fast; self.strong = strong; self.seer = seer; self.routines = routines
        stop.onStop { [weak self] in
            guard let self else { return }
            self.lock.withLock { self.current?.cancel(); if !self.chatIsStopping { self.userStoppedAt = Date() } }
            Task { await self.clearMarks(); await self.putAway() }
            self.forget()
            let d = self.lock.withLock { self.deepOn }; Task { await d?.interrupt() }
            Task { await self.fast.interrupt() }; Task { await self.strong.interrupt() }; Task { await self.seer?.interrupt() }; Task { await self.writer.interrupt() }; Task { await self.designer.interrupt() }; Task { await self.solver.interrupt() }
        }
    }

    public convenience init(eyes: Eyes, hands: Hands, gate: SafetyGate, presenter: StatePresenter, lane: InstantLane, context: ContextSource,
                            stop: StopSignal, fast: ModelProvider, strong: ModelProvider, routines: RoutineStore, seer: ModelProvider? = nil) {
        self.init(eyes: eyes, hands: hands, gate: gate, presenter: presenter, lane: lane, context: context, stop: stop, fast: fast, strong: strong, routines: routines, seer: seer, pageWriter: nil)
    }

    /// The user asked for something that was answered without this agent: "it" no longer means the design on the page.
    public func talkMovedOn() { designer.leave() }
    public func quit() async { await writer.stop(); await designer.stop(); await solver.quit() }

    /// Call once at launch. Warms the models side by side. Without the one for pictures, the others look at them.
    public func start() async throws {
        async let a: Void = fast.start(instructions: Prompts.fast)
        async let b: Void? = try? strong.start(instructions: Prompts.strong + (longTasks ? Course.rules : ""))      // without it the quick one does everything, and it is tried again with its first turn
        do { try await a } catch { _ = await b; throw error }
        _ = await b
        try? await seer?.start(instructions: Prompts.sharp)      // after the planner, whose stored rules it then uses again instead of storing its own
    }

    // MARK: Agent

    public func run(_ request: Request) async { _ = await handle(request) }

    public func undo() async { await clearMarks(); _ = await undoTask(fromChat: false) }

    private struct Early { let look: Task<Snapshot?, Never>, at: Double }
    private var early: Early?
    /// A look taken while the user speaks is used only when it is younger than this many milliseconds.
    static let freshFor = 1500.0, lookAgainAfter = 500.0

    /// Call it when the talk key goes down (with an empty text) and with every partial transcript. Returns at once and may be called as often as wanted.
    /// It reads the window the request will most likely be about, and the local facts. It never acts, shows nothing,
    /// and sends neither the words nor the screen anywhere: only `run` does that, and `think(ahead:)`, which stays silent in private mode.
    public func prepare(_ partialText: String, language: Language) {
        let asked = nowMs()
        lock.withLock {
            guard current == nil, early.map({ asked - $0.at >= Self.lookAgainAfter }) ?? true else { return }
            let before = early?.look
            // The user is speaking to Skyglide, so looking counts as their own request, as it will a second later.
            early = Early(look: Task(priority: .userInitiated) { [weak self] in await WorkingFor.$origin.withValue(.voice) { _ = await before?.value; return await self?.lookEarly(partialText) } }, at: asked)
        }
    }
    private func lookEarly(_ text: String) async -> Snapshot? {
        if !text.isEmpty { Task { [context] in _ = await context.facts(for: text, limit: 1) } }       // reads the files now, so the request finds them ready
        var named: AppRef?
        if let n = Complexity.onlyApp(text) { named = await eyes.app(named: n) }
        let front = await eyes.frontApp()
        guard let a = named ?? front, !gate.isBlocked(a) else { return nil }
        return try? await WorkingFor.$focus.withValue(Job.focus([text])) { try await eyes.look(at: a) }
    }
    /// Every look of a task says what the task is about, so a crowded window lists the fitting controls.
    func see(_ a: AppRef, _ job: Job) async throws -> Snapshot { try await WorkingFor.$focus.withValue(job.focus) { try await eyes.look(at: a) } }

    // MARK: Before the last word
    /// Set once, before start. Reviews a head start without ever asking: whatever would need a question is refused. Without it nothing starts early.
    public var quietReview: (@Sendable (Action, Request) async -> Verdict)?
    /// False when an app rule says to ask first. Then nothing is opened before the words are final.
    public var mayStartEarly: @Sendable () -> Bool = { true }
    /// Requests that are only several plain openings, without AI. Set once, before start.
    public var several: (@Sendable (String, Language) -> [Action])?
    public var onAhead: (@Sendable (AheadEvent) -> Void)?
    private var ahead: Guess?, guessed: [String] = [], hold = 0, thinks = 0, startedEarly: [Job.Did] = [], earlyWork: Task<Void, Never>?, headWork: Task<Void, Never>?, headed: [Action] = [], homeApp: AppRef?
    /// The same review for a step in the window in front, such as scrolling. Without it nothing scrolls early.
    public var quietReviewIn: (@Sendable (Action, Snapshot, Request) async -> Verdict)?
    /// What a finished sentence is certain to begin with, in the same way as it was read while the user spoke. A scroll that is not in it is taken back.
    public var stillMeant: (@Sendable (String, Language) -> [Action])?

    /// The talk key went down, or the hold was cancelled: whatever was prepared for older words is thrown away.
    /// `takeBack`: the user gave the sentence up, so an early scroll goes back and the app they were in comes to the front. Not when a new sentence only begins: the one before may have been answered elsewhere.
    public func forget(takeBack: Bool = false) {
        let (g, early, home) = lock.withLock { () -> (Guess?, [Job.Did], AppRef?) in
            defer { hold += 1; thinks += 1; guessed = []; startedEarly = []; earlyWork = nil; headWork = nil; headed = []; homeApp = nil; ahead = nil }
            current?.reins.release(); return (ahead, startedEarly, homeApp)
        }
        if let g { waste(g) }
        if takeBack, !early.isEmpty, !stop.isStopped { Task { await self.takeBack(early, home) } }
    }
    private func waste(_ g: Guess) {
        onAhead?(.guessWasted)
        drop(fast); if g.plan != nil { drop(strong) }
    }
    private func drop(_ m: ModelProvider) {
        guard let q = m as? QuickProvider else { return }
        // Its cost is written down now: the next real turn, which would carry it, may never come.
        Task { [gate] in await q.dropGuess(); if let c = q as? ClaudeProvider { let owed = await c.lateCost(); if owed > 0 { try? gate.record(costUSD: owed, for: UUID()) } } }
    }
    /// Runs one after the other, so a guess always knows what a head start has opened. Nothing runs for a hold that is over.
    private func early(head: Bool = false, _ f: @escaping @Sendable (GlideAgent, Int) async -> Void) {
        lock.withLock {
            guard current == nil else { return }
            let before = earlyWork, mine = hold
            defer { if head { headWork = earlyWork } }
            earlyWork = Task(priority: .userInitiated) { [weak self] in await before?.value; if let self, self.holds(mine) { await WorkingFor.$origin.withValue(.voice) { await f(self, mine) } } }
        }
    }
    private func holds(_ n: Int) -> Bool { !isPrivate() && lock.withLock { hold == n && current == nil } }

    /// Really does the first things the user named, while they still talk. At most three per hold, each once, only what is harmless and can be taken back, and always through the gate.
    public func headStart(_ a: Action, said: String, language: Language, handsFree: Bool = false) {
        guard a.isPlainOpening || a.isPlainSearch || a.isSmallScroll && quietReviewIn != nil, let quietReview, !stop.isStopped, !isPrivate(), Backstage.read(said + " x") == nil, secrets?.keepsBack(said, question: openQuestion) != true, mayStartEarly(), PageRequest.isPage(said) == false, !DesignRequest.canStartNow(said), ShowMe.wanted(said) == .no else { return }
        guard lock.withLock({ guard current == nil, headed.count < 3, !headed.contains(a) else { return false }; headed.append(a); return true }) else { return }
        early(head: true) { me, n in
            var asked = Request(text: said, origin: .voice, language: language); asked.handsFree = handsFree; let r = asked
            // Where the user was, for a sentence that ends in "never mind".
            if me.lock.withLock({ me.homeApp == nil }) { let f = await me.eyes.frontApp(); me.lock.withLock { if me.hold == n { me.homeApp = f } } }
            func check(_ a: Action) async -> Verdict {
                guard a.isSmallScroll else { return await quietReview(a, r) }
                guard let f = await me.eyes.frontApp(), !me.gate.isBlocked(f), let s = try? await me.eyes.look(at: f), let q = me.quietReviewIn else { return .refused("no window") }
                return await q(a, s, r)
            }
            func go(_ a: Action) async -> Bool {
                guard me.holds(n), me.mayStartEarly(), !me.stop.isStopped, case .allowed(let ok) = await check(a), me.holds(n), let done = try? await me.hands.perform(ok), done.ok else { return false }
                if case .switchTo = a, a != ok.action { return true }
                me.lock.withLock { if me.hold == n { me.startedEarly.append(.init(action: a, saved: .init(a, app: nil, snapshot: nil), line: done.summary.isEmpty ? a.describe(nil, language) : done.summary, canUndo: done.canUndo)) } }
                return true
            }
            // A second step that depends on a first one that failed would come out of order.
            guard me.lock.withLock({ me.startedEarly.count == me.headed.firstIndex(of: a) }), await go(a) else { return }
            if me.lock.withLock({ me.startedEarly.count == 1 }) { me.onAhead?(.headStart) }
            // Asked for by name, so the user wants to see it. Not a step of the task.
            if case .openApp(let name) = a, me.holds(n), case .allowed(let ok) = await quietReview(.switchTo(name), r) { _ = try? await me.hands.perform(ok) }
            me.lock.withLock { me.early = nil }       // what was in front is not any more
        }
    }

    /// The sentence came to nothing or turned: a scroll goes back by as much, and the app the user was in comes to the front again. Opened apps and pages stay, they harm nobody.
    private func takeBack(_ early: [Job.Did], _ home: AppRef?) async {
        await WorkingFor.$origin.withValue(.voice) {
            let r = Request(text: "", origin: .voice)
            for case .scroll(_, let n) in early.map(\.action).reversed() {
                guard !stop.isStopped, let f = await eyes.frontApp(), !gate.isBlocked(f), let s = try? await eyes.look(at: f), case .allowed(let ok)? = await quietReviewIn?(.scroll(element: nil, lines: -n), s, r) else { continue }
                _ = try? await hands.perform(ok)
            }
            guard let home, !stop.isStopped, early.contains(where: { $0.action.changesApp }), await eyes.frontApp() != home, case .allowed(let ok)? = await quietReview?(.switchTo(home.name), r) else { return }
            _ = try? await hands.perform(ok)
        }
    }

    /// The user paused, and this is what they have said so far. The quick model starts on it in a session of its own. Nothing is shown and nothing is done until
    /// the final words say the same: `run` then finds the steps ready. Otherwise the session is closed and the request runs as usual.
    /// `whole` means the key is up and nothing was said after these words. One guess is kept for that: a long request uses up the others at its first pauses.
    public func think(ahead draft: String, language: Language, whole: Bool = false) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard fast is QuickProvider, !stop.isStopped, !isPrivate() else { return }
        let turn = lock.withLock { thinks += 1; return thinks }
        if let secrets, secrets.keepsBack(text, question: openQuestion) {
            // The page tells whether "type hello, tab, world" is a password. If it is none, the head start goes on, unless there are newer words.
            Task { [weak self, eyes] in if await secrets.glance(text, in: { await eyes.frontApp() }), let self, self.lock.withLock({ self.thinks == turn }) { self.think(ahead: text, language: language, whole: whole) } }
            return
        }
        guard Ahead.isWhole(text), isForModel(text, language) else { return }
        guard lock.withLock({ guard guessed.count < (whole ? Ahead.most : Ahead.most - 1), guessed.last.map({ !Ahead.same($0, text) }) ?? true else { return false }; guessed.append(text); return true }) else { return }
        early { me, n in
            let job = Job(Request(text: text, origin: .voice, language: language)), here = me.isAboutSelection(text), past = me.lock.withLock { () -> Past? in me.recent(text, chat: false, here: here) }
            me.lock.withLock { job.did = me.startedEarly }
            job.showing = .wanted(text)
            async let facts = me.context.facts(for: text, limit: KnowledgeContext.most)
            me.prepare(text, language: language)
            guard let s = await me.lock.withLock({ me.early })?.look.value else { return }
            guard me.lane.match(text, language: language, snapshot: s) == nil else { return }
            job.app = s.app; job.snapshot = s
            guard !me.compose(job, past, redirected: false), job.showing != .only else { return }
            let whole = me.opening(job, await facts); me.secrets?.over(job.hinted); let prompt = whole + (job.complex ? Prompts.lead : "")
            do { try me.gate.record(costUSD: 0, for: job.id) } catch { return }
            guard me.holds(n), let q = me.fast as? QuickProvider else { return }
            // The planner starts beside the quick one, as it will when the words are final. Without a spare session it simply waits for them.
            let planner = job.complex ? (me.strong as? QuickProvider).flatMap { $0.canGuess ? $0 : nil } : nil
            let g = Guess(words: text, stream: q.guess(prompt), snapshot: s, asks: job.asks, earlier: job.earlier, complex: job.complex, done: job.lines, plan: planner?.guess(whole))
            let (old, late) = me.lock.withLock { () -> (Guess?, Bool) in guard me.hold == n, me.current == nil else { return (nil, true) }; defer { me.ahead = g }; return (me.ahead, false) }
            me.onAhead?(.guessSent)
            if late { me.waste(g) } else if let old { me.onAhead?(.guessWasted); if old.plan != nil, g.plan == nil { me.drop(me.strong) } }      // a provider closes its older one when it gets a new one
        }
    }
    /// A task runs, or the last one ended with a question a few minutes ago: the next words may belong to it.
    public var isExpectingWords: Bool { lock.withLock { current != nil || previous.map { !$0.isChat && $0.unfinished && Date().timeIntervalSince($0.at) < 300 } ?? false } }
    /// Not what is done without the quick model anyway.
    private func isForModel(_ t: String, _ l: Language) -> Bool {
        if FollowUp.isDrop(t) || FollowUp.isUndo(t) || RoutineCommand.parse(t) != nil || Arithmetic.parse(t, l) != nil || PageRequest.canStartNow(t) || DesignRequest.canStartNow(t) || designer.takes(t) || MemoryCommand.mayBegin(t) || MathQuick.answer(t, l) != nil || MathRequest.wants(t) { return false }
        return lane.match(t, language: l, snapshot: nil) == nil && several?(t, l).isEmpty ?? true
    }
    /// Ends the hold: a head start still under way is waited for, a guess not sent yet never will be.
    private func handOver(to job: Job) async -> Guess? {
        guard job.request.origin == .voice else { if !job.request.origin.isChat { forget() }; return nil }
        // Only an opening is worth waiting for, and it takes a moment at most.
        await lock.withLock { headWork }?.value
        let (early, home) = lock.withLock { (startedEarly, homeApp) }, text = job.request.text
        if Steering.takenBack(text) || FollowUp.isDrop(text), !early.isEmpty { await takeBack(early, home); lock.withLock { startedEarly = [] } }
        else if early.contains(where: { $0.action.isSmallScroll }), let meant = stillMeant?(text, job.l) {
            let wrong = early.filter { $0.action.isSmallScroll && !meant.contains($0.action) }
            await takeBack(wrong, nil); lock.withLock { startedEarly.removeAll { d in wrong.contains { $0.action == d.action } } }
        }
        return lock.withLock {
            defer { hold += 1; ahead = nil; startedEarly = []; earlyWork = nil; headWork = nil; headed = []; homeApp = nil; guessed = [] }
            job.did = startedEarly; job.leadDone = startedEarly.map(\.action)
            for d in startedEarly { if case .openApp(let n) = d.action { job.opened.append(n) } else if case .openLink(_, let n) = d.action { job.opened.append(n) } }
            return ahead
        }
    }
    /// What a turn listens to: the guess when there is a good one, else a new turn. A guess also brings the screen its IDs belong to.
    private func answers(_ job: Job, _ model: ModelProvider, _ prompt: String, quick: Bool, leading: Bool = false) async -> (AsyncStream<ModelEvent>, Snapshot?) {
        let full = briefed(job, model, prompt); defer { job.briefed.insert(Self.key(model)) }
        guard let q = model as? QuickProvider else { return (model.turn(full), nil) }
        if leading, model === strong, let g = job.plan, let s = g.plan {
            job.plan = nil
            if await q.keepGuess() { trace("used the plan"); return (s, g.snapshot) }
        }
        if let g = job.guess, model === fast {
            job.guess = nil; if g.plan != nil { job.plan = g }
            if await q.keepGuess() { onAhead?(.guessUsed); trace("used the guess"); return (g.stream, g.snapshot) }
            onAhead?(.guessWasted)
        }
        return (q.turn(full, thinking: !quick), nil)
    }

    /// Same as run, and tells the caller how it ended.
    public func handle(_ request: Request) async -> AgentOutcome {
        let out = await WorkingFor.$origin.withValue(request.origin) { () -> AgentOutcome in
            // A password in the words is taken out before anything else looks at them, and forgotten when the request is over, however it ends.
            guard let secrets else { return await take(request) }
            await secrets.look(request) { [eyes] in await eyes.frontApp() }
            let r = secrets.receive(request, question: openQuestion), given = secrets.given(r)
            if given == .ready { await secrets.began(r, in: await eyes.frontApp()) }
            let out = await take(r); if given != .none { secrets.over([r.id]) }; secrets.ended(r.id); return out
        }
        if let ear = reflex as? Listening, ear.heard != nil, !isWorking { await ear.stopListening() }      // it listens for one task only
        return out
    }
    /// What the last task asked the user, while an answer would still be taken for one.
    public var openQuestion: String { lock.withLock { previous.flatMap { !$0.isChat && Date().timeIntervalSince($0.at) < Self.remembersOpen ? $0.question : nil } ?? "" } }

    private func take(_ said: Request) async -> AgentOutcome {
        let t0 = nowMs(); if let out = await steer(said) { onFinish?(said, out, nowMs() - t0); return out }
        // "Forget that, open Spotify": a request of its own, and nothing of the old one goes with it.
        var request = said, fresh = false
        if isWorking, !said.origin.isChat, Handed.now == nil, case .replace(let t) = Steering.read(said.text) { request = Request(id: said.id, text: t, origin: said.origin, language: said.language, at: said.at); request.handsFree = said.handsFree; fresh = true }
        // "In the background, …": the task gets an app of its own, and the user keeps the screen and the mouse.
        let behind = Backstage.read(request.text) ?? (BigTask.shelf.of(request.id)?.behind == true ? request.text : nil)
        if let words = behind { let r = request; request = Request(id: r.id, text: words, origin: r.origin, language: r.language, at: r.at); request.before = r.before; request.borrowed = r.borrowed; request.handsFree = r.handsFree; request.ownVoice = r.ownVoice }
        let chat = request.origin.isChat
        let job = Job(request)
        let started = await handOver(to: job), here = !chat && isAboutSelection(request.text)
        var old: Job?, past: Past?, blocked: AgentOutcome?
        lock.withLock {
            if chat {
                if let t = userStoppedAt, Date().timeIntervalSince(t) < Self.quietAfterStop {
                    blocked = AgentOutcome(.refused, job.say("The user has just stopped Skyglide. Wait until they ask for more.", "L'utilisateur vient d'arrêter Skyglide. Attendez qu'il en redemande.")); return
                }
                if current != nil { blocked = AgentOutcome(.busy, job.say("Skyglide is already working. Check glide_status, then try again.", "Skyglide travaille déjà. Regardez glide_status, puis réessayez.")); return }
            } else { userStoppedAt = nil }
            old = current; old?.cancel()
            current = job; job.isUnkept = !remembersTasks
            past = recent(request.text, chat: chat, here: here)
        }
        if let blocked { if let g = started { waste(g) }; return blocked }
        job.guess = started
        if let old {   // redirect: the old task can no longer act, so there is no need to wait for it for long
            await lock.withLock { deepOn }?.interrupt()
            async let a: Void = fast.interrupt(); async let b: Void = strong.interrupt(); async let c: Void = writer.interrupt(); async let d: Void? = seer?.interrupt(); async let e: Void = solver.interrupt(); async let f: Void = designer.interrupt(); _ = await (a, b, c, d, e, f)
            let until = nowMs() + 1000
            while !old.finished, nowMs() < until { try? await Task.sleep(nanoseconds: 5_000_000) }
            // What a chat asked for never becomes the user's own words.
            if !old.did.isEmpty { lock.withLock { undoable = Self.undoable(old) } }      // "undo" now means these steps, not those of the task before
            let cut = summary(old, "interrupted by the user", nil); if cut.isUnkept { designer.unkeep() }; if !chat { lock.withLock { keep(old, cut) } }
            if fresh { past = nil } else if old.request.origin.isChat == chat { past = cut }
        }
        if job.handed, past?.wants.isEmpty == false { past = nil }      // a step from Claude is no answer to what the user was asked before
        job.from = past?.id; if past?.isUnkept == true { lock.withLock { job.isUnkept = true } }      // what grows out of private work is private too
        await clearMarks(); await putAway()      // what the task before pointed out
        stop.reset()
        if behind != nil || past?.question != nil && BigTask.shelf.from(past?.wants ?? [])?.behind == true { Backstage.shared.begin(job.id, in: await eyes.frontApp()) }
        defer { Backstage.shared.end(job.id) }
        let began = nowMs()
        var out = await work(job, past, redirected: old != nil && !fresh)
        while job.reins.goesOn(), !job.cancelled, !stop.isStopped { out = await carryOn(job) }
        secrets?.over(job.hinted)
        if let g = job.guess { job.guess = nil; waste(g) }
        if job.plan != nil { job.plan = nil; drop(strong) }
        await hands.giveBack(); (eyes as? SeeingEyes)?.forget()
        if let d = lock.withLock({ () -> ModelProvider? in guard current === job || current == nil else { return nil }; let d = deepOn; deepOn = nil; return d }) { await d.stop() }      // it takes memory, and few tasks need it
        for m in [seer ?? fast, fast, strong] { await m.forgetPictures() }
        job.finish()
        onFinish?(request, out, nowMs() - began)
        await close(job, out)
        return out
    }

    private func isAboutSelection(_ text: String) -> Bool { TaskWords.isAboutThis(text) && hasSelection() }
    /// The task before, as far as these words can belong to it. Call it with the lock held.
    private func recent(_ text: String, chat: Bool, here: Bool) -> Past? {
        // "Translate this" with something selected is about that, unless it answers a question.
        if here, previous?.question == nil, TaskWords.saysThis(text) { return nil }
        // Another task of today, when the words say so. The older words are no permission for anything.
        let one = chat || !remembersTasks ? nil : today.meant(by: text, here: here), other = one.map { o in var p = o.past; p.recalled = true; p.late = true; return p }
        guard let p = previous, p.isChat == chat else { return other ?? (previous == nil && !chat ? fromBefore(text) : nil) }
        let age = Date().timeIntervalSince(p.at), goesOn = FollowUp.isContinue(text) || FollowUp.continuesWith(text)
        if age < remembers {
            if p.question != nil || goesOn || one?.id == p.id || p.shown && FollowUp.isNext(text) { return p }
            // A whole request about something else brings nothing of the task before.
            return other ?? (!Steering.leansBack(text) && TaskWords.standsAlone(text, after: p) ? nil : p)
        }
        guard age < Self.remembersOpen, p.question != nil || p.unfinished && goesOn else { return other }
        // After so long, words that ask for something by themselves get no permission from the older ones.
        var late = p; if p.question != nil, !FollowUp.isContinue(text), Steering.read(text) == .new { late.late = true }
        return late
    }

    // MARK: One task

    private func work(_ job: Job, _ past: Past?, redirected: Bool) async -> AgentOutcome {
        let text = job.request.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if case .refused(let why)? = secrets?.given(job.request) { let r = Refusal(why); return AgentOutcome(.refused, r.title, detail: r.next) }
        // Whatever is not about the open design closes it, however it is then answered. A step that a Claude session asked for is never about it.
        let design = job.handed || !designer.takes(text, chat: job.request.origin.isChat) ? nil : designer.open
        if design == nil, !text.isEmpty { designer.leave() } else if design?.isUnkept == true { lock.withLock { job.isUnkept = true } }
        if text.isEmpty { return help(job, job.say("I did not catch that", "Je n'ai pas compris"), "", [job.say("Say it again", "Répéter")]) }
        if Steering.takenBack(text) { return AgentOutcome(.done, job.say("Left as it is", "Laissé tel quel")) }
        if FollowUp.isDrop(text) {
            lock.withLock { if previous?.isChat == job.request.origin.isChat { previous?.wants.append(text) } }      // or the next request would still carry the yes taken back here
            return AgentOutcome(.done, job.say("Left as it is", "Laissé tel quel"))
        }
        // Taking back a task or keeping a routine changes files without a card of its own, so a voice from anywhere only gets the button for it.
        if job.request.handsFree, FollowUp.isUndo(text) { return help(job, job.say("Undo the last action?", "Annuler la dernière action\u{202F}?"), "", [job.say("Undo", "Annule")]) }
        if job.request.handsFree, case .save(let n)? = RoutineCommand.parse(text) { return help(job, job.say("Save the last task as a routine?", "Enregistrer la dernière tâche comme routine\u{202F}?"), "", [job.say("Save this as \(n)", "Enregistre ça sous \(n)")]) }
        if FollowUp.isUndo(text) { return await undoTask(fromChat: job.request.origin.isChat, job) }
        // A routine that starts at its time, or from Settings, repeats the steps that were kept with it.
        if case .routine(let n) = job.request.origin, !job.isNested, let r = routines.named(n), !r.steps.isEmpty, r.request == text { return await replay(r, job) }
        switch RoutineCommand.parse(text) {
        case .save(let n)?: return save(n, job)
        case .run(let n)?: if let r = routines.named(n) { return r.steps.isEmpty ? await byItsWords(r, job, past) : await replay(r, job) }
        case nil: break
        }

        // A chat may not point at things on the user's screen: only the user's own words ask to be shown.
        job.showing = job.request.origin.isChat ? .no : .wanted(text)
        if !job.request.origin.isChat { job.beside = .wanted(text); if job.beside != .no { job.showing = .only } }

        // An online game is not played for anybody, and that needs no model to say.
        if job.showing == .no, let game = WorldPlace.forbidden(in: text) { return await finish(job, .cannot(WorldPlace.kindNo(game, job.l))) }

        // Plain arithmetic never goes to a model. It is worked out here, typed into Calculator and compared with the display.
        if job.showing == .no, let sum = Arithmetic.parse(text, job.l), let out = await calculate(sum, job) { return out }

        // Something to design goes straight to its writer, and so does a change to the design that was just made, also while it is still being drawn.
        if pages != nil, job.showing == .no, past?.question == nil || redirected {
            if DesignRequest.canStartNow(text) { return await makeDesign(job, facts: "", screen: "") }
            if let old = design { return await makeDesign(job, change: old, facts: "", screen: "") }
        }
        designer.leave()
        // School mathematics is worked out in code, exactly. What is harder goes to the strong model, and its answer is worked out a second time in code.
        if !redirected, past?.question == nil, job.showing == .no, let out = await mathematics(text, job, past) { return out }

        // Something to explain or picture that needs nothing from the screen goes straight to the page.
        if !redirected, pages != nil, past?.question == nil, job.showing == .no, PageRequest.canStartNow(text) {
            job.asks = Prompts.ask(text); job.wants = [text]
            if let p = past { job.earlier = "\(p.asks)\n\(p.ending)" }
            return await makePage(PageRequest.title(text), job, facts: "", screen: "")
        }

        // Instant lane, no model at all. First without the screen, since opening an app does not need it.
        if !redirected, job.showing != .only, let a = lane.match(text, language: job.l, snapshot: nil), a.element == nil { return await instant(a, job) }
        if !redirected, job.showing == .no, past?.question == nil, let all = several?(text, job.l), !all.isEmpty { return await instant(all, job) }
        // What lights up now is over before a model has answered, so it is watched from the first moment.
        let live = redirected || job.showing != .no || job.request.origin.isChat ? nil : LiveStart.of(text), order = live == .order ? await watchOrder(job) : nil
        async let facts = context.facts(for: text, limit: KnowledgeContext.most)
        if let e = await firstLook(job) { return await finish(job, e) }
        if !redirected, job.showing == .no, past?.question == nil, let n = WhenShown.name(in: text) {
            job.asks = Prompts.ask(text); job.wants = [text]
            switch await press(when: n, job, old: nil, within: Self.longWait, pinned: true) {
            case .look?: return await finish(job, .stopped)      // the user said more, and the task goes on with it
            case nil: return await finish(job, self.live(job) ? .done(job.lines.last ?? "") : .stopped)
            case .again(let why)?, .failed(let why)?: return await finish(job, .stuck(job.say("press \(n)", "appuyer sur \(n)"), why))
            case let e?: return await finish(job, e)
            }
        }
        if !redirected, job.showing != .only, let s = job.snapshot, let a = lane.match(text, language: job.l, snapshot: s) { return await instant(a, job) }

        if !redirected, let out = await buildHere(job) { return out }

        let repeats = compose(job, past, redirected: redirected)
        if let g = job.guess, repeats || !g.fits(job) { job.guess = nil; waste(g) }
        var head = ""
        if case .reflex(let rules)? = live, let s = job.snapshot, s.elements.contains(where: \.isWeb) || s.isDrawing {
            head = await react(job, rules)
            guard self.live(job) else { return await finish(job, .stopped) }
            if case .frozen(let n)? = await look(job, "") { return await finish(job, .frozen(n)) }
        } else if let order, !order.isEmpty {
            if let e = await press(order, job) { return await finish(job, e) }
            head = "The order was watched from the start and pressed: \(job.acts) presses in all."
        }
        await show(job, .thinking(job.say("Thinking", "Réflexion")))
        return await loop(job, facts: await facts, head: head)
    }

    /// Everything the models are told besides the screen. A guess goes through here too, so it is asked exactly the same. True for rounds of the same simple steps.
    private func compose(_ job: Job, _ past: Past?, redirected: Bool) -> Bool {
        // The user's own words, oldest first, stay apart from everything read on screen.
        let text = job.request.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let big = BigTask.shelf.of(job.request.id); if let big { BigTask.shelf.said(text, big) }
        job.asks = Prompts.ask(text) + (big != nil && BigTask.hasSteps(text) ? Prompts.ownSteps : ""); job.wants = [text]
        let more = FollowUp.continuesWith(text), goesOn = more || FollowUp.isContinue(text) || past?.shown == true && FollowUp.isNext(text)
        let repeats = Complexity.repeats(([text] + (past?.wants ?? [])).joined(separator: "\n"))
        job.complex = Complexity.isComplex(text)
        if let p = past, p.recalled {
            // Only what was asked and how it ended, and as something to look things up in. `wants` stays the newest words alone, so nothing old gives permission.
            job.borrowed = p.borrowed; if p.handsFree { job.careful() }
            let on = TaskWords.goesOn(text); job.complex = job.complex || on && p.complex
            job.earlier = "\(p.ending)\n" + p.lines.joined(separator: "\n")
            job.asks = "An earlier request of today, \(p.unfinished ? "not finished" : "done already"):\n\(p.wants.isEmpty ? p.asks : p.wants.map(Prompts.ask).joined(separator: "\n"))\nThe newest request refers to it. \(on ? "Go on from where it stopped, without repeating what is done" : "Take from it what the newest one needs, do only the newest, and do not do the earlier one again unless asked"):\n" + job.asks + job.hint
            plan(job, nil, goesOn: false, redirected: false, repeats: false); return false
        }
        if let p = past {
            job.borrowed = p.borrowed
            // Answers, "try again" and corrections belong to one task: its first words say what it is about, and any "don't" in between still counts.
            let own = goesOn || Steering.leansBack(text) || p.question != nil && Steering.read(text) != .new, kept = Array(p.wants.suffix(own ? 40 : 3))
            if own, big == nil, let b = BigTask.shelf.from(p.wants) { BigTask.shelf.put(b, for: job.request.id) }      // an answer goes on with the model that was picked
            let before = p.wants.isEmpty ? p.asks : (redirected || p.question != nil ? p.wants.suffix(40) : kept[...]).map(Prompts.ask).joined(separator: "\n")
            job.earlier = "\(p.ending)\n" + p.lines.joined(separator: "\n")
            if redirected {
                job.asks = "Earlier request, just interrupted:\n\(before)\nNewest request. It corrects or replaces the earlier one. Keep what is already done and do not repeat it:\n" + job.asks
                job.complex = job.complex || p.complex
            } else if let q = p.question {
                job.asks = "Earlier request:\n\(before)\nYou asked: \(ScreenText.neutral(q, limit: 400))\nThe user answers. Finish the earlier request with this answer, or do the new thing if it is a new request:\n" + job.asks
                job.complex = job.complex || p.complex
            } else if goesOn {
                job.asks = "Earlier request, not finished:\n\(before)\nThe user now says. Finish the earlier request without repeating what is done:\n" + job.asks
                job.complex = job.complex || p.complex
            } else if p.unfinished || !p.isChat && Steering.leansBack(text) {
                job.asks = "The request just before, \(p.unfinished ? "not finished" : "done already"):\n\(before)\nNewest request. When it corrects or adds to the one before, go on with that one and apply it. When it is about something else, do only the newest:\n" + job.asks
            }
            if redirected || p.question != nil || p.unfinished || goesOn { if !p.late { job.wants = kept + (goesOn && !more ? [] : [text]) }; if p.handsFree { job.careful() } }
        }
        // "Notion", said to answer "Which app?", still belongs to "show me how".
        if job.showing == .no, let p = past, !p.isChat, !ShowMe.declines(text), let before = p.wants.last {
            if p.question != nil || goesOn { job.showing = p.shown ? .only : .wanted(before) }
            else if p.shown, redirected || p.unfinished { job.showing = .maybe }        // a correction, or something new
        }
        if job.showing == .only { job.complex = false }      // pointing is quick work, and the head start would open apps
        job.asks += job.hint
        if big != nil, job.showing != .only { job.complex = true }
        // Round after round of the same simple steps: the quick model is right for it, and Opus still takes over when it gets stuck.
        if repeats { job.complex = false; job.asks += "\nThis goes on for many rounds. Do each one yourself, never defer, and say done only when it is really over or the number of rounds asked for is reached." }
        plan(job, past, goesOn: goesOn, redirected: redirected, repeats: repeats)
        return repeats
    }
    private func knowHow(_ job: Job) -> String { KnowHow.note(for: job.snapshot, request: job.wants.joined(separator: "\n")) }
    /// A long task gets its plan, and one that is gone on with keeps the one it had.
    private func plan(_ job: Job, _ past: Past?, goesOn: Bool, redirected: Bool, repeats: Bool) {
        if past?.isUnkept == true { offRecord(job) }      // its words and steps may be in this one
        guard longTasks, !repeats, job.showing == .no else { return }
        let said = job.wants.joined(separator: "\n")
        if let c = past?.course, goesOn || redirected || past?.question != nil { job.course = c.resumed(said, changed: !goesOn) } else if BigTask.shelf.of(job.request.id) != nil { job.course = Course(said) } else if Course.isLong(job.request.text) { job.course = Course(said, plan: false) }
        if job.course != nil { job.complex = true }; if papers != nil { job.course?.reads = true }
    }
    /// The short list says enough until it has to leave steps out. After that, and with a plan, the whole record with its values takes its place.
    private func done(_ job: Job) -> String {
        guard let c = job.course, c.wantsPlan || !c.steps.isEmpty || job.lines.count > 30 else { return Prompts.results(job.lines) }
        return c.record(job.lines) + c.board()
    }
    private func steer(_ job: Job, first: Bool = false) -> String { job.course?.steer(first: first, withRules: !job.strongOK || BigTask.shelf.of(job.request.id)?.brain == .quick) ?? "" }
    private func opening(_ job: Job, _ facts: String) -> String { done(job) + Prompts.opening(screen: screen(job), facts: facts, earlier: job.earlier) + knowHow(job) + "\n" + words(job) + steer(job, first: true) }
    private func words(_ job: Job) -> String { Prompts.now() + job.asks + Prompts.dates(job.wants.joined(separator: "\n")) + Prompts.answerIn(job.request.text, job.l) + hint(job) }
    private func hint(_ job: Job) -> String { guard let secrets, !job.handed, !job.steeredByButton else { return "" }; job.hinted.insert(job.request.id); return secrets.hint(for: job.request) }

    /// The places that lit up, in their order, as shares of the page. Nil when nothing may be watched here.
    private func watchOrder(_ job: Job, patience: Double = 6) async -> [CGPoint]? {
        guard let reflex, !Backstage.shared.isOn, eyes is SeeingEyes, live(job), let app = await eyes.frontApp(), !gate.isBlocked(app) else { return nil }
        let text = job.say("Watching the order. Escape twice stops", "Je regarde l’ordre. Échap deux fois arrête")
        return await reflex.recall(app: app, language: job.l, patience: patience, live: { [weak self] in self?.live(job) ?? false }, show: { [weak self] n in guard let self, self.live(job) else { return false }; await self.show(job, .thinking(text)); return true })
    }
    /// Presses them, each with its own review, and goes on while the page shows a longer order after that.
    private func press(_ first: [CGPoint], _ job: Job) async -> End? {
        var order = first
        for _ in 0..<30 {
            guard live(job) else { return .stopped }
            guard let eyes = eyes as? SeeingEyes, let s = job.snapshot, let p = try? await eyes.see(s.app) else { return nil }
            if let e = await taps(order.map { .pixel(CGPoint(x: $0.x * CGFloat(p.width), y: $0.y * CGFloat(p.height))) }, "button that lit up", p, job) { if case .failed = e { return nil }; return e }
            guard let next = await watchOrder(job, patience: 2.5), next.count > order.count else { _ = await look(job, ""); return live(job) ? nil : .stopped }
            order = next; if let e = await look(job, "") { return e }
        }
        return nil
    }
    /// Several places, all found on one look and reviewed one by one. A press may hide what the others were.
    private func taps(_ all: [Aim], _ what: String, _ sight: Sight?, _ job: Job) async -> End? {
        guard let eyes = eyes as? SeeingEyes, let s = job.snapshot else { return .look(job.pendingApp) }
        var places: [Pointing] = []
        do {
            for a in all {
                let name = a.element.flatMap { id in s.elements.first { $0.id == id }?.said } ?? what
                let t = try await eyes.aim(.tap, [a], what: name.isEmpty ? what : name, sight: sight?.id, in: s)
                places.append(Pointing(id: t.id, .tap, t.path, what: t.what, remembered: true))
            }
        } catch { let why = Self.explain(error); return fail(job, "aim " + what, why, step: what) ?? .failed(why) }
        // "In ascending order": what is a plain number at every place is put in order here, before anything is pressed.
        let names = zip(all, places).map { a, t in a.element.flatMap { id in s.elements.first { $0.id == id }?.said } ?? t.path.first?.words.first { NumberOrder.value($0) != nil } ?? "" }
        if let order = NumberOrder.sorted(names, request: job.request.text) { trace("numbers put in the order asked for"); places = order.map { places[$0] } }
        for t in places { if let e = await act(.point(t), job) { return e } }
        return nil
    }
    /// Moves the pointer over the page until a word shows that was not there before. Tells the model where that was.
    /// With several words, best first, each stop says how near it is, and the next one goes to where the place can still be.
    private func sweep(_ job: Job, _ words: String) async -> String {
        guard let eyes = eyes as? SeeingEyes, let s = job.snapshot, let p = try? await eyes.see(s.app) else { return "The pointer cannot be moved over this window." }
        let ranks = words.split(separator: ">").map { Named.fold(String($0)) }.filter { !$0.isEmpty }.prefix(8), size = CGSize(width: p.width, height: p.height)
        guard let best = ranks.first else { return "sweep| needs the word to look for." }
        let word = String(words.split(separator: ">").first ?? "").trimmingCharacters(in: .whitespaces)
        func count(_ s: Snapshot?, _ w: String) -> Int { s.map { (" " + Named.fold(($0.text + "\n" + $0.page).replacingOccurrences(of: "\n", with: " . ")) + " ").components(separatedBy: " " + w + " ").count - 1 } ?? 0 }
        let before = ranks.map { count(s, $0) }; var seek = Seek(size, step: 12 * size.width / 760), n = 0, nearest = ranks.count
        let grid = Seek.grid(size)
        while let at = ranks.count > 1 ? seek.next(after: n) : n < grid.count ? grid[n] : nil {
            n += 1
            guard live(job), let now = job.snapshot, let t = try? await eyes.aim(.hover, [.pixel(CGPoint(x: at.x.rounded(), y: at.y.rounded()))], what: "the page", sight: p.id, in: now) else { return "The pointer could not be moved over the whole page." }
            if let e = await act(.point(t), job) { if case .stopped = e { return "Stopped." }; seek.skip(at); continue }
            guard await look(job, "") == nil else { seek.skip(at); continue }
            if count(job.snapshot, best) > before[0] { return "\u{201C}\(ScreenText.neutral(word, limit: 40))\u{201D} showed while the pointer was at \(Int(at.x.rounded())),\(Int(at.y.rounded())) of a picture \(p.width) x \(p.height) pixels large. It is still there. The next picture has the same places." }
            let rank = ranks.indices.dropFirst().first { count(job.snapshot, ranks[$0]) > before[$0] } ?? ranks.count
            nearest = min(nearest, rank); seek.saw(rank, at: at)
        }
        return "The pointer rested on \(n) places all over the page, and \u{201C}\(ScreenText.neutral(word, limit: 40))\u{201D} never showed." + (nearest < ranks.count ? " The best word that did was \u{201C}\(ScreenText.neutral(ranks[nearest], limit: 40))\u{201D}." : "")
    }

    /// How far a long task is, for the case that the app ends now. Nothing for a chat, a step from Claude, a task with a saved password, or one that private or sensitive mode has touched at any time.
    private func note(_ job: Job) {
        if isPrivate() || !keepsProgress() || job.usedSecret || secrets?.keepsBack(job.request.text) == true { offRecord(job) }
        guard let progress, let c = job.course, job.acts > job.noted, !job.offRecord, !job.handed, !job.request.origin.isChat, live(job) else { return }
        job.noted = job.acts; progress.save(Unfinished(at: Date(), wants: job.wants, parts: c.parts, done: job.lines))
    }
    /// From here on this task is never written down, and what was is gone.
    private func offRecord(_ job: Job) { guard !job.offRecord else { return }; job.offRecord = true; progress?.save(nil) }
    /// Private or sensitive mode was switched on, or the user wants the tasks forgotten. Also when it is off again a moment later.
    public func forgetUnfinished() { if let j = lock.withLock({ current }) { offRecord(j) }; progress?.save(nil) }
    /// The task that the app was in when it ended. Its words come from a file, so its risky steps ask, as they do when no key was held.
    private func fromBefore(_ text: String) -> Past? {
        guard FollowUp.isContinue(text) || FollowUp.continuesWith(text), !isPrivate(), keepsProgress(), let u = progress?.last(), let first = u.wants.first else { return nil }
        let c = Course(u.wants.joined(separator: "\n"), plan: !u.parts.isEmpty); c.restore(u.parts)
        return Past(asks: u.wants.map(Prompts.ask).joined(separator: "\n"), lines: u.done, ending: "interrupted: Skyglide was closed in the middle of \u{201C}\(first.prefix(80))\u{201D}. Look at what is there before anything is done again", question: nil, unfinished: true, wants: u.wants, complex: true, isChat: false, shown: false, handsFree: true, at: u.at, course: c)
    }
    /// One step, so that two different files moved to one folder are not the same step twice.
    private static func said(_ d: Job.Did) -> String {
        switch d.action { case .moveFiles, .newFolder, .trash, .openURL, .openLink: return "\(d.action)"; default: return "\(d.action.kind) \(d.line)" }
    }
    /// What the task has typed so far: its own words are no document.
    private static func typed(_ job: Job) -> [String] { job.did.compactMap { switch $0.action { case .setText(_, let t), .appendText(_, let t): t; default: nil } } }
    /// Reads them all at once. The texts are kept with the task, and every session gets each of them once.
    private func readPapers(_ paths: [String], _ job: Job) async -> String {
        guard let papers, let c = job.course else { return "" }; c.readings += 1
        await show(job, .thinking(job.say("Reading your files", "Je lis vos fichiers")))
        var said: [String] = [], n = 0
        for p in paths {
            guard live(job) else { return "" }
            for x in await papers.read(p, limit: 60, asked: job.wants.joined(separator: "\n")) {
                switch x.kind {
                case .text: c.papers.keep(x.path, x.words); n += 1
                case .folder: said.append("\(x.path) holds: \(x.words.isEmpty ? "nothing" : x.words)")
                case .unread: said.append("\(x.path) was not read: \(x.words)")
                }
            }
        }
        gate.log("read \(n) files without opening them", request: job.id)
        return "<results>\n" + ScreenText.neutral((["\(n) files read"] + said).joined(separator: "\n"), limit: 12_000) + "\n</results>\n"
    }
    /// The prompt, with the facts and the task before in front of it when this session has not had them yet.
    private func briefed(_ job: Job, _ model: ModelProvider, _ prompt: String) -> String {
        let prompt = (job.course?.papers.news(for: Self.key(model), in: prompt) ?? "") + prompt
        guard !job.briefed.contains(Self.key(model)) else { return prompt }
        let new = (prompt.contains("<facts>") ? "" : job.facts, prompt.contains("<earlier>") ? "" : job.earlier)      // no text from a screen can hold these tags
        return new.0.isEmpty && new.1.isEmpty ? prompt : Prompts.opening(screen: "", facts: new.0, earlier: new.1).trimmingCharacters(in: .newlines) + "\n" + prompt
    }
    private static func key(_ m: ModelProvider) -> String { "\(ObjectIdentifier(m).hashValue)#\(m.session)" }

    /// Makes the model for the hardest tasks. It runs only while a task that asked for it does.
    public var deep: (@Sendable () -> ModelProvider)? { get { lock.withLock { deepMaker } } set { lock.withLock { deepMaker = newValue } } }
    private static func noDeep(_ job: Job) -> String { job.say("Opus does not answer. Going on with Sonnet", "Opus ne répond pas. Je continue avec Sonnet") }
    /// The model the user picked for this task. Nil when Skyglide picks.
    private func chosen(_ job: Job) async -> ModelProvider? {
        switch BigTask.shelf.of(job.request.id)?.brain ?? .auto {
        case .auto: return nil
        case .quick: return fast
        case .balanced: return strong
        case .best:
            if let d = lock.withLock({ deepOn }) { return d }
            guard let d = deep?() else { return strong }
            await show(job, .thinking(job.say("Starting Opus", "Je lance Opus")))
            do { try await d.start(instructions: Prompts.strong + (longTasks ? Course.rules : "")) } catch { await d.stop(); await show(job, .thinking(Self.noDeep(job))); return strong }
            guard live(job) else { await d.stop(); return strong }
            lock.withLock { deepOn = d }; return d
        }
    }
    func loop(_ job: Job, facts: String, again more: Bool = false, head: String = "") async -> AgentOutcome {
        if !facts.isEmpty { job.facts = facts }
        var circles = Circles()
        func rhythm() -> Bool { Complexity.hasRhythm(job.wants.isEmpty ? job.request.text : job.wants.joined(separator: "\n")) }
        let mine = await chosen(job), deepest = mine != nil && mine !== strong && mine !== fast      // nil: Skyglide picks
        var model = mine ?? (job.complex ? strong : fast)
        // The first step of a plain request needs no long thought. Every later turn, and the check at the end, thinks as before.
        var quick = job.showing != .only && !Ahead.needsThought(job.request.text)
        var prompt = more ? again(job) : head.isEmpty ? opening(job, facts) : ScreenText.neutral(head, limit: 2_500) + "\n" + again(job), checkedAt = more ? Self.maxActs : -1, checks = 0, modelErrors = 0, leading = job.complex && (mine == nil || mine === strong), passed = 0, lastLook = "", nudge = "", nudged = ""
        /// Opus takes over after a strike or a failed check. Simple requests that go well never wait for it.
        func escalate() { if job.strongOK, !deepest { model = strong } }

        for _ in 0..<Self.maxTurns {
            note(job)
            if await listen(job) { leading = false; prompt = again(job); checkedAt = Self.maxActs; checks = 0; circles = Circles() }      // the user asked for more meanwhile
            if await showBoard(job) { leading = false; prompt = again(job) }
            if let end = await playChess(job) { return end }
            let played = job.acts; if let end = await playGame(job) { return end }
            if let why = job.heldUpNew { job.heldUpNew = nil; leading = false; prompt = again(job) + "\nSkyglide plays this game itself, with a solver, and could not begin: \(why). If the game has to be started, or something lies over the board, do that with one step, then reply only wait| and it tries again. Send no arrow keys: without the board they would be blind." }
            else if job.acts != played { leading = false; prompt = again(job) + "\nSkyglide was playing this game itself and stopped here: \(job.heldUp). If something lies over the board or another page is in front, clear that away with one step, then reply only wait| and it goes on by itself." }
            if await passEngineChoice(job) { leading = false; prompt = again(job) }
            if longTasks, job.course?.wantsPlan != true, job.acts >= 60, job.touched.count > 1, !job.timed, job.showing == .no, job.strongOK, !Complexity.repeats(job.wants.joined(separator: "\n")) {
                if let c = job.course { c.askForPlan() } else { job.course = Course(job.wants.joined(separator: "\n")) }; job.complex = true; escalate(); prompt += steer(job)      // it has grown long on the way
            }
            let recovering = job.recover
            if job.recover { job.recover = false; leading = false; escalate(); prompt = Prompts.recover(job.tried) + (job.course?.lastGood() ?? "") + prompt }
            if !nudge.isEmpty { prompt = nudge + prompt; nudge = "" }
            let blind = job.blind?.app, sight = await picture(job), by = sight == nil || recovering || deepest && model === mine ? model : seer ?? model
            guard live(job) else { return await finish(job, .stopped) }
            if let sight { leading = false; prompt += Places.prompt(sight) } else if job.blind?.app != blind { prompt += unseen(job) }
            let actsBefore = job.acts, wasCheck = checkedAt == job.acts, seen = job.snapshot.map { Lines.of($0).joined(separator: "\n") } ?? "", bare = job.snapshot.map(Self.mark) ?? "", tapped = job.tapped
            if by === strong { await job.sheet?.value }      // one session, one turn at a time
            var end = leading ? await ledTurn(job, prompt) : await turn(job, by, prompt, sight, quick: quick && by === fast)
            if sight != nil {
                var useful = job.did[actsBefore...].contains { $0.action.isPoint }
                switch end { case .again, .failed: useful = true; default: break }      // the place was missed, not the picture
                job.seeing = useful ? job.snapshot?.app : nil
                if case .model = end, let a = job.snapshot?.app { job.blind = (a, "the picture could not be used") }
            }
            leading = false; quick = false
            guard live(job) else { return await finish(job, .stopped) }
            await startSheet(job, end)
            if wasCheck, job.acts > actsBefore { escalate() }      // the check found something wrong
            // The same steps on the same screen again and again lead nowhere.
            if job.acts > actsBefore, !seen.isEmpty, !job.timed {
                let did = job.did[actsBefore...], round = did.map(Self.said).joined(separator: ";"), n = circles.acted(round, on: seen, bare: bare)
                // Keys that do nothing, as in 2048 when only the direction that was avoided is left: another key is tried before giving up, once on each screen.
                if n.same > 1, nudged != seen, case .key? = did.last?.action { nudged = seen; circles = Circles(); nudge = Prompts.otherKey }
                else if case .done = end {}
                else if n.same > 3, job.course != nil, let last = job.did.last?.line {      // a long task has more to it: another way, then without this part
                    circles = Circles(); escalate(); job.tried.append("\(last), four times, and the screen stayed the same")
                    guard job.canRecover() || job.course?.goOnWithoutIt("\(last). The same thing four times, and the screen stayed the same.") == true else { return await finish(job, .stuck(last, job.say("I did the same thing four times and the screen stayed the same.", "J’ai refait la même chose quatre fois et l’écran est resté le même."))) }
                }
                else if n.same > 3 { return await finish(job, .stuck(job.did.last!.line, job.say("I did the same thing four times and the screen stayed the same.", "J’ai refait la même chose quatre fois et l’écran est resté le même."))) }
                // Only numbers change. That is what a score or a quantity does, and also a clock on a page that leads nowhere.
                else if n.bare > (did.allSatisfy { Self.isMove($0.action) } ? Self.maxTurns : 25) { return await finish(job, .tooLong) }
            } else if job.acts == actsBefore, job.tapped == tapped, !rhythm(), case let s = "\(job.snapshot?.app.bundleID ?? "") \(job.reading ?? "") \(job.notes.count) \((reflex as? Listening)?.heard?.count ?? 0)\n", circles.idled(on: s + seen) {
                // Looking and waiting, back and forth, with nothing done and nothing new.
                switch end { case .look, .wait: job.tried.append("looked and waited many times, nothing changed on the screen"); guard job.canRecover() else { return await finish(job, .stuck("look", "")) }; default: break }
            } else if job.acts > actsBefore || job.tapped > tapped { circles.idle = [:] }
            // "Not completed: ..." is no success, whatever line it was written on.
            if case .done(let said) = end, job.dry.isEmpty, !job.pointing, job.marks.isEmpty, Self.unfinished(said, asked: job.request.text) || denied(said, job) { end = .cannot(said) }
            switch end {
            case .wait where !job.marks.isEmpty:
                if let e = await guide(job) { return await finish(job, e) }
                prompt = again(job) + "\nThe user has gone on, and this is the screen now. Show the next thing to press, or write done if nothing is left."
            case .nothing where !job.marks.isEmpty && job.pointing: return await finish(job, job.menus.isEmpty ? .done("") : await follow(job, ""))
            case .wait(0) where job.acts > actsBefore && job.did.last.map { Self.isMove($0.action) } ?? false:
                if let e = await pause(job, 0.4) { return await finish(job, e) }; prompt = again(job)      // an arrow key acts at once, and often changes only a score
            case .wait(let s): if let e = s > 0 ? await pause(job, s, idle: job.acts == actsBefore) : await settle(job) { return await finish(job, e) }; prompt = again(job)
            case .frozen(let n): guard let on = without(n, job) else { return await finish(job, end) }; prompt = on + "\n" + again(job)
            case .page(let t):
                if !job.hint.isEmpty { job.asks = job.asks.replacingOccurrences(of: job.hint, with: "") }      // the page writers have no marks to draw
                guard pages != nil else { prompt = again(job) + "\nNo page can be shown here. Answer in done."; continue }
                await endSheet(job)      // a page takes the place of the sheet
                if job.acts > 0 { _ = await look(job, "") }      // the last presses may have changed what is shown
                if DesignRequest.isDesign(job.request.text) { return await makeDesign(job, facts: job.facts, screen: screen(job)) }
                return await makePage(t.isEmpty ? PageRequest.title(job.request.text) : t, job, facts: job.facts, screen: screen(job))
            case .wrote(let t):
                await endSheet(job)
                // A text is there to read. Steps of a long task that are still open are said, never passed over.
                if let c = job.course, !c.open.isEmpty { return await finish(job, .cannot(c.close(t, job.l))) }
                return await finish(job, .done(t))
            case .list(let t, let said):
                await endSheet(job)
                if job.acts != actsBefore {      // the page it wants has only just been opened, so it has not been read yet
                    await show(job, .thinking(job.say("Looking", "Je regarde")))
                    if case .frozen(let n)? = await look(job, "") { return await finish(job, .frozen(n)) }
                    prompt = again(job) + "\nThis is the page now. If it holds the results, reply with list."
                    continue
                }
                if let out = await makeList(t.isEmpty ? PageRequest.title(job.request.text) : t, said, job) { return out }
                guard live(job) else { return await finish(job, .stopped) }
                prompt = again(job) + "\nNo table could be made from this page. Answer in done."
            case .see:
                job.wantsPicture = true
                if sight != nil, job.acts == actsBefore {      // it had one just now
                    if let e = fail(job, "no progress", job.say("No step came back.", "Aucune étape n'est revenue.")) { return await finish(job, e) }
                    prompt = again(job) + "\nYou have the picture. Do the next step with it."; continue
                }
                if let bad = await look(job, job.app?.name ?? job.pendingApp) { if case .failed = bad {} else { return await finish(job, bad) } }
                if let b = job.blind, b.app == job.snapshot?.app {
                    job.wantsPicture = false
                    if let e = fail(job, "see", b.why) { return await finish(job, e) }
                }
                prompt = again(job)
            case .world(let t):
                let said = await roam(job, t)
                guard live(job) else { return await finish(job, .stopped) }
                if job.reflexes > 40 { return await finish(job, .stuck("world", said)) }
                if case .frozen(let n)? = await look(job, "") { return await finish(job, .frozen(n)) }
                job.wantsPicture = true; prompt = ScreenText.neutral(said, limit: 1_500) + "\n" + again(job)
            case .listen:
                job.reflexes += 1
                let said = await openEar(job)
                guard live(job) else { return await finish(job, .stopped) }
                if job.reflexes > 40 { return await finish(job, .stuck("reflex", said)) }
                prompt = said + "\n" + again(job)
            case .reflex(let t):
                let said = await react(job, t)
                guard live(job) else { return await finish(job, .stopped) }
                if job.reflexes > 40 { return await finish(job, .stuck("reflex", said)) }
                if case .frozen(let n)? = await look(job, "") { return await finish(job, .frozen(n)) }
                prompt = ScreenText.neutral(said, limit: 2_500) + "\n" + again(job)
            case .sweep(let w):
                let said = await sweep(job, w); job.wantsPicture = true
                guard live(job) else { return await finish(job, .stopped) }
                prompt = said + "\n" + again(job)
            case .files(let p):
                let said = await readPapers(p, job)
                guard live(job) else { return await finish(job, .stopped) }
                if (job.course?.readings ?? 0) > 40 { return await finish(job, .stuck("files", said)) }
                if job.acts > actsBefore { _ = await look(job, "") }
                prompt = said + again(job)
            case .look(let n):
                if job.acts == actsBefore, lastLook == "\(n)#\(job.acts)#\(job.reading ?? "")" {        // it has just seen this: give the screen time to become something else
                    if let e = await settle(job) { return await finish(job, e) }
                    prompt = again(job); continue
                }
                lastLook = "\(n)#\(job.acts)#\(job.reading ?? "")"
                await show(job, .thinking(job.say("Looking", "Je regarde") + (n.isEmpty ? "" : " " + (job.l == .fr ? "" : "at ") + n)))
                if let bad = await look(job, n) {
                    escalate()
                    if case .failed(let why) = bad, let e = fail(job, "look " + n, why) { return await finish(job, e) }
                    if case .frozen(let n) = bad { guard let on = without(n, job) else { return await finish(job, bad) }; prompt = on + "\n" + again(job); continue }
                    if case .stopped = bad { return await finish(job, .stopped) }
                    guard case .failed(let why) = bad else { return await finish(job, bad) }
                    prompt = "Could not look there: \(ScreenText.neutral(why, limit: 300))\n" + again(job)
                } else { prompt = again(job) }
            case .failed(let why):
                escalate()
                _ = await look(job, job.pendingApp)     // fresh screen, fresh ids
                prompt = "The last step failed: \(ScreenText.neutral(why, limit: 300)). The lines after it were not run. Try another way.\n" + again(job)
            case .again(let why):       // not a miss: the window became something else before the step, and is read again already
                prompt = "The last step was not done: \(ScreenText.neutral(why, limit: 300)) The lines after it were not run. The screen below is fresh.\n" + again(job)
            case .slip(let what):
                if job.acts != actsBefore || job.snapshot == nil { _ = await look(job, job.pendingApp) }
                prompt = what + "\n" + again(job)
            case .deferred:
                passed += 1      // the quick one was picked by the user, so it is asked to do it itself first
                guard model === fast, job.strongOK, mine == nil || passed > 1 else {
                    if let e = fail(job, "no progress", job.say("No step came back.", "Aucune étape n'est revenue.")) { return await finish(job, e) }
                    prompt = again(job) + "\nDo it yourself, step by step. Do not defer."; continue
                }
                job.complex = true; model = strong; leading = false
                guard job.acts > actsBefore else { prompt = opening(job, job.facts); continue }
                // The quick model has done the first step. The strong one goes on from what it opened.
                await show(job, .thinking(job.say("Looking", "Je regarde")))
                if let bad = await look(job, job.pendingApp) {
                    guard case .failed(let why) = bad else { return await finish(job, bad) }
                    prompt = "Could not look there: \(ScreenText.neutral(why, limit: 300))\n" + again(job)
                } else { prompt = again(job) }
            case .model where deepest && model === mine && job.strongOK:      // the one that was picked does not answer
                await show(job, .thinking(Self.noDeep(job))); model = strong; _ = await look(job, ""); prompt = again(job)
            case .model(let why) where model === strong && job.strongOK && ClaudeAccess.shared.trouble(why) == nil && job.course?.survives() == true:
                _ = await look(job, ""); prompt = again(job)      // a new session, and everything it needs is in this prompt
            case .model(let why):
                modelErrors += 1
                if model === strong, job.strongOK { job.strongOK = false; model = fast; _ = await look(job, ""); prompt = again(job) + "\nDo it yourself, step by step. Do not defer." }   // keep going on the fast model
                else if modelErrors < 2 { _ = await look(job, ""); prompt = again(job) }
                else { return await finish(job, .model(why)) }
            case .done(let said):
                if job.pointing, !job.menus.isEmpty { return await finish(job, await follow(job, said)) }
                if job.pointing, !job.marks.isEmpty { return await finish(job, end) }
                if job.acts == 0, job.pointing { return await finish(job, end) }      // nothing was done, so there is nothing to check
                if !job.dry.isEmpty { return await finish(job, end) }                 // nothing changed on screen, so nothing to check
                // Costs nothing on any other page: only where the last look shows such a form is it looked at once more.
                func form() -> String? { Forms.waiting(job.snapshot, job.did.map { ($0.action, $0.seen) }, request: job.request.text) }
                if !job.formTold, form() != nil {
                    if job.acts > actsBefore { _ = await look(job, "") }
                    guard live(job) else { return await finish(job, .stopped) }
                    if let b = form() {
                        job.formTold = true
                        prompt = again(job) + "\nIt is not done yet: what is filled in on this page counts only once its one button, \u{201C}\(ScreenText.neutral(b, limit: 40))\u{201D}, is pressed. Correct what does not match the request, then press it as the last step. The user is asked first where that is needed."
                        continue
                    }
                }
                if let c = job.course, !c.steps.isEmpty {
                    if c.isSettled || c.isOutOfAudits { job.checked = c.open.isEmpty; let t = c.close(said, job.l); return await finish(job, c.missed.isEmpty && c.open.count * 2 < c.steps.count ? .done(t) : .cannot(t)) }
                    await show(job, .thinking(job.say("Checking", "Vérification")))
                    prompt = await checkPrompt(job); checkedAt = job.acts; escalate(); continue
                }
                if checkedAt == job.acts { job.checked = true; return await finish(job, .done(said)) }     // confirmed on a fresh screen, with no action since
                let alone = job.acts == 1 && !job.isWeb && !Complexity.needsCalculation(job.request.text) && !job.complex && checkedAt < 0 && !job.did[0].line.hasSuffix("no change seen yet")
                if alone, case .openApp(let n) = job.did[0].action, await appears(job, n) == false {
                    escalate()
                    if let e = fail(job, "open " + n, "\(n) did not open") { return await finish(job, e) }
                    prompt = again(job) + "\n\(ScreenText.neutral(n, limit: 80)) did not open. Check the name and try again."; continue
                }
                if alone, case .openApp(let n) = job.did[0].action, live(job) { await bringForward(n, job) }
                // One step in this very reply: nobody has seen yet what it did.
                let seen = !alone || job.acts == actsBefore ? true : await settled(job)
                guard live(job) else { return await finish(job, .stopped) }
                if alone && seen || (job.acts == 0 && FollowUp.isQuestion(job.request.text)) { return await finish(job, .done(said)) }
                // An answer read off the page that is on screen, after nothing but opening it, with every number and name found there again.
                if job.acts == actsBefore, checkedAt < 0, !job.complex, job.onlyOpenedPages, FollowUp.asksForFact(job.request.text), !Complexity.needsCalculation(job.request.text),
                   let s = job.snapshot, Grounded.holds(said, on: s, request: job.request.text) { trace("answer found on the page, no check turn"); return await finish(job, .done(said)) }
                checks += 1
                if checks > Self.maxChecks { return await finish(job, .stuck(job.say("confirm the result", "confirmer le résultat"), job.say("It still does not match after \(Self.maxChecks) checks.", "Le résultat ne correspond toujours pas après \(Self.maxChecks) vérifications."))) }
                await show(job, .thinking(job.say("Checking", "Vérification")))
                prompt = await checkPrompt(job); checkedAt = job.acts
                let hard = job.complex || job.touched.count > 1 || (job.acts > 4 && !Complexity.needsCalculation(job.request.text))
                if hard { escalate() }
            case .nothing:
                // The reply ended, the task did not. Only done or ask ends a task.
                if !job.dry.isEmpty { return await finish(job, .done("")) }
                if job.acts == actsBefore, job.course?.gotSomewhere() != true {
                    escalate()
                    if let e = fail(job, "no progress", job.say("No step came back.", "Aucune étape n'est revenue.")) { return await finish(job, e) }
                }
                let opened = job.pendingApp
                if let bad = await look(job, opened) {
                    if case .frozen(let n) = bad { guard let on = without(n, job) else { return await finish(job, bad) }; prompt = on + "\n" + again(job); continue }
                    guard case .failed(let why) = bad else { return await finish(job, bad) }
                    prompt = "Could not look there: \(ScreenText.neutral(why, limit: 300))\n" + again(job)
                } else { prompt = again(job) + "\nYour last reply ended without done. Do the steps that are left, then done." }
            case .ask(let q) where !job.choseEngine && ["search engine", "moteur de recherche", "moteurs de recherche"].contains(where: q.lowercased().contains):
                // The screen every new browser profile starts with. It is in the way of the task and not worth a question.
                job.choseEngine = true; _ = await look(job, "")
                prompt = again(job) + "\nDo not ask about the search engine. Select Google in the list, press the button that confirms it, then go on with the request."
            case .refused(let why) where Refusal.isCodedLink(why) && job.badLinks < 2:
                // Nothing was opened. Long made-up addresses look like keys. The link stays refused, the rest of the work goes on.
                job.badLinks += 1; escalate()
                prompt = again(job) + "\nThat address was refused and will stay refused: it held a long code, or many words joined together, which looks like a key. Never send it again on another site, and never copy or build addresses with codes in them. Use what is already on the screen, open the page of a site you know, or search with one or two short words, and go on with the parts of the request that are left."
            case .ask(let q) where job.acts > 0 && job.course?.waitWith(q) == true:
                job.askedTwice = true      // it is told there already to go on without asking when it can
                escalate(); _ = await look(job, ""); prompt = again(job)
            case .cannot(let q) where job.course?.goOnWithoutIt(q) == true:
                _ = await look(job, ""); prompt = again(job)
            case .stuck(let step, let why) where job.course?.goOnWithoutIt(step + ". " + why) == true:
                job.failsInARow = 0; job.failures = [:]; job.tried = []; job.agains = 0; job.recovered = false
                _ = await look(job, ""); prompt = again(job)
            case .ask(let q) where denied(q, job), .cannot(let q) where denied(q, job):
                // The button the user named is not there. The user decides what to press instead, unless it has come up meanwhile.
                _ = await look(job, "")
                guard live(job) else { return await finish(job, .stopped) }
                guard !job.askedTwice, job.strongOK, let s = job.snapshot, let n = missing(q, job), Named.isShown(n, s) else { return await finish(job, .ask(q)) }
                job.askedTwice = true; escalate(); prompt = again(job) + "\nA first look did not find \u{201C}\(ScreenText.neutral(n, limit: 80))\u{201D}, which may have come up since. Press it only if this screen shows a control with that name. If not, reply cannot|. Never press a similar one."
            case .cannot(let q) where !job.askedTwice && job.strongOK && model === fast:
                job.askedTwice = true; escalate(); await show(job, .thinking(job.say("Thinking", "Réflexion"))); _ = await look(job, "")
                prompt = again(job) + "\nA first try ended with: \(ScreenText.neutral(q, limit: 400))\n\(job.acts == 0 ? "Nothing has been tried yet, and the reason may come from an earlier request: a sign-in or an error seen then may be over. Go there and look first. " : "")If the request can still be carried out as it was asked, do it now. If not, reply cannot| with the reason in one short sentence. Never do something similar in its place."
            case .ask(let q) where !job.askedTwice && job.strongOK:
                // The strong model reads every question first. Most of them it can answer by going on; only a real one reaches the user.
                job.askedTwice = true; escalate(); await show(job, .thinking(job.say("Thinking", "Réflexion"))); _ = await look(job, "")
                prompt = again(job) + "\nA first look led to this question for the user: \(q)\nDo not ask it if a sensible person would just go on: the request already says yes to what it needs, such as opening the site again or starting a new game. Take the likeliest meaning and do the next step now. Ask only if a fact that only the user knows is missing. Never press something with another name than what the request names."
            case .ask, .cannot, .refused, .stuck, .stopped, .dailyLimit, .tooLong: return await finish(job, end)
            }
        }
        return await finish(job, .tooLong)
    }

    /// Opens the ear on the app that is played. It closes with the task.
    private func openEar(_ job: Job) async -> String {
        guard let ear = reflex as? Listening, !job.request.origin.isChat, let app = job.app, let s = job.snapshot, !gate.isBlocked(app) else { return "Sound cannot be listened to here. Go on without it." }
        await show(job, .thinking(job.say("Listening to \(app.name). Escape twice stops", "J’écoute \(app.name). Échap deux fois arrête")))
        if let no = await ear.listen(app: app, snapshot: s, request: job.request) { gate.log("listening refused", request: job.id); return "Not listening: \(no) Go on without it." }
        gate.log("listening to the app", request: job.id)
        return "Listening. What is said from now on stands in <heard> on every screen you get."
    }
    /// What the app said lately. Data, and only words: the sound stays on this Mac.
    private func heard(_ job: Job) -> String {
        guard let log = (reflex as? Listening)?.heard else { return "" }
        let now = Double(DispatchTime.now().uptimeNanoseconds) / 1e6, said = log.said(within: 45_000, now: now)
        let lines = said.suffix(14).map { String(format: "%.0f s ago: ", max(0, now - $0.at) / 1000) + ScreenText.neutral($0.text, limit: 300) }
        return "\n<heard>\n" + (lines.isEmpty ? "nothing yet" : lines.joined(separator: "\n")) + "\n</heard>"
    }

    /// Runs the model's rules in the fast loop on this Mac, or tells it which colours are where. Returns what happened, in Skyglide's own words.
    private func react(_ job: Job, _ line: String) async -> String {
        job.reflexes += 1
        guard let reflex, !job.request.origin.isChat, let app = job.app, let s = job.snapshot, !gate.isBlocked(app) else { return "reflex cannot be used here. Do it another way." }
        if line.lowercased() == "look" { return await reflex.glance(app: app, snapshot: s) ?? "The colours of this window cannot be looked at. Do it another way." }
        let plan: ReflexPlan
        do { plan = try ReflexPlan(line) } catch { return "These rules were not run. \((error as? ReflexProblem)?.text ?? ""). Write the whole line again." }
        let text = job.say("Watching \(app.name). Escape twice stops", "Je surveille \(app.name). Échap deux fois arrête")
        let r = await reflex.run(plan, app: app, snapshot: s, request: job.request, live: { [weak self] in !job.reins.stands && self?.live(job) ?? false },
                                 show: { [weak self] n in guard let self, self.live(job) else { return false }; await self.show(job, .acting(text, step: max(1, n), of: plan.presses)); return true })
        job.changedSince = true; job.tapped += r.presses; let told = r.line(); gate.log("reflex: " + told, request: job.id)
        trace("reflex \(r.presses) presses in \(String(format: "%.1f", r.seconds)) s, \(r.frames) frames, \(r.way), decided \(ReflexReport.middle(r.decided).map { String(format: "%.1f ms", $0) } ?? "-")")
        job.notes.append(told); return told
    }

    /// Lichess in blind mode has no board to play on. An earlier version of Skyglide could turn that on.
    private func showBoard(_ job: Job) async -> Bool {
        guard !job.leftBlind, live(job), let s = job.snapshot, s.window.lowercased().contains("lichess"), let b = s.elements.first(where: { $0.label.lowercased().hasSuffix("disable blind mode") }) else { return false }
        job.leftBlind = true
        guard await act(.press(element: b.id), job) == nil else { return true }
        let until = nowMs() + 5_000
        while nowMs() < until, live(job) { try? await Task.sleep(nanoseconds: 200_000_000); _ = await look(job, ""); if job.snapshot?.elements.contains(where: { $0.label.lowercased().hasSuffix("enable blind mode") }) == true { break } }
        return true
    }
    /// Whether the user asked to play here, with their own words and not to be shown.
    private func playsHere(_ job: Job) -> Bool {
        let said = GameScreen.withoutUrging(job.wants.joined(separator: " ").lowercased())
        return job.showing == .no && live(job) && !job.request.origin.isChat && said.range(of: "\\b(play|win|beat|solve|joue|jouer|gagne|gagner|bats|résous|résoudre|resous|resoudre)\\b", options: .regularExpression) != nil && said.range(of: "\\b(don['’]?t|do not|never|ne|jamais)\\b.{0,25}\\b(play|win|beat|solve|joue|jouer|gagne|gagner|bats|résous|résoudre)\\b", options: .regularExpression) == nil
    }
    /// A game that was in front before the request is only played when the request means it: "play Krillion" says nothing about the 2048 that happens to be open. A page the job itself has gone to is the right one.
    private func isMeant(_ job: Job, _ kind: GameScreen.Kind?, _ s: Snapshot) -> Bool {
        let at = s.app.bundleID + " " + s.address.prefix { $0 != "?" && $0 != "#" }; if job.firstAt == nil { job.firstAt = job.acts == 0 ? at : "" }
        return job.firstAt != at || GameScreen.isMeant(job.wants.joined(separator: "\n"), kind, s)
    }
    /// A 2048 the user wants played. Only the solver sends its arrow keys, never the model: without the board they would be blind.
    private func isTiles(_ job: Job) -> Bool {
        guard playsHere(job), let s = job.snapshot, s.elements.contains(where: \.isWeb) || !s.address.isEmpty else { return false }
        return job.unreadGame == "tiles" && job.unreadAt == Self.place(s) || GameScreen.names2048(s)
    }
    private static func place(_ s: Snapshot) -> String { let a = String(s.address.prefix { $0 != "?" && $0 != "#" }); return a.isEmpty ? s.window : a }
    /// The game that was left finished on the page makes way for a new one, once.
    private func newGame(_ job: Job) async -> Bool {
        guard job.newGames < 2 else { return false }; job.newGames += 1; var pressed = false
        for _ in 0..<2 {      // the button, and the question whether that is meant
            func isNew(_ e: ScreenElement) -> Bool { e.isWeb && e.role == "button" && e.frame != nil && GameScreen.has(GameScreen.fold(e.said), "^(n or r )?((start|begin) )?(a )?(new game|play again|try again|restart( game)?|nouvelle partie|rejouer|recommencer)( n or r)?$") }
            guard let s = job.snapshot, let b = s.elements.last(where: isNew), !pressed || GameScreen.has(GameScreen.fold(b.said), "^(start|begin|play|try|rest|re)") else { break }
            guard await act(.press(element: b.id), job) == nil else { break }
            pressed = true; try? await Task.sleep(nanoseconds: 700_000_000); guard live(job), await look(job, "") == nil else { break }
        }
        return pressed
    }
    /// The board in a picture of the window: where its squares are, whatever is written around them, and which side is below.
    private func chessMark(_ s: Snapshot, _ app: AppRef, _ game: ChessBoard, _ known: Bool?) async -> ScreenElement? {
        guard let (p, page) = await (reflex as? GameEyes)?.picture(of: app, s), let f = Lattice.chess(p, in: page), let below = known ?? ChessSight(p, f)?.holds(game) else { return nil }
        return ChessScreen.mark(f, whiteBelow: below)
    }
    /// A chess board against the computer: the whole game is played here, with no AI call. The page's own list of moves says where the game stands, or a picture of the board when there is none.
    private func playChess(_ job: Job) async -> AgentOutcome? {
        guard !job.chessOver, let app = job.app, let s0 = job.snapshot, playsHere(job), isMeant(job, nil, s0) else { return nil }
        let plain = ChessScreen(s0), text0 = plain == nil ? "" : s0.page
        guard plain != nil || GameScreen.isChess(s0) else { return nil }
        var known = ChessText.game(in: text0.isEmpty ? s0.page : text0) ?? ChessBoard()!, mark = await chessMark(s0, app, known, plain?.whiteBelow)
        func marked(_ s: Snapshot) -> Snapshot { mark.map { GameScreen.marked(s, $0) } ?? s }
        guard let first = ChessScreen(marked(s0)), first.ending == nil else { if job.unreadGame == nil { job.unreadGame = "chess"; job.unreadActs = job.acts }; return nil }
        job.chessOver = true; job.unreadGame = nil
        guard first.againstComputer else { return await finish(job, .ask(job.say("I only play chess against the computer. Using an engine against a person is cheating and can get your account closed.", "Je ne joue aux échecs que contre l'ordinateur. Utiliser un moteur contre une personne, c'est tricher."))) }
        let engine = ChessEngine(), mine = first.whiteBelow; engine.stopped = { [weak self] in self.map { !$0.live(job) } ?? true }
        var tried = 0, triedAt = -1, sentAt = 0.0, lost = 0, quiet = nowMs(), seen = -1, read = (page: "", game: ChessBoard()!), ponder: Task<Void, Never>?
        defer { ponder?.cancel() }
        func gone() async -> AgentOutcome? { lost += 1; if lost > 60 { return await finish(job, .stuck("look", job.say("The board is gone.", "L'échiquier a disparu."))) }; try? await Task.sleep(nanoseconds: 200_000_000); return nil }
        while live(job) {
            guard !gate.isBlocked(app), let now = try? await see(app, job) else { if let e = await gone() { return e }; continue }
            let s = marked(now); job.snapshot = s
            guard let board = ChessScreen(s) else { if let e = await gone() { return e }; continue }
            if board.page != read.page, let g = ChessText.game(in: board.page) { read = (board.page, g) }
            if read.game.ply > 0 { known = read.game }
            else if known.ply > 0 || mine == false || sentAt > 0 {      // no list of moves on this page: the picture of the board tells what was played
                if let (p, _) = await (reflex as? GameEyes)?.picture(of: app, now), let sight = ChessSight(p, board.frame) { for m in sight.moves(from: known, mine) ?? [] { known.make(m) } }
                else if known.ply > 0 { if let e = await gone() { return e }; continue }
            }
            let game = known, left = game.legal
            if board.ending != nil || left.isEmpty {
                let won = left.isEmpty && game.inCheck
                let text = won ? (game.white == mine ? job.say("Checkmate, the computer won", "Échec et mat, l'ordinateur a gagné") : job.say("Checkmate, I won", "Échec et mat, j'ai gagné")) : job.say("The game is over", "La partie est finie") + (board.ending.map { ": \($0)" } ?? "")
                return await finish(job, .done(text + job.say(" after \((game.ply + 1) / 2) moves.", " en \((game.ply + 1) / 2) coups.")))
            }
            lost = 0
            if game.ply != seen { seen = game.ply; quiet = nowMs() }
            guard game.white == mine else {
                // The page says it is our turn while no move can be read: say so, do not wait.
                if game.ply == 0, nowMs() - quiet > 8_000, ["your turn", "à vous de jouer"].contains(where: { s.window.lowercased().contains($0) }) { return await finish(job, .stuck("read", job.say("I cannot read the moves on this page.", "Je n'arrive pas à lire les coups sur cette page."))) }
                if nowMs() - quiet > 600_000 { return await finish(job, .stuck("wait", job.say("The computer has not moved for ten minutes.", "L'ordinateur n'a pas joué depuis dix minutes."))) }
                try? await Task.sleep(nanoseconds: 15_000_000); continue
            }
            if triedAt == game.ply {
                if nowMs() - sentAt < 1_200 { try? await Task.sleep(nanoseconds: 15_000_000); continue }      // the page has not written the move down yet
                tried += 1; if tried > 6 { return await finish(job, .stuck("move", job.say("The piece does not move when I drag it.", "La pièce ne bouge pas quand je la déplace."))) }
                if let m = await chessMark(now, app, game, mine) { mark = m; triedAt = -2; continue }      // the page may have scrolled
            } else if triedAt != -2 { tried = 0 }
            triedAt = game.ply
            ponder?.cancel(); await ponder?.value; ponder = nil
            let think = game.ply < 8 ? 0.25 : 0.7
            let t0 = nowMs(); guard let m = await Task.detached(priority: .userInitiated, operation: { engine.best(game, seconds: think) }).value, live(job) else { continue }
            trace("chess ply \(game.ply) \(m.text) depth \(engine.depth) score \(engine.score) in \(Int(nowMs() - t0)) ms")
            let end = await act(.drag(from: board.centre(m.from), to: board.centre(m.to), what: m.text), job)
            job.failsInARow = 0; job.failures = [:]
            if case .refused = end { return await finish(job, end!) }; if case .stopped = end { break }
            if end != nil { sentAt = 0; try? await Task.sleep(nanoseconds: 700_000_000); continue }      // the user has the mouse, or something covers the board
            if m.promotion != 0 { try? await Task.sleep(nanoseconds: 250_000_000); _ = await act(.drag(from: board.centre(m.to), to: board.centre(m.to), what: m.text), job) }
            sentAt = nowMs()
            let next = game.copy(); next.make(m); ponder = Task.detached(priority: .utility) { engine.ponder(next) }
        }
        return await finish(job, .stopped)
    }
    /// Small games with clear rules are played here too, with no AI call: known by what the page says and shows, never by its name. Nil leaves them to the model.
    private func playGame(_ job: Job) async -> AgentOutcome? {
        guard let app = job.app, let s0 = job.snapshot, playsHere(job) else { return nil }
        let place = String(s0.address.prefix { $0 != "?" && $0 != "#" }); if place != job.gameAt { job.gameAt = place; job.gameTries = 0; job.blindKeys = 0; job.games = []; if job.unreadGame != "chess" { job.unreadGame = nil } }
        guard job.gameTries < 4 else { return job.unreadGame == "tiles" && job.unreadAt == Self.place(s0) ? await finish(job, .cannot(unread(job))) : nil }
        let said = job.wants.joined(separator: "\n")
        for g in GameScreen.all(s0, named: said) where !job.games.contains(g.kind.rawValue) && isMeant(job, g.kind, s0) {
            var last: End?; job.playing = true; defer { job.playing = false }
            func sent(_ a: Action, _ s: Snapshot) async -> GamePlayer.Move {
                job.snapshot = s; last = await act(a, job); job.failsInARow = 0; job.failures = [:]
                switch last { case nil: return .ok; case .refused, .stopped, .tooLong: return .ended; default: return .missed }
            }
            let world = GamePlayer.World(see: { [self] in guard live(job), !gate.isBlocked(app), let s = try? await see(app, job) else { return nil }; job.snapshot = s; return s },
                                         picture: { [self] in await (reflex as? GameEyes)?.picture(of: app, $0) },
                                         click: { p, name, s in await sent(.drag(from: p, to: p, what: name), s) }, key: { k, s in await sent(.key(k), s) },
                                         write: { id, t, s in let m = await sent(.setText(element: id, t), s); return m == .ok ? await sent(.key("return"), s) : m },
                                         live: { [self] in live(job) }, french: job.l == .fr, trace: { [self] in trace($0) })
            let acts = job.acts, player = GamePlayer(g, s0, world, goal: g.kind == .tiles ? job.wants.lazy.reversed().compactMap(GamePlayer.goal).first : nil, after: g.kind == .tiles ? job.game : nil); player.mayTry = !job.triedKeys; let r = await player.play(); job.playing = false; if player.tried { job.triedKeys = true }; if g.kind == .tiles { job.game = player }; trace("game \(g.kind.rawValue): \(r), \(job.acts - acts) steps")
            switch r {
            case .over(let t): job.unreadGame = nil; return await finish(job, .done(t))
            case .stopped: if let last, live(job) { return await finish(job, last) }; return await finish(job, .stopped)
            case .unread(let why):
                job.gameTries = player.moves > 20 ? 1 : job.gameTries + 1; job.heldUp = why; job.unreadGame = g.kind.rawValue; job.unreadAt = Self.place(s0); job.unreadActs = job.acts
                if g.kind == .tiles, player.moves == 0, player.isStale, await newGame(job) { job.gameTries = 0; job.game = nil; return await playGame(job) }
                if job.acts == acts { if g.kind == .tiles { job.heldUpNew = why } else { job.wantsPicture = true; await show(job, .thinking(job.say("I cannot read this board exactly, so I play from a picture of it", "Je ne lis pas ce plateau exactement, je joue donc d’après une image"))) } }
                // A game that was going well is taken up again as soon as the way is clear. Any other is left to the model from here on.
                if job.acts > acts { if player.moves == 0, g.kind != .tiles { job.games.insert(g.kind.rawValue) }; _ = await look(job, ""); return nil }      // the board has changed: the model goes on from a new look
            }
        }
        return nil
    }
    private func unread(_ job: Job) -> String { let why = job.heldUp.isEmpty ? job.say("I cannot find its board", "je ne trouve pas son plateau") : job.heldUp; return job.say("I can see this is 2048, but \(why), so I stopped instead of pressing keys blindly.", "Je vois que c’est 2048, mais \(why). Je me suis arrêté plutôt que d’appuyer au hasard.") }
    static func isMove(_ a: Action) -> Bool { if case .key(let k) = a { return ["up", "down", "left", "right"].contains(k) }; return false }
    /// Steps that a screen answers a moment later.
    static func isAnswered(_ a: Action) -> Bool { switch a { case .press, .menu: return true; case .key: return !isMove(a); default: return false } }
    /// Every new or guest browser profile starts by asking for a search engine, with choices that have no names. Google, then the button that confirms it.
    private func passEngineChoice(_ job: Job) async -> Bool {
        func said(_ e: ScreenElement) -> [String] { [e.label, e.value ?? ""].map { $0.trimmingCharacters(in: .whitespaces).lowercased() } }
        guard !job.choseEngine, live(job), let s = job.snapshot, s.elements.contains(where: { !Set(said($0)).isDisjoint(with: ["choose your search engine", "choisissez votre moteur de recherche", "choisir votre moteur de recherche"]) }),
              let name = s.elements.firstIndex(where: { $0.axRole == "AXStaticText" && said($0).contains("google") }), let radio = s.elements[..<name].last(where: { $0.axRole == "AXRadioButton" }) else { return false }
        job.choseEngine = true
        guard await act(.press(element: radio.id), job) == nil else { return true }
        let until = nowMs() + 4_000
        while nowMs() < until, live(job) {
            _ = await look(job, "")
            if let now = job.snapshot, let b = now.elements.first(where: { !Set(said($0)).isDisjoint(with: ["set as default", "définir par défaut", "utiliser par défaut"]) }),
               !now.text.split(separator: "\n").contains(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("e\(b.id) ") && $0.hasSuffix(" disabled") }) {
                _ = await act(.press(element: b.id), job); try? await Task.sleep(nanoseconds: 700_000_000); _ = await look(job, ""); break
            }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
        return true
    }
    /// What a screen says, without what always runs, such as clocks and counters.
    static func mark(_ s: Snapshot) -> String { String((s.window + "\n" + s.text + "\n" + s.page).filter { !$0.isNumber }) }
    /// "Every 30 seconds": lets that time pass, then looks again. A new request, Stop or Escape ends it at once.
    private func pause(_ job: Job, _ seconds: Double, idle: Bool = false) async -> End? {
        // Only a request with a rhythm of its own expects the same screen again. Any other wait must not hide that the task goes in circles.
        let rhythm = Complexity.hasRhythm(job.wants.isEmpty ? job.request.text : job.wants.joined(separator: "\n"))
        await show(job, .thinking(seconds < 1 ? job.say("Playing", "Je joue") : !rhythm ? job.say("Waiting for the screen", "J’attends l’écran") : job.say("Next one in \(Int(seconds)) s", "Suite dans \(Int(seconds)) s")))
        let until = nowMs() + seconds * 1000, start = job.snapshot.map(Lines.of), ends = Complexity.waitsForTheEnd(job.wants.isEmpty ? job.request.text : job.wants.joined(separator: "\n"))
        if rhythm { job.timed = true }
        while nowMs() < until { try? await Task.sleep(nanoseconds: 100_000_000); guard live(job) else { return .stopped } }
        if case .failed(let why)? = await look(job, "") { return fail(job, "look", why) }
        // Nothing was done before this wait and nothing came of it: from here on it counts like any other wait for the screen.
        if idle, !rhythm || ends, live(job), let start, let now = job.snapshot { if Lines.of(now) == start { return await settle(job) }; job.unmoved = 0 }
        return live(job) ? nil : .stopped
    }
    /// Until something happens in that window, at most so long. Eyes that cannot tell let the time pass.
    private func nap(_ ms: Double, _ a: AppRef?, naming: String? = nil) async {
        if let a, let e = eyes as? WakingEyes, !gate.isBlocked(a) { await e.change(in: a, within: ms, naming: naming) } else { try? await Task.sleep(nanoseconds: UInt64(max(0, ms) * 1_000_000)) }
    }
    /// Two looks that agree say that a screen has come to rest only when some time lies between them.
    static let calm = 60.0
    /// Seconds a request such as "click Continue when it appears" waits. Stop or a new request ends it.
    static let longWait = 300.0
    /// Milliseconds: the shortest turn of such a wait, and how long a window may be away before it counts as closed.
    static let leastTurn = 50.0, goneFor = 5_000.0
    /// Presses the one control with this name as soon as it is there and switched on. `old` is the screen before the last step:
    /// a button of that name which was there already counts only once other controls have come and the screen is at rest, or "Next" would be pressed twice on one page.
    /// `pinned`: only in the window or on the page the user was looking at. A long wait must not press something elsewhere in the same app.
    private func press(when name: String, _ job: Job, old: Snapshot?, within seconds: Double, pinned: Bool = false) async -> End? {
        if job.app == nil, let e = await look(job, job.pendingApp) { return e }      // a page or an app that has only just been opened
        guard let a = job.app else { return .look(job.pendingApp) }
        let began = nowMs(), was = old.flatMap { WhenShown.find(name, in: $0) == .none ? nil : Lines.bones($0) }
        var said = false, s = job.snapshot, last: [String] = [], still = began, home: String?, gone: Double?
        while nowMs() - began < seconds * 1000 {
            let turn = nowMs()
            guard live(job) else { return .stopped }
            if job.reins.hasNews { if let s { job.snapshot = s }; return .look("") }      // the user has said more
            if gate.isBlocked(a) { return .failed("\(a.name) is blocked, do not try it again") }
            if said || s == nil || job.changedSince {
                s = try? await see(a, job)
                if s == nil, await eyes.app(named: a.name)?.pid != a.pid { return .again(job.say("\(a.name) was closed.", "\(a.name) a été fermé.")) }
            }
            if let s {
                var isNew = true
                if pinned {
                    if s.window.isEmpty, s.elements.isEmpty { if home != nil { gone = gone ?? turn; if turn - gone! > Self.goneFor { return .again(job.say("The window was closed.", "La fenêtre a été fermée.")) } } }
                    else { gone = nil; let here = WhenShown.place(s); if home == nil { home = here }; isNew = here == home }
                }
                if let was { let b = Lines.bones(s), now = nowMs(); if b != last { last = b; still = now }; isNew = isNew && b != was && now - still >= Self.calm }
                switch isNew ? WhenShown.find(name, in: s) : .none {
                case .one(let id): job.snapshot = s; job.app = a; job.loading = false; job.leaving = nil; trace("\(name) seen after \(Int(nowMs() - began)) ms"); return await act(.press(element: id), job)
                case .several: job.snapshot = s; job.app = a; return .again(job.say("Several things are called “\(name)”.", "Plusieurs choses s’appellent « \(name) »."))
                case .none: break
                }
            }
            if !said { said = true; await show(job, .thinking(job.say("Waiting for \(name)", "J’attends \(name)"))) }
            await nap(100, a, naming: name)
            // Whatever the eyes say, never more than 20 looks a second.
            let left = Self.leastTurn - (nowMs() - turn); if left > 0 { try? await Task.sleep(nanoseconds: UInt64(left * 1_000_000)) }
        }
        if let s { job.snapshot = s }
        return .again(job.say("“\(name)” has not appeared.", "« \(name) » n’est pas apparu."))
    }
    /// Waits until the screen has changed and come to rest: 2 s the first time, then 5, then 10. After three quiet waits the strong model gets one try.
    private func settle(_ job: Job) async -> End? {
        await show(job, .thinking(job.say("Waiting for the screen", "J’attends l’écran")))
        guard !job.loading, let a = job.app, let start = job.snapshot else { if case .failed(let why)? = await look(job, job.pendingApp) { return fail(job, "look", why) }; return nil }
        func shape(_ l: [String]) -> String { l.joined(separator: "\n").filter { !$0.isNumber } }
        let base = Lines.of(start), was = shape(base), asked = Complexity.waitsForTheEnd(job.wants.isEmpty ? job.request.text : job.wants.joined(separator: "\n"))
        // Asked to wait for the end of something, it watches without a model until the screen says more than another number.
        let wait = asked ? longest * 1000 : patience * [200, 500, 1000][min(job.unmoved + job.ticks, 2)], hold = min(1500, wait * 0.55), began = nowMs()
        var last = base, lastShape = was, changed = 0.0, still = 0.0, moves = [Int: (count: Int, at: Double)]()
        func over() -> End? { job.unmoved = 0; job.quiet = false; return nil }
        let log = (reflex as? Listening)?.heard, told = log?.count ?? 0; var words = told, wordAt = 0.0
        while nowMs() - began < wait {
            await nap(min(asked && nowMs() - began > 10_000 ? 500 : 100, wait / 10), a)
            guard live(job) else { return .stopped }
            // Somebody spoke and has paused: that is news too, although nothing moved.
            if let n = log?.count, n != words { words = n; wordAt = nowMs() } else if words > told, nowMs() - wordAt > 350 { return over() }
            if asked, job.reins.hasNews { return over() }      // the user has added something
            guard !gate.isBlocked(a), let s = try? await see(a, job) else { continue }
            let l = Lines.of(s), m = l == last ? lastShape : shape(l), now = nowMs(); job.snapshot = s; if m != lastShape { still = now }
            if m != was { if changed == 0 { changed = now }; if m == lastShape && now - still >= Self.calm || now - changed > 2500 { return over() } }
            else if l.count == base.count, last.count == base.count {
                // Only digits differ. A score or a price changes and stays; a counter that runs on every look is no news.
                if l != last { for i in l.indices where l[i] != last[i] { moves[i] = ((moves[i]?.count ?? 0) + 1, now) } }
                if moves.contains(where: { l[$0.key] != base[$0.key] && now - $0.value.at >= (asked && l[$0.key].range(of: "\\b100\\s?%", options: .regularExpression) == nil ? min(60_000, wait * 0.55) : hold) }) { return over() }
            }
            last = l; lastShape = m
        }
        if changed > 0 || last.count == base.count && moves.contains(where: { last[$0.key] != base[$0.key] && $0.value.count == 1 }) { return over() }
        job.quiet = true
        if asked { return .stuck("look", "") }
        // "Exporting 44%" still gets somewhere, for as long as it counts.
        if job.ticks < 30, last.count == base.count, moves.contains(where: { last[$0.key] != base[$0.key] && Lines.isProgress(last[$0.key]) }) { job.ticks += 1; return nil }
        job.unmoved += 1
        guard job.unmoved > 2 else { return nil }
        job.tried.append("waited three times, nothing changed on the screen")
        return job.canRecover() ? nil : .stuck("look", "")
    }

    private enum Answer { case settled, page(loading: Bool), lost, stopped }
    /// After a web button, Return or a menu item: goes on as soon as the screen has changed and two reads agree, or when nothing happened in time.
    private func answer(to w: Watch, _ job: Job) async -> Answer {
        guard let a = job.app, !gate.isBlocked(a) else { return .lost }
        let before = Lines.of(w.before), bones = Lines.bones(w.before)
        var first: [String]?, last: [String]?, changed = false, still = 0.0
        while true {
            guard live(job) else { return .stopped }
            guard let s = try? await see(a, job) else { return .lost }
            // A page that loads, or a new address, has its own way of waiting.
            let loading = PageState.of(s) == .loading && PageState.of(w.before) != .loading      // some pages never say they are done
            if s.elements.contains(where: \.isWeb), loading || Self.arrived(s, from: w.before) { return .page(loading: loading) }
            let l = Lines.of(s), now = nowMs(); if first == nil { first = l }
            // After typing in the same reply, the typed words alone are no answer.
            if w.mixed ? l != first! || Lines.bones(s) != bones : l != before { changed = true }
            if l != last { still = now }
            if changed && l == last && now - still >= Self.calm || now - w.at >= Self.answerWithin + (changed ? 500 : 0) || changed && last == nil && now - w.at >= Self.answerWithin {
                job.snapshot = s; job.pendingApp = ""; job.quiet = !changed && !w.mixed
                if !job.touched.contains(a) { job.touched.append(a) }
                return .settled
            }
            last = l
            await nap(70, a)
        }
    }
    /// After the one step of a simple request: true when the screen answered and shows its end, so no second turn is needed.
    /// False when nothing changed, or when it only opened a window, a form or a menu. What was typed or moved was read back by the hands themselves.
    private func settled(_ job: Job) async -> Bool {
        guard let a = job.did.last?.action else { return false }
        let pressed: String
        switch a {
        case .press(let id):
            let e = job.snapshot?.elements.first { $0.id == id }; pressed = e?.label ?? ""
            if let e, Lines.fields.contains(e.axRole) { return true }      // only the cursor was put there
        case .menu(let p): pressed = p.last ?? ""
        case .key, .scroll: pressed = ""
        default: return true
        }
        guard let before = job.watch?.before ?? job.snapshot else { return false }
        guard case .settled = await answer(to: job.watch ?? Watch(at: nowMs(), before: before, mixed: false), job), !job.quiet, let now = job.snapshot else { return false }
        return !Lines.opened(now, from: before, pressed: pressed)
    }
    /// Between two steps of a request that names an order: the wait it asks for, then the answer to the first step. Nil when the next one may go on.
    private func between(_ last: Action, _ next: Action, _ job: Job) async -> End? {
        let answered = Self.isAnswered(last)
        guard answered || Self.isAnswered(next), job.app?.bundleID.lowercased() != "com.apple.calculator" else { return nil }      // fields are filled one after the other, and Calculator's keys are always there
        let until = Complexity.pause(job.request.text).map { job.actedAt + $0 * 1000 }
        guard answered else { return await rest(until, job) }
        if job.watch == nil, let s = job.snapshot { job.watch = Watch(at: nowMs() - Self.answerWithin / 2, before: s, mixed: false) }      // an app of its own answers sooner than a page
        if let e = await look(job, "") { return e }      // looked at while the time runs, so the next step comes right on it
        return await rest(until, job)
    }
    /// Until that moment, or not at all when it has passed.
    private func rest(_ until: Double?, _ job: Job) async -> End? {
        guard let until else { return nil }
        while nowMs() < until { try? await Task.sleep(nanoseconds: UInt64(min(50, max(1, until - nowMs())) * 1_000_000)); guard live(job) else { return .stopped } }
        return nil
    }
    /// The answer says that the very button the user named is not on the screen.
    private func denied(_ said: String, _ job: Job) -> Bool { missing(said, job) != nil }
    /// One that was pressed was there: "Pressed Delete, the item is not in the list any more" is a good ending.
    private func missing(_ said: String, _ job: Job) -> String? {
        guard !FollowUp.isQuestion(job.request.text) else { return nil }
        let pressed = job.did.map { " " + Named.fold($0.line) + " " }
        return Named.controls(in: job.request.text).first { n in Named.isDenied(said, n) && !pressed.contains { $0.contains(" " + n + " ") } }
    }
    /// Another address in the same browser: the new page is here. An empty address means unknown.
    private static func arrived(_ s: Snapshot, from old: Snapshot?) -> Bool { old.map { $0.app == s.app && !$0.address.isEmpty && !s.address.isEmpty && $0.address != s.address } ?? false }

    private func screen(_ job: Job) -> String { if let s = job.snapshot, let c = job.course { c.learn(s, typed: Self.typed(job)) }; return (job.snapshot.map { ScreenText.wrap($0, about: job.reading ?? job.request.text, asked: job.reading != nil) } ?? "<screen>\nno window can be read\n</screen>") + (job.quiet ? "\nNothing on this screen has changed since the last step or wait. Do not repeat it as it was." : "") + unseen(job) + heard(job) }
    /// What the text of the screen leaves out, or why it cannot be shown.
    private func unseen(_ job: Job) -> String {
        guard eyes is SeeingEyes, job.showing != .only, let s = job.snapshot else { return "" }
        if let b = job.blind, b.app == s.app { return "\nNo picture of this window can be given: \(ScreenText.neutral(b.why, limit: 200)). Do not write see|." }
        return s.unnamed > 0 ? "\n\(s.unnamed) shapes or icons here have no name and no ID. see| shows them." : ""
    }
    private func again(_ job: Job) -> String { done(job) + Prompts.found(job.notes) + carried(job) + screen(job) + knowHow(job) + "\n" + words(job) + "\nContinue the same request. Do not repeat steps listed in <results>." + steer(job) }

    /// An opened app counts as opened once it is really running.
    /// The user sees the result. Passes the gate like any other step, but is not a step of the task.
    private func bringForward(_ name: String, _ job: Job) async {
        guard live(job), !job.request.origin.isChat, case .allowed(let ok) = await gate.review(.switchTo(name), app: nil, snapshot: nil, request: job.request), live(job) else { return }
        _ = try? await hands.perform(ok)
    }
    /// When a task worked in one app only, and the user has not gone elsewhere meanwhile, show that app.
    private func showResult(_ job: Job) async {
        let used = Set(job.did.filter { $0.action.needsScreen }.compactMap(\.saved.app))
        guard job.dry.isEmpty, used.count == 1, let name = used.first, let now = await eyes.frontApp(), now == job.front, now.name != name else { return }
        await bringForward(name, job)
    }

    /// For a sum that has been answered already.
    public var calculator: CalculatorSum { CalculatorSum(eyes: eyes, hands: hands, gate: gate) }
    /// Nil when Calculator does not look as expected. Nothing has been pressed then, so the model can take over.
    private func calculate(_ sum: Arithmetic, _ job: Job) async -> AgentOutcome? {
        job.asks = Prompts.ask(job.request.text)
        if await eyes.app(named: "Calculator") == nil {
            if let e = await act(.openApp("Calculator"), job) { return await finish(job, e) }
            guard await appears(job, "Calculator") else { return nil }
        }
        await bringForward("Calculator", job)
        if let e = await look(job, "Calculator") { if case .stopped = e { return await finish(job, e) }; return nil }
        func key(_ names: [String]) -> Int? {
            let b = job.snapshot?.elements.filter { $0.role == "button" && names.contains($0.label.lowercased()) } ?? []
            return b.count == 1 ? b[0].id : nil
        }
        guard sum.keys.allSatisfy({ key($0) != nil }), key(Arithmetic.equals) != nil else { return nil }
        for _ in 0..<2 {                                                       // "Clear" first, then "All Clear"
            guard let c = key(Arithmetic.allClear) ?? key(Arithmetic.clear) else { break }
            let whole = key(Arithmetic.allClear) != nil
            if let e = await act(.press(element: c), job) { return await finish(job, e) }
            if whole { break }
            if let e = await look(job, "Calculator") { return await finish(job, e) }
        }
        for k in sum.keys + [Arithmetic.equals] {
            guard let id = key(k) else { return await finish(job, .stuck(k[0], job.say("That key is gone.", "Cette touche a disparu."))) }
            if let e = await act(.press(element: id), job) { return await finish(job, e) }
        }
        for _ in 0..<8 {
            try? await Task.sleep(nanoseconds: 40_000_000)
            if let e = await look(job, "Calculator") { return await finish(job, e) }
            let seen = (job.snapshot?.elements.flatMap { [$0.label, $0.value ?? ""] } ?? []) + (job.snapshot?.text.components(separatedBy: .newlines) ?? [])
            if seen.contains(where: sum.matches) { return await finish(job, .done(sum.sentence(job.l))) }
        }
        return await finish(job, .stuck(job.say("check the result", "vérifier le résultat"), job.say("I get \(sum.sentence(job.l)), but Calculator shows something else.", "Je trouve \(sum.sentence(job.l)), mais Calculette affiche autre chose.")))
    }

    private func appears(_ job: Job, _ name: String) async -> Bool {
        let until = nowMs() + 3000
        while live(job), nowMs() < until {
            if await eyes.app(named: name) != nil { return true }
            try? await Task.sleep(nanoseconds: 40_000_000)
        }
        return !live(job)
    }

    /// Fresh looks at everything this task touched, the current app last so its ids are the live ones.
    private func checkPrompt(_ job: Job) async -> String {
        if !job.loading, job.watch == nil { try? await Task.sleep(nanoseconds: 120_000_000) }   // a loading page is waited for in look. Web pages and Calculator settle a moment later
        var others = ""
        let here = job.app ?? job.front
        for a in job.touched where a != here { if let s = try? await see(a, job) { job.course?.learn(s, typed: Self.typed(job)); others += ScreenText.wrap(s) + "\n" } }
        for n in Set(job.opened) where n != job.pendingApp && !job.touched.contains(where: { $0.name == n }) {
            if let a = await eyes.app(named: n), let s = try? await see(a, job) { others += ScreenText.wrap(s) + "\n" } else { others += "<screen>\n" + ScreenText.neutral(n, limit: 80) + " is not open\n</screen>\n" }
        }
        let missing = await look(job, job.snapshot == nil ? job.pendingApp : "")
        if missing != nil { job.snapshot = nil }
        let shown = done(job) + Prompts.found(job.notes) + others + screen(job) + "\n" + Prompts.changed(changes(job)) + carried(job) + words(job)
        if let c = job.course, !c.steps.isEmpty { return shown + steer(job) + c.audit() + Steadier.looseEnds(job.did.map { ($0.action, $0.line) }) }
        return shown + """

        Check the result. The screens above are fresh. Compare every part of the request with what they really show, and work out any number again yourself.\(FollowUp.isQuestion(job.request.text) || job.onlyOpenedPages ? " An answer must hold each thing that was asked for, or say that it was not found, and no number that you did not read or work out from what you read." : "")
        \(job.acts + job.tapped == 0 ? "Nothing has been done yet. " : "")If every part is met, reply only done|RESULT. If something is wrong or missing, fix it now. IDs come from the last screen only, use look for another app.
        """ + Steadier.looseEnds(job.did.map { ($0.action, $0.line) }) + Steadier.noAnswer(job.did.last.map { ($0.action, $0.line) })
    }

    /// What is kept for another page, and what code found when it compared what was written with this screen.
    private func carried(_ job: Job) -> String {
        if let s = job.snapshot { job.carried.see(s) }
        let l = [job.carried.listed].filter { !$0.isEmpty } + (job.snapshot.map(job.carried.compared) ?? [])
        return l.isEmpty ? "" : "<results>\n" + ScreenText.neutral(l.joined(separator: "\n"), limit: 2_000) + "\n</results>\n"
    }

    /// Nil when the steps led to another app or page, where a comparison says nothing.
    private func changes(_ job: Job) -> [String]? {
        guard let a = job.before, let b = job.snapshot, a.app == b.app, !Self.arrived(b, from: a) else { return nil }
        return Lines.changes(from: a, to: b)
    }

    // MARK: Turns

    private func turn(_ job: Job, _ model: ModelProvider, _ prompt: String, _ sight: Sight? = nil, quick: Bool = false, led: Flag? = nil, onAct: (@Sendable () -> Void)? = nil) async -> End {
        do { try gate.record(costUSD: 0, for: job.id) } catch { return .dailyLimit }
        var lines = LineSplitter(), end: End?
        let (stream, seen) = sight == nil ? await answers(job, model, prompt, quick: quick, leading: led != nil) : (model.turn(briefed(job, model, prompt), picture: sight), nil)      // a guess never saw the picture
        if sight != nil { job.briefed.insert(Self.key(model)) }
        if led?.isOn == true { await halt(model, job); return .look("") }       // the page was open before the planner had begun
        let shown = seen ?? job.snapshot, actsBefore = job.acts, ordered = Complexity.isOrdered(job.request.text)
        var pointed = false, waited = false, level = false       // level: a menu was opened on the way to a later name
        func slip(_ what: String) -> End { Self.slip(job, what) ?? fail(job, "grammar", what) ?? .failed(what) }
        var paper: TextSheet?; job.under = []
        func take(_ l: String) async {
            if paper != nil { for b in paper!.push(job.course?.fill(l).0 ?? l) { await lay(b, job) }; return }
            if case .done? = end { if Step.parse(l).map({ if case .invalid = $0 { return true } else { return false } }) ?? true { job.under.append(l) }; return }
            guard end == nil else { return }
            // The quick model's head start may be writing its step into the same course.
            if let c = job.course, let r = led == nil ? c.take(l, on: shown) : await job.mutex.run({ c.take(l, on: shown) }) {
                switch r { case .fine: break; case .slip(let w): end = slip(w); case .again: end = .look(""); case .prove(let id, let proof): end = await prove(id, proof, job, acted: job.acts > actsBefore); case .read(let p): end = papers == nil ? slip("Files cannot be read here without opening them.") : .files(p) }
                return
            }
            guard var s = Step.parse(l) else { return }
            // Exact texts go in after the line was read, so nothing in them can become a step.
            if let c = job.course { if case .act(let w) = s { let (a, bad) = c.fill(w); if let bad { end = slip(bad); return }; s = .act(a) } else if case .done(let t) = s { s = .done(c.fill(t).0) } }
            // The text goes over as it is, with every space. A model writes it out again, and sometimes a little differently.
            if case .copy(let from, let to) = s {
                guard let shown, case let found = Carried.text(of: from, on: shown), case .whole(let t) = found else { if let shown, case .cut = Carried.text(of: from, on: shown) { end = slip(Exact.cutOff(from)) } else { end = slip("e\(from) holds no text to copy.") }; return }
                s = .act(.setText(element: to, t))
            }
            if case .put(let to, let name) = s {
                guard let t = job.carried.value(name) else { end = slip("Nothing was kept as \(name). Use keep|ID|NAME on the page that shows it."); return }
                s = .act(.setText(element: to, t))
            }
            if case .ink(let p, let to) = s {
                guard let sight else { end = slip("A place needs a picture. Write see| first."); return }
                guard let c = sight.ink?(p) else { end = slip("No colour can be read at that place."); return }
                // As the field writes its own: with a sign in front, or without.
                let has = shown?.elements.first { $0.id == to }?.value ?? ""
                s = .act(.setText(element: to, (has.isEmpty || has.hasPrefix("#") ? "#" : "") + c))
            }
            // "Select File>Export" in a menu drawn on a page: the first name only opens the next level, and a press would already choose it.
            if case .act(.press(let id)) = s, eyes is SeeingEyes, let e = shown?.elements.first(where: { $0.id == id }), e.isWeb, Named.opensLevel(e.said, in: job.request.text) { s = .point(.hover, [.element(id)], e.said) }
            if case .point(.hover, let p, _) = s, case .element(let id)? = p.first, let e = shown?.elements.first(where: { $0.id == id }) { level = Named.opensLevel(e.said, in: job.request.text) }
            switch s {
            case .act(let written):
                var a = written
                if job.acts > actsBefore, Steadier.menuIsOpen(after: job.did.last?.saved, next: a) { end = .look(""); return }
                if Steadier.isOwnSlip(a, did: job.did.map(\.action), asked: (job.wants + [job.request.text]).joined(separator: "\n")) { end = slip(Steadier.leaveIt); return }
                if job.acts == 0, !job.orderTold, case .press(let id) = a, let shown, let e = NumberOrder.first(id, on: shown, request: job.request.text) { job.orderTold = true; end = slip("Nothing was pressed yet: by the order asked for, e\(e.id) \u{201C}\(ScreenText.neutral(e.said, limit: 20))\u{201D} comes first. Write all of them in one taps| line, in that order."); return }
                if job.acts == actsBefore { job.before = shown }
                else if ordered, a.needsScreen, !Self.isMove(a), let last = job.did.last?.action, let e = await between(last, a, job) { end = e; return }
                // A step before this one had to read the screen again, and this ID no longer means what the model saw.
                // Nor does one it never saw.
                if let id = a.element, let old = shown, let now = job.snapshot, now.takenAt != old.takenAt {
                    let there = old.elements.first(where: { $0.id == id }).flatMap { Self.same($0, in: old, now) }
                    guard there == id || ordered && there != nil else { end = .look(""); return }
                    a = a.with(element: there!)
                }
                onAct?()
                end = await job.mutex.run { led?.isOn == true ? .look("") : await self.act(a, job) }
            case .copy, .put, .ink: break      // became a step above
            case .secret, .saveSecret: end = await job.mutex.run { await self.secret(s, job) }
            case .keep(let id, let name): if let shown { if let why = job.carried.keep(id, as: name, on: shown) { end = slip(why) } } else { end = .look(job.pendingApp) }
            case .sweep(let w): end = job.pointing ? slip("The user asked to be shown, so nothing is moved.") : eyes is SeeingEyes ? .sweep(w) : slip("The mouse cannot be used here.")
            case .taps(let all, let what):
                guard eyes is SeeingEyes else { end = slip("The mouse cannot be used here. Work with the IDs."); return }
                if sight == nil, all.contains(where: { $0.element == nil }) { end = slip("A place needs a picture. Write see| first, or use an ID."); return }
                guard let now = job.snapshot, let old = shown else { end = .look(job.pendingApp); return }
                for id in all.compactMap(\.element) {
                    guard let was = old.elements.first(where: { $0.id == id }) else { end = slip("There is no item e\(id) on the latest screen."); return }
                    if now.takenAt != old.takenAt, Self.same(was, in: old, now) != id { end = .look(""); return }
                }
                if job.acts == actsBefore { job.before = shown }
                onAct?()
                end = await job.mutex.run { led?.isOn == true ? .look("") : await self.taps(all, what, sight, job) }
            case .when(let name):
                if job.pointing { end = slip("The user asked to be shown, so nothing is pressed."); return }
                onAct?(); let old = job.acts > actsBefore ? shown : nil
                end = await job.mutex.run { led?.isOn == true ? .look("") : await self.press(when: name, job, old: old, within: 20) }
            case .see: end = .see
            case .point(let kind, let path, let what):
                guard let e = eyes as? SeeingEyes else { end = slip("The mouse cannot be used here. Work with the IDs."); return }
                if sight == nil, path.contains(where: { $0.element == nil }) { end = slip("A place needs a picture. Write see| first, or use an ID."); return }
                guard let now = job.snapshot else { end = .look(job.pendingApp); return }
                for id in path.compactMap(\.element) {
                    guard let was = shown?.elements.first(where: { $0.id == id }), let old = shown else { end = slip("There is no item e\(id) on the latest screen."); return }
                    if now.takenAt != old.takenAt, Self.same(was, in: old, now) != id { end = .look(""); return }
                }
                let names = path.compactMap(\.element).compactMap { id in now.elements.first { $0.id == id }?.said }.filter { !$0.isEmpty }
                do {
                    let t = try await e.aim(kind, path, what: what.isEmpty ? names.joined(separator: " > ") : what, sight: sight?.id, in: now)
                    onAct?()
                    end = await job.mutex.run { led?.isOn == true ? .look("") : await self.act(.point(t), job) }
                } catch { let why = Self.explain(error); end = fail(job, "aim " + what, why, step: what) ?? .failed(why) }
            case .show(let id, let label):
                guard job.showing != .no else { end = slip("show| only points, and the user did not ask to be shown. Do the step itself."); return }
                if job.acts > actsBefore { end = .look(""); return }      // a step in this reply may have moved everything
                if !pointed { pointed = true; job.marks = []; job.menus = [:]; job.strokes = [] }           // the marks of this reply replace the ones before
                end = await point(at: id, label, job)
            case .showMenu(let path, let label):
                guard job.showing != .no else { end = slip("show| only points, and the user did not ask to be shown. Do the step itself."); return }
                if job.acts > actsBefore { end = .look(""); return }
                if !pointed { pointed = true; job.marks = []; job.menus = [:]; job.strokes = [] }
                end = await point(into: path, label, job)
            case .sketch(let shape, let ids, let label):
                guard job.showing != .no else { end = slip("\(shape.rawValue)| only draws, and the user did not ask to be shown. Do the step itself."); return }
                if job.acts > actsBefore { end = .look(""); return }
                if !pointed { pointed = true; job.marks = []; job.menus = [:]; job.strokes = [] }
                end = await sketch(shape, ids, label, job)
            case .look(let n): job.lookedFor = n; end = .look(n)
            case .wait(let s):
                // "Click ONE, wait 2 seconds, then click TWO", written in one reply: the time runs from the first step, and the next one follows at once.
                if s > 0, s <= 10, job.acts > actsBefore, Complexity.pause(job.request.text) != nil { waited = true; end = await rest(job.actedAt + s * 1000, job) } else { end = .wait(s) }
            case .read(let words): job.reading = words; end = .look("")
            case .note(let t): let n = String(t.prefix(500)); if !job.notes.contains(n) { job.notes.append(n); if job.notes.count > 80 { job.notes.removeFirst() } }
            case .ask(let q): end = .ask(q)
            case .page(let t): end = .page(t)
            case .text(let t): onAct?(); if led?.isOn == true { end = .look(""); return }; let p = TextSheet(t.isEmpty ? PageRequest.title(job.request.text) : t); paper = p; end = .wrote(p.title); await openText(p, job)
            case .list(let t, let said): end = .list(t, said)
            case .world(let t): end = job.pointing ? slip("The user asked to be shown, so nothing is pressed.") : .world(t)
            case .listen: end = job.pointing ? slip("The user asked to be shown, so nothing is pressed.") : .listen
            case .reflex(let t): end = job.pointing ? slip("The user asked to be shown, so nothing is pressed.") : .reflex(t)
            case .done(let t): end = job.acts > actsBefore && (level || Steadier.menuIsOpen(after: job.did.last?.saved, next: nil)) ? .look("") : .done(t)      // "Select File>Export" is not done when File is open
            case .cannot(let t): end = .cannot(t)
            case .deferToPlanner: end = .deferred
            case .invalid(let t):
                guard t.contains("|") else { return gate.log("ignored a line that is not an action", request: job.id) }
                end = slip("This line is not written as an action, so it was not run: \(ScreenText.neutral(t, limit: 100))\nWrite it again exactly as in the list of actions, with a bar between the parts and an ID from the screen below, then go on.")
            }
        }
        let t0 = nowMs(); var first = 0.0
        defer { trace("turn \(model.name) prompt \(prompt.count) chars, first text \(Int(first)) ms, whole \(Int(nowMs() - t0)) ms") }
        for await e in stream {
            guard live(job) else { await halt(model, job); if paper != nil { await closeText(job, cut: true) }; return .stopped }
            switch e {
            case .searching: break
            case .text(let t): if first == 0 { first = nowMs() - t0 }; for l in lines.push(t) { await take(l) }
            case .finished(let cost, _):
                if let l = lines.flush() { await take(l) }
                if paper != nil { for b in paper!.end() { await lay(b, job) }; if paper!.written == 0 { end = slip("Nothing was written under text|. Write the text itself on the lines below it.") } else { await closeText(job, cut: false); let last = paper!.ending; end = .wrote(!last.isEmpty && last.count <= 160 ? last : job.paged ? job.say("Here it is: ", "Voilà : ") + paper!.title : paper!.title) } }
                if let e = bill(job, cost) { return e }
            case .failed(let why): if paper != nil { await closeText(job, cut: true) }; return live(job) ? .model(why) : .stopped    // an unfinished line is never run
            }
        }
        return live(job) ? end ?? (waited ? .look("") : .nothing) : .stopped
    }

    // MARK: A text of its own

    /// The page opens with the first line of the text. Without a page, as in a chat, the text is the answer itself.
    private func openText(_ p: TextSheet, _ job: Job) async {
        guard let pages, !job.request.origin.isChat, live(job) else { return }
        await endSheet(job)
        job.paged = true
        await pages.begin(title: p.title, language: job.l); _ = await pages.add(p.opening)
    }
    private func lay(_ block: String, _ job: Job) async {
        guard job.paged, let pages else { if let t = TextSheet.plain(block) { job.under.append(t) }; return }
        guard live(job), lock.withLock({ current === job }) else { return }
        if job.wrote.count < 2_600, let t = TextSheet.plain(block) { job.wrote += (job.wrote.isEmpty ? "" : "\n") + t.prefix(2_600) }      // "make it shorter" needs the text
        _ = await pages.add(block)
    }
    private func closeText(_ job: Job, cut: Bool) async {
        guard job.paged, lock.withLock({ current === job }) else { return }
        await pages?.finish(note: cut ? job.say("Stopped here.", "Arrêté ici.") : nil)
    }
    /// An answer that the pill would cut off goes on a page whole. Returns the short line for the pill, or nil when it stays there.
    private func spread(_ t: String, _ job: Job) async -> String? {
        let whole = ([t] + job.under).joined(separator: "\n")
        guard !job.paged, let pages, job.marks.isEmpty, !job.request.origin.isChat, live(job) else { return job.under.isEmpty ? nil : whole }
        var p = TextSheet(PageRequest.title(job.request.text))
        job.paged = true
        await pages.begin(title: p.title, language: job.l); _ = await pages.add(p.opening)
        for l in TextSheet.unfold(whole).components(separatedBy: "\n") { for b in p.push(l) { _ = await pages.add(b) } }
        for b in p.end() { _ = await pages.add(b) }
        await pages.finish(note: nil)
        return TextSheet.gist(t) ?? job.say("The whole answer is on the page.", "La réponse entière est sur la page.")
    }

    /// Skyglide looks itself before it ticks a step. What was just done may take a moment to show. The model's own screen and IDs stay as they are.
    private func prove(_ id: String, _ proof: String, _ job: Job, acted: Bool) async -> End? {
        guard let c = job.course else { return nil }
        let tries = acted ? 4 : 1
        for n in 1...tries {
            guard live(job) else { return .stopped }
            var here = job.app; if here == nil, !job.pendingApp.isEmpty { here = await eyes.app(named: job.pendingApp) }
            var all: [Snapshot] = []
            // What is gone must be gone everywhere this task has looked, and a window that cannot be read proves nothing.
            let gone = Course.gone(proof) != nil, apps = ([here].compactMap { $0 } + (gone || n == tries ? job.touched.filter { $0 != here } : [])).filter { !gate.isBlocked($0) }
            for a in apps { if let s = try? await see(a, job) { all.append(s) } }
            if gone, all.count < apps.count { all = [] }
            let left = c.open.count, shown = all
            if await job.mutex.run({ c.tick(id, proof, on: shown, last: n == tries) }) { if c.open.count < left { job.recoveries = 0 }; return nil }
            if n < tries { try? await Task.sleep(nanoseconds: 120_000_000) }
        }
        return nil
    }
    /// Ends the turn of this task. When a newer request has taken over, the turn under way is its own, and the old one has been ended already.
    private func halt(_ model: ModelProvider, _ job: Job) async { if lock.withLock({ current == nil || current === job }) { await model.interrupt() } }

    // MARK: Mathematics

    /// Tests and the bench put their own model here.
    public var mathModel: (@Sendable () -> ModelProvider)? { didSet { solver = mathModel.map { m in MathWriter(make: { m() }) } ?? MathWriter() } }

    /// Nil when this is no question of mathematics after all.
    private func mathematics(_ text: String, _ job: Job, _ past: Past?) async -> AgentOutcome? {
        let paged = pages != nil && !job.request.origin.isChat, l = MathQuick.tongue(text, job.l)
        let mine: @Sendable () -> Bool = { [self] in lock.withLock { current === job } }
        func open(_ title: String) async { guard paged, live(job), mine() else { return }; job.paged = true; lock.withLock { pageOf = job }; await pages?.begin(title: title, language: l) }
        if let a = MathQuick.answer(text, job.l) {
            job.asks = Prompts.ask(text); job.wants = [text]
            if !a.blocks.isEmpty, paged { await open(job.say("Working it out", "Je calcule")); for b in a.blocks { await lay(b, job) }; await closeText(job, cut: false) }
            return await finish(job, .done(a.text))
        }
        guard MathRequest.wants(text) else { return nil }
        job.asks = Prompts.ask(text); job.wants = [text]
        do { try gate.record(costUSD: 0, for: job.id) } catch { return await finish(job, .dailyLimit) }
        await show(job, .thinking(job.say("Working it out", "Je calcule")))
        var limit: End?
        let ask = (past.map { "<earlier>\n" + ScreenText.neutral("\($0.asks)\n\($0.ending)", limit: 2_000) + "\n</earlier>\n" } ?? "") + job.asks + (l == .fr ? "\nWrite everything in French, vous form, with decimal commas in answer and say." : "\nWrite everything in English.")
        let end = await solver.solve(ask, l, live: { [self] in live(job) && mine() }, onCost: { if let e = bill(job, $0) { limit = e } }, begin: { await open(job.say("Writing the steps", "J’écris les étapes")) }, block: { b in if paged { await lay(b, job) } })
        guard live(job) else { if job.paged { await closeText(job, cut: true) }; return await finish(job, .stopped) }
        switch end {
        case .notMath, .absent: return nil
        case .stopped: return await finish(job, .stopped)
        case .failed(let why): if job.paged { await closeText(job, cut: true) }; return await finish(job, .model(why))
        case .solved(let answer, let check, _):
            await closeText(job, cut: false)
            let remark: String = switch check {
            case .agrees: ""
            // The check found something else twice: that is more than a missing check.
            case .differs: l == .fr ? " (attention : un second calcul trouve un autre résultat)" : " (careful: a second calculation finds a different result)"
            case .unknown: MathRequest.isProof(text) ? "" : l == .fr ? " (pas vérifié par un second calcul)" : " (not checked by a second calculation)"
            }
            return await finish(job, limit ?? .done(answer + remark))
        }
    }

    /// The window opens at once and fills as the writer goes.
    private func makePage(_ title: String, _ job: Job, facts: String, screen: String) async -> AgentOutcome {
        guard let pages else { return await finish(job, .failed("no page")) }
        do { try gate.record(costUSD: 0, for: job.id) } catch { return await finish(job, .dailyLimit) }
        /// A newer request may already have its own page and its own turn. An old one leaves both alone.
        let mine: @Sendable () -> Bool = { [self] in lock.withLock { current === job } }
        await show(job, .thinking(job.say("Writing your page", "Je prépare la page")))
        guard live(job) else { return await finish(job, .stopped) }
        job.paged = true; lock.withLock { pageOf = job }
        /// Replaced by a newer request that shows no page: this one is still on the screen and must say that it ended.
        let left: @Sendable () -> Bool = { [self] in lock.withLock { pageOf === job } }
        await pages.begin(title: title, language: job.l)
        var limit: End?
        let prompt = Prompts.results(job.lines) + Prompts.found(job.notes, writers: true) + (screen.isEmpty && facts.isEmpty && job.earlier.isEmpty ? "" : Prompts.opening(screen: screen, facts: facts, earlier: job.earlier) + "\n") + Prompts.now() + job.asks + Prompts.pageLanguage(job.request.text, job.l)
        // The fast model is warm, so there is something true to read while the page is thought through.
        let first = Flag(true), head = Task { [self] in
            var said = ""
            guard live(job), mine() else { return }
            for await e in fast.turn(prompt + Prompts.quick) {
                if case .text(let t) = e { said += t }
                if case .finished(let c, _) = e {
                    _ = bill(job, c)
                    if case .done(let t)? = said.split(separator: "\n").lazy.compactMap({ Step.parse(String($0)) }).first(where: { if case .done = $0 { return true }; return false }), !t.isEmpty, first.isOn, live(job) { await pages.quick(t) }
                }
            }
        }
        let end = await writer.write(prompt, offline: isPrivate(), live: { [self] in live(job) && mine() }, shape: .of(job.request.text), graphs: PageOrder.wantsGraphs(job.request.text, .of(job.request.text)), onCost: { if let l = bill(job, $0) { limit = l } },
                                     late: { [gate, id = job.id] in try? gate.record(costUSD: $0, for: id) },
                                     step: { if live(job), mine() { await pages.step($0) } },
                                     block: { guard live(job), mine() else { return false }; first.set(false); return await pages.add($0) })
        first.set(false)
        if mine() { await fast.interrupt() }
        await head.value
        switch end {
        case .done(_, let t) where live(job) && mine():
            await pages.finish(note: nil)
            return await finish(job, limit ?? .done(job.say("Your page is ready: ", "Votre page est prête : ") + (t ?? title)))
        case .done:      // cut short after its first parts: not ready, and the window must not go on saying that it is being built
            if !mine() { try? await Task.sleep(nanoseconds: 1_500_000_000) }
            if mine() || left() { await pages.finish(note: job.say("Stopped here.", "Arrêté ici.")) }
            return await finish(job, .stopped)
        case .failed(let why):
            if !mine() { try? await Task.sleep(nanoseconds: 1_500_000_000) }      // the newer request may be opening its own page
            if mine() || left() { await pages.finish(note: live(job) ? job.say("The page could not be finished. Ask again to retry.", "La page n’a pas pu être terminée. Redemande pour réessayer.") : job.say("Stopped here.", "Arrêté ici.")) }
            return await finish(job, live(job) ? .model(why) : .stopped)
        }
    }

    /// One designed thing on the page, drawn while it is written, then measured and set right once.
    private func makeDesign(_ job: Job, change old: DesignWriter.Design? = nil, facts: String, screen: String) async -> AgentOutcome {
        guard let pages else { return await finish(job, .failed("no page")) }
        do { try gate.record(costUSD: 0, for: job.id) } catch { return await finish(job, .dailyLimit) }
        let mine: @Sendable () -> Bool = { [self] in lock.withLock { current === job } }, left: @Sendable () -> Bool = { [self] in lock.withLock { pageOf === job } }
        let text = job.request.text; job.wants = [text]; job.asks = Prompts.ask(text)
        await show(job, .thinking(old == nil ? job.say("Drawing your design", "Je dessine votre création") : job.say("Changing your design", "Je change votre création")))
        guard live(job) else { return await finish(job, .stopped) }
        // A change said while the first drawing is still being made has nothing to change yet: both wishes go into one.
        let asked = (old?.asked ?? []) + [text], half = old?.body.isEmpty == true, first = asked.first { DesignRequest.isDesign($0) } ?? text
        let brief = old.map { b in ["square", "carré", "landscape", "paysage", "portrait", "vertical", "horizontal"].contains { text.lowercased().contains($0) } ? DesignRequest.size(b.brief.kind, text) : b.brief } ?? DesignRequest.brief(first) ?? .init(kind: .poster, width: 1200, height: 1697)
        let title = old?.title ?? DesignRequest.title(first), french = old?.french ?? Prompts.designLanguage(text, job.l).contains("French")
        job.paged = true; lock.withLock { pageOf = job }
        if old == nil || half { await pages.begin(title: title, language: job.l) }
        let words = half ? asked.map(Prompts.ask).joined(separator: "\n") : (asked.count > 1 ? "<earlier>\n" + ScreenText.neutral(asked.dropLast().suffix(8).joined(separator: "\n"), limit: 3_000) + "\n</earlier>\n" : "") + job.asks
        let resized = old.map { $0.brief != brief && !half } ?? false
        let prompt = Prompts.results(job.lines) + Prompts.found(job.notes, writers: true) + (screen.isEmpty && facts.isEmpty ? "" : Prompts.opening(screen: screen, facts: facts, earlier: "") + "\n") + Prompts.now() + words
            + (resized ? "\nThe format is new: \(brief.width) by \(brief.height) pixels. Send the whole design, laid out again for it." : "") + (old != nil && !half ? (french ? "\nThe words on it stay in French." : "") : Prompts.designLanguage(first, job.l))
        var limit: End?
        let end = await designer.write(prompt, .init(brief: brief, title: title, asked: asked, french: french, at: Date(), chat: job.request.origin.isChat), from: half ? nil : old, live: { [self] in live(job) && mine() }, onCost: { if let l = bill(job, $0) { limit = l } },
                                       late: { [gate, id = job.id] in try? gate.record(costUSD: $0, for: id) }, step: { if live(job), mine() { await pages.step($0) } },
                                       show: { guard live(job), mine() else { return false }; return await pages.add($0) }, faults: { live(job) && mine() ? await pages.faults() : [] })
        switch end {
        case .done(let missing) where live(job) && mine():
            await pages.finish(note: nil)
            let few = brief.wanted > brief.slides && brief.kind == .deck && (old == nil || half) ? job.say(". It has \(brief.slides) slides, not \(brief.wanted): that is the most I make at once", ". Il y a \(brief.slides) diapos, pas \(brief.wanted) : c’est le maximum en une fois") : ""
            let more = few + (missing.map { job.say(". Still missing: ", ". Il manque : ") + $0 } ?? "")
            return await finish(job, limit ?? .done((old == nil || half ? job.say("Your design is ready: ", "Votre création est prête : ") : job.say("Changed: ", "C’est changé : ")) + title + more))
        case .done, .failed("stopped"):
            if !mine() { try? await Task.sleep(nanoseconds: 1_500_000_000) }
            if mine() || left() { await pages.finish(note: job.say("Stopped here.", "Arrêté ici.")) }
            return await finish(job, .stopped)
        case .failed(let why):
            if mine() || left() { await pages.finish(note: job.say("The design could not be finished. Ask again to retry.", "La création n’a pas pu être terminée. Redemande pour réessayer.")) }
            return await finish(job, live(job) ? .model(why) : .stopped)
        }
    }

    /// Every result on the page in front, as a table. Nil when the page holds no list, and then no window opens either.
    private func makeList(_ title: String, _ said: String, _ job: Job) async -> AgentOutcome? {
        guard let pages else { return said.isEmpty ? nil : await finish(job, .done(said)) }
        do { try gate.record(costUSD: 0, for: job.id) } catch { return await finish(job, .dailyLimit) }
        await show(job, .thinking(job.say("Making the table", "Je prépare le tableau")))
        // Prices can still be arriving, so the page is read once more, and given a moment when it says it is not done.
        if let a = job.app ?? job.front, !gate.isBlocked(a) {
            let until = nowMs() + 4000
            repeat {
                guard live(job) else { return nil }
                if let s = try? await see(a, job) { job.snapshot = s; if !PageState.isFilling(s), PageState.of(s) != .loading { break } }
                try? await Task.sleep(nanoseconds: 200_000_000)
            } while nowMs() < until
        }
        guard live(job), let s = job.snapshot else { return nil }
        let source = ListWriter.source(s), page = ListWriter.Page(source), french = Prompts.answerIn(job.request.text, job.l).contains("French")
        let mine: @Sendable () -> Bool = { [self] in lock.withLock { current === job } }
        var cut = JSONBlocks(), head: (json: String, count: Int)?, rows = Set<[String]>(), order: [[String]] = [], left = 0, limit: End?, bad = false
        func take(_ b: String) async {
            guard live(job), mine() else { return }
            if head == nil { if JSONBlocks.kind(b) == "grid" { head = ListWriter.columns(b) }; return }
            guard let h = head, let raw = ListWriter.row(b, h.count), !ListWriter.isSummary(raw[0]) else { return }
            let r = ListWriter.copied(raw, h.json, on: page)
            guard !rows.contains(r) else { return }
            guard ListWriter.holds(r, on: page) else { left += 1; return }
            if rows.isEmpty {       // the window opens with its first row, never empty
                job.paged = true
                lock.withLock { pageOf = job }; await pages.begin(title: title, language: french ? .fr : .en); _ = await pages.add(h.json)
            }
            rows.insert(r); order.append(r)
            if let j = ListWriter.json(["t": "row", "c": r]) { _ = await pages.add(j) }
        }
        for await e in fast.turn(ListWriter.prompt(title, source, job.asks, french: french)) {
            guard live(job) else { await halt(fast, job); break }
            switch e {
            case .searching: break
            case .text(let t): for b in cut.push(t) { await take(b) }
            case .finished(let c, _): limit = bill(job, c)
            case .failed: bad = true
            }
        }
        trace("table from \(source.count) chars: \(rows.count) rows, \(left) left out")
        guard live(job) else { if mine(), !rows.isEmpty { await pages.finish(note: job.say("Stopped here.", "Arrêté ici.")) }; return await finish(job, .stopped) }
        guard !rows.isEmpty else { return limit == nil ? nil : await finish(job, limit!) }
        var note: [String] = []
        if left > 0 { note.append(french ? "\(left) résultat\(left > 1 ? "s" : "") de la page non repris : je n’ai pas pu les vérifier." : "\(left) result\(left > 1 ? "s" : "") on the page left out, because I could not check \(left > 1 ? "them" : "it").") }
        if bad { note.append(french ? "Le tableau est peut-être incomplet." : "The table may be incomplete.") }
        await pages.finish(note: note.isEmpty ? nil : note.joined(separator: " "))
        let count = job.say("\(rows.count) results in the table.", "\(rows.count) résultats dans le tableau.")
        let low = ListWriter.wantsMoreThanPrice(job.request.text) ? "" : ListWriter.cheapest(order, head?.json ?? "").map { job.say("The cheapest is \($0[0]) at \($0[1]). ", "Le moins cher : \($0[0]) à \($0[1]). ") } ?? ""
        return await finish(job, limit ?? .done(!said.isEmpty && (low.isEmpty || !ListWriter.claimsCheapest(said)) && Grounded.holds(ListWriter.withoutLimit(said, job.request.text), on: s, request: job.request.text) ? said + " " + count : low + count))
    }

    private func bill(_ job: Job, _ cost: Double) -> End? {
        job.cost += cost
        do { try gate.record(costUSD: cost, for: job.id); return nil } catch { return .dailyLimit }
    }

    /// The planner thinks while the fast model opens what will clearly be needed. The first planned action ends the head start.
    /// When it opens the page the work starts on, the planner starts again from that page: the old screen has nothing more to tell.
    private func ledTurn(_ job: Job, _ prompt: String) async -> End {
        let open = Flag(true), paged = Flag(false), fast = self.fast
        let (stream, _) = await answers(job, fast, prompt + Prompts.lead, quick: true)
        let lead = Task { [self] in
            var lines = LineSplitter()
            func take(_ l: String) async {
                guard case .act(let a)? = Step.parse(l) else { return }
                if a.isSafeStart { await job.mutex.run { if open.isOn, live(job) { _ = await act(a, job, lead: true) } }; return }
                switch a { case .openURL, .openLink: break; default: return }
                let went: Bool = await job.mutex.run {
                    guard open.isOn, live(job), await act(a, job, lead: true) == nil, job.dry.isEmpty, let i = job.leadDone.lastIndex(of: a) else { return false }
                    job.leadDone.remove(at: i); moved(job, a); paged.set(true); return true
                }
                if went, open.set(false) { await halt(strong, job) }
            }
            for await e in stream {
                guard live(job) else { if case .finished(let c, _) = e { _ = bill(job, c) }; return }
                // Its work is over, but what it cost still counts: read on to the end, which comes at once.
                if !open.isOn, case .text = e { if paged.isOn { await halt(fast, job) }; continue }
                switch e {
                case .searching: break
                case .text(let t): for l in lines.push(t) { await take(l) }
                case .finished(let c, _): if open.isOn, let l = lines.flush() { await take(l) }; _ = await job.mutex.run { bill(job, c) }
                case .failed: return
                }
            }
        }
        let end = await turn(job, strong, prompt, led: paged) { if open.set(false) { Task { await self.halt(fast, job) } } }
        if open.set(false) { lead.cancel(); await halt(fast, job) }
        await lead.value
        if paged.isOn, live(job) { return .look("") }
        return end
    }

    /// A line that cannot be used is corrected three times in a row without counting as a miss.
    private static func slip(_ job: Job, _ what: String) -> End? { job.slips += 1; return job.slips <= 3 ? .slip(what) : nil }

    // MARK: Pointing

    /// Draws one more number on a real control of the latest screen. Never goes near Hands or the gate.
    private func point(at id: Int, _ label: String, _ job: Job) async -> End? {
        guard live(job) else { return .stopped }
        guard job.marks.count < 5 else { return nil }
        let e: ScreenElement, r: CGRect
        switch await place(id, job) { case .success(let p): (e, r) = p; case .failure(let no): return no.end }
        guard !job.marks.contains(where: { $0.rect == r }) else { return nil }
        job.marks.append(ScreenMark(number: job.base + job.marks.count + 1, label: label.isEmpty ? ShowMe.label(e.label) : label, rect: r))
        job.slips = 0; await draw(job, strokes: false)
        return nil
    }
    /// A free stroke, under the same rules as a mark. Its place always comes from controls that were read.
    private func sketch(_ shape: ScreenStroke.Shape, _ ids: [Int], _ label: String, _ job: Job) async -> End? {
        guard live(job) else { return .stopped }
        guard job.strokes.count < 4 else { return nil }
        var at: [CGRect] = []
        for id in ids { switch await place(id, job) { case .success(let p): at.append(p.1); case .failure(let no): return no.end } }
        guard let first = at.first else { return nil }
        let new = shape == .arrow ? ScreenStroke(.arrow, first, to: at.last, label: label) : ScreenStroke(shape, at.reduce(CGRect.null) { $0.union($1) }, label: label)
        guard !job.strokes.contains(new) else { return nil }
        job.strokes.append(new); job.slips = 0; await draw(job, marks: false)
        return nil
    }
    private struct NoPlace: Error { let end: End }
    /// Where a control is, when something may be drawn on it now.
    private func place(_ id: Int, _ job: Job) async -> Result<(ScreenElement, CGRect), NoPlace> {
        guard let s = job.snapshot, !gate.isBlocked(s.app), let e = s.elements.first(where: { $0.id == id }), let r = e.frame, r.width > 1, r.height > 1 else {
            let why = "no item e\(id) with a place on the latest screen"
            if job.marks.isEmpty, job.strokes.isEmpty { await clearMarks() }       // those of an earlier reply
            return .failure(NoPlace(end: fail(job, "show", why) ?? .failed(why)))
        }
        // Where the user is now, not when they asked: a mark must never land on another app, least of all a blocked one.
        let front = await eyes.frontApp()
        guard front == nil || front == s.app else { return .failure(NoPlace(end: Self.slip(job, "That app is not in front, so nothing can be shown on it. Say in done which app to open.") ?? .stuck(job.say("point at it", "le montrer"), job.say("\(s.app.name) is not in front.", "\(s.app.name) n’est pas au premier plan.")))) }
        return .success((e, r))
    }
    /// The one thing done for somebody who wants to be shown: bring the right app in front, before anything is marked.
    private static func opensForShowing(_ a: Action, _ job: Job) -> Bool {
        guard job.showing == .only, job.marks.isEmpty, job.guided == 0, job.acts < 2 else { return false }
        switch a { case .openApp, .switchTo: return true; default: return false }
    }
    /// The same for something in the menu bar. The mark starts on the menu's name.
    private func point(into path: [String], _ label: String, _ job: Job) async -> End? {
        guard live(job) else { return .stopped }
        guard job.marks.count < 5 else { return nil }
        guard let s = job.snapshot, !gate.isBlocked(s.app) else { return .look("") }
        let front = await eyes.frontApp()
        guard front == nil || front == s.app else { return Self.slip(job, "That app is not in front, so nothing can be shown on it.") ?? .stuck(job.say("point at it", "le montrer"), job.say("\(s.app.name) is not in front.", "\(s.app.name) n’est pas au premier plan.")) }
        guard let r = await hands.target(of: .menu(path), in: s), r.width > 1 else {
            return Self.slip(job, "\(s.app.name) has no menu called \(ScreenText.neutral(path[0], limit: 40)). Use the names this app shows.") ?? .stuck(job.say("point at it", "le montrer"), job.say("I could not find that menu.", "Je n’ai pas trouvé ce menu."))
        }
        let n = job.base + job.marks.count + 1
        job.menus[n] = path; job.marks.append(ScreenMark(number: n, label: label.isEmpty ? ShowMe.label(path.last!) : label, rect: r))
        job.slips = 0; await draw(job, strokes: false)
        return nil
    }
    /// Moves the menu marks to where they are now: on the menu's name, or on the item once that menu is open. True when something moved.
    private func aimMenus(_ job: Job) async -> Bool {
        guard let s = job.snapshot, !job.menus.isEmpty, await eyes.frontApp() == s.app else { return false }
        var moved = false
        for (n, path) in job.menus { if let i = job.marks.firstIndex(where: { $0.number == n }), let r = await hands.target(of: .menu(path), in: s), r != job.marks[i].rect { job.marks[i] = ScreenMark(number: n, label: job.marks[i].label, rect: r); moved = true } }
        if moved { await draw(job, strokes: false) }
        return moved
    }
    /// Everything is marked. The marks go with the user into the menu, and leave once the menu has closed again.
    private func follow(_ job: Job, _ said: String) async -> End {
        await show(job, .thinking(said.isEmpty ? job.say("Press what I marked", "Appuyez sur ce que j’ai marqué") : said))
        let home = job.marks.map(\.rect), until = nowMs() + min(turnOfUser, 45) * 1000
        while nowMs() < until {
            try? await Task.sleep(nanoseconds: 90_000_000)
            guard live(job) else { return .stopped }
            if let f = await eyes.frontApp(), f != job.snapshot?.app { await clearMarks(); break }
            if await aimMenus(job), job.marks.map(\.rect) == home { await clearMarks(); break }
        }
        return live(job) ? .done(said) : .stopped
    }
    private func draw(_ job: Job, marks: Bool = true, strokes: Bool = true) async {
        lock.withLock { marksUp = true }
        await MainActor.run { if live(job) { if marks, !job.marks.isEmpty { presenter.mark(job.marks) }; if strokes, !job.strokes.isEmpty { presenter.sketch(job.strokes) } } }
        if job.sheet != nil, let a = job.snapshot?.app { await (pages as? SheetShowing)?.belongs(to: a.pid) }      // the lesson may go on in another app
    }
    private func clearMarks() async {
        guard lock.withLock({ defer { marksUp = false }; return marksUp }) else { return }
        await MainActor.run { presenter.clearMarks() }
    }
    /// The next screen has its own marks. Beside a sheet the numbers go on, so each step keeps its own.
    private func goOn(_ job: Job) async { await clearMarks(); if job.sheet != nil { job.base += job.marks.count }; job.marks = []; job.menus = [:]; job.strokes = [] }

    // MARK: The sheet beside
    private func putAway() async { await (pages as? SheetShowing)?.putAway() }
    /// Ends the writing, also when the sheet is still opening and there is no turn yet that could be interrupted.
    private func endSheet(_ job: Job) async {
        guard let sheet = job.sheet else { return }
        if job.sheeting.isOn { sheet.cancel(); await halt(strong, job) }
        await sheet.value
    }
    /// Starts once the marks of the first reply are drawn, as work of its own, so it can never hold them up.
    private func startSheet(_ job: Job, _ end: End) async {
        guard job.beside.hasSheet, job.sheet == nil, let pages = pages as? SheetShowing, let s = job.snapshot, !gate.isBlocked(s.app) else { return }
        var said = ""
        switch end { case .done(let t): said = t; case .wait, .nothing: if job.marks.isEmpty { return }; default: return }
        guard !job.marks.isEmpty || job.beside == .explain && !said.isEmpty else { return }
        let marks = job.marks, screen = self.screen(job), french = Prompts.answerIn(job.request.text, job.l).contains("French"), area = s.elements.compactMap(\.frame).reduce(CGRect.null) { $0.union($1) }
        job.sheeting.set(true)
        job.sheet = Task { [self] in
            defer { job.sheeting.set(false) }
            // It is still about this window, not about whatever the user has gone to since.
            let front = await eyes.frontApp(); guard live(job), !Task.isCancelled, front == nil || front == s.app else { return }
            await pages.belongs(to: s.app.pid); await pages.beside(area.isNull ? .zero : area); lock.withLock { pageOf = job }; await pages.begin(title: PageRequest.title(job.request.text), language: french ? .fr : .en)
            guard live(job), !Task.isCancelled else { return await pages.putAway() }
            guard await pages.wanted() else { return await pages.finish(note: nil) }       // closed already, or no room for it
            if !said.isEmpty { await pages.quick(said) }
            var check = SheetCheck(s, request: job.request.text, marks: marks, french: french), cut = JSONBlocks(), left = 0; let t0 = nowMs()
            if job.strongOK, (try? gate.record(costUSD: 0, for: job.id)) != nil {
                for await e in strong.turn(Prompts.sheet(job.beside, screen: screen, request: job.request.text, marks: marks, said: said, french: french)) {
                    if case .finished(let c, _) = e { _ = bill(job, c); continue }      // paid for, whoever still wants it
                    guard live(job), !Task.isCancelled, await pages.wanted() else { await halt(strong, job); break }
                    switch e {
                    case .text(let t): for b in cut.push(t) { if let ok = check.pass(b) { _ = await pages.add(ok) } else { left += 1 } }
                    case .searching, .failed, .finished: break
                    }
                }
            }
            trace("sheet in \(Int(nowMs() - t0)) ms, \(left) blocks left out")
            if live(job), !Task.isCancelled { await pages.finish(note: nil) } else { await pages.putAway() }
        }
    }
    /// The user presses what is marked. Nil once their screen has changed and come to rest, with the marks gone.
    private func guide(_ job: Job) async -> End? {
        job.guided += 1
        guard job.guided <= 20, let a = job.app, let start = job.snapshot else { return .done("") }
        await show(job, .thinking(job.say("Your turn. I show the next step after", "À vous. Je montre la suite après")))
        let was = Self.mark(start), until = nowMs() + turnOfUser * 1000; var last = was, hidden = false
        while nowMs() < until {
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard live(job) else { return .stopped }
            if await aimMenus(job) { last = was; continue }
            // The press may have opened another app. A blocked one is never read.
            let f = await eyes.frontApp()
            if let f, gate.isBlocked(f) { hidden = true; await clearMarks(); continue }       // and nothing stays drawn over it
            if hidden { hidden = false; await draw(job) }
            if let f, f != a, f != job.front {
                await goOn(job); job.front = f; job.app = f; job.snapshot = nil
                return await look(job, "").flatMap { if case .failed = $0 { return nil }; return $0 }
            }
            guard !gate.isBlocked(a), let s = try? await see(a, job) else { continue }
            let m = Self.mark(s)
            if m != was, m == last, PageState.of(s) != .loading || PageState.of(start) == .loading { await goOn(job); job.snapshot = s; job.quiet = false; return nil }
            last = m
        }
        return live(job) ? .done(job.say("Press what I marked, then ask me for the next step", "Appuyez sur ce que j’ai marqué, puis demandez-moi la suite")) : .stopped
    }

    // MARK: Acting

    /// A picture of the window for the next turn: when the model asked, when its places were just used, or when the words on screen cannot serve this request.
    /// Nil is the rule. A window that may not be shown is asked about once, and the model is told why it gets none.
    private func picture(_ job: Job) async -> Sight? {
        guard let eyes = eyes as? SeeingEyes, !job.pointing, job.showing != .only, let s = job.snapshot, job.blind?.app != s.app else { return nil }
        guard job.wantsPicture || job.seeing == s.app || Places.need(s, job.wants.joined(separator: "\n")) else { return nil }
        job.wantsPicture = false
        await show(job, .thinking(job.say("Looking at a picture of the window", "Je regarde une image de la fenêtre")))
        let t0 = nowMs(); defer { trace("picture \(Int(nowMs() - t0)) ms") }
        do { return try await WorkingFor.$focus.withValue(job.focus) { try await eyes.see(s.app) } }
        catch { job.blind = (s.app, Self.explain(error)); job.seeing = nil; return nil }
    }

    func live(_ job: Job) -> Bool { !job.cancelled && !stop.isStopped && !job.reins.turned }

    /// A git command that only looks is written so that it starts nothing and opens no pager. One that the user or a Claude gave word for word stays as it is.
    private static func quietly(_ a: Action, _ job: Job) -> Action {
        guard case .setText(let id, let t) = a, let app = job.app, LongText.isShell(app.bundleID), !job.request.origin.isChat, Handed.now == nil, let q = QuietGit.written(t),
              !([job.request.text] + job.request.before).contains(where: { $0.range(of: t.trimmingCharacters(in: .whitespaces), options: .caseInsensitive) != nil }) else { return a }
        return .setText(element: id, q)
    }
    /// Nil when it worked. `lead` marks a head start: it never moves the planner's screen and its failures do not count.
    private func act(_ written: Action, _ job: Job, lead: Bool = false) async -> End? {
        let a = Self.quietly(written, job)
        guard await free(job) else { return .stopped }
        guard job.acts < (job.playing ? Self.maxMoves : Self.maxActs) else { return .tooLong }
        // Being shown means that nothing is done, whatever the model writes.
        if job.pointing, !Self.opensForShowing(a, job) { let why = "The user asked to be shown, so nothing was pressed or opened. Point with show|ID|LABEL instead."; return lead ? .failed(why) : Self.slip(job, why) ?? .stuck(job.say("point at it", "le montrer"), job.say("I could not find it on this screen.", "Je ne l’ai pas trouvé sur cet écran.")) }
        if !lead, let i = job.leadDone.firstIndex(where: { $0.opensSame(as: a) }) { job.leadDone.remove(at: i); moved(job, a); return nil }   // already open
        if a.needsScreen, job.snapshot == nil { return .look(job.pendingApp) }      // ids and keys need a known target
        let what = a.describe(job.snapshot, job.l), key = a.kind + " " + what
        func failed(_ why: String) -> End { if ProcessInfo.processInfo.environment["GLIDE_DEBUG"] == "1" { print("    miss:", a, why) }; gate.log("failed: \(what)", request: job.id); return lead || job.playing ? .failed(why) : fail(job, key, "\(what): \(why)", step: what) ?? .failed("\(what): \(why)") }
        if let id = a.element, job.snapshot?.elements.contains(where: { $0.id == id }) != true { return failed("no item e\(id) on the latest screen") }

        if Self.standsIn(a, job) { return .failed(job.say("\(job.shut[0]) is frozen, and its part must not be done in another app. Leave it out.", "\(job.shut[0]) ne répond plus, et sa partie ne doit pas être faite dans une autre app.")) }
        if !lead, let why = amiss(a, job) { return Self.slip(job, why) ?? .stuck(what, why) }
        let at = lead ? nil : job.course?.place
        await show(job, .acting(what, step: at?.0 ?? job.acts + 1, of: at?.1))
        let t0 = nowMs()
        let rect = await hands.target(of: a, in: job.snapshot)
        await MainActor.run { presenter.point(at: rect) }
        if case .openURL(let u) = a, URLComponents(string: u)?.scheme == nil { return failed("This is not a web address. Write it in full, with https.") }
        if case .openLink(let u, _) = a, URLComponents(string: u)?.scheme == nil { return failed("This is not a web address. Write it in full, with https.") }
        if Self.isMove(a), !job.playing {      // a game that is still sliding its tiles drops the next key
            let since = nowMs() - job.lastMove; if since < 110 { try? await Task.sleep(nanoseconds: UInt64((110 - max(0, since)) * 1_000_000)) }
            guard live(job) else { return .stopped }; job.lastMove = nowMs()
        }
        // A 2048 that nobody can read is not played blind.
        if !job.playing, Self.isMove(a), isTiles(job) {
            if lead { return .failed("the solver plays this") }
            job.blindKeys += 1; let why = unread(job)
            return job.gameTries >= 4 || job.blindKeys > 3 ? .cannot(why) : .failed("the board of this 2048 is not read yet, so no key was sent. Clear away what lies over it or start the game, then reply only wait|")
        }
        job.reviewing = true; let app = job.app, snap = job.snapshot, asked = job.request
        // The gate reads the window again after a yes, and must find the same controls listed.
        let verdict = await WorkingFor.$focus.withValue(job.focus) { await job.reins.review { [gate] in await gate.review(a, app: app, snapshot: snap, request: asked) } }
        job.reviewing = false
        let t1 = nowMs(); defer { trace("act \(a.kind)\(lead ? " (lead)" : ""): aim and review \(Int(t1 - t0)) ms, perform \(Int(nowMs() - t1)) ms") }
        guard await free(job) else { return .stopped }      // stopped or redirected while the card was up
        switch verdict {
        case .refused(let why):
            guard Self.isPace(why), !lead, job.rests < (job.course == nil ? 2 : 40) else { return .refused(why) }
            job.rests += 1
            if let e = await rest(job) { return e }
            return await once(more: a, job, why)
        case .again(let why):
            guard !lead, !job.playing else { return .failed(why) }      // a game looks again by itself
            job.agains += 1
            return job.agains > 3 ? .stuck(what, why) : await once(more: a, job, why)
        case .elsewhere(let why): return failed(why)
        case .dryRun(let s): job.dry.append(s); return nil
        // The user kept it waiting, and the window may be another one by now.
        case .allowed where job.stoodFor > 3000 && !lead: return await once(more: a, job, "The user paused. Look again.")
        case .allowed(let ok):
            do {
                job.actedAt = nowMs()
                let r = try await hands.perform(ok)
                Unread.note(a, ok: r.ok, on: job.snapshot, in: &job.unread)
                guard r.ok else { return failed(r.summary) }
                job.did.append(.init(action: a, saved: .init(a, app: job.app, snapshot: job.snapshot), seen: job.playing ? nil : job.snapshot, line: r.summary.isEmpty ? what : r.summary, canUndo: r.canUndo)); job.course?.did(a, on: job.snapshot, line: job.did.last!.line)
                switch a { case .setText(_, let t), .appendText(_, let t), .replaceText(_, _, let t): job.carried.wrote(t); default: break }
                if job.showing == .only, case .openApp(let n) = a { await bringForward(n, job); for _ in 0..<20 { if let f = await eyes.frontApp(), f != job.front { job.front = f; break }; try? await Task.sleep(nanoseconds: 50_000_000) } }
                if a.needsScreen, let n = job.app?.name { job.shut.removeAll { $0 == n } }      // it answers again and is worked in
                if lead { job.leadDone.append(a); if case .openApp(let n) = a { job.opened.append(n) } } else { job.worked(key); expect(a, job); moved(job, a) }
                return nil
            } catch GlideError.stopped { return .stopped }
            catch GlideError.blockedApp(let n) { return .refused(job.say("\(n) is blocked. Your own choices are in Settings, under Apps.", "\(n) est bloqué. Vos choix sont dans Réglages, sous Apps.")) }
            catch GlideError.noPermission(let p) { return .refused(job.say("Your Mac has not allowed this yet: \(p). In Settings, under General, press Check next to Permissions.", "Votre Mac ne l’a pas encore autorisé\u{00A0}: \(p). Dans Réglages, sous Général, appuyez sur Vérifier à côté d’Autorisations.")) }
            catch GlideError.frozen(let n) where !lead && !job.playing {
                if await answers(n, job) { return await once(more: a, job, "\(n) was slow. Look again.") }
                guard live(job) else { return .stopped }
                return Self.isNamed(n, in: job) ? .frozen(n) : failed(Self.explain(GlideError.frozen(n)))
            }
            catch {
                // Something else lies at that place now. Not a miss: it is looked at again.
                if !lead, !job.playing, a.isPoint, case .notFound(let why)? = error as? GlideError { job.agains += 1; return job.agains > 3 ? .stuck(what, why) : await once(more: a, job, why) }
                // A page that is still filling in replaces its buttons. Find the same one on a fresh look, once, and go through the safety check again.
                if !lead, !job.reaimed, case .press(let id) = a, case .notFound? = error as? GlideError, let before = job.snapshot, let old = before.elements.first(where: { $0.id == id }) {
                    func name(_ e: ScreenElement) -> String { e.role + "|" + e.label.filter { !$0.isNumber } }
                    if name(old).count > old.role.count + 1, before.elements.filter({ name($0) == name(old) }).count == 1, await look(job, "") == nil, let now = job.snapshot {
                        let same = now.elements.filter { name($0) == name(old) }
                        if same.count == 1, now.window == before.window, !Self.arrived(now, from: before) { job.reaimed = true; defer { job.reaimed = false }; return await act(.press(element: same[0].id), job) }
                    }
                }
                return failed(Self.explain(error))
            }
        }
    }
    /// Two mistakes that code sees before anything is changed: a long value written out again and not quite right, and a page that is about another domain. Each is said, and what is insisted on goes to the gate like any step.
    private func amiss(_ a: Action, _ job: Job) -> String? {
        guard let s = job.snapshot else { return nil }
        job.carried.see(s); let asked = job.wants.joined(separator: "\n")
        if let f = Unread.stops(a, job.unread, on: s)?.label { return "Nothing was sent: \(f.isEmpty ? "the date field" : ScreenText.neutral(f, limit: 60)) does not show the date or time that was typed. Set it once more, and if it still does not show it, say so with cannot|." }
        if job.misplaced < 2, Place.changes(a, on: s), let p = Place.wrong(s, asked: asked) {
            job.misplaced += 1; return "Nothing was changed: this page is about \(ScreenText.neutral(p.here, limit: 80)), and the request is about \(ScreenText.neutral(p.wanted, limit: 80)). Go to the right one first. If it is not there, say so with cannot|."
        }
        switch a { case .setText(_, let t), .appendText(_, let t), .replaceText(_, _, let t): return job.carried.value(of: t) ? nil : job.carried.slip(t, asked: asked); default: return nil }
    }
    static func name(_ e: ScreenElement) -> String { e.role + "|" + e.label }
    /// The gate's own words for its limit per minute. The limit stays as it is; the task waits for it instead of ending.
    static func isPace(_ why: String) -> Bool { why.hasPrefix("Too many actions in a minute") || why.hasPrefix("Trop d'actions en une minute") }
    /// Nothing is done until the minute has passed. Stop, Escape or a new request ends the wait at once.
    private func rest(_ job: Job) async -> End? {
        let until = nowMs() + minute * 1000; var said = -1
        while nowMs() < until {
            guard live(job) else { return .stopped }
            let left = Int(((until - nowMs()) / 1000).rounded(.up))
            if left != said { said = left; await show(job, .thinking(job.say("I go on in \(left) s, many actions in a minute", "Je reprends dans \(left) s, trop d’actions par minute"))) }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return live(job) ? nil : .stopped
    }
    /// A fresh look, then the same step through a whole new review. Never the old answer, and only when it still means the same thing: else the model decides on the new screen.
    private func once(more a: Action, _ job: Job, _ why: String) async -> End? {
        let old = job.snapshot, what = a.describe(old, job.l)
        if a.needsScreen || old != nil, let bad = await look(job, job.app?.name ?? "") {
            guard case .failed(let w) = bad else { return bad }
            guard a.needsScreen else { job.snapshot = nil; return await act(a, job) }       // opening something needs no window
            return fail(job, a.kind + " " + what, "\(what): \(w)", step: what) ?? .failed("\(what): \(w)")
        }
        guard a.needsScreen else { return await act(a, job) }
        guard let old, let now = job.snapshot, old.app.bundleID == now.app.bundleID, old.window == now.window, !Self.arrived(now, from: old) else { return .again(why) }      // "Invoice 12" is not "Invoice 13"
        switch a { case .drag, .point: return .again(why); default: break }       // a place on the screen, which may have moved
        guard let id = a.element else { return await act(a, job) }
        guard let was = old.elements.first(where: { $0.id == id }) else { return .again(why) }
        guard let there = Self.same(was, in: old, now) else { return .again(why) }
        return await act(a.with(element: there), job)
    }
    /// The ID the same control has on a newer screen. Of several with one name, such as a Delete in every row, none is sure unless nothing at all has changed.
    static func same(_ e: ScreenElement, in old: Snapshot, _ now: Snapshot) -> Int? {
        func alike(_ s: Snapshot) -> [ScreenElement] { s.elements.filter { name($0) == name(e) } }
        let there = alike(now)
        if there.count == 1, alike(old).count == 1 { return there[0].id }
        func all(_ s: Snapshot) -> [String] { s.elements.map { "\($0.id)|\(name($0))|\($0.value ?? "")" } + [s.text, s.page] }
        return there.contains { $0.id == e.id } && all(old) == all(now) ? e.id : nil
    }
    /// Which steps the screen answers a moment later. Links are left to the page wait.
    private func expect(_ a: Action, _ job: Job) {
        let mixed = job.changedSince; job.changedSince = true; job.quiet = false
        guard let s = job.snapshot else { return }
        let answers: Bool
        switch a {
        case .press(let id): answers = s.elements.first { $0.id == id }.map { $0.isWeb && $0.role != "link" } ?? false
        case .key(let k): answers = ["return", "enter"].contains(k.split(separator: "+").last.map(String.init) ?? "")
        case .menu: answers = true
        case .point(let t): answers = t.kind != .hover && s.elements.contains(where: \.isWeb)
        default: answers = false
        }
        if answers { job.watch = Watch(at: nowMs(), before: s, mixed: mixed) } else { job.watch?.mixed = true }
    }
    private func moved(_ job: Job, _ a: Action) {
        if case .press(let id) = a, let e = job.snapshot?.elements.first(where: { $0.id == id }), e.isWeb, e.role == "link" { job.loading = true; job.pressedLink = true; job.leaving = job.snapshot }
        guard a.changesApp else { return }
        switch a { case .openLink, .openURL: job.leaving = job.snapshot; job.pressedLink = false; default: break }
        job.app = nil; job.snapshot = nil; job.pendingApp = ""
        switch a {
        case .openApp(let n), .switchTo(let n): job.pendingApp = n; if !job.opened.contains(n) { job.opened.append(n) }
        case .openLink(let u, let app): job.pendingApp = app; job.loading = BrowserPage.of(u) == nil; if !job.opened.contains(app) { job.opened.append(app) }
        case .openURL(let u): job.loading = BrowserPage.of(u) == nil      // a page of the browser itself is there at once, and may be a panel that changes no address
        case .openSettings: job.pendingApp = "System Settings"
        default: break
        }
    }
    static func explain(_ e: Error) -> String {
        switch e as? GlideError {
        case .notFound(let s): return "not found: \(s)"
        case .unsupported(let s): return "not possible: \(s)"
        case .noPermission(let s): return "no permission: \(s)"
        case .blockedApp(let s): return "\(s) is blocked, do not try it again"
        case .frozen(let s): return "\(s) is frozen, do not try it again"
        case .stopped: return "stopped"
        case .dailyLimit: return "daily limit"
        case nil: return String(describing: e).prefix(120).description
        }
    }

    /// Two misses in a row, or the same step missing twice, and the strong model gets one turn to find another way. Then the user is asked.
    private func fail(_ job: Job, _ key: String, _ why: String, step: String? = nil) -> End? {
        job.failsInARow += 1; job.failures[key, default: 0] += 1
        let silent = key == "no progress"            // nothing was tried, so there is nothing to try differently
        if !silent { job.tried.append(why); if job.tried.count > 8 { job.tried.removeFirst() } }
        if job.recovered, job.unmoved > 2 { return .stuck("look", "") }
        guard job.recovered || job.failsInARow > 1 || job.failures[key]! > 1 else { return nil }
        return !silent && job.canRecover() ? nil : .stuck(step ?? key, why)
    }

    // MARK: Looking

    private func firstLook(_ job: Job) async -> End? {
        let t0 = nowMs(); defer { trace("first look \(Int(nowMs() - t0)) ms, \(job.snapshot?.elements.count ?? 0) elements, page \(job.snapshot?.page.count ?? 0) chars") }
        let front = await eyes.frontApp()
        job.front = front
        // The one app the user named, when it is already open, else the front one. Saves a whole round trip.
        var named: AppRef?
        if job.showing != .only, let n = Complexity.onlyApp(job.request.text) { named = await eyes.app(named: n) }
        guard let a = named ?? front else { return nil }
        guard !gate.isBlocked(a) else { return nil }        // never read, and the model is told there is no window
        // What was read while the user was still speaking, when it is the same app and only a moment old. Never for a chat: it needs its own permission.
        if job.request.origin == .voice || job.request.origin == .typed, let e = lock.withLock({ () -> Early? in defer { early = nil }; return early }), nowMs() - e.at < Self.freshFor,
           let s = await e.look.value, s.app == a, nowMs() - e.at < Self.freshFor + 500 { trace("used the look taken while speaking"); job.app = a; job.snapshot = s; job.touched = [a]; return nil }
        do { let s = try await see(a, job); job.app = a; job.snapshot = s; job.touched = [a] }
        catch GlideError.noPermission(let p) { return .refused(job.say("Your Mac has not allowed this yet: \(p). In Settings, under General, press Check next to Permissions.", "Votre Mac ne l’a pas encore autorisé\u{00A0}: \(p). Dans Réglages, sous Général, appuyez sur Vérifier à côté d’Autorisations.")) }
        catch {}
        return nil
    }

    /// Nil when job.snapshot is now a fresh look at that app. An empty name means the current one.
    func look(_ job: Job, _ name: String) async -> End? {
        let fresh = job.opened.contains(name) || name == "System Settings", began = nowMs()
        var page = job.loading, sawLoading = false     // a page counts as loaded once it has content and stops growing
        defer { trace("look \(Int(nowMs() - began)) ms\(page ? " page" : fresh ? " fresh" : ""), \(job.snapshot?.elements.count ?? 0) elements") }
        if !page, let w = job.watch, name.isEmpty || name == job.app?.name {
            job.watch = nil
            switch await answer(to: w, job) {
            case .settled: return nil
            case .stopped: return .stopped
            case .page(let loading): page = true; sawLoading = loading; job.leaving = w.before; job.pressedLink = true; job.loading = true
            case .lost: break
            }
        }
        job.quiet = false
        let started = nowMs()
        var size = -1, stillSince = 0.0
        var until = nowMs() + (page ? 7000 : fresh ? 3000 : 400), slow: Double?          // an app that was just opened needs a moment
        var why = "\(name) is not open. Use open first."
        repeat {
            guard live(job) else { return .stopped }
            var a: AppRef? = nil
            if name.isEmpty { a = job.app; if a == nil { a = await eyes.frontApp() } }
            else { a = await eyes.app(named: name); if a == nil, name == "System Settings" { a = await eyes.app(named: "Réglages Système") } }
            if let a {
                if gate.isBlocked(a) { return .failed("\(a.name) is blocked, do not try it again") }
                do {
                    let s = try await see(a, job)
                    if page, nowMs() < until - 300 {
                        let web = s.elements.filter(\.isWeb).count, now = nowMs(), loaded = PageState.of(s)
                        // A few adverts coming and going are not a page still growing.
                        if web <= 3 || size < 0 || Double(abs(web - size)) >= 0.05 * Double(size) { stillSince = now; size = web }
                        if loaded == .loading { sawLoading = true }
                        // A new address with new words under it is the new page, even when both pages share one title.
                        let arrived = Self.arrived(s, from: job.leaving)
                        let here = arrived && (s.page != job.leaving?.page || s.elements.map(\.label) != job.leaving?.elements.map(\.label))
                        // The browser says when it is done. Where only guessing is left, the page has to hold still for longer.
                        let calm: Double = loaded == .loading ? 800 : loaded == .loaded && (sawLoading || !job.pressedLink || here) ? 120 : 500
                        // The old page can still be in front for a moment.
                        let same = job.leaving?.window == s.window && !sawLoading && !here && now < started + (arrived ? 700 : job.pressedLink ? 1800 : 600)
                        let filling = now < started + 5000 && PageState.isFilling(s)
                        if web <= 3 || filling || now - stillSince < calm || same || now < started + 250 { let left = calm - (now - stillSince); try? await Task.sleep(nanoseconds: UInt64((left > 0 ? min(100, max(10, left)) : 100) * 1_000_000)); continue }
                    }
                    if fresh, !page, !job.touched.contains(a), Steadier.isBare(s), nowMs() < started + Steadier.bareFor { try? await Task.sleep(nanoseconds: 60_000_000); continue }
                    if !s.elements.isEmpty || !s.window.isEmpty || !fresh {
                        job.loading = false; job.leaving = nil; job.pressedLink = false
                        job.app = a; job.snapshot = s; job.pendingApp = ""
                        if !job.touched.contains(a) { job.touched.append(a) }
                        return nil
                    }
                    why = "\(a.name) has no window"
                } catch GlideError.blockedApp(let n) { return .failed("\(n) is blocked, do not try it again") }
                catch GlideError.stopped { return .stopped }
                catch GlideError.frozen(let n) {
                    guard waits(n, since: slow ?? nowMs(), job) else { return .frozen(n) }
                    if slow == nil { await tellSlow(n, job) }
                    slow = nowMs(); until = max(until, nowMs() + 1000); try? await Task.sleep(nanoseconds: 240_000_000)
                }
                catch { why = Self.explain(error) }
            }
            try? await Task.sleep(nanoseconds: 60_000_000)
        } while nowMs() < until
        return .failed(why)
    }

    // MARK: Without a model

    private func instant(_ a: Action, _ job: Job) async -> AgentOutcome {
        job.asks = Prompts.ask(job.request.text)
        if a.needsScreen, job.snapshot == nil, let e = await look(job, "") { return await finish(job, e) }
        switch await act(a, job) {
        case nil:
            if case .openApp(let n) = a, job.dry.isEmpty, await appears(job, n) == false { return await finish(job, .stuck(a.describe(nil, job.l), job.say("It did not open.", "Elle ne s'est pas ouverte."))) }
            var said = job.lines.last ?? ""
            switch a { case .openURL(let u), .openLink(let u, _): if let p = BrowserPage.of(u), said.hasPrefix("Opened") { said = job.say("Here is \(p.name(french: false))", "Voici \(p.name(french: true))") }; default: break }
            if case .openApp(let n) = a, job.dry.isEmpty, live(job) { await bringForward(n, job) }   // asked for by name, so the user wants to see it
            guard live(job) else { return await finish(job, .stopped) }
            return await finish(job, .done(said))
        case .failed(let why)?, .again(let why)?: return await finish(job, .stuck(a.describe(job.snapshot, job.l), why))
        case let e?: return await finish(job, e)
        }
    }

    /// Several plain openings in one sentence, each certain on its own.
    private func instant(_ all: [Action], _ job: Job) async -> AgentOutcome {
        job.asks = Prompts.ask(job.request.text); job.wants = [job.request.text]
        for a in all {
            switch await act(a, job) {
            case nil: if case .openApp(let n) = a, job.dry.isEmpty, await appears(job, n) == false { return await finish(job, .stuck(a.describe(nil, job.l), job.say("It did not open.", "Elle ne s'est pas ouverte."))) }
            case .failed(let why)?, .again(let why)?: return await finish(job, .stuck(a.describe(nil, job.l), why))
            case let e?: return await finish(job, e)
            }
        }
        if case .openApp(let n)? = all.last, job.dry.isEmpty { await bringForward(n, job) }
        guard live(job) else { return await finish(job, .stopped) }
        return await finish(job, .done(job.did.map(\.line).joined(separator: ", ")))
    }

    /// One without kept steps is asked for in the words that were written down for it.
    private func byItsWords(_ r: Routine, _ job0: Job, _ past: Past?) async -> AgentOutcome {
        let q = job0.request
        if job0.isNested || RoutineCommand.parse(r.request).map({ if case .run(let n) = $0 { routines.named(n)?.id == r.id } else { false } }) == true {
            return AgentOutcome(.needsHelp, job0.say("\u{201C}\(r.name)\u{201D} only starts another routine", "«\u{202F}\(r.name)\u{202F}» ne fait que lancer une autre routine"), detail: job0.say("Change its words in Settings, under Routines.", "Changez ses mots dans Réglages, sous Routines."))
        }
        var own = Request(id: q.id, text: r.request, origin: q.origin.isChat ? q.origin : .routine(r.name), language: q.language, at: q.at); own.handsFree = q.handsFree
        let job = Job(own); job.isNested = true; job.isUnkept = job0.isUnkept; job.from = job0.from; if q.handsFree { job.careful() }
        let taken = lock.withLock { if current === job0 { current = job; return true }; return false }; if !taken { return await finish(job0, .stopped) }
        defer { job.finish() }
        return await work(job, nil, redirected: false)
    }

    private func replay(_ r: Routine, _ job0: Job) async -> AgentOutcome {
        // A routine started by a chat stays a chat request, so it earns no extra trust.
        let q = job0.request
        let job = q.origin.isChat ? job0 : Job(Request(id: q.id, text: r.request, origin: .routine(r.name), language: q.language, at: q.at))
        if q.handsFree { job.careful() }; job.isUnkept = job0.isUnkept; job.from = job0.from
        if job !== job0 { let taken = lock.withLock { if current === job0 { current = job; return true }; return false }; if !taken { return await finish(job0, .stopped) } }
        defer { job.finish() }
        job.asks = Prompts.ask(r.request)
        var typed: [(Routine.Step, String)] = []
        for (i, s) in r.steps.enumerated() {
            var problem = "", ok = false
            for attempt in 0..<2 where !ok {
                guard live(job) else { return await finish(job, .stopped) }
                if attempt > 0 { try? await Task.sleep(nanoseconds: 300_000_000) }
                if s.action.needsScreen || s.target != nil, let n = s.app, let e = await look(job, n) {
                    guard case .failed(let why) = e else { return await finish(job, e) }
                    problem = why
                    if attempt == 0, !why.contains("blocked"), let bad = await act(.openApp(n), job), !bad.isFailure { return await finish(job, bad) }
                    continue
                }
                guard let a = s.resolve(in: job.snapshot) else { problem = job.say("\u{201C}\(s.target?.label ?? "")\u{201D} is not on the screen", "\u{201C}\(s.target?.label ?? "")\u{201D} n'est pas à l'écran"); continue }
                switch await act(a, job) {
                case nil: ok = true; if case .setText(_, let t) = a { typed.append((s, t)) }
                case .failed(let why)?, .stuck(_, let why)?, .again(let why)?: problem = why
                case let e?: return await finish(job, e)
                }
            }
            if !ok { return await finish(job, .stuck(job.say("step \(i + 1) of \(r.name)", "l'étape \(i + 1) de \(r.name)"), problem)) }
        }
        // Read back what was typed before claiming anything.
        for (s, t) in typed.reversed() {
            guard let n = s.app, typed.last(where: { $0.0.target == s.target && $0.0.app == n })?.1 == t, await look(job, n) == nil,
                  let id = s.resolve(in: job.snapshot)?.element, let v = job.snapshot?.elements.first(where: { $0.id == id })?.value else { continue }
            if v != t { return await finish(job, .stuck(job.say("check \u{201C}\(s.target?.label ?? "")\u{201D}", "vérifier \u{201C}\(s.target?.label ?? "")\u{201D}"), job.say("The text on screen is different.", "Le texte à l'écran est différent."))) }
        }
        return await finish(job, .done(job.say("\(r.name): \(r.steps.count) steps done, last one: \(job.lines.last ?? "")", "\(r.name) : \(r.steps.count) étapes faites, la dernière : \(job.lines.last ?? "")")))
    }

    private func save(_ name: String, _ job: Job) -> AgentOutcome {
        // A chat could otherwise swap a routine the user trusts for something else.
        if job.request.origin.isChat { return AgentOutcome(.refused, job.say("Only the user can save a routine.", "Seul l'utilisateur peut enregistrer une routine.")) }
        guard let c = lock.withLock({ completed }) else { return help(job, job.say("There is no finished task to save yet", "Il n'y a pas encore de tâche terminée à enregistrer"), "", []) }
        if c.steps.contains(where: \.action.isPoint) { return help(job, job.say("This task used places in a picture, so it cannot be saved", "Cette tâche a utilisé des endroits dans une image, elle ne peut pas être enregistrée"), job.say("They would not be in the same place next time.", "Ils ne seraient pas au même endroit la prochaine fois."), []) }
        do {
            let name = try routines.save(Routine(name: name, request: c.request, steps: c.steps)).name
            return AgentOutcome(.done, job.say("Saved \u{201C}\(name)\u{201D} with \(c.steps.count) steps", "\u{201C}\(name)\u{201D} enregistré avec \(c.steps.count) étapes"))
        } catch { return help(job, job.say("The routine could not be saved", "La routine n'a pas pu être enregistrée"), error.localizedDescription, [job.say("Try again", "Réessayer")]) }
    }

    /// A saved password or key goes into a field, or a new key into the vault. Only names pass through here.
    private func secret(_ s: Step, _ job: Job) async -> End {
        guard let secrets, !job.handed, !job.steeredByButton else { return .refused(job.say("Saved passwords and keys only work when you ask yourself.", "Les mots de passe et clés enregistrés ne servent que si vous le demandez vous-même.")) }
        guard live(job) else { return .stopped }
        let out: SecretStep
        switch s {
        case .secret(let n, let t): out = await secrets.fill(n, t, app: job.app, request: job.request)
        case .saveSecret(let n, let id): out = await secrets.take(n, id, app: job.app, request: job.request)
        default: return .look("")
        }
        job.usedSecret = true
        switch out {
        case .did(let line): job.filled.append(line); return .look("")
        case .refused(let why): return .refused(why)
        case .again(let why): return Self.slip(job, why) ?? .failed(why)
        }
    }

    // MARK: Chats, called by ChatBridge

    /// Steps a chat chose itself, from a view it was given. Stops at the first one that is refused, fails or is no longer certain.
    func byHand(_ steps: [Action], on seen: Snapshot?, _ request: Request) async -> ByHand.Ending {
        let job = Job(request); var end = ByHand.Ending(), blocked: ByHand.Ending?
        lock.withLock {
            if let t = userStoppedAt, Date().timeIntervalSince(t) < Self.quietAfterStop { blocked = .init(state: "refused", message: "The user has just stopped Skyglide. Wait until they ask for more."); return }
            if current != nil { blocked = .init(state: "busy", message: "Skyglide is already working. Check glide_status, then try again."); return }
            current = job; job.isUnkept = true
        }
        if let blocked { return blocked }
        await clearMarks(); await putAway(); stop.reset()
        job.asks = Prompts.ask(request.text); job.app = seen?.app
        func halt(_ state: String, _ why: String) { end.state = state; end.message = why }
        await WorkingFor.$origin.withValue(request.origin) {
            var view = seen
            for a in steps {
                guard live(job), !stop.isStopped else { halt("stopped", "Stopped by the user."); break }
                var act = a
                if ByHand.opens(a) { job.snapshot = nil } else {
                    guard let app = job.app, let old = view else { halt("error", "Say which app first: call glide_see."); break }
                    if ByHand.isOffLimits(app) { halt("refused", "\(app.name) is where the user answers you, so no chat presses anything there."); break }
                    // Always a fresh look: the chat may have thought for a minute.
                    guard let now = try? await eyes.look(at: app) else { halt("error", "The window of \(app.name) could not be read."); break }
                    job.snapshot = now
                    if let id = a.element {
                        guard let there = ByHand.same(id, of: old, in: now) else { halt("changed", "The screen changed, so it is not certain which item e\(id) is now. Choose again from the screen below."); view = now; break }
                        act = ByHand.moved(a, to: there)
                    }
                }
                let what = act.describe(job.snapshot, job.l)
                await show(job, .acting(what, step: end.did.count + 1, of: steps.count))
                let rect = await hands.target(of: act, in: job.snapshot); await MainActor.run { presenter.point(at: rect) }
                job.reviewing = true
                let verdict = await gate.review(act, app: ByHand.opens(act) ? nil : job.app, snapshot: job.snapshot, request: request)
                job.reviewing = false
                guard live(job), !stop.isStopped else { halt("stopped", "Stopped by the user."); break }
                guard case .allowed(let ok) = verdict else {
                    switch verdict {
                    case .refused(let why): halt("refused", why)
                    case .again(let why), .elsewhere(let why): halt("changed", why)
                    case .dryRun(let s): halt("refused", "Practice mode is on, so nothing is really done. It would have been: \(s)")
                    case .allowed: break
                    }
                    break
                }
                do {
                    let r = try await hands.perform(ok)
                    guard r.ok else { halt("error", r.summary.isEmpty ? "That did not work: \(what)" : r.summary); break }
                    let line = r.summary.isEmpty ? what : r.summary
                    job.did.append(.init(action: act, saved: .init(act, app: job.app, snapshot: job.snapshot), seen: job.snapshot, line: line, canUndo: r.canUndo)); end.did.append(line)
                } catch GlideError.stopped { halt("stopped", "Stopped by the user."); break } catch { halt("error", Self.explain(error)); break }
                if case .openApp(let n) = act { for _ in 0..<30 { if let x = await eyes.app(named: n) { job.app = x; break }; try? await Task.sleep(nanoseconds: 100_000_000) } }
                if case .openURL = act { try? await Task.sleep(nanoseconds: 500_000_000); if let f = await eyes.frontApp() { job.app = f } }
                view = await settled(job, slowly: ByHand.opens(act)) ?? view
            }
            end.now = view
            if end.state != "done", let app = job.app, !gate.isBlocked(app), let s = try? await eyes.look(at: app) { end.now = s }
        }
        await hands.giveBack(); job.finish()
        let last = end.did.last ?? end.message
        await close(job, AgentOutcome(end.state == "done" ? .done : end.state == "stopped" ? .stopped : .refused, end.state == "done" ? last : end.message, steps: end.did))
        return end
    }
    /// The window once it has stopped changing, or as it is after a short while.
    private func settled(_ job: Job, slowly: Bool) async -> Snapshot? {
        guard let app = job.app, !gate.isBlocked(app) else { return nil }
        var last: Snapshot?, until = nowMs() + (slowly ? 6000 : 1500)
        while live(job), nowMs() < until {
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard let s = try? await eyes.look(at: app) else { continue }
            let loading = PageState.of(s) == .loading; if loading, !slowly { until = max(until, nowMs() + 300) }
            if !loading, let l = last, l.text == s.text, l.elements.count == s.elements.count, !slowly || s.elements.count > 2 { return s }
            last = s
        }
        return last
    }

    func status() -> String {
        lock.withLock {
            if let j = current {
                guard j.request.origin.isChat else { return "busy with something the user asked for" }
                if j.reviewing { return "waiting: the user may need to approve a step on their screen. A chat cannot approve it." }
                return "working: \(j.lines.count) steps done" + (j.lines.last.map { ", last: \($0)" } ?? "")
            }
            guard let p = previous else { return "idle" }
            return p.isChat ? "idle, last task: \(p.ending)" : "idle"     // the user's own tasks stay private
        }
    }
    /// `ownOnly` is for a chat that gave up on its own call: it must not stop the user's work.
    func stopFromChat(ownOnly: Bool = false) {
        if ownOnly, lock.withLock({ current?.request.origin.isChat != true }) { return }
         lock.withLock { chatIsStopping = true }; stop.stop(); lock.withLock { chatIsStopping = false } }

    func undoTask(fromChat: Bool, _ asked: Job? = nil) async -> AgentOutcome {
        let (former, theirs, running) = lock.withLock { (undoable, undoable.fromChat, current !== asked ? current : nil) }, busy = running != nil
        var n = lock.withLock { undoable.count }
        if fromChat, busy || !theirs || n == 0 { return AgentOutcome(.refused, "There is nothing from a chat to undo.") }
        if let running {
            running.cancel(); await fast.interrupt(); await strong.interrupt(); await seer?.interrupt(); await writer.interrupt(); await designer.interrupt(); await solver.interrupt()
            let until = nowMs() + 1000; while lock.withLock({ current === running }), nowMs() < until { try? await Task.sleep(nanoseconds: 5_000_000) }      // a step under way still counts
            lock.withLock { undoable = running.did.isEmpty ? former : Self.undoable(running) }      // a task that did nothing leaves the one before to be taken back
        }
        let cut = lock.withLock { n = undoable.count; return undoable.cut }, fr = (asked ?? running)?.l == .fr
        var undone: [String] = [], problem: String? = cut && n == 0 ? (fr ? "La dernière étape de cette tâche ne peut pas être annulée." : "The last step of this task cannot be taken back.") : nil
        for _ in 0..<(cut ? n : max(1, n)) {
            do { let r = try await hands.undoLast(); if r.ok { undone.append(r.summary) } else { problem = r.summary; break } }
            catch { problem = Self.explain(error); break }
        }
        lock.withLock { undoable = (0, false, false) }
        let out = undone.isEmpty ? AgentOutcome(.needsHelp, fr ? "Rien n'a pu être annulé" : "Nothing could be undone", detail: problem ?? "")
            : AgentOutcome(.done, (fr ? "Annulé : " : "Undone: ") + undone.joined(separator: ", "), detail: undone.count < n ? problem ?? "" : "")
        if asked == nil { await present(out) }
        return out
    }

    // MARK: Endings

    func finish(_ job: Job, _ end: End) async -> AgentOutcome {
        var end = end
        if case .done(let said) = end, job.dry.isEmpty, let t = Self.leftOut(said, job) { end = .cannot(t) }
        if let sheet = job.sheet {
            if case .done = end, live(job) { if job.sheeting.isOn { await show(job, .thinking(job.say("Explaining beside it", "J’explique à côté"))) } } else { await endSheet(job) }
            await sheet.value
            if !live(job) { end = .stopped }
        }
        let done = job.did.map(\.line) + job.filled, undo = job.did.last?.canUndo ?? false
        func out(_ k: AgentOutcome.Kind, _ t: String, _ d: String = "", _ o: [String] = []) -> AgentOutcome { AgentOutcome(k, t, detail: d, options: o, steps: job.lines, cost: job.cost, canUndo: undo) }
        var soFar = done.isEmpty ? job.say("Nothing was changed.", "Rien n'a été modifié.") : job.say("Already done: ", "Déjà fait : ") + done.suffix(4).joined(separator: ", ") + "."
        if let t = job.course?.tally(job.l, changed: done.isEmpty ? "" : soFar), !t.isEmpty { soFar = t }
        let retry = job.say("Try again", "Réessaie"), leave = job.say("Leave it there", "Laisse là")
        switch end {
        case .done(let t):
            if !job.dry.isEmpty { return out(.done, job.say("Practice run, nothing changed. I would: ", "Essai, rien n'a changé. Je ferais : ") + job.dry.joined(separator: ", ")) }
            if !job.paged { await showResult(job) }        // the page is the result
            if t.isEmpty, !job.marks.isEmpty { return out(.done, job.marks.count > 1 ? job.say("Follow the numbers", "Suivez les numéros") : job.say("Press what I marked", "Appuyez sur ce que j’ai marqué")) }
            if TextSheet.overflows(t, job.under), let short = await spread(t, job) { return out(.done, short) }
            // Played by the model although there is a solver: said, not hidden.
            if let g = job.unreadGame, job.acts - job.unreadActs > 2, !t.isEmpty { return out(.done, t + " " + (g == "chess" ? job.say("I could not read the board exactly, so I played without my chess engine.", "Je n’ai pas pu lire l’échiquier exactement, j’ai donc joué sans mon moteur d’échecs.") : job.say("I could not read the board exactly, so I played without my solver.", "Je n’ai pas pu lire le plateau exactement, j’ai donc joué sans mon solveur."))) }
            return out(.done, t.isEmpty ? done.last ?? job.say("Nothing needed changing", "Rien à changer") : t)
        case .ask(let q), .cannot(let q): return out(.needsHelp, q, soFar)
        case .refused(let why): let r = Refusal(why); return out(.refused, r.title, [r.next, soFar].filter { !$0.isEmpty }.joined(separator: " "))
        case .frozen(let n):
            return out(.needsHelp, job.say("\(n) is frozen", "\(n) est bloquée"), job.say("It does not answer any more, so I cannot use it. Press Option Command Escape to force it to quit, then try again.", "L’app ne répond plus, je ne peux pas l’utiliser. Option Commande Échap permet de la forcer à quitter, puis réessayez."), [retry, leave])
        case .stuck("look", _):
            return out(.needsHelp, job.say("I can’t see how to do this", "Je ne vois pas comment faire"), job.say("I waited and the screen did not change.", "J’ai attendu et l’écran n’a pas changé.") + " " + soFar, [retry, job.say("I will do that step, then continue", "Je fais cette étape, puis continue"), leave])
        case .stuck(let step, let why):
            let s = Stuck(step, why, job.l)
            return out(.needsHelp, s.title, s.detail + " " + soFar,
                       [retry, job.say("I will do that step, then continue", "Je fais cette étape, puis continue"), leave])
        case .stopped:
            if job.cancelled, !stop.isStopped, !job.reins.stopped { return out(.redirected, job.say("Changed to the new request", "Remplacé par la nouvelle demande"), soFar) }
            return out(.stopped, job.say("Stopped. ", "Arrêté. ") + soFar)
        case .dailyLimit: return out(.needsHelp, job.say("Today's spending limit is reached", "La limite de dépense du jour est atteinte"), soFar, [leave])
        case .model(let why):
            if let t = ClaudeAccess.shared.trouble(why) { return out(.needsHelp, t.title(job.l), t.next(job.l) + " " + soFar, [retry, leave]) }
            let login = why.range(of: "log ?in|sign|auth", options: [.regularExpression, .caseInsensitive]) != nil
            return out(.needsHelp, login ? job.say("Claude is not signed in on this Mac", "Claude n'est pas connecté sur ce Mac") : job.say("Claude did not answer", "Claude n'a pas répondu"), why + " " + soFar, [retry, leave])
        case .tooLong: return out(.needsHelp, job.say("This is taking too many steps", "Cela prend trop d’étapes"), job.say("I can continue, or you can ask for a smaller part. ", "Je peux continuer, ou vous pouvez demander une partie plus petite. ") + soFar, [job.say("Continue", "Continue"), leave])
        case .nothing, .look, .see, .wait, .failed, .deferred, .page, .wrote, .list, .reflex, .listen, .world, .sweep, .files, .again, .slip: return out(.needsHelp, job.say("I could not work out what to do", "Je n’ai pas trouvé quoi faire"), job.say("Say what you want to end up with, and in which app. ", "Dites le résultat voulu, et dans quelle app. ") + soFar, [retry, leave])
        }
    }
    private func help(_ job: Job, _ t: String, _ d: String, _ o: [String]) -> AgentOutcome { AgentOutcome(.needsHelp, t, detail: d, options: o) }

    private func summary(_ job: Job, _ ending: String, _ question: String?, unfinished: Bool = true) -> Past {
        Past(asks: job.asks.isEmpty ? Prompts.ask(job.request.text) : job.asks, lines: job.lines, ending: ending, question: question, unfinished: unfinished, wants: job.handed ? [] : job.wants, complex: job.complex, isChat: job.request.origin.isChat, shown: job.pointing, handsFree: job.request.handsFree, at: Date(), course: job.handed ? nil : job.course,
             borrowed: Array(((job.isRoutine ? job.wants : []) + job.borrowed).prefix(60)), id: job.id, isUnkept: job.offRecord || !keepsProgress() || job.isUnkept || job.usedSecret || job.handed || !remembersTasks)
    }
    /// Among today's tasks, unless a mode, a password or a chat forbids it. Call it with the lock held.
    private func keep(_ job: Job, _ p: Past) {
        guard remembersTasks, keeping.allows(isUnkept: p.isUnkept, words: job.request.text + "\n" + p.ending), !p.isChat, !job.asks.isEmpty, secrets?.keepsBack(job.request.text) != true, !job.request.text.contains(Shield.gone) else { return }
        today.add(p, id: job.id, asked: job.request.text, from: job.from)
    }

    private func close(_ asked: Job, _ out: AgentOutcome) async {
        let isLast: Bool = lock.withLock {
            // A replay swaps in its own job under the same request id.
            guard let job = current, job.id == asked.id else { return false }
            current = nil
            if !job.asks.isEmpty {
                previous = summary(job, "\(out.kind.rawValue): \(out.text)" + (job.wrote.isEmpty ? "" : "\nThe text that was written for the user, now on a page:\n" + job.wrote), out.kind == .needsHelp && out.options.isEmpty ? out.text : nil, unfinished: out.kind != .done)
                if job.reins.stopped { previous?.wants.append(job.say("Stop", "Arrête")) }      // the yes in the older words goes too
                if let p = previous { keep(job, p); if p.isUnkept { designer.unkeep() } }
                undoable = Self.undoable(job, cut: false)
                if out.kind == .done, !job.did.isEmpty, !job.usedSecret, !job.request.origin.isChat { completed = (job.request.text, job.did.map(\.saved)) }
            }
            return true
        }
        gate.log("\(out.kind.rawValue), \(out.steps.count) steps, $\(String(format: "%.5f", out.costUSD))", request: asked.id)
        if asked.course != nil, !asked.request.origin.isChat { progress?.save(nil) }      // it ended, well or not: only an app that ends in the middle leaves one behind
        guard isLast else { return }
        if out.kind != .done { await clearMarks(); await putAway() }      // after a good ending they stay until the user goes on
        await present(out)
        if out.kind == .done, asked.checked, asked.dry.isEmpty, asked.acts > 2, !Self.fellShort(out.text), !stop.isStopped, lock.withLock({ current == nil }) { await MainActor.run { presenter.celebrate(steps: asked.acts, seconds: (nowMs() - asked.began) / 1000) } }
    }
    /// "I could not find it" is an honest ending, not a success to celebrate. Any doubt means no party.
    static func fellShort(_ s: String) -> Bool {
        s.replacingOccurrences(of: "\u{2019}", with: "'").range(of: "n't\\b|\\b(not|cannot|never|unable|failed|nothing|missing|no (results?|match(es)?)|pas|rien|aucune?|impossible|introuvables?|échoué|échec|manquants?)\\b", options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The words of a task that was not carried out. Narrow on purpose: "written, not sent" and "told her you can't come" are good endings.
    static func unfinished(_ said: String, asked: String) -> Bool {
        let s = said.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "[\"\u{201C}«][^\"\u{201D}»]*[\"\u{201D}»]", with: "", options: .regularExpression)
            // What was said or written to somebody is no word about the task: "Replied to Sam that I can't do Friday".
            .replacingOccurrences(of: "\\b(told|telling|tells|saying|says|replied|replying|answered|wrote|texted|emailed|messaged|informed|disant|dit|répondu|écrit|prévenu|informé)\\b((?!\\b(but|mais|however|though)\\b)[^.;])*", with: "", options: [.regularExpression, .caseInsensitive])
        func has(_ p: String, _ t: String) -> Bool { t.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
        let own = "\\bI (could not|couldn't|can't|cannot|can not|was not able|wasn't able|was unable|am unable|am not able|did not manage|didn't manage|have not been able|haven't been able|haven't (confirmed|checked|finished|completed)|have not (confirmed|checked|finished|completed))\\b(?! (come|make it|attend|be there))"
        if has("^\\W*(not (yet )?(completed?|done|finished|possible)|incomplete|non (terminé|fait|abouti)|pas (encore )?(terminé|possible)|impossible (de|d'|to)\\b)", s) || has(own, s) || has("\\bje (n'ai pas (pu|réussi|terminé|confirmé|vérifié)|ne (peux|pouvais|parviens) pas|n'arrive pas|ne suis pas (parvenue?|en mesure))\\b(?! (venir|assister|être là))", s) { return true }
        if FollowUp.isQuestion(asked) { return false }      // "Shipping there isn't possible" is an answer
        if has("\\b(is not|isn't|was not|wasn't|n'est pas|n'était pas) possible\\b", s) { return true }
        if has("\\b(don't|do not|without|except|but not|never|sans|sauf|ne|n'\\w+)\\b", asked.replacingOccurrences(of: "\u{2019}", with: "'")) { return false }      // then it may be the answer, or what was wanted
        return has("\\b(was|were|is|are|has|have)( not|n't)( yet)?( been)?( yet)? (created|completed|saved|finished|added|booked|deleted|moved)\\b|\\bbut not (yet )?(created|completed|saved|finished|added|deleted|moved)\\b|n'(a|ont|est|était) pas (encore )?(pu être|été (créé|enregistré|terminé|ajouté|supprimé|déplacé))", s)
    }

    @MainActor private func present(_ o: AgentOutcome) {
        presenter.point(at: nil)
        switch o.kind {
        case .done, .stopped: presenter.show(.done(o.text, canUndo: o.canUndo, costUSD: o.costUSD))
        case .needsHelp, .refused: presenter.show(.needsHelp(title: o.text, detail: o.detail, options: o.options))
        case .redirected, .busy: break
        }
    }
    func show(_ job: Job, _ s: GlideState) async {
        guard live(job), !job.reins.paused else { return }
        await MainActor.run { presenter.show(s) }
    }
}

extension End { var isFailure: Bool { switch self { case .failed, .stuck: return true; default: return false } } }
extension Origin { var isChat: Bool { if case .chat = self { return true }; return false } }
extension Action {
    var needsScreen: Bool { if element != nil { return true }; switch self { case .scroll, .key, .menu, .drag, .point: return true; default: return false } }
    var kind: String { String(String(describing: self).prefix { $0 != "(" }) }
}
