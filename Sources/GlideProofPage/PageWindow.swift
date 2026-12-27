import AppKit
import GlideProofKit

/// Ordinary macOS controls on warm paper. Always light, so every run sees the same page.
@MainActor final class PageWindow {
    let window: NSWindow
    private let store: PageStore, scroll = NSScrollView(), sheet = Sheet()
    private var fields: [(String, NSTextField)] = [], boxes: [(String, NSButton)] = [], menus: [(String, NSPopUpButton)] = []
    private var timer: Timer?

    private final class Sheet: NSView { override var isFlipped: Bool { true } }
    private final class Push: NSButton { var pushed: () -> Void = {}; @objc func fire() { pushed() } }
    // The same values as Tokens.swift in GlideUI, which keeps them to itself.
    private static func color(_ h: UInt) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }
    private static let paper = color(0xF7F4EC), ink = color(0x24211D), muted = color(0x756F65)

    init(_ scene: Scene, store: PageStore) {
        self.store = store
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 640), styleMask: [.titled], backing: .buffered, defer: false)
        window.title = scene.title; window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua); window.backgroundColor = Self.paper
        let stack = NSStackView(); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 16
        let heading = Self.words(scene.title, size: 22, color: Self.ink)
        heading.font = NSFont(descriptor: NSFont.systemFont(ofSize: 22, weight: .medium).fontDescriptor.withDesign(.serif) ?? .init(), size: 22)
        stack.addArrangedSubview(heading); scene.items.forEach { stack.addArrangedSubview(view($0)) }

        for v in [stack, sheet, scroll] { v.translatesAutoresizingMaskIntoConstraints = false }
        sheet.addSubview(stack)
        scroll.documentView = sheet; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .legacy; scroll.drawsBackground = false; scroll.contentView.drawsBackground = false
        let content = NSView(frame: window.contentLayoutRect); window.contentView = content; content.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: content.topAnchor), scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            sheet.topAnchor.constraint(equalTo: scroll.contentView.topAnchor), sheet.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor), sheet.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            stack.topAnchor.constraint(equalTo: sheet.topAnchor, constant: 32), stack.bottomAnchor.constraint(equalTo: sheet.bottomAnchor, constant: -32),
            stack.leadingAnchor.constraint(equalTo: sheet.leadingAnchor, constant: 32), stack.trailingAnchor.constraint(equalTo: sheet.trailingAnchor, constant: -32),
        ])
        content.layoutSubtreeIfNeeded()
    }

    func open() {
        window.center(); window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        // `common` also runs while a menu is open.
        let t = Timer(timeInterval: 0.015, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.sample() } }
        RunLoop.main.add(t, forMode: .common); timer = t
        store.open()
    }

    /// Reads the controls themselves. A value written through accessibility tells no delegate, but it is there.
    func sample() {
        for (n, f) in fields { store.set(n, f.currentEditor()?.string ?? f.stringValue) }
        for (n, b) in boxes { store.set(n, b.state == .on ? "on" : "off") }
        for (n, m) in menus { store.set(n, m.titleOfSelectedItem ?? "") }
        let hidden = sheet.frame.height - scroll.contentView.bounds.height
        if hidden > 1 { store.scroll(max(0, min(1, scroll.contentView.bounds.minY / hidden))) }
    }

    // MARK: Drawing
    private static func words(_ s: String, size: CGFloat = 13, color: NSColor) -> NSTextField {
        let t = NSTextField(wrappingLabelWithString: s); t.font = .systemFont(ofSize: size); t.textColor = color; t.isSelectable = false
        t.preferredMaxLayoutWidth = 480; return t
    }
    private func button(_ title: String, _ id: String) -> NSButton {
        let b = Push(title: title, target: nil, action: #selector(Push.fire)); b.target = b; b.bezelStyle = .rounded
        b.pushed = { [weak self] in self?.sample(); self?.store.press(id) }       // first what the page holds, then the press
        return b
    }
    private func pair(_ name: String, _ v: NSControl) -> NSView {
        let l = Self.words(name, color: Self.muted); l.widthAnchor.constraint(equalToConstant: 120).isActive = true
        let s = NSStackView(views: [l, v]); s.spacing = 8; s.alignment = .firstBaseline; v.setAccessibilityLabel(name); v.cell?.setAccessibilityLabel(name); return s      // other apps are shown the cell
    }
    private func view(_ i: Scene.Item) -> NSView {
        switch i {
        case .text(let s): return Self.words(s, color: Self.ink)
        case .field(let n, let v):
            let f = NSTextField(string: v); f.widthAnchor.constraint(equalToConstant: 280).isActive = true; fields.append((n, f)); return pair(n, f)
        case .box(let n):
            let b = NSButton(checkboxWithTitle: n, target: nil, action: nil); boxes.append((n, b)); return b
        case .menu(let n, let options, let v):
            let m = NSPopUpButton(); m.addItems(withTitles: options); m.selectItem(withTitle: v); menus.append((n, m)); return pair(n, m)
        case .button(let t, let id): return button(t, id)
        case .line(let s, let t, let id):
            let l = Self.words(s, color: Self.ink); l.widthAnchor.constraint(equalToConstant: 280).isActive = true
            let h = NSStackView(views: [l, button(t, id)]); h.spacing = 8; h.alignment = .firstBaseline; return h
        }
    }
}
