import AppKit
@_spi(GlideSafety) import GlideKit
import XCTest
@testable import GlideActions

/// Long lists, scrolling parts inside a page, sliders and spinners, on a page of our own in a helper window behind the others.
class ControlsTests: XCTestCase {
    static let source = ##"""
    import Cocoa
    import WebKit
    func many(_ n: Int, _ f: (Int) -> String) -> String { (1...n).map(f).joined() }
    let html = """
    <title>Controls</title><style>body{font:13px sans-serif}</style><script>function log(k,v){document.getElementById('log').textContent='Log '+k+' '+v} function sc(k,v){document.getElementById('sc').textContent='Moved '+k+' '+(v>200?'far':v>0?'bit':'top')}</script>
    <p id=log>Log none</p><p id=sc>Moved none</p>
    <table role=grid aria-label="Bills"><tr><th>Who</th><th>Sum</th></tr><tr onclick="log('bill','open')"><td>Invoice Dupont</td><td>40</td></tr><tr><td>Invoice Martin</td><td>12</td></tr></table>
    <textarea aria-label="Long text" rows=3 cols=30 onscroll="sc('text',this.scrollTop)">\(many(400) { "word\($0) " })zebra</textarea>
    <ul aria-label="Lines" style="height:60px;width:200px;overflow:auto" onscroll="sc('lines',this.scrollTop)">\(many(60) { "<li>Line \($0)</li>" })<li>Last giraffe</li></ul>
    <select size=4 aria-label="Cities" onchange="log('city',this.value)">\(many(200) { "<option>City \($0)</option>" })</select>
    <select multiple size=4 aria-label="Several" onchange="log('several',[...this.selectedOptions].map(o=>o.value).join('+'))">\(many(20) { "<option>Pick \($0)</option>" })</select>
    <input type=number aria-label="Amount" value=3 min=0 max=50 oninput="log('amount',this.value)">
    <input type=range aria-label="Loudness" value=20 min=0 max=100 oninput="log('loud',this.value)">
    <input type=range aria-label="Fine" value=0.2 min=0 max=1 step=0.01 oninput="log('fine',this.value)">
    <input type=number aria-label="CVC" value=911>
    <div role=slider tabindex=0 aria-label="Aria slide" aria-valuenow=5 aria-valuemin=0 aria-valuemax=20 onkeydown="let v=+this.getAttribute('aria-valuenow'); if(event.key=='ArrowRight'||event.key=='ArrowUp')v++; if(event.key=='ArrowLeft'||event.key=='ArrowDown')v--; this.setAttribute('aria-valuenow',v); log('aria',v)">S</div>
    <div role=spinbutton tabindex=0 aria-label="Aria spin" aria-valuenow=5 aria-valuemin=0 aria-valuemax=20 onkeydown="let v=+this.getAttribute('aria-valuenow'); if(event.key=='ArrowUp')v++; if(event.key=='ArrowDown')v--; this.setAttribute('aria-valuenow',v); log('spin',v)">P</div>
    <div role=listbox aria-label="Fruits" style="height:50px;overflow:auto">\(many(40) { "<div role=option tabindex=-1 aria-selected=false onclick=\"this.setAttribute('aria-selected','true');log('fruit',\($0))\">Fruit \($0)</div>" })</div>
    <script>function setup(){let d=document.getElementById('setup');d.hidden=false;document.addEventListener('pointerdown',function f(e){let b=d.getBoundingClientRect();if(e.clientX>=b.left&&e.clientX<=b.right&&e.clientY>=b.top&&e.clientY<=b.bottom)return;d.hidden=true;log('setup','closed');document.removeEventListener('pointerdown',f,true)},true)}</script>
    <button onclick="setup()">Open setup</button>
    <div id=setup hidden role=dialog aria-label="Setup" style="border:1px solid;width:300px" onchange="log('level',event.target.value)">\(many(8) { "<span style=\"position:relative;display:inline-block;width:30px\"><input type=radio name=level id=l\($0) value=\($0) style=\"position:absolute;width:1px;height:1px;margin:-1px;overflow:hidden;clip:rect(0,0,0,0);appearance:none\"><label for=l\($0)>\($0)</label></span>" })<button onclick="log('begin',document.querySelector('[name=level]:checked')?.value)">Begin</button><input type=checkbox aria-label="Remind me" onclick="event.stopPropagation();log('remind',this.checked)" onchange="event.stopPropagation()"></div>
    """
    if CommandLine.arguments.count > 1 { print(html); exit(0) }
    let app = NSApplication.shared; app.setActivationPolicy(.accessory)
    let w = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 700, height: 700), styleMask: [.titled], backing: .buffered, defer: false); w.title = "Controls fixture"
    let v = w.contentView!, web = WKWebView(frame: NSRect(x: 0, y: 0, width: 700, height: 640)); v.addSubview(web); web.loadHTMLString(html, baseURL: nil)
    let slider = NSSlider(value: 3, minValue: 0, maxValue: 10, target: nil, action: nil); slider.frame = NSRect(x: 10, y: 660, width: 150, height: 20); slider.setAccessibilityLabel("Volume"); v.addSubview(slider)
    let step = NSStepper(frame: NSRect(x: 200, y: 655, width: 20, height: 28)); step.maxValue = 20; step.doubleValue = 4; step.increment = 2; step.setAccessibilityLabel("Copies"); v.addSubview(step)
    for (i, (n, e)) in [("Leaving", NSDatePicker.ElementFlags.yearMonthDay), ("Alarm", .hourMinute), ("Meeting", [.yearMonthDay, .hourMinute])].enumerated() {
        let d = NSDatePicker(frame: NSRect(x: 240 + i * 150, y: 655, width: 145, height: 26)); d.datePickerStyle = .textField; d.datePickerElements = e; d.dateValue = Calendar.current.date(from: DateComponents(year: 2027, month: 7, day: 31, hour: 14, minute: 5))!; d.setAccessibilityLabel(n); v.addSubview(d)
    }
    w.orderBack(nil)
    DispatchQueue.global().async { while readLine() != nil {}; exit(0) }
    app.run()
    """##
    static var helper: Process?, input = Pipe()
    nonisolated(unsafe) static var ref: AppRef!
    class var isChrome: Bool { false }
    static var folder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("glide-controls-\(getpid())") }

    override class func setUp() {
        guard AXIsProcessTrusted(), let exe = build() else { return }
        let p = Process(); p.executableURL = exe; p.standardInput = input; p.standardOutput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }
        helper = p; ref = AppRef(name: "GlideControls", bundleID: "", pid: p.processIdentifier)
        for _ in 0..<100 where AX.window(of: AX.app(p.processIdentifier)) == nil { usleep(50_000) }
        usleep(900_000)
    }
    static func build() -> URL? {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let src = folder.appendingPathComponent("main.swift"), exe = folder.appendingPathComponent("GlideControls")
        try? source.write(to: src, atomically: true, encoding: .utf8)
        let c = Process(); c.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun"); c.arguments = ["swiftc", "-swift-version", "5", src.path, "-o", exe.path]
        try? c.run(); c.waitUntilExit(); return c.terminationStatus == 0 ? exe : nil
    }
    override class func tearDown() { helper?.terminate(); helper?.waitUntilExit(); helper = nil; ref = nil; try? FileManager.default.removeItem(at: folder) }

    let eyes = AXEyes(isBlocked: { _ in false })
    lazy var hands = AXHands(eyes: eyes, stop: StopSignal())
    override func setUpWithError() throws {
        try XCTSkipUnless(AXIsProcessTrusted(), "This process has no Accessibility permission")
        try XCTSkipUnless(Self.ref != nil, "The helper app did not start")
    }
    func look(_ focus: Set<String> = []) async throws -> Snapshot {
        for _ in 0..<40 { let s = try await WorkingFor.$focus.withValue(focus) { try await eyes.look(at: Self.ref) }; if s.text.contains("Long text") { return s }; usleep(50_000) }
        return try await eyes.look(at: Self.ref)
    }
    func id(_ s: Snapshot, _ role: String, _ label: String, line: UInt = #line) throws -> Int { try XCTUnwrap(s.elements.first { $0.role == role && $0.label == label }, "\(role) \(label) in\n\(s.text)", line: line).id }
    func act(_ a: Action, _ s: Snapshot) async throws -> ActionResult { try await hands.perform(allow(a, s)) }
    func says(_ t: String, line: UInt = #line) async throws {
        var s = try await look(); for _ in 0..<20 where !s.text.contains(t) { usleep(50_000); s = try await look() }
        XCTAssert(s.text.contains(t), "\(t) in\n\(s.text.split(separator: "\n").filter { $0.contains("Log ") || $0.contains("Moved ") })", line: line)
    }

    func testAnItemFarDownAListIsListedByItsNameAndChosen() async throws {
        let s = try await look(["city", "187"]), n = try id(s, "option", "City 187"), r = try await act(.press(element: n), s)
        XCTAssert(r.ok, r.summary); try await says("Log city City 187")
        let t = try await look(["187"]); XCTAssert(t.text.contains("option \"City 187\" selected"), t.text)
        XCTAssertFalse(s.elements.contains { $0.role == "option" && $0.label.hasPrefix("Line") }, "plain list items cannot be chosen")
    }
    func testSeveralOptionsAndDrawnOptions() async throws {
        var s = try await look(["pick"]); _ = try await act(.press(element: id(s, "option", "Pick 3")), s)
        s = try await look(["pick"]); _ = try await act(.press(element: id(s, "option", "Pick 9")), s); try await says("Log several Pick 3+Pick 9")
        s = try await look(["fruit", "33"]); let r = try await act(.press(element: id(s, "option", "Fruit 33")), s); XCTAssert(r.ok, r.summary); try await says("Log fruit 33")
    }
    func testHowLongALookAtLongListsTakes() async throws {
        _ = try await look(); var t: [Double] = []; for _ in 0..<20 { let a = Date(); _ = try await eyes.look(at: Self.ref); t.append(Date().timeIntervalSince(a) * 1000) }
        t.sort(); print("LOOK at long lists: p50 \(Int(t[9])) ms, max \(Int(t[19])) ms"); XCTAssertLessThan(t[9], 400)
    }
    func testTheLastWordOfALongTextIsReadWithoutScrolling() async throws {
        let s = try await look(); XCTAssert(s.elements.contains { $0.label == "Long text" && ($0.value ?? "").hasSuffix("zebra") }); XCTAssert(s.text.contains("zebra"), s.text)
    }
    func testATextAreaAndAListInsideThePageScroll() async throws {
        // A hidden Chrome window sends its page no scroll events, so there the hands' own word counts: it is only given when the content has moved.
        func go(_ role: String, _ label: String, _ lines: Int, _ said: String) async throws {
            let s = try await look(), r = try await act(.scroll(element: id(s, role, label), lines: lines), s); XCTAssert(r.ok && r.summary.hasPrefix("Scrolled"), "\(label) \(lines): \(r.summary)")
            if Self.isChrome { try await Task.sleep(for: .milliseconds(700)) } else { try await says("Moved " + said) }
        }
        try await go("list", "Lines", 1000, "lines far"); try await go("list", "Lines", -1000, "lines top"); try await go("list", "Lines", 5, "lines bit")
        try needsKeys(); try await go("textarea", "Long text", 1000, "text far")
        let s = try await look(), r = try await act(.scroll(element: id(s, "textarea", "Long text"), lines: 1000), s); XCTAssert(r.summary.contains("did not scroll"), r.summary)
        try await go("textarea", "Long text", -1000, "text top")
    }
    /// Chrome drops keys while macOS keeps it hidden, which it does on some starts and not on others.
    func needsKeys() throws { try XCTSkipIf(Self.isChrome && AX.element(AX.app(Self.ref.pid), kAXFocusedWindowAttribute) == nil, "This start of Chromium has no window that takes keys") }
    func testSlidersAndSpinnersTakeANumber() async throws {
        try needsKeys()
        for (role, label, to, log) in [("slider", "Fine", "0.73", "Log fine 0.73"), ("slider", "Fine", "50%", "Log fine 0.5"), ("slider", "Loudness", "73", "Log loud 73"), ("slider", "Aria slide", "9", "Log aria 9"), ("slider", "Aria slide", "2", "Log aria 2"), ("stepper", "Aria spin", "8", "Log spin 8"), (Self.isChrome ? "stepper" : "field", "Amount", "12", "Log amount 12")] {
            let s = try await look(), r = try await act(.setText(element: id(s, role, label), to), s); XCTAssert(r.ok, "\(label): \(r.summary)"); try await says(log)
        }
        if !Self.isChrome { for (role, label, to) in [("slider", "Volume", "7"), ("stepper", "Copies", "10"), ("stepper", "Copies", "6")] {
            let s = try await look(), r = try await act(.setText(element: id(s, role, label), to), s); XCTAssert(r.ok, "\(label): \(r.summary)")
            let t = try await look(); XCTAssertEqual(t.elements.first { $0.label == label }?.value, to, label)
        } }
    }
    /// A native date field answers with a moment, not with words. In July, so that summer time counts.
    func testANativeDateFieldSaysItsDate() async throws {
        try XCTSkipIf(Self.isChrome, "native fields only")
        let s = try await look()
        for (label, says) in [("Leaving", "2027-07-31"), ("Alarm", "14:05"), ("Meeting", "2027-07-31 14:05")] { XCTAssertEqual(s.elements.first { $0.role == "date" && $0.label == label }?.value, says, s.text) }
    }
    func testASliderSaysWhereItEndedAndTakesNoWords() async throws {
        let s = try await look(), n = try id(s, "slider", "Loudness")
        let was = try XCTUnwrap(s.elements.first { $0.id == n }?.value)
        let far = try await act(.setText(element: n, "400"), s); XCTAssertFalse(far.ok); XCTAssert(far.summary.contains("from 0 to 100"), far.summary)
        let kept = try await look(); XCTAssertEqual(kept.elements.first { $0.id == n }?.value, was, "a number off the scale moves nothing")
        let fine = try await look(), over = try await act(.setText(element: id(fine, "slider", "Fine"), "50"), fine); XCTAssertFalse(over.ok, "50 on a slider from 0 to 1 is not full")
        await XCTAssertThrowsAsync({ try await self.act(.setText(element: n, "nan"), s) }, unsupported)
        await XCTAssertThrowsAsync({ try await self.act(.setText(element: n, "loud"), s) }, unsupported)
        await XCTAssertThrowsAsync({ try await self.act(.appendText(element: n, "5"), s) }, unsupported)
        try needsKeys(); _ = try await act(.setText(element: n, "30"), try await look()); let back = try await hands.undoLast(); XCTAssert(back.ok, back.summary); try await says("Log loud \(was)")
    }
    /// The set-up box of a chess site: its level buttons are one point small, and a press that seems to land outside closes the box.
    func testALevelIsChosenWithoutClosingTheBox() async throws {
        var s = try await look(["setup"]); _ = try await act(.press(element: id(s, "button", "Open setup")), s); try await Task.sleep(for: .milliseconds(400))
        s = try await look(["level", "8", "begin"]); let radio = try id(s, "radio", "8")
        print("RADIO \(Self.isChrome ? "Chrome" : "WebKit") frame \(String(describing: s.elements.first { $0.id == radio }?.frame))")
        let r = try await act(.press(element: radio), s); print("RADIO said \(r.summary)"); XCTAssert(r.ok, r.summary); try await says("Log level 8")
        s = try await look(["level", "8", "begin"]); let b = try await act(.press(element: id(s, "button", "Begin")), s); XCTAssert(b.ok, b.summary); try await says("Log begin 8")
        s = try await look(["remind"]); let c = try await act(.press(element: id(s, "checkbox", "Remind me")), s); print("CHECKBOX in a box said \(c.summary)"); XCTAssert(c.ok, c.summary); try await says("Log remind true")
        s = try await look(["level", "8"]); let again = try await act(.press(element: id(s, "radio", "8")), s); XCTAssert(again.summary.contains("already selected"), again.summary)
    }
    /// The hands say that a row cannot be pressed, so that it is clicked, or the page took the press.
    func testARowOfAPageIsNotJustSelected() async throws {
        let s = try await look(["dupont", "invoice"]), e = try XCTUnwrap(s.elements.first { $0.role == "row" && $0.label.contains("Dupont") }, s.text), r = try await act(.press(element: e.id), s)
        print("ROW said \(r.summary)"); XCTAssert(r.ok || r.summary.hasSuffix(AXHands.noPress), r.summary)
    }
    func testANumberFieldForACardCodeIsNeverSeen() async throws {
        let s = try await look(); XCTAssertFalse(s.text.contains("911") || s.elements.contains { $0.label == "CVC" }, "Chrome calls it a stepper"); XCTAssertFalse(s.page.contains("911"))
    }
}

/// The same page in Chrome, which names lists and number fields in its own way. Only with GLIDE_CHROMIUM set to the path of a Chromium app that is not the user's browser, such as the one of Playwright.
/// It starts hidden, with a profile of its own, and never comes to the front.
final class ChromeControlsTests: ControlsTests {
    override class var isChrome: Bool { true }
    override class func setUp() {
        guard let app = ProcessInfo.processInfo.environment["GLIDE_CHROMIUM"], AXIsProcessTrusted(), let exe = build() else { return }
        func run(_ path: String, _ args: [String]) -> String {
            let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args; p.standardOutput = out
            guard (try? p.run()) != nil else { return "" }
            let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return String(decoding: d, as: UTF8.self)
        }
        let page = folder.appendingPathComponent("page.html"), profile = folder.appendingPathComponent("profile").path
        try? run(exe.path, ["html"]).write(to: page, atomically: true, encoding: .utf8)
        _ = run("/usr/bin/open", ["-g", "-j", "-n", "-a", app, "--args", "--no-startup-window", "--force-renderer-accessibility", "--no-first-run", "--no-default-browser-check", "--remote-debugging-port=0", "--user-data-dir=\(profile)"])
        var port: [String] = []
        for _ in 0..<100 where port.count < 2 { usleep(100_000); port = (try? String(contentsOfFile: profile + "/DevToolsActivePort", encoding: .utf8))?.split(separator: "\n").map(String.init) ?? [] }
        guard port.count == 2, let url = URL(string: "ws://127.0.0.1:\(port[0])\(port[1])"), let pid = pid_t(run("/usr/bin/pgrep", ["-o", "-f", "--", "--user-data-dir=\(profile)"]).trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
        let ws = URLSession.shared.webSocketTask(with: url), done = DispatchSemaphore(value: 0); ws.resume()
        ws.send(.string("{\"id\":1,\"method\":\"Target.createTarget\",\"params\":{\"url\":\"\(page.absoluteString)\",\"newWindow\":true,\"background\":true,\"width\":900,\"height\":1000}}")) { _ in }
        ws.receive { _ in done.signal() }; _ = done.wait(timeout: .now() + 10); ws.cancel()
        ref = AppRef(name: "Chromium", bundleID: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "", pid: pid); usleep(1_500_000)
    }
    override class func tearDown() { if let ref { kill(ref.pid, SIGTERM); usleep(500_000) }; super.tearDown() }
}
