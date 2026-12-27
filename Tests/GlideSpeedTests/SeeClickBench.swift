import AppKit
import XCTest
@_spi(GlideSafety) import GlideKit
@testable import GlideActions
@testable import GlideBrain
@testable import GlideSafety

/// From something appearing in a window to the press on it, on our own window off the edge of the screen.
///     GLIDE_SEECLICK=30 xcrun xctest -XCTest GlideSpeedTests.SeeClickBench .build/debug/GlidePackageTests.xctest
/// The eyes, the gate and the agent are the real ones. The model answers in no time, so its seconds are not in the numbers.
/// "before" hides the new eyes and has the model wait and press in a turn of its own, as it had to.
/// A press on something drawn is handed to our own window as an event, because the real pointer may not be moved here: moving it is not in the numbers.
final class SeeClickBench: XCTestCase {
    private static let fixture = #"""
    import Cocoa
    import WebKit
    final class W: NSWindow { override func sendEvent(_ e: NSEvent) { if e.type == .leftMouseDown { say("event") }; super.sendEvent(e) }; override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { r } }
    final class Board: NSView {
        var extra = false, shape = true
        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
        override func draw(_ r: NSRect) {
            NSColor(white: 0.12, alpha: 1).setFill(); bounds.fill()
            func t(_ s: String, _ x: CGFloat, _ y: CGFloat) { NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 18), .foregroundColor: NSColor.white]).draw(at: NSPoint(x: x, y: y)) }
            t("Level 4", 60, 40); t("Score 1840", 400, 40); t("Best 9200", 400, 80); t("Settings", 60, 330)
            if extra { if shape { NSColor.systemGreen.setFill(); NSRect(x: 220, y: 200, width: 180, height: 44).fill() }; t("Continue", 270, 211) }
        }
        override func mouseDown(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil); say(extra && NSRect(x: 220, y: 200, width: 180, height: 44).contains(p) ? "hit" : "miss") }
    }
    func say(_ s: String) { print(String(format: "%.3f ", Double(DispatchTime.now().uptimeNanoseconds) / 1e6) + s); fflush(stdout) }
    final class D: NSObject, NSTableViewDataSource, NSTableViewDelegate, WKScriptMessageHandler, WKNavigationDelegate {
        var rows: [String] = []
        func numberOfRows(in t: NSTableView) -> Int { rows.count }
        func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? {
            if rows[row] == "Continue" { let b = NSButton(title: "Continue", target: self, action: #selector(hit)); return b }
            return NSTextField(labelWithString: rows[row])
        }
        @objc func hit(_ s: Any?) { say("hit") }
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { say("\(m.body)") }
    }
    let app = NSApplication.shared, d = D(); app.setActivationPolicy(.accessory)
    let far = -636.0, all = NSRect(x: 0, y: 0, width: 640, height: 440)
    let w = W(contentRect: NSRect(x: far, y: 100, width: 640, height: 440), styleMask: [.titled], backing: .buffered, defer: false); w.title = "Glide speed fixture"
    w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]      // no picture can be taken of a window on another Space
    let conf = WKWebViewConfiguration(); conf.userContentController.add(d, name: "t"); let web = WKWebView(frame: all, configuration: conf)
    let page = "<title>P</title><h1>Order</h1><p id=c>0</p>" + (0..<60).map { "<p><a href=#\($0)>Item \($0)</a></p>" }.joined() + "<script>setInterval(()=>{c.textContent=Date.now()},100);function add(){const b=document.createElement('button');b.textContent='Continue';b.onclick=()=>webkit.messageHandlers.t.postMessage('hit');document.body.prepend(b);webkit.messageHandlers.t.postMessage('shown')}</script>"
    let table = NSTableView(), sc = NSScrollView(frame: all)
    table.addTableColumn(NSTableColumn(identifier: .init("n"))); table.dataSource = d; table.delegate = d; sc.documentView = table
    func tools(_ n: Int, _ y: CGFloat) -> NSView { let v = NSView(frame: all); for i in 0..<n { let b = NSButton(title: "Tool \(i)", target: nil, action: nil); b.frame = NSRect(x: 10 + CGFloat(i % 5) * 120, y: y + CGFloat(i / 5) * 40, width: 110, height: 30); v.addSubview(b) }; return v }
    func button() -> NSButton { let b = NSButton(title: "Continue", target: d, action: #selector(D.hit)); b.frame = NSRect(x: 260, y: 380, width: 120, height: 30); return b }
    var board = Board(), later = button()
    func done() { w.displayIfNeeded(); CATransaction.flush(); say("shown") }
    func run(_ c: String) {
        let f = c.split(separator: " "); if f.count == 3, let x = Double(f[1]), let y = Double(f[2]) {
            for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { if let e = NSEvent.mouseEvent(with: t, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { w.sendEvent(e) } }
            return
        }
        if let s = w.attachedSheet { w.endSheet(s) }
        switch c {
        case "button": w.contentView = tools(30, 10)
        case "button!": w.contentView!.addSubview(button()); done()
        case "enabled": w.contentView = tools(30, 10); later = button(); later.isEnabled = false; w.contentView!.addSubview(later)
        case "enabled!": later.isEnabled = true; done()
        case "list": d.rows = []; table.reloadData(); w.contentView = sc
        case "list!": d.rows = (1...40).map { "File \($0)" }; d.rows[3] = "Continue"; table.reloadData(); done()
        case "dialog": w.contentView = tools(30, 10)
        case "dialog!": let a = NSAlert(); a.messageText = "Ready"; a.addButton(withTitle: "Continue"); a.addButton(withTitle: "Later"); a.beginSheetModal(for: w) { r in if r == .alertFirstButtonReturn { say("hit") } }; done()
        case "canvas": board = Board(frame: all); w.contentView = tools(0, 0); w.contentView!.addSubview(board)
        case "picture": let v = tools(5, 400); board = Board(frame: NSRect(x: 0, y: 0, width: 640, height: 390)); board.shape = false; board.setAccessibilityElement(true); board.setAccessibilityRole(.image); v.addSubview(board); w.contentView = v
        case "canvas!", "picture!": board.extra = true; board.needsDisplay = true; done()
        case "web": w.contentView = web; web.loadHTMLString(page, baseURL: nil)
        case "web!": web.evaluateJavaScript("add()")
        default: break
        }
        w.setFrameOrigin(NSPoint(x: far, y: 100)); w.displayIfNeeded()
        if !c.hasSuffix("!") { say("set") }
    }
    run("button"); w.orderBack(nil); w.setFrameOrigin(NSPoint(x: far, y: 100)); say("ready")
    DispatchQueue.global().async { while let l = readLine() { DispatchQueue.main.async { run(l) } }; exit(0) }
    app.run()
    """#

    final class Times: @unchecked Sendable {
        private let lock = NSLock(); private var t: [String: Double] = [:], buffer = ""
        func set(_ k: String, _ v: Double) { lock.withLock { if t[k] == nil { t[k] = v } } }
        subscript(_ k: String) -> Double? { lock.withLock { t[k] } }
        func clear() { lock.withLock { t = [:] } }
        func read(_ d: Data) { for l in lock.withLock({ () -> [String] in buffer += String(decoding: d, as: UTF8.self); var p = buffer.components(separatedBy: "\n"); buffer = p.removeLast(); return p }) { let f = l.split(separator: " "); if f.count == 2, let v = Double(f[0]) { set(String(f[1]), v) } } }
    }
    /// The old way: no word of a change gets through.
    class Plain: SeeingEyes, @unchecked Sendable {
        let eyes: GuardedEyes, t: Times; init(_ e: GuardedEyes, _ t: Times) { eyes = e; self.t = t }
        func frontApp() async -> AppRef? { SeeClickBench.ref }
        func app(named: String) async -> AppRef? { SeeClickBench.ref }
        func look(at app: AppRef) async throws -> Snapshot {
            let a = nowMs(), s = try await eyes.look(at: app)
            if case .one = WhenShown.find("Continue", in: s) { t.set("noticed", a); t.set("read", nowMs()) }; return s
        }
        func see(_ app: AppRef) async throws -> Sight { try await eyes.see(app) }
        func aim(_ kind: Pointing.Kind, _ path: [Aim], what: String, sight: Int?, in s: Snapshot) async throws -> Pointing { try await eyes.aim(kind, path, what: what, sight: sight, in: s) }
        func forget() { eyes.forget() }
    }
    final class Awake: Plain, WakingEyes, @unchecked Sendable { func change(in app: AppRef, within ms: Double, naming: String?) async { await eyes.change(in: app, within: ms, naming: naming) } }
    final class Timed: Hands, @unchecked Sendable {
        let h: GuardedHands, t: Times; init(_ h: GuardedHands, _ t: Times) { self.h = h; self.t = t }
        func target(of a: Action, in s: Snapshot?) async -> CGRect? { await h.target(of: a, in: s) }
        func perform(_ a: AuthorizedAction) async throws -> ActionResult { t.set("reviewed", nowMs()); do { let r = try await h.perform(a); said = r.summary; return r } catch { said = "\(error)"; throw error } }
        var said = ""
        func undoLast() async throws -> ActionResult { try await h.undoLast() }
    }
    final class Yes: ApprovalPresenter, @unchecked Sendable { var asked = 0; func ask(_ c: ApprovalCard) async -> Bool { asked += 1; return true } }
    final class Quiet: StatePresenter, @unchecked Sendable { nonisolated init() {};  @MainActor func show(_ s: GlideState) {}; @MainActor func point(at rect: CGRect?) {} }
    struct None: InstantLane, ContextSource { func match(_ t: String, language: Language, snapshot: Snapshot?) -> Action? { nil }; func facts(for r: String, limit: Int) async -> String { "" } }
    final class Script: ModelProvider, @unchecked Sendable {
        let name = "script", new: Bool; var turns = 0; init(_ n: Bool) { new = n }
        func start(instructions: String) async throws {}
        func turn(_ p: String) -> AsyncStream<ModelEvent> {
            turns += 1
            let r = p.range(of: "\ne[0-9]+ (button|link|picturetext) \"Continue\"(?! disabled)", options: [.regularExpression, .backwards])
            let id = r.map { p[$0].dropFirst(2).prefix { $0.isNumber } }, say = id.map { "press|e\($0)\ndone|Pressed" } ?? (new ? "when|Continue\ndone|Pressed" : "wait|0")
            return AsyncStream { $0.yield(.text(say + "\n")); $0.yield(.finished(costUSD: 0, milliseconds: 0)); $0.finish() }
        }
        func interrupt() async {}
        func stop() async {}
    }

    nonisolated(unsafe) static var helper: Process?, input = Pipe(), ref: AppRef!, times = Times()
    static let dir = FileManager.default.temporaryDirectory.appendingPathComponent("glide-seeclick-\(getpid())")
    static var rounds: Int { ProcessInfo.processInfo.environment["GLIDE_SEECLICK"].flatMap(Int.init) ?? 0 }
    override class func setUp() {
        guard rounds > 0, AXIsProcessTrusted(), CGPreflightScreenCaptureAccess() else { return }
        _ = NSApplication.shared; try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let src = dir.appendingPathComponent("main.swift"), exe = dir.appendingPathComponent("GlideSpeedFixture"); try? fixture.write(to: src, atomically: true, encoding: .utf8)
        let c = Process(); c.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun"); c.arguments = ["swiftc", "-swift-version", "5", src.path, "-o", exe.path]; try? c.run(); c.waitUntilExit()
        let p = Process(), out = Pipe(); p.executableURL = exe; p.standardInput = input; p.standardOutput = out; out.fileHandleForReading.readabilityHandler = { times.read($0.availableData) }
        guard (try? p.run()) != nil else { return }
        helper = p; ref = AppRef(name: "GlideSpeedFixture", bundleID: "", pid: p.processIdentifier)
        for _ in 0..<400 where times["ready"] == nil { usleep(50_000) }; usleep(500_000)
    }
    override class func tearDown() { helper?.terminate(); helper?.waitUntilExit(); try? FileManager.default.removeItem(at: dir) }
    override func setUpWithError() throws { try XCTSkipUnless(Self.rounds > 0, "Set GLIDE_SEECLICK to the number of rounds"); try XCTSkipUnless(Self.helper?.isRunning == true, "No fixture, or no permission") }
    private func send(_ s: String) { Self.input.fileHandleForWriting.write(Data((s + "\n").utf8)) }
    private func ms(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e6)) }

    struct Rig { let hands: Timed, agent: GlideAgent, stop: StopSignal, yes: Yes, model: Script, eyes: PictureEyes }
    private func rig(_ new: Bool) -> Rig {
        let stop = StopSignal(), yes = Yes(), ax = AXEyes(isBlocked: { _ in false }), pid = Self.ref.pid
        let eyes = PictureEyes(ax: ax, camera: new ? LiveCamera() : WindowCamera(), mayPicture: { _ in true }, screens: { [] }), axHands = AXHands(eyes: ax, stop: stop)
        let gate = Gate(presenter: yes, eyes: eyes, stop: stop, folder: Self.dir.appendingPathComponent(UUID().uuidString))
        let hands = PictureHands(axHands, eyes: eyes, stop: stop, click: { p, _, a in
            guard let b = WindowCamera.windows(of: pid, all: true).first(where: { $0.bounds.contains(p) })?.bounds else { return ActionResult(ok: false, summary: "no window there", canUndo: false) }
            SeeClickBench.input.fileHandleForWriting.write(Data("tap \(p.x - b.minX) \(b.maxY - p.y)\n".utf8)); return ActionResult(ok: true, summary: "tapped", canUndo: false)
        },
                                 front: { q, p in WindowCamera.windows(of: q, all: true).first { $0.bounds.contains(p) }?.id }, raise: { _ in nil })
        let guarded = GuardedEyes(eyes, gate: gate), t = Self.times, m = Script(new)
        let timed = Timed(GuardedHands(hands, gate: gate), t)
        return Rig(hands: timed, agent: GlideAgent(eyes: new ? Awake(guarded, t) : Plain(guarded, t), hands: timed, gate: gate, presenter: Quiet(), lane: None(), context: None(), stop: stop, fast: m, strong: Script(new), routines: RoutineStore(file: Self.dir.appendingPathComponent("r.json"))), stop: stop, yes: yes, model: m, eyes: eyes)
    }
    private static func p(_ x: [Double], _ q: Double) -> Int { let s = x.sorted(); return s.isEmpty ? -1 : Int(s[min(s.count - 1, Int((Double(s.count) * q).rounded(.up)) - 1)].rounded()) }

    func testFromAppearingToThePress() async throws {
        let only = ProcessInfo.processInfo.environment["GLIDE_SEECLICK_ONLY"]?.split(separator: ",").map(String.init) ?? ["button", "enabled", "list", "dialog", "web", "canvas", "picture"], stages = ["shown", "noticed", "read", "reviewed", "hit"]
        var load = [0.0, 0, 0]; getloadavg(&load, 3); print("SEECLICK load \(load[0].rounded()), \(Self.rounds) rounds each, p50/p95 in ms, model time 0")
        for mode in only {
            // Both ways in turns, so that a machine whose load moves is the same for both.
            var parts = [[[Double]]](repeating: [[Double]](repeating: [], count: 4), count: 2), total = [[Double]](repeating: [], count: 2), missed = [0, 0]; let rigs = [rig(false), rig(true)]
            for _ in 0..<Self.rounds { for way in 0..<2 {
                let r = rigs[way], agent = r.agent
                Self.times.clear(); send(mode); for _ in 0..<100 where Self.times["set"] == nil { await ms(10) }; await ms(mode == "web" ? 500 : 60)
                let task = Task { await agent.handle(Request(text: "Continue the setup", origin: .typed, language: .en)) }
                await ms(.random(in: 1500...2100)); send(mode + "!")
                for _ in 0..<800 where Self.times["hit"] == nil { await ms(5) }
                r.stop.stop(); _ = await task.value
                let t = stages.map { Self.times[$0] }
                guard !t.contains(where: { $0 == nil }) else {
                    missed[way] += 1
                    if missed[way] == 1, let s = try? await r.eyes.look(at: Self.ref) { print("SEECLICK miss \(mode) listed on this Space \(!WindowCamera.windows(of: Self.ref.pid).isEmpty)", r.hands.said, zip(stages, t).map { "\($0) \($1 != nil)" }, s.text.components(separatedBy: "\n").filter { $0.contains("Continue") || $0.hasPrefix("picture:") }) }
                    continue
                }
                let v = t.map { $0! }; total[way].append(v[4] - v[0]); for i in 0..<4 { parts[way][i].append(max(0, v[i + 1] - max(v[i], v[0]))) }
            } }
            for way in 0..<2 {
                func q(_ x: [Double]) -> String { "\(Self.p(x, 0.5))/\(Self.p(x, 0.95))" }
                print("SEECLICK \(mode) \(way == 1 ? "after " : "before") total \(q(total[way])) | noticed \(q(parts[way][0])) read \(q(parts[way][1])) decided+reviewed \(q(parts[way][2])) pressed \(q(parts[way][3])) | \(total[way].count) hit, \(missed[way]) missed, \(rigs[way].yes.asked) cards, \(rigs[way].eyes.taken) pictures \(rigs[way].eyes.read) read")
            }
        }
        getloadavg(&load, 3); print("SEECLICK load at the end \(load[0].rounded())")
    }
    /// What waiting costs this process, in a window where nothing happens, and that nothing stays on afterwards.
    func testWhatWaitingCosts() async throws {
        func cpu() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) * 1000 + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1000 }
        for mode in ["button", "web", "canvas"] { for new in [false, true] {
            Self.times.clear(); send(mode); await ms(900); let r = rig(new), agent = r.agent, a = cpu(), t = nowMs()
            let task = Task { await agent.handle(Request(text: "Continue the setup", origin: .typed, language: .en)) }
            await ms(6000); print("SEECLICK waiting \(mode) \(new ? "after " : "before") \(Int((cpu() - a) / (nowMs() - t) * 100))% of one core")
            r.stop.stop(); _ = await task.value; await ms(300)
            XCTAssertFalse((r.eyes.camera as? LiveCamera)?.isWarm ?? false); XCTAssertFalse(AXNews.shared.listening.contains(Self.ref.pid))
        } }
    }
}
