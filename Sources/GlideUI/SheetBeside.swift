import AppKit
import GlideKit
import QuartzCore
import SwiftUI
import WebKit

/// Where the small sheet may lie. Cocoa coordinates, no screen needed.
struct SheetPlace: Equatable {
    static let width: CGFloat = 408, gap: CGFloat = 14, least: CGFloat = 200, margin: CGFloat = 10
    /// The largest the sheet may become. It hangs from the top of this.
    let room: CGRect
    /// The side that touches the window: the sheet opens from here.
    let hinge: CGRectEdge

    /// Beside the window when there is room on one side, else over the part of it with the fewest marks. Nil when it could only cover a marked control.
    static func find(window: CGRect, screen: CGRect, marked: [CGRect]) -> SheetPlace? {
        let area = screen.insetBy(dx: margin, dy: margin), keep = marked.map { $0.insetBy(dx: -8, dy: -8) }, w = min(width, area.width)
        func hang(_ x: CGFloat) -> CGRect { CGRect(x: x, y: area.minY, width: w, height: area.height) }
        for (x, edge) in [(window.maxX + gap, CGRectEdge.minXEdge), (window.minX - gap - w, .maxXEdge)] where x >= area.minX && x + w <= area.maxX {
            if let r = free(hang(x), keep, near: window.maxY) { return SheetPlace(room: r, hinge: edge) }
        }
        // Over the window or in front of its edge: every column is tried, and the one with the most free height wins, sides first.
        let columns = stride(from: area.maxX - w, through: area.minX, by: -24).map { $0 } + [area.minX]
        func outside(_ r: CGRect) -> CGFloat { let i = r.intersection(window); return r.width - (i.isNull ? 0 : i.width) }
        let best = columns.compactMap { x in free(hang(x), keep, near: window.maxY).map { ($0, min($0.height, 620) + outside($0) * 1.2 + (x == columns[0] || x == area.minX ? 40 : 0)) } }.max { $0.1 < $1.1 }
        return best.map { SheetPlace(room: $0.0, hinge: $0.0.midX >= window.midX ? .maxXEdge : .minXEdge) }
    }
    /// The tallest free stretch of a column. Marks cut it into pieces.
    private static func free(_ column: CGRect, _ keep: [CGRect], near top: CGFloat) -> CGRect? {
        var spans = [(column.minY, column.maxY)]
        for k in keep where k.minX < column.maxX && k.maxX > column.minX { spans = spans.flatMap { a, b in k.maxY <= a || k.minY >= b ? [(a, b)] : [(a, k.minY), (k.maxY, b)] } }
        return spans.filter { $0.1 - $0.0 >= least }.max { min($0.1 - $0.0, 620) + ($0.1 >= top ? 1 : 0) < min($1.1 - $1.0, 620) + ($1.1 >= top ? 1 : 0) }.map { CGRect(x: column.minX, y: $0.0, width: column.width, height: $0.1 - $0.0) }
    }
    /// Level with the top of the window, and moved up when it needs more height.
    func frame(height: CGFloat, top: CGFloat) -> CGRect {
        let h = min(room.height, max(120, height)), y = max(room.minY, min(room.maxY, top) - h)
        return CGRect(x: room.minX, y: y.rounded(), width: room.width, height: h.rounded())
    }
}

/// The sheet turns open on its hinge like a page in a notebook, seen from straight in front.
enum Unfold {
    static let time = 0.46, steps = 18
    /// It swings in from behind, so it never grows past its own edge. For a layer of this size, whose own zero is at `anchor`, turned by `angle` round the hinge.
    static func turn(_ size: CGSize, anchor: CGPoint, hinge: CGRectEdge, angle: Double) -> CATransform3D {
        let x = (hinge == .minXEdge ? 0 : size.width) - anchor.x * size.width, y = size.height / 2 - anchor.y * size.height
        var eye = CATransform3DIdentity; eye.m34 = -1 / 1100
        let r = CATransform3DConcat(CATransform3DMakeRotation(hinge == .minXEdge ? angle : -angle, 0, 1, 0), eye)
        return CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(-x, -y, 0), r), CATransform3DMakeTranslation(x, y, 0))
    }
    /// 1 is folded away, 0 is open. Quick at first, then it settles.
    static func left(_ u: Double) -> Double { pow(1 - u, 2.6) }
    static func frames(_ size: CGSize, anchor: CGPoint, hinge: CGRectEdge) -> [CATransform3D] { (0...steps).map { turn(size, anchor: anchor, hinge: hinge, angle: left(Double($0) / Double(steps)) * 88 * .pi / 180) } }
    /// Both layers must be the same size: the paper that turns, and a flat shade on it that lifts.
    @MainActor static func play(_ paper: CALayer, shade: CALayer, hinge: CGRectEdge, at t: CFTimeInterval) {
        paper.play("transform", frames(paper.bounds.size, anchor: paper.anchorPoint, hinge: hinge).map { NSValue(caTransform3D: $0) }, times: (0...steps).map { Double($0) / Double(steps) }, at: t, for: time)
        paper.play("opacity", [0, 1], at: t, for: 0.05); shade.play("opacity", (0...steps).map { left(Double($0) / Double(steps)) * 0.22 }, times: (0...steps).map { Double($0) / Double(steps) }, at: t, for: time)
    }
}

/// The paper itself: a quiet strip to hold it by, and under it the page. It takes clicks and turns 3D models without ever taking the keyboard.
@MainActor final class SheetPaper: NSView {
    static let strip: CGFloat = 40, rim: CGFloat = 28
    let sheet = NSView(), inner = NSView(), shade = CALayer()
    private let edge = CAShapeLayer(), bar: NSHostingView<SheetBar>
    var hinge = CGRectEdge.minXEdge { didSet { needsLayout = true } }
    var moved: (CGPoint?) -> Void = { _ in }
    private(set) weak var web: NSView?

    init(settings: GlideSettings?, full: @escaping () -> Void, close: @escaping () -> Void) {
        bar = FirstClick(rootView: SheetBar(l: settings?.values.language ?? .en, full: full, close: close))
        super.init(frame: .zero); wantsLayer = true; layer?.masksToBounds = false
        sheet.wantsLayer = true; sheet.layer?.masksToBounds = false; inner.wantsLayer = true; inner.layer?.cornerRadius = Radius.card; inner.layer?.cornerCurve = .continuous; inner.layer?.masksToBounds = true
        addSubview(sheet); sheet.addSubview(inner); inner.addSubview(bar); bar.sizingOptions = []
        edge.fillColor = nil; edge.lineWidth = 1; edge.zPosition = 2; shade.opacity = 0; shade.zPosition = 3; sheet.layer?.addSublayer(edge); inner.layer?.addSublayer(shade)
    }
    required init?(coder: NSCoder) { nil }
    func hold(_ w: NSView) { web = w; w.removeFromSuperview(); inner.addSubview(w, positioned: .below, relativeTo: bar); needsLayout = true }
    override var isFlipped: Bool { false }
    override func layout() {
        super.layout(); sheet.frame = bounds.insetBy(dx: Self.rim, dy: Self.rim); inner.frame = sheet.bounds
        let b = inner.bounds; bar.frame = CGRect(x: 0, y: b.maxY - Self.strip, width: b.width, height: Self.strip); web?.frame = CGRect(x: 0, y: 0, width: b.width, height: max(0, b.height - Self.strip))
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let shape = CGPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), cornerWidth: Radius.card, cornerHeight: Radius.card, transform: nil)
        edge.frame = b; edge.path = shape; shade.frame = b; sheet.layer?.shadowPath = shape; colour(); CATransaction.commit()
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsLayout = true }
    private func colour() {
        let p = Palette.current(on: self), s = sheet.layer
        inner.layer?.backgroundColor = NSColor(hex: p.paper).cgColor; edge.strokeColor = NSColor(hex: p.line).cgColor; shade.backgroundColor = NSColor(hex: p.shadow).cgColor
        s?.shadowColor = NSColor(hex: p.shadow).cgColor; s?.shadowOpacity = Float(p.shadowOpacity) * 1.4; s?.shadowRadius = 14; s?.shadowOffset = CGSize(width: 0, height: -5)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect], owner: self))
    }
    /// Counted from the top of the page, as the page counts.
    override func mouseMoved(with e: NSEvent) { guard let web else { return }; let p = web.convert(e.locationInWindow, from: nil); moved(web.bounds.contains(p) ? CGPoint(x: p.x, y: web.isFlipped ? p.y : web.bounds.height - p.y) : nil) }
    override func mouseExited(with e: NSEvent) { moved(nil) }
    func unfold(at t: CFTimeInterval) { layoutSubtreeIfNeeded(); if let l = sheet.layer { Unfold.play(l, shade: shade, hinge: hinge, at: t) } }
}
private final class FirstClick: NSHostingView<SheetBar> { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }

struct SheetBar: View {
    let l: Language, full: () -> Void, close: () -> Void
    @Environment(\.ink) private var ink
    var body: some View {
        HStack(spacing: Space.one) {
            Button(Copy.sheetFull(l), action: full).buttonStyle(QuietButton(small: true))
            Spacer(minLength: 0)
            Button(action: close) { Image(systemName: "xmark").font(.system(size: 11, weight: .medium)).foregroundStyle(ink.muted).frame(width: 28, height: 28).contentShape(Rectangle()) }
                .buttonStyle(Bare()).accessibilityLabel(Copy.close(l))
        }
        .padding(.leading, 16).padding(.trailing, 12).frame(maxWidth: .infinity, maxHeight: .infinity).background(DragStrip()).background(ink.paper)
    }
}
private struct DragStrip: NSViewRepresentable {
    final class Grip: NSView {
        override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
        override func mouseDown(with e: NSEvent) { window?.performDrag(with: e) }
    }
    func makeNSView(context: Context) -> Grip { Grip() }
    func updateNSView(_ v: Grip, context: Context) {}
}

/// Never key and never active, so the app that is explained keeps the keyboard.
final class SheetPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .floating; collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]; isFloatingPanel = true; hidesOnDeactivate = false; isReleasedWhenClosed = false; animationBehavior = .none
        isOpaque = false; backgroundColor = .clear; hasShadow = false; title = "Skyglide"
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
}

/// Opens the sheet beside a window, ties its steps to the marks, and takes everything away together.
@MainActor final class SheetBeside {
    /// Given by the page: a call into its script that answers with a number, never with words.
    let ask: (String, [String: Any]) async -> Double?
    var settings: GlideSettings?, items: () -> [MarkPlan.Item] = { [] }, redraw: (Int) -> Void = { _ in }, full: () -> Void = {}, closed: () -> Void = {}
    /// False in tests: everything is laid out, nothing is put on the screen.
    var onScreen = true
    private(set) var panel: SheetPanel?, paper: SheetPaper?, place: SheetPlace?, now = 0, ticked: Set<Int> = [], numbers: [Int] = []
    private let line = PenBoard(); private var window = CGRect.zero, homes: Set<pid_t> = [], watchers: [Any] = [], seekers: [NSObjectProtocol] = [], asking = false, moving = 0, held = false
    var isUp: Bool { panel != nil }
    /// The user is in another app. The sheet waits out of sight, and nothing leads to it.
    private(set) var isAway = false { didSet { if isAway != oldValue { awayChanged() } } }
    var awayChanged: () -> Void = {}, frontmost: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    /// What a tag should stay clear of: where the sheet is, and where it may still grow.
    var reach: CGRect? { held ? frame : place?.room ?? frame }
    /// Without the room for its shadow.
    var frame: CGRect? { panel.map { $0.frame.insetBy(dx: SheetPaper.rim, dy: SheetPaper.rim) } }
    init(ask: @escaping (String, [String: Any]) async -> Double?) { self.ask = ask }

    /// `area` is what was read in the window in front, in accessibility coordinates. The window itself is looked up by place, never by content.
    static func window(under area: CGRect, of app: pid_t?, mainHeight: CGFloat) -> CGRect? {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        guard area.width > 1 else { return nil }
        let list = all.filter { app == nil || $0[kCGWindowOwnerPID as String] as? pid_t == app }
        return MarkWatch.under(CGPoint(x: area.midX, y: area.midY), in: list, me: getpid()).map { PointerGeometry.cocoa(fromAX: $0.bounds, mainHeight: mainHeight) }
    }
    /// Unfolds with the page in it. False when the sheet could only lie on a marked control.
    func open(_ web: NSView, over area: CGRect, of app: pid_t? = nil) async -> Bool {
        close(); guard let main = NSScreen.screens.first else { return false }
        let read = PointerGeometry.cocoa(fromAX: area, mainHeight: main.frame.height)
        window = (onScreen ? Self.window(under: area, of: app, mainHeight: main.frame.height) : nil) ?? (area.width > 1 ? read : main.visibleFrame.insetBy(dx: 200, dy: 100))
        let screen = NSScreen.screens.max { let a = $0.frame.intersection(window), b = $1.frame.intersection(window); return a.width * a.height < b.width * b.height } ?? main
        guard let spot = SheetPlace.find(window: window, screen: screen.visibleFrame, marked: items().map(\.loop.box)) else { return false }
        place = spot; web.setFrameSize(CGSize(width: spot.room.width, height: 400))
        let p = SheetPanel(), v = SheetPaper(settings: settings, full: { [weak self] in self?.full() }, close: { [weak self] in self?.close(); self?.closed() })
        p.appearance = settings?.values.appearance.ns; v.hinge = spot.hinge; v.hold(web); v.moved = { [weak self] in self?.look($0) }; p.contentView = v
        panel = p; paper = v; homes = Set([app ?? frontmost()].compactMap { $0 })
        // The page has its width before it is asked for its height.
        p.setFrame(spot.frame(height: 400, top: window.maxY).insetBy(dx: -SheetPaper.rim, dy: -SheetPaper.rim), display: false); v.layoutSubtreeIfNeeded()
        let high = await height(); guard panel === p else { return false }
        p.setFrame(spot.frame(height: high, top: window.maxY).insetBy(dx: -SheetPaper.rim, dy: -SheetPaper.rim), display: true)
        let still = Motion.reduced; now = numbers.first { !ticked.contains($0) } ?? 0
        if onScreen { watch() }
        // The user may have gone elsewhere meanwhile. Then it only waits, and `front` shows it when they are back.
        isAway = !isHome(frontmost()); if isAway { return true }
        // The pen goes round the mark once more, runs to the edge of the sheet, and the sheet opens there.
        if now > 0 { redraw(now) }
        if now > 0 { await tie(from: still ? nil : MarkInk.loopTime * 0.8) }
        guard panel === p else { return false }
        if isAway { return true }
        if onScreen { p.orderFrontRegardless() }
        if !still { v.unfold(at: CACurrentMediaTime() + (now > 0 ? MarkInk.loopTime * 0.8 + SheetLine.time * 0.7 : 0)) }
        return true
    }
    private func isHome(_ pid: pid_t?) -> Bool { pid.map { homes.contains($0) || $0 == getpid() } ?? true }
    /// The lesson goes on in this app too.
    func belongs(to pid: pid_t) { guard isUp, homes.insert(pid).inserted, let f = frontmost() else { return }; front(f) }
    private func height() async -> CGFloat { SheetPaper.strip + CGFloat(await ask("return glide.height()", [:]) ?? 200) }
    /// As tall as what is written on it, up to the room it has.
    func fit() async {
        guard let p = panel, let place, !held else { return }
        let h = await height(); guard panel === p, let was = frame else { return }
        let new = place.frame(height: h, top: window.maxY); guard abs(new.height - was.height) > 1 || new.origin != was.origin else { return }
        moving += 1; let out = new.insetBy(dx: -SheetPaper.rim, dy: -SheetPaper.rim)
        if Motion.reduced || !p.isVisible { p.setFrame(out, display: true) } else { NSAnimationContext.runAnimationGroup({ $0.duration = Motion.normal; $0.timingFunction = CAMediaTimingFunction(name: .easeOut); p.animator().setFrame(out, display: true) }) { [weak self] in MainActor.assumeIsolated { self?.settle() } }; return }
        settle()
    }
    private func settle() { moving = max(0, moving - 1); Task { await tie(from: nil) } }

    // MARK: Steps and marks
    /// New marks on the user's screen. Those with lower numbers are behind them now.
    func marked(_ marks: [ScreenMark]) async {
        let fresh = marks.map(\.number); if let low = fresh.min() { ticked.formUnion(numbers.filter { $0 < low }) }
        numbers = Array(Set(numbers).union(fresh)).sorted()
        _ = await ask("glide.marks(m); return 0", ["m": marks.map { ["n": $0.number, "label": MarkPlan.short($0.label)] as [String: Any] }])
        for n in ticked { _ = await ask("glide.tick(n); return 0", ["n": n]) }
        await go(to: numbers.first { !ticked.contains($0) } ?? 0, again: false)
        guard let p = panel, let f = frame else { return }
        let loops = items().map(\.loop.box), reach = self.reach ?? f       // it must not grow over a mark either
        if loops.contains(where: { $0.intersects(reach) }), let s = (p.screen ?? NSScreen.main)?.visibleFrame, let spot = SheetPlace.find(window: window, screen: s, marked: loops) { place = spot; held = false; paper?.hinge = spot.hinge }
        await fit(); await tie(from: nil)
    }
    /// The step the eye is on. `again` draws its mark once more.
    func go(to n: Int, again: Bool) async {
        now = n; _ = await ask("glide.current(n); return 0", ["n": n]); if again, n > 0 { redraw(n) }; if isUp { await tie(from: Motion.reduced || !again ? nil : 0.05) }
    }
    func tick(_ n: Int) async { guard numbers.contains(n), ticked.insert(n).inserted else { return }; _ = await ask("glide.tick(n); return 0", ["n": n]); await go(to: numbers.first { !ticked.contains($0) } ?? 0, again: false) }
    /// The marks are gone from the screen, so nothing leads to them any more.
    func unmarked() { line.hide() }
    private(set) var way: SheetLine?
    private func tie(from delay: Double?) async {
        guard !isAway, let f = frame, let all = Optional(items()), let i = all.first(where: { $0.number == "\(now)" }) ?? (all.count == 1 && now > 0 ? all.first : nil) else { return line.hide() }
        let y = await ask("return glide.row(n)", ["n": now]) ?? 0; guard isUp, !isAway, moving == 0 else { return }
        let l = SheetLine(i, others: all.filter { $0.loop != i.loop }, sheet: f, y: f.maxY - SheetPaper.strip - CGFloat(y)); guard !l.pts.isEmpty else { return line.hide() }
        way = l; guard onScreen else { return }
        let t = delay.map { CACurrentMediaTime() + $0 }
        line.show(l.pts.box.insetBy(dx: -6, dy: -6), look: settings?.values.appearance.ns) { SheetLine.layer(l, $0, scale: $1, start: t) }
    }
    /// The page is only asked for the number of the step at this height.
    private func look(_ p: CGPoint?) {
        guard let p, !asking else { return }
        asking = true; Task { let n = Int(await ask("return glide.at(y)", ["y": p.y]) ?? 0); if n > 0, n != now, numbers.contains(n) { await go(to: n, again: true) }; asking = false }
    }

    // MARK: Watching
    private func watch() {
        // Only where the user pressed is used, to see whether it was a marked control.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in MainActor.assumeIsolated { self?.pressed(at: NSEvent.mouseLocation) } }) { watchers.append(m) }
        // The sheet belongs to the app it explains. Over any other app, above all one that is blocked, it is not shown.
        seekers = [NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let pid = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            MainActor.assumeIsolated { if let pid { self?.front(pid) } }
        }, NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.dragged() } }]
    }
    func pressed(at p: CGPoint) { guard !isAway, let i = items().first(where: { $0.target.insetBy(dx: -4, dy: -4).contains(p) }) else { return }; let n = Int(i.number) ?? now; Task { await tick(n) } }
    func front(_ pid: pid_t) {
        guard let panel, pid != getpid() else { return }
        let was = isAway; isAway = !homes.contains(pid)
        if isAway { panel.orderOut(nil); line.hide() } else if was { if onScreen { panel.orderFrontRegardless() }; Task { await tie(from: nil) } }
    }
    private var drags = 0
    private func dragged() {
        guard moving == 0, NSEvent.pressedMouseButtons & 1 == 1 else { return }
        held = true; line.hide(); drags += 1; let d = drags      // it stays where the user puts it
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in if let self, self.drags == d { Task { await self.tie(from: nil) } } }
    }
    /// Gives the page back and forgets the marks.
    func close() {
        watchers.forEach(NSEvent.removeMonitor); watchers = []; seekers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0); NotificationCenter.default.removeObserver($0) }; seekers = []
        line.hide(); homes = []; isAway = false; held = false; moving = 0; place = nil
        guard let p = panel else { return }; panel = nil; paper = nil
        guard p.isVisible, !Motion.reduced else { return p.orderOut(nil) }
        NSAnimationContext.runAnimationGroup({ $0.duration = Motion.quick; p.animator().alphaValue = 0 }) { p.orderOut(nil) }
    }
    func forget() { now = 0; ticked = []; numbers = [] }
}
