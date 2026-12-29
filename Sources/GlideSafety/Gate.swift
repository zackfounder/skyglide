import Foundation
@_spi(GlideSafety) import GlideKit

/// The only door between a decision and the Mac.
public final class Gate: SafetyGate, @unchecked Sendable {
    public struct Config: Sendable {
        public var approvalSeconds: Double = 60, actionsPerMinute = 300, cardsPerMinute = 10, refusalsPerTask = 3
        public var snapshotSeconds: Double = 60, ticketSeconds: Double = 30
        /// The user asked for the task, so only what is big or cannot be taken back gets a card: paying, sending, posting, deleting, installing, accounts, risky commands. Never set for what a chat asks.
        public var asksOnlyForBigThings = false
        public init() {}
        /// How the app itself is set up.
        public static var app: Config { var c = Config(); c.asksOnlyForBigThings = true; return c }
    }
    struct Ticket { let action: Action, app: AppRef?, request: UUID, taken: Date?, at: Date, epoch: Int }

    private let presenter: ApprovalPresenter, eyes: Eyes?, stop: StopSignal
    let reflexes = ReflexDesk(), worlds = WorldDesk()
    /// Goes up with every Stop. What was allowed before it is void.
    var era: Int { lock.withLock { epoch } }
    public let policy: AppPolicy, ledger: CostLedger
    let journal: ActionLog, config: Config, now: @Sendable () -> Date
    private let cards: CardBuilder, files: FilePolicy
    private let lock = NSLock()
    private var epoch = 0, dry: Bool, pending: Answer?, reviews: [Date] = [], shown: [Date] = [], tickets: [Ticket] = []
    private var refusals: [UUID: (count: Int, prints: Set<String>)] = [:]
    private var seen: [(app: AppRef, words: Set<String>)] = []
    private var words = Language.en, permitted: (@Sendable (AppRef) -> Void)?, declined: [String: Date] = [:], calmed: [String: Date] = [:], doubted: Set<String> = []
    private var lines: [UUID: Commands.Line] = [:], acted = Date.distantPast      // a command with a yes that waits for its Return, and when something was last done
    private var tables: [(site: String, rows: [DNSRecord], at: Date)] = [], batches: [UUID: RecordBatch] = [:]      // DNS tables seen on pages, and the lists that have a yes
    private var typed: [UUID: [String]] = [:]      // what was written for each request, to compare a form with the user's words

    /// `eyes` re-reads the window after a yes. Without it, nothing that needs a snapshot can be approved.
    public init(presenter: ApprovalPresenter, eyes: Eyes?, stop: StopSignal, policy: AppPolicy = AppPolicy(), ledger: CostLedger = CostLedger(), log: ActionLog = ActionLog(),
                files: FilePolicy = FilePolicy(), dryRun: Bool = false, config: Config = Config(), now: @escaping @Sendable () -> Date = { Date() }) {
        self.presenter = presenter; self.eyes = eyes; self.stop = stop; self.policy = policy; self.ledger = ledger; journal = log
        self.files = files; cards = CardBuilder(files: files); dry = dryRun; self.config = config; self.now = now
        stop.onStop { [weak self] in
            guard let self else { return }
            let p = self.lock.withLock { self.epoch += 1; self.tickets = []; self.lines = [:]; return self.pending }
            p?.give(false)
        }
    }
    /// Everything on disk in one owner-only folder.
    public convenience init(presenter: ApprovalPresenter, eyes: Eyes?, stop: StopSignal, folder: URL, eurPerUSD: Double = 1, dryRun: Bool = false, config: Config = Config()) {
        self.init(presenter: presenter, eyes: eyes, stop: stop, policy: AppPolicy(file: folder.appendingPathComponent("app-rules.json")),
                  ledger: CostLedger(file: folder.appendingPathComponent("spend.json"), eurPerUSD: eurPerUSD), log: ActionLog(file: folder.appendingPathComponent("actions.log")), dryRun: dryRun, config: config)
    }
    public static var defaultFolder: URL { Edition.current.data.appendingPathComponent("Safety") }

    public var dryRun: Bool { get { lock.withLock { dry } } set { lock.withLock { dry = newValue } } }
    public func isBlocked(_ app: AppRef) -> Bool { policy.rule(for: app) == .block }
    public func record(costUSD: Double, for request: UUID) throws { try ledger.record(costUSD: costUSD, for: request) }
    public func log(_ line: String, request: UUID) { journal.write(.init(at: now(), request: String(request.uuidString.prefix(8)), kind: "note", app: "", label: "", result: ActionLog.scrub(line))) }

    /// Remember, in memory only, which codes and addresses were on screen, to notice them leaving through another app.
    private var sites: [(host: String, words: Set<String>)] = []       // under the lock
    public func observe(_ s: Snapshot) {
        let w = Set(Leak.distinctive(Leak.everything(s)).prefix(2000))
        let own = Surface.isBrowser(s.app) ? Leak.ofSite(s) : []
        // The page says where it is. While the address bar already names another site, the words belong to neither for sure.
        let site: String? = { guard Surface.isBrowser(s.app) else { return nil }
            let page = URLComponents(string: s.address.contains("://") ? s.address : "https://" + s.address)?.host?.lowercased(), bar = Surface.host(of: s)
            guard let h = page ?? bar, h.contains("."), bar == nil || bar == h else { return nil }; return h }()
        // Looking at the same thing again and again must not push the words of other apps out.
        let t = RecordBatch.rows(s), at = Surface.host(of: s) ?? String(s.address.prefix { $0 != "/" })
        lock.withLock {
            seen.removeAll { $0.app == s.app && $0.words.isSubset(of: w) }; seen.append((s.app, w)); if seen.count > 12 { seen.removeFirst() }
            if let h = site {
                let old = sites.first { $0.host == h }?.words ?? []
                sites.removeAll { $0.host == h }; sites.append((h, old.count > 6000 ? own : old.union(own))); if sites.count > 12 { sites.removeFirst() }
            }
            if !t.isEmpty { tables.removeAll { $0.site == at }; tables.append((at, t, s.takenAt)); if tables.count > 6 { tables.removeFirst() } }
        }
    }

    /// What is hidden from the models. Set once, before use.
    public var shield = Shield.shared
    /// Set once, before use. Without one, nothing is pasted while there is something to hide.
    public var clips: (any Clipboard)?
    /// Says true only when the user's own request already covers the step. Set once, before use.
    public var judge: (@Sendable (JudgeQuestion) async -> Bool)?
    /// Where the shells of a terminal stand. Nil: not known. Another one is given in tests and on the practice Mac.
    public var folders: @Sendable (Int32) -> [URL]? = { Projects.folders(of: $0) }
    /// The user said the name of this button. For buttons no word list calls risky, that is the permission.
    static func named(_ label: String, by r: Request) -> Bool {
        let all = Fold(label).tokens; var want = all.filter { $0.count > 2 }
        // "Click on an x", "Choose 12": a letter or a number is a name too, when it is not a small word of the sentence.
        if want.isEmpty, all.count == 1, all[0].allSatisfy(\.isNumber) || all[0].count == 1 && !["a", "i", "y", "o", "l", "d", "s", "t", "n", "c", "j", "m"].contains(all[0]) { want = all }
        guard !want.isEmpty else { return false }
        return Intent.said(r, about: Set(want)) { $0.isSuperset(of: want) }
    }
    /// "Start" alone asks, since it can begin a meeting or a recording. Not when the user said it.
    private func startNamed(_ a: Action, _ s: Snapshot?, _ r: Request) -> Bool {
        guard case .press(let id) = a, let e = s?.elements.first(where: { $0.id == id }) else { return false }
        let f = Fold(e.label, label: true); return !f.deceptive && ["start", "demarrer", "commencer", "lancer"].contains(f.text) && Self.named(e.label, by: r)
    }
    /// Submit is how a guess is made in a game the user asked to play. Not where something was typed, is for sale, or concerns an account.
    private func gameMove(_ a: Action, _ s: Snapshot?, _ r: Request) -> Bool {
        guard let snap = s else { return false }
        let place = Surface(app: snap.app, snap: snap)
        let paid = { (n: ScreenElement) in switch Vocabulary.classify(n.label).kind { case .sensitive(.pay): return true; default: return false } }
        // A guess is a word or two, in a field that does not ask who the user is.
        let short = place.filled.allSatisfy { f in let v = f.value ?? ""; let l = Fold(f.label); return v.count <= 30 && !v.contains("@") && !["email", "e mail", "mail", "name", "nom", "phone", "telephone", "address", "adresse", "card", "carte", "zip", "username", "comment", "message", "amount", "montant"].contains { l.has($0) } }
        if case .key(let k) = a { return ["return", "enter"].contains(k) && Intent.plays(r) && place.browser && short && !place.shop && !place.store && !place.account && !place.composing && !place.chat && !place.social && !snap.elements.contains { ($0.axRole == "AXButton" || $0.isFromPicture) && paid($0) } }
        guard case .press(let id) = a, let e = snap.elements.first(where: { $0.id == id }) else { return false }
        let f = Fold(e.label, label: true)
        guard !f.deceptive, Intent.guesses.contains(f.text), Intent.plays(r), short, !place.shop, !place.store, !place.account, !place.composing, !place.chat, !place.social else { return false }
        // "Entry fee: $20" beside the button makes it no guess.
        if Surface.near(e, in: snap).contains(where: { paid($0) || !Secrets.hits(Surface.price, $0.label + " " + ($0.value ?? "")).isEmpty }) { return false }
        return !snap.elements.contains { n in
            if let (c, _) = Vocabulary.find(Fold(n.label), in: Vocabulary.strong) { return c == .pay || [.send, .install, .account].contains(c) && Surface.near(e, in: snap).contains { $0.id == n.id } }
            return false
        }
    }
    /// What no request covers on its own: money, commands in a terminal, what cannot be taken back, protections, and names that hide something.
    /// Clicks, forms, pages, files and settings of a task the user asked for go on without a card. A look-alike name, a place outside the usual folders, and details carried from one app into another still get one.
    func isSmall(_ c: RiskCategory, _ why: [String], _ a: Action, _ app: AppRef?, _ s: Snapshot?, _ r: Request) -> Bool {
        if case .chat = r.origin { return isOrdinary(c, why, a, app, s) }
        guard config.asksOnlyForBigThings, r.origin.isUsers, HandedRules.mayClear(c), app.map({ policy.rule(for: $0) != .ask }) ?? true else { return false }
        guard !why.contains(where: { w in w == RiskAssessor.carried || ["look-alike", "hidden", "hides", "outside your usual", "another app", "that the chat gave"].contains { w.contains($0) } }) else { return false }
        guard let app = app ?? s?.app else { return [.unknown, .link].contains(c) }
        let p = Surface(app: app, snap: s)
        switch c {
        case .unknown, .submit, .link: return !p.paying
        // A voice from anywhere in the room does not change files or the Mac's settings by itself.
        case .files, .settings: return !p.paying && !p.account && (!r.handsFree || r.ownVoice)
        case .install where isFile(a, p, s, r): return true
        case .account, .delete, .send, .post, .install: return isPlain(c, a, p, s, r)
        default: return false
        }
    }
    /// A step from a chat the user connected: an ordinary button of an ordinary page or app, with nothing against it. Everything else a chat asks for still gets its card.
    private func isOrdinary(_ c: RiskCategory, _ why: [String], _ a: Action, _ app: AppRef?, _ s: Snapshot?) -> Bool {
        guard config.asksOnlyForBigThings, Handed.now == nil, c == .unknown, why.isEmpty, case .press(let id) = a, let s, let e = s.elements.first(where: { $0.id == id }), !e.said.isEmpty, !e.isFromPicture, policy.rule(for: app ?? s.app) != .ask, !alwaysAsks(a, c, why, s) else { return false }
        let p = Surface(app: app ?? s.app, snap: s)
        return !p.paying && !p.shop && !p.store && !p.account && !p.composing && !p.mail && !p.chat && !p.social && !p.settings && !p.terminal
    }
    /// "Download backup" when the user asked to download: a file lands in Downloads and nothing runs. A bare "Download", and anything that names a program, still asks.
    private func isFile(_ a: Action, _ p: Surface, _ s: Snapshot?, _ r: Request) -> Bool {
        guard p.browser, !p.paying, !p.store, !p.account, !p.mail, !p.chat, !r.handsFree || r.ownVoice, case .press(let id) = a, let e = s?.elements.first(where: { $0.id == id }), e.isWeb, !e.isFromPicture else { return false }
        let f = Fold(e.said, label: true), w = f.tokens
        guard !f.deceptive, (2...5).contains(w.count), ["download", "telecharger"].contains(w[0]), Set(w).isDisjoint(with: Self.programWords) else { return false }
        return ([r.text] + r.before).contains { Fold($0).hasAny(["download", "downloading", "export", "telecharge", "telecharger", "exporte", "exporter"]) }
    }
    private static let programWords: Set<String> = ["app", "apps", "application", "for", "pour", "mac", "macos", "osx", "windows", "linux", "android", "ios", "installer", "install", "setup", "dmg", "pkg", "exe", "msi", "zip", "iso", "jar", "sh", "extension", "addon", "plugin", "driver", "drivers", "update", "updater", "now", "free", "software", "logiciel", "program", "programme", "game", "jeu", "tool", "tools", "outil", "desktop", "client", "launcher", "browser", "navigateur", "player", "codec", "cleaner", "antivirus", "latest", "version", "here", "ici", "it", "manager", "cli", "profile", "certificate"]
    /// Words that sound big and are not: "Reset" or "Discard" in a game, "Sign in" or "Turn on" on a page. The whole label has to be such a word, with at most a harmless one behind it.
    private func isPlain(_ c: RiskCategory, _ a: Action, _ p: Surface, _ s: Snapshot?, _ r: Request) -> Bool {
        guard p.browser, !p.paying, !p.shop, !p.store, !p.account, !p.composing, !p.mail, !p.chat, !p.social, !p.settings else { return false }
        var label = ""
        switch a {
        case .press(let id): guard let e = s?.elements.first(where: { $0.id == id }), e.isWeb else { return false }; label = e.said
        case .point(let t): guard t.wasRead else { return false }; label = t.name
        default: return false
        }
        let f = Fold(label, label: true), w = f.tokens; guard !f.deceptive, !w.isEmpty, w.count <= 4 else { return false }
        func leads(_ words: Set<String>, _ behind: Set<String>) -> Bool {
            (1...min(3, w.count)).contains { n in words.contains(w.prefix(n).joined(separator: " ")) && w.dropFirst(n).allSatisfy(behind.contains) }
        }
        if Intent.plays(r), leads(Self.inGames, Self.gameNouns) { return true }
        return c == .account && leads(Self.everyday, Self.everydayNouns) && (!r.handsFree || r.ownVoice)
    }
    private static let inGames: Set<String> = ["reset", "restart", "clear", "clear all", "leave", "replace", "block", "unlock", "release", "push", "call", "end", "end turn", "discard", "drop", "remove", "erase", "enable", "disable", "turn on", "turn off", "connect", "get", "update", "revert", "effacer", "tout effacer", "reinitialiser", "redemarrer", "retirer", "jeter", "abandonner", "activer", "desactiver", "deverrouiller", "bloquer", "remplacer"]
    private static let gameNouns: Set<String> = ["game", "board", "level", "round", "turn", "card", "cards", "tile", "tiles", "piece", "pieces", "line", "word", "letter", "guess", "answer", "all", "the", "a", "sound", "music", "ball", "block", "blocks", "partie", "jeu", "grille", "niveau", "tour", "carte", "cartes", "mot", "lettre", "la", "le", "une", "un", "son", "musique"]
    private static let everyday: Set<String> = ["sign in", "signin", "log in", "login", "connect", "turn on", "enable", "restart", "se connecter", "connexion", "activer", "relancer", "redemarrer"]
    private static let everydayNouns: Set<String> = ["sound", "music", "captions", "subtitles", "notifications", "dark", "mode", "video", "autoplay", "the", "now", "son", "musique", "sous", "titres", "sombre", "le", "les", "la"]
    private func alwaysAsks(_ a: Action, _ c: RiskCategory, _ why: [String], _ s: Snapshot?) -> Bool {
        if [.pay, .command].contains(c) { return true }
        if why.contains(where: { w in ["look-alike", "hidden", "hides", "outside your usual"].contains { w.contains($0) } }) { return true }
        var name = "", role = ""
        switch a {
        case .press(let id): let e = s?.elements.first { $0.id == id }; name = e?.said ?? ""; role = e?.axRole ?? ""
        case .menu(let p): name = p.joined(separator: " ")
        case .openSettings(let p): name = p
        case .point(let t):
            let told = !why.isEmpty || t.ends.contains { $0.words.contains { Fold($0).tokens.count <= 9 && Vocabulary.reading($0).kind != .harmless } }
            if c == .send || told && RiskAssessor.grave.contains(c) { return true }
            return Intent.final.contains { Fold(t.what).has($0) || Fold(t.name).has($0) }
        default: break
        }
        let f = Fold(name)
        if f.tokens.count > 12, role != "AXLink" { return true }
        return Intent.final.contains { f.has($0) }
    }
    private func question(_ a: Action, _ c: RiskCategory, _ app: AppRef?, _ s: Snapshot?, _ r: Request) -> JudgeQuestion {
        let e = a.element.flatMap { id in s?.elements.first { $0.id == id }?.spoken }, name = e.map { $0.label.isEmpty ? "a button without a name" : "\"\($0.label)\"" } ?? ""
        let step: String
        switch a {
        case .press: step = "press \(name)"
        case .setText(_, let t), .appendText(_, let t): step = "type \"\(t.prefix(160))\" into \(name)"
        case .replaceText(_, _, let t): step = "write \"\(t.prefix(160))\" in \(name)"
        case .key(let k): step = "press the key \(k)"
        case .menu(let p): step = "choose the menu " + p.joined(separator: " > ")
        case .point(let t):
            let read = t.ends[0].words.map { "\"\($0.prefix(80))\"" }.joined(separator: ", ")
            step = (t.kind == .drag ? "drag" : t.kind == .hover ? "point at" : "click") + (read.isEmpty ? " a part of a drawing without words, which looks like \"\(t.what)\"" : " the place that says \(read)")
        case .openURL(let u), .openLink(let u, _): step = "open the address \(u)"
        case .moveFiles(let p, let x, let y): step = "move the files \(p) from \(x) to \(y)"
        case .trash(let p): step = "move \(p) to the Trash"
        default: step = describe(a, app, s, false)
        }
        let kind: [RiskCategory: String] = [.send: "sends something", .post: "publishes something", .delete: "deletes or discards something", .install: "downloads or installs something", .account: "changes an account or access", .settings: "changes a setting", .submit: "submits or confirms something", .files: "changes files"]
        var fields = [.send, .post, .submit].contains(c) ? (s.map { Surface(app: $0.app, snap: $0).filled.map { "\($0.label): \($0.value ?? "")" } } ?? []) : []
        if c == .unknown || c == .settings, let e, let s { fields = Surface.near(e, in: s).map(\.label).filter { !$0.isEmpty && $0 != e.label }.prefix(5).map { "near it: \($0.prefix(120))" } }
        if case .point(let t) = a { fields += t.ends[0].near.prefix(5).map { "near it: \($0.prefix(120))" } }
        return JudgeQuestion(request: r.before + [r.text], step: step + (kind[c].map { " (this probably \($0))" } ?? ""), app: app?.name ?? "", window: s?.window ?? "", fields: Array(fields.prefix(5)))
    }

    private func trusted(_ r: Request) -> Bool { switch r.origin { case .voice, .typed: !r.handsFree; default: false } }

    /// The records that belong together with the one in this form: those of the same work from Claude, or those on the one page this record was read from.
    private func batch(_ form: (record: DNSRecord, site: String, zones: Set<String>)) -> RecordBatch? {
        let t = now(), all = lock.withLock { tables.filter { t.timeIntervalSince($0.at) <= RecordBatch.lasts } }, there = all.filter { $0.site == form.site }.flatMap(\.rows)
        let known = [Handed.now?.plan ?? []] + all.filter { $0.site != form.site }.map(\.rows).reversed()
        return known.lazy.compactMap { RecordBatch(form, known: $0, there: there, at: t) }.first
    }

    // MARK: Review
    /// While the user is still talking nothing may be asked: whatever would need a question is refused, without a card. It can only make the gate stricter.
    @TaskLocal public static var quiet = false

    public func review(_ action: Action, app: AppRef?, snapshot: Snapshot?, request: Request) async -> Verdict {
        let fr = request.language == .fr
        func say(_ en: String, _ f: String) -> String { fr ? f : en }
        let start = lock.withLock { epoch }
        func refuse(_ why: String) -> Verdict {
            // The words of the request, the history and the log do not know yet that this is a password, but the field does. Only what the user said: a page or a model hides nothing this way.
            if let t = SecretRules.intoSecret(action, snapshot), t.count >= 4, request.origin.isUsers, request.text.range(of: t, options: .caseInsensitive) != nil { shield.hideLate(SecretBytes(t), for: request.id) }
            note(action, app ?? snapshot?.app, snapshot, request, "refused"); return .refused(Refusal.pick(why, request.language))
        }

        /// Nothing unsafe, only a screen that moved on. The step was not done, and a new try goes through every rule again.
        func again(_ why: String) -> Verdict { note(action, app ?? snapshot?.app, snapshot, request, "look again"); return .again(why) }

        if stop.isStopped { return refuse(say("Stopped.", "Arrêté.")) }
        let t = now()
        let calm = lock.withLock { () -> Bool in
            // A game the user asked for is made of many quick moves. They have no limit, and do not count against the next task.
            if request.origin.isUsers && Intent.plays(request) { return true }
            // Everything else only stops for a run away loop: five steps a second for a whole minute.
            reviews.removeAll { t.timeIntervalSince($0) >= 60 }; reviews.append(t)
            if reviews.count > config.actionsPerMinute + 1 { reviews.removeFirst() }
            return reviews.count <= config.actionsPerMinute
        }
        guard calm else { return refuse(say("Too many actions in a minute. I paused to be safe. Say \u{201C}continue\u{201D} to go on.", "Trop d'actions en une minute. J’ai fait une pause par prudence. Dites «\u{202F}continue\u{202F}» pour reprendre.")) }
        guard !ledger.isOverLimit else { return refuse(say("Today’s spending limit is reached. I can go on tomorrow.", "La limite de dépense du jour est atteinte. Je peux reprendre demain.")) }
        if let a = app, let b = snapshot?.app, a.bundleID != b.bundleID || a.pid != b.pid { return again(say("The app changed. Look again.", "L'app a changé. Il faut regarder à nouveau.")) }
        if let s = snapshot { observe(s); let age = t.timeIntervalSince(s.takenAt); if age > config.snapshotSeconds || age < -5 { return again(say("That view is too old. Look again.", "Cette vue est trop ancienne. Il faut regarder à nouveau.")) } }

        var snap = snapshot, act = action
        // Global actions name their own target. The front window has no say, and is not on the card.
        let target: AppRef? = { switch action { case .openURL, .openLink, .openApp, .switchTo, .openSettings, .moveFiles, .newFolder, .trash: return nil; default: return app ?? snapshot?.app } }()
        let assessor = RiskAssessor(files: files, policy: policy, seenElsewhere: { [weak self] a in self?.words(except: a) ?? [] },
                                    knownTo: { [weak self] h in guard let self else { return [] }; return self.lock.withLock { self.sites.first { $0.host == h }?.words ?? [] } })
        // The request as the rules may read it: a voice Skyglide knows counts like the key, for a step that was named and can be taken back.
        var by = request
        func judged(_ a: Action, _ s: Snapshot?) -> Assessment {
            by = OwnVoice.reading(request, a, s, typed: lock.withLock { typed[request.id] ?? [] }) { assessor.assess(a, app: target, snap: s, request: $0) }
            return assessor.assess(a, app: target, snap: s, request: by)
        }
        func blocked(_ s: Snapshot?) -> String? {
            guard let target else { return nil }
            if policy.rule(for: target) == .block { return target.name }
            return s.flatMap { policy.blockedSite(in: $0) }
        }
        if let b = blocked(snap) { return refuse(say("\(Fold.visible(b)) is blocked. Your own choices are in Settings, under Apps. Banks and password managers always stay blocked.", "\(Fold.visible(b)) est bloqué. Vos choix sont dans Réglages, sous Apps. Les banques et les gestionnaires de mots de passe restent toujours bloqués.")) }

        if let target, !(await permit(target, for: request.origin)) { return refuse(say("You have not allowed me to use \(Fold.visible(target.name)). Ask me again and say yes, or allow it in Settings, under Apps.", "Vous ne m’avez pas autorisé à utiliser \(Fold.visible(target.name)). Redemandez-moi et dites oui, ou autorisez l’app dans Réglages, sous Apps.")) }

        // A browser may be showing a bank. Never act in one without looking.
        if let target, snap == nil, Surface.isBrowser(target) {
            guard let s = try? await eyes?.look(at: target) else { return refuse(say("I could not see the window. Bring it to the front, then ask me again.", "Je n’ai pas pu voir la fenêtre. Mettez-la devant, puis redemandez-moi.")) }
            snap = s; observe(s)
            if let b = blocked(s) { return refuse(say("\(Fold.visible(b)) is blocked. Banks and password managers always stay blocked, and your own choices are in Settings, under Apps.", "\(Fold.visible(b)) est bloqué. Les banques et les gestionnaires de mots de passe le restent toujours, et vos choix sont dans Réglages, sous Apps.")) }
        }
        // A value the model cannot read could still be carried off with Copy and Paste.
        if SecretRules.carries(act, snap) {
            if snap == nil, let target, !shield.isEmpty || shield.shapes != .off { snap = try? await eyes?.look(at: target); if snap == nil { return refuse(say("I could not see the window. Bring it to the front, then ask me again.", "Je n’ai pas pu voir la fenêtre. Mettez-la devant, puis redemandez-moi.")) } }
            if let snap, shield.hides(snap) { return refuse(say("There is a password or key in this window, so I copy nothing from it. Please copy what you need yourself.", "Il y a un mot de passe ou une clé dans cette fenêtre, donc je n’y copie rien. Copiez vous-même ce qu’il vous faut.")) }
        }
        if SecretRules.pastes(act, snap), clipIsSecret() { return refuse(Self.noPaste(request.language)) }
        if SecretRules.writesGone(act) { return refuse(say("That is a password or key I don’t read, so I can’t write it. Save it in Skyglide first, then ask me to use it.", "C’est un mot de passe ou une clé que je ne lis pas, je ne peux donc pas l’écrire. Enregistrez-le d’abord dans Skyglide, puis demandez-moi de l’utiliser.")) }
        var verdict = judged(act, snap)
        // Ask only with the window in view.
        if case .ask = verdict, let target, snap == nil {
            guard let s = try? await eyes?.look(at: target) else { return refuse(say("I could not see the window, so I could not ask you first. Bring it to the front, then ask me again.", "Je n’ai pas pu voir la fenêtre, donc pas pu vous demander avant. Mettez-la devant, puis redemandez-moi.")) }
            snap = s; observe(s)
            if let b = blocked(s) { return refuse(say("\(Fold.visible(b)) is blocked. Banks and password managers always stay blocked, and your own choices are in Settings, under Apps.", "\(Fold.visible(b)) est bloqué. Les banques et les gestionnaires de mots de passe le restent toujours, et vos choix sont dans Réglages, sous Apps.")) }
            verdict = judged(act, s)
        }
        // The user asked for the work and for Claude to be told, and this is Skyglide's own report in that same session.
        if verdict == .ask(.send, []), let target, policy.rule(for: target) != .ask, HandedRules.isReport(act, snap, request) { verdict = .safe }
        if Self.quiet, case .ask = verdict { return refuse(say("This needs a question first.", "Il faut d'abord poser une question.")) }
        // Steps come in groups, so this view can be from before the last one. A question must show what is there now, and one yes must be enough.
        if case .ask = verdict, let target, let old = snap, old.takenAt < lock.withLock({ acted }), let s = try? await eyes?.look(at: target), s.app == target {
            observe(s)
            if let b = blocked(s) { return refuse(say("\(Fold.visible(b)) is blocked. Banks and password managers always stay blocked, and your own choices are in Settings, under Apps.", "\(Fold.visible(b)) est bloqué. Les banques et les gestionnaires de mots de passe le restent toujours, et vos choix sont dans Réglages, sous Apps.")) }
            var there: Action? = act
            if let id = act.element, let e = old.elements.first(where: { $0.id == id }) {
                let same = s.elements.filter { CardBuilder.identity($0) == CardBuilder.identity(e) }
                there = same.contains { $0.id == id } ? act : same.count == 1 ? act.moved(to: same[0].id) : nil
            }
            if let there { act = there; snap = s; verdict = judged(act, s) }
        }
        // The Return of a command that already has its yes, or that the user said word for word.
        if case .ask(.command, _) = verdict, case .key(let k) = act, RiskAssessor.parse(k).map({ $0.key == "return" && $0.mods.isEmpty }) ?? false, let target, Commands.isShell(target), let s = try? await eyes?.look(at: target), s.app == target {
            observe(s); snap = s; verdict = judged(act, s)       // what would run is what stands there now
            if case .ask = verdict, trusted(request), Handed.now == nil, policy.rule(for: target) != .ask, let l = lock.withLock({ lines[request.id] }), now().timeIntervalSince(l.at) <= config.ticketSeconds, Commands.runs(l, s) { verdict = .safe }
        }
        // A command that can only show something. What counts is what stands on the line at this moment, not in the view the step was planned with.
        if case .ask(.command, let why) = verdict, let target, Commands.isShell(target), trusted(request), Handed.now == nil, policy.rule(for: target) != .ask, let s = try? await eyes?.look(at: target), s.app == target, s.window == snap?.window {
            observe(s)
            var line: (line: String, place: ReadOnly.Place)?
            switch act {
            case .setText(let id, let t), .appendText(let id, let t): if let p = ReadOnly.place(Commands.written(s)), Commands.isLine(id, s) { line = (t, p) }
            case .key(let k): if RiskAssessor.parse(k).map({ $0.key == "return" && $0.mods.isEmpty }) ?? false { line = ReadOnly.standing(Commands.written(s)) }
            default: break
            }
            // In a question to a data base ">" compares and writes no file, and "shop=>" is a prompt.
            if let l = line, ReadOnly.allows(l.line, l.place), why.isEmpty || l.place == .sql && why.allSatisfy([Commands.deletes, Commands.outside].contains), !ReadOnly.isGit(l.line) || Projects.arePlain(folders(target.pid)) { snap = s; verdict = .safe }
        }
        // One of several records that one card has listed already.
        let form = RecordBatch.form(act, snap), job = Handed.now?.job ?? request.id, listed = target.map { policy.rule(for: $0) != .ask } ?? true
        if case .ask(let c, _) = verdict, [.submit, .unknown, .send].contains(c), listed, let form, lock.withLock({ batches[job] })?.covers(form, now: now()) == true { verdict = .safe }
        // The word lists do not know this button. The user asked for the task, so a second opinion decides whether to stop them.
        // It sees the label and the place only. No answer, or any doubt, means asking.
        // An address written out on a page of results: the result itself is there to press. Nobody is asked before that was tried.
        if case .ask(.link, [RiskAssessor.carried]) = verdict, !dryRun, trusted(request), Handed.now == nil, let s = snap, Surface.isBrowser(s.app), ResultPage.isOne(s.address), lock.withLock({ doubted.insert(request.id.uuidString + "results").inserted }) {
            note(act, target, snap, request, "looked elsewhere")
            return .elsewhere(say("That address is not one of the results. Press the result itself on this page.", "Cette adresse n’est pas un des résultats. Il faut appuyer sur le résultat lui-même."))
        }
        if case .ask(let c, let why) = verdict, isSmall(c, why, act, target, snap, by) { verdict = .safe }
        // Nobody can answer a question about a button without a name. The assistant looks for one that has a name first, and only a second try asks.
        if case .ask(let c, _) = verdict, [.unknown, .pay].contains(c), !dryRun, trusted(request), Handed.now == nil, let s = snap, Surface.isBrowser(s.app), case .press(let id) = act, let e = s.elements.first(where: { $0.id == id }), e.isWeb, Fold(e.said).tokens.isEmpty, lock.withLock({ doubted.insert(request.id.uuidString + "unnamed").inserted }) {
            note(act, target, snap, request, "looked elsewhere")
            return .elsewhere(say("That control has no name. Choose one with a name that does the same.", "Cet élément n’a pas de nom. Il faut en choisir un qui en a un et qui fait la même chose."))
        }
        var plain: String?      // set for a button nothing speaks against, so that one yes covers it for a while
        if case .ask(let c, let why) = verdict, !dryRun, request.origin.isUsers, HandedRules.mayClear(c), target.map({ policy.rule(for: $0) != .ask }) ?? true, !alwaysAsks(act, c, why, snap), !Self.mustAsk(c, snap, target, by) {
            var label = act.element.flatMap { id in snap?.elements.first { $0.id == id }?.said } ?? "", place: Pointing?
            if case .point(let t) = act { place = t; if t.wasRead { label = t.name } }
            let key = (target?.bundleID ?? "") + "\u{1}" + (snap.flatMap(Surface.host) ?? snap?.address ?? "") + "\u{1}" + (snap?.window ?? "") + "\u{1}" + label
            if c == .unknown, why.isEmpty, !label.isEmpty { plain = key }
            if plain != nil, Self.named(label, by: request) || lock.withLock({ calmed[key].map { now().timeIntervalSince($0) < 1800 } ?? false }) { verdict = .safe }
            else if let place, !place.wasRead, c == .unknown, why.isEmpty, Self.named(place.distinctive, by: request) { verdict = .safe }
            else if trusted(by), AskedRecord.covers(act, c, snap, by, typed: lock.withLock { typed[request.id] ?? [] }) { verdict = .safe }
            else if trusted(by), Handed.now == nil, AskedForm.covers(act, c, why, snap, by, typed: lock.withLock { typed[request.id] ?? [] }) { verdict = .safe }
            else if verdict == .ask(.submit, []), startNamed(act, snap, request) || gameMove(act, snap, request) { verdict = .safe }
            else if Intent.mentions(c, request), let judge, await judge(question(act, c, target, snap, request)) { verdict = .safe }
            else if judge != nil, let plain, case .press = act, trusted(request), lock.withLock({ if doubted.count > 500 { doubted = [] }; return doubted.insert(request.id.uuidString + plain).inserted }) {
                // Nothing speaks against the button, it only does not fit. The assistant probably picked the wrong one, so it looks for a better one before anybody is asked.
                note(act, target, snap, request, "looked elsewhere")
                return .elsewhere(say("\"\(Fold.visible(String(label.prefix(60))))\" does not seem to be part of what was asked. Choose the control that is.", "«\u{202F}\(Fold.visible(String(label.prefix(60))))\u{202F}» ne semble pas faire partie de la demande. Il faut choisir le bon."))
            }
        }
        var approved = false
        rounds: for round in 0..<4 {
            switch verdict {
            case .refuse(let why): return refuse(why)
            case .safe:
                if dryRun { note(act, target, snap, request, "dry run"); return .dryRun(describe(act, target, snap, fr)) }
                break rounds
            case .ask(let category, let warnings):
                let batch = listed && [.submit, .unknown, .send].contains(category) ? RecordBatch.form(act, snap).flatMap { self.batch($0) } : nil
                func build(_ s: Snapshot?, _ c: RiskCategory, _ w: [String]) -> ApprovalCard {
                    let one = cards.build(act, app: target, snap: target == nil ? nil : s, category: c, warnings: batch == nil ? w : w.filter { !$0.hasPrefix("The button only says") }, request: request)
                    return batch?.card(one, fr: fr) ?? one
                }
                let card = build(snap, category, warnings)
                if dryRun { note(act, target, snap, request, "dry run, would ask"); return .dryRun(say("Would ask first: ", "Demanderait d'abord : ") + describe(act, target, snap, fr)) }
                guard round < 3 else { return refuse(say("The screen keeps changing. Wait until it is still, then ask me again.", "L’écran change sans cesse. Attendez qu’il se calme, puis redemandez-moi.")) }
                let print = cards.fingerprint(act, app: target, snap: target == nil ? nil : snap, card: card)
                let asked = now()
                switch await ask(card, print: print, request: request.id, epoch: start) {
                case .busy: return refuse(say("Another question is waiting for you. Answer it first, then ask me again.", "Une autre question vous attend. Répondez-y d’abord, puis redemandez-moi."))
                case .tired: return refuse(say("You already said no to this. If you changed your mind, ask me again.", "Vous avez déjà dit non. Si vous avez changé d’avis, redemandez-moi."))
                case .no: return refuse(stopped(since: start) ? say("Stopped.", "Arrêté.") : say("You did not say yes, so I left it. If you change your mind, ask me again.", "Vous n’avez pas dit oui, donc je n’ai rien fait. Si vous changez d’avis, redemandez-moi."))
                case .yes: break
                }
                // The yes covers what the card showed. Read again and compare.
                var fresh = snap
                if let target {
                    guard let s = try? await eyes?.look(at: target), s.app.bundleID == target.bundleID, s.app.pid == target.pid else { return refuse(say("I could not check the window again after your yes. Bring it to the front, then ask me again.", "Je n’ai pas pu revérifier la fenêtre après votre accord. Mettez-la devant, puis redemandez-moi.")) }
                    observe(s); fresh = s
                    if let b = blocked(s) { return refuse(say("\(Fold.visible(b)) is blocked. Banks and password managers always stay blocked, and your own choices are in Settings, under Apps.", "\(Fold.visible(b)) est bloqué. Les banques et les gestionnaires de mots de passe le restent toujours, et vos choix sont dans Réglages, sous Apps.")) }
                    if let id = act.element, let old = snap?.elements.first(where: { $0.id == id }) {
                        let me = CardBuilder.identity(old), same = s.elements.filter { CardBuilder.identity($0) == me }
                        if !same.contains(where: { $0.id == id }) {
                            guard same.count == 1 else { return again(say("That button is gone. Look again.", "Ce bouton a disparu. Il faut regarder à nouveau.")) }
                            act = act.moved(to: same[0].id)
                        }
                    }
                }
                guard now().timeIntervalSince(asked) <= config.approvalSeconds else { return refuse(say("Your yes came too late to be safe. Ask me again.", "Votre accord est arrivé trop tard pour être sûr. Redemandez-moi.")) }
                let recheck = judged(act, fresh)
                if case .ask(let c2, let w2) = recheck {
                    let card2 = build(fresh, c2, w2)
                    if cards.fingerprint(act, app: target, snap: target == nil ? nil : fresh, card: card2) == print { snap = fresh; approved = true; if let batch { lock.withLock { if batches.count > 20 { batches = [:] }; batches[job] = batch } }; if let plain, c2 == .unknown, w2.isEmpty { lock.withLock { calmed[plain] = now() } }; break rounds }
                }
                // Something moved. Whatever it became, the old yes does not cover it.
                snap = fresh
                if case .safe = recheck { return again(say("The window changed after your answer. Look again.", "La fenêtre a changé après votre réponse. Il faut regarder à nouveau.")) }
                verdict = recheck
            }
        }
        let out: AuthorizedAction? = lock.withLock {
            guard epoch == start, !stop.isStopped, !Task.isCancelled else { return nil }
            let n = now(); tickets.removeAll { n.timeIntervalSince($0.at) > config.ticketSeconds }
            // Anything else that is done in between takes the yes for a command back.
            if lines.count > 20 { lines = [:] }; lines[request.id] = nil
            if let target, Commands.isShell(target), let s = snap { switch act { case .setText(_, let t), .appendText(_, let t): lines[request.id] = Commands.plain(t).map { .init(text: $0, before: Commands.last(s), app: target, window: s.window, at: n) }; default: break } }
            tickets.append(Ticket(action: act, app: target, request: request.id, taken: snap?.takenAt, at: n, epoch: start))
            return AuthorizedAction(action: act, app: target, snapshot: snap, requestID: request.id, approvedByUser: approved)
        }
        guard let out else { return refuse(say("Stopped.", "Arrêté.")) }
        if let t = AskedRecord.written(act, snap) { lock.withLock { if typed.count > 20 { typed = typed.filter { $0.key == request.id } }; typed[request.id, default: []].append(t) } }
        note(act, target, snap, request, approved ? "approved by you" : "allowed")
        return .allowed(out)
    }

    static func noPaste(_ l: Language) -> String { pick(l, "There is a password or key on the clipboard, so I don’t paste it. Please paste it yourself, or copy something else first.", "Il y a un mot de passe ou une clé dans le presse-papiers, donc je ne le colle pas. Collez-le vous-même, ou copiez d’abord autre chose.") }
    /// Takes the one use an authorized action has. Throws for a copy, an old one, or one from before Stop.
    func redeem(_ a: AuthorizedAction) throws {
        let ok = lock.withLock { () -> Bool in
            guard !stop.isStopped else { return false }
            guard let i = tickets.firstIndex(where: { $0.action == a.action && $0.app == a.app && $0.request == a.requestID && $0.taken == a.snapshot?.takenAt }) else { return false }
            let t = tickets.remove(at: i); return t.epoch == epoch && now().timeIntervalSince(t.at) <= config.ticketSeconds
        }
        if !ok { throw stop.isStopped ? GlideError.stopped : GlideError.unsupported("used or expired approval") }
    }
    func finished(_ a: AuthorizedAction, _ result: String) { lock.withLock { acted = now() }; note(a.action, a.app, a.snapshot, nil, result, id: a.requestID) }

    // MARK: Permission per app
    public var language: Language { get { lock.withLock { words } } set { lock.withLock { words = newValue } } }
    /// Told when the user allows a new app, so Settings can list it.
    public var onPermit: (@Sendable (AppRef) -> Void)? { get { lock.withLock { permitted } } set { lock.withLock { permitted = newValue } } }

    /// The user's own request is the permission. Only a chat asks, once per app, before anything in it is read or used.
    /// A yes is remembered. A no holds for half a minute, so one task does not ask twice.
    func permit(_ app: AppRef, for origin: Origin? = WorkingFor.origin) async -> Bool {
        guard policy.needsPermission(app) else { return true }
        switch origin { case .voice, .typed, .routine: return true; case .chat, nil: break }
        let key = app.bundleID.lowercased(), start = lock.withLock { epoch }
        if Self.quiet { return false }          // never a card in the middle of the user's sentence, and this is no answer from them either
        guard !key.isEmpty, !stop.isStopped, lock.withLock({ declined[key].map { now().timeIntervalSince($0) >= 30 } ?? true }) else { return false }
        let fr = language == .fr, name = Fold.visible(app.name)
        let card = ApprovalCard(title: fr ? "Un chat veut utiliser \(name)" : "A chat wants to use \(name)",
                                rows: [.init("App", name), .init(fr ? "Accès" : "Access", fr ? "Lire ses fenêtres et y agir pour vous" : "Read its windows and act in it for you")],
                                warning: fr ? "Le texte affiché dans cette app est envoyé à Claude." : "Text shown in this app is sent to Claude.",
                                confirm: fr ? "Autoriser" : "Allow", refuse: fr ? "Pas cette app" : "Not this app")
        guard case .yes = await ask(card, print: "app:" + key, request: UUID(), epoch: start), (try? policy.set(.allow, for: app.bundleID)) != nil else {
            lock.withLock { declined[key] = now() }; return false
        }
        onPermit?(app); return true
    }

    // MARK: Asking
    enum Reply { case yes, no, busy, tired }
    /// One press of the fast loop. Only `leave(for:_:)` calls this, after its own checks. Approvals are made in this file alone.
    func fastPress(_ a: Action, _ p: ReflexPass) -> AuthorizedAction { AuthorizedAction(action: a, app: p.app, snapshot: nil, requestID: p.requestID, approvedByUser: false) }
    /// The same for one step in a game or a drawing.
    func fastPress(_ a: Action, _ p: WorldPass) -> AuthorizedAction { AuthorizedAction(action: a, app: p.app, snapshot: nil, requestID: p.requestID, approvedByUser: false) }
    func stopped(since e: Int) -> Bool { stop.isStopped || lock.withLock { epoch != e } }

    func ask(_ card: ApprovalCard, print: String, request: UUID, epoch start: Int) async -> Reply {
        let answer = Answer(), t = now()
        let early: Reply? = lock.withLock {
            if epoch != start { return .no }
            if pending != nil { return .busy }
            let r = refusals[request]
            if let r, r.prints.contains(print) || r.count >= config.refusalsPerTask { return .tired }
            shown.removeAll { t.timeIntervalSince($0) >= 60 }
            if shown.count >= config.cardsPerMinute { return .tired }
            shown.append(t); pending = answer; return nil
        }
        if let early { return early }
        if stop.isStopped { answer.give(false) }        // Stop landed between the check and the registration
        let presenter = self.presenter, seconds = config.approvalSeconds
        let yes = await withTaskCancellationHandler {
            await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
                answer.wait(c)
                answer.own(Task { let ok = await presenter.ask(card); answer.give(ok && !Task.isCancelled) })
                answer.own(Task { try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1e9)); answer.give(false) })
            }
        } onCancel: { answer.give(false) }
        return lock.withLock {
            pending = nil
            if epoch != start || stop.isStopped { return .no }
            if yes { return .yes }
            if refusals.count > 200 { refusals = [:] }
            var r = refusals[request] ?? (0, []); r.count += 1; r.prints.insert(print); refusals[request] = r
            return .no
        }
    }
    /// The first answer wins: the user, the clock, Stop or a cancelled task.
    final class Answer: @unchecked Sendable {
        private let lock = NSLock(); private var value: Bool?, waiter: CheckedContinuation<Bool, Never>?, tasks: [Task<Void, Never>] = []
        func give(_ v: Bool) {
            let (w, t) = lock.withLock { () -> (CheckedContinuation<Bool, Never>?, [Task<Void, Never>]) in
                guard value == nil else { return (nil, []) }
                value = v; defer { waiter = nil; tasks = [] }; return (waiter, tasks)
            }
            t.forEach { $0.cancel() }; w?.resume(returning: v)
        }
        func wait(_ c: CheckedContinuation<Bool, Never>) { let v = lock.withLock { () -> Bool? in if value == nil { waiter = c }; return value }; if let v { c.resume(returning: v) } }
        func own(_ t: Task<Void, Never>) { if lock.withLock({ if value == nil { tasks.append(t); return false }; return true }) { t.cancel() } }
    }

    // MARK: Words
    private func words(except app: AppRef?) -> Set<String> { lock.withLock { seen.filter { $0.app.bundleID != app?.bundleID }.reduce(into: Set()) { $0.formUnion($1.words) } } }
    private func describe(_ a: Action, _ app: AppRef?, _ s: Snapshot?, _ fr: Bool) -> String {
        let label = a.element.flatMap { id in s?.elements.first { $0.id == id } }.map { " \"\(ActionLog.short($0.label))\"" } ?? ""
        return a.kind + label + (app.map { (fr ? " dans " : " in ") + $0.name } ?? "")
    }
    private func note(_ a: Action, _ app: AppRef?, _ s: Snapshot?, _ r: Request?, _ result: String, id: UUID? = nil) {
        // Rows, links and fields hold content. Only controls have names worth keeping.
        let e = a.element.flatMap { id in s?.elements.first { $0.id == id } }
        let control = e.map { ["AXButton", "AXMenuItem", "AXCheckBox", "AXSwitch", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXTab"].contains($0.axRole) } ?? false
        journal.write(.init(at: now(), request: String((id ?? r?.id ?? UUID()).uuidString.prefix(8)), kind: { if case .point(let t) = a { return t.kind.rawValue }; return a.kind }(), app: String(Fold.visible(app?.name ?? "").prefix(40)), label: e.map { control ? ActionLog.short($0.label) : $0.axRole } ?? "", result: result))
    }
}

/// What the user's own words must hold before a risky step can count as asked for. A plain word check, so that no text on a screen can talk its way past it.
enum Intent {
    static let verbs: [RiskCategory: Set<String>] = [
        .send: ["send", "sends", "reply", "respond", "answer", "message", "text", "email", "mail", "invite", "forward", "call", "tell", "share", "dm", "envoie", "envoyer", "envoyez", "envoi", "reponds", "repondre", "appelle", "appeler", "transfere", "transferer", "partage", "partager", "dis", "inviter"],
        .post: ["post", "publish", "tweet", "comment", "share", "like", "upload", "push", "merge", "deploy", "follow", "vote", "rate", "repost", "react", "publie", "publier", "poste", "poster", "commente", "commenter", "partage", "partager", "aime", "aimer", "suivre", "suis", "deploie"],
        .delete: ["delete", "remove", "trash", "clear", "clean", "erase", "empty", "discard", "cancel", "rid", "reset", "drop", "bin", "forget", "leave", "end", "supprime", "supprimer", "efface", "effacer", "enleve", "enlever", "retire", "retirer", "jette", "jeter", "nettoie", "nettoyer", "annule", "annuler", "corbeille", "quitte", "quitter"],
        .install: ["install", "download", "update", "upgrade", "get", "save", "installe", "installer", "telecharge", "telecharger", "mets", "jour"],
    ]
    static let no: Set<String> = ["don", "not", "never", "without", "avoid", "pas", "jamais", "sans", "evite"]
    /// "No", "stop it please", "laisse tomber": nothing else is said, so it is about what came before.
    static func calledOff(_ t: Set<String>) -> Bool {
        let off: Set<String> = ["no", "non", "nope", "stop", "cancel", "nevermind", "annule", "annuler", "annulez", "arrete", "arreter", "arretez", "laisse", "laissez"]
        return !t.isDisjoint(with: off) && t.isSubset(of: off.union(["it", "that", "this", "there", "here", "please", "now", "everything", "all", "wait", "actually", "sorry", "thanks", "tomber", "ca", "cela", "la", "le", "tout", "s", "il", "te", "vous", "plait", "maintenant", "attends", "merci"]))
    }
    /// Whether the user asked for it, newest words first. A later "no" about the same thing, or a bare one, takes back everything said before it.
    static func said(_ r: Request, about: Set<String>, last: Int = .max, no: Set<String> = Intent.no, _ asked: (Set<String>) -> Bool) -> Bool {
        for s in [r.text] + r.before.suffix(last).reversed() {
            let t = Fold(s).tokens, words = Set(t)
            if words.isDisjoint(with: no) { if asked(words) { return true }; if calledOff(words) { return false } } else if t.count <= 4 || !words.isDisjoint(with: about) { return false }
        }
        return false
    }
    /// Cannot be taken back, or takes a protection away.
    static let final = ["empty trash", "empty bin", "vider la corbeille", "permanently", "definitivement", "forever", "erase all", "erase disk", "factory", "wipe", "delete account", "delete my account", "close account", "supprimer le compte", "supprimer mon compte", "firewall", "coupe feu", "filevault", "gatekeeper", "password", "passwords", "mot de passe", "mots de passe", "passcode", "touch id", "lockdown", "find my"]
    static let guesses: Set<String> = ["submit", "submit answer", "submit guess", "submit word", "enter", "check", "check answer", "guess", "confirm move", "valider", "soumettre", "verifier", "entrer", "entree"]
    /// "Play", "win", "solve": the user wants the whole game played, guesses included.
    static func plays(_ r: Request) -> Bool {
        let want: Set<String> = ["play", "win", "beat", "defeat", "stockfish", "checkmate", "bats", "battre", "battez", "solve", "quiz", "puzzle", "game", "crossword", "wordle", "connections", "sudoku", "chess", "echecs", "joue", "jouer", "gagne", "gagner", "resous", "resoudre", "jeu", "partie"]
        // Something else is asked for as well, and that is no game: "buy tickets for the game", "win the auction".
        let other: Set<String> = ["buy", "purchase", "pay", "bid", "bet", "wager", "donate", "ticket", "tickets", "auction", "giveaway", "deadline", "form", "send", "apply", "register", "subscribe", "delete", "remove", "email", "acheter", "achete", "achetez", "payer", "paie", "paye", "parier", "parie", "miser", "encheres", "enchere", "concours", "formulaire", "commande", "commander", "reserve", "reserver", "envoie", "envoyer", "supprime", "supprimer", "inscris", "inscrire", "accord"]
        var asked = Request(id: r.id, text: GameScreen.withoutUrging(r.text), origin: r.origin, language: r.language, at: r.at); asked.before = r.before.map(GameScreen.withoutUrging)
        return said(asked, about: want.union(guesses), last: 1) { !$0.isDisjoint(with: want) && $0.isDisjoint(with: other) }
    }
    static func drafts(_ r: Request) -> Bool {
        let t = Set(Fold(r.text).tokens)
        return !t.isDisjoint(with: ["write", "draft", "compose", "prepare", "type", "ecris", "ecrire", "ecrivez", "redige", "rediger", "prepare", "preparer", "brouillon"])
            && t.isDisjoint(with: ["send", "sends", "reply", "respond", "forward", "envoie", "envoyer", "envoyez", "reponds", "repondre", "transfere", "transferer"])
    }
    /// "Read this page to me" asks for nothing else, so it never says yes to a risky button.
    static func onlyReads(_ r: Request) -> Bool {
        let t = Fold(r.text).tokens
        guard r.before.isEmpty, let first = t.first(where: { !["please", "can", "you", "could", "just", "s", "il", "te", "plait", "peux", "tu"].contains($0) }),
              ["read", "summarize", "summarise", "translate", "describe", "lis", "lire", "resume", "resumer", "traduis", "decris"].contains(first) else { return false }
        let acts: Set<String> = ["and", "then", "et", "puis", "ensuite", "press", "click", "tap", "open", "go", "start", "play", "accept", "appuie", "clique", "ouvre", "lance", "joue", "accepte"]
        return Set(t).isDisjoint(with: acts) && !verbs.values.contains { !$0.isDisjoint(with: Set(t)) }
    }
    static func mentions(_ c: RiskCategory, _ r: Request) -> Bool {
        if onlyReads(r) { return false }
        guard let want = verbs[c] else { return true }
        // "Write an email" names an email but asks for a draft. Only a word that means sending sends it.
        if c == .send, drafts(r) { return false }
        return said(r, about: want) { !$0.isDisjoint(with: want) }
    }
}
