import Foundation
import GlideKit

/// "Ask Claude Code to fix the login bug in my shop project, and tell me when it is done."
/// Starts Claude Code in the folder the user named, passes its questions on, and says what came out. Several can work side by side, and a stop ends all of them.
/// It never allows anything itself: what Claude Code asks permission for stands on a card, and only the user's click says yes, once.
public final class Orchestrator: @unchecked Sendable {
    enum State: Equatable { case working, asking, idle }
    private final class Run: @unchecked Sendable {
        let session: CodeSession, name: String, folder: URL, language: Language
        var state = State.working, text = "", tool = "", question: CodeQuestion?, answers: [String: String] = [:], turn = 0, permits: Set<String> = [], ending = false, at = Date()
        init(_ s: CodeSession, name: String, folder: URL, language: Language) { session = s; self.name = name; self.folder = folder; self.language = language }
        /// How the user hears of it.
        var title: String { name.isEmpty ? folder.lastPathComponent : "\(folder.lastPathComponent), \(name)" }
    }
    private struct Waiting { let id = UUID().uuidString; var jobs: [CodeAsk.Job], at: Int, choices: [URL], request: Request }
    /// What a question on the screen belongs to.
    private enum Place { case run(Run, question: String, item: String), folder(String), stopping([Run]) }
    private struct Shown { let id: String, state: GlideState, place: Place }
    private let presenter: StatePresenter, asker: ApprovalPresenter, gate: SafetyGate?, access: ClaudeAccess, program: String?, trusted: @Sendable (String) -> Bool, folders: CodeFolders, secret: @Sendable (String) -> Bool
    private let lock = NSLock(); private var runs: [Run] = [], waiting: Waiting?, known: Set<String> = [], line: Task<Void, Never>?, era = 0, shown: [Shown] = [], front: String?
    /// True while something else has the user's attention. A question or a result then waits.
    public var busy: @Sendable () async -> Bool = { false }
    /// Says a result or a question when nobody asked at that moment. Without it, it is only shown.
    public var news: (@MainActor @Sendable (AgentOutcome, Language) -> Void)?
    /// In private mode nothing is started.
    public var isPrivate: @Sendable () -> Bool = { false }
    var idleLimit = 1800.0, pause = 0.4
    static let most = 4

    public convenience init(presenter: StatePresenter, asker: ApprovalPresenter, gate: SafetyGate, stop: StopSignal, secret: @escaping @Sendable (String) -> Bool) {
        self.init(presenter: presenter, asker: asker, gate: gate, stop: stop, access: .shared, program: nil, trusted: { ClaudeProgram.isAnthropics($0) }, folders: CodeFolders(), secret: secret)
    }
    init(presenter: StatePresenter, asker: ApprovalPresenter, gate: SafetyGate?, stop: StopSignal, access: ClaudeAccess, program: String?, trusted: @escaping @Sendable (String) -> Bool, folders: CodeFolders, secret: @escaping @Sendable (String) -> Bool) {
        self.presenter = presenter; self.asker = asker; self.gate = gate; self.access = access; self.program = program; self.trusted = trusted; self.folders = folders; self.secret = secret
        stop.onStop { [weak self] in self?.stopAll() }
    }
    /// How many are open, for the menu.
    public var count: Int { lock.withLock { runs.count } }
    /// Escape twice, the Stop button, quitting. Acts at once and asks nobody.
    public func stopAll() { let all = lock.withLock { () -> [Run] in era += 1; waiting = nil; defer { runs = [] }; runs.forEach { $0.ending = true }; return runs }; all.forEach { $0.session.stop() } }
    /// The last words of the session that finished last, for "do what Claude just said".
    public var latest: BackgroundClaude? {
        guard let r = lock.withLock({ runs.filter { $0.state == .idle && !$0.text.isEmpty && Date().timeIntervalSince($0.at) < 1800 }.max { $0.at < $1.at } }) else { return nil }
        return BackgroundClaude(name: r.title, text: r.text) { [weak self, weak r] t in guard let self, let r else { return false }; return self.send(t, to: r) }
    }

    // MARK: The question on the screen
    /// The id of the question of a session that stands in this state of the pill. Nil when it is anything else, such as a question of Skyglide itself.
    public func question(under s: GlideState?) -> String? { guard let s else { return nil }; return lock.withLock { shown.last { $0.state == s }?.id } }
    /// Something is shown on the pill. A state that looks the same as an old question is no longer that question, and a question that was covered comes back when there is room.
    public func covered(by s: GlideState) {
        let gone = lock.withLock { () -> Shown? in let f = shown.last { $0.id == front }; front = nil; shown.removeAll { $0.state == s }; return f }
        guard let gone, case .run(let r, _, _) = gone.place else { return }
        Task { [weak self, busy, pause] in
            repeat { while await busy() { try? await Task.sleep(for: .seconds(pause)) }; try? await Task.sleep(for: .seconds(pause * 8)) } while await busy()      // what was shown in between can be read
            self?.inLine { [weak self] in
                guard let self, self.open(gone.id, gone.place) != nil, self.lock.withLock({ self.front != gone.id }) else { return }
                await self.tell(self.asks(r, r.language), r.language, self.place(r))
            }
        }
    }
    /// Only while the question still waits for its answer.
    private func open(_ id: String, _ p: Place? = nil) -> Place? {
        guard let p = p ?? lock.withLock({ shown.last { $0.id == id }?.place }) else { return nil }
        switch p {
        case .run(let r, let q, let i): return lock.withLock({ !r.ending && r.question?.id == q && runs.contains { $0 === r } }) && item(r)?.question == i ? p : nil
        case .folder(let w): return lock.withLock { waiting?.id == w } ? p : nil
        case .stopping(let list): let left = lock.withLock { runs.filter { x in list.contains { $0 === x } } }; return left.count == list.count ? p : nil
        }
    }
    private func place(_ r: Run) -> (String, Place)? {
        guard let q = lock.withLock({ r.question }), let i = item(r) else { return nil }
        return ("\(r.session.id)/\(q.id)/\(q.items.firstIndex(of: i) ?? 0)", .run(r, question: q.id, item: i.question))
    }
    /// These words can only be an answer to that question, so nothing else on this Mac should take them.
    public func isAnswer(_ t: String, on id: String?) -> Bool {
        guard let id, let s = lock.withLock({ shown.last { $0.id == id } }), case .needsHelp(_, _, let options) = s.state else { return false }
        if CodeWords.choice(t, options) != nil { return true }
        if case .run = s.place { return CodeWords.isYesOrNo(t) }
        if case .folder = s.place { return folder(t) != nil }
        return false
    }
    private func folder(_ t: String) -> String? {
        guard let b = CodeWords.bareFolder(t) else { return nil }
        if case .one(let u) = folders.find(b.name, said: "") { return u.path }
        return b.sure ? b.name : nil
    }
    private func over(_ l: Language) async -> AgentOutcome { await end(.needsHelp, l == .fr ? "Cette question n’est plus ouverte" : "That question is over", l == .fr ? "Rien n’a été transmis." : "Nothing was passed on.") }
    /// The same question once more, with what is missing.
    private func again(_ id: String, _ l: Language, _ hint: String) async -> AgentOutcome {
        guard let s = lock.withLock({ shown.last { $0.id == id } }), case .needsHelp(let t, let d, let o) = s.state else { return await over(l) }
        return await end(.needsHelp, t, d.contains(hint) ? d : d.isEmpty ? hint : hint + "\n" + d, options: o, at: (id, s.place))
    }
    private static func nameFirst(_ l: Language) -> String { l == .fr ? "Dites d’abord mon nom, appuyez sur un bouton ou tapez la réponse." : "Say my name first, press a button or type it." }

    // MARK: Words
    /// Nil when this is not about Claude Code at work. `on`: the question of a session that was on the screen when the user began to speak or type. `named`: said with Skyglide's name, which matters only without the talk key.
    public func answer(_ r: Request, on id: String?, named: Bool) async -> AgentOutcome? {
        switch r.origin { case .voice, .typed: break; default: return nil }
        guard Handed.now == nil else { return nil }
        // With the open microphone anybody in the room can say "yes".
        let l = r.language, list = lock.withLock { runs }, anybody = r.handsFree && !named
        func say(_ en: String, _ fr: String) -> String { l == .fr ? fr : en }
        var here: Run?
        if let id, isAnswer(r.text, on: id), open(id) == nil { return await over(l) }
        if let id, let p = open(id) {
            switch p {
            case .folder:
                guard let w = lock.withLock({ waiting }) else { break }
                if let f = CodeWords.choice(r.text, w.choices.map(\.lastPathComponent)).map({ w.choices[$0].path }) ?? folder(r.text) { return anybody ? await again(id, l, Self.nameFirst(l)) : await go(w, f, r.handsFree) }
            case .stopping(let some):
                if let i = CodeWords.choice(r.text, some.map(\.title)) { return await halt([some[i]], l) }
            case .run(let x, let q, let i):
                here = x
                guard let item = item(x) else { break }
                if let c = CodeWords.choice(r.text, item.options) { return await decide(x, q, i, item.options[c], r, anybody, id) }
                if CodeWords.isYesOrNo(r.text) { return await again(id, l, say("Say one of the answers.", "Dites l’une des réponses.")) }
            }
        }
        guard let ask = CodeWords.parse(r.text, running: !list.isEmpty, asking: here != nil, names: list.map(\.title)) else { return nil }
        switch ask {
        case .start(let jobs): lock.withLock { waiting = nil }; return await start(jobs, r)
        case .status:
            let lines = list.map { x in let s = lock.withLock { (x.state, x.tool) }; return "\(x.title): " + (s.0 == .working ? say("working", "au travail") + (s.1.isEmpty ? "" : " (\(s.1))") : s.0 == .asking ? say("waiting for your answer", "attend votre réponse") : say("finished", "fini")) }.joined(separator: "\n")
            // The question that waits is shown again, so that it can be answered.
            if let x = list.first(where: { $0 === here }) ?? list.first(where: { place($0) != nil }), let p = place(x) { let o = asks(x, l); return await end(.needsHelp, o.text, lines + "\n" + o.detail, options: o.options, at: p) }
            return await end(.done, lines, "")
        case .stop(let all):
            let some = all ? list : pick(r.text, list)
            guard !some.isEmpty else { return await end(.needsHelp, say("Which session should I stop?", "Quelle session dois-je arrêter\u{202F}?"), "", options: list.map(\.title), at: (UUID().uuidString, .stopping(list))) }
            return await halt(some, l)
        case .say(let t):
            guard !secret(t), !secret(r.text) else { return await end(.needsHelp, say("I don’t pass that on", "Je ne transmets pas cela"), say("It looks like a password or a key.", "Cela ressemble à un mot de passe ou à une clé.")) }
            let meant = pick(r.text, list), some = here.map { h in meant.isEmpty || meant.contains { $0 === h } ? [h] : meant } ?? meant
            guard some.count == 1, let x = some.first else { return await end(.needsHelp, say("Which session do you mean?", "De quelle session parlez-vous\u{202F}?"), list.map(\.title).joined(separator: "\n")) }
            if let p = place(x) {
                // An answer counts only for the question the user has in front of them.
                guard x === here, let id, p.0 == id, case .run(_, let q, let i) = p.1 else { let o = asks(x, l); return await end(o.kind, o.text, o.detail, options: o.options, at: p) }
                return await decide(x, q, i, CodeWords.choice(t, item(x)?.options ?? []).flatMap { item(x)?.options[$0] } ?? t, r, anybody, id)
            }
            guard !anybody else { return await end(.needsHelp, say("Say my name first", "Dites d’abord mon nom"), say("Then I tell Claude Code. Or hold the talk key.", "Ensuite je le dis à Claude Code. Ou maintenez la touche pour parler.")) }
            return send(t, to: x) ? await end(.done, say("Told Claude Code (\(x.title)).", "Transmis à Claude Code (\(x.title))."), "") : await end(.needsHelp, say("That session has ended", "Cette session est terminée"), "")
        }
    }
    /// A pressed button under that question. It answers this one question or nothing, and is never a request.
    public func pressed(_ r: Request, on id: String) async -> AgentOutcome {
        let l = r.language
        switch open(id) {
        case .folder: if let w = lock.withLock({ waiting }), let u = w.choices.first(where: { $0.lastPathComponent == r.text }) { return await go(w, u.path, false) }
        case .stopping(let some): if let x = some.first(where: { $0.title == r.text }) { return await halt([x], l) }
        case .run(let x, let q, let i): if item(x)?.options.contains(r.text) == true { return await settle(x, q, i, r.text, l) }
        case nil: break
        }
        return await over(l)
    }
    /// What was said without a key can be from anybody, and what deletes, publishes, pays or sends takes the key, a click or typing.
    private func decide(_ x: Run, _ q: String, _ i: String, _ a: String, _ r: Request, _ anybody: Bool, _ id: String) async -> AgentOutcome {
        let l = r.language
        if anybody { return await again(id, l, Self.nameFirst(l)) }
        if r.handsFree, let item = item(x), CodeWords.isGrave(item) { return await again(id, l, l == .fr ? "Pour celle-ci, maintenez la touche, cliquez ou tapez." : "For this one, hold the talk key, click or type.") }
        return await settle(x, q, i, a, l)
    }
    private func go(_ w: Waiting, _ folder: String, _ handsFree: Bool) async -> AgentOutcome {
        guard lock.withLock({ () -> Bool in guard waiting?.id == w.id else { return false }; waiting = nil; return true }) else { return await over(w.request.language) }
        var jobs = w.jobs, r = w.request; jobs[w.at].folder = folder; r.handsFree = r.handsFree || handsFree
        return await start(jobs, r)
    }
    private func halt(_ some: [Run], _ l: Language) async -> AgentOutcome {
        lock.withLock { some.forEach { $0.ending = true }; runs.removeAll { x in some.contains { $0 === x } } }; some.forEach { $0.session.stop() }
        return await end(.done, (l == .fr ? "Arrêté\u{202F}: " : "Stopped: ") + some.map(\.title).joined(separator: "; "), "")
    }
    /// The one the words name, or the only one.
    private func pick(_ said: String, _ list: [Run]) -> [Run] {
        if list.count < 2 { return list }
        let t = Set(HandWords.fold(said).split(separator: " ").map(String.init)), hits = list.map { x in Set(HandWords.fold(x.title).split(separator: " ").map(String.init)).intersection(t).count }, best = hits.max() ?? 0
        return best == 0 ? [] : zip(list, hits).filter { $0.1 == best }.map(\.0)
    }
    private func send(_ t: String, to r: Run) -> Bool {
        guard lock.withLock({ () -> Bool in guard r.question == nil, runs.contains(where: { $0 === r }), r.session.isRunning else { return false }; r.state = .working; r.text = ""; r.turn += 1; return true }) else { return false }
        r.session.say(t); return true
    }

    // MARK: Starting
    private func start(_ asked: [CodeAsk.Job], _ r: Request) async -> AgentOutcome {
        let l = r.language, began = lock.withLock { era }; var jobs = asked, places: [URL] = []
        func say(_ en: String, _ fr: String) -> String { l == .fr ? fr : en }
        guard !isPrivate() else { return await end(.needsHelp, say("I don’t start Claude Code in private mode", "Je ne lance pas Claude Code en mode privé"), say("Switch private mode off in the menu, then ask again.", "Désactivez le mode privé dans le menu, puis redemandez.")) }
        // All the words, not only the task: nothing of them is kept past this line.
        guard !secret(r.text), !jobs.contains(where: { secret($0.task) || secret($0.folder ?? "") }) else { return await end(.needsHelp, say("I don’t give that to Claude Code", "Je ne donne pas cela à Claude Code"), say("Your words hold something that looks like a password or a key. Say it without that.", "Vos mots contiennent ce qui ressemble à un mot de passe ou à une clé. Redites-le sans cela.")) }
        guard count + jobs.count <= Self.most else { return await end(.needsHelp, say("\(Self.most) sessions at once is the most", "\(Self.most) sessions à la fois au maximum"), say("Stop one first.", "Arrêtez-en une d’abord.")) }
        // Named once, meant for all of them.
        if let one = jobs.compactMap(\.folder).first(where: { !$0.isEmpty }) { for i in jobs.indices where (jobs[i].folder ?? "").isEmpty { if case .one = folders.find(jobs[i].folder, said: jobs[i].task) {} else { jobs[i].folder = one } } }
        for i in jobs.indices {
            func which(_ list: [URL], _ title: String) async -> AgentOutcome {
                let w = Waiting(jobs: jobs, at: i, choices: list, request: r); lock.withLock { waiting = w }
                return await end(.needsHelp, title, list.isEmpty ? say("Say it with the name of the folder.", "Redites-le avec le nom du dossier.") : "", options: list.map(\.lastPathComponent), at: (w.id, .folder(w.id)))
            }
            switch folders.find(jobs[i].folder, said: jobs[i].task) {
            case .one(let u): places.append(u)
            case .several(let a): return await which(a, say("Which folder do you mean?", "Quel dossier voulez-vous dire\u{202F}?"))
            case .none(let a): return await which(a, (jobs[i].folder ?? "").isEmpty ? say("In which folder should Claude Code work?", "Dans quel dossier Claude Code doit-il travailler\u{202F}?") : say("I don’t find a folder “\(jobs[i].folder!)”. Which one?", "Je ne trouve pas de dossier « \(jobs[i].folder!) ». Lequel\u{202F}?"))
            case .never: return await end(.needsHelp, say("I don’t start Claude Code there", "Je ne lance pas Claude Code à cet endroit"), say("Name the folder of one project.", "Nommez le dossier d’un projet."))
            }
        }
        let launch: (bin: String, environment: [String: String])
        switch access.launch(program) { case .success(let x): launch = x; case .failure(let b): return await end(.needsHelp, b.why.title(l), b.why.next(l)) }
        guard trusted(launch.bin) else { return await end(.needsHelp, ClaudeTrouble.strangeProgram.title(l), "") }
        // The open microphone may have heard somebody else, and some folders start programs of their own.
        let own = places.filter { u in !lock.withLock { known.contains(u.path) } && !folders.startsThings(u).isEmpty }
        if r.handsFree || !own.isEmpty {
            let rows = zip(jobs, places).flatMap { [ApprovalCard.Row(say("Folder", "Dossier"), $1.path), .init(say("Task", "Tâche"), $0.task)] } + own.map { .init(say("Set up there", "Déjà réglé là"), folders.startsThings($0).joined(separator: ", ")) }
            let yes = await asker.ask(ApprovalCard(title: say("Start Claude Code here?", "Lancer Claude Code ici\u{202F}?"), rows: rows, warning: own.isEmpty ? nil : say("This folder has its own settings for Claude Code. They can start programs without asking. Go on only when you trust this folder.", "Ce dossier a ses propres réglages pour Claude Code. Ils peuvent lancer des programmes sans demander. Continuez seulement si vous faites confiance à ce dossier."), confirm: say("Start", "Lancer"), refuse: say("Don’t", "Non")))
            guard yes, !isPrivate(), lock.withLock({ era == began }) else { return await end(.needsHelp, say("Claude Code was not started.", "Claude Code n’a pas été lancé."), "") }
            lock.withLock { known.formUnion(own.map(\.path)) }
        }
        var shared = "", began_: [Run] = []
        for (j, u) in zip(jobs, places) {
            if lock.withLock({ runs.contains { $0.folder == u && $0.state != .idle } }) || began_.contains(where: { $0.folder == u }) { shared = say("Two sessions work in \(u.lastPathComponent) and may change the same files.", "Deux sessions travaillent dans \(u.lastPathComponent) et peuvent changer les mêmes fichiers.") }
            final class Box: @unchecked Sendable { weak var run: Run? }
            let box = Box(), s = CodeSession(folder: u) { [weak self] e in if let r = box.run { self?.heard(e, r) } }
            let run = Run(s, name: CodeWords.name(j.task), folder: u, language: l); box.run = run
            guard lock.withLock({ () -> Bool in guard era == began else { return false }; runs.append(run); return true }) else { break }
            guard s.start(launch, name: "Skyglide: " + run.title, task: j.task) else { lock.withLock { runs.removeAll { $0 === run } }; return await end(.needsHelp, ClaudeTrouble.brokenProgram.title(l), ClaudeTrouble.brokenProgram.next(l)) }
            if lock.withLock({ era != began }) { s.stop() }      // a stop came in between
            began_.append(run)
        }
        guard !began_.isEmpty, lock.withLock({ era == began }) else { return AgentOutcome(.stopped, say("Stopped.", "Arrêté.")) }
        return await end(.done, began_.count == 1 ? say("Claude Code is working in \(places[0].lastPathComponent). I’ll tell you when it is done.", "Claude Code travaille dans \(places[0].lastPathComponent). Je vous dis quand c’est fini.")
            : say("\(began_.count) Claude Code sessions are working: ", "\(began_.count) sessions Claude Code travaillent\u{202F}: ") + began_.map(\.title).joined(separator: "; ") + ".", shared)
    }

    // MARK: What the sessions say
    private func heard(_ e: CodeSession.Event, _ r: Run) {
        let l = r.language; func say(_ en: String, _ fr: String) -> String { l == .fr ? fr : en }
        guard lock.withLock({ !r.ending }) else { return }
        switch e {
        case .said(let t): lock.withLock { r.text = String((r.text.isEmpty ? t : r.text + "\n" + t).suffix(30_000)) }
        case .using(let t): lock.withLock { r.tool = t }
        case .withdrawn(let id): lock.withLock { _ = r.permits.remove(id); if r.question?.id == id { r.question = nil; r.state = .working } }
        case .asks(let q):
            lock.withLock { r.question = q; r.answers = [:]; r.state = .asking }
            inLine { [weak self] in guard let self, self.lock.withLock({ r.question?.id == q.id && !r.ending }) else { return }; await self.tell(self.asks(r, l), l, self.place(r)) }
        case .permit(let p):
            lock.withLock { _ = r.permits.insert(p.id) }
            inLine { [weak self] in
                guard let self, self.lock.withLock({ r.permits.contains(p.id) && !r.ending }) else { return }
                let yes = await self.asker.ask(Self.card(p, r.title, l))
                guard self.lock.withLock({ r.permits.remove(p.id) != nil && !r.ending }) else { return }
                if yes { r.session.allow(p.id) } else { r.session.deny(p.id, "The user said no to this step.") }
            }
        case .finished(let t, let ok, let cost):
            // With an own key it is the user's money, and the daily limit counts.
            let over = access.ownKey && gate.map { g in do { try g.record(costUSD: cost, for: r.session.id); return false } catch { return true } } ?? false
            let turn = lock.withLock { () -> Int in if !t.isEmpty { r.text = t }; r.state = .idle; r.question = nil; r.at = Date(); r.turn += 1; return r.turn }
            let text = Self.clean(t), hands = ok && ClaudeWords.wantsToHear(text)
            let o = ok ? AgentOutcome(.done, say("Claude Code is finished: \(r.title)", "Claude Code a fini\u{202F}: \(r.title)"), detail: Self.short(text) + (hands ? say("\nIt asks you for something. Say “do what Claude just said” and I do it.", "\nIl vous demande quelque chose. Dites « fais ce que Claude vient de dire » et je m’en occupe.") : ""))
                : AgentOutcome(.needsHelp, say("Claude Code could not finish: \(r.title)", "Claude Code n’a pas pu finir\u{202F}: \(r.title)"), detail: Self.short(text))
            inLine { [weak self] in if self?.lock.withLock({ r.turn == turn && !r.ending }) == true { await self?.tell(o, l) } }
            if over { lock.withLock { r.ending = true; runs.removeAll { $0 === r } }; r.session.stop(); return }
            Task { [weak self, idleLimit] in
                try? await Task.sleep(for: .seconds(idleLimit)); guard let self else { return }
                if self.lock.withLock({ () -> Bool in guard r.turn == turn, r.state == .idle else { return false }; r.ending = true; self.runs.removeAll { $0 === r }; return true }) { r.session.close() }
            }
        case .ended(let why):
            let idle = lock.withLock { () -> Bool in r.ending = true; runs.removeAll { $0 === r }; return r.state == .idle }
            guard !idle else { return }
            let o = AgentOutcome(.needsHelp, say("Claude Code stopped before it was done: \(r.title)", "Claude Code s’est arrêté avant la fin\u{202F}: \(r.title)"), detail: why == "mode" ? say("It would have worked without asking for permission, so I ended it.", "Il aurait travaillé sans demander de permission, je l’ai donc arrêté.") : say("Open it in a terminal to see why.", "Ouvrez-le dans un terminal pour voir pourquoi."))
            inLine { [weak self] in await self?.tell(o, l) }
        }
    }
    private func item(_ r: Run) -> CodeQuestion.Item? { lock.withLock { r.question?.items.first { r.answers[$0.question] == nil } } }
    private func asks(_ r: Run, _ l: Language) -> AgentOutcome {
        let i = item(r); let more = i.map { x in zip(x.options, x.details).filter { !$0.1.isEmpty }.map { "\($0): \($1)" }.joined(separator: "\n") } ?? ""
        return AgentOutcome(.needsHelp, Self.short(Self.clean(i?.question ?? ""), 300), detail: "Claude Code, \(r.title)" + (more.isEmpty ? "" : "\n" + Self.short(Self.clean(more))), options: i?.options ?? [])
    }
    /// The user's answer to that very question, and the next one if there are several.
    private func settle(_ r: Run, _ id: String, _ asked: String, _ a: String, _ l: Language) async -> AgentOutcome {
        enum End { case none, more, all([String: String]) }
        let done = lock.withLock { () -> End in
            guard !r.ending, let q = r.question, q.id == id, let i = q.items.first(where: { r.answers[$0.question] == nil }), i.question == asked else { return .none }
            r.answers[i.question] = a
            guard q.items.allSatisfy({ r.answers[$0.question] != nil }) else { return .more }
            r.question = nil; r.state = .working; return .all(r.answers)
        }
        switch done {
        case .none: return await over(l)
        case .more: let o = asks(r, l); return await end(o.kind, o.text, o.detail, options: o.options, at: place(r))
        case .all(let answers): r.session.answer(id, answers); return await end(.done, l == .fr ? "Transmis à Claude Code." : "Told Claude Code.", "")
        }
    }

    /// One at a time, and never over something the user is busy with.
    private func inLine(_ f: @escaping @Sendable () async -> Void) {
        lock.withLock { let before = line, busy = self.busy, pause = self.pause; line = Task { await before?.value; while await busy() { try? await Task.sleep(for: .seconds(pause)) }; await f() } }
    }
    private func tell(_ o: AgentOutcome, _ l: Language, _ at: (String, Place)? = nil) async { await show(o, l, at, news) }
    private func end(_ k: AgentOutcome.Kind, _ title: String, _ detail: String, options: [String] = [], at: (String, Place)? = nil) async -> AgentOutcome {
        let o = AgentOutcome(k, title, detail: detail, options: options); await show(o, .en, at, nil); return o
    }
    /// How an outcome looks on the pill.
    public static func state(_ o: AgentOutcome) -> GlideState { o.kind == .done && o.options.isEmpty ? .done(o.text + (o.detail.isEmpty ? "" : "\n" + o.detail), canUndo: false, costUSD: 0) : .needsHelp(title: o.text, detail: o.detail, options: o.options) }
    /// Shown and written down in one go, so that no press can come in between.
    @MainActor private func show(_ o: AgentOutcome, _ l: Language, _ at: (String, Place)?, _ news: (@MainActor @Sendable (AgentOutcome, Language) -> Void)?) {
        let s = Self.state(o); if let news { news(o, l) } else { presenter.show(s) }
        lock.withLock { shown.removeAll { $0.state == s }; front = at?.0; if let at { shown.append(Shown(id: at.0, state: s, place: at.1)); if shown.count > 16 { shown.removeFirst() } } }
    }

    // MARK: Text
    static func clean(_ s: String) -> String { Shield.shared.clean(HandWords.hidden(s)) }
    static func short(_ s: String, _ n: Int = 600) -> String { let t = s.trimmingCharacters(in: .whitespacesAndNewlines); return t.count <= n ? t : String(t.prefix(n)) + " …" }
    /// The whole call. What does not fit is said to be missing, so nothing is allowed unseen.
    static func card(_ p: CodePermit, _ title: String, _ l: Language) -> ApprovalCard {
        let fr = l == .fr, limit = 700, names = ["command": fr ? "Commande" : "Command", "file_path": fr ? "Fichier" : "File", "url": "URL", "content": fr ? "Contenu" : "Content", "description": fr ? "Sa description" : "Its description", "old_string": fr ? "Avant" : "Before", "new_string": fr ? "Après" : "After"]
        func visible(_ s: String) -> String { String(String.UnicodeScalarView(s.unicodeScalars.map { $0.properties.generalCategory == .format || $0.properties.generalCategory == .control && $0 != "\n" && $0 != "\t" ? "\u{FFFD}" : $0 })) }
        let rows = [ApprovalCard.Row("Claude Code", title)] + p.rows.map { .init(names[$0.name] ?? $0.name, visible($0.value.count <= limit ? $0.value : String($0.value.prefix(limit)) + " …")) }
        let cut = p.rows.filter { $0.value.count > limit }.map { names[$0.name] ?? $0.name }, risky = p.rows.contains { $0.name == "command" && (HandWords.has($0.value, HandWords.deletes + ["rm", "sudo", "force", "reset hard", "push"]) != nil || $0.value.contains("| sh") || $0.value.contains("| bash")) }
        let warning = [cut.isEmpty ? nil : fr ? "Trop long pour être montré en entier : \(cut.joined(separator: ", "))." : "Too long to show in full: \(cut.joined(separator: ", ")).", risky ? (fr ? "Cela peut supprimer, publier ou changer des choses pour de bon." : "This can delete, publish or change things for good.") : nil].compactMap { $0 }.joined(separator: " ")
        let what = p.tool == "Bash" ? (fr ? "Laisser Claude Code lancer cette commande ?" : "Let Claude Code run this command?") : ["Write", "Edit", "MultiEdit", "NotebookEdit"].contains(p.tool) ? (fr ? "Laisser Claude Code changer ce fichier ?" : "Let Claude Code change this file?") : fr ? "Laisser Claude Code utiliser \(visible(p.tool)) ?" : "Let Claude Code use \(visible(p.tool))?"
        return ApprovalCard(title: what, rows: rows, warning: warning.isEmpty ? nil : warning, confirm: fr ? "Autoriser une fois" : "Allow once", refuse: fr ? "Non" : "Don’t")
    }
}
