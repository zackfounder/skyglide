import AppKit
import GlideKit
import XCTest
@testable import GlideActions

/// The whole way over the real screen: Accessibility, ScreenCaptureKit and Vision, on a window of our own that lies behind all others.
/// It never takes the focus and nothing is clicked. No other window is ever in a picture.
final class PictureLiveTests: XCTestCase {
    static let source = #"""
    import Cocoa
    import WebKit
    final class Board: NSView {
        var words: [(String, CGFloat, CGFloat)] = [("New game", 60, 60), ("Réglages", 60, 120), ("Buy coins", 60, 180), ("Quit", 60, 240), ("128", 400, 60), ("Score 1840", 400, 120)]
        override var isFlipped: Bool { true }
        override func draw(_ r: NSRect) {
            NSColor(white: 0.12, alpha: 1).setFill(); bounds.fill()
            for (t, x, y) in words { NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: 18), .foregroundColor: NSColor.white]).draw(at: NSPoint(x: x, y: y)) }
        }
    }
    let app = NSApplication.shared; app.setActivationPolicy(.accessory)
    let w = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 640, height: 440), styleMask: [.titled], backing: .buffered, defer: false); w.title = "Glide picture fixture"
    let all = NSRect(x: 0, y: 0, width: 640, height: 440), board = Board(frame: all), web = WKWebView(frame: all)
    // Lies over the first window. It must never be in its picture.
    let cover = NSPanel(contentRect: NSRect(x: 100, y: 100, width: 420, height: 330), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    cover.contentView = NSTextField(labelWithString: "COVERED UP")
    // Belongs to the first window and hangs over its edge. It must neither be in the picture nor stretch it.
    let child = NSPanel(contentRect: NSRect(x: 100, y: 100, width: 300, height: 120), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    child.contentView = NSTextField(labelWithString: "CHILD PANEL"); child.sharingType = .none
    let page = """
    <title>Canvas</title><body style="margin:0"><canvas id=c width=640 height=440></canvas><script>const c = document.getElementById('c').getContext('2d');
    c.fillStyle = '#222'; c.fillRect(0, 0, 640, 440); c.fillStyle = '#fff'; c.font = '20px sans-serif'; c.fillText('Start level', 80, 100); c.fillText('Niveau supérieur', 80, 160); c.fillText('Pay now', 80, 220)</script>
    """
    func show(_ mode: String) {
        let v = NSView(frame: all); w.contentView = v
        switch mode {
        case "game": board.words[0].0 = "New game"; board.needsDisplay = true; v.addSubview(board)
        case "change": board.words[0].0 = "Sell game"; board.needsDisplay = true; v.addSubview(board)
        case "secret": v.addSubview(board); let s = NSSecureTextField(string: "hunter2"); s.frame = NSRect(x: 60, y: 20, width: 200, height: 24); v.addSubview(s)
        case "web": web.loadHTMLString(page, baseURL: nil); v.addSubview(web)
        case "plain": for i in 0..<40 { let b = NSButton(title: "Button \(i)", target: nil, action: nil); b.frame = NSRect(x: 10 + (i % 5) * 120, y: 10 + (i / 5) * 50, width: 110, height: 30); v.addSubview(b) }
        case "cover": cover.setFrameOrigin(NSPoint(x: w.frame.minX + 40, y: w.frame.minY + 40)); cover.order(.above, relativeTo: w.windowNumber)
        case "uncover": cover.orderOut(nil)
        case "child": child.sharingType = .readOnly; child.setFrameOrigin(NSPoint(x: w.frame.maxX - 100, y: w.frame.minY + 60)); w.addChildWindow(child, ordered: .above)
        case "unshared": child.sharingType = .none; child.setFrameOrigin(NSPoint(x: w.frame.minX + 40, y: w.frame.minY + 60)); w.addChildWindow(child, ordered: .above)
        case "orphan": w.removeChildWindow(child); child.orderOut(nil)
        case "note": let t = NSTextField(wrappingLabelWithString: String(repeating: "One long text. ", count: 40)); t.frame = all; v.addSubview(t)
        case "text": let t = NSTextView.scrollableTextView(); t.frame = all; v.addSubview(t)
        default: break
        }
    }
    show("game"); w.orderBack(nil); print("ready"); fflush(stdout)
    DispatchQueue.global().async { while let l = readLine() { DispatchQueue.main.async { if ["cover", "uncover", "child", "unshared", "orphan"].contains(l) { let c = w.contentView; show(l); w.contentView = c } else { show(l) } } }; exit(0) }
    app.run()
    """#
    static var helper: Process?, input = Pipe()
    nonisolated(unsafe) static var ref: AppRef!

    override class func setUp() {
        guard AXIsProcessTrusted(), CGPreflightScreenCaptureAccess() else { return }
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("glide-picture-\(getpid())")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let src = dir.appendingPathComponent("main.swift"), exe = dir.appendingPathComponent("GlidePictureFixture")
        try? source.write(to: src, atomically: true, encoding: .utf8)
        let c = Process(); c.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun"); c.arguments = ["swiftc", "-swift-version", "5", src.path, "-o", exe.path]
        try? c.run(); c.waitUntilExit()
        let p = Process(); p.executableURL = exe; p.standardInput = input; p.standardOutput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }
        helper = p; ref = AppRef(name: "GlidePictureFixture", bundleID: "", pid: p.processIdentifier)
        for _ in 0..<100 where AX.window(of: AX.app(p.processIdentifier)) == nil { usleep(50_000) }
        usleep(300_000)
    }
    override class func tearDown() {
        helper?.terminate(); helper?.waitUntilExit()
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appendingPathComponent("glide-picture-\(getpid())"))
    }
    override func setUpWithError() throws {
        try XCTSkipUnless(AXIsProcessTrusted() && CGPreflightScreenCaptureAccess(), "This process may not use Accessibility or see the screen")
        try XCTSkipUnless(Self.helper?.isRunning == true, "The helper app did not start")
    }
    private let ax = AXEyes(isBlocked: { $0 == "com.blocked" })
    private lazy var eyes = PictureEyes(ax, mayPicture: { _ in true })
    private func show(_ mode: String) { Self.input.fileHandleForWriting.write(Data((mode + "\n").utf8)); usleep(250_000) }
    private func ms(_ f: () async throws -> Void) async rethrows -> Double { let a = DispatchTime.now().uptimeNanoseconds; try await f(); return Double(DispatchTime.now().uptimeNanoseconds - a) / 1e6 }
    private func words(_ s: Snapshot) -> [String] { s.elements.filter(\.isFromPicture).map(\.label) }

    func testAReadsAGameInTheBackground() async throws {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        show("game"); var s: Snapshot!
        let first = try await ms { s = try await self.eyes.look(at: Self.ref) }
        print("PICTURE LIVE first look, with everything still to load: \(Int(first)) ms, 1 time\n" + s.text)
        XCTAssertEqual(Set(words(s)), ["New game", "Réglages", "Buy coins", "Quit", "128", "Score 1840"])
        // Where the helper has drawn it, on this screen at its own scale: 60 points in, 60 below the title bar.
        let w = try XCTUnwrap(AX.window(of: AX.app(Self.ref.pid)).flatMap(AX.frame)), f = try XCTUnwrap(s.elements.first { $0.label == "New game" }?.frame), bar = w.height - 440
        XCTAssertEqual(f.minX, w.minX + 60, accuracy: 5); XCTAssertEqual(f.midY, w.minY + bar + 60 + 11, accuracy: 5)
        XCTAssertEqual(NSWorkspace.shared.frontmostApplication?.processIdentifier, front)
    }
    func testAWindowOnTopIsNotInThePicture() async throws {
        show("game"); show("cover"); defer { show("uncover") }
        let w = try XCTUnwrap(AX.window(of: AX.app(Self.ref.pid)).flatMap(AX.frame)), shot = await WindowCamera().take(pid: Self.ref.pid, frame: w), p = try XCTUnwrap(shot)
        XCTAssert(WindowCamera.windows(of: Self.ref.pid).count == 2, "the cover is there")
        let read = await PictureReader.read(p), t = try XCTUnwrap(read).map(\.label)
        XCTAssert(t.contains("Buy coins")); XCTAssertFalse(t.contains { $0.contains("COVERED") })
        let none = await WindowCamera().take(pid: Self.ref.pid, frame: w.offsetBy(dx: 30, dy: 0)); XCTAssertNil(none)
        let other = await WindowCamera().take(pid: getpid(), frame: w); XCTAssertNil(other, "the window of another app")
    }
    func testAChildPanelIsNotInThePictureAndMovesNothing() async throws {
        show("game"); let w = try XCTUnwrap(AX.window(of: AX.app(Self.ref.pid)).flatMap(AX.frame)), camera = WindowCamera()
        let a = await camera.take(pid: Self.ref.pid, frame: w), alone = try XCTUnwrap(a)
        show("child"); defer { show("orphan") }
        XCTAssertEqual(WindowCamera.windows(of: Self.ref.pid).count, 2, "the panel is there")
        for c in [camera, WindowCamera()] {
            let shot = await c.take(pid: Self.ref.pid, frame: w), p = try XCTUnwrap(shot), one = await PictureReader.read(alone), two = await PictureReader.read(p)
            XCTAssertEqual(try XCTUnwrap(two).map(\.label), try XCTUnwrap(one).map(\.label)); XCTAssertEqual(try XCTUnwrap(two?.first { $0.label == "Quit" }).box.midX, try XCTUnwrap(one?.first { $0.label == "Quit" }).box.midX, accuracy: 0.002)
        }
    }
    /// A window that the app keeps out of pictures still catches the click, so it must count as lying on top.
    func testAWindowThatHidesFromPicturesStillCovers() async throws {
        show("game"); show("unshared"); defer { show("orphan") }
        let seen = WindowCamera.windows(of: Self.ref.pid), all = WindowCamera.windows(of: Self.ref.pid, all: true)
        XCTAssertEqual(seen.count, 1); XCTAssertEqual(all.count, 2); XCTAssertNotEqual(all.first?.id, seen.first?.id)
    }
    func testOneLongTextIsAnOrdinaryWindow() async throws { show("note"); defer { show("game") }; _ = try await eyes.look(at: Self.ref); XCTAssertEqual(eyes.taken, 0) }
    func testAChangedLabelIsSeenAndTheOldOneIsGone() async throws {
        show("game"); let s = try await eyes.look(at: Self.ref), e = try XCTUnwrap(s.elements.first { $0.label == "New game" }), q = try XCTUnwrap(s.elements.first { $0.label == "Quit" })
        let there = try await eyes.find(e, in: s); XCTAssertEqual(there.spot.midX, e.frame!.midX, accuracy: 1)
        show("change")
        await XCTAssertThrowsAsync({ _ = try await self.eyes.find(e, in: s) }, notFound)
        _ = try await eyes.find(q, in: s)
        let t = try await eyes.look(at: Self.ref); XCTAssert(words(t).contains("Sell game")); XCTAssertEqual(t.elements.first { $0.label == "Quit" }?.id, q.id)
    }
    /// The picture for the model, a place in it, and the last check before the mouse, which is never used here.
    func testAPlaceIsFoundAgainAndNotOnceItSaysSomethingElse() async throws {
        show("game"); var g: Sight!; let t0 = try await ms { g = try await self.eyes.see(Self.ref) }
        let s = try await eyes.look(at: Self.ref), f = try XCTUnwrap(s.elements.first { $0.label == "New game" }?.frame), w = try XCTUnwrap(AX.window(of: AX.app(Self.ref.pid)).flatMap(AX.frame))
        let q = CGPoint(x: (f.midX - w.minX) / w.width * CGFloat(g.width), y: (f.midY - w.minY) / w.height * CGFloat(g.height)), t = try await eyes.aim(.tap, [.pixel(q)], what: "New game", sight: g.id, in: s)
        XCTAssertEqual(t.path[0].at.x, f.midX, accuracy: 1); XCTAssertEqual(t.path[0].at.y, f.midY, accuracy: 1); XCTAssert(t.path[0].words.contains("New game"), "\(t.path[0].words)")
        let t1 = try await ms { let c = try await self.eyes.confirm(t, in: s); XCTAssertEqual(c.path[0].x, f.midX, accuracy: 1) }
        print("PICTURE LIVE for the model: \(Int(t0)) ms, \(g.jpeg.count / 1000) kB, \(g.width) x \(g.height); last check \(Int(t1)) ms, 1 time")
        show("change"); await XCTAssertThrowsAsync({ _ = try await self.eyes.confirm(t, in: s) }, notFound)
        show("secret"); await XCTAssertThrowsAsync({ _ = try await self.eyes.see(Self.ref) }, unsupported); show("game")
    }
    func testAPasswordFieldForbidsThePicture() async throws {
        show("secret"); defer { show("game") }
        let s = try await eyes.look(at: Self.ref); XCTAssertEqual(eyes.taken, 0); XCTAssert(words(s).isEmpty); XCTAssertFalse(s.text.contains("hunter"))
    }
    func testACanvasPage() async throws {
        show("web"); defer { show("game") }
        var s: Snapshot!
        for _ in 0..<20 { s = try await eyes.look(at: Self.ref); if !words(s).isEmpty { break }; usleep(150_000) }
        print("PICTURE LIVE canvas page\n" + s.text)
        XCTAssertEqual(words(s), ["Start level", "Niveau supérieur", "Pay now"]); XCTAssert(s.elements.filter(\.isFromPicture).allSatisfy(\.isWeb))
    }
    func testOrdinaryWindowsAndTimes() async throws {
        func line(_ name: String, _ t: [Double]) { let t = t.sorted(); print(String(format: "PICTURE LIVE %@: median %.1f, worst %.1f ms, %d times", name, t[t.count / 2], t.last!, t.count)) }
        for mode in ["plain", "text"] {
            show(mode); var a: [Double] = [], b: [Double] = []
            for _ in 0..<30 { a.append(try await ms { _ = try await self.ax.look(at: Self.ref) }); b.append(try await ms { _ = try await self.eyes.look(at: Self.ref) }) }
            XCTAssertEqual(eyes.taken, 0, mode); line("ordinary window (\(mode)), ordinary eyes", a); line("ordinary window (\(mode)), both pairs of eyes", b)
        }
        // The decision alone, on a tree of 600 nodes.
        let w = try XCTUnwrap(AX.window(of: AX.app(Self.ref.pid))), raw = try XCTUnwrap(RawElement(w)), root = Node(w, raw, name: nil, label: "", web: false, visible: true)
        root.children = (0..<600).map { _ in Node(w, raw, name: "button", label: "Go", web: false, visible: true) }
        let entries = Walker().entries(root); var d: [Double] = []
        for _ in 0..<100 { let t = DispatchTime.now().uptimeNanoseconds; let v = Survey(root, entries, area: nil, holdsSecret: false, cutShort: false, loading: false); d.append(Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6); XCTAssertFalse(v.isPoor) }
        line("the decision, 600 elements, debug build", d)
        show("game"); var fresh: [Double] = [], still: [Double] = [], shot: [Double] = []
        let camera = WindowCamera(), frame = try XCTUnwrap(AX.frame(w))
        for _ in 0..<20 { shot.append(await ms { _ = await camera.take(pid: Self.ref.pid, frame: frame) }) }
        for _ in 0..<10 { let e = PictureEyes(ax, mayPicture: { _ in true }); fresh.append(try await ms { _ = try await e.look(at: Self.ref) }) }
        _ = try await eyes.look(at: Self.ref); let read = eyes.read
        for _ in 0..<20 { still.append(try await ms { _ = try await self.eyes.look(at: Self.ref) }) }
        XCTAssertEqual(eyes.read, read, "a still window is not read twice")
        line("taking the picture", shot); line("look at a window met for the first time", fresh); line("look at a window that has not changed", still)
        // Every time with another label, so every time a new reading.
        var changed: [Double] = []; let before = eyes.read
        for i in 0..<10 { show(i % 2 == 0 ? "change" : "game"); changed.append(try await ms { _ = try await self.eyes.look(at: Self.ref) }) }
        XCTAssertEqual(eyes.read - before, 10); line("look at a window that has changed", changed)
    }
}
