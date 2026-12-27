import AppKit
import XCTest
@_spi(GlideSafety) import GlideKit
@testable import GlideActions
@testable import GlideSafety

/// Where the milliseconds go between a target coming up on a page and the click on it, in the fast loop. The page is our own, in a window far beside every screen.
///     GLIDE_TARGETS=60 xcrun xctest -XCTest GlideSpeedTests.TargetsBench .build/debug/GlidePackageTests.xctest
/// Real: the page in WebKit, the live picture, the finding, the gate, the order and the pauses of the clicks. Not real: what the app says is under a place, since macOS answers that only on a screen, and the mouse. A click is handed to our own window as an event, so the way through macOS is not in the numbers.
/// "before" puts the old pauses around a click back, and has the rings of a target read like words.
final class TargetsBench: XCTestCase {
    private static let fixture = #"""
    import Cocoa
    import WebKit
    func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }
    func say(_ s: String) { FileHandle.standardOutput.write(Data((String(format: "%.3f ", now()) + s + "\n").utf8)) }
    final class W: NSWindow { override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { r }; override var canBecomeKey: Bool { true } }
    final class D: NSObject, WKScriptMessageHandler { func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { say("\(m.body)") } }
    let app = NSApplication.shared, d = D(); app.setActivationPolicy(.accessory)
    let far = NSPoint(x: -6000, y: 200), w = W(contentRect: NSRect(x: far.x, y: far.y, width: 760, height: 560), styleMask: [.titled], backing: .buffered, defer: false); w.title = "Targets fixture"
    w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    let conf = WKWebViewConfiguration(); conf.userContentController.add(d, name: "t"); let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 760, height: 560), configuration: conf); w.contentView = web
    // The page counts as visible although nobody can see it, or WebKit would draw it once a second.
    let off = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:"); if web.responds(to: off) { typealias F = @convention(c) (AnyObject, Selector, Bool) -> Void; unsafeBitCast(web.method(for: off), to: F.self)(web, off, false) }
    func page(_ kind: String, _ n: Int, _ seed: Int) -> String { """
    <!doctype html><title>Targets</title><style>body{margin:0;background:\(kind == "rings" ? "#2b87d1" : "#f7f4ec");overflow:hidden;font:15px sans-serif}.t{position:absolute;user-select:none}.s{width:100px;height:100px;background:#e9e3d6}.on{background:#22a55b}</style><div id=says style="position:absolute;left:10px;top:4px">Ready</div><script>
    let a=\(seed);const rnd=()=>{a=(a+0x6D2B79F5)>>>0;let t=a;t=Math.imul(t^(t>>>15),t|1);t^=t+Math.imul(t^(t>>>7),t|61);return((t^(t>>>14))>>>0)/4294967296};
    const say=s=>webkit.messageHandlers.t.postMessage(s);let at=0,left=\(n),lit=-1,box=[0,0,0,0],over=false;const all=[];
    if('\(kind)'==='squares')for(let i=0;i<12;i++){const e=document.createElement('div');e.className='t s';e.style.left=55+(i%4)*170+'px';e.style.top=70+Math.floor(i/4)*150+'px';document.body.append(e);all.push(e)}
    else{const e=document.createElement('div');e.className='t';e.innerHTML='<svg width=100 height=100 style="display:block">'+[[50,'#95c3e8'],[38,'#fff'],[26,'#95c3e8'],[14,'#fff']].map(([r,c])=>`<circle cx=50 cy=50 r=${r} fill="${c}"/>`).join('')+'</svg>';e.style.display='none';document.body.append(e);all.push(e)}
    function next(){if('\(kind)'==='squares'){let i;do{i=Math.floor(rnd()*12)}while(i===lit);if(lit>=0)all[lit].classList.remove('on');lit=i;all[i].classList.add('on');box=[55+(i%4)*170,70+Math.floor(i/4)*150,100,100]}
      else{box=[10+rnd()*640,60+rnd()*390,100,100];const e=all[0];e.style.display='block';e.style.left=box[0]+'px';e.style.top=box[1]+'px'}at=performance.now()}
    addEventListener('mousedown',e=>{if(over||!at)return;const t=performance.now();if(e.clientX>=box[0]&&e.clientX<=box[0]+100&&e.clientY>=box[1]&&e.clientY<=box[1]+100){say('hit '+(t-at));if(--left<=0){over=true;all.forEach(x=>x.remove());says.textContent='Finished';say('done')}else next()}else say('miss')});
    function begin(){next()}</script>
    """ }
    func run(_ c: String) {
        let f = c.split(separator: " ").map(String.init)
        switch f[0] {
        case "load": web.loadHTMLString(page(f[1], Int(f[2])!, Int(f[3])!), baseURL: nil); w.setFrameOrigin(far); DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { say("loaded") }
        case "begin": web.evaluateJavaScript("begin()")
        case "long": web.loadHTMLString("<!doctype html><title>Targets</title><body><button>Start</button>" + (0..<Int(f[1])!).map { "<p>Paragraph \($0): a line of ordinary words, as long as they are on most pages that somebody reads.</p>" }.joined() + "</body>", baseURL: nil); DispatchQueue.main.asyncAfter(deadline: .now() + 2) { say("loaded") }
        case "close": w.orderOut(nil); say("closed")
        case "open": w.setFrameOrigin(far); w.orderBack(nil); w.setFrameOrigin(far)
        case "move", "down", "up":
            let k: NSEvent.EventType = f[0] == "move" ? .mouseMoved : f[0] == "down" ? .leftMouseDown : .leftMouseUp
            if f[0] == "down" { say("event") }
            if let e = NSEvent.mouseEvent(with: k, location: NSPoint(x: Double(f[1])!, y: Double(f[2])!), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: k == .leftMouseDown ? 1 : 0) { w.sendEvent(e) }
        default: break
        }
    }
    w.setFrameOrigin(far); w.orderBack(nil); w.setFrameOrigin(far); say("ready")
    DispatchQueue.global(qos: .userInteractive).async { while let l = readLine() { DispatchQueue.main.async { run(l) } }; exit(0) }
    app.run()
    """#

    final class Said: @unchecked Sendable {
        private let l = NSLock(); private var all: [(t: Double, w: [String])] = [], rest = ""
        func read(_ d: Data) { l.withLock { rest += String(decoding: d, as: UTF8.self); var p = rest.components(separatedBy: "\n"); rest = p.removeLast(); for x in p { let f = x.split(separator: " ").map(String.init); if let t = f.first.flatMap(Double.init) { all.append((t, Array(f.dropFirst()))) } } } }
        func get(_ k: String) -> [(t: Double, w: [String])] { l.withLock { all.filter { $0.w.first == k } } }
        func clear() { l.withLock { all = [] } }
    }
    nonisolated(unsafe) static var helper: Process?, input = Pipe(), ref: AppRef!, said = Said()
    static let dir = FileManager.default.temporaryDirectory.appendingPathComponent("glide-targets-\(getpid())")
    static var rounds: Int { ProcessInfo.processInfo.environment["GLIDE_TARGETS"].flatMap(Int.init) ?? 0 }
    static func send(_ s: String) { input.fileHandleForWriting.write(Data((s + "\n").utf8)) }
    override class func setUp() {
        guard rounds > 0 else { return }
        guard AXIsProcessTrusted(), CGPreflightScreenCaptureAccess() else { return print("TARGETS no permission: accessibility \(AXIsProcessTrusted()), pictures \(CGPreflightScreenCaptureAccess())") }
        _ = NSApplication.shared; try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let src = dir.appendingPathComponent("main.swift"), exe = dir.appendingPathComponent("GlideTargetsFixture"); try? fixture.write(to: src, atomically: true, encoding: .utf8)
        let c = Process(); c.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun"); c.arguments = ["swiftc", "-swift-version", "5", src.path, "-o", exe.path]; try? c.run(); c.waitUntilExit()
        let p = Process(), out = Pipe(); p.executableURL = exe; p.standardInput = input; p.standardOutput = out; out.fileHandleForReading.readabilityHandler = { said.read($0.availableData) }
        guard (try? p.run()) != nil else { return }
        helper = p; ref = AppRef(name: "GlideTargetsFixture", bundleID: "", pid: p.processIdentifier)
        for _ in 0..<400 where said.get("ready").isEmpty { usleep(50_000) }; usleep(500_000)
    }
    override class func tearDown() { helper?.terminate(); helper?.waitUntilExit(); try? FileManager.default.removeItem(at: dir) }
    override func setUpWithError() throws { try XCTSkipUnless(Self.rounds > 0, "Set GLIDE_TARGETS to the number of targets"); try XCTSkipUnless(Self.helper?.isRunning == true, "No fixture, or no permission") }

    /// The hands of the loop with the mouse taken out: every event goes to our own window.
    final class Body: ReflexBody, @unchecked Sendable {
        let mac: ReflexMac, new: Bool, q = DispatchQueue(label: "bench.hands", qos: .userInitiated), line: TapLine; var frame = CGRect.zero
        nonisolated(unsafe) static var height = 0.0, origin = CGPoint.zero
        static func post(_ k: CGEventType, _ p: CGPoint) { TargetsBench.send("\(k == .mouseMoved ? "move" : k == .leftMouseDown ? "down" : "up") \(p.x - origin.x) \(height - (p.y - origin.y))") }
        init(_ h: AXHands, new: Bool) { mac = ReflexMac(h); self.new = new; line = TapLine { .init(post: Body.post, here: { CGPoint(x: -1, y: -1) }, isDown: { false }) } }
        var front: pid_t? { TargetsBench.ref.pid }
        func place(of w: CGWindowID, pid: pid_t) -> CGRect? { mac.place(of: w, pid: pid) }
        func under(_ p: CGPoint, pid: pid_t, page: CGRect) -> ReflexUnder {
            // macOS answers nothing for a place beside every screen. The question is asked all the same, and the answer of a plain drawing takes its place.
            _ = mac.under(p, pid: pid, page: page); return .nothing
        }
        func focused(pid: pid_t, window: CGRect) -> ReflexUnder { .silent }
        func bringForward(_ a: AuthorizedAction) async throws -> ActionResult? { nil }
        func lead(_ a: AuthorizedAction, to p: CGPoint, last: CGPoint?) async throws -> ActionResult { ActionResult(ok: false, summary: "", canUndo: false) }
        private func on(_ f: @escaping @Sendable () -> Void) async { await withCheckedContinuation { c in q.async { f(); c.resume() } } }
        func press(_ a: AuthorizedAction, window: CGWindowID, behind: Bool) async throws -> ActionResult {
            guard case .drag(let p, _, _) = a.action else { return ActionResult(ok: false, summary: "", canUndo: false) }
            await on { Self.post(.mouseMoved, p); usleep(12_000); Self.post(.leftMouseDown, p); usleep(16_000); usleep(10_000); Self.post(.leftMouseUp, p); usleep(12_000) }      // as `AXHands.click` does
            return ActionResult(ok: true, summary: "", canUndo: false)
        }
        func tap(_ a: AuthorizedAction) async throws -> ActionResult {
            guard new, case .drag(let p, _, _) = a.action else { return try await press(a, window: 0, behind: false) }
            await on { [self] in _ = line.tap(p, on: q) }; return ActionResult(ok: true, summary: "", canUndo: false)
        }
    }
    /// Everything has to be read, as rings had to be.
    final class Reads: Perception, @unchecked Sendable {
        let inner = LocalPerception(), all: Bool; init(_ a: Bool) { all = a }
        let staysOnThisMac = true
        func begin(_ s: ReflexSetting, _ first: ReflexFrame) { inner.begin(s, first) }
        func see(_ f: ReflexFrame) async -> ReflexSeen { var s = await inner.see(f); if all { s.rules = s.rules.map { $0.map { var x = $0; x.isPlain = false; return x } } }; return s }
        func pressed(_ rule: Int, _ s: Sighting) { inner.pressed(rule, s) }
        func deaf(_ rule: Int) -> Int { inner.deaf(rule) }
    }
    final class No: ApprovalPresenter, @unchecked Sendable { var asked = 0; func ask(_ c: ApprovalCard) async -> Bool { asked += 1; return false } }
    private static func p(_ x: [Double], _ q: Double) -> Double { let s = x.sorted(); return s.isEmpty ? -1 : s[min(s.count - 1, max(0, Int((Double(s.count) * q).rounded(.up)) - 1))] }
    private static func both(_ x: [Double]) -> String { String(format: "%.1f/%.1f", p(x, 0.5), p(x, 0.95)) }

    func testFromAppearingToTheClick() async throws {
        var load = [0.0, 0, 0]; getloadavg(&load, 3); print("TARGETS load \(Int(load[0])), \(Self.rounds) targets each, p50/p95 in ms")
        for (kind, rule) in [("squares", "when green square then click again 60ms"), ("rings", "when #95c3e8 circle min 6 then click again 60ms"), ("rings", "when thing min 6 then click")] { for turn in 0..<4 {
            let new = turn % 2 == 1, stop = StopSignal(), ax = AXEyes(isBlocked: { _ in false }), hands = AXHands(eyes: ax, stop: stop), body = Body(hands, new: new), no = No()
            let eyes = PictureEyes(ax: ax, camera: WindowCamera(), mayPicture: { _ in true }), gate = Gate(presenter: no, eyes: eyes, stop: stop, folder: Self.dir.appendingPathComponent(UUID().uuidString))
            Self.said.clear(); Self.send("load \(kind) \(Self.rounds) \(7 + turn / 2)"); for _ in 0..<300 where Self.said.get("loaded").isEmpty { try? await Task.sleep(nanoseconds: 10_000_000) }
            guard let win = WindowCamera.windows(of: Self.ref.pid).first else { print("TARGETS the window is not listed"); return XCTFail() }
            Body.origin = win.bounds.origin; Body.height = win.bounds.height
            let runner = ReflexRunner(ax: ax, gate: gate, stop: stop, camera: ReflexCamera(), still: WindowCamera(), body: body, sight: { Reads(!new && kind == "rings") }, mayPicture: { _ in true })
            let s = try await ax.look(at: Self.ref), request = Request(text: "Play this game: click every target", origin: .typed, language: .en)
            Task { try? await Task.sleep(nanoseconds: 1_200_000_000); Self.send("begin") }
            let r = await runner.run(try ReflexPlan("90s; 900 presses; \(rule); stop when text \"Finished\""), app: Self.ref, snapshot: s, request: request, live: { true }, show: { _ in true })
            try? await Task.sleep(nanoseconds: 100_000_000)
            // The first target comes up while everything is already watching, like all others.
            let hits = Self.said.get("hit").compactMap { $0.w.last.flatMap(Double.init) }, miss = Self.said.get("miss").count, known = r.shown.indices.map { r.shown[$0] + r.decided[$0] + r.checked[$0] }
            let press = zip(r.sentAt, Self.said.get("event")).map { $1.t - $0 }, n = min(hits.count, known.count, press.count), rest = (0..<n).map { hits[$0] - known[$0] - press[$0] }
            print("TARGETS \(kind) “\(rule)” \(new ? "after " : "before") in all \(Self.both(hits)) mean \(String(format: "%.1f", hits.reduce(0, +) / Double(max(1, hits.count)))) | page draws and the loop comes round \(miss == 0 ? Self.both(rest) : "-") picture \(Self.both(r.shown)) find and read \(Self.both(r.decided)) check \(Self.both(r.checked)) to the press \(Self.both(press)) | \(hits.count) hit, \(miss) wrong, \(no.asked) cards; \(r.line())")
            XCTAssertEqual(hits.count, Self.rounds); XCTAssertEqual(miss, 0)
        } }
        getloadavg(&load, 3); print("TARGETS load at the end \(Int(load[0]))")
    }

    /// One look at a page with 3000 paragraphs. Outside a wait it reads the page's words once, as it always did. What a wait adds is shown beside it.
    func testALongPageIsNotSlower() async throws {
        Self.said.clear(); Self.send("long 3000"); for _ in 0..<600 where Self.said.get("loaded").isEmpty { try? await Task.sleep(nanoseconds: 10_000_000) }
        let ax = AXEyes(isBlocked: { _ in false }); _ = try await ax.look(at: Self.ref); var plain: [Double] = [], waiting: [Double] = []
        for _ in 0..<20 { let t = reflexNow(); _ = try await ax.look(at: Self.ref); plain.append(reflexNow() - t) }
        await ax.change(in: Self.ref, within: 1, naming: nil); _ = try await ax.look(at: Self.ref)
        for _ in 0..<20 { let t = reflexNow(); _ = try await ax.look(at: Self.ref); waiting.append(reflexNow() - t) }
        ax.letGo(); print("TARGETS long page, one look: plain \(Self.both(plain)) ms, while waiting \(Self.both(waiting)) ms")
        XCTAssertLessThan(Self.p(waiting, 0.5), Self.p(plain, 0.5) * 1.3 + 5)
    }
    /// With the real eyes: a window that goes away leaves nothing to compare with, and the wait takes its time.
    func testAClosedWindowLeavesNoGlance() async throws {
        defer { Self.send("open"); usleep(300_000) }
        let ax = AXEyes(isBlocked: { _ in false }), pid = Self.ref.pid; _ = try await ax.look(at: Self.ref); await ax.change(in: Self.ref, within: 1, naming: nil); _ = try await ax.look(at: Self.ref); XCTAssertNotNil(ax.wake.glance(pid))
        Self.said.clear(); Self.send("close"); try? await Task.sleep(nanoseconds: 600_000_000)
        let s = try? await ax.look(at: Self.ref); XCTAssertEqual(s?.window ?? "", ""); XCTAssertNil(ax.wake.glance(pid)); let t = reflexNow(); await ax.change(in: Self.ref, within: 100, naming: "Join"); XCTAssertGreaterThan(reflexNow() - t, 45); ax.letGo()
    }
}
