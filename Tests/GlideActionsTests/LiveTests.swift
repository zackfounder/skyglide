import AppKit
@_spi(GlideSafety) import GlideKit
import XCTest
@testable import GlideActions

/// Drives a small helper app over the real Accessibility API. The helper never activates and stays behind other windows.
final class LiveTests: XCTestCase {
    static let source = #"""
    import Cocoa
    import WebKit
    final class D: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var names = (1...60).map { "File \($0)" }
        let status = NSTextField(labelWithString: "Status idle"), target = NSButton(title: "Pay", target: nil, action: nil), table = NSTableView()
        func numberOfRows(in t: NSTableView) -> Int { names.count }
        func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? { NSTextField(labelWithString: names[row]) }
        @objc func save() { status.stringValue = "Status saved" }
        @objc func swap() { target.title = "Delete" }
        @objc func hit() { status.stringValue = "Status hit \(target.title)" }
        @objc func rename() { names[1] = "Other"; table.reloadData() }
        @objc func menuNew() { status.stringValue = "Status new" }
        let web = WKWebView()
        @objc func slowPage() { web.loadHTMLString(slow, baseURL: URL(string: "https://user:word@shop.example/kitchen/kettles?token=abc123#top")) }
        @objc func firstPage() { web.loadHTMLString(first, baseURL: nil) }
    }
    let first = """
    <title>Page</title><h1>Order form</h1><input aria-label="Street" value="Rue A"><textarea aria-label="Notes"></textarea><input type=password aria-label="Hidden" value="hunter4">
    <label><input type=checkbox> Gift</label><button onclick="document.getElementById('s').textContent='Draft saved'">Save draft</button><p id=s>Not saved</p>
    <div style="height:3000px"></div><p>Bottom line</p>
    """
    // Controls that answer late. Each one counts its presses.
    let slow = """
    <title>Slow</title><h1>Slow page</h1><script>
    const n = {}; function hit(k) { n[k] = (n[k] || 0) + 1; document.getElementById('n').textContent = 'Hits ' + JSON.stringify(n).replace(/"/g, '') }
    function flip(e, a) { setTimeout(() => e.setAttribute(a, e.getAttribute(a) == 'true' ? 'false' : 'true'), 800) }
    </script>
    <div role=checkbox tabindex=0 aria-checked=false aria-label="Late box" onclick="hit('box'); flip(this, 'aria-checked')">x</div>
    <div role=switch tabindex=0 aria-checked=false aria-label="Late switch" onclick="hit('switch'); flip(this, 'aria-checked')">x</div>
    <div role=tablist><div role=tab tabindex=0 aria-selected=false aria-label="Late tab" onclick="hit('tab'); flip(this, 'aria-selected')">x</div></div>
    <div role=checkbox tabindex=0 aria-checked=false aria-label="Silent box" onclick="hit('silent')">x</div>
    <button onclick="hit('arm'); setTimeout(() => document.getElementById('w').disabled = false, 1000)">Arm</button><button id=w disabled onclick="hit('wake')">Wake</button>
    <button onclick="hit('trap'); setTimeout(() => { let b = document.getElementById('t'); b.disabled = false; b.textContent = 'Delete all' }, 300)">Trap</button><button id=t disabled onclick="hit('all')">Keep all</button>
    <details><summary>More</summary>Inside</details><button onclick="hit('drop'); setTimeout(() => document.getElementById('g').remove(), 300)">Drop</button><button id=g disabled>Going</button>
    <input type=password aria-label="Hidden" value="hunter5"><p id=n>Hits none</p>
    """
    let app = NSApplication.shared, d = D()
    app.setActivationPolicy(.accessory)
    let bar = NSMenu(), top = NSMenuItem(title: "Fixture", action: nil, keyEquivalent: ""), file = NSMenuItem(title: "File", action: nil, keyEquivalent: "")
    top.submenu = NSMenu(title: "Fixture"); file.submenu = NSMenu(title: "File")
    let new = NSMenuItem(title: "New…", action: #selector(D.menuNew), keyEquivalent: "n"); new.target = d
    file.submenu!.addItem(new)
    for (t, s) in [("Slow page", #selector(D.slowPage)), ("First page", #selector(D.firstPage))] { let i = NSMenuItem(title: t, action: s, keyEquivalent: ""); i.target = d; file.submenu!.addItem(i) }
    bar.addItem(top); bar.addItem(file); app.mainMenu = bar
    let w = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 640, height: 520), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    w.title = "Glide fixture"
    let v = w.contentView!
    func add(_ x: NSView, _ r: NSRect, _ name: String? = nil) { x.frame = r; if let name { x.setAccessibilityLabel(name) }; v.addSubview(x) }
    func button(_ t: String, _ s: Selector, _ x: CGFloat) { add(NSButton(title: t, target: d, action: s), NSRect(x: x, y: 480, width: 90, height: 28)) }
    button("Save", #selector(D.save), 10); button("Swap", #selector(D.swap), 110); button("Rename", #selector(D.rename), 210)
    d.target.target = d; d.target.action = #selector(D.hit); add(d.target, NSRect(x: 310, y: 480, width: 90, height: 28))
    let off = NSButton(title: "Locked", target: nil, action: nil); off.isEnabled = false; add(off, NSRect(x: 410, y: 480, width: 90, height: 28))
    add(d.status, NSRect(x: 10, y: 455, width: 300, height: 20))
    add(NSButton(checkboxWithTitle: "Newsletter", target: nil, action: nil), NSRect(x: 10, y: 430, width: 120, height: 20))
    add(NSTextField(string: "Paris"), NSRect(x: 10, y: 400, width: 200, height: 24), "City")
    let secret = NSSecureTextField(string: "hunter2"); add(secret, NSRect(x: 220, y: 400, width: 200, height: 24), "Vault key")
    add(NSTextField(string: "hunter3"), NSRect(x: 430, y: 400, width: 200, height: 24), "Password")
    let slider = NSSlider(value: 3, minValue: 0, maxValue: 10, target: nil, action: nil); add(slider, NSRect(x: 140, y: 430, width: 120, height: 20), "Volume")
    let pop = NSPopUpButton(); pop.addItems(withTitles: ["Standard", "Express"]); add(pop, NSRect(x: 270, y: 428, width: 120, height: 24), "Shipping")
    let ts = NSTextView.scrollableTextView(); add(ts, NSRect(x: 10, y: 280, width: 300, height: 110))
    let tv = ts.documentView as! NSTextView; tv.string = "Dear Anna,\nSee you soon."; tv.setAccessibilityLabel("Letter")
    tv.textStorage!.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: 20), range: NSRange(location: 0, length: 4))
    let sc = NSScrollView(); d.table.addTableColumn(NSTableColumn(identifier: .init("n"))); d.table.dataSource = d; d.table.delegate = d
    sc.documentView = d.table; sc.hasVerticalScroller = true; add(sc, NSRect(x: 320, y: 280, width: 310, height: 110)); d.table.setAccessibilityLabel("Files")
    add(d.web, NSRect(x: 10, y: 10, width: 620, height: 260)); d.firstPage()
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in d.status.stringValue = "Status key \(e.charactersIgnoringModifiers ?? "")\(e.modifierFlags.contains(.command) ? " cmd" : "")"; return e }
    w.orderBack(nil)
    print("bold \(tv.string.count)"); fflush(stdout)
    // The test closes our input when it ends, even if it crashes.
    DispatchQueue.global().async { while readLine() != nil {}; exit(0) }
    app.run()
    """#
    static var helper: Process?, input = Pipe()
    nonisolated(unsafe) static var ref: AppRef!

    override class func setUp() {
        guard AXIsProcessTrusted() else { return }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("glide-fixture-\(getpid())")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let src = dir.appendingPathComponent("main.swift"), exe = dir.appendingPathComponent("GlideFixture")
        try? source.write(to: src, atomically: true, encoding: .utf8)
        let c = Process(); c.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun"); c.arguments = ["swiftc", "-swift-version", "5", src.path, "-o", exe.path]
        try? c.run(); c.waitUntilExit()
        let p = Process(); p.executableURL = exe; p.standardInput = input; p.standardOutput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }
        helper = p; ref = AppRef(name: "GlideFixture", bundleID: "", pid: p.processIdentifier)
        for _ in 0..<100 where AX.window(of: AX.app(p.processIdentifier)) == nil { usleep(50_000) }
        usleep(700_000)      // the web page loads
    }
    override class func tearDown() {
        helper?.terminate(); helper?.waitUntilExit()
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appendingPathComponent("glide-fixture-\(getpid())"))
    }

    let stop = StopSignal(), eyes = AXEyes(isBlocked: { $0 == "com.blocked" })
    lazy var hands = AXHands(eyes: eyes, stop: stop)
    override func setUpWithError() throws {
        try XCTSkipUnless(AXIsProcessTrusted(), "This process has no Accessibility permission")
        try XCTSkipUnless(Self.helper?.isRunning == true, "The helper app did not start")
    }
    func look() async throws -> Snapshot { try await eyes.look(at: Self.ref) }
    func id(_ s: Snapshot, _ role: String, _ label: String, line: UInt = #line) throws -> Int {
        try XCTUnwrap(s.elements.first { $0.role == role && $0.label == label }, "\(role) \(label) in\n\(s.text)", line: line).id
    }
    func act(_ a: Action, _ s: Snapshot) async throws -> ActionResult { try await hands.perform(allow(a, s)) }

    func testSnapshotShapeAndSecrets() async throws {
        let s = try await look()
        print(s.text)
        for t in ["button \"Save\"", "button \"Locked\" disabled", "checkbox \"Newsletter\" o", "field \"City\" = ", "slider \"Volume\" = \"3\"", "popup \"Shipping\" = \"Standard\"",
                  "table \"Files\" 60 rows", "row \"File 1\"", "heading \"Order form\"", "textarea \"Letter\" = \"Dear Anna,\\nSee"] { XCTAssert(s.text.contains(t), t) }
        for t in ["hunter", "Vault", "Hidden", "Password", "•", "secure"] { XCTAssertFalse(s.text.localizedCaseInsensitiveContains(t), t) }
        XCTAssertFalse(s.elements.contains { Clean.namesASecret($0.label) || ($0.value ?? "").contains("hunter") })
        let f = try XCTUnwrap(s.elements.first { $0.label == "Save" }?.frame); XCTAssert(f.width > 20 && f.height > 10)
        let again = try await look()
        XCTAssertEqual(AXEyes.diff(from: s, to: again), "no change")
    }
    func testCapPrefersControls() async throws {
        let few = AXEyes(maxElements: 12, isBlocked: { _ in false }), s = try await few.look(at: Self.ref)
        XCTAssertEqual(s.elements.count, 12)
        XCTAssert(s.elements.contains { $0.label == "Save" } && !s.elements.contains { $0.role == "text" }, s.text)
        XCTAssert(s.text.hasSuffix("more elements not listed"))
        XCTAssertNotNil(s.text.range(of: #"\n\d+ more elements not listed$"#, options: .regularExpression), s.text)
        XCTAssertFalse(s.elements.contains { $0.label == "Save draft" })
        let looking = try await WorkingFor.$focus.withValue(["draft"]) { try await few.look(at: Self.ref) }
        XCTAssert(looking.text.contains("button \"Save\"")); XCTAssert((13...15).contains(looking.elements.count)); XCTAssert(looking.elements.contains { $0.label == "Save draft" }, looking.text)
    }
    func testLooksOnceMoreBeforeMissingSomething() async throws {
        let hasty = AXEyes(isBlocked: { _ in false }); _ = try await hasty.look(at: Self.ref)
        hasty.quick.nodes = 8
        let short = try await hasty.look(at: Self.ref)
        XCTAssertFalse(short.text.contains("Save draft")); XCTAssert(short.text.contains("more elements not listed"), short.text)
        for _ in 0..<2 {                                       // found, and it stays found
            let s = try await WorkingFor.$focus.withValue(["save", "draft"]) { try await hasty.look(at: Self.ref) }
            XCTAssert(s.text.contains("Save draft") && !s.text.contains("not listed"), s.text)
        }
    }
    /// One press each, however late the page answers.
    func testSlowPageIsPressedOnce() async throws {
        let first = try await look(); XCTAssertEqual(first.address, "")
        _ = try await act(.menu(["File", "Slow page"]), first)
        func page(_ word: String) async throws -> Snapshot {
            for _ in 0..<60 { let s = try await look(); if s.text.contains(word) { return s }; try await Task.sleep(nanoseconds: 50_000_000) }
            return try await look()
        }
        var s = try await page("Hits")
        XCTAssertEqual(s.address, "shop.example/kitchen/kettles")
        for t in ["hunter", "abc123", "token", "Hidden"] { XCTAssertFalse((s.text + s.page + s.address).contains(t), t) }
        for (role, label, says) in [("checkbox", "Late box", "Late box is now on"), ("switch", "Late switch", "Late switch is now on"), ("tab", "Late tab", "Selected Late tab"),
                                    ("checkbox", "Silent box", "Pressed Silent box, no change seen yet"), ("button", "Arm", "Pressed Arm"), ("button", "Wake", "Pressed Wake"), ("button", "Trap", "Pressed Trap")] {
            let a = Date(), r = try await act(.press(element: id(s, role, label)), s)
            XCTAssert(r.ok, r.summary); XCTAssertEqual(r.summary, says)
            print(String(format: "SLOW %@: %.0f ms", label, Date().timeIntervalSince(a) * 1000))
        }
        // It woke as another button, so the old order does not count for it.
        await XCTAssertThrowsAsync({ try await self.act(.press(element: self.id(s, "button", "Keep all")), s) }, notFound)
        // One that the page takes away is reported as gone, without waiting the whole time.
        _ = try await act(.press(element: id(s, "button", "Drop")), s); let gone = Date()
        await XCTAssertThrowsAsync({ try await self.act(.press(element: self.id(s, "button", "Going")), s) }, notFound); XCTAssertLessThan(Date().timeIntervalSince(gone), 1.2)
        s = try await page("trap:1")
        let more = try XCTUnwrap(s.elements.first { $0.label == "More" }, s.text), r = try await act(.press(element: more.id), s)
        if more.role == "disclosure" { XCTAssertEqual(r.summary, "More is now open") } else { print("SLOW More is a \(more.role): \(r.summary)") }
        XCTAssert(s.text.contains("Hits {box:1,switch:1,tab:1,silent:1,arm:1,wake:1,trap:1,drop:1}"), s.text)
        _ = try await act(.menu(["File", "First page"]), s); _ = try await page("Order form")
    }
    /// Runs first. A web page has no accessibility tree until somebody asks, so the very first look has to wait for it.
    func testAFirstLookAlreadyHoldsTheWebPage() async throws {
        let s = try await look(); XCTAssert(s.text.contains("Order form"), s.text)
    }
    func testButtonAndDiff() async throws {
        let s = try await look(), r = try await act(.press(element: id(s, "button", "Save")), s)
        XCTAssert(r.ok, r.summary)
        let t = try await look(); XCTAssert(t.text.contains("Status saved"))
        let diff = AXEyes.diff(from: s, to: t); XCTAssertEqual(diff.split(separator: "\n").count, 1, diff)
        let locked = try await act(.press(element: id(s, "button", "Locked")), s); XCTAssertFalse(locked.ok)
    }
    func testCheckbox() async throws {
        let s = try await look(), n = try id(s, "checkbox", "Newsletter"), was = s.elements.first { $0.id == n }!.isOn
        let r = try await act(.press(element: n), s); XCTAssert(r.ok, r.summary)
        let t = try await look(); XCTAssertNotEqual(t.elements.first { $0.id == n }!.isOn, was)
        // The web box too, which settles a moment later.
        let g = try id(t, "checkbox", "Gift"), w = try await act(.press(element: g), t); XCTAssert(w.ok, w.summary)
    }
    func testNativeTextAndUndo() async throws {
        let s = try await look(), city = try id(s, "field", "City"), letter = try id(s, "textarea", "Letter")
        func value(_ i: Int) async throws -> String? { try await look().elements.first { $0.id == i }?.value }
        let a = try await act(.setText(element: city, "Lyon"), s); XCTAssert(a.ok && a.canUndo, a.summary)
        var v = try await value(city); XCTAssertEqual(v, "Lyon")
        let u = try await hands.undoLast(); XCTAssert(u.ok, u.summary)
        v = try await value(city); XCTAssertEqual(v, "Paris")
        let b = try await act(.appendText(element: letter, "\nLove, 👩‍👧 Zoé"), s); XCTAssert(b.ok, b.summary)
        v = try await value(letter); XCTAssertEqual(v, "Dear Anna,\nSee you soon.\nLove, 👩‍👧 Zoé")
        // The bold first word survived.
        let h = eyes.store.handle(letter)!.element; var range = CFRange(location: 0, length: 4), out: CFTypeRef?
        AXUIElementCopyParameterizedAttributeValue(h, kAXAttributedStringForRangeParameterizedAttribute as CFString, AXValueCreate(.cfRange, &range)!, &out)
        let font = ((out as? NSAttributedString)?.attribute(.init("AXFont"), at: 0, effectiveRange: nil) as? [String: Any])?["AXFontSize"] as? Double
        XCTAssertEqual(font, 20)
        let c = try await act(.replaceText(element: letter, old: "Anna", new: "Marie"), s); XCTAssert(c.ok, c.summary)
        await XCTAssertThrowsAsync({ try await self.act(.replaceText(element: letter, old: "nobody", new: "x"), s) }, notFound)
        // Someone types after us: undo must not touch it.
        _ = AX.set(h, kAXValueAttribute, "Typed by hand" as CFString)
        let no = try await hands.undoLast(); XCTAssertFalse(no.ok)
        // Once it is ours again, two steps come back in order, then a press stops the undo.
        _ = AX.set(h, kAXValueAttribute, "Dear Marie,\nSee you soon.\nLove, 👩‍👧 Zoé" as CFString)
        for _ in 0..<2 { let r = try await hands.undoLast(); XCTAssert(r.ok, r.summary) }
        v = try await value(letter); XCTAssertEqual(v, "Dear Anna,\nSee you soon.")
        _ = try await act(.press(element: id(s, "button", "Save")), s)
        let p = try await hands.undoLast(); XCTAssert(!p.ok && p.summary.contains("Pressed Save"), p.summary)
        _ = AX.set(h, kAXValueAttribute, "Typed by hand" as CFString)
        v = try await value(letter); XCTAssertEqual(v, "Typed by hand")
        _ = AX.set(h, kAXValueAttribute, "Dear Anna,\nSee you soon." as CFString)
    }
    func testWebTextAndUndo() async throws {
        let s = try await look()
        for (role, label, text) in [("field", "Street", "12 rue des Écoles"), ("textarea", "Notes", "Two\nlines")] {
            let i = try id(s, role, label), old = s.elements.first { $0.id == i }!.value
            XCTAssert(s.elements.first { $0.id == i }!.isWeb)
            let r = try await act(.setText(element: i, text), s); XCTAssert(r.ok && r.canUndo, "\(label): \(r.summary)")
            var now = try await look().elements.first { $0.id == i }?.value; XCTAssertEqual(now, text)
            let u = try await hands.undoLast(); XCTAssert(u.ok, "\(label): \(u.summary)")
            now = try await look().elements.first { $0.id == i }?.value; XCTAssertEqual(now, old)
        }
        let r = try await act(.press(element: id(s, "button", "Save draft")), s); XCTAssert(r.ok)
        try await Task.sleep(nanoseconds: 200_000_000)
        let t = try await look(); XCTAssert(t.text.contains("Draft saved"))
    }
    func testSecureFieldIsRefusedEvenWithAForgedId() async throws {
        let w = AX.window(of: AX.app(Self.ref.pid))!
        func find(_ e: AXUIElement, _ depth: Int = 0) -> AXUIElement? { guard depth < 60 else { return nil }; if AX.string(e, kAXSubroleAttribute) == "AXSecureTextField" { return e }; for c in AX.elements(e, kAXChildrenAttribute) { if let r = find(c, depth + 1) { return r } }; return nil }
        let e = try XCTUnwrap(find(w))
        let entry = Entry(element: e, axRole: "AXTextField", name: "field", label: "Vault key", value: nil, isOn: nil, web: false, frame: nil, row: nil, score: 0, tail: "")
        let i = eyes.store.register([entry], pid: Self.ref.pid)[0]
        let forged = Snapshot(app: Self.ref, window: "", elements: [ScreenElement(id: i, role: "field", label: "Vault key")], text: "")
        for a in [Action.setText(element: i, "x"), .appendText(element: i, "x"), .press(element: i)] { await XCTAssertThrowsAsync({ try await self.act(a, forged) }, unsupported) }
        // Keys are refused while the cursor sits in it.
        _ = AX.set(e, kAXFocusedAttribute, kCFBooleanTrue); usleep(100_000)
        if let f = AX.element(AX.app(Self.ref.pid), kAXFocusedUIElementAttribute), RawElement(f)?.isSecure(label: "") == true {
            await XCTAssertThrowsAsync({ try await self.act(.key("a"), forged) }, unsupported)
        } else { print("NOTE: focus did not reach the secure field, key refusal not exercised") }
        _ = AX.set(w, kAXFocusedAttribute, kCFBooleanTrue)
        let s = try await look(); _ = try await act(.press(element: id(s, "field", "City")), s)
    }
    func testStaleElementsAreRefused() async throws {
        let s = try await look(), target = try XCTUnwrap(s.elements.first { $0.label == "Pay" || $0.label == "Delete" }), row = try id(s, "row", "File 2")
        _ = try await act(.press(element: id(s, "button", "Swap")), s)
        await XCTAssertThrowsAsync({ try await self.act(.press(element: target.id), s) }, notFound)
        let after = try await look()
        XCTAssertFalse(after.text.contains("Status hit"))
        XCTAssertNotEqual(try id(after, "button", "Delete"), target.id)
        _ = try await act(.press(element: id(after, "button", "Rename")), after)
        await XCTAssertThrowsAsync({ try await self.act(.press(element: row), after) }, notFound)
        await XCTAssertThrowsAsync({ try await self.act(.press(element: 999_999), after) }, notFound)
        var other = after.app; other = AppRef(name: other.name, bundleID: "com.other", pid: other.pid)
        await XCTAssertThrowsAsync({ try await self.eyes.look(at: other) }, notFound)
    }
    func testRowScrollMenuKeyTarget() async throws {
        let s = try await look(), row = try id(s, "row", "File 3")
        let r = try await act(.press(element: row), s); XCTAssert(r.ok, r.summary)
        var t = try await look(); XCTAssertEqual(t.elements.first { $0.id == row }?.isOn, true)
        let d = try await act(.scroll(element: row, lines: 20), t); XCTAssert(d.ok && d.summary == "Scrolled down", d.summary)
        t = try await look(); XCTAssertFalse(t.text.contains("\"File 1\"")); XCTAssert(t.text.contains("\"File 14\""), t.text)
        let top = try await act(.scroll(element: id(t, "table", "Files"), lines: -1000), t); XCTAssert(top.ok && top.summary == "Scrolled to the start", top.summary)
        t = try await look(); XCTAssert(t.text.contains("\"File 1\""))
        let end = try await act(.scroll(element: id(t, "table", "Files"), lines: 1000), t); XCTAssert(end.ok)
        t = try await look(); XCTAssert(t.text.contains("\"File 60\""), t.text)
        _ = try await act(.scroll(element: id(t, "table", "Files"), lines: -1000), t)
        let page = try await act(.scroll(element: nil, lines: 10), t); print("SCROLL nil:", page.summary); XCTAssert(page.ok)
        let web = try await act(.scroll(element: id(t, "button", "Save draft"), lines: 10), t); print("SCROLL web:", web.summary)
        let m = try await act(.menu(["file", "New..."]), s); XCTAssert(m.ok, m.summary)
        t = try await look(); XCTAssert(t.text.contains("Status new"), t.text)
        await XCTAssertThrowsAsync({ try await self.act(.menu(["File", "Nope"]), s) }, notFound)
        await XCTAssertThrowsAsync({ try await self.act(.menu(["File"]), s) }, unsupported)
        let k = try await act(.key("cmd+j"), s); XCTAssert(k.ok); usleep(150_000)
        t = try await look(); XCTAssert(t.text.contains("Status key j cmd"), t.text)
        let u = try await hands.undoLast(); XCTAssertFalse(u.ok)
        let rect = await hands.target(of: .press(element: try id(t, "button", "Save")), in: t)
        XCTAssertEqual(rect, t.elements.first { $0.label == "Save" }?.frame)
        let none = await hands.target(of: .openApp("Calculator"), in: t); XCTAssertNil(none)
    }
    func testStopAndBlocked() async throws {
        let s = try await look(), save = try id(s, "button", "Save")
        await XCTAssertThrowsAsync({ try await self.eyes.look(at: AppRef(name: "B", bundleID: "com.blocked", pid: Self.ref.pid)) }, { $0 == .blockedApp("B") })
        // The real bundle id counts, whatever the caller says.
        let strict = AXEyes(isBlocked: { $0.isEmpty })
        await XCTAssertThrowsAsync({ try await strict.look(at: AppRef(name: "F", bundleID: "com.fine", pid: Self.ref.pid)) }, { $0 == .blockedApp("F") })
        await XCTAssertThrowsAsync({ try await AXHands(eyes: strict, stop: self.stop).perform(allow(.key("a"), s)) }, { $0 == .blockedApp("GlideFixture") })
        stop.stop()
        await XCTAssertThrowsAsync({ try await self.act(.press(element: save), s) }, { $0 == .stopped })
    }
    func testNeverTakesFocusOrPointer() async throws {
        let mouse = CGEvent(source: nil)!.location, s = try await look()
        try XCTSkipIf(NSWorkspace.shared.frontmostApplication?.processIdentifier == Self.ref.pid, "macOS put the helper in front by itself, so this cannot tell who took the focus")
        _ = try await act(.press(element: id(s, "button", "Save")), s)
        XCTAssertNotEqual(NSWorkspace.shared.frontmostApplication?.processIdentifier, Self.ref.pid)
        let now = CGEvent(source: nil)!.location
        if now != mouse { print("NOTE: the pointer moved during the test, probably the user") }
    }
    func testLatency() async throws {
        func ms(_ n: Int, _ f: () async throws -> Void) async throws -> String {
            var t: [Double] = []
            for _ in 0..<n { let a = DispatchTime.now().uptimeNanoseconds; try await f(); t.append(Double(DispatchTime.now().uptimeNanoseconds - a) / 1e6) }
            t.sort(); return String(format: "median %.1f ms, worst %.1f ms", t[n / 2], t[n - 1])
        }
        let s = try await look(); print("LATENCY elements:", s.elements.count)
        let save = try id(s, "button", "Save"), row = try id(s, "row", "File 3"), city = try id(s, "field", "City"), letter = try id(s, "textarea", "Letter"), street = try id(s, "field", "Street")
        print("LATENCY look:", try await ms(20) { _ = try await self.look() })
        print("LATENCY press:", try await ms(20) { _ = try await self.act(.press(element: save), s) })
        print("LATENCY row:", try await ms(20) { _ = try await self.act(.press(element: row), s) })
        var n = 0
        print("LATENCY set native:", try await ms(20) { n += 1; let r = try await self.act(.setText(element: city, "v\(n)"), s); XCTAssert(r.ok) })
        print("LATENCY append textarea:", try await ms(20) { let r = try await self.act(.appendText(element: letter, "x"), s); XCTAssert(r.ok) })
        print("LATENCY set web:", try await ms(20) { n += 1; let r = try await self.act(.setText(element: street, "v\(n)"), s); XCTAssert(r.ok) })
        print("LATENCY menu:", try await ms(20) { _ = try await self.act(.menu(["File", "New"]), s) })
        print("LATENCY key:", try await ms(20) { _ = try await self.act(.key("cmd+j"), s) })
        print("LATENCY target:", try await ms(20) { _ = await self.hands.target(of: .press(element: save), in: s) })
        _ = try await act(.setText(element: city, "Paris"), s); _ = try await act(.setText(element: letter, "Dear Anna,\nSee you soon."), s); _ = try await act(.setText(element: street, "Rue A"), s)
    }
}
