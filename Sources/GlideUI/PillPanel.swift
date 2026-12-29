import AppKit
import SwiftUI

/// Floats above full screen apps on every Space and never activates Skyglide.
@MainActor final class PillPanel: NSPanel {
    static let rim: CGFloat = 32, lift: CGFloat = 16 // room for the shadow, distance from the bottom edge
    var keys: (PillKey) -> Bool = { _ in false }
    var keyboardChanged: (Bool) -> Void = { _ in }
    var dismissed: () -> Void = {}
    private var mayTakeKeys = false, generation = 0, place: NSScreen?
    private var measure: () -> CGFloat = { Pill.compact }

    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: Pill.width + 2 * Self.rim, height: Pill.compact + 2 * Self.rim),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true; level = .statusBar      // in this order: isFloatingPanel sets the level itself, to one that many windows cover
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false; worksWhenModal = true; animationBehavior = .none; isReleasedWhenClosed = false
        isOpaque = false; backgroundColor = .clear; hasShadow = false; becomesKeyOnlyIfNeeded = false; alphaValue = 0
        title = "Skyglide"
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { guard let self, self.isVisible else { return }; self.place = nil; self.setFrame(self.frame(for: self.frame.height), display: true) }
        }
    }
    func install(_ pill: Pill) {
        let host = PillHost(rootView: AnyView(pill.padding(Self.rim).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)))
        host.sizingOptions = []; contentView = host
        measure = { [weak self] in
            let h = NSHostingView(rootView: pill); h.appearance = self?.effectiveAppearance
            h.setFrameSize(CGSize(width: Pill.width, height: 10)); h.layoutSubtreeIfNeeded()
            return ceil(NSHostingController(rootView: pill).sizeThatFits(in: CGSize(width: Pill.width, height: 10_000)).height)
        }
    }

    override var canBecomeKey: Bool { mayTakeKeys }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
    override func becomeKey() { super.becomeKey(); keyboardChanged(true) }
    override func resignKey() { super.resignKey(); keyboardChanged(false) }
    override func close() { dismissed(); super.close() }
    override func cancelOperation(_ sender: Any?) { _ = keys(.escape) }
    /// Command V and the like go through the Edit menu, also while another app is the active one.
    override func performKeyEquivalent(with e: NSEvent) -> Bool { super.performKeyEquivalent(with: e) || isKeyWindow && NSApp.mainMenu?.performKeyEquivalent(with: e) == true }
    override func sendEvent(_ e: NSEvent) {
        if e.type == .keyDown, let k = PillKey(e), keys(k) { return }
        super.sendEvent(e)
    }
    func takeKeyboard() { mayTakeKeys = true; makeKeyAndOrderFront(nil) }

    /// Where the pointer line leaves the pill, in Cocoa coordinates.
    var lineStart: CGPoint? { isVisible ? CGPoint(x: frame.midX, y: frame.minY + Self.rim + Pill.compact) : nil }

    func scrollRows(_ d: CGFloat) {
        func find(_ v: NSView) -> NSScrollView? { v as? NSScrollView ?? v.subviews.lazy.compactMap(find).first }
        guard let s = contentView.flatMap(find), let doc = s.documentView else { return }
        let top = max(0, doc.frame.height - s.contentView.bounds.height)
        s.contentView.scroll(to: CGPoint(x: 0, y: min(top, max(0, s.contentView.bounds.minY + d)))); s.reflectScrolledClipView(s.contentView)
    }

    /// `height` nil means measure the open card.
    func present(height: CGFloat?, mayTakeKeys keysAllowed: Bool, newPlace: Bool) {
        generation += 1; let g = generation, still = Motion.reduced
        if newPlace || place == nil { place = NSScreen.main ?? NSScreen.screens.first }
        let target = frame(for: (height ?? measure()) + 2 * Self.rim)
        if isVisible, target.height < frame.height, !still { // shrink once the content has settled
            DispatchQueue.main.asyncAfter(deadline: .now() + Motion.slow) { [weak self] in if self?.generation == g { self?.setFrame(target, display: true) } }
        } else if frame != target { setFrame(target, display: true) }
        mayTakeKeys = keysAllowed
        if isKeyWindow, !keysAllowed { orderOut(nil) } // hands the keyboard back to the user's app
        if !isVisible || newPlace { orderFrontRegardless() }      // again for every new request: something may have come in front meanwhile
        // Short for one line, because the pill itself opens from a dot. See Pill.opening.
        if alphaValue < 1 { NSAnimationContext.runAnimationGroup { $0.duration = still ? 0 : height == nil ? Motion.quick : 0.08; animator().alphaValue = 1 } }
    }
    func hide(_ done: @escaping @MainActor () -> Void) {
        generation += 1; let g = generation; mayTakeKeys = false
        if isKeyWindow { orderOut(nil); orderFrontRegardless() }
        NSAnimationContext.runAnimationGroup({ $0.duration = Motion.reduced ? 0 : 0.2; animator().alphaValue = 0 }) { [weak self] in
            MainActor.assumeIsolated { guard let self, self.generation == g else { return }; self.orderOut(nil); done() }
        }
    }
    private func frame(for height: CGFloat) -> CGRect {
        guard let s = (place.flatMap { p in NSScreen.screens.first { $0 == p } } ?? NSScreen.main ?? NSScreen.screens.first) else { return frame }
        let v = s.visibleFrame, w = Pill.width + 2 * Self.rim
        return CGRect(x: (v.midX - w / 2).rounded(), y: v.minY + Self.lift - Self.rim, width: w, height: height)
    }
}

/// The first click on a button works without the panel being active.
private final class PillHost: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
