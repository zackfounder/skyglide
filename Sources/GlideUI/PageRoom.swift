import AppKit

/// How tall the window of a full page is: as tall as what is on it, never taller than before (800), and never so low that a few lines look lost.
/// Whoever pulls the window to another size keeps that size, also for later pages.
@MainActor final class PageRoom: NSObject {
    static let least = 400.0, most = 800.0
    private static let key = "PageSizedByHand"
    private let store: UserDefaults
    init(store: UserDefaults = .standard) { self.store = store }
    var isUsers: Bool { get { store.bool(forKey: Self.key) } set { store.set(newValue, forKey: Self.key) } }

    /// The new frame, or nil when nothing should change. The top edge stays where it is, unless the window would leave the screen at the bottom.
    static func frame(_ was: CGRect, content: Double, area: CGRect, shrink: Bool) -> CGRect? {
        let tall = min(max(content.rounded(.up), least), most, area.height - 40)
        guard abs(tall - was.height) > 1, shrink || tall > was.height else { return nil }
        let y = max(was.maxY - tall, area.minY + 8)
        return CGRect(x: was.minX, y: min(y, area.maxY - tall), width: was.width, height: tall)
    }
    /// While a page is being written the window only grows, so it does not jump. At the end it may become smaller.
    func fit(_ w: NSWindow, content: Double, shrink: Bool) {
        guard !isUsers, !w.isMiniaturized, !w.styleMask.contains(.fullScreen), !w.inLiveResize, let area = (w.screen ?? NSScreen.main)?.visibleFrame, let f = Self.frame(w.frame, content: content, area: area, shrink: shrink) else { return }
        w.setFrame(f, display: true, animate: false)
    }
    func opened(_ w: NSWindow) {
        NotificationCenter.default.addObserver(self, selector: #selector(pulled), name: NSWindow.didEndLiveResizeNotification, object: w)
        // The size that was kept from an earlier page is not one the user chose.
        if !isUsers { var f = w.frame; f.origin.y = f.maxY - Self.least; f.size.height = Self.least; w.setFrame(f, display: false) }
    }
    @objc private func pulled() { isUsers = true }
}
