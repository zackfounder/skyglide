import AppKit
@_spi(GlideSafety) import GlideKit
import XCTest
@testable import GlideActions

/// Real date and time fields of WebKit, in a helper window of our own behind all others. It takes neither the screen, the mouse nor the keyboard:
/// keys are sent to the helper alone, and the helper behaves as if it were in front.
final class DateFieldTests: XCTestCase {
    private static let source = ##"""
    import Cocoa
    import WebKit
    let html = """
    <title>Dates</title><body style="font:14px sans-serif"><p><label for=d>Day</label> <input type=date id=d></p><p><input type=time id=t aria-label=Clock></p><p><input type=datetime-local id=l aria-label=Both></p>
    <p><input type=date id=x aria-label=Stubborn oninput="this.value=''"></p><p><input type=date id=o aria-label=Off disabled></p><p><input id=n aria-label=Name></p><button onclick="window.sent=1">Submit</button></body>
    """
    final class Win: NSWindow { override var isKeyWindow: Bool { true }; override var isMainWindow: Bool { true }; override var canBecomeKey: Bool { true } }
    final class App: NSApplication {
        weak var win: NSWindow?; weak var web: NSView?
        override var keyWindow: NSWindow? { win }; override var mainWindow: NSWindow? { win }; override var isActive: Bool { true }
        override var accessibilityFocusedUIElement: Any? { web?.accessibilityFocusedUIElement }
        override func sendEvent(_ e: NSEvent) { if e.type == .keyDown { win?.firstResponder?.keyDown(with: e) } else if e.type == .keyUp { win?.firstResponder?.keyUp(with: e) } else { super.sendEvent(e) } }
    }
    let app = App.shared as! App; app.setActivationPolicy(.accessory)
    let w = Win(contentRect: NSRect(x: 40, y: 40, width: 500, height: 400), styleMask: [.titled], backing: .buffered, defer: false); w.title = "Dates"
    let web = WKWebView(frame: w.contentView!.bounds); w.contentView!.addSubview(web); web.loadHTMLString(html, baseURL: nil)
    app.win = w; app.web = web; w.orderBack(nil); w.makeFirstResponder(web); NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: w)
    DispatchQueue.global().async { while let l = readLine() { DispatchQueue.main.async { web.evaluateJavaScript(l) { r, _ in print(r ?? ""); fflush(stdout) } } }; exit(0) }
    app.run()
    """##
    nonisolated(unsafe) private static var helper: Process?, ref: AppRef!
    private static let input = Pipe(), output = Pipe(), folder = FileManager.default.temporaryDirectory.appendingPathComponent("glide-dates-\(getpid())")

    /// Why the screen is not free for this class, or nil. A person at the Mac changes the window, the Space and the cursor under it, and a result from then says nothing.
    /// Before the start nothing may have been touched for a minute. After that only the mouse and the app in front tell, because the keys sent to the helper count as keys of the Mac.
    private static func taken() -> String? {
        if (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true { return "The screen is locked" }
        func since(_ t: CGEventType) -> Double { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: t) }
        if let b = began {
            if [CGEventType.mouseMoved, .leftMouseDown, .leftMouseDragged, .rightMouseDown, .scrollWheel].map(since).min()! < Date().timeIntervalSince(b.at) { return "Someone took the mouse" }
            if NSWorkspace.shared.frontmostApplication?.processIdentifier != b.front { return "Another app came to the front" }
        } else if case let s = since(CGEventType(rawValue: ~0)!), s < 60 { return "Someone uses the Mac, last key or mouse \(Int(s)) s ago" }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); p.arguments = ["-x", "tart"]; p.standardOutput = FileHandle.nullDevice
        try? p.run(); p.waitUntilExit(); return p.terminationStatus == 0 ? "A virtual Mac runs" : nil
    }
    nonisolated(unsafe) private static var began: (at: Date, front: pid_t?)?, busy: String?
    /// Asked after each step, so that a hand on the Mac in the middle of a test ends it as skipped and not as a fault.
    private func stillFree() throws { if let t = Self.busy ?? Self.taken() { throw XCTSkip("\(t). This class needs a free screen and says nothing about date fields now") } }

    override class func setUp() {
        guard AXIsProcessTrusted() else { return }
        busy = taken(); guard busy == nil else { return }
        began = (Date(), NSWorkspace.shared.frontmostApplication?.processIdentifier)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let src = folder.appendingPathComponent("main.swift"), exe = folder.appendingPathComponent("GlideDates"), c = Process(), p = Process()
        try? source.write(to: src, atomically: true, encoding: .utf8)
        c.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun"); c.arguments = ["swiftc", "-swift-version", "5", src.path, "-o", exe.path]; try? c.run(); c.waitUntilExit()
        p.executableURL = exe; p.standardInput = input; p.standardOutput = output
        guard c.terminationStatus == 0, (try? p.run()) != nil else { return }
        helper = p; ref = AppRef(name: "GlideDates", bundleID: "", pid: p.processIdentifier)
        for _ in 0..<400 where AX.window(of: AX.app(p.processIdentifier)) == nil { usleep(50_000) }
        usleep(900_000)
    }
    override class func tearDown() { helper?.terminate(); helper?.waitUntilExit(); helper = nil; ref = nil; try? FileManager.default.removeItem(at: folder) }
    override func setUpWithError() throws { try XCTSkipUnless(AXIsProcessTrusted(), "This process has no Accessibility permission"); try stillFree(); try XCTSkipUnless(Self.ref != nil, "The helper app did not start") }

    private let eyes = AXEyes(isBlocked: { _ in false })
    private lazy var hands = AXHands(eyes: eyes, stop: StopSignal())
    /// The page's own word, for the test only.
    private func js(_ s: String) -> String { Self.input.fileHandleForWriting.write(Data((s + "\n").utf8)); return String(decoding: Self.output.fileHandleForReading.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
    private func look() async throws -> Snapshot {
        for _ in 0..<200 { let s = try await eyes.look(at: Self.ref); if s.elements.contains(where: { $0.role == "date" && $0.label == "Both" }) { return s }; usleep(50_000) }
        try stillFree(); return try await eyes.look(at: Self.ref)
    }
    private func set(_ field: String, _ v: String) async throws -> ActionResult {
        let s = try await look(), e = try XCTUnwrap(s.elements.first { $0.role == "date" && $0.label == field }, s.text)
        let r = try await hands.perform(allow(.setText(element: e.id, v), s)); try stillFree(); return r
    }
    private func shown(_ field: String) async throws -> String? { try await look().elements.first { $0.role == "date" && $0.label == field }?.value }

    func testADateArrivesWhateverTheOrderOfThePage() async throws {
        let empty = try await shown("Day"); XCTAssertEqual(empty, "", "an empty field must not look like today")
        let r = try await set("Day", "2012-10-09"); XCTAssertTrue(r.ok, r.summary); XCTAssertEqual(js("document.getElementById('d').value"), "2012-10-09"); XCTAssertTrue(r.summary.contains("9 October 2012"), r.summary)
        let again = try await set("Day", "1999-12-31"); XCTAssertTrue(again.ok, again.summary); XCTAssertEqual(js("document.getElementById('d').value"), "1999-12-31")
        let now = try await shown("Day"); XCTAssertEqual(now, "1999-12-31")
        let s = try await look(); XCTAssertNotNil(s.text.range(of: "order (month day year|day month year|year month day)", options: .regularExpression), s.text)
    }
    func testATimeArrivesInBothHalvesOfTheDay() async throws {
        for (v, t) in [("09:22", "09:22"), ("9:22 PM", "21:22"), ("00:05", "00:05"), ("12:00", "12:00"), ("00:00", "00:00")] {
            let r = try await set("Clock", v); XCTAssertTrue(r.ok, r.summary); XCTAssertEqual(js("document.getElementById('t').value"), t)
            let s = try await shown("Clock"); XCTAssertEqual(s, t)
        }
    }
    /// Noon and midnight show the same numbers, so nothing on the way says when the digits have arrived.
    func testNoonAndMidnightManyTimes() async throws {
        for i in 0..<12 { let v = i % 2 == 0 ? "12:00" : "00:00", r = try await set("Clock", v); XCTAssertTrue(r.ok, "\(i) \(r.summary)"); XCTAssertEqual(js("document.getElementById('t').value"), v, "\(i)") }
    }
    func testADateWithATime() async throws {
        let r = try await set("Both", "2012-10-09 21:05"); XCTAssertTrue(r.ok, r.summary); XCTAssertEqual(js("document.getElementById('l').value"), "2012-10-09T21:05")
    }
    func testWhatDoesNotArriveIsSaid() async throws {
        let r = try await set("Stubborn", "2012-10-09"); XCTAssertFalse(r.ok, r.summary); XCTAssertTrue(r.summary.contains("Do not send or submit"), r.summary)
        let time = try await set("Day", "14:05"); XCTAssertFalse(time.ok, "a date has no place for a time")
        let off = try await set("Off", "2012-10-09"); XCTAssertFalse(off.ok)
        XCTAssertEqual(js("document.getElementById('n').value + (window.sent || 0)"), "0", "nothing was typed elsewhere and nothing was sent")
    }
}
