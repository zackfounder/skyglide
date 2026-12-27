import AppKit
import GlideProofKit
import WebKit

/// One of our own small games in a window of its own. The game grades itself, and only what it says is written down.
@MainActor final class PlayPage: NSObject, WKNavigationDelegate {
    private static var kept: PlayPage?
    private let window: NSWindow, web: WKWebView, state: URL
    private var now = PlayState(), last: Data?

    nonisolated static func run(_ name: String, seed: String, state: URL) -> Never {
        MainActor.assumeIsolated {
            guard (PlayGames.names + PlayGames.checks).contains(name), let n = Int(seed) else { exit(2) }
            let app = NSApplication.shared; app.setActivationPolicy(.regular)
            let p = PlayPage(PlayGames.titles[name]!, state); kept = p
            let parent = getppid(); Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in if getppid() != parent { exit(0) } }
            DispatchQueue.main.async { MainActor.assumeIsolated { p.window.center(); p.window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); p.web.loadHTMLString(PlayGames.page(name, seed: n), baseURL: nil) } }
            app.run(); exit(0)
        }
    }
    init(_ title: String, _ state: URL) {
        self.state = state
        let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        web = WKWebView(frame: .zero, configuration: c)
        window.title = title; window.isReleasedWhenClosed = false; window.appearance = NSAppearance(named: .aqua); window.contentView = web
        super.init(); web.navigationDelegate = self
    }
    /// The page is written here and leads nowhere.
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy { a.request.url?.scheme == "about" ? .allow : .cancel }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        now.ready = true; save()
        RunLoop.main.add(Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }, forMode: .common)
    }
    private func look() {
        guard !now.done else { return }
        web.evaluateJavaScript("window.__state()") { [weak self] r, _ in MainActor.assumeIsolated { if let self, let s = r as? String { Self.read(s, into: &self.now); self.save() } } }
    }
    nonisolated static func read(_ s: String, into p: inout PlayState) {
        guard let o = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] else { return }
        func n(_ k: String) -> Int { (o[k] as? NSNumber)?.intValue ?? 0 }
        p.started = o["started"] as? Bool ?? p.started; p.done = o["done"] as? Bool ?? false; p.reward = (o["reward"] as? NSNumber)?.doubleValue ?? 0
        p.good = n("good"); p.bad = n("bad"); p.missed = n("missed"); p.rounds = n("rounds"); p.reactions = (o["reactions"] as? [NSNumber])?.map(\.doubleValue) ?? []
    }
    private func save() { if let d = try? JSONEncoder().encode(now), d != last { last = d; try? d.write(to: state, options: .atomic) } }
}
