import AppKit
import GlideKit
import ImageIO
import UniformTypeIdentifiers

/// The part of the loop that touches the Mac.
protocol WorldBody: AnyObject, Sendable {
    func place(of window: CGWindowID, pid: pid_t) -> CGRect?
    var front: pid_t? { get }
    func bringForward(_ a: AuthorizedAction) async throws -> ActionResult?
    func under(_ p: CGPoint, pid: pid_t, page: CGRect) -> ReflexUnder
    func focused(pid: pid_t, window: CGRect) -> ReflexUnder
    func stroke(_ p: [CGPoint], _ a: AuthorizedAction) async throws -> ActionResult
    func sink(pid: pid_t, window: CGWindowID, frame: CGRect) -> any WorldSink
    func keeper(pid: pid_t, window: CGWindowID, frame: CGRect, onGone: @escaping @Sendable () -> Void) -> (any KeyKeeping)?
    /// How often the user's own mouse has moved, and how often one of their keys or buttons went down. What Skyglide sends to an app is not counted by macOS.
    func hand() -> (moves: UInt32, presses: UInt32)
}
final class WorldMac: WorldBody, @unchecked Sendable {
    private let hands: AXHands, mac: ReflexMac, program: URL?
    init(_ h: AXHands, program p: URL?) { hands = h; mac = ReflexMac(h); program = p }
    var front: pid_t? { mac.front }
    func place(of w: CGWindowID, pid: pid_t) -> CGRect? { mac.place(of: w, pid: pid) }
    func bringForward(_ a: AuthorizedAction) async throws -> ActionResult? { try await hands.bringForward(a) }
    func under(_ p: CGPoint, pid: pid_t, page: CGRect) -> ReflexUnder { mac.under(p, pid: pid, page: page) }
    func focused(pid: pid_t, window: CGRect) -> ReflexUnder { mac.focused(pid: pid, window: window) }
    /// A drawing app follows the real pointer, so a line is drawn with it, the way every other drag is.
    func stroke(_ p: [CGPoint], _ a: AuthorizedAction) async throws -> ActionResult { await hands.still(10) ? try await hands.point(Pointing(.drag, p.map { .init(at: $0) }, what: "the pen"), p, a) : ActionResult(ok: false, summary: AXHands.userMoved, canUndo: false) }
    static func middle(_ f: CGRect) -> CGPoint { CGPoint(x: f.midX, y: f.midY) }
    func sink(pid: pid_t, window: CGWindowID, frame: CGRect) -> any WorldSink { MacWorldSink(pid: pid, window: window, middle: Self.middle(frame)) }
    func keeper(pid: pid_t, window: CGWindowID, frame: CGRect, onGone: @escaping @Sendable () -> Void) -> (any KeyKeeping)? { KeyKeeper(pid: pid, window: window, middle: Self.middle(frame), program: program, onGone: onGone) }
    func hand() -> (moves: UInt32, presses: UInt32) {
        func n(_ t: CGEventType) -> UInt32 { CGEventSource.counterForEventType(.hidSystemState, eventType: t) }
        return (n(.mouseMoved) &+ n(.leftMouseDragged) &+ n(.rightMouseDragged), n(.keyDown) &+ n(.leftMouseDown) &+ n(.rightMouseDown))
    }
}

/// What the game answered in its chat, in English or French.
enum WorldChat {
    /// Letters that look alike in the blocky font fall together.
    static func bones(_ s: String) -> String { String(s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased().compactMap { c in c.isLetter || c.isNumber ? ["i": "l", "1": "l", "j": "l", "t": "l", "0": "o", "5": "s", "8": "b"][c] ?? c : nil }) }
    private static let no = ["incomplete command", "below for error", "incorrect argument", "unknown block", "not loaded", "out of this world", "too many blocks", "outside the allowed", "commande inconnue", "erreur ci-dessous", "argument incorrect", "bloc inconnu", "pas chargee", "trop de blocs", "[HERE]", "[ICI]"].map(bones)
    private static let yes = ["the game time is", "le temps de jeu est de"].map(bones)
    static func errors(_ l: [String]) -> Int { l.filter { t in let b = bones(t); return no.contains { near(b, $0) } }.count }
    /// Whether the words are in there, with one wrong letter in six. The small blocky font is read with mistakes.
    static func near(_ text: String, _ words: String) -> Bool {
        let t = Array(text), w = Array(words), most = w.count < 9 ? 0 : w.count / 6; guard !w.isEmpty, t.count + most >= w.count else { return false }
        var row = Array(0...w.count)      // it may begin anywhere
        for c in t { var last = row[0]; for i in 1...w.count { let x = min(row[i] + 1, row[i - 1] + 1, last + (w[i - 1] == c ? 0 : 1)); last = row[i]; row[i] = x }; if row[w.count] <= most { return true } }
        return false
    }
    static func works(_ l: [String]) -> Bool { let b = bones(l.joined(separator: " ")); return yes.contains { near(b, $0) } }
    static func pauses(_ l: [String]) -> Bool { let b = l.map(bones); return ["Back to Game", "Reprendre la partie"].map(bones).contains { n in b.contains { $0.contains(n) } } }
    static func died(_ l: [String]) -> Bool { let b = l.map(bones); return ["You Died", "Vous êtes mort"].map(bones).contains { n in b.contains { $0.contains(n) } } }
}

/// Runs a plan in one window: a slow eye that thinks, and a fast loop that moves, stops and lets go.
public final class WorldRunner: Worlds, @unchecked Sendable {
    typealias Reader = @Sendable (AppRef, CGRect, CGRect) async -> [String]?
    private let ax: any Surveying, gate: any WorldGate, stop: StopSignal, camera: any ReflexSource, still: any Camera, body: any WorldBody, scout: (any WorldScout)?
    private let mayPicture: @Sendable (Snapshot) -> Bool, windows: @Sendable (pid_t) -> [WindowCamera.Place], read: Reader
    private let lock = NSLock(); private var now: HeldKeys?
    /// Seconds between two looks at what the app says about itself.
    var lookEvery = 1.0
    /// What the last run ended with, for tests: angles and gains that were measured in the picture.
    private(set) var gain = 0.0
    /// Degrees for one count of the mouse in Minecraft, whose wide views would fool the picture. Nil when its settings are not there.
    var mouse: @Sendable () -> Double? = { nil }
    /// The game's own sum: a cube of its slider, times eight, times 0.15.
    static func degrees(_ options: String) -> Double? {
        guard let l = options.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("mouseSensitivity:") }), let s = Double(l.dropFirst(17)), (0...1).contains(s) else { return nil }
        let d = s * 0.6 + 0.2; return d * d * d * 8 * 0.15
    }

    /// - Parameters:
    ///   - program: this app's own binary, whose main begins with `KeyKeeper.serve()`.
    ///   - mayPicture: no in private mode and for blocked apps and sites.
    public convenience init(eyes: AXEyes, hands: AXHands, gate: any WorldGate, stop: StopSignal, scout: (any WorldScout)?, program: URL? = Bundle.main.executableURL, mayPicture: @escaping @Sendable (Snapshot) -> Bool) {
        let still = WindowCamera()
        self.init(ax: eyes, gate: gate, stop: stop, camera: ReflexCamera(), still: still, body: WorldMac(hands, program: program), scout: scout, mayPicture: mayPicture,
                  read: { app, frame, part in guard let p = await still.take(pid: app.pid, frame: frame) else { return nil }; return await PictureReader.read(p, area: part)?.map(\.label) })
        mouse = { (try? String(contentsOf: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/minecraft/options.txt"), encoding: .utf8)).flatMap(Self.degrees) }
    }
    init(ax: any Surveying, gate: any WorldGate, stop: StopSignal, camera: any ReflexSource, still: any Camera, body: any WorldBody, scout: (any WorldScout)?, mayPicture: @escaping @Sendable (Snapshot) -> Bool, windows: @escaping @Sendable (pid_t) -> [WindowCamera.Place] = { WindowCamera.windows(of: $0) }, read: @escaping Reader) {
        self.ax = ax; self.gate = gate; self.stop = stop; self.camera = camera; self.still = still; self.body = body; self.scout = scout; self.mayPicture = mayPicture; self.windows = windows; self.read = read
        // On the very thread that stopped, so nothing waits for a task to be scheduled.
        stop.onStop { [weak self] in self.map { s in s.lock.withLock { s.now }?.close(.stopped) } }
    }

    private func scene(_ app: AppRef, _ l: Language) async -> Result<(Snapshot, WindowCamera.Place, CGRect?), WorldProblem> {
        func no(_ e: String, _ f: String) -> Result<(Snapshot, WindowCamera.Place, CGRect?), WorldProblem> { .failure(WorldProblem(l == .fr ? f : e)) }
        guard let (s, v) = try? await ax.surveyed(at: app), let v else { return no("The window cannot be read.", "La fenêtre est illisible.") }
        if v.holdsSecret { return no("There is a password field in this window.", "Il y a un champ de mot de passe dans cette fenêtre.") }
        guard mayPicture(s) else { return no("A picture of this window is not allowed.", "Une image de cette fenêtre n’est pas permise.") }
        guard still.isAllowed else { return no("This needs the Screen Recording permission, which is off.", "Il manque l’autorisation Enregistrement de l’écran.") }
        guard let w = windows(app.pid).first(where: { WindowCamera.isSame($0.bounds, v.window) }), w.bounds.width > 200, w.bounds.height > 150 else { return no("The window is not on the screen.", "La fenêtre n’est pas à l’écran.") }
        // Of a window with a web page only the page is the game.
        let page = v.area.map { $0.intersection(w.bounds) }.flatMap { !$0.isNull && $0.width > 200 && $0.height > 150 ? $0 : nil }
        return .success((s, w, s.address.isEmpty ? nil : page))
    }

    // MARK: Running
    public func run(_ plan: WorldPlan, app: AppRef, snapshot: Snapshot, request: Request, live: @escaping @Sendable () -> Bool, show: @escaping @Sendable (Int) async -> Bool) async -> WorldReport {
        let l = request.language, fr = l == .fr; @Sendable func say(_ e: String, _ f: String) -> String { fr ? f : e }
        func over(_ w: String) -> WorldReport { var r = WorldReport(stop.isStopped || !live() ? .stopped : .refused(w)); r.of = plan.steps.count; return r }
        guard live(), !stop.isStopped else { return over("") }
        do { try plan.check() } catch { return over((error as? WorldProblem)?.text ?? "") }
        let first: (Snapshot, WindowCamera.Place, CGRect?)
        switch await scene(app, l) { case .failure(let p): return over(p.text); case .success(let s): first = s }
        let bounds = first.1.bounds, window = first.1.id, pass: WorldPass
        switch await gate.begin(plan, app: app, snapshot: first.0, window: window, request: request) { case .failure(let p): return over(p.text); case .success(let p): pass = p }
        let trip = Trip(self, plan, pass, app, bounds, first.2, window, l, live)
        var r = await trip.go(show); await camera.stop(); r.of = plan.steps.count
        gate.end(pass, r.line()); if trip.gain != 0 { gain = trip.gain }
        return r
    }

    /// One run. Everything that may press lives in here and ends with it.
    private final class Trip: @unchecked Sendable {
        let me: WorldRunner, plan: WorldPlan, pass: WorldPass, app: AppRef, bounds: CGRect, window: CGWindowID, l: Language, live: @Sendable () -> Bool
        /// The part of the window that is the game, and whether it is a web page.
        let page: CGRect, isPage: Bool
        var held: HeldKeys!, eye: WorldEye!, report = WorldReport(.done), done = 0, gain = 0.0, reaction: [Double] = []
        private let rl = NSLock()
        init(_ m: WorldRunner, _ p: WorldPlan, _ s: WorldPass, _ a: AppRef, _ b: CGRect, _ area: CGRect?, _ w: CGWindowID, _ l: Language, _ live: @escaping @Sendable () -> Bool) { page = area ?? b; isPage = area != nil; me = m; plan = p; pass = s; app = a; bounds = b; window = w; self.l = l; self.live = live }
        func say(_ e: String, _ f: String) -> String { l == .fr ? f : e }

        func go(_ show: @escaping @Sendable (Int) async -> Bool) async -> WorldReport {
            let began = reflexNow(), body = me.body
            func out(_ e: WorldReport.End) -> WorldReport { report.end = me.stop.isStopped || !live() ? .stopped : e; report.steps = done; report.seconds = (reflexNow() - began) / 1000; report.looks = self.eye?.looks ?? 0; report.reaction = rl.withLock { reaction }; return report }
            guard await show(0) else { return out(.refused(say("The sign that Skyglide is acting could not be shown.", "Le signe que Skyglide agit n’a pas pu s’afficher."))) }
            switch me.gate.leave(for: -1, under: [], isSecret: false, pass) {
            case .failure(let p): return out(.refused(p.text))
            case .success(let a): do { if let bad = try await body.bringForward(a) { return out(.refused(bad.summary)) } } catch { return out(.refused(say("The app did not come to the front.", "L’app n’est pas passée devant."))) }
            }
            guard live(), !me.stop.isStopped else { return out(.stopped) }
            // The keeper first. Without one nothing is ever held.
            let gone = Later(), keeper = plan.moves || !plan.draws ? body.keeper(pid: app.pid, window: window, frame: page, onGone: { gone.call() }) : nil
            if plan.moves || !plan.draws, keeper == nil { return out(.refused(say("The safety helper that lets keys go did not start, so nothing was pressed.", "L’assistant qui relâche les touches n’a pas démarré, donc rien n’a été pressé."))) }
            held = HeldKeys(body.sink(pid: app.pid, window: window, frame: page), keeper: keeper); let held = self.held!
            gone.f = { [weak self] in held.close(.lost(self?.say("The safety helper stopped.", "L’assistant de sécurité s’est arrêté.") ?? "")) }
            me.lock.withLock { me.now = held }
            defer { held.close(.done); me.lock.withLock { if me.now === held { me.now = nil } }; keeper?.finish() }
            if me.stop.isStopped { held.close(.stopped) }
            // The hand that just pressed Allow may still be moving away. That is no sign that the user wants the game back.
            var seen = body.hand().moves, quiet = reflexNow(); let patience = quiet + 2_000
            while held.end == nil, case let t = reflexNow(), t < patience, t - quiet < 150 { await pause(0.01); let m = body.hand().moves; if m != seen { seen = m; quiet = reflexNow() }; if me.stop.isStopped || !live() { held.close(.stopped) } }
            let guardian = watch(began); defer { guardian.cancel() }

            eye = WorldEye(hud: pass.place == .own) { [weak self] what, at in
                guard let self else { return }
                let first = held.first(.danger(what == "lava" ? self.say("There is lava or fire right ahead, so I stopped.", "Il y a de la lave ou du feu juste devant, donc je me suis arrêté.") : self.say("You are losing health, so I stopped.", "Vous perdez de la vie, donc je me suis arrêté.")))
                if first { self.rl.withLock { self.reaction.append(held.closedAt - at) } }
            }
            let eye = self.eye!, camera = me.camera, part = page == bounds ? nil : CGRect(x: (page.minX - bounds.minX) / bounds.width, y: (page.minY - bounds.minY) / bounds.height, width: page.width / bounds.width, height: page.height / bounds.height); defer { eye.close() }      // the camera goes off after this, before the next run can turn it on
            if plan.moves {
                let ok = await camera.start(pid: app.pid, window: window, frame: bounds, onFrame: { f in eye.take(part.map { f.cut(f.box($0)) } ?? f) }, onEnd: { [weak self] in held.close(.lost(self?.say("The picture of the window ended.", "L’image de la fenêtre s’est arrêtée.") ?? "")) })
                guard ok else { return out(held.end ?? .refused(say("The window cannot be watched.", "La fenêtre ne peut pas être surveillée."))) }
                let until = reflexNow() + 2500; while eye.newest == nil, held.end == nil, reflexNow() < until { try? await Task.sleep(nanoseconds: 5_000_000) }
                guard eye.newest != nil || held.end != nil else { return out(.lost(say("No picture of the window came.", "Aucune image de la fenêtre n’est arrivée."))) }
            }
            let side = Task(priority: .utility) { [weak self] in await self?.beside() }; defer { side.cancel() }
            // The card may have been open for a minute. What is there now has to be what was allowed.
            switch await me.scene(app, l) { case .failure(let p): held.close(.lost(p.text)); case .success(let s): if let why = me.gate.still(s.0, pass) { held.close(.lost(why)) } }
            if pass.place.isMinecraft, held.end == nil, let t = await me.read(app, bounds, CGRect(x: 0.2, y: 0.1, width: 0.6, height: 0.8)) {
                if WorldChat.died(t) { return out(.refused(say("You died in the game. Press Respawn first.", "Vous êtes mort dans le jeu. Appuyez d’abord sur Réapparaître."))) }
                if WorldChat.pauses(t) { await tap(.escape); await pause(0.25) }      // the game pauses itself when another app was in front
            }
            var i = 0
            while i < plan.steps.count, held.end == nil {
                let s = plan.steps[i]; _ = await show(i)
                if case .command = s { let n = plan.steps[i...].prefix { if case .command = $0 { return true }; return false }.count; await commands(i..<i + n); i += n; continue }
                await step(i, s); if held.end == nil { done += 1 }; i += 1
            }
            held.releaseAll()
            return out(held.end ?? .done)
        }
        /// A box for the one call that may come before what it needs exists.
        private final class Later: @unchecked Sendable { let l = NSLock(); private var g: (() -> Void)?, early = false
            var f: (() -> Void)? { get { nil } set { if l.withLock({ g = newValue; return early }) { newValue?() } } }
            func call() { l.withLock { early = true; return g }?() } }

        /// A hundred times a second, on a thread of its own: the user's hand, the app in front, the place of the window, the time. It waits for nobody.
        private func watch(_ began: Double) -> DispatchSourceTimer {
            let t = DispatchSource.makeTimerSource(flags: .strict, queue: DispatchQueue(label: "glide.world.watch", qos: .userInteractive)), body = me.body, held = self.held!, start = body.hand(), stop = me.stop
            var moves: [(Double, UInt32)] = [(reflexNow(), start.moves)], n = 0; let most = min(WorldPlan.mostSeconds, plan.seconds * 2 + 30) * 1000, draws = plan.draws && !plan.moves
            t.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(1))
            t.setEventHandler { [weak self] in
                guard let self, held.end == nil else { return }
                let now = reflexNow(); n += 1; if n % 4 == 0 { self.keep?.beat() }
                if stop.isStopped || !self.live() { return held.close(.stopped) }
                if now - began > most { return held.close(.time) }
                // A pen uses the real mouse and looks out for the hand by itself.
                if !draws {
                    let h = body.hand(); moves.append((now, h.moves)); moves.removeAll { now - $0.0 > 400 }
                    if h.presses != start.presses || h.moves &- (moves.first?.1 ?? h.moves) >= 3 { return held.close(.hand) }
                }
                if n % 2 == 0 {
                    if let f = body.front, f != self.app.pid { return held.close(.lost(self.say("Another app came to the front.", "Une autre app est passée devant."))) }
                    guard let p = body.place(of: self.window, pid: self.app.pid) else { return held.close(.lost(self.say("The window is gone.", "La fenêtre a disparu."))) }
                    if !WindowCamera.isSame(p, self.bounds) { return held.close(.lost(self.say("The window moved.", "La fenêtre a bougé."))) }
                }
            }
            t.resume(); return t
        }
        var keep: (any KeyKeeping)? { held?.keeping }
        /// About once a second: still the same world, and still one where this is fine.
        private func beside() async {
            while held.end == nil, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(me.lookEvery * 1e9)); guard held.end == nil, !Task.isCancelled else { return }
                switch await me.scene(app, l) {
                case .failure(let p): held.close(.lost(p.text))
                case .success(let s): if let why = me.gate.still(s.0, pass) { held.close(.lost(why)) }
                }
            }
        }

        // MARK: Steps
        /// Ends early when everything was let go.
        private func pause(_ s: Double) async { let until = reflexNow() + s * 1000; while held.end == nil, case let left = until - reflexNow(), left > 0 { try? await Task.sleep(nanoseconds: UInt64(min(left, 8) * 1e6)) } }
        private func tap(_ k: WorldKey, _ s: Double = 0.06) async { held.press(.key(k)); await pause(s); held.release(.key(k)) }
        private func step(_ i: Int, _ s: WorldPlan.Step) async {
            if case .draw(let p) = s { return await draw(i, p) }
            var secret = false, under: [ScreenElement] = []
            // A key goes where the cursor of the app is, and that may be a field.
            if case .element(let e, let hidden) = me.body.focused(pid: app.pid, window: bounds) { secret = hidden; under.append(e); if ["field", "textarea", "AXTextField", "AXTextArea"].contains(e.role) { return held.close(.refused(say("The cursor is in a text field.", "Le curseur est dans un champ de texte."))) } }
            // A click goes to the middle of the window. A game says nothing about what is there, an ordinary app does.
            switch s { case .press, .click, .place, .dig: under = []; if case .element(let e, let hidden) = me.body.under(WorldMac.middle(page), pid: app.pid, page: page) { under = [e]; secret = secret || hidden }; default: break }
            if case .failure(let p) = me.gate.leave(for: i, under: under, isSecret: secret, pass) { return held.close(.refused(p.text)) }
            eye.watches = true; defer { eye.watches = false }
            switch s {
            case .hold(let k, let t): for x in k { held.press(.key(x)) }; await walk(t, k.contains(.forward)); for x in k.reversed() { held.release(.key(x)) }
            case .tap(let k, let n): for _ in 0..<n where held.end == nil { await tap(k); await pause(0.09) }
            case .turn(let d): await turn(d, side: true)
            case .look(let d): await turn(d, side: false)
            case .press(let b, let t): held.press(.button(b)); await pause(t); held.release(.button(b))
            case .click(let b, let n): for _ in 0..<n where held.end == nil { held.press(.button(b)); await pause(0.06); held.release(.button(b)); await pause(0.09) }
            case .slot(let n): await tap(.slot(n))
            case .wait(let t): await pause(t)
            case .say(let t): eye.watches = false; await type(t)
            case .reach(let what, let t): await reach(what, t)
            case .aim(let p): await aim(p)
            case .place(let p): await aim(p); await work(.right, 0.07)
            case .dig(let p, let t): await aim(p); await work(.left, t)
            case .command, .draw: break
            case .build: held.close(.refused("build was not worked out"))
            }
            // From here on the view is another one, so places are places of the new view.
            switch s { case .hold, .tap, .turn, .look, .reach: base = nil; default: break }
        }
        /// Walks for a time. In front of a block it jumps once or twice, and then stands still instead of pushing on.
        private func walk(_ s: Double, _ ahead: Bool) async {
            let until = reflexNow() + s * 1000; var jumps = 0, tried = reflexNow()
            while held.end == nil, case let left = until - reflexNow(), left > 0 {
                await pause(min(0.05, left / 1000))
                if ahead, pass.place == .own, reflexNow() - tried > 600, eye.isStill(400) {
                    if jumps == 2 { return held.close(.notReached(say("Something is in the way.", "Quelque chose bloque le passage."))) }
                    jumps += 1; tried = reflexNow(); if !held.down.contains(.key(.jump)) { await tap(.jump, 0.2) }
                }
            }
        }

        // MARK: Turning
        /// One degree in the middle of the view, as a share of its width. Games show about 100 degrees across a wide window.
        static let degree = 0.0078
        private enum Way { case mouse, drag, arrows }
        /// Most games take the mouse as it is. Some web pages turn only while it is dragged, or with the arrow keys.
        private var way = Way.mouse, yaw = 0.0, pitch = 0.0, base: (look: WorldLook, yaw: Double, pitch: Double)?
        private func swing(_ counts: Int, side: Bool) async {
            if side { yaw += Double(counts) } else { pitch += Double(counts) }
            if way == .arrows {
                guard counts != 0 else { return }; let k = WorldInput.key(WorldKey(side ? (counts > 0 ? "right" : "left") : counts > 0 ? "up" : "down")!)
                held.press(k); await pause(Double(abs(counts)) / 1000); held.release(k); return
            }
            let pulls = way == .drag && counts != 0
            // A pull begins with the button going down, so it is a click for whatever lies there.
            if pulls, !free(WorldPass.pulling) { return held.close(.refused(say("A button of the page lies in the middle, so the view is not pulled round there.", "Un bouton de la page se trouve au milieu, donc la vue n’est pas tournée à cet endroit."))) }
            if pulls { held.press(.button(.left)); await pause(0.02) }
            var left = counts
            while left != 0, held.end == nil { let n = max(-40, min(40, left)), x = side ? n : 0, y = side ? 0 : -n; guard pulls ? held.drag(x, y) : held.turn(x, y) else { return }; left -= n; await pause(0.008) }
            if pulls { await pause(0.02); held.release(.button(.left)) }
        }
        /// Until the picture shows what the mouse did. A game that does not turn sends no new picture, so this ends by itself.
        private func settle() async { let t = reflexNow(); await pause(0.12); while held.end == nil, reflexNow() - t < 600, eye.newest.map({ $0.look.at < t + 80 }) ?? true { await pause(0.01) } }
        /// How far the view goes for one count of the mouse is a setting of every game, so it is measured in the picture first.
        private func learn() async -> Bool {
            if gain != 0 { return true }
            func measure(_ all: [Int]) async -> Bool {
                for n in all {
                    let a = eye.travel; await swing(n, side: true); await settle(); let d = a - eye.travel
                    await swing(-n, side: true); await settle()
                    if isPage ? abs(d) > 0.015 : d > 0.015 { gain = d / Double(n); return true }; if held.end != nil { return false }
                }
                return false
            }
            if await measure(isPage ? [60] : [40, 120]) { return true }
            if isPage, held.end == nil {
                // A page gets the mouse only after a click in it.
                if await point(), await measure([40, 120]) { return true }
                for (w, n) in [(Way.drag, [60, 160]), (.arrows, [160, 400])] where held.end == nil && (w != .drag || free(WorldPass.pulling)) { way = w; if await measure(n) { return true } }
                if held.end != nil { return false }
            }
            held.close(.refused(say("The view did not turn. This game may not listen to Skyglide’s mouse, or a menu is open.", "La vue n’a pas tourné. Ce jeu n’écoute peut-être pas la souris de Skyglide, ou un menu est ouvert."))); return false
        }
        private func turn(_ d: Double, side: Bool) async { guard await learn() else { return }; let exact = pass.place == .own ? me.mouse() : nil; await swing(Int((exact.map { d / $0 } ?? d * Self.degree / gain).rounded()), side: side); await settle() }

        /// Whether the button may go down in the middle now: asked of the page, then of the gate.
        private func free(_ i: Int) -> Bool {
            var under: [ScreenElement] = [], secret = false
            switch me.body.under(WorldMac.middle(page), pid: app.pid, page: page) { case .nothing: break; case .element(let e, let s): under = [e]; secret = s; case .silent: return false }
            if case .success = me.gate.leave(for: i, under: under, isSecret: secret, pass) { return true }; return false
        }
        /// One click in the middle of the page, where no button may be.
        private func point() async -> Bool {
            guard free(WorldPass.pointing) else { return false }
            held.press(.button(.left)); await pause(0.05); held.release(.button(.left)); await pause(0.35); return held.end == nil
        }

        // MARK: Aiming
        /// How far the picture lies behind the window, in widths of it, for a view of about 100 degrees. Off by a little, it is put right by looking.
        static let depth = degree * 180 / .pi
        /// Turns until that place of the picture is in the middle. The turn is worked out first, then what is still missing is measured in the picture.
        private func aim(_ p: CGPoint) async {
            guard await learn() else { return }
            if base == nil { guard let l = eye.newest?.look else { return held.close(.lost(say("No picture of the window came.", "Aucune image de la fenêtre n’est arrivée."))) }; base = (l, yaw, pitch) }
            let b = base!, high = page.height / page.width, x = p.x - 0.5, y = (0.5 - p.y) * high, one = gain / Self.depth      // the angle of one count
            await swing(Int((b.yaw + atan2(x, Self.depth) / one - yaw).rounded()), side: true); await swing(Int((b.pitch + atan2(y, hypot(Self.depth, x)) / one - pitch).rounded()), side: false); await settle()
            var t = WorldTrack(b.look, at: p)
            for _ in 0..<3 where held.end == nil {
                guard let l = eye.newest?.look else { return }
                t.expect(CGPoint(x: 0.5, y: 0.5)); t.follow(l, moved: 0, reach: 20, tall: 13); let dx = t.at.x - 0.5, dy = (0.5 - t.at.y) * high
                guard t.sure > 0.6, abs(dx) > 0.009 || abs(dy) > 0.009 else { return }
                await swing(Int((dx / gain).rounded()), side: true); await swing(Int((dy / gain).rounded()), side: false); await settle()
            }
        }
        /// Presses in the middle and looks whether anything there is different afterwards.
        private func work(_ b: WorldButton, _ s: Double) async {
            guard held.end == nil else { return }; let before = eye.newest?.look
            // The step was allowed before the view turned. In a page something may have come to lie in the middle since.
            if isPage, !free(WorldPass.pulling) { return held.close(.refused(say("A button of the page lies in the middle.", "Un bouton de la page se trouve au milieu."))) }
            held.press(.button(b)); await pause(s); held.release(.button(b)); await settle(); report.tried += 1
            if let before, let now = eye.newest?.look, WorldLook.differAtMiddle(before, now) > 5 { report.changed += 1 }
        }

        // MARK: Walking up to something
        /// The model says where it is about once a second. In between the thing is followed in the picture, the head is kept on it, and the feet only go as far as the last answer allows.
        private func reach(_ what: String, _ s: Double) async {
            guard let scout = me.scout else { return held.close(.refused(say("The model for pictures is not there.", "Le modèle pour les images n’est pas là."))) }
            guard await learn() else { return }; defer { base = nil }
            let until = reflexNow() + s * 1000, box = Answer(); var track: WorldTrack?, seenAt = 0.0, travel = 0.0, go = 0.0, blind = 0, range = WorldAdvice.Range.far, jumps = 0, tried = 0.0, asked: (WorldLook, Double, Double)?, turned = 0, walked = 0.0, before = reflexNow()
            defer { held.release(.key(.forward)); held.release(.key(.jump)) }
            while held.end == nil {
                let now = reflexNow(); if held.down.contains(.key(.forward)) { walked += now - before }; before = now
                if now > until { return held.close(.notReached(say("I did not reach it in time.", "Je n’y suis pas arrivé à temps."))) }
                if asked == nil, let (f, look) = eye.newest, let p = Self.sight(f, app) { asked = (look, eye.travel, walked); Task { box.put(await scout.see(what, p)) } }
                if let a = box.take(), let q = asked {
                    asked = nil
                    switch a {
                    case .none: blind += 1; track = nil; if blind >= 3 { return held.close(.notReached(say("I cannot see it.", "Je ne le vois pas."))) }
                    case .there?: held.release(.key(.forward)); return
                    case .danger?: return held.close(.danger(say("It looked dangerous ahead, so I stopped.", "Ça avait l’air dangereux devant, donc je me suis arrêté.")))
                    case .turn(let d)?: track = nil; turned += 1; held.release(.key(.forward)); if turned > 9 { return held.close(.notReached(say("I looked all around and did not find it.", "J’ai regardé tout autour sans le trouver."))) }; await turn(d, side: true)
                    case .at(let p, let r)?: blind = 0; turned = 0; var t = WorldTrack(q.0, at: p); if let l = eye.newest?.look { t.follow(l, moved: eye.travel - q.1, reach: 14); seenAt = l.at }; travel = eye.travel; track = t; range = r; go = walked + r.seconds * 1000 - (walked - q.2)      // steps taken while the model was thinking count too
                    }
                }
                if var t = track, let l = eye.newest?.look, l.at > seenAt {
                    let v = eye.travel; t.follow(l, moved: v - travel); travel = v; seenAt = l.at; track = t
                    let off = t.at.x - 0.5; if abs(off) > 0.02 { let n = Int(max(-90, min(90, off / gain * 0.4))); if way == .mouse { _ = held.turn(n, 0) } else { await swing(n, side: true) } }
                }
                if let t = track, abs(t.at.x - 0.5) < 0.18, walked < go { if held.press(.key(.forward)), tried == 0 { tried = now } } else { held.release(.key(.forward)); tried = 0 }
                if jumps > 0, now - tried > 2_000, !eye.isStill(400) { jumps = 0 }      // it got over it
                if tried > 0, now - tried > 600, eye.isStill(400) {
                    if jumps >= 2 { held.release(.key(.forward)); if range == .near { return }; return held.close(.notReached(say("Something is in the way.", "Quelque chose bloque le passage."))) }
                    jumps += 1; tried = now; await tap(.jump, 0.2)
                }
                await pause(0.02)
            }
        }
        private final class Answer: @unchecked Sendable { let l = NSLock(); var a: WorldAdvice??; func put(_ v: WorldAdvice?) { l.withLock { a = .some(v) } }; func take() -> WorldAdvice?? { l.withLock { defer { a = nil }; return a } } }
        /// Small, so that it is sent and read quickly. It lives in memory only.
        static func sight(_ f: ReflexFrame, _ app: AppRef) -> Sight? {
            let w = min(640, f.width), h = f.height * w / f.width
            guard let i = f.image(.init(x0: 0, y0: 0, x1: f.width, y1: f.height)), let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
            c.interpolationQuality = .medium; c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)); let d = NSMutableData()
            guard let small = c.makeImage(), let to = CGImageDestinationCreateWithData(d, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(to, small, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary); return CGImageDestinationFinalize(to) ? Sight(id: 0, jpeg: d as Data, width: w, height: h, app: app) : nil
        }

        // MARK: Typing in the game
        private func type(_ t: String) async {
            held.releaseAll(); await tap(.chat, 0.03); await pause(0.14)      // the game opens its line on its next tick, a twentieth of a second at most
            guard held.type(t) else { return }; await pause(0.04); await tap(.enter, 0.03); await pause(0.1)
        }
        private func answers() async -> [String]? { await me.read(app, bounds, CGRect(x: 0, y: 0.45, width: 0.75, height: 0.55)) }
        /// Asks the time first. Only when the game answers are commands on, and only then the others follow. Its complaints are counted on the way.
        private func commands(_ r: Range<Int>) async {
            await type("/time query gametime"); await pause(0.35)
            guard held.end == nil else { return }
            guard let t = await answers(), WorldChat.works(t) else { return held.close(.refused(say("The game did not take a command. Commands have to be on: they are a choice when a world is made.", "Le jeu n’a pas pris la commande. Il faut que les commandes soient activées : c’est un choix à la création du monde."))) }
            var wrong = WorldChat.errors(t), k = 0
            for i in r where held.end == nil {
                guard case .command(let c) = plan.steps[i] else { continue }
                if case .failure(let p) = me.gate.leave(for: i, under: [], isSecret: false, pass) { return held.close(.refused(p.text)) }
                await type(c); guard held.end == nil else { return }; done += 1; k += 1
                // Clearing plants is not worth stopping for: an older game does not know every name.
                let easy = c.contains(" replace "), last = i == r.upperBound - 1, turns: Bool = if i + 1 < r.upperBound, case .command(let n) = plan.steps[i + 1] { easy != n.contains(" replace ") } else { false }
                guard last || turns || k % 4 == 0 else { continue }
                await pause(0.25); guard let t = await answers() else { continue }
                let n = WorldChat.errors(t); if n > wrong, !easy { return held.close(.refused(say("The game refused a command, so I stopped there.", "Le jeu a refusé une commande, donc je me suis arrêté là."))) }; wrong = n
            }
        }

        // MARK: Drawing
        private func draw(_ i: Int, _ p: [CGPoint]) async {
            let at = p.map { CGPoint(x: page.minX + $0.x * page.width, y: page.minY + $0.y * page.height) }; var under: [ScreenElement] = [], secret = false
            for q in [at[0], at[at.count - 1]] {
                switch me.body.under(q, pid: app.pid, page: bounds) { case .nothing: break; case .element(let e, let s): under.append(e); secret = secret || s; case .silent: return held.close(.refused(say("The app does not say what is there.", "L’app ne dit pas ce qu’il y a là."))) }
            }
            switch me.gate.leave(for: i, under: under, isSecret: secret, pass) {
            case .failure(let p): held.close(.refused(p.text))
            case .success(let a):
                do { let r = try await me.body.stroke(at, a); if !r.ok { held.close(r.summary == AXHands.userMoved ? .hand : .refused(r.summary)) } } catch GlideError.stopped { held.close(.stopped) } catch { held.close(.refused(say("The line could not be drawn.", "Le trait n’a pas pu être dessiné."))) }
            }
        }
    }
}
