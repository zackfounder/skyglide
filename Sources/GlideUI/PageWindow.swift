import AppKit
import GlideKit
import UniformTypeIdentifiers
import WebKit

/// The window that shows an illustrated page. The page has no network, no way to call Skyglide and nowhere to go:
/// it only draws the blocks it is given. A click on a source opens it in the browser.
@MainActor public final class PageWindow: NSObject, WKNavigationDelegate, SheetShowing {
    private(set) var web: WKWebView?
    private(set) var window: NSWindow?; private var waiting: [CheckedContinuation<Void, Never>] = [], loaded = false, lastTitle = ""
    /// A page is starting. It has its own moving line, so the one on the screen can go.
    public var onBegin: () -> Void = {}
    /// Keeps what is drawn here, so it can come back after a restart. Not told about the small sheet, nor about a page it brought back itself.
    public var shelf: PageKeeping?
    private var isKept = false
    /// Something to read has just been drawn. For the clock.
    public var onWords: () -> Void = {}
    /// The same page, small, beside the window it explains. `onBeside` says when it opens and when it leaves.
    private(set) lazy var beside: SheetBeside = {
        let b = SheetBeside { [weak self] js, args in (await self?.call(js, args) as? NSNumber)?.doubleValue }
        b.full = { [weak self] in self?.show() }; b.closed = { [weak self] in self?.dropped = true; self?.onBeside(false) }; b.awayChanged = { [weak self] in self?.onAway() }; return b
    }()
    var onBeside: (Bool) -> Void = { _ in }, onAway: () -> Void = {}
    public var isBeside: Bool { beside.isUp }
    /// The sheet is there to be seen, so Escape may close it. In another app Escape is that app's own.
    var takesEscape: Bool { beside.isUp && !beside.isAway }
    /// `dropped`: closed since it was asked for, also while it was still opening. `writing`: nobody has said it is finished.
    private var next: CGRect?, home: pid_t?, dropped = false, writing = false, small = false, last: [ScreenMark] = [], kept: [NSWindow] = []
    public func beside(_ window: CGRect?) async { next = window; dropped = false }
    public func belongs(to pid: Int32) async { home = pid; beside.belongs(to: pid) }
    public func wanted() async -> Bool { !dropped }
    public func putAway() async { let open = writing && small; close(); if open { await finish(note: nil) } }
    /// A sheet that was turned into the full page is the user's, and goes on being written.
    func close() { if !(window.map { Self.inUse($0) && web?.window === $0 } ?? false) { dropped = true }; guard isBeside else { return }; beside.close(); onBeside(false) }
    /// Marks may come before the sheet, so the last ones are kept for it.
    func marked(_ m: [ScreenMark]) { last = m; if isBeside { Task { await beside.marked(m) } } }

    /// The marks are gone. A later sheet must not list them.
    func unmarked() { last = []; beside.unmarked() }

    public var hasPage: Bool { web != nil }
    /// The page follows the Light or Dark the user chose, also when it changes while the page is open.
    public var settings: GlideSettings? { didSet { follow() } }
    private func follow() {
        guard let settings else { return }
        window?.appearance = withObservationTracking { settings.values.appearance.ns } onChange: { [weak self] in Task { @MainActor in self?.follow() } }
    }

    static func html() -> String {
        let key = UUID().uuidString, js = String(decoding: PackageResources.math_js + PackageResources.page_js, as: UTF8.self), css = String(decoding: PackageResources.page_css + PackageResources.math_css, as: UTF8.self)
        return "<!doctype html><html><head><meta charset=\"utf-8\"><meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; style-src 'unsafe-inline'; script-src 'nonce-\(key)'\"><style>\(css)</style></head><body><main id=\"page\"></main><script nonce=\"\(key)\">\(js)</script></body></html>"
    }
    func load() async {
        if web == nil {
            let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent(); c.preferences.javaScriptCanOpenWindowsAutomatically = false
            let w = PageWeb(frame: CGRect(x: 0, y: 0, width: 880, height: 800), configuration: c)
            w.navigationDelegate = self; w.underPageBackgroundColor = NSColor(name: nil) { NSColor(hex: ($0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? Palette.dark : .light).paper) }
            web = w; w.loadHTMLString(Self.html(), baseURL: nil)
        }
        if !loaded { await withCheckedContinuation { waiting.append($0) } }
    }
    public func webView(_ w: WKWebView, didFinish n: WKNavigation!) { loaded = true; waiting.forEach { $0.resume() }; waiting = [] }
    public func webViewWebContentProcessDidTerminate(_ w: WKWebView) { loaded = false; w.loadHTMLString(Self.html(), baseURL: nil) }
    public func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
        if a.navigationType == .linkActivated, a.request.url?.scheme == "glide" { let what = a.request.url?.absoluteString ?? "", save = what == "glide:save"; if what.hasPrefix("glide:design-") { if w === web || kept.contains(where: { $0.contentView === w }) { Task { await takeDesign(String(what.dropFirst(13)), from: w) } }; return .cancel }; if w === web || kept.contains(where: { $0.contentView === w }) { Task { await takeAway(save, from: w) } }; return .cancel }
        if a.navigationType == .linkActivated, let u = a.request.url, ["http", "https"].contains(u.scheme ?? "") { NSWorkspace.shared.open(u); return .cancel }
        return a.navigationType == .other && a.request.url?.absoluteString == "about:blank" ? .allow : .cancel
    }
    @discardableResult func call(_ js: String, _ args: [String: Any] = [:]) async -> Any? { try? await web?.callAsyncJavaScript(js, arguments: args, in: nil, contentWorld: .page) }

    public func begin(title: String, language: Language) async {
        let spot = next; next = nil; if spot == nil { if isBeside { close() }; dropped = false } else if isBeside { beside.close() }
        guard !dropped else { return }      // stopped before it began
        // A full page the user still has open is theirs: the sheet gets paper of its own.
        if spot != nil, let w = window, Self.inUse(w) { kept = kept.filter(Self.inUse) + [w]; window = nil; web = nil; loaded = false }
        turn += 1; await load(); lastTitle = title; writing = true; small = spot != nil; isKept = spot == nil; if isKept { shelf?.began(title, language) }
        await call("glide.beside(b); glide.begin(t, fr, ask); scrollTo(0, 0)", ["t": language == .fr ? "Je prépare la page" : "Writing your page", "fr": language == .fr, "ask": title, "b": spot != nil])
        onBegin(); beside.forget(); (web as? PageWeb)?.eager = spot != nil
        if let spot, let web { beside.settings = settings; await beside.marked(last); if !dropped { if await beside.open(web, over: spot, of: home) { onBeside(true) } else { dropped = true } }; return }
        window?.title = title; show()
    }
    private static func inUse(_ w: NSWindow) -> Bool { w.isVisible || w.isMiniaturized }
    public func step(_ json: String) async { await call("glide.step(JSON.parse(s))", ["s": json]) }
    public func quick(_ text: String) async { await call("glide.quick(t)", ["t": text]); onWords(); await fit() }
    public func add(_ json: String) async -> Bool { if json.contains("\"t\":\"grid\"") { widen() }; let ok = await call("return glide.add(JSON.parse(b))", ["b": json]) as? Bool ?? false; if ok { onWords(); if isKept { shelf?.drew(json) } }; await fit()
        // A change to a design whose window was closed brings it back.
        if ok, json.contains("\"t\":\"design\""), json.contains("\"live\":false"), let w = window, !Self.inUse(w) { show() }
        return ok }
    /// Copy or save, only ever from the user's own click in the page.
    private func takeAway(_ save: Bool, from w: WKWebView) async {
        guard let s = Sheet(try? await w.callAsyncJavaScript("return glide.sheet()", arguments: [:], in: nil, contentWorld: .page)) else {
            if !save, let t = try? await w.callAsyncJavaScript("return glide.words()", arguments: [:], in: nil, contentWorld: .page) as? String, !t.isEmpty { let b = NSPasteboard.general; b.clearContents(); b.setString(t, forType: .string) }
            return
        }
        if save {
            let p = NSSavePanel(); p.nameFieldStringValue = s.fileName; p.canCreateDirectories = true
            p.allowedContentTypes = [UTType(filenameExtension: "xlsx") ?? .data]
            guard await p.begin() == .OK, let u = p.url else { return }
            do { try s.xlsx().write(to: u, options: .atomic); NSWorkspace.shared.open(u) } catch { NSAlert(error: error).runModal() }
        } else {
            let b = NSPasteboard.general; b.clearContents(); b.setString(s.tabbed, forType: .string); b.setString(s.html, forType: .html)
        }
    }
    /// The design as it stands on the page, in a room of its own for measuring and saving.
    func room(from w: WKWebView? = nil) async -> DesignRoom? { DesignRoom(try? await (w ?? web)?.callAsyncJavaScript("return glide.design()", arguments: [:], in: nil, contentWorld: .page)) }
    public func faults() async -> [String] { await room()?.faults() ?? [] }
    /// Copied or saved only from the user's own click, and saved only where the user says.
    private func takeDesign(_ what: String, from w: WKWebView) async {
        guard let d = await room(from: w) else { return }
        if what == "copy" { guard let p = await d.png() else { NSSound.beep(); return }; let b = NSPasteboard.general; b.clearContents(); b.setData(p, forType: .png); return }
        guard let k = DesignRoom.Kind(rawValue: what) else { return }
        let p = NSSavePanel(); p.nameFieldStringValue = d.fileName(k); p.canCreateDirectories = true; p.allowedContentTypes = [k.type]
        guard await p.begin() == .OK, let u = p.url else { return }
        guard let data = await d.data(k) else { NSSound.beep(); return }
        do { try data.write(to: u, options: .atomic); NSWorkspace.shared.activateFileViewerSelecting([u]) } catch { NSAlert(error: error).runModal() }
    }
    /// A table needs more room than a page to read.
    private func widen() {
        guard let w = window, let area = (w.screen ?? NSScreen.main)?.visibleFrame, w.frame.width < 1120 else { return }
        let width = min(1120, area.width - 40), x = min(max(area.minX + 20, w.frame.midX - width / 2), area.maxX - width - 20)
        w.setFrame(CGRect(x: x, y: w.frame.minY, width: width, height: w.frame.height), display: true)
    }
    public func finish(note: String?) async { writing = false; if isKept { shelf?.finished(note) }; await call("glide.done(n)", ["n": note ?? ""]); await fit(ended: true)
        // Drawings settle a moment later and may need less room than they first took.
        if isBeside { Task { [beside] in try? await Task.sleep(for: .milliseconds(250)); await beside.fit() } }
    }

    /// The sheet and the full page are both as tall as what is on them.
    private func fit(ended: Bool = false) async { if isBeside { await beside.fit() } else if let w = window, Self.inUse(w), let h = (await call("return glide.height()") as? NSNumber)?.doubleValue { room.fit(w, content: h + w.frame.height - (w.contentView?.frame.height ?? w.frame.height), shrink: ended) } }
    private let room = PageRoom()

    public func again() async -> String? { guard hasPage else { return nil }; show(); return lastTitle }
    public func lastTitleOnly() async -> String? { hasPage ? lastTitle : nil }
    /// Counts what was given to the window, so that of two pages chosen one right after the other only the second is drawn.
    private var turn = 0
    public func bring(_ p: KeptPage) async -> Bool {
        guard !writing else { return false }
        if isBeside { close() }
        next = nil; dropped = false; turn += 1; let mine = turn; await load()
        guard mine == turn else { return !writing }      // another was chosen meanwhile, and the window is that one's
        isKept = false; lastTitle = p.asked; small = false
        await call("glide.beside(false); glide.begin(t, fr, ask); scrollTo(0, 0)", ["t": "", "fr": p.language == .fr, "ask": p.asked])
        for b in p.blocks { guard mine == turn else { break }; if b.contains("\"t\":\"grid\"") { widen() }; _ = await call("return glide.add(JSON.parse(b))", ["b": b]) }
        guard mine == turn else { return !writing }
        await call("glide.done(n)", ["n": p.note ?? ""]); window?.title = p.asked; if opens { show() }; return true
    }
    /// Tests draw without a window.
    var opens = true
    /// The user wants nothing kept: the page in the window goes too, unless it is still being written.
    public func forgetLast() { guard !writing else { return }; turn += 1; if isBeside { close() }; window?.close(); window = nil; web = nil; loaded = false; lastTitle = ""; isKept = false }
    /// Also from the menu, to come back to the last page.
    public func show() {
        guard let web else { return }
        if isBeside { close() }
        dropped = false; Task { await call("glide.beside(false)") }      // the same words, in full, also when the sheet was closed before
        (web as? PageWeb)?.eager = false; web.alphaValue = 1; if let w = window, w.contentView !== web { w.contentView = web }
        if window == nil {
            let w = PageFrame(contentRect: CGRect(x: 0, y: 0, width: 880, height: PageRoom.least), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
            w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.isReleasedWhenClosed = false; w.minSize = CGSize(width: 480, height: 400)
            w.backgroundColor = web.underPageBackgroundColor; w.contentView = web; w.center(); w.setFrameAutosaveName("Page"); w.title = lastTitle; window = w; room.opened(w); follow(); if !writing { Task { await fit(ended: true) } }
        }
        front(window)
    }
}
/// On the sheet the first click already works, because the sheet never takes the keyboard.
final class PageWeb: WKWebView {
    var eager = false
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { eager || super.acceptsFirstMouse(for: e) }
}
/// Skyglide has no menu bar of its own, so the usual keys are answered here.
private final class PageFrame: NSWindow {
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        guard e.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else { return super.performKeyEquivalent(with: e) }
        switch e.charactersIgnoringModifiers {
        case "w": performClose(nil)
        case "c": NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: self)
        case "a": NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: self)
        case "p": guard let web = contentView as? WKWebView else { return false }; web.printOperation(with: .shared).runModal(for: self, delegate: nil, didRun: nil, contextInfo: nil)
        default: return super.performKeyEquivalent(with: e)
        }
        return true
    }
}
