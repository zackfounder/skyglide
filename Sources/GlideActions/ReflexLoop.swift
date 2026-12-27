import AppKit
import ApplicationServices
import GlideKit

/// What an app itself says about one place or about the cursor.
enum ReflexUnder: Sendable { case nothing, element(ScreenElement, secret: Bool)
    /// The app gave no answer in time. Not a yes: the press waits for the next look.
    case silent
}
/// The part of the loop that touches the Mac.
protocol ReflexBody: AnyObject, Sendable {
    func place(of window: CGWindowID, pid: pid_t) -> CGRect?
    func under(_ p: CGPoint, pid: pid_t, page: CGRect) -> ReflexUnder
    func focused(pid: pid_t, window: CGRect) -> ReflexUnder
    var front: pid_t? { get }
    /// - Parameter behind: to the window where it lies, without the pointer. Otherwise with the real pointer and the app in front.
    func press(_ a: AuthorizedAction, window: CGWindowID, behind: Bool) async throws -> ActionResult
    func bringForward(_ a: AuthorizedAction) async throws -> ActionResult?
    /// One of many clicks in an app that is in front: back as soon as the button is down.
    func tap(_ a: AuthorizedAction) async throws -> ActionResult
    /// The key stays down that long, for a paddle that glides while it is held.
    func hold(_ a: AuthorizedAction, seconds: Double) async throws -> ActionResult
    /// Puts the real pointer there and leaves it there. `last` is where it was put before: found elsewhere, the user has taken it.
    func lead(_ a: AuthorizedAction, to p: CGPoint, last: CGPoint?) async throws -> ActionResult
    /// What sends keys that stay down, and the one outside this process that lets them go. Nil where nothing may be held.
    func holder(pid: pid_t, window: CGWindowID, frame: CGRect, onGone: @escaping @Sendable () -> Void) -> (any WorldSink, any KeyKeeping)?
}
extension ReflexBody {
    func holder(pid: pid_t, window: CGWindowID, frame: CGRect, onGone: @escaping @Sendable () -> Void) -> (any WorldSink, any KeyKeeping)? { nil }
    func hold(_ a: AuthorizedAction, seconds: Double) async throws -> ActionResult { try await press(a, window: 0, behind: false) }
    func tap(_ a: AuthorizedAction) async throws -> ActionResult { try await press(a, window: 0, behind: false) }
}

final class ReflexMac: ReflexBody, @unchecked Sendable {
    private let hands: AXHands
    init(_ h: AXHands) { hands = h }
    var front: pid_t? { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    func place(of window: CGWindowID, pid: pid_t) -> CGRect? {
        guard let w = (CGWindowListCopyWindowInfo([.optionIncludingWindow], window) as? [[String: Any]])?.first, (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
              (w[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue == true, let b = w[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: b)
    }
    /// An app that hangs may not hold up Stop.
    private static func quick(_ pid: pid_t) -> AXUIElement { let e = AX.app(pid); AXUIElementSetMessagingTimeout(e, 0.08); return e }
    private static func told(_ e: AXUIElement, page: CGRect) -> ReflexUnder {
        AXUIElementSetMessagingTimeout(e, 0.08)
        guard let r = RawElement(e) else { return .silent }
        let own = r.label(); if r.isSecure(label: own) { return .element(ScreenElement(id: 0, role: "field", label: ""), secret: true) }
        // A canvas, a page or a large box names the whole game, not this place.
        if ["AXWebArea", "AXCanvas", "AXImage", "AXGroup", "AXScrollArea", "AXWindow", "AXUnknown", "AXLayoutArea", "AXSplitGroup"].contains(r.role), Survey.share(r.frame ?? .infinite, of: page) > 0.2 || r.role == "AXWindow" || r.role == "AXWebArea" { return .nothing }
        var role = Role.short[r.role] ?? r.role, label = own; let value = r.role == "AXStaticText" ? AX.text(r.value) : nil
        // A word inside a button is hit before the button.
        var up = AX.element(e, kAXParentAttribute), hops = 0
        while let p = up, hops < 3, let q = RawElement(p) {
            if ["AXButton", "AXLink", "AXMenuItem", "AXMenuButton", "AXPopUpButton"].contains(q.role) { role = Role.short[q.role] ?? q.role; label = [q.label(), label].filter { !$0.isEmpty }.joined(separator: " "); break }
            up = AX.element(p, kAXParentAttribute); hops += 1
        }
        return .element(ScreenElement(id: 0, role: role, label: label, value: value, frame: r.frame), secret: false)
    }
    func under(_ p: CGPoint, pid: pid_t, page: CGRect) -> ReflexUnder {
        var e: AXUIElement?
        switch AXUIElementCopyElementAtPosition(Self.quick(pid), Float(p.x), Float(p.y), &e) {
        case .success: return e.map { Self.told($0, page: page) } ?? .nothing
        case .noValue: return .nothing
        default: return .silent
        }
    }
    func focused(pid: pid_t, window: CGRect) -> ReflexUnder {
        let app = Self.quick(pid)
        // Keys go to the app's own front window. That has to be this one.
        guard let w = AX.element(app, kAXFocusedWindowAttribute), let f = AX.frame(w), WindowCamera.isSame(f, window) else { return .silent }
        var v: CFTypeRef?
        switch AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &v) {
        case .success: return AX.asElement(v).map { Self.told($0, page: window) } ?? .nothing
        case .noValue: return .nothing
        default: return .silent
        }
    }
    func press(_ a: AuthorizedAction, window: CGWindowID, behind: Bool) async throws -> ActionResult {
        if case .point(let t) = a.action { return try await hands.point(t, t.path.map(\.at), a) }
        if case .drag(let p, let q, _) = a.action, p == q { return behind ? try await hands.clickBehind(p, window: window, a) : try await hands.click(p, "the target", a) }
        return try await hands.perform(a)
    }
    func bringForward(_ a: AuthorizedAction) async throws -> ActionResult? { try await hands.bringForward(a) }
    func holder(pid: pid_t, window: CGWindowID, frame: CGRect, onGone: @escaping @Sendable () -> Void) -> (any WorldSink, any KeyKeeping)? {
        let m = CGPoint(x: frame.midX, y: frame.midY)
        return KeyKeeper(pid: pid, window: window, middle: m, onGone: onGone).map { (MacWorldSink(pid: pid, window: window, middle: m), $0) }
    }
    func hold(_ a: AuthorizedAction, seconds: Double) async throws -> ActionResult { try await hands.hold(a, seconds: seconds) }
    func tap(_ a: AuthorizedAction) async throws -> ActionResult { try await hands.tap(a) }
    func lead(_ a: AuthorizedAction, to p: CGPoint, last: CGPoint?) async throws -> ActionResult { try await hands.lead(to: p, last: last, a) }
}

/// Holds the newest frame only. Nothing waits in line, so what is looked at is never older than it has to be.
final class ReflexBox: @unchecked Sendable {
    private let lock = NSLock(); private var frame: ReflexFrame?, closed = false, waiter: CheckedContinuation<Void, Never>?, turn = 0, n = 0
    var count: Int { lock.withLock { n } }
    func put(_ f: ReflexFrame) { wake { self.frame = f; self.n += 1 } }
    func close() { wake { self.closed = true; self.frame = nil } }
    private func wake(_ f: () -> Void) { lock.withLock { f(); defer { waiter = nil }; return waiter }?.resume() }
    func take() -> ReflexFrame? { lock.withLock { defer { frame = nil }; return frame } }
    /// The next frame, or nil after that many milliseconds or once closed.
    func next(within ms: Double) async -> ReflexFrame? {
        let mine = lock.withLock { turn += 1; return turn }
        if ms > 0 { await withCheckedContinuation { c in
            let now = lock.withLock { () -> Bool in if frame != nil || closed { return true }; waiter = c; return false }
            if now { c.resume(); return }
            DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + ms / 1000) { [weak self] in
                guard let self else { return }
                self.lock.withLock { () -> CheckedContinuation<Void, Never>? in guard self.turn == mine else { return nil }; defer { self.waiter = nil }; return self.waiter }?.resume()
            }
        } }
        return take()
    }
}

/// The fast loop: newest frame, rules, gate, press. No model, no network. Frames are looked at and forgotten.
public final class ReflexRunner: Reflexes, GameEyes, Listening, @unchecked Sendable {
    let ax: any Surveying, still: any Camera
    private let gate: any ReflexGate, stop: StopSignal, camera: any ReflexSource, body: any ReflexBody
    private let sight: @Sendable () -> any Perception, read: LocalPerception.Reader
    let mayPicture: @Sendable (Snapshot) -> Bool, windows: @Sendable (pid_t) -> [WindowCamera.Place]
    private let lock = NSLock(); private var box: ReflexBox?, lastScene: (at: Double, address: String, window: String, pid: pid_t, scene: Scene)?
    /// Nil when this copy cannot listen.
    public var ear: Ear?
    /// Seconds between two looks at what the app says about itself.
    var lookEvery = 1.0

    /// - Parameter mayPicture: the same question as for PictureEyes. No in private mode and for blocked apps and sites.
    public convenience init(eyes: AXEyes, hands: AXHands, gate: any ReflexGate, stop: StopSignal, mayPicture: @escaping @Sendable (Snapshot) -> Bool) {
        self.init(ax: eyes, gate: gate, stop: stop, camera: ReflexCamera(), still: WindowCamera(), body: ReflexMac(hands), mayPicture: mayPicture)
    }
    init(ax: any Surveying, gate: any ReflexGate, stop: StopSignal, camera: any ReflexSource, still: any Camera, body: any ReflexBody, sight: @escaping @Sendable () -> any Perception = { LocalPerception() }, read: @escaping LocalPerception.Reader = LocalPerception.vision,
         mayPicture: @escaping @Sendable (Snapshot) -> Bool, windows: @escaping @Sendable (pid_t) -> [WindowCamera.Place] = { WindowCamera.windows(of: $0) }) {
        self.ax = ax; self.gate = gate; self.stop = stop; self.camera = camera; self.still = still; self.body = body; self.sight = sight; self.read = read; self.mayPicture = mayPicture; self.windows = windows
        stop.onStop { [weak self] in self.map { s in s.lock.withLock { s.box }?.close(); if let e = s.ear { Task { await e.close() } } } }
    }

    /// What goes on beside the loop: the app's own words once a second, and the words drawn on the page.
    private final class Side: @unchecked Sendable {
        let lock = NSLock(); private var _end: ReflexReport.End?, _texts: [PictureText] = [], _known: [String: (at: Double, words: [String])] = [:], reading: Set<String> = [], _looks: [UInt64: [String]] = [:], _frame: ReflexFrame?, _over = false
        var end: ReflexReport.End? { get { lock.withLock { _end } } set { lock.withLock { if _end == nil { _end = newValue } } } }
        /// Words of the page, with their places as shares of the window.
        var texts: [PictureText] { get { lock.withLock { _texts } } set { lock.withLock { _texts = newValue } } }
        var frame: ReflexFrame? { get { lock.withLock { _frame } } set { lock.withLock { _frame = newValue } } }
        var over: Bool { get { lock.withLock { _over } } set { lock.withLock { _over = newValue } } }
        func words(_ k: String, _ now: Double) -> [String]? { lock.withLock { _known[k].flatMap { now - $0.at < 1500 ? $0.words : nil } } }
        func begin(_ k: String) -> Bool { lock.withLock { reading.insert(k).inserted } }
        /// The very same pixels say the same words, wherever and whenever they show again.
        func words(_ look: UInt64) -> [String]? { lock.withLock { _looks[look] } }
        func learn(_ k: String, _ look: UInt64, _ w: [String]?) { lock.withLock { reading.remove(k); if let w { if _known.count > 200 { _known = [:] }; _known[k] = (reflexNow(), w); if _looks.count > 200 { _looks = [:] }; _looks[look] = w } } }
    }

    private struct Scene { let snapshot: Snapshot, window: WindowCamera.Place, page: CGRect }
    private func scene(_ app: AppRef, _ l: Language) async -> Result<Scene, ReflexProblem> {
        func no(_ e: String, _ f: String) -> Result<Scene, ReflexProblem> { .failure(ReflexProblem(l == .fr ? f : e)) }
        guard let (s, v) = try? await ax.surveyed(at: app), let v else { return no("The window cannot be read", "La fenêtre est illisible") }
        if v.holdsSecret { return no("There is a password field on the page", "Il y a un champ de mot de passe sur la page") }
        guard mayPicture(s) else { return no("A picture of this window is not allowed", "Une image de cette fenêtre n'est pas permise") }
        guard still.isAllowed else { return no("Watching needs the Screen Recording permission, which is off", "Il manque l'autorisation Enregistrement de l'écran") }
        guard let w = windows(app.pid).first(where: { WindowCamera.isSame($0.bounds, v.window) }) else { return no("The window is not on the screen", "La fenêtre n'est pas à l'écran") }
        let page = (v.area ?? w.bounds).intersection(w.bounds)
        guard !page.isNull, page.width > 80, page.height > 80 else { return no("The page is too small or not visible", "La page est trop petite ou invisible") }
        return .success(Scene(snapshot: s, window: w, page: page))
    }
    private static func share(_ r: CGRect, of w: CGRect) -> CGRect { CGRect(x: (r.minX - w.minX) / w.width, y: (r.minY - w.minY) / w.height, width: r.width / w.width, height: r.height / w.height) }
    private static func global(_ r: CGRect, in w: CGRect) -> CGRect { CGRect(x: w.minX + r.minX * w.width, y: w.minY + r.minY * w.height, width: r.width * w.width, height: r.height * w.height) }

    // MARK: Listening
    public var heard: HeardLog? { ear?.log }
    public func stopListening() async { await ear?.close() }
    public func listen(app: AppRef, snapshot: Snapshot, request: Request) async -> String? {
        guard let ear, !stop.isStopped else { return "Sound cannot be listened to here." }
        if ear.log != nil, ear.pid == app.pid { return nil }
        guard case .success(let c) = await scene(app, request.language) else { return "The window cannot be watched, so its sound is not listened to either." }
        guard c.snapshot.address == snapshot.address else { return "The window shows another page." }
        if let no = gate.mayListen(c.snapshot, request) { return no }
        let address = c.snapshot.address, l = request.language
        let no = await ear.open(pid: app.pid, window: c.window.id, language: l) { [weak self] in
            guard let self, !self.stop.isStopped else { return "Stopped." }
            // A look that failed once, as while a page draws itself, proves nothing about the page. The app being gone ends the stream by itself.
            guard let (s, v) = try? await self.ax.surveyed(at: app), v != nil else { return nil }
            if s.address != address { return "The window shows another page." }
            return self.mayPicture(s) ? self.gate.mayListen(s, request) : "A picture of this window is not allowed."
        }
        if no == nil, stop.isStopped { await ear.close(); return "Stopped." }
        return no
    }

    // MARK: A single look
    public func glance(app: AppRef, snapshot: Snapshot) async -> String? {
        guard case .success(let c) = await scene(app, .en), let p = await still.take(pid: app.pid, frame: c.window.bounds), let f = Self.frame(p) else { return nil }
        let page = Self.share(c.page, of: c.window.bounds), (ground, things) = LocalPerception.outline(f, page)
        func n(_ v: CGFloat) -> String { "\(Int((v * 100).rounded()))" }
        let list = things.map { t -> String in
            let b = Self.share(f.share(t.blob.box), of: page), i = ((t.blob.box.y0 + t.blob.box.y1) / 2 * f.width + (t.blob.box.x0 + t.blob.box.x1) / 2) * 4
            let hex = String(format: "#%02x%02x%02x", f.pixels[i + 2], f.pixels[i + 1], f.pixels[i])
            return "\(t.name.rawValue)\(t.blob.shape.map { " " + $0.rawValue } ?? "") at \(n(b.minX)),\(n(b.minY)),\(n(b.maxX)),\(n(b.maxY)) middle \(hex)"
        }
        return "Colours on the page, places in percent of it (left,top,right,bottom). Background \(ground.rawValue). " + (list.isEmpty ? "Nothing stands out" : list.joined(separator: "; "))
    }
    /// One picture of the page for a board game. The same questions are asked first as for watching. Where the page lies is asked again every two seconds, or when the page is another one.
    public func picture(of app: AppRef, _ s: Snapshot) async -> (picture: GamePicture, page: CGRect)? {
        guard mayPicture(s), still.isAllowed else { return nil }
        var c = lock.withLock { lastScene }.flatMap { reflexNow() - $0.at < 2000 && $0.address == s.address && $0.window == s.window && $0.pid == app.pid ? $0.scene : nil }
        if c == nil, case .success(let n) = await scene(app, .en) { c = n; lock.withLock { lastScene = (reflexNow(), s.address, s.window, app.pid, n) } }
        guard let c, let w = windows(app.pid).first(where: { $0.id == c.window.id }), WindowCamera.isSame(w.bounds, c.window.bounds) else { lock.withLock { lastScene = nil }; return nil }
        guard let p = await still.take(pid: app.pid, frame: w.bounds), let g = GamePicture(p.image, frame: p.frame) else { return nil }
        return (g, c.page)
    }
    static func frame(_ p: WindowPicture) -> ReflexFrame? {
        let k = min(1, ReflexCamera.longest / CGFloat(max(p.image.width, p.image.height))), w = max(1, Int(CGFloat(p.image.width) * k)), h = max(1, Int(CGFloat(p.image.height) * k))
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), let d = c.data else { return nil }
        c.interpolationQuality = .medium; c.draw(p.image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ReflexFrame(width: w, height: h, shown: reflexNow()) { memcpy($0, d, w * h * 4) }
    }

    // MARK: Remembering an order
    /// Ends once nothing has changed for this long after something lit up.
    static let calm = 1_300.0, still = 20_000.0
    public func recall(app: AppRef, language l: Language, patience: Double, live: @escaping @Sendable () -> Bool, show: @escaping @Sendable (Int) async -> Bool) async -> [CGPoint] {
        guard live(), !stop.isStopped, lock.withLock({ box == nil ? { box = ReflexBox(); return true }() : false }), let box = lock.withLock({ box }) else { return [] }
        defer { box.close(); lock.withLock { self.box = nil } }
        guard case .success(let c) = await scene(app, l), live(), !stop.isStopped, await show(0) else { return [] }
        let camera = self.camera, on = Task { let ok = await camera.start(pid: app.pid, window: c.window.id, frame: c.window.bounds, onFrame: { box.put($0) }, onEnd: { [weak box] in box?.close() }); if !ok { box.close() } }
        defer { Task { _ = await on.value; await camera.stop() } }
        guard let first = await box.next(within: 2_500) else { return [] }
        var memory = Recall(first, page: Self.share(c.page, of: c.window.bounds)), count = 0, placed = 0.0, asked = 0.0; let began = reflexNow()
        while live(), !stop.isStopped {
            let f = await box.next(within: 60), now = reflexNow()
            if let f { memory.add(f) }
            if now - placed > 200 { placed = now; guard let p = body.place(of: c.window.id, pid: app.pid), WindowCamera.isSame(p, c.window.bounds) else { return [] } }
            if now - began > 30_000 { break }
            guard memory.changed != 0 || now - began > patience * 1000, now - asked > 150 else { continue }
            asked = now
            // A clock that counts beside the buttons changes the page all the time. Only what lit up like a button keeps the watching going.
            let seen = memory.flashes(until: now), last = seen.map(\.until).max() ?? memory.changed
            guard memory.changed == 0 || now - max(last, began) > Self.calm || seen.isEmpty && now - began > patience * 1000 * 2 else { continue }
            if seen.isEmpty, now - began < patience * 1000 { continue }
            count = seen.count; _ = await show(count); return seen.map { CGPoint(x: $0.box.midX, y: $0.box.midY) }
        }
        return []
    }

    // MARK: Running
    public func run(_ plan: ReflexPlan, app: AppRef, snapshot: Snapshot, request: Request, live: @escaping @Sendable () -> Bool, show: @escaping @Sendable (Int) async -> Bool) async -> ReflexReport {
        let l = request.language; @Sendable func say(_ e: String, _ f: String) -> String { l == .fr ? f : e }
        func refused(_ w: String) -> ReflexReport { ReflexReport(stop.isStopped || !live() ? .stopped : .refused(w)) }
        guard live(), !stop.isStopped else { return ReflexReport(.stopped) }
        let sight = self.sight(); guard sight.staysOnThisMac else { return refused(say("Pictures of the screen would leave this Mac", "Des images de l'écran quitteraient ce Mac")) }
        guard lock.withLock({ box == nil ? { box = ReflexBox(); return true }() : false }), let box = lock.withLock({ box }) else { return refused(say("A window is already being watched", "Une fenêtre est déjà surveillée")) }
        defer { box.close(); lock.withLock { self.box = nil } }

        var now: Scene
        switch await scene(app, l) { case .failure(let p): return refused(p.text); case .success(let c): now = c }
        guard now.snapshot.address == snapshot.address else { return refused(say("The window shows another page", "La fenêtre montre une autre page")) }
        // Places, from the look the rules were written for.
        let page = Self.share(now.page, of: now.window.bounds); var areas: [ReflexPlan.Area: CGRect] = [:]
        for a in plan.places {
            switch a {
            case .page: areas[a] = page
            case .share(let q): let r = q.rect; areas[a] = CGRect(x: page.minX + r.minX * page.width, y: page.minY + r.minY * page.height, width: r.width * page.width, height: r.height * page.height)
            case .element(let id):
                guard let f = snapshot.elements.first(where: { $0.id == id })?.frame, case let r = f.intersection(now.page), !r.isNull, r.width >= 8, r.height >= 8 else { return refused(say("e\(id) has no place on the page", "e\(id) n'a pas de place sur la page")) }
                areas[a] = Self.share(r, of: now.window.bounds)
            }
        }
        let set = ReflexSetting(plan: plan, areas: areas, page: page), bounds = now.window.bounds, window = now.window.id
        let pass: ReflexPass
        switch await gate.begin(plan, app: app, snapshot: now.snapshot, window: window, areas: plan.pressed.map { Self.global(set.area($0), in: bounds) }, request: request) { case .failure(let p): return refused(p.text); case .success(let p): pass = p }
        var r = ReflexReport(.stopped); r.fired = plan.rules.map { _ in 0 }
        let side = Side(), camera = self.camera
        guard live(), !stop.isStopped, await show(0) else { gate.end(pass, "no sign on screen"); return refused(say("The sign that a window is watched could not be shown", "Le signe de surveillance n'a pas pu s'afficher")) }
        if plan.listens, let no = await listen(app: app, snapshot: now.snapshot, request: request) { gate.end(pass, "no sound"); return refused(no) }
        // Turning the picture on or off may not hold up Stop, so both happen beside.
        let on = Task { await camera.start(pid: app.pid, window: window, frame: bounds, onFrame: { box.put($0) }, onEnd: { [weak box] in side.end = .lost(say("The picture of the window ended", "L'image de la fenêtre s'est arrêtée")); box?.close() }) }
        let started = Task { if !(await on.value) { side.end = .refused(say("The window cannot be watched", "La fenêtre ne peut pas être surveillée")); box.close() } }
        let first = await box.next(within: 2500)
        let watcher = Task(priority: .utility) { [self] in await beside(side, set, bounds, app, pass, l, box) }
        if let first {
            side.frame = first; sight.begin(set, first)
            let grip = plan.holds ? ReflexGrip(body, pid: app.pid, window: window, frame: bounds, stop: stop) : nil; defer { grip?.close() }
            if plan.holds, grip == nil { r.end = .refused(say("The safety helper that lets keys go did not start, so nothing was held", "L'assistant qui relâche les touches n'a pas démarré, donc rien n'a été tenu")) }
            else if let rule = plan.repeats { r = await order(plan, rule, set, bounds, window, app, pass, sight, box, side, first, r, l, live, show) }
            else { r = await loop(plan, set, bounds, window, app, pass, sight, box, side, first, r, l, live, show, grip) }
        } else { r.end = stop.isStopped || !live() ? .stopped : side.end ?? .lost(say("No picture of the window came", "Aucune image de la fenêtre n'est arrivée")) }
        side.over = true; watcher.cancel(); started.cancel(); gate.end(pass, r.line())
        Task { _ = await on.value; await camera.stop() }
        return r
    }

    /// About once a second: is this still the same page, and is it still one where pressing fast is fine. Then the words drawn on it.
    private func beside(_ side: Side, _ set: ReflexSetting, _ bounds: CGRect, _ app: AppRef, _ pass: ReflexPass, _ l: Language, _ box: ReflexBox) async {
        var mark: UInt64 = 0
        while !side.over, !stop.isStopped {
            switch await scene(app, l) {
            case .failure(let p): side.end = .lost(p.text)
            case .success(let c): if let why = gate.still(c.snapshot, pass) { side.end = .lost(why) } else if c.window.id != pass.window || !WindowCamera.isSame(c.window.bounds, bounds) { side.end = .lost(l == .fr ? "La fenêtre a bougé" : "The window moved") }
            }
            if side.end != nil { box.close(); return }
            if let f = side.frame, case let b = f.box(set.page), case let m = f.mark(b), m != mark, let t = await read(f, b) {
                mark = m; if PictureEyes.asksForSecret(t) { side.end = .lost(l == .fr ? "La page semble demander un mot de passe" : "The page seems to ask for a password"); box.close(); return }
                side.texts = t.map { t in var t = t; t.box = CGRect(x: set.page.minX + t.box.minX * set.page.width, y: set.page.minY + t.box.minY * set.page.height, width: t.box.width * set.page.width, height: t.box.height * set.page.height); return t }
            }
            try? await Task.sleep(nanoseconds: UInt64(lookEvery * 1e9))
        }
    }

    private struct Try { let rule: Int, id: Int, at: Double, box: CGRect, look: [UInt8]
        /// Everything of that rule that was drawn on the same spot, such as the rings of a target. One press is for all of it.
        let with: Set<Int>
        var judged = false
    }
    /// A quick click comes back about 50 ms sooner than a plain one, and no page may get a second one for that reason alone.
    static let leastAgain = 100.0
    /// While the page has drawn nothing since the click, the picture is from before it and no reason for another one. After this long the page is taken to be one that shows nothing.
    static let unseen = 200.0

    private func loop(_ plan: ReflexPlan, _ set: ReflexSetting, _ bounds: CGRect, _ window: CGWindowID, _ app: AppRef, _ pass: ReflexPass, _ sight: any Perception, _ box: ReflexBox, _ side: Side, _ first: ReflexFrame,
                      _ empty: ReflexReport, _ l: Language, _ live: @Sendable () -> Bool, _ show: @escaping @Sendable (Int) async -> Bool, _ grip: ReflexGrip?) async -> ReflexReport {
        func say(_ e: String, _ f: String) -> String { l == .fr ? f : e }
        var first = first, looks = 0, fresh: Double?, gone = [Double](repeating: 0, count: plan.rules.count)
        var r = empty, f = first, tries: [Try] = [], behind = body.front != app.pid && !plan.follows && !plan.holds, forward = false, led: (at: CGPoint, id: Int)?, misses = 0, failed = 0, placed = 0.0, told = reflexNow(), steered = 0.0, seenNew = true, quick = true, paced = false
        // An app in front gets real clicks at once. Many web pages take no others.
        // Only what is heard from here on counts. Each rule keeps its own place, so one word can move two rules.
        func phrase(_ w: ReflexPlan.What) -> String?? { if case .heard(let p) = w { return .some(p) }; return nil }
        var ears = plan.rules.map { r in phrase(r.what).map { heard?.newest($0) ?? 0 } ?? 0 }; let earsAtStart = plan.endings.map { e in phrase(e.what).map { heard?.newest($0) ?? 0 } ?? 0 }
        var ground = Drawer.main(first, first.box(set.page)); let began = reflexNow(), watched = plan.places.filter { $0 != .page }.map(set.area) + (plan.usesPage ? [set.page] : []), all = plan.colours
        func done(_ e: ReflexReport.End) -> ReflexReport { r.end = stop.isStopped || !live() ? .stopped : e; r.seconds = (reflexNow() - began) / 1000; r.frames = box.count; r.way = behind ? "behind" : "front"; return r }
        /// Words drawn on a thing, or nil while they are still being read.
        func words(_ s: Sighting, _ key: String) -> [String]? {
            let near = side.texts.filter { $0.box.insetBy(dx: -6 / bounds.width, dy: -6 / bounds.height).intersects(s.box) }.map(\.label)
            if s.isPlain || !s.words.isEmpty { return s.words + near }
            let f = f, b = f.box(s.box.insetBy(dx: -0.01, dy: -0.01)), look = f.mark(b) ^ UInt64(b.x1 - b.x0) << 32 ^ UInt64(b.y1 - b.y0)
            if let w = side.words(look) ?? side.words(key, reflexNow()) { return w + near }
            if side.begin(key) { let read = self.read; Task.detached(priority: .userInitiated) { side.learn(key, look, await read(f, b)?.map(\.label)) } }
            return nil
        }
        func isClick(_ k: ReflexTarget.Kind) -> Bool { if case .click = k { return true }; return false }
        while true {
            // Every reason to end comes before every reason to press.
            if stop.isStopped || !live() { return done(.stopped) }
            if let e = side.end { return done(e) }
            let t = reflexNow()
            if t - began >= plan.seconds * 1000 { return done(.time) }
            if r.presses >= plan.presses { return done(.presses) }
            if plan.onlySteers, t - max(began, steered) > Self.still { return done(.time) }      // a living snake turns at every wall: this game is over
            if t - placed > 40 { placed = t; guard let p = body.place(of: window, pid: app.pid) else { return done(.lost(say("The window is gone", "La fenêtre a disparu"))) }; if !WindowCamera.isSame(p, bounds) { return done(.lost(say("The window moved", "La fenêtre a bougé"))) } }
            if forward, let p = body.front, p != app.pid { return done(.lost(say("Another app came to the front", "Une autre app est passée devant"))) }
            if t - told > 500 { told = t; let n = r.presses; Task { _ = await show(n) } }
            if seenNew {
                side.frame = f; let d = LocalPerception.drift(f, from: first, outside: watched); var other = false
                if d.outside >= 0.15 { other = d.changed > 0.5 }
                else if let a = ground, let b = Drawer.main(f, f.box(set.page)), Drawer.far(a, b) > 60, !plan.watchesChange, !all.contains(where: { Drawer.table($0)[Self.drawer(b)] }) { other = true }
                if other {
                    // A next level often looks new. It is only gone on with once the page was asked again and its words were read.
                    looks += 1; guard looks <= Self.mostLooks else { return done(.lost(say("The page no longer looks as it did", "La page n'a plus le même aspect"))) }
                    grip?.rest()      // nothing stays down on a page that nobody has looked at
                    if let e = await renew(f, set, plan, app, pass, side, l) { return done(e) }
                    guard live(), !stop.isStopped else { return done(.stopped) }
                    let n = box.take() ?? f; f = n; first = n; ground = Drawer.main(n, n.box(set.page)); sight.begin(set, n); tries = []; misses = 0; led = nil; fresh = reflexNow(); side.frame = n
                }
                if let t0 = fresh, t - t0 > Self.idle { return done(.lost(say("The page shows something new that no rule fits", "La page montre quelque chose de nouveau, et aucune règle ne convient"))) }
            }

            var seen = await sight.see(f)
            if plan.listens {
                guard let log = heard else { return done(.lost(say("The sound can no longer be listened to", "Le son ne peut plus être écouté"))) }
                for (i, r) in plan.rules.enumerated() { if let p = phrase(r.what) { seen.rules[i] = log.events(p, after: ears[i], now: reflexNow()).prefix(1).map { Sighting(id: $0.id, box: set.area(r.area)) } } }
                for (i, e) in plan.endings.enumerated() { if let p = phrase(e.what) { seen.endings[i] = !log.events(p, after: earsAtStart[i], now: reflexNow()).isEmpty } }
            }
            if let i = seen.endings.firstIndex(of: true) { return done(.seen(plan.endings[i].name)) }
            /// A press was felt when its thing is gone, or when it stands still and the page around it changed, as with a button that counts.
            func judge(_ t0: Try) {
                guard plan.rules[t0.rule].act.isPress else { return }
                let same = seen.rules[t0.rule].first { $0.id == t0.id }, felt = same.map { hypot($0.box.midX - t0.box.midX, $0.box.midY - t0.box.midY) < 0.01 && ReflexFrame.differ(f.fields(f.box(set.page)), t0.look) } ?? true
                misses = felt ? max(0, misses - 1) : misses + 1
            }
            tries = tries.compactMap { t0 in
                var t0 = t0; let here = seen.rules[t0.rule].contains { $0.id == t0.id }
                if !t0.judged, t - t0.at > 250 || !here { t0.judged = true; judge(t0) }
                return here || t - t0.at < 60 ? t0 : nil
            }
            var fired = false, soon = 40.0; paced = false
            if let grip {
                for (i, rule) in plan.rules.enumerated() { guard case .hold(let k) = rule.act else { continue }
                    if seen.rules[i].isEmpty || seen.blocked.indices.contains(i) && seen.blocked[i] { if gone[i] == 0 { gone[i] = t }; if grip.isDown(k), t - gone[i] > 18 { grip.release(k) } else if grip.isDown(k) { soon = 12 }; continue }
                    gone[i] = 0; guard !grip.isDown(k) else { continue }
                    let decided = reflexNow(); var target = ReflexTarget(.key(k), window: window)
                    switch body.focused(pid: app.pid, window: bounds) { case .silent: continue; case .element(let e, let secret): target.under = [e]; target.isSecret = secret; case .nothing: break }
                    switch gate.leave(for: target, pass) {
                    case .wait: continue
                    case .never(let why): return done(.refused(why))
                    case .go(let a):
                        let checked = reflexNow()
                        if !forward { forward = true; do { if let bad = try await body.bringForward(a) { return done(.refused(bad.summary)) } } catch { return done(.stopped) } }
                        guard live(), !stop.isStopped, grip.press(k) else { return done(.lost(say("The key could not be held", "La touche n'a pas pu être tenue"))) }
                        r.presses += 1; r.fired[i] += 1; fresh = nil; r.shown.append(max(0, f.arrived - f.shown)); r.decided.append(max(0, decided - f.arrived)); r.checked.append(checked - decided); r.sent.append(reflexNow() - checked)
                    }
                }
            }
            rules: for (i, rule) in plan.rules.enumerated() {
                if case .hold = rule.act { continue }
                if seen.blocked.indices.contains(i), seen.blocked[i] { continue }
                // One thing at a time is followed: the one from before, else the largest.
                let these = rule.act != .follow ? seen.rules[i] : (seen.rules[i].first { $0.id == led?.id } ?? seen.rules[i].max { $0.box.width * $0.box.height < $1.box.width * $1.box.height }).map { [$0] } ?? []
                for s in these {
                    if rule.act == .follow, let led, case let q = s.at(after: 0.03), abs(bounds.minX + q.x * bounds.width - led.at.x) < max(2, s.box.width * bounds.width * 0.15), abs(bounds.minY + q.y * bounds.height - led.at.y) < max(2, s.box.height * bounds.height * 0.15) { continue }
                    if tries.contains(where: { $0.rule == i && $0.with.contains(s.id) && t - $0.at < (rule.act != .click ? rule.again : max(rule.again, f.shown > $0.at ? Self.leastAgain : Self.unseen)) }) { continue }
                    if let due = s.due {
                        let left = due - Self.ahead - reflexNow(); if left > 22 { soon = min(soon, max(2, left - 14)); continue }
                        if left > 0.5 { try? await Task.sleep(nanoseconds: UInt64(left * 1e6)) }
                    }
                    if let k = tries.firstIndex(where: { $0.rule == i && $0.id == s.id && !$0.judged }) { tries[k].judged = true; judge(tries[k]); if misses >= 2 { if behind { behind = false } else { quick = false } } }
                    let decided = reflexNow(), age = max(0, decided - f.shown) / 1000 + 0.012, area = set.area(rule.area)
                    var kind: ReflexTarget.Kind, spoken: [String] = []
                    func at(_ s: Sighting) -> CGPoint? { let p = s.at(after: age), q = area.contains(s.at) && area.insetBy(dx: -0.001, dy: -0.001).contains(p) ? p : nil; return q.map { CGPoint(x: bounds.minX + $0.x * bounds.width, y: bounds.minY + $0.y * bounds.height) } }
                    func middle(_ a: ReflexPlan.Area) -> CGPoint { let g = Self.global(set.area(a), in: bounds); return CGPoint(x: g.midX, y: g.midY) }
                    switch rule.act {
                    case .click: guard let p = at(s) else { continue }; guard let w = words(s, "\(i)/\(s.id)") else { continue }; spoken = w; kind = .click(p)
                    case .follow: guard let p = at(s) else { continue }; kind = .click(p)
                    case .clickIn(let a): guard let w = words(Sighting(id: 0, box: set.area(a)), "area \(i)") else { continue }; spoken = w; kind = .click(middle(a))
                    case .drag(let to): guard let p = at(s), let w = words(s, "\(i)/\(s.id)"), let v = words(Sighting(id: 0, box: set.area(to)), "area \(i)") else { continue }; spoken = w + v; kind = .drag(p, middle(to))
                    case .key(let k): kind = .key(k)
                    case .bring(let to, let a):
                        guard let p = at(s), let o = sight.partner(to, of: s, in: a, f), let w = words(s, "\(i)/\(s.id)"), let v = words(Sighting(id: 0, box: o), "to \(i)/\(Int(o.midX * 100))/\(Int(o.midY * 100))") else { continue }
                        spoken = w + v; let g = Self.global(o, in: bounds); kind = .drag(p, CGPoint(x: g.midX, y: g.midY))
                    case .trace(let to, let a, let around):
                        guard let o = sight.partner(to, of: s, in: a, f), let w = words(s, "\(i)/\(s.id)"), let v = words(Sighting(id: 0, box: o), "to \(i)/\(Int(o.midX * 100))/\(Int(o.midY * 100))"), let line = sight.way(from: s.box, to: o, around: around, f) else { continue }
                        spoken = w + v; kind = .line(line.map { CGPoint(x: bounds.minX + $0.x * bounds.width, y: bounds.minY + $0.y * bounds.height) })
                    case .hold, .repeatOrder, .typeOrder: continue
                    case .dodge, .catching, .steer: guard let k = s.key else { continue }; kind = .key(k)
                    }
                    var target = ReflexTarget(kind, window: window, words: spoken), under: [ReflexUnder] = []
                    switch kind {
                    case .click(let p): under = [body.under(p, pid: app.pid, page: Self.global(set.page, in: bounds))]
                    case .drag(let p, let q): under = [p, q].map { body.under($0, pid: app.pid, page: Self.global(set.page, in: bounds)) }
                    case .line(let p): under = [p[0], p[p.count - 1]].map { body.under($0, pid: app.pid, page: Self.global(set.page, in: bounds)) }
                    case .key: under = [body.focused(pid: app.pid, window: bounds)]
                    }
                    if under.contains(where: { if case .silent = $0 { return true }; return false }) { failed += 1; if failed > 40 { return done(.refused(say("The app does not say what is there", "L'app ne dit pas ce qu'il y a là"))) }; continue }
                    for case .element(let e, let secret) in under { target.under.append(e); if secret { target.isSecret = true } }
                    guard live(), !stop.isStopped else { return done(.stopped) }
                    let leave = gate.leave(for: target, pass), checked = reflexNow()
                    switch leave {
                    case .wait: paced = true; continue
                    case .never(let why): return done(.refused(why))
                    case .go(let a):
                        do {
                            if !behind, !forward { forward = true; if let bad = try await body.bringForward(a) { return done(.refused(bad.summary)) } }
                            guard !stop.isStopped, live() else { return done(.stopped) }
                            let sent0 = reflexNow()
                            if rule.act == .follow {
                                guard case .click(let p) = kind else { continue }
                                let moved = try await body.lead(a, to: p, last: led?.at); guard moved.ok else { return done(.lost(moved.summary)) }
                                led = (p, s.id); r.presses += 1; r.fired[i] += 1; r.shown.append(max(0, f.arrived - f.shown)); r.decided.append(max(0, decided - f.arrived)); r.checked.append(checked - decided); r.sent.append(reflexNow() - sent0)
                                continue rules
                            }
                            let result = s.hold > 0 ? try await body.hold(a, seconds: s.hold) : !behind && quick && isClick(kind) ? try await body.tap(a) : try await body.press(a, window: window, behind: behind)
                            guard result.ok else { failed += 1; if failed >= 5 { return done(.refused(result.summary)) }; continue }
                            failed = 0; fresh = nil; r.presses += 1; r.fired[i] += 1; fired = true; steered = reflexNow(); if phrase(rule.what) != nil { ears[i] = s.id }
                            r.shown.append(max(0, f.arrived - f.shown)); r.decided.append(max(0, decided - f.arrived)); r.checked.append(checked - decided); r.sent.append(reflexNow() - sent0); r.sentAt.append(sent0)
                            tries.removeAll { $0.rule == i && $0.id == s.id }
                            tries.append(Try(rule: i, id: s.id, at: reflexNow(), box: s.box, look: f.fields(f.box(set.page)), with: Set(these.filter { $0.id == s.id || $0.box.contains(s.at) || s.box.contains($0.at) }.map(\.id)))); sight.pressed(i, s)
                            if rule.act.drags { forward = true }
                        } catch GlideError.stopped { return done(.stopped) } catch { return done(.refused(say("The press did not work", "L'appui n'a pas marché"))) }
                    }
                    break rules
                }
            }
            // Twice without an effect: this app does not listen to a window that is not in front.
            if !behind, misses >= 2 { quick = false }      // nor to a click without a pause
            if behind, misses >= 2 || plan.rules.indices.contains(where: { sight.deaf($0) >= 2 }) { behind = false }
            if let n = fired ? box.take() : await box.next(within: plan.listens || paced ? min(8, soon) : soon) { f = n; seenNew = true } else { seenNew = false }
        }
    }
    /// How many times a page may look new in one run, and how long nothing may fit before the model is asked again.
    static let mostLooks = 14, idle = 6_000.0
    /// A key is felt this long after it was sent.
    static let ahead = 4.0
    private static let over = ["game over", "you win", "you won", "you lose", "you lost", "final score", "play again", "try again", "partie terminee", "vous avez gagne", "vous avez perdu", "tu as gagne", "tu as perdu", "score final", "rejouer"]
    /// The page looks new. Asked again whether it is still this page and still a place for this, and read before anything more is pressed. Nil: go on.
    private func renew(_ f: ReflexFrame, _ set: ReflexSetting, _ plan: ReflexPlan, _ app: AppRef, _ pass: ReflexPass, _ side: Side, _ l: Language) async -> ReflexReport.End? {
        func say(_ e: String, _ f: String) -> String { l == .fr ? f : e }
        switch await scene(app, l) {
        case .failure(let p): return .lost(p.text)
        case .success(let c): if let why = gate.still(c.snapshot, pass) { return .lost(why) }; if c.window.id != pass.window { return .lost(say("The window is gone", "La fenêtre a disparu")) }
        }
        guard let t = await read(f, f.box(set.page)) else { return .lost(say("The page no longer looks as it did", "La page n'a plus le même aspect")) }
        if PictureEyes.asksForSecret(t) { return .lost(say("The page seems to ask for a password", "La page semble demander un mot de passe")) }
        let words = " " + LocalPerception.fold(t.map(\.label).joined(separator: " ")) + " "
        for e in plan.endings { if case .text(let w) = e.what, words.contains(" " + LocalPerception.fold(w) + " ") { return .seen(e.name) } }
        if let w = Self.over.first(where: { words.contains(" " + $0 + " ") }) { return .seen("the words \"\(w)\"") }
        side.texts = t.map { t in var t = t; t.box = CGRect(x: set.page.minX + t.box.minX * set.page.width, y: set.page.minY + t.box.minY * set.page.height, width: t.box.width * set.page.width, height: t.box.height * set.page.height); return t }
        return nil
    }

    // MARK: Giving an order back
    /// Watches what lights up or is shown, waits until it is over, gives it back, and watches for the next one, round after round.
    private func order(_ plan: ReflexPlan, _ rule: ReflexPlan.Rule, _ set: ReflexSetting, _ bounds: CGRect, _ window: CGWindowID, _ app: AppRef, _ pass: ReflexPass, _ sight: any Perception, _ box: ReflexBox, _ side: Side, _ first: ReflexFrame,
                       _ empty: ReflexReport, _ l: Language, _ live: @Sendable () -> Bool, _ show: @escaping @Sendable (Int) async -> Bool) async -> ReflexReport {
        func say(_ e: String, _ f: String) -> String { l == .fr ? f : e }
        var r = empty, f = first, round = 0, placed = 0.0, forward = false, waits = 0; let began = reflexNow(), area = set.area(rule.area), types = rule.act == .typeOrder
        func done(_ e: ReflexReport.End) -> ReflexReport { r.end = stop.isStopped || !live() ? .stopped : e; r.seconds = (reflexNow() - began) / 1000; r.frames = box.count; r.way = "front"; return r }
        /// Why it is over, asked before every look and every press.
        func over(_ f: ReflexFrame?) async -> ReflexReport.End? {
            if stop.isStopped || !live() { return .stopped }; if let e = side.end { return e }
            let t = reflexNow(); if t - began >= plan.seconds * 1000 { return .time }; if r.presses >= plan.presses { return .presses }
            if t - placed > 40 { placed = t; guard let p = body.place(of: window, pid: app.pid), WindowCamera.isSame(p, bounds) else { return .lost(say("The window moved", "La fenêtre a bougé")) } }
            if forward, let p = body.front, p != app.pid { return .lost(say("Another app came to the front", "Une autre app est passée devant")) }
            if let f, !plan.endings.isEmpty, let i = await sight.see(f).endings.firstIndex(of: true) { return .seen(plan.endings[i].name) }
            return nil
        }
        while true {
            let start = f.shown, since = reflexNow(); var memory = Recall(f, page: area), signs = ShownSigns(read), asked = 0.0, places: [Recall.Flash] = [], keys: [String] = []; signs.add(f, f.box(area))
            watching: while true {
                let n = await box.next(within: 30); if let n { f = n; side.frame = n; if types { signs.add(n, n.box(area)) } else { memory.add(n) } }
                if let e = await over(n) { return done(e) }
                let t = reflexNow(); if t - asked < 60 { continue }; asked = t
                if types {
                    guard signs.changed > 0, t - signs.changed > 1_300 else { if t - since > Self.still { return done(.lost(say("Nothing more was shown", "Plus rien ne s'est affiché"))) }; continue }
                    keys = await signs.order(); if keys.isEmpty { waits += 1; if waits > 4 { return done(.lost(say("What was shown could not be read", "Ce qui s'est affiché est illisible"))) }; signs = ShownSigns(read); signs.add(f, f.box(area)) } else { break watching }
                } else {
                    let all = OrderEnd.clean(memory.flashes(until: t), from: start, until: t)
                    guard let last = all.last else { if t - since > Self.still { return done(.lost(say("Nothing lit up any more", "Plus rien ne s'est allumé"))) }; continue }
                    if t - last.until > OrderEnd.calm(all.map { ($0.at, $0.until) }, round: round) { places = all; break watching }
                }
            }
            memory = Recall(f, page: area); let count = types ? keys.count : places.count
            for i in 0..<count {
                let decided = reflexNow(), kind: ReflexTarget.Kind
                if types { kind = .key(keys[i]) } else { let b = places[i].box; kind = .click(CGPoint(x: bounds.minX + (area.minX + b.midX * area.width) * bounds.width, y: bounds.minY + (area.minY + b.midY * area.height) * bounds.height)) }
                var tries = 0
                press: while true {
                    if let e = await over(nil) { return done(e) }
                    var target = ReflexTarget(kind, window: window)
                    if case .click(let p) = kind { let x = (p.x - bounds.minX) / bounds.width, y = (p.y - bounds.minY) / bounds.height; target.words = side.texts.filter { $0.box.insetBy(dx: -0.01, dy: -0.01).contains(CGPoint(x: x, y: y)) }.map(\.label) }
                    let under: ReflexUnder = if case .click(let p) = kind { body.under(p, pid: app.pid, page: Self.global(set.page, in: bounds)) } else { body.focused(pid: app.pid, window: bounds) }
                    if case .silent = under { tries += 1; if tries > 20 { return done(.refused(say("The app does not say what is there", "L'app ne dit pas ce qu'il y a là"))) }; try? await Task.sleep(nanoseconds: 20_000_000); continue }
                    if case .element(let e, let secret) = under { target.under = [e]; target.isSecret = secret }
                    let checked = reflexNow()
                    switch gate.leave(for: target, pass) {
                    case .wait: try? await Task.sleep(nanoseconds: 15_000_000); continue press
                    case .never(let why): return done(.refused(why))
                    case .go(let a):
                        do {
                            if !forward { forward = true; if let bad = try await body.bringForward(a) { return done(.refused(bad.summary)) } }
                            let sent = reflexNow(), result = try await body.press(a, window: window, behind: false); guard result.ok else { return done(.refused(result.summary)) }
                            r.presses += 1; r.fired[0] += 1; r.shown.append(0); r.decided.append(max(0, checked - decided)); r.checked.append(max(0, sent - checked)); r.sent.append(reflexNow() - sent)
                        } catch GlideError.stopped { return done(.stopped) } catch { return done(.refused(say("The press did not work", "L'appui n'a pas marché"))) }
                    }
                    break
                }
                // A page needs a moment between two presses to tell them apart.
                if i < count - 1 { try? await Task.sleep(nanoseconds: types ? 60_000_000 : 110_000_000) }
            }
            round += 1; waits = 0; let n = r.presses; Task { _ = await show(n) }
            // The last button may still shine from the press itself.
            try? await Task.sleep(nanoseconds: 200_000_000); f = box.take() ?? f
        }
    }
    private static func drawer(_ c: (r: Int, g: Int, b: Int)) -> Int { (c.r >> 3) << 10 | (c.g >> 3) << 5 | c.b >> 3 }
}

extension ReflexPlan {
    /// Every place the rules name, and those where a press may land.
    var places: Set<Area> {
        func of(_ w: What) -> [Area] { switch w { case .like(let a), .reaches(_, let a): return [a]; default: return [] } }
        func of(_ d: Do) -> [Area] { switch d { case .clickIn(let a), .drag(let a), .bring(_, let a), .trace(_, let a, _): return [a]; default: return [] } }
        var all = Set<Area>()
        for r in rules { all.insert(r.area); all.formUnion(of(r.what)); all.formUnion(of(r.act)); if let g = r.unless { all.insert(g.area); all.formUnion(of(g.what)) } }
        for e in endings { all.insert(e.area); all.formUnion(of(e.what)) }
        return all
    }
    var pressed: [Area] { rules.flatMap { r -> [Area] in switch r.act { case .click, .follow: return [r.area]; case .clickIn(let a): return [a]; case .drag(let a), .bring(_, let a): return [r.area, a]; case .trace: return [.page]; case .repeatOrder: return [r.area]; default: return [] } } }
    var usesPage: Bool { places.contains(.page) }
    var watchesChange: Bool { rules.contains { $0.what == .change } || endings.contains { $0.what == .change } }
    var colours: [Colour] { rules.flatMap { r -> [Colour] in switch r.what { case .thing(let t): return [t.colour].compactMap { $0 }; case .gone(let t), .reaches(let t, _), .marked(let t): return [t.colour].compactMap { $0 }; case .near(let a, let b): return [a.colour, b.colour].compactMap { $0 }; default: return [] } } }
}
extension ReflexPlan { var holds: Bool { rules.contains { if case .hold = $0.act { return true }; return false } } }
extension ReflexPlan.Do { var drags: Bool { switch self { case .drag, .bring, .trace: return true; default: return false } } }
extension ReflexPlan.Do { var isPress: Bool { switch self { case .click, .clickIn, .key: return true; default: return false } } }
extension ReflexPlan.Ending { var name: String { switch what { case .text(let t): return "the text \"\(t)\""; case .change: return "a change"; case .heard(let t): return t.map { "the words \"\($0)\"" } ?? "a sound"; case .thing(let t): return [t.moving ? "moving" : nil, t.colour.map { if case .named(let n) = $0 { return n.rawValue }; return "the colour" }, t.shape?.rawValue].compactMap { $0 }.joined(separator: " "); default: return "what was named" } } }
