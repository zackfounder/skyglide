import AppKit
import GlideProofKit
import WebKit

/// A public test in a window of its own, in the size its rules name. It is only shown: no script of ours runs in it, nothing is read out of it, nothing is saved and nothing is downloaded.
/// What it says is read from the screen by whoever runs the test, as a person would.
@MainActor final class SitePage: NSObject, WKNavigationDelegate, WKUIDelegate {
    private static var kept: SitePage?
    /// The only sites this opens.
    nonisolated static let hosts = ["lxysl-skydive-arena.static.hf.space", "humanbenchmark.com", "www.humanbenchmark.com"]
    private let window: NSWindow, web: WKWebView, state: URL
    private var now = WebState()

    nonisolated static func isAllowed(_ u: URL?) -> Bool { u.map { $0.scheme == "https" && hosts.contains($0.host?.lowercased() ?? "") && $0.port == nil && $0.user == nil } ?? false }
    nonisolated static func run(_ address: String, _ width: String, _ height: String, state: URL) -> Never {
        MainActor.assumeIsolated {
            guard let u = URL(string: address), isAllowed(u), let w = Double(width), let h = Double(height), (300...4000).contains(w), (300...4000).contains(h) else { exit(2) }
            let app = NSApplication.shared; app.setActivationPolicy(.regular)
            let p = SitePage(w, h, state); kept = p
            let parent = getppid(); Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in if getppid() != parent { exit(0) } }
            DispatchQueue.main.async { MainActor.assumeIsolated { p.window.center(); p.window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); p.web.load(URLRequest(url: u)) } }
            app.run(); exit(0)
        }
    }
    init(_ w: Double, _ h: Double, _ state: URL) {
        self.state = state
        let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: w, height: h), styleMask: [.titled], backing: .buffered, defer: false)
        web = WKWebView(frame: .zero, configuration: c)
        window.title = "Public test"; window.isReleasedWhenClosed = false; window.appearance = NSAppearance(named: .aqua); window.contentView = web
        super.init(); web.navigationDelegate = self; web.uiDelegate = self
    }
    /// The page itself stays on its site. Frames inside it, such as ads, may load what they like but lead nowhere.
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
        if a.shouldPerformDownload { return .cancel }
        return a.targetFrame?.isMainFrame == false || Self.isAllowed(a.request.url) && a.targetFrame != nil ? .allow : .cancel
    }
    func webView(_ w: WKWebView, decidePolicyFor r: WKNavigationResponse) async -> WKNavigationResponsePolicy { r.canShowMIMEType ? .allow : .cancel }
    /// No camera, no microphone.
    func webView(_ w: WKWebView, requestMediaCapturePermissionFor o: WKSecurityOrigin, initiatedByFrame f: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) { decisionHandler(.deny) }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { now.ready = true; save() }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { now.trouble = e.localizedDescription; save() }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { now.trouble = e.localizedDescription; save() }
    private func save() { if let d = try? JSONEncoder().encode(now) { try? d.write(to: state, options: .atomic) } }
}
