import AppKit
import Carbon.HIToolbox
import GlideActions
import GlideBrain
import GlideKit
import GlideSafety
import GlideUI
import GlideVoice
import ServiceManagement

/// Owns every part and connects them. No decisions about safety are made here: they live in GlideSafety.
@MainActor final class Controller: NSObject, NSApplicationDelegate {
    private let folder = Edition.current.data
    private lazy var clock = Timings(folder: folder)
    private lazy var history = History(folder: folder)
    private lazy var first = FirstRun(folder: folder)
    private var settings = GlideSettings()
    private var pill: PillPresenter!, relay: Relay!, menu: MenuBarItem!, setup: SetupWindow!, window: SettingsWindow!
    private let stop = StopSignal(), speech = LiveSpeech(), lane = FastInstantLane()
    private lazy var headStart = HeadStart(lane)
    private var eyes: AXEyes!
    private var safe: SafeParts!, sensitive: Sensitive!
    private var gate: Gate!, agent: GlideAgent!, bridge: ChatBridge?, talk: HoldToTalk!, free: HandsFree!
    private var locals = Locals([]), undoable: UndoableSkill?
    private let memory = MemoryStore(), routines = RoutineStore()
    private lazy var list = RoutineList(routines, settings: settings, file: folder.appendingPathComponent("settings.json"))
    private var routineWords: RoutineSkill?
    private var knowing: Knowing!
    private var timers: TimerDesk!, brief: BriefSkill!, briefPage: LocalAnswer?
    private lazy var quick: QuickSkill = { let p = gate.policy; return QuickSkill(sum: QuickSum.answer, maySettings: { AppRules.maySettings(p) }) }()
    private lazy var voice = VoiceMatch(folder: folder)
    private var lesson: VoiceLesson?
    private var handoff: Handoff!, handing: UUID?, coders: Orchestrator!
    private let day = MacDay()
    private lazy var daySkill = DaySkill(day, changed: { s in Task { @MainActor [weak self] in self?.settings.values.usesCalendar = s == .on; if s == .off { self?.settings.values.calendarOff = true } } })
    private var ready: Task<Bool, Never>?, listening: Task<Void, Never>?, ticker: Timer?, hotkey: HotKey?
    private var working = false, testing = false
    private var words: Language { settings.values.language }

    func applicationDidFinishLaunching(_ n: Notification) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        load(); list.onTrouble = { [weak self] in self?.unsaved(kept: true) }; list.start(); build(); connect(); start()
    }
    func applicationWillTerminate(_ n: Notification) {
        stop.stop(); sensitive?.keeper.end(); bridge?.stop(); talk.stop(); timers?.center.stop()
        let a = fast, b = strong, d = sharp, w = worldEyes, c = agent, done = DispatchSemaphore(value: 0)
        Task.detached { await a.stop(); await b.stop(); await d.stop(); await w.stop(); await c?.quit(); done.signal() }
        _ = done.wait(timeout: .now() + 1)
    }

    // MARK: Parts
    private lazy var judge: SafetyJudge = { let g = gate; return SafetyJudge(onCost: { try? g?.record(costUSD: $0, for: UUID()) }) }()
    private let fast = ClaudeProvider.fast(), strong = ClaudeProvider.planner(), sharp = ClaudeProvider.sharp(), worldEyes = ClaudeProvider.sharp()

    private var keeping = KeepRule()
    private let page = PageWindow(), hidden = PrivateFlag(), shelf = PageShelf()
    private var pagesAgain: LastPageSkill!

    private func build() {
        pill = PillPresenter(settings: settings); relay = Relay(pill: pill); menu = MenuBarItem(settings: settings)
        setup = SetupWindow(settings: settings); window = SettingsWindow(settings: settings)
        timers = TimerDesk(language: words); menu.timers = timers.board
        timers.show = { [weak self] in self?.pill.show($0) }
        timers.menuBar = { [weak self] in self?.menu.countdown = $0 }
        timers.busy = { [weak self] in guard let self else { return true }; return self.working || self.menu.needsAnswer || self.pill.typing || self.relay.talking || self.isOpenQuestion }
        stop.onStop { [center = timers.center, spoken] in center.hush(); spoken.hush() }      // Escape twice, the Stop button, the menu
        let box = GateBox()
        let eyes = AXEyes(isBlocked: { box.gate?.isBlocked(AppRef(name: "", bundleID: $0, pid: 0)) ?? true })          // blocked before anything is read
        let sight = PictureEyes(eyes, mayPicture: { [hidden] in !hidden.on && box.gate?.mayPicture($0) == true })          // reads the picture of a window that hides its controls
        // Nothing after this line looks at a window past the shield, except the cameras of games, which ask the gate for every picture.
        safe = SafeParts(sight: sight, clips: SystemClipboard(), gate: { Gate(presenter: pill, eyes: $0, stop: stop, folder: folder.appendingPathComponent("Safety"), config: .app) },
                          keeper: { [stop] in SecretKeeper(vault: .standard, fields: AXSecretFields(eyes), gate: $0, stop: stop) })
        gate = safe.gate; box.gate = gate; self.eyes = eyes
        sensitive = Sensitive(keeper: safe.keeper, settings: settings, menu: menu)      // it ends the mode when the screen locks, the Mac sleeps or another user comes
        sensitive.onMode = { [weak self] in self?.modeChanged() }
        sensitive.onSay = { [weak self] in guard let self else { return }; self.present($0, self.words) }
        settings.onSecrets = { [weak self] in self?.sensitive.show() }
        let judge = self.judge; gate.judge = { await judge.allows($0) }
        if first.mayStart { Task { await judge.warm() } }
        gate.onPermit = { [weak self] a in Task { @MainActor in
            guard let self, !self.settings.values.apps.contains(where: { $0.bundleID == a.bundleID }) else { return }
            self.settings.values.apps.append(.init(bundleID: a.bundleID, name: a.name, rule: .allow))
        } }
        let agentBox = AgentBox()
        knowing = Knowing(settings: settings, window: window, isPrivate: { [hidden] in hidden.on }, isBusy: { agentBox.agent?.isWorking ?? false })
        let own = AXHands(eyes: eyes, stop: stop), hands = safe.hands(PictureHands(own, eyes: sight, stop: stop)), seen = safe.seen
        agent = GlideAgent(eyes: seen, hands: TimedHands(hands, clock: clock), gate: gate, presenter: relay, lane: TimedLane(lane: lane, clock: clock), context: KnowledgeContext(others: JoinedContext(memory: memory, other: ContextOSSource.ifPresent()), knowledge: knowing.knowledge),
                           stop: stop, fast: fast, strong: strong, routines: routines, seer: sharp)
        agent.deep = { ClaudeProvider.strong(effort: "medium") }
        agentBox.agent = agent; agent.secrets = safe.keeper
        let reflex = ReflexRunner(eyes: eyes, hands: own, gate: gate, stop: stop, mayPicture: { [hidden] in !hidden.on && box.gate?.mayPicture($0) == true })
        reflex.ear = Ear(reader: SoundWords.reader, isBusy: { AudioUse.othersRecord }); agent.reflex = reflex
        // Its own eyes: a game asks for a picture many times a minute, and the task's own session must not wait for that.
        agent.worlds = WorldRunner(eyes: eyes, hands: own, gate: gate, stop: stop,
                                   scout: PictureScout(worldEyes, onCost: { try? box.gate?.record(costUSD: $0, for: UUID()) }),
                                   mayPicture: { [hidden] in !hidden.on && box.gate?.mayPicture($0) == true })
        let history = self.history, clock = self.clock, known = knowing.knowledge
        agent.onFinish = { r, o, ms in if isHandedStep(r.origin) { return }; known.answered(o.text); history.add(r, o, ms); clock.ended(r.id, done: o.kind == .done, model: o.costUSD > 0) }
        agent.pages = page; let hidden = self.hidden; agent.isPrivate = { hidden.on }
        // Neither pages nor today's tasks are kept in private or sensitive mode, or from a blocked app.
        let keeper = safe.keeper, open: @Sendable () -> Bool = { !hidden.on && !keeper.isOn }
        keeping = KeepRule(isOpen: open, isBlocked: { box.gate?.isBlocked(AppRef(name: "", bundleID: $0, pid: 0)) ?? true }, holdsSecret: { SafeParts.holdsSecret($0) })
        agent.keeping = keeping; shelf.rule = keeping; shelf.source = { agentBox.agent?.pageSource }; agent.hasSelection = { eyes.hasSelection() }
        page.shelf = shelf; pagesAgain = LastPageSkill(page, shelf: shelf) { [weak pill] in await pill?.ask($0) ?? false }
        pagesAgain.onForgotten = { [weak self] in Task { @MainActor in self?.page.forgetLast(); self?.menu.hasPage = self?.page.hasPage == true } }
        agent.papers = FolderReader(secret: { SafeParts.holdsSecret($0) }, blocked: { box.gate?.isBlocked(AppRef(name: "Finder", bundleID: "com.apple.finder", pid: 0)) ?? true })
        agent.progress = ProgressFile(file: folder.appendingPathComponent("unfinished.json"), secret: { [kept = safe!] in kept.keepsFromOthers($0) }); agent.keepsProgress = { [k = safe.keeper] in !k.isOn }
        handoff = Handoff(agent: agent, eyes: seen, hands: TimedHands(hands, clock: clock), gate: gate, asker: pill, presenter: relay, stop: stop, secret: { SafeParts.holdsSecret($0) })
        handoff.pages = page; handoff.windows = { WindowOrder.now() }
        handoff.onSaveKey = { [weak self] n in Task { @MainActor in self?.sensitive.show(adding: n) } }
        let parts = safe!
        coders = Orchestrator(presenter: relay, asker: pill, gate: gate, stop: stop, secret: { parts.keepsFromOthers($0) }); coders.isPrivate = { hidden.on }
        relay.onShow = { [weak coders] in coders?.covered(by: $0) }
        handoff.background = { [weak coders] in coders?.latest }
        coders.busy = { [weak self] in await MainActor.run { self?.timers.busy() ?? true } }
        coders.news = { [weak self] o, l in self?.heardFromClaudeCode(o, l) }
        let mem = MemorySkill(store: memory, isPrivate: { hidden.on }, isBusy: { [weak agent] in agent?.isExpectingWords ?? false },
                              looksSecret: { SafeParts.holdsSecret($0) }, ask: { [weak pill] in await pill?.ask($0) ?? false })
        mem.onForgotten = { [weak self] in Task { @MainActor in guard let self, !self.working, self.first.mayStart else { return }; self.connectClaude() } }
        let connects = mem.onForgotten; mem.onForgotten = { [weak agent] in agent?.forgetUnfinished(); connects() }
        let forgotten = mem.onForgotten; knowing.onForgotten = { forgotten() }
        let kept = knowing.skill(memory: mem, facts: memory, isPrivate: { hidden.on }, isExpecting: { [weak agent] in agent?.isExpectingWords ?? false }, ask: { [weak pill] in await pill?.ask($0) ?? false })
        let center = timers.center
        brief = BriefSkill(day: day, reminders: { center.items.filter { $0.kind != .timer && Calendar.current.isDateInToday($0.due) }.map { BriefReminder(title: $0.name, at: $0.due) } })
        let asked = RoutineSkill(routines) { [weak pill] in await pill?.ask($0) ?? false }; routineWords = asked
        locals = SafeParts.locals(sensitive.skill, [kept, asked, timers.skill, SpeakingSkill(spoken), pagesAgain, quick, brief, daySkill, MacCare(), AbilitySkill { Powers(control: AXIsProcessTrusted(), pictures: CGPreflightScreenCaptureAccess()) }])      // the first that is certain answers: passwords, then the memory
        bridge = ChatBridge(agent: agent, eyes: seen, gate: gate, secret: { SafeParts.holdsSecret($0) })
        bridge?.thinks = { [weak self] in await MainActor.run { self?.first.mayStart ?? false } }
        let quick = self.quick
        // A finished "open Notes" need not wait for the slower final text. It takes the same way through the gate, and only once.
        // With an "ask me first" rule anywhere, nothing starts early.
        let lane = self.lane, rules = gate.policy
        speech.mayAnswerEarly = { lane.isHarmless($0, language: $1) && AppRules.mayAnswerEarly($0, rules) }
        speech.onEarlyChecked = { clock.note($0 ? "early_text_agreed" : "early_text_differed") }
        // The window is read while the words are still being settled. It stays on this Mac until the request itself is made.
        speech.onRelease = { [weak self] t, whole in Task { @MainActor in
            guard let self else { return }
            let l = self.settings.values.spokenLanguage, said = WakeName.cut(t)
            self.agent.prepare(said, language: l)
            if whole, !quick.knows(said, language: l) { self.agent.think(ahead: said, language: l, whole: true) }
        } }
        startEarly(gate)
        talk = HoldToTalk(key: key(settings.values.talkKey), callbacks: .init(
            onPress: { [weak self] in clock.mark("press"); clock.mark("press_head"); clock.drop("head"); Task { @MainActor in self?.beginListening() } },
            onRelease: { [weak self, speech, soFar] held in
                for m in ["release", "release_text"] { clock.mark(m) }
                clock.close("head", as: "head_start_before_release")
                let goesOn = soFar.goesOn(held: held)
                if held >= 0.2, !goesOn { Task(priority: .userInitiated) { await speech.finish() } }      // at once, however busy the interface is
                Task { @MainActor in self?.endListening(held, goesOn) }
            },
            onInterrupted: { [weak self] in Task { @MainActor in self?.cancelListening() } },
            onDoubleEscape: { [weak self] in clock.stopping(); self?.escapeTwice() },
            onDoubleTap: { [weak self] in Task { @MainActor in guard let self else { return }; if self.listening != nil { self.cancelListening() }; self.writeBigTask() } },
            onMouseMoved: {}))     // the hands watch the pointer themselves, at the moment they use it
        free = HandsFree(.init(
            isAsking: { [weak self] in self?.menu.needsAnswer ?? false }, isTyping: { [weak self] in self?.pill.typing ?? false },
            listening: { [weak self] in guard let self else { return }; if !self.relay.talking { self.kept = self.pill.question; self.under = self.coders.question(under: self.kept) }; self.relay.talking = true; self.pill.isHearing = true; self.pill.show(.listening(transcript: $0, level: $1)) },
            prepare: { [weak self] in if $0.isEmpty { self?.agent.forget(); self?.headStart.reset() }; self?.agent.prepare($0, language: $1) },      // empty: a new request begins
            draft: { [weak self] in guard let self else { return }; self.whileTalking($0, $1, $2, true); if $1 == .pause { let h = self.overheard($0); Task { [forMe = self.forMe] in _ = await forMe.words(h) } } },      // judged in the pause, so that the end need not wait for it
            dropped: { [weak self] in self?.notForMe() },
            submit: { [weak self] in self?.sortOut($0, $1) },
            stop: { [weak self] in self?.halt() },
            microphone: { [weak self] in self?.menu.isHearing = $0 },
            problem: { [weak self] in guard let self, !self.working, !self.menu.needsAnswer else { return }; self.cannotHear($0) }))
        free.attend(to: spoken)
        free.waitsLonger { [head = headStart, may = agent.mayStartEarly] in may() && head.hasBegunAll(of: $0, language: $1) }
    }
    // MARK: For Skyglide, or for a friend
    private lazy var forMe: ForMe = { let g = gate; return ForMe(isPrivate: { [hidden] in hidden.on }, isSecretAnswer: { [k = safe.keeper] in k.mayBeSecret($0, question: $1) }, keepsBack: { [k = safe.keeper] in k.keepsBack($0) || SafeParts.holdsSecret($0) }, onCost: { try? g?.record(costUSD: $0, for: UUID()) }) }()
    private var sorting = 0, lastAsked = (text: "", at: Date.distantPast)
    private func overheard(_ t: String) -> ForMe.Heard {
        var q = ""; if isOpenQuestion, case .needsHelp(let t, _, _)? = pill.question { q = t }
        return .init(WakeName.cut(t), called: free.called, working: working, before: -lastAsked.at.timeIntervalSinceNow < 600 ? lastAsked.text : "", question: q)
    }
    private func notForMe() {
        sorting += 1; agent.forget(takeBack: true)
        // A voice in the room does not take the question of a session away.
        if under != nil, let k = kept, !working, !menu.needsAnswer, !relay.isHolding { under = nil; relay.talking = false; if pill.question == nil { pill.show(k) }; return }
        relay.carryOn(working: working, asking: menu.needsAnswer)
    }
    /// Words without the talk key. What was said to somebody else is let go without a word, and a running task never notices.
    private func sortOut(_ text: String, _ l: Language) {
        if answered(text) { return }
        let h = overheard(text), id = under, own = settings.values.onlyMyVoice && free.ownVoice
        func take(_ t: String) { under = nil; relay.forget(); relay.talking = false; submit(t, .voice, language: l, handsFree: true, ownVoice: own && t == text, on: id, named: h.called == .hey || h.called == .name) }
        if let sure = ForMe.atOnce(h) { return sure ? take(text) : notForMe() }
        sorting += 1; let mine = sorting, holds = pressed, stops = halts
        Task { let t = await forMe.words(h)
            guard mine == sorting, holds == pressed, stops == halts else { return }
            if let t { take(t) } else { await forMe.ignored(h); notForMe() }
        }
    }
    /// Reads answers aloud, only when the user switched it on.
    private let spoken = SpokenAnswers()

    /// What happens before the last word: the first certain opening is really done, and the quick model thinks about the rest without doing anything.
    private var whileTalking: @Sendable (String, Quiet, Language, Bool) -> Void = { _, _, _, _ in }
    private func startEarly(_ gate: Gate) {
        let clock = self.clock, rules = gate.policy, head = headStart, agent = self.agent!, hidden = self.hidden, lane = self.lane, quick = self.quick
        agent.mayStartEarly = { AppRules.mayStartEarly(rules) }
        agent.quietReview = { a, r in await Gate.$quiet.withValue(true) { await gate.review(a, app: nil, snapshot: nil, request: r) } }
        agent.quietReviewIn = { a, s, r in await Gate.$quiet.withValue(true) { await gate.review(a, app: s.app, snapshot: s, request: r) } }
        agent.stillMeant = { lane.openings(of: $0, settled: true, long: true, language: $1) }
        agent.several = { let all = lane.several($0, language: $1); if !all.isEmpty, WorkingFor.origin != nil { clock.instant() }; return all }
        agent.onAhead = { e in if e == .headStart { clock.close("press_head", as: "head_start"); clock.mark("head") } else { clock.note(e.rawValue) } }
        let hear: @Sendable (String, Quiet, Language, Bool) -> Void = { raw, quiet, l, handsFree in
            let text = WakeName.cut(raw), settled = quiet != .talking
            agent.heard(text)      // before the private mode check: it sends nothing
            guard !hidden.on else { return }
            while let a = head.next(text, settled: settled, long: quiet == .pause, language: l) { agent.headStart(a, said: text, language: l, handsFree: handsFree) }
            if quiet == .pause { return }
            if settled, quick.knows(text, language: l) { return }
            if settled { agent.think(ahead: text, language: l) } else { agent.prepare(text, language: l) }      // the window is read first, so a guess need not wait for it
        }
        whileTalking = hear
        speech.onDraft = { hear($0, $1 ? .breath : .talking, $2, false) }
        speech.onPause = { hear($0, .pause, $1, false) }
    }

    private func connect() {
        pill.sheet = page
        page.onBegin = { [weak self] in self?.relay.writing = true; self?.menu.hasPage = true }
        relay.onState = { [weak self] in self?.changed($0) }
        relay.onEnding = { [clock] in clock.shown() }; page.onWords = { [clock] in clock.worded() }
        pill.onStop = { [weak self] in self?.halt() }
        pill.onUndo = { [weak self] in self?.undo() }
        pill.onClose = { [weak self] in self?.timers.closed(); self?.endLesson() }
        pill.onOption = { [weak self] in guard let self else { return }
            // A button under the question of a session answers that one, whatever its words are.
            if let id = self.coders.question(under: self.pill.answering) { return self.submit($0, .typed, offered: true, on: id) }
            guard !self.timers.took($0), !self.openedBrief($0), !self.handoff.took($0) else { return }; self.submit($0, .typed, offered: true) }
        pill.onSubmit = { [weak self] in guard let self else { return }; self.submit($0, .typed, on: self.coders.question(under: self.pill.answering)) }
        pill.onApprovalChange = { [weak self] in self?.menu.needsAnswer = $0; self?.clock.asking($0) }
        menu.onType = { [weak self] in self?.type() }
        menu.onBig = { [weak self] in self?.writeBigTask() }
        big.desk.onStart = { [weak self] in self?.submit($0, .typed, big: $1) }
        menu.onAnswer = { [weak self] in self?.pill.takeKeyboard() }
        menu.onPage = { [weak self] in self?.page.show() }
        menu.pages = { [weak self] in guard let self else { return [] }; return self.shelf.titles.map { .init(id: $0.id, title: $0.text, day: PageDay.said($0.at, self.words)) } }
        menu.onEarlier = { [weak self] id in guard let self else { return }; Task { if let p = await self.shelf.page(id), await self.page.bring(p) { self.menu.hasPage = true } else { self.pill.show(.needsHelp(title: self.words == .en ? "That page can’t open right now" : "Cette page ne peut pas s’ouvrir", detail: self.words == .en ? "Another page may still be being written. Try again in a moment." : "Une autre page est peut-être en cours d’écriture. Réessayez dans un instant.", options: [])) } } }
        menu.onForgetPages = { [weak self] in guard let self else { return }; Task { self.present(await self.pagesAgain.forgetAll(self.shelf, self.words), self.words) } }
        settings.onForgetTasks = { [weak self] in self?.agent.forgetTasks() }
        menu.onUndo = pill.onUndo; menu.onStop = pill.onStop
        menu.onSettings = { [weak self] in self?.refresh(); self?.window.show() }
        menu.onSetup = { [weak self] in self?.setup.show() }
        settings.onChange = { [weak self] in self?.apply($0) }
        settings.onRunRoutine = { [weak self] in self?.submit($0.request, .routine($0.name)) }
        settings.onBrief = { [weak self] in guard let self else { return }; Task { self.present(await self.brief.today(self.words), self.words) } }
        settings.onLearnVoice = { [weak self] in self?.learnVoice() }
        settings.onShowLogFile = { [folder] in NSWorkspace.shared.activateFileViewerSelecting([folder.appendingPathComponent("history.jsonl")]) }
        settings.onCheckPermissions = { [weak self] in self?.setup.show() }
        settings.alwaysBlocked = words == .en ? ["Password managers", "Banking and payment apps", "Keychain"] : ["Gestionnaires de mots de passe", "Banques et paiements", "Trousseaux"]
        settings.ownKey = first.isPublic; settings.onAccount = { [weak self] in self?.first.welcome?.passed = false; self?.setup.show() }
        setup.model.welcome = first.welcome
        if let w = first.welcome {
            w.openModel = settings.values.openModel; if !w.openModel.isEmpty { w.passed = true }
            w.findModels = { await LocalModels.shared.list()?.map(\.name) }
            w.onOpenModel = { [weak self] in self?.settings.values.openModel = $0 }
        }
        first.connect = { [weak self] in guard let self else { return .unknown }; self.connectClaude(); _ = await self.ready?.value; return self.trouble }
        first.disconnect = { [weak self] in guard let self else { return }; self.halt(); self.ready = nil; await self.fast.stop(); await self.strong.stop(); await self.worldEyes.stop(); await self.judge.stop(); await self.forMe.stop() }
        setup.model.onTest = { [weak self] in self?.testing = true; self?.submit($0, .typed) }
        setup.model.onFinish = { [weak self] in self?.settings.values.setupDone = true; self?.setup.close() }
    }

    private func start() {
        EditMenu.install(words); menu.install(); apply(settings.values)
        do { try bridge?.start() } catch ChatBridge.Problem.alreadyRunning { NSApp.terminate(nil); return } catch { gate.log("bridge failed", request: UUID()) }
        timers.start(); knowing.start(); Task.detached { [quick] in quick.warm() }
        if first.mayStart { connectClaude() }
        Task { await speech.prewarm(settings.values.spokenLanguage) }
        warm()
        hotkey = HotKey { [weak self] in self?.type() }      // control option space
        listenForKeys()
        ticker = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        if !settings.values.setupDone || !setup.model.ready || !first.mayStart && !first.onlyChats { setup.show() }
    }
    private var trouble: ClaudeTrouble?
    private func connectClaude() {
        ready = Task { [agent, first] in
            do { try await agent!.start(); trouble = nil; return true } catch {
                if first.isPublic { if case GlideError.unsupported(let why)? = error as? GlideError { trouble = ClaudeTrouble(rawValue: why) ?? ClaudeTrouble(error: why) } else { trouble = .unknown } }
                return false
            }
        }
        if let w = first.welcome { Task { [judge, ready] in let ok = await ready?.value == true; if first.mayStart { w.link = ok ? .works : .failed(trouble ?? .unknown) }; if ok { await judge.warm() } } }
    }
    /// The first start may have been offline, out of credit or signed out, so the next request tries again.
    private func reached() async -> Bool {
        if await ready?.value == true { return true }
        guard first.mayStart else { return false }
        connectClaude(); return await ready?.value == true
    }

    // MARK: Voice
    private func beginListening() {
        if let t = tapped {
            tapped = nil; tapping?.cancel()
            if t.hasWords { for m in ["release", "release_text"] { clock.mark(m) }; swallowed = true; reading = listening != nil; Task { await speech.finish() }; return }      // a second tap: that was all
        }
        swallowed = false
        spoken.hush(); warm(); agent.forget(); headStart.reset(); timers.hush(); leaveLesson()
        if !reading { listening?.cancel(); parts.forget() }              // words that are still being read are kept: this press adds to them
        if !reading { under = coders.question(under: pill.question) }     // the answer belongs to what stood there when the key went down
        reading = false; relay.talking = true
        // An open card or a line being typed stays until the key is really held: it may be a tap, or the start of a shortcut.
        pressed += 1; let press = pressed, typed = pill.typing; parts.begin(press); kept = pill.question; heardNow = ("", 0); shy = kept != nil || menu.needsAnswer || typed; wasTyping = typed; pill.isHearing = false
        soFar.begin(mayGoOn: !typed && !menu.needsAnswer)
        if shy { Task { [weak self] in try? await Task.sleep(for: .milliseconds(typed ? 900 : 260)); guard let self, self.pressed == press, self.relay.talking else { return }; self.shy = false; self.showListening() } }      // right option also writes €, [ and {, so a line being typed waits longer
        showListening()
        clock.close("press", as: "press_to_listening")
        let l = settings.values.spokenLanguage, stream = speech.start(language: l, privateMode: settings.values.privateMode), held = free.keyDown()
        agent.prepare("", language: l)
        listening = Task { [weak self] in
            defer { self?.free.keyDone(held) }
            var said = "", level = 0.0
            for await e in stream {
                guard let self, !Task.isCancelled else { return }
                let mine = self.pressed == press                         // false once the key went down again
                switch e {
                case .level(let v): guard mine else { break }; level = v; self.pill.isHearing = true; self.heardNow = (said, level); self.showListening()
                case .partial(let t): guard mine else { break }; if self.wasTyping, !t.isEmpty { self.shy = false }; said = WakeName.cut(t); self.soFar.set(t, words: said); self.agent.heard(said); self.agent.prepare(said, language: l); self.heardNow = (said, level); self.showListening()
                case .final(let t):
                    self.clock.close("release_text", as: "speech_end_to_text")
                    let heard = WakeName.cut(t).trimmingCharacters(in: .whitespacesAndNewlines)
                    if mine { self.reading = false }
                    self.partEnded(press, heard, l); return
                case .failed(let why):
                    if mine { self.reading = false; self.tapped = nil; self.tapping?.cancel() }
                    switch self.parts.ended(press, "") {
                    case .wait: return                                   // the other press decides
                    case .request(let all): self.requested(all, l); return
                    case .nothing: self.relay.talking = false; self.pill.isHearing = true
                    }
                    self.cannotHear(why); return
                }
            }
            if let self, !Task.isCancelled { self.partEnded(press, "", l) }      // it ended without a word about why
        }
    }
    private var shy = false, pressed = 0, kept: GlideState?, under: String?, heardNow = ("", 0.0), wasTyping = false
    /// What the presses of the key have said that is not a request yet, and whether the last one is over but not read to its end.
    private var parts = SpokenParts(), reading = false
    private func partEnded(_ press: Int, _ text: String, _ l: Language) {
        if press == pressed { tapped = nil; tapping?.cancel() }
        switch parts.ended(press, text) {
        case .nothing: nothingSaid()
        case .wait: if text.isEmpty, pressed == press { nothingSaid() }
        case .request(let all): requested(all, l)
        }
    }
    private func requested(_ text: String, _ l: Language) {
        pill.isHearing = true
        if answered(text) { return }
        relay.forget(); relay.talking = false; let id = under; under = nil; submit(text, .voice, language: l, on: id)
    }
    private func showListening() { if !shy, !menu.needsAnswer { pill.show(.listening(transcript: heardNow.0, level: heardNow.1)) } }
    /// Nothing was said: what was there before comes back.
    private func nothingSaid() {
        pressed += 1; pill.isHearing = true
        if wasTyping, !pill.typing, !menu.needsAnswer { shy = false; relay.talking = false; wasTyping = false; pill.startTyping(); return }      // the line and what is in it
        if shy { shy = false; relay.talking = false; return }
        if !working, !menu.needsAnswer, !relay.isHolding, let k = kept { relay.talking = false; if pill.question == nil { pill.show(k) } } else { relay.carryOn(working: working, asking: menu.needsAnswer) }
    }
    /// A spoken no closes a card that waits for a yes. A spoken yes does not press it, since anybody in the room could say it: the card stays.
    private func answered(_ text: String) -> Bool {
        guard menu.needsAnswer else { return false }
        switch SpokenReply(text) {
        case .yes: relay.carryOn(working: working, asking: true); return true
        case .no: relay.talking = false; pill.dismiss(); return true
        case nil: return false
        }
    }
    /// A question the agent asked, with its answers as buttons. A timer or the brief does not take its place.
    private var isOpenQuestion: Bool { if case .needsHelp(let t, _, let o)? = pill.question { !o.isEmpty || t.contains("?") } else { false } }
    private func cannotHear(_ why: String) { pill.show(.needsHelp(title: words == .en ? "I can’t hear you" : "Je ne vous entends pas", detail: why, options: [])) }
    private func endListening(_ held: TimeInterval, _ goesOn: Bool) {
        if swallowed { swallowed = false; return }
        if goesOn, listening != nil { return listenOn() }
        if held < 0.2 { return cancelListening() }                       // a tap, not a request
        reading = listening != nil
        Task { await speech.finish() }                                  // again, in case the hold had not begun when the key went up
    }
    /// After a tap: listens without the key until the user has finished, and closes quietly when nothing comes.
    private func listenOn() {
        let press = pressed; tapped = TapToTalk(at: ProcessInfo.processInfo.systemUptime)
        tapping?.cancel(); tapping = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(80))
                guard let self, !Task.isCancelled, self.pressed == press, var t = self.tapped else { return }
                let next = t.next(self.heardNow.0, at: ProcessInfo.processInfo.systemUptime); self.tapped = t
                switch next {
                case .wait: continue
                case .finish: self.tapped = nil; for m in ["release", "release_text"] { self.clock.mark(m) }; self.reading = self.listening != nil; await self.speech.finish(); return
                case .cancel: self.tapped = nil; self.cancelListening(); return
                }
            }
        }
    }
    private var tapped: TapToTalk?, tapping: Task<Void, Never>?, swallowed = false
    private let soFar = HeardSoFar()
    /// macOS answers the first question about apps slowly, so it is asked while the user is still talking.
    private func warm() { Task.detached { [eyes] in _ = await eyes?.app(named: "no app has this name") } }
    private func cancelListening() {
        tapped = nil; tapping?.cancel()
        listening?.cancel(); agent.forget(takeBack: true); Task { await speech.cancel() }
        partEnded(pressed, "", settings.values.spokenLanguage); reading = !parts.isEmpty
    }

    // MARK: Requests
    private func submit(_ text: String, _ origin: Origin, language: Language? = nil, handsFree: Bool = false, ownVoice: Bool = false, offered: Bool = false, on id: String? = nil, named: Bool = false, big: BigTask? = nil) {
        // "Run Tidy": one that is only written down is asked for in its own words, so what Skyglide answers by itself has it first.
        if big == nil, !offered, id == nil, origin == .voice || origin == .typed, !isOpenQuestion, let r = routineWords?.words(for: text) { return submit(r.request, .routine(r.name), language: language, handsFree: handsFree, ownVoice: ownVoice) }
        summing?.cancel(); spoken.hush(); tongue = language ?? words
        if origin == .voice { free.invite() }
        var r = Request(text: text, origin: origin, language: language ?? words); r.handsFree = handsFree; r.ownVoice = ownVoice
        if let big { BigTask.shelf.put(big, for: r.id) }
        submitted += 1
        // "Type ana, tab, sunflower": only the page in front tells whether that is a password, so it is looked at first. A newer request or a stop meanwhile wins.
        guard !offered, safe.keeper.needsLook(r) else { return take(r, offered: offered, on: id, named: named) }
        let now = submitted, stops = halts, q = r
        Task { await safe.keeper.look(q) { [eyes] in await eyes?.frontApp() }; guard submitted == now, halts == stops else { safe.keeper.ended(q.id); return }; take(q, offered: offered, on: id, named: named) }
    }
    private func take(_ said: Request, offered: Bool, on id: String?, named: Bool) {
        var r = said; let origin = r.origin, handsFree = r.handsFree
        // Before anything else sees the request: a password in it is taken out here, and `text` is not used below.
        var q = agent?.openQuestion ?? ""; if q.isEmpty, isOpenQuestion, case .needsHelp(let t, _, _)? = pill.question { q = t }
        let (clean, said) = safe.received(r, offered: offered, question: q), given = safe.keeper.given(clean); r = clean
        let text = clean.text
        if origin == .voice || origin == .typed { lastAsked = (said, Date()) }
        clock.begin(r.id, voice: origin == .voice && !handsFree); asking += 1
        let mine = asking, stops = halts, asked = r, answers = coders.isAnswer(text, on: id)
        Task {
            if given == .ready { await safe.keeper.began(asked, in: await eyes?.frontApp()) }
            // Answered on this Mac at once. A task that is already running goes on.
            if UndoWords.match(text), !handsFree, !answers, await undoLocal() { return }
            // The words on a button were written by the model, so they never reach what Skyglide answers by itself.
            if !offered, !answers, given == .none, WakeName.isStop(text) || agent?.isAboutTask(text) != true, let (a, by) = await locals.answer(asked) {
                agent?.talkMovedOn()
                agent?.letGo()      // "pause the music" held the next step back
                clock.local(asked.id, ok: a.ok)
                if by === timers.skill, working, WakeName.isStop(text) { halt() }
                if halts == stops || by === timers.skill, mine > shownLast { shownLast = mine; shown(a, for: asked, by: by); if by === quick { inCalculator(asked) } }
                return
            }
            if Self.stops(text, working: working, sessions: coders.count, offered: offered) { halt(); return }      // the task is only stopped, so it can still be continued or undone
            guard halts == stops, mine > handedLast else { safe.keeper.over([asked.id]); return }
            handedLast = mine
            undoable = nil; hand(asked, stops, offered: offered, on: id, named: named)
        }
    }
    /// The pill has the answer already. The sum is also typed into Calculator, behind the other windows, when it was named or is open.
    private func inCalculator(_ r: Request) {
        summing?.cancel(); guard !working, let agent else { return }
        summing = Task { await Gate.$quiet.withValue(true) { _ = await agent.calculator.show(r) } }      // the answer is there already, so this is never worth a card
    }
    private var summing: Task<Void, Never>?
    /// "Stop" also ends what only works in the background.
    nonisolated static func stops(_ t: String, working: Bool, sessions: Int, offered: Bool) -> Bool { (working || sessions > 0) && !offered && WakeName.isStop(t) }
    private var submitted = 0, asking = 0, shownLast = 0, handedLast = 0, tongue = Language.en
    private func shown(_ a: LocalAnswer, for r: Request, by skill: LocalSkill?) {
        let (asked, answer) = History.kept(r, a.blocks.isEmpty ? a.text : "(shown on a page)", by: skill)
        history.add(asked, answer: answer, ok: a.ok)
        undoable = skill as? UndoableSkill; let can = undoable?.canUndo == true; menu.canUndo = can
        present(a, r.language, canUndo: can, keep: skill is QuickSkill)
        if !(skill is SpeakingSkill) { spoken.say(a.spoken ?? a.text, language: r.language) }
    }
    private func present(_ a: LocalAnswer, _ l: Language, canUndo: Bool = false, keep: Bool = false) {
        let bad = Refusal(a.text)
        let s = a.ok ? GlideState.done(a.text, canUndo: canUndo, costUSD: 0) : .needsHelp(title: bad.title, detail: bad.next, options: [])
        if working { relay.aside(s, seconds: 2.5 + min(4, Double(a.text.count) / 30)) { [weak self] in self?.working ?? false } } else { pill.show(s) }
        guard !a.blocks.isEmpty else { return }
        Task { let t = a.title.isEmpty ? a.text : a.title; shelf.next(t, keep: keep); await page.begin(title: t, language: l); shelf.begun(); for b in a.blocks { _ = await page.add(b) }; await page.finish(note: nil); relay.writing = false }
    }
    private func hand(_ r: Request, _ stops: Int, offered: Bool, on id: String?, named: Bool) {
        handing = r.id; working = true; menu.isWorking = true
        let steers = agent?.steers(r.text) == true
        if !(steers && menu.needsAnswer) { relay.show(.thinking(r.text)) }      // anything shown would answer the card with no
        Task {
            guard await reached() else {
                safe.keeper.over([r.id]); working = false; menu.isWorking = false; relay.forget()
                if first.isPublic, let t = first.trouble ?? trouble { pill.show(.needsHelp(title: t.title(words), detail: t.next(words), options: [])); return }
                pill.show(.needsHelp(title: words == .en ? "I can’t reach Claude" : "Je n’arrive pas à joindre Claude",
                                     detail: words == .en ? "Check that Claude Code is signed in, then ask again." : "Vérifiez que Claude Code est connecté, puis redemandez.", options: []))
                return
            }
            if halts != stops { safe.keeper.over([r.id]); working = false; menu.isWorking = false; pill.dismiss(); return }      // stopped while Skyglide was still starting
            let began = Date()
            // The words on a button were written by a model, so they never start what a Claude session asks for.
            // A choice of a Claude Code session is the exception: it only answers the question it stood under.
            var own: AgentOutcome?
            if !steers || id != nil { if !offered { own = await coders.answer(r, on: id, named: named) } else if let id { own = await coders.pressed(r, on: id) }; if own != nil || offered { handoff.interrupt() } else if !steers { own = await handoff.answer(r) } }
            if let o = own {
                agent.talkMovedOn()
                safe.keeper.over([r.id])      // a password said in these words is not kept any longer
                var kept = r; if safe.keepsFromOthers(r.text) { kept = Request(id: r.id, text: "(not kept, it looked like a password)", origin: r.origin, language: r.language, at: r.at) }
                safe.keeper.ended(r.id); history.add(kept, o, Date().timeIntervalSince(began) * 1000)
                if handing == r.id { working = false; menu.isWorking = false; if o.kind == .stopped { pill.dismiss() } }      // a newer task keeps going
                return
            }
            await agent.run(r)
        }
    }
    /// A question, or the end, of a session that worked in the background.
    private func heardFromClaudeCode(_ o: AgentOutcome, _ l: Language) {
        tongue = l; relay.show(Orchestrator.state(o))
    }
    private func undo() { Task { if await !undoLocal() { await agent.undo() } } }
    /// The last thing Skyglide did by itself, if nothing else was asked since.
    private func undoLocal() async -> Bool {
        guard let u = undoable, u.canUndo, let a = await u.undoLast(words) else { return false }
        undoable = nil; menu.canUndo = false; agent?.talkMovedOn(); present(a, words); return true
    }
    /// The brief comes as one quiet line. Its page opens only when the user wants it.
    private func morning() {
        let v = settings.values, last = UserDefaults.standard.object(forKey: "briefLast") as? Date
        guard v.briefDaily, !hidden.on, !timers.busy(), BriefTime.isDue(now: Date(), minute: v.briefAt, last: last) else { return }
        UserDefaults.standard.set(Date(), forKey: "briefLast")
        Task {
            let a = await brief.today(words); guard a.ok, !timers.busy() else { return }
            briefPage = a; pill.show(.needsHelp(title: a.text, detail: "", options: [briefWord]))
        }
    }
    private var briefWord: String { words == .en ? "Show my brief" : "Voir mon brief" }
    private func openedBrief(_ option: String) -> Bool { guard option == briefWord, let a = briefPage else { return false }; briefPage = nil; present(a, words); return true }

    /// Three sentences, read aloud once. Nothing of the sound is kept.
    private func learnVoice() {
        lesson?.cancel(); let l = settings.values.spokenLanguage
        let new = VoiceLesson(voice, language: l) { [weak self] e in MainActor.assumeIsolated { self?.lessonSaid(e, l) } }
        lesson = new; new.start()
    }
    /// The lesson and its card go, because the user does something else now.
    private func leaveLesson() { guard lesson != nil else { return }; endLesson(); pill.dismiss() }
    private func type() { leaveLesson(); pill.startTyping() }
    private lazy var big = BigTaskWindow(settings: settings)
    private func writeBigTask() { leaveLesson(); big.desk.canChoose = LocalModels.shared.model == nil; big.show() }
    private func endLesson() { guard let l = lesson else { return }; lesson = nil; l.cancel(); if !voice.isEnrolled { settings.values.onlyMyVoice = false } }
    private func lessonSaid(_ e: VoiceLesson.Event, _ l: Language) {
        guard lesson != nil else { return }
        switch e {
        case .read(let n): pill.show(.needsHelp(title: VoiceMatch.sentences(l)[n], detail: words == .en ? "Read this aloud, \(n + 1) of 3." : "Lisez ceci à voix haute, \(n + 1) sur 3.", options: []))
        case .level: break
        case .again(let why): pill.show(.needsHelp(title: why, detail: "", options: []))
        case .done: lesson = nil; settings.knowsMyVoice = true; pill.show(.done(words == .en ? "I know your voice now." : "Je connais votre voix maintenant.", canUndo: false, costUSD: 0))
        case .failed(let why): lesson = nil; if !voice.isEnrolled { settings.values.onlyMyVoice = false }; pill.show(.needsHelp(title: why, detail: "", options: []))
        }
    }
    /// Runs off the main thread on purpose, so a busy interface can never delay a stop.
    nonisolated private func escapeTwice() { stop.stop(); Task { @MainActor in self.halt() } }
    private var halts = 0
    private func halt() { halts += 1; summing?.cancel(); endLesson(); stop.stop(); listening?.cancel(); tapped = nil; tapping?.cancel(); parts.forget(); reading = false; wasTyping = false; free.drop(); Task { await speech.cancelAll() }; relay.talking = false; pill.stopped(); pill.point(at: nil); if !working { pill.dismiss() } }

    private func changed(_ s: GlideState) {
        switch s {
        case .thinking, .acting, .listening, .approval: working = true
        case .done(let text, let undo, _): spoken.say(text, language: tongue); working = false; menu.canUndo = undo; if testing { setup.model.tested = true; testing = false }
        case .needsHelp(let title, _, _): spoken.say(title, language: tongue); working = false; testing = false; free.invite(question: true)
        case .hidden: working = false
        }
        menu.isWorking = working
        if !working { pill.point(at: nil) }
        settings.costTodayEUR = gate.ledger.spentTodayEUR
    }

    // MARK: Settings
    private func load() {
        defer { page.settings = settings; LocalModels.shared.model = settings.values.openModel; settings.openModels = { await LocalModels.shared.list()?.map(\.name) } }
        if let d = try? Data(contentsOf: folder.appendingPathComponent("settings.json")), let v = try? JSONDecoder().decode(GlideSettings.Values.self, from: d) { settings = GlideSettings(v) }
        else { var v = GlideSettings.Values(); if Locale.preferredLanguages.first?.hasPrefix("fr") == true { v.language = .fr; v.spokenLanguage = .fr }; settings = GlideSettings(v) }
    }
    private var applied: GlideSettings.Values?
    private func apply(_ v: GlideSettings.Values) {
        let old = applied; applied = v
        list.changed(v.routines)      // first, so that what the list could not write goes into this file
        if old != nil { do { try list.saved(v).write(to: folder.appendingPathComponent("settings.json"), options: .atomic); isUnsaved = false } catch { if !isUnsaved { unsaved(kept: false) }; isUnsaved = true } }
        if old?.talkKey != v.talkKey { talk.key = key(v.talkKey) }
        if old != nil, old?.spokenLanguage != v.spokenLanguage { Task { await speech.prewarm(v.spokenLanguage) } }
        if old != nil, old?.openAtLogin != v.openAtLogin { if v.openAtLogin { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() } }
        if let old, old.openModel != v.openModel { LocalModels.shared.model = v.openModel; first.welcome?.openModel = v.openModel; if !first.mayStart { first.welcome?.passed = false }; if first.mayStart { connectClaude() } }      // the next request already goes to the other one
        WakeName.choose(v.callName)
        if old == nil { day.calendar = v.usesCalendar ? .on : v.calendarOff ? .off : .unset; day.mail = v.countsMail }
        else {
            if old?.usesCalendar != v.usesCalendar, (day.calendar == .on) != v.usesCalendar {
                if v.usesCalendar { settings.values.calendarOff = false; Task { if await !day.switchOnCalendar() { settings.values.usesCalendar = false } } } else { day.calendar = .off; settings.values.calendarOff = true }
            }
            if old?.countsMail != v.countsMail { if v.countsMail { Task { await day.switchOnMail() } } else { day.mail = false } }
        }
        timers?.board.language = v.language; settings.knowsMyVoice = voice.isEnrolled
        free.answer(only: v.onlyMyVoice ? voice : nil)
        if v.privateMode || !v.onlyMyVoice { endLesson() }
        if old != nil, old?.onlyMyVoice != v.onlyMyVoice, v.onlyMyVoice, !voice.isEnrolled { learnVoice() }
        routinesChanged(old?.routines, v.routines)
        spoken.set(on: v.speaksAnswers, language: v.spokenLanguage); if v.privateMode { spoken.forget() }
        if v.listensForName, !v.privateMode, first.mayStart { Task { [forMe] in await forMe.warm() } }
        free.apply(on: v.listensForName, privateMode: v.privateMode, language: v.spokenLanguage)
        hidden.on = v.privateMode; knowing?.privacy(v.privateMode); AppRules.apply(v, before: old, to: gate.policy); gate.language = v.language
        shelf.check(); modeChanged()
    }
    /// A file could not be written. Said once, until one can be again.
    private var isUnsaved = false
    private func unsaved(kept: Bool) { pill.show(.needsHelp(title: words == .en ? "Your last change is not saved" : "Votre dernier changement n’est pas enregistré", detail: kept ? (words == .en ? "Your list of routines could not be written. The change stays in Settings and is tried again. Check that your disk has room." : "La liste de vos routines n’a pas pu être écrite. Le changement reste dans Réglages et sera réessayé. Vérifiez qu’il reste de la place sur le disque.")
        : (words == .en ? "It works until Skyglide closes. Check that your disk has room, then change it once more." : "Il reste actif tant que Skyglide est ouvert. Vérifiez qu’il reste de la place sur le disque, puis refaites-le."), options: [])) }
    /// Private or sensitive mode went on or off.
    private func modeChanged() { if !keeping.isOpen() { agent?.unkeep(); agent?.forgetUnfinished() }; showTasks() }
    private func key(_ k: TalkKey) -> HoldKey { switch k { case .rightOption: .rightOption; case .rightCommand: .rightCommand; case .fn: .function } }

    // MARK: Every two seconds
    private var keysOn = false, wasReady = false
    private func listenForKeys() { guard !keysOn else { return }; do { try talk.start(); keysOn = true } catch {} }
    private func tick() {
        setup.model.refresh(); listenForKeys(); free.check(); timers.tick(); morning()                                // permissions can arrive at any time
        if setup.model.ready, !wasReady {
            wasReady = true
            if !keysOn, !HoldToTalk.hasPermission { HoldToTalk.requestPermission() }    // macOS asks at most once
            Task { [weak self, speech] in
                guard let l = self?.settings.values.spokenLanguage else { return }
                await speech.prewarm(l)
                if let why = await speech.problem(l), let self, !self.working {
                    self.pill.show(.needsHelp(title: self.words == .en ? "Voice is not ready" : "La voix n’est pas prête", detail: why, options: []))
                }
            }
        }
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: Date()), minute = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let day = "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
        guard !timers.busy(), agent?.isPaused != true, let r = settings.values.routines.first(where: { Routines.isDue($0, minute: minute, day: day, ran: ran) }) else { return }
        ran[r.id.uuidString] = day; submit(r.request, .routine(r.name))
    }
    /// The day each routine last ran. Kept on disk, so quitting never runs one twice.
    private var ran: [String: String] { get { UserDefaults.standard.dictionary(forKey: "routineDays") as? [String: String] ?? [:] } set { UserDefaults.standard.set(newValue, forKey: "routineDays") } }
    /// A routine that is new, moved or switched on after its time waits for tomorrow.
    private func routinesChanged(_ old: [GlideUI.Routine]?, _ new: [GlideUI.Routine]) {
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: Date()), m = (c.hour ?? 0) * 60 + (c.minute ?? 0), day = "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
        if old == nil, UserDefaults.standard.object(forKey: "routineDays") != nil { return }
        for r in new { guard let at = r.dailyAt, at < m else { continue }; let o = old?.first { $0.id == r.id }; if o?.dailyAt != at || o?.isOn != r.isOn { ran[r.id.uuidString] = day } }
    }
    private func refresh() {
        settings.costTodayEUR = gate.ledger.spentTodayEUR
        showTasks()
        settings.log = history.recent(60).map { .init(at: $0.at, text: $0.said + (words == .fr ? " : " : ": ") + $0.answer) }
    }
    private func showTasks() {
        settings.tasks = agent?.tasksOfToday.map { .init(at: $0.at, text: $0.asked + ($0.ended.isEmpty ? "" : (words == .fr ? " : " : ": ") + $0.ended)) } ?? []
    }
}

/// When a daily routine runs: at its time, or up to two hours later if the Mac was asleep or busy then. Once a day.
enum Routines {
    static func isDue(_ r: GlideUI.Routine, minute: Int, day: String, ran: [String: String]) -> Bool {
        guard r.isOn, let at = r.dailyAt else { return false }
        return minute >= at && minute - at <= 120 && ran[r.id.uuidString] != day
    }
}

final class GateBox: @unchecked Sendable { weak var gate: Gate? }
final class AgentBox: @unchecked Sendable { weak var agent: GlideAgent? }

/// Control, option and space opens the typing line from any app.
@MainActor final class HotKey {
    private var ref: EventHotKeyRef?, handler: EventHandlerRef?; private let run: () -> Void
    init(_ f: @escaping () -> Void) {
        run = f
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, e, me in
            var id = EventHotKeyID()
            GetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard id.signature == 0x474C4454, let me else { return OSStatus(eventNotHandledErr) }
            MainActor.assumeIsolated { Unmanaged<HotKey>.fromOpaque(me).takeUnretainedValue().run() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x474C4454, id: 1), GetEventDispatcherTarget(), 0, &ref)
    }
}

/// Read from the agent, set from Settings.
final class PrivateFlag: @unchecked Sendable {
    private let lock = NSLock(); private var v = false
    var on: Bool { get { lock.withLock { v } } set { lock.withLock { v = newValue } } }
}
