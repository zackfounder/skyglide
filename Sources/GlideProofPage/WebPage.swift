import AppKit
import GlideProofKit
import WebKit

/// One MiniWoB++ task from its official site, in a window of its own. The page grades itself. Nothing is kept between tasks.
/// The same conditions as the published LiveStage runs: 200 % zoom and 65 seconds. The seed sets the page's own random numbers.
@MainActor final class WebPage: NSObject, WKNavigationDelegate {
    private static var kept: WebPage?
    static let site = "https://miniwob.farama.org/demos/miniwob/"
    private let window: NSWindow, web: WKWebView, seed: String, state: URL
    private var now = WebState(), last: Data?

    nonisolated static func run(task: String, seed: String, state: URL) -> Never {
        MainActor.assumeIsolated {
            guard task.range(of: "^[a-z0-9-]+$", options: .regularExpression) != nil, Int(seed) != nil, let u = URL(string: site + task + ".html") else { exit(2) }
            let app = NSApplication.shared; app.setActivationPolicy(.regular)
            let p = WebPage(seed, state); kept = p
            let parent = getppid(); Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in if getppid() != parent { exit(0) } }
            DispatchQueue.main.async { MainActor.assumeIsolated { p.window.center(); p.window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); p.web.load(URLRequest(url: u)) } }
            app.run(); exit(0)
        }
    }
    private init(_ seed: String, _ state: URL) {
        self.seed = seed; self.state = state
        let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 560), styleMask: [.titled], backing: .buffered, defer: false)
        web = WKWebView(frame: .zero, configuration: c); web.pageZoom = 2
        window.title = "Web task"; window.isReleasedWhenClosed = false; window.appearance = NSAppearance(named: .aqua); window.contentView = web
        super.init(); web.navigationDelegate = self
    }
    /// Only the task's own site. A link in a task goes nowhere else.
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let u = a.request.url else { return .cancel }
        return u.absoluteString.hasPrefix("https://miniwob.farama.org/") || u.scheme == "about" ? .allow : .cancel
    }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        guard !now.ready else { return }
        // The first thing done to the page is timed by the page. A click made through accessibility arrives as a click like any other.
        w.evaluateJavaScript("""
        Math.seedrandom('\(seed)'); core.EPISODE_MAX_TIME = 65000; core.startEpisodeReal(); window.__first = null;
        for (const e of ['mousedown','click','input','keydown','change','scroll','mousemove']) document.addEventListener(e, () => { if (window.__first === null && !WOB_DONE_GLOBAL) window.__first = performance.now(); }, true);
        true
        """) { [weak self] ok, e in MainActor.assumeIsolated {
            guard let self else { return }
            if ok == nil { self.now.trouble = "the task did not start: \(e?.localizedDescription ?? "")"; self.save(); return }
            RunLoop.main.add(Timer(timeInterval: 0.03, repeats: true) { _ in MainActor.assumeIsolated { self.look() } }, forMode: .common)      // also while a menu is open
        } }
    }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { now.trouble = e.localizedDescription; save() }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { now.trouble = e.localizedDescription; save() }

    private func look() {
        guard !now.done else { return }
        web.evaluateJavaScript("""
        (() => { const u = core.getUtterance(); return JSON.stringify({ task: typeof u === 'string' ? u : (u && u.utterance) || document.getElementById('query').textContent.trim(),
          done: WOB_DONE_GLOBAL, reward: WOB_RAW_REWARD_GLOBAL, reason: String(WOB_REWARD_REASON || ''), ago: window.__first === null ? -1 : performance.now() - window.__first }) })()
        """) { [weak self] r, _ in MainActor.assumeIsolated {
            guard let self, !self.now.done, let s = r as? String, let o = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] else { return }
            if !self.now.ready { self.now.task = o["task"] as? String ?? ""; self.now.ready = true }
            if self.now.first == nil, let ago = o["ago"] as? Double, ago >= 0 { self.now.first = nowMs() - ago }
            if o["done"] as? Bool == true { self.now.done = true; self.now.at = nowMs(); self.now.reward = (o["reward"] as? NSNumber)?.doubleValue ?? 0; self.now.reason = o["reason"] as? String ?? "" }
            self.save()
        } }
    }
    private func save() { if let d = try? JSONEncoder().encode(now), d != last { last = d; try? d.write(to: state, options: .atomic) } }
}
