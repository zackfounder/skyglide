import Foundation
import GlideKit

/// "Do what Claude asks": reads the Claude session in front, does the steps it asks its user to do, and tells it what was done.
/// The session is data. The user's sentence allows its steps, each one goes through the gate, and only the user's own words start any of this.
public final class Handoff: @unchecked Sendable {
    private let agent: GlideAgent, eyes: Eyes, hands: Hands, gate: SafetyGate, asker: ApprovalPresenter, presenter: StatePresenter, makeModel: @Sendable () -> ModelProvider, secret: @Sendable (String) -> Bool
    /// Shows the checklist. Without it the steps run all the same.
    public var pages: PageShowing?
    /// The windows that may hold a session, the one used last first: `WindowOrder.now` in the app.
    public var windows: @Sendable () -> [AppRef] = { [] }
    /// The newest Claude Code session Skyglide started itself, when it has said its last word.
    public var background: (@Sendable () -> BackgroundClaude?)?
    /// Opens Skyglide's own window to save a key, with a name to start from.
    public var onSaveKey: (@Sendable (String) -> Void)?
    private struct Told_ { let session: ClaudeWindow, report: String, quotes: [String], since: Date }
    private var last: Told_?
    private struct Open { let work: HandWork, session: ClaudeWindow, tell: Bool, at: Int, since: Date }
    private let lock = NSLock(); private var turn = 0, open: Open?, reading: ModelProvider?

    /// `secret` says whether a text looks like a password, a card or a key: `{ Secrets.find(in: $0) != nil }` in the app.
    public init(agent: GlideAgent, eyes: Eyes, hands: Hands, gate: SafetyGate, asker: ApprovalPresenter, presenter: StatePresenter, stop: StopSignal, secret: @escaping @Sendable (String) -> Bool,
                model: @escaping @Sendable () -> ModelProvider = { Handoff.reader() }) {
        self.agent = agent; self.eyes = eyes; self.hands = hands; self.gate = gate; self.asker = asker; self.presenter = presenter; self.secret = secret; makeModel = model
        stop.onStop { [weak self] in self?.interrupt() }
    }
    public static func reader() -> ModelProvider { ClaudeProvider(.init(model: "claude-sonnet-5-6", effort: "low", keepSpare: false)) }

    /// Ends a running handoff after the step it is in. Called for every new request of the user and on every Stop.
    public func interrupt() { if let m = lock.withLock({ () -> ModelProvider? in turn += 1; return reading }) { Task { await m.interrupt() } } }

    // MARK: Words
    enum Ask: Equatable { case whole(tell: Bool), after(tell: Bool), goOn }
    /// Well under a millisecond, and nil for every sentence that is not clearly about what Claude asks for.
    static func parse(_ said: String) -> Ask? {
        guard said.count < 400 else { return nil }
        let t = HandWords.fold(said)
        if ["go on", "continue", "carry on", "keep going", "it is done", "it s done", "i did it", "done", "that s done", "i typed it", "i put it in", "i pasted it", "c est fait", "continue la suite", "je l ai fait", "c est bon", "vas y continue", "on continue", "je l ai mis", "je l ai mise", "je l ai collee"].contains(t) { return .goOn }
        guard t.contains("claude") else { return nil }
        let tell = ClaudeWords.reports(said)
        if ClaudeWords.asksForWork(said) { return .whole(tell: tell != false) }
        return tell == true && (" " + t + " ").contains(" claude ") && !ClaudeWords.onlyReports(said) ? .after(tell: true) : nil
    }

    // MARK: Doing it
    /// Nil when this is not for the handoff: the agent then has the request, as always.
    public func answer(_ r: Request) async -> AgentOutcome? {
        interrupt()
        guard !r.origin.isChat, case .none = Self.routine(r.origin) else { return nil }
        let waits = lock.withLock { open }.map { Date().timeIntervalSince($0.since) < 1800 && $0.work.steps[$0.at].formReady } ?? false, gives = waits && ClaudeWords.givesKey(r.text)
        let late = ClaudeWords.onlyReports(r.text) ? lock.withLock { last }.flatMap { Date().timeIntervalSince($0.since) < 1800 ? $0 : nil } : nil
        guard let ask = gives ? .goOn : late != nil ? .after(tell: true) : Self.parse(r.text) else { return nil }
        let me = lock.withLock { turn }, alive: @Sendable () -> Bool = { [weak self] in self.map { s in s.lock.withLock { s.turn == me } } ?? false }
        if let t = late {
            lock.withLock { last = nil }; let l = r.language, ok = await report(t.report, t.session, quotes: t.quotes, r, alive)
            return ok == .sent ? await end(.done, l == .fr ? "J’ai prévenu Claude." : "I told Claude.", "") : await end(.needsHelp, l == .fr ? "Je n’ai pas pu écrire à Claude" : "I could not write to Claude", l == .fr ? "Ouvrez la conversation, puis redites-le." : "Open the conversation, then say it again.")
        }
        if ask == .goOn {
            guard let o = lock.withLock({ open }), Date().timeIntervalSince(o.since) < 1800 else { return nil }
            lock.withLock { open = nil }
            if r.handsFree { o.work.handsFree = true }
            if o.work.steps[o.at].formReady {
                if let why = await finishKey(o.work, o.at, r, alive) {
                    guard alive() else { return AgentOutcome(.stopped, r.language == .fr ? "Arrêté." : "Stopped.") }
                    return await waitForKey(o.work, o.at, o.session, tell: o.tell, why, r)
                }
            } else { await o.work.resume(step: o.at) }
            return await run(o.work, o.session, tell: o.tell, r, alive)
        }
        lock.withLock { open = nil }
        let l = r.language
        func say(_ en: String, _ fr: String) -> String { l == .fr ? fr : en }
        let whole: Bool, tell: Bool; switch ask { case .whole(let t): whole = true; tell = t; case .after(let t): whole = false; tell = t; case .goOn: return nil }
        let found = await WorkingFor.$origin.withValue(r.origin) { await session(ClaudeWords.place(r.text), r) }
        guard let session = found else { return whole ? await end(.needsHelp, say("I don’t see a Claude session", "Je ne vois pas de session Claude"), say("Open the chat or the Claude Code window that asks, then say it again.", "Ouvrez la conversation ou la fenêtre Claude Code qui demande, puis redites-le.")) : nil }
        await show(.thinking(say("Reading what Claude asks", "Je lis ce que Claude demande")))
        let model = makeModel()
        guard (try? await model.start(instructions: HandoffReader.instructions)) != nil else { await model.stop(); return await end(.needsHelp, say("I can’t reach Claude", "Je n’arrive pas à joindre Claude"), "") }
        lock.withLock { reading = model }
        guard alive() else { lock.withLock { if reading === model { reading = nil } }; await model.stop(); return AgentOutcome(.stopped, say("Stopped.", "Arrêté.")) }
        let read = await HandoffReader.read(session, said: r.text, model: model, language: l); lock.withLock { if reading === model { reading = nil } }; await model.stop()
        try? gate.record(costUSD: read.cost, for: r.id)
        guard alive() else { return AgentOutcome(.stopped, say("Stopped.", "Arrêté."), cost: read.cost) }
        guard read.failed.isEmpty, read.complete || !read.steps.isEmpty else { return await end(.needsHelp, say("I could not read the steps", "Je n’ai pas pu lire les étapes"), say("Try again.", "Réessayez."), cost: read.cost) }
        // Words about something else, with a session in front that asks for nothing they cover, are for the agent.
        guard whole ? !read.steps.isEmpty : read.steps.contains(where: { $0.state == .waiting }) else { return whole ? await end(.needsHelp, say("Claude asks for nothing to do by hand here", "Claude ne demande rien à faire à la main ici"), "", cost: read.cost) : nil }
        let work = HandWork(read.steps, agent: agent, eyes: eyes, origin: r.origin, language: l, handsFree: r.handsFree, secret: secret)
        if let p = pages {
            await p.begin(title: say("What Claude asks", "Ce que Claude demande"), language: l)
            let missed = HandoffReader.missed(session, read.steps)
            if !missed.isEmpty { _ = await p.add(Self.json(["t": "text", "text": say("Also in the session, in none of the steps: ", "Aussi dans la session, dans aucune étape\u{202F}: ") + missed.joined(separator: ", ")])) }
        }
        // Claude hears about it when the user says so, or when Claude itself asked to be told and the user did not say no.
        return await run(work, session, tell: tell && (ClaudeWords.reports(r.text) == true || ClaudeWords.wantsToHear(session.latest)), r, alive, spent: read.cost)
    }
    private static func routine(_ o: Origin) -> String? { if case .routine(let n) = o { return n }; return nil }

    private func run(_ work: HandWork, _ session: ClaudeWindow, tell: Bool, _ r: Request, _ alive: @escaping @Sendable () -> Bool, spent: Double = 0) async -> AgentOutcome {
        let l = r.language, pages = self.pages, asker = self.asker
        func say(_ en: String, _ fr: String) -> String { l == .fr ? fr : en }
        let draw: @Sendable () async -> Void = { if let p = pages { _ = await p.add(Self.checklist(work.steps, l)); if let i = work.steps.firstIndex(where: { $0.state == .working }) { await p.step(Self.json(["id": "todo", "kind": "todo", "label": work.steps[i].title])) } } }
        await draw()
        var stop = await work.go(alive: alive, keys: true, confirm: { s in await asker.ask(Self.card(s, l)) }, changed: draw)
        // The user named the key in the same sentence, so it goes in at once.
        while case .needs(let i, _, _) = stop, work.steps[i].formReady, !r.handsFree, ClaudeWords.keyClause(r.text) != nil, work.steps[i...].filter({ !$0.state.isOver && HandWords.keyName($0) != nil }).count == 1 {
            if let why = await finishKey(work, i, r, alive) { stop = alive() ? .needs(i, why, []) : .halted; break }
            await draw(); stop = await work.go(alive: alive, keys: true, confirm: { s in await asker.ask(Self.card(s, l)) }, changed: draw)
        }
        let cost = spent + work.cost, s = work.steps, did = s.filter { [.done, .unsure].contains($0.state) }.count, report = HandWork.report(s, l)
        func close(_ note: String?) async { await pages?.finish(note: note) }
        switch stop {
        case .halted:
            await close(say("Stopped.", "Arrêté."))
            return AgentOutcome(.stopped, say("Stopped. ", "Arrêté. ") + say("\(did) of \(s.count) steps done.", "\(did) \(did < 2 ? "étape" : "étapes") sur \(s.count) \(did < 2 ? "faite" : "faites")."), steps: s.map(\.title), cost: cost)
        case .needs(let i, let why, _) where s[i].formReady:
            await close(say("Waiting for the value at step \(i + 1).", "J’attends la valeur à l’étape \(i + 1)."))
            return await waitForKey(work, i, session, tell: tell, why, r, cost: cost)
        case .needs(let i, let why, let options):
            lock.withLock { open = Open(work: work, session: session, tell: tell, at: i, since: Date()) }
            await close(say("Waiting for you at step \(i + 1). Say \"go on\" when you are ready.", "Je vous attends à l’étape \(i + 1). Dites «\u{202F}continue\u{202F}» quand vous êtes prêt."))
            return await end(.needsHelp, say("Step \(i + 1): ", "Étape \(i + 1)\u{202F}: ") + s[i].title, why + " " + say("Say \"go on\" to continue.", "Dites «\u{202F}continue\u{202F}» pour la suite."), options: options, steps: s, cost: cost)
        case .finished: break
        }
        var told = say("I did not write to Claude.", "Je n’ai pas écrit à Claude.")
        if did > 0 { lock.withLock { last = Told_(session: session, report: report, quotes: s.map(\.quote), since: Date()) } }
        if tell, did > 0 {
            let ok = secret(report) && !s.contains { !$0.records.isEmpty } ? Told.no : await self.report(report, session, quotes: s.map(\.quote), r, alive)
            switch ok {
            case .sent: lock.withLock { last = nil }; told = say("I told Claude.", "J’ai prévenu Claude.")
            case .written: told = say("The report is in Claude’s box, not sent.", "Le rapport est dans la zone de texte de Claude, pas envoyé.")
            case .no: told = say("I could not write to Claude, the report is on the page.", "Je n’ai pas pu écrire à Claude, le rapport est sur la page.")
            }
        }
        if let pages { _ = await pages.add(Self.json(["t": "text", "text": report])) }
        await close(nil)
        let good = s.filter { $0.state != .skipped }, all = good.allSatisfy { $0.state == .done }
        let head = good.isEmpty ? say("None of these steps is part of what you asked", "Aucune de ces étapes ne fait partie de votre demande") : all && good.count == 1 ? say("The step is done", "L’étape est faite") : all ? say("All \(good.count) steps done", "Les \(good.count) étapes sont faites") : say("\(did) of \(good.count) steps done", "\(did) \(did < 2 ? "étape" : "étapes") sur \(good.count) \(did < 2 ? "faite" : "faites")")
        let odd = s.filter { $0.state == .refused }.map { "\($0.title): \($0.note)" } + s.filter { $0.state == .unsure }.map { "\($0.title): \($0.note)" }
        return await end(did > 0 ? .done : .needsHelp, head + ". " + told, odd.joined(separator: "\n"), steps: s, cost: cost)
    }

    // MARK: The session
    /// The window in front, then the others from front to back, then the Claude app. Words such as "in the terminal" leave the rest out.
    private func session(_ place: Where?, _ r: Request) async -> ClaudeWindow? {
        func fits(_ k: ClaudeWindow.Kind) -> Bool { switch place { case nil: true; case .app: k == .app; case .web: k == .web; case .terminal: k == .terminal || k == .background; case .code: k != .web } }
        func see(_ a: AppRef) async -> (ClaudeWindow?, Snapshot)? { guard !gate.isBlocked(a), let s = try? await eyes.look(at: a) else { return nil }; return (ClaudeWindow(s), s) }
        var seen = Set<Int32>(), tabs: [(Snapshot, ScreenElement)] = []
        if let a = await eyes.frontApp() { seen.insert(a.pid); if let (c, s) = await see(a) { if let c, fits(c.kind) { return c }; if c == nil, let t = Self.tab(s) { tabs.append((s, t)) } } }
        if fits(.background), let b = background?() { return ClaudeWindow(b) }
        for a in windows().filter({ WindowOrder.mayHold($0.bundleID) }).prefix(8) where seen.insert(a.pid).inserted {
            if let (c, s) = await see(a) { if let c, fits(c.kind) { return c }; if c == nil, let t = Self.tab(s) { tabs.append((s, t)) } }
        }
        if fits(.app), let a = await eyes.app(named: "Claude"), seen.insert(a.pid).inserted, let (c, _) = await see(a), let c, fits(c.kind) { return c }
        // One Claude tab behind another page is brought forward, as the user would. The address decides afterwards whether it really is Claude.
        guard fits(.web), tabs.count == 1, case .allowed(let ok) = await gate.review(.press(element: tabs[0].1.id), app: tabs[0].0.app, snapshot: tabs[0].0, request: r), (try? await hands.perform(ok))?.ok == true else { return nil }
        for _ in 0..<6 { try? await Task.sleep(nanoseconds: 250_000_000); if let (c, _) = await see(tabs[0].0.app), let c { return c } }
        return nil
    }
    /// The only tab of a browser window that names itself after Claude.
    static func tab(_ s: Snapshot) -> ScreenElement? {
        guard WindowOrder.browsers.contains(where: { s.app.bundleID.lowercased().hasPrefix($0) }) else { return nil }
        let all = s.elements.filter { !$0.isWeb && ($0.axRole.hasPrefix("AXTab") || $0.role == "radio" || $0.role == "tab") && ($0.label == "Claude" || $0.label.hasSuffix(" - Claude") || $0.label.hasSuffix(" | Claude") || $0.label.hasSuffix(" \\ Claude")) }
        return all.count == 1 ? all[0] : nil
    }
    private func report(_ text: String, _ to: ClaudeWindow, quotes: [String], _ r: Request, _ alive: @escaping @Sendable () -> Bool) async -> Told {
        if let send = to.send { return alive() ? (await send(text) ? .sent : .no) : .no }
        return await tellClaude(text, to, quotes: quotes, r, alive)
    }

    // MARK: Keys
    /// Puts the value in, or takes the one the user typed, saves the form and looks at the page again. No model is asked in here.
    /// Nil when it is done, else what is still missing.
    private func finishKey(_ work: HandWork, _ i: Int, _ r: Request, _ alive: @escaping @Sendable () -> Bool) async -> String? {
        let l = r.language, step = work.steps[i], name = HandKey.name(step)
        func say(_ en: String, _ fr: String) -> String { l == .fr ? fr : en }
        guard var page = await formPage(name) else { return say("I no longer see the page with \(name). Bring it to the front, then say \"go on\".", "Je ne vois plus la page avec \(name). Mettez-la devant, puis dites «\u{202F}continue\u{202F}».") }
        if let clause = ClaudeWords.keyClause(r.text) {
            guard let keeper = agent.secrets else { return HandKey.asks(step, l) }
            let names = keeper.names(in: clause, for: r)
            if names.count > 1 { return say("Several saved keys fit: ", "Plusieurs clés gardées correspondent\u{202F}: ") + names.joined(separator: ", ") + say(". Say the whole name.", ". Dites le nom entier.") }
            guard let f = HandKey.field(page, name: name) else { return say("I can’t tell which field takes the value. Please type it in yourself, then say \"go on\".", "Je ne sais pas quel champ attend la valeur. Tapez-la vous-même, puis dites «\u{202F}continue\u{202F}».") }
            guard alive() else { return "" }
            // Every check of the keeper stays as it is: the user's own words, the real address, the field and the user's presence.
            switch await keeper.fill(names.first ?? "", .element(f.id), app: page.app, request: r) {
            case .did: break
            case .refused(let why): return why
            case .again: return names.isEmpty ? say("I have no key saved under that name. Save it in Skyglide’s own window, or type it into the page yourself.", "Je n’ai pas de clé gardée sous ce nom. Gardez-la dans la fenêtre de Skyglide, ou tapez-la vous-même dans la page.") : say("The page changed, so nothing was filled in. Say it again.", "La page a changé, rien n’a été rempli. Redites-le.")
            }
            guard alive(), let n = await formPage(name) else { return "" }; page = n
        } else if let f = HandKey.field(page, name: name) {
            if (f.value ?? "").isEmpty { return HandKey.asks(step, l) }
        } else if page.elements.contains(where: { $0.value == name }) {
            return say("I can’t see the field for the value. If it is filled in, please press Save yourself, then say \"go on\".", "Je ne vois pas le champ de la valeur. S’il est rempli, appuyez vous-même sur Enregistrer, puis dites «\u{202F}continue\u{202F}».")
        } else { await work.readBack(i); work.set(i, .done, say("done by you", "fait par vous")); return nil }      // saved by the user already
        let press = say("The value is in. Please press Save yourself, then say \"go on\".", "La valeur est en place. Appuyez vous-même sur Enregistrer, puis dites «\u{202F}continue\u{202F}».")
        guard let b = HandKey.save(page) else { return press }
        let handed = Handed(values: Set(HandKey.open(step).map(\.value)), records: [], careful: true), shot = page
        let ok = await WorkingFor.$origin.withValue(r.origin) { await Handed.$now.withValue(handed) { () -> Bool in
            guard alive(), case .allowed(let a) = await gate.review(.press(element: b.id), app: shot.app, snapshot: shot, request: r), alive() else { return false }
            return (try? await hands.perform(a))?.ok == true
        } }
        guard ok else { return alive() ? press : "" }
        for _ in 0..<12 {
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard alive() else { return "" }
            guard let s = try? await eyes.look(at: page.app) else { continue }
            // Still in the form: not saved yet, or the page complains. Nobody else may look at it until the value is gone from there.
            if let f = HandKey.field(s, name: name), !HandKey.isCovered(f.value ?? "") { continue }
            if s.elements.contains(where: { $0.value == name }) { continue }
            work.set(i, .working); await work.readBack(i)
            let missing = work.steps[i].values.filter { $0.seen == nil }.map(\.name)
            work.set(i, missing.isEmpty ? .done : .unsure, missing.isEmpty ? "" : say("not read back: ", "pas relu\u{202F}: ") + missing.joined(separator: ", ")); return nil
        }
        return say("I pressed Save, but the form is still open. Please look at the page, then say \"go on\".", "J’ai appuyé sur Enregistrer, mais le formulaire est encore ouvert. Regardez la page, puis dites «\u{202F}continue\u{202F}».")
    }
    /// The browser window with the form, or with the saved name. A Claude session holds the name too and never counts.
    private func formPage(_ name: String) async -> Snapshot? {
        var all: [AppRef] = []; if let a = await eyes.frontApp() { all.append(a) }; all += windows().filter { a in !all.contains { $0.pid == a.pid } }
        for a in all.prefix(6) where !gate.isBlocked(a) {
            guard let s = try? await eyes.look(at: a), ClaudeWindow(s) == nil, WindowOrder.browsers.contains(where: { a.bundleID.lowercased().hasPrefix($0) }) else { continue }
            if s.elements.contains(where: { $0.value == name || $0.label.contains(name) }) || s.page.contains(name) || s.text.contains(name) { return s }
        }
        return nil
    }
    private func waitForKey(_ work: HandWork, _ i: Int, _ session: ClaudeWindow, tell: Bool, _ why: String, _ r: Request, cost: Double = 0) async -> AgentOutcome {
        let l = r.language, s = work.steps
        lock.withLock { open = Open(work: work, session: session, tell: tell, at: i, since: Date()) }; work.set(i, .yours, why)
        return await end(.needsHelp, (l == .fr ? "Étape \(i + 1)\u{202F}: " : "Step \(i + 1): ") + s[i].title, why, options: onSaveKey == nil ? [] : [Self.saveWord(l)], steps: s, cost: cost)
    }
    static func saveWord(_ l: Language) -> String { l == .fr ? "Garder la clé dans Skyglide" : "Save the key in Skyglide" }
    /// The user pressed the one button of a step that waits for a key. Opens Skyglide's own window, and the step goes on waiting.
    public func took(_ option: String) -> Bool {
        guard option == Self.saveWord(.en) || option == Self.saveWord(.fr), let o = lock.withLock({ open }), o.work.steps[o.at].formReady, let onSaveKey else { return false }
        let n = HandKey.name(o.work.steps[o.at]).replacingOccurrences(of: "NEXT_PUBLIC_", with: "").replacingOccurrences(of: "_", with: " ").lowercased()
        onSaveKey(String((n.prefix(1).uppercased() + n.dropFirst()).prefix(40))); return true
    }
    enum Told { case sent, written, no }
    /// Writes only into the session the steps came from, only into an empty box, and presses Send only when the box holds this very report.
    private func tellClaude(_ report: String, _ from: ClaudeWindow, quotes: [String], _ r: Request, _ alive: @escaping @Sendable () -> Bool) async -> Told {
        await WorkingFor.$origin.withValue(r.origin) { await Handed.$now.withValue(Handed(report: report)) {
            func act(_ a: Action, _ s: Snapshot?, app: AppRef? = nil) async -> Bool {
                guard alive(), case .allowed(let ok) = await gate.review(a, app: app ?? s?.app, snapshot: s, request: r) else { return false }
                guard alive(), let done = try? await hands.perform(ok) else { return false }
                return done.ok
            }
            func here() async -> Snapshot? { try? await eyes.look(at: from.app) }
            func same(_ s: Snapshot) -> Bool { ClaudeWindow(s).map { from.isSame(as: $0, quotes: quotes) } ?? false }
            if await eyes.frontApp() != from.app { _ = await act(.switchTo(from.app.name), nil); try? await Task.sleep(nanoseconds: 300_000_000) }
            guard var s = await here() else { return .no }
            if !same(s), from.kind == .web {        // the work went on in another tab of the same browser
                let tabs = s.elements.filter { !$0.isWeb && $0.axRole.hasPrefix("AXTab") || !$0.isWeb && $0.role == "radio" }.filter { !from.window.isEmpty && ($0.label == from.window || from.window.hasPrefix($0.label) && $0.label.count > 5) }
                guard tabs.count == 1, await act(.press(element: tabs[0].id), s) else { return .no }
                try? await Task.sleep(nanoseconds: 600_000_000); guard let n = await here() else { return .no }; s = n
            }
            guard same(s), let box = Self.box(s), (box.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || Self.isHint(box) else { return .no }
            guard await act(.setText(element: box.id, report), s), let w = await here(), same(w), let full = Self.box(w), (full.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines) == report else { return .no }
            let send = w.elements.filter { $0.axRole == "AXButton" && ["send", "send message", "envoyer", "envoyer le message"].contains(HandWords.fold($0.label)) }
            guard await act(send.count == 1 ? .press(element: send[0].id) : .key("return"), w) else { return .written }
            for _ in 0..<6 { try? await Task.sleep(nanoseconds: 250_000_000); if let e = await here(), let b = Self.box(e), !(b.value ?? "").contains(report) { return .sent } }
            return .written
        } }
    }
    /// The one place to write to Claude: the lowest text area that is not a search box or the address bar.
    static func box(_ s: Snapshot) -> ScreenElement? {
        let all = s.elements.filter { e in ["AXTextArea", "AXTextField"].contains(e.axRole) && HandWords.has(e.label, ["search", "rechercher", "find", "filter", "address", "adresse", "url", "title", "titre", "rename", "renommer"]) == nil }
        let areas = all.filter { $0.axRole == "AXTextArea" }, list = areas.isEmpty ? all : areas
        return list.max { ($0.frame?.maxY ?? 0, $0.id) < ($1.frame?.maxY ?? 0, $1.id) }
    }
    /// Some boxes report their grey hint as their text.
    static func isHint(_ e: ScreenElement) -> Bool { ["reply to claude", "how can i help you today", "write a message", "message claude", "repondre a claude", "comment puis je vous aider", "ecrivez un message", "ecrire un message", "type for commands", "describe a task or ask a question"].contains { HandWords.fold(e.value ?? "").hasPrefix($0) } && (e.value ?? "").count < 60 }

    // MARK: Showing it
    private func end(_ k: AgentOutcome.Kind, _ title: String, _ detail: String, options: [String] = [], steps: [HandStep] = [], cost: Double = 0) async -> AgentOutcome {
        await show(k == .done ? .done(title, canUndo: false, costUSD: cost) : .needsHelp(title: title, detail: detail, options: options))
        return AgentOutcome(k, title, detail: detail, options: options, steps: steps.map { "\($0.title): \($0.state.rawValue)" }, cost: cost)
    }
    @MainActor private func show(_ s: GlideState) { presenter.show(s) }

    static func json(_ o: [String: Any]) -> String { (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } ?? "{}" }
    static func checklist(_ steps: [HandStep], _ l: Language) -> String {
        let fr = l == .fr
        func word(_ s: HandStep) -> String {
            switch s.state {
            case .waiting: return ""
            case .working: return fr ? "en cours" : "working on it"
            case .done: return s.note.isEmpty ? (fr ? "fait et vérifié" : "done and checked") : fr ? "fait" : "done"
            case .unsure: return (fr ? "fait, " : "done, ") + s.note
            default: return s.note
            }
        }
        return json(["t": "todo", "items": steps.enumerated().map { i, s in ["n": i + 1, "title": s.title, "state": s.state.rawValue, "note": word(s), "text": ([s.place].filter { !$0.isEmpty } + (s.command.isEmpty ? [] : [s.command])).joined(separator: ": "), "values": s.values.map { ["name": $0.name, "value": $0.value, "seen": $0.seen != nil] as [String: Any] }] as [String: Any] }])
    }
    static func card(_ s: HandStep, _ l: Language) -> ApprovalCard {
        let fr = l == .fr, pays = HandWords.has([s.title, s.place, s.quote].joined(separator: " . "), HandWords.pays) != nil
        var rows = [ApprovalCard.Row(fr ? "Claude demande" : "Claude asks", s.title)]
        if !s.place.isEmpty { rows.append(.init(fr ? "Où" : "Where", s.place)) }
        rows += s.values.map { .init($0.name, $0.value) }; if !s.command.isEmpty { rows.append(.init(fr ? "Commande" : "Command", s.command)) }
        return ApprovalCard(title: pays ? (fr ? "Commencer cette étape payante ?" : "Start this step that costs money?") : (fr ? "Commencer cette étape qui supprime ou remplace ?" : "Start this step that deletes or replaces?"), rows: rows,
                            warning: fr ? "Skyglide redemandera avant le dernier bouton." : "Skyglide asks again before the last button.", confirm: fr ? "Commencer" : "Start", refuse: fr ? "Ne pas le faire" : "Do not do it")
    }
}
