import AppKit
import GlideKit
import SwiftUI

/// Ordinary windows. Opening one brings Skyglide forward, because the user asked for it.
@MainActor public final class SettingsWindow {
    let settings: GlideSettings; private var window: NSWindow?
    public init(settings: GlideSettings) { self.settings = settings }
    public func show() {
        window = window ?? plainWindow(SettingsView(settings: settings), size: CGSize(width: 720, height: 512))
        window?.title = Copy.settingsWindow(settings.values.language); front(window)
    }
    /// The Knowledge page, with the window that picks a folder or a file when that was asked for.
    public func showKnowledge(picking: Bool) { settings.asksForKnowledge = true; settings.knowledge.part = .notes; show(); if picking { settings.knowledge.pick(settings.values.language) } }
}
@MainActor public final class SetupWindow {
    public let model: SetupModel; let settings: GlideSettings; private var window: NSWindow?
    public init(settings: GlideSettings, checker: PermissionChecking? = nil) { self.settings = settings; model = SetupModel(checker: checker ?? SystemPermissions()) }
    public func show() {
        model.refresh()
        window = window ?? plainWindow(SetupView(model: model, settings: settings), size: CGSize(width: 600, height: 520))
        window?.title = Copy.setupWindow(settings.values.language); front(window)
    }
    public func close() { window?.close(); window = nil }
}
@MainActor func plainWindow<V: View>(_ v: V, size: CGSize) -> NSWindow {
    let w = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: true)
    w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.isReleasedWhenClosed = false; w.contentView = NSHostingView(rootView: v); w.setContentSize(size); w.center(); return w
}
/// macOS ignores a background app that asks to come forward, so the window is ordered in front itself,
/// and the keyboard follows through Accessibility, which Skyglide is already allowed to use.
@MainActor func front(_ w: NSWindow?) {
    NSApp.activate(); w?.makeKeyAndOrderFront(nil); w?.orderFrontRegardless()
    if !NSApp.isActive, AXIsProcessTrusted() { DispatchQueue.global().async { AXUIElementSetAttributeValue(AXUIElementCreateApplication(getpid()), kAXFrontmostAttribute as CFString, kCFBooleanTrue) } }
}

/// The menu bar item. All callbacks are plain closures.
@MainActor public final class MenuBarItem: NSObject, NSMenuDelegate {
    public var onType: () -> Void = {}, onBig: () -> Void = {}, onAnswer: () -> Void = {}, onPage: () -> Void = {}, onUndo: () -> Void = {}, onStop: () -> Void = {}
    public var onSettings: () -> Void = {}, onSetup: () -> Void = {}, onQuit: () -> Void = { NSApp.terminate(nil) }
    /// Filled ring while Skyglide works.
    public var isWorking = false { didSet { if isWorking != oldValue { draw() } } }
    /// Three quiet dots under the line while the microphone is open for the name.
    public var isHearing = false { didSet { if isHearing != oldValue { draw() } } }
    /// A small keyhole beside the line for as long as sensitive mode is on.
    public var isSensitive = false { didSet { if isSensitive != oldValue { draw() } } }
    /// Switches sensitive mode on or off. Nil: this copy has no vault, so the menu does not offer it.
    public var onSensitive: (() -> Void)?
    private func draw() {
        let i = GlideIcon.menuBar(active: isWorking, hearing: isHearing, sensitive: isSensitive), l = settings.values.language
        item?.button?.image = i; item?.button?.setAccessibilityLabel((isHearing && l == .fr ? "Skyglide, micro ouvert" : i.accessibilityDescription ?? "Skyglide") + (isSensitive ? ", " + SensitiveCopy.sign(l) : ""))
        item?.button?.toolTip = isSensitive ? "Skyglide, " + SensitiveCopy.sign(l) : nil
    }
    /// "9:41" next to the mark while a timer runs. Nil: only the mark.
    public var countdown: String? { didSet { if countdown != oldValue { count() } } }
    private func count() {
        guard let i = item, let b = i.button else { return }
        i.length = countdown == nil ? NSStatusItem.squareLength : NSStatusItem.variableLength; b.imagePosition = countdown == nil ? .imageOnly : .imageLeading
        b.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular); b.title = countdown ?? ""
    }
    /// The pages kept on this Mac, newest first, with the day each was made. Asked each time the menu opens.
    public struct Earlier { let id: UUID, title: String, day: String; public init(id: UUID, title: String, day: String) { self.id = id; self.title = title; self.day = day } }
    public var pages: () -> [Earlier] = { [] }, onEarlier: (UUID) -> Void = { _ in }, onForgetPages: () -> Void = {}
    /// Shown at the top of the menu while there are any.
    public var timers: TimerBoard?
    public var canUndo = false, hasPage = false, needsAnswer = false
    private let settings: GlideSettings; private var item: NSStatusItem?
    let menu = NSMenu()
    var edition = Edition.current

    public init(settings: GlideSettings) { self.settings = settings; super.init(); menu.delegate = self; menu.autoenablesItems = false }
    public func install() {
        let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        i.button?.image = GlideIcon.menuBar(); i.button?.setAccessibilityLabel("Skyglide"); i.menu = menu; item = i
    }
    public func menuNeedsUpdate(_ m: NSMenu) { rebuild() }
    func rebuild() {
        let l = settings.values.language; menu.removeAllItems()
        func add(_ c: Copy, _ f: @escaping () -> Void, on: Bool = true, key: String = "", checked: Bool = false) {
            let i = MenuAction(title: c(l), key: key, run: f); i.isEnabled = on; i.state = checked ? .on : .off; menu.addItem(i)
        }
        if let b = timers, !b.rows.isEmpty {
            let i = NSMenuItem(), v = NSHostingView(rootView: TimerView(board: b)); v.setFrameSize(v.fittingSize); i.view = v; menu.addItem(i); menu.addItem(.separator())
        }
        if needsAnswer { add(.menuAnswer, onAnswer) }
        add(.menuType, onType); add(.menuBig, onBig)
        if isWorking { add(.menuStop, onStop) }
        if hasPage { add(.menuPage, onPage) }
        let kept = pages()
        if !kept.isEmpty {
            let i = NSMenuItem(title: Copy.menuPages(l), action: nil, keyEquivalent: ""), sub = NSMenu(); sub.autoenablesItems = false
            for p in kept.prefix(10) {
                let name = p.title.count > 48 ? p.title.prefix(47) + "…" : p.title, one = MenuAction(title: name, key: "", run: { [onEarlier] in onEarlier(p.id) })
                if #available(macOS 14.4, *) { one.subtitle = p.day } else { one.title = "\(name), \(p.day)" }
                sub.addItem(one)
            }
            sub.addItem(.separator()); sub.addItem(MenuAction(title: Copy.menuForgetPages(l), key: "", run: onForgetPages)); i.submenu = sub; menu.addItem(i)
        }
        add(.menuUndo, onUndo, on: canUndo)
        menu.addItem(.separator())
        add(.menuPrivate, { [settings] in settings.values.privateMode.toggle() }, checked: settings.values.privateMode)
        if let f = onSensitive { let i = MenuAction(title: (isSensitive ? SensitiveCopy.menuOff : .menuOn)(l), key: "", run: f); i.state = isSensitive ? .on : .off; menu.addItem(i) }
        add(.menuWake, { [settings] in settings.values.listensForName.toggle() }, checked: settings.values.listensForName)
        add(.menuSettings, onSettings, key: ",")
        add(.menuSetup, onSetup)
        menu.addItem(.separator())
        add(.menuQuit, onQuit, key: "q")
        if let t = VersionLine.menu(edition) { let i = NSMenuItem(); i.attributedTitle = t; i.isEnabled = false; menu.addItem(.separator()); menu.addItem(i) }
    }
}
private final class MenuAction: NSMenuItem {
    let run: () -> Void
    init(title: String, key: String, run: @escaping () -> Void) { self.run = run; super.init(title: title, action: #selector(go), keyEquivalent: key); target = self }
    required init(coder: NSCoder) { fatalError() }
    @objc private func go() { run() }
}
