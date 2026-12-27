import AppKit
import QuartzCore

/// Pure geometry, so it can be tested without a screen. Points only: backing scale never enters.
enum PointerGeometry {
    /// Accessibility counts from the top left of the main display, Cocoa from its bottom left. Same for every display.
    static func cocoa(fromAX r: CGRect, mainHeight: CGFloat) -> CGRect { CGRect(x: r.minX, y: mainHeight - r.maxY, width: r.width, height: r.height) }
    static func ring(around r: CGRect) -> CGRect { r.insetBy(dx: -4, dy: -4) }
    static func radius(_ r: CGRect) -> CGFloat { min(10, min(r.width, r.height) / 2) }
    /// The part of a target that is on the desk. A long page reaches far below the screen, and the hand must not go there.
    static func seen(_ r: CGRect, on screens: [CGRect]) -> CGRect? {
        guard screens.contains(where: { $0.intersects(r) }) else { return nil }
        let desk = screens.reduce(CGRect.null) { $0.union($1) }.insetBy(dx: 3, dy: 3), i = r.intersection(desk)
        return i.width > 0 && i.height > 0 ? i : nil
    }
    /// Where a straight line from `p` to the middle of `r` meets its edge. Nil when `p` is inside.
    static func entry(from p: CGPoint, into r: CGRect) -> CGPoint? {
        guard !r.contains(p) else { return nil }
        let c = CGPoint(x: r.midX, y: r.midY), dx = p.x - c.x, dy = p.y - c.y
        let t = min(dx == 0 ? .infinity : r.width / 2 / abs(dx), dy == 0 ? .infinity : r.height / 2 / abs(dy))
        return CGPoint(x: c.x + dx * t, y: c.y + dy * t)
    }
    /// The way an eye reads a page: along a line, down, and back, in soft curves. It begins at `from`, the last target, and its
    /// end meets the start of the first line, so it can go round without a jump.
    static func reading(in r: CGRect, from: CGPoint?) -> CGPath {
        let a = r.insetBy(dx: r.width * 0.16, dy: r.height * 0.22), p = CGMutablePath(), n = 4, step = a.height / CGFloat(n - 1), bend = min(60, step * 0.55)
        let top = CGPoint(x: a.minX, y: a.maxY)
        if let from, hypot(from.x - top.x, from.y - top.y) > 24 { p.addPath(line(from: from, to: top)) } else { p.move(to: top) }
        for i in 0..<n {
            let y = a.maxY - CGFloat(i) * step, right = i % 2 == 0, x = right ? a.maxX : a.minX, was = right ? a.minX : a.maxX, sway: CGFloat = 10
            p.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: was + (x - was) * 0.33, y: y + sway), control2: CGPoint(x: was + (x - was) * 0.66, y: y - sway))
            if i < n - 1 { let out = right ? bend : -bend; p.addCurve(to: CGPoint(x: x, y: y - step), control1: CGPoint(x: x + out, y: y), control2: CGPoint(x: x + out, y: y - step)) }
        }
        let out = min(r.width * 0.12, 90); p.addCurve(to: top, control1: CGPoint(x: a.minX - out, y: a.minY), control2: CGPoint(x: a.minX - out, y: a.maxY))
        return p
    }
    /// A slightly bowed stroke, like a pen that is not using a ruler.
    static func line(from a: CGPoint, to b: CGPoint) -> CGPath {
        let p = CGMutablePath(), dx = b.x - a.x, dy = b.y - a.y, bow = min(40, hypot(dx, dy) * 0.08) * (dx < 0 ? -1 : 1), len = max(1, hypot(dx, dy))
        p.move(to: a); p.addQuadCurve(to: b, control: CGPoint(x: (a.x + b.x) / 2 - dy / len * bow, y: (a.y + b.y) / 2 + dx / len * bow)); return p
    }
    /// The way to a target: a wide swing that comes in along the edge, so the same stroke can go on round it.
    static func approach(from a: CGPoint, to e: CGPoint, round r: CGRect) -> CGPath {
        let dx = e.x - a.x, dy = e.y - a.y, len = max(1, hypot(dx, dy)), c = CGPoint(x: r.midX, y: r.midY)
        let flat = min(abs(e.y - r.minY), abs(e.y - r.maxY)) <= min(abs(e.x - r.minX), abs(e.x - r.maxX))       // on the top or bottom edge
        let out = flat ? CGPoint(x: 0, y: e.y < c.y ? -1 : 1) : CGPoint(x: e.x < c.x ? -1 : 1, y: 0)
        var along = flat ? CGPoint(x: dx < 0 ? -1 : 1, y: 0) : CGPoint(x: 0, y: dy < 0 ? -1 : 1); if (flat ? abs(dx) : abs(dy)) < 1 { along = flat ? CGPoint(x: 1, y: 0) : CGPoint(x: 0, y: 1) }
        let k = min(150, len * 0.4), bow = min(36, len * 0.09), side: CGFloat = dx * along.y - dy * along.x < 0 ? 1 : -1        // bends away from the way it will turn
        let p = CGMutablePath(); p.move(to: a)
        p.addCurve(to: e, control1: CGPoint(x: a.x + dx * 0.35 - dy / len * bow * side, y: a.y + dy * 0.35 + dx / len * bow * side),
                   control2: CGPoint(x: e.x + (out.x * 0.34 - along.x * 0.9) * k, y: e.y + (out.y * 0.34 - along.y * 0.9) * k)); return p
    }
    /// Once round the target from a point on its edge, in the direction the pen is already moving.
    static func lap(_ r: CGRect, from: CGPoint, heading: Double) -> [CGPoint] {
        let c = radius(r); var p = Pen.even(Pen.points(of: CGPath(roundedRect: r, cornerWidth: c, cornerHeight: c, transform: nil))); guard p.count > 3 else { return [] }
        p.removeLast()
        let i = p.indices.min { hypot(p[$0].x - from.x, p[$0].y - from.y) < hypot(p[$1].x - from.x, p[$1].y - from.y) }!
        p = Array(p[i...] + p[..<i])
        if cos(Pen.angle(p[p.count - 1], p[1]) - heading) < 0 { p = [p[0]] + p.dropFirst().reversed() }
        return [from] + p.dropFirst() + [from]
    }
    static func edge(of r: CGRect, near p: CGPoint) -> CGPoint {
        let c = radius(r); return Pen.even(Pen.points(of: CGPath(roundedRect: r, cornerWidth: c, cornerHeight: c, transform: nil))).min { hypot($0.x - p.x, $0.y - p.y) < hypot($1.x - p.x, $1.y - p.y) } ?? p
    }
}

/// Where the hand is. It stays at the last target while Skyglide thinks, and the next line sets off from there. Cocoa coordinates.
struct PenHand: Equatable {
    private(set) var rest: CGPoint?
    /// Outlives the end of the task, because the signature starts there.
    private(set) var last: CGPoint?
    /// Nil when the pen is already there: then only the ring is drawn.
    mutating func go(to ring: CGRect, from pill: CGPoint?, now: CGPoint? = nil) -> CGPath? {
        let p = now ?? rest ?? pill, e = p.flatMap { PointerGeometry.entry(from: $0, into: ring) }
        guard let p, let e, hypot(e.x - p.x, e.y - p.y) > 24 else { rest = PointerGeometry.edge(of: ring, near: p ?? CGPoint(x: ring.maxX, y: ring.minY)); last = rest; return nil }
        rest = e; last = e; return PointerGeometry.approach(from: p, to: e, round: ring)
    }
    mutating func lift() { rest = nil }
    mutating func forget() { rest = nil; last = nil }
}

/// Click-through windows, one per display, that show where Skyglide is about to act. The real mouse is never touched.
@MainActor public final class PointerOverlay {
    /// The longest a line and its ring may take. Long enough to follow with the eye. The action itself never waits for them.
    static let lineTime = 0.36, ringTime = 0.12
    /// A short hop is quick, a long way takes longer, but never as much longer as it is far.
    static func lineTime(for distance: CGFloat) -> Double { min(lineTime, max(0.06, 0.02 + 0.0095 * Double(max(0, distance)).squareRoot())) }
    static func time(for distance: CGFloat) -> Double { lineTime(for: distance) + ringTime }

    private var windows: [NSWindow] = [], generation = 0, lead = 0
    private(set) var hand = PenHand()
    private(set) var isWandering = false, isParked = false
    var look: NSAppearance?
    /// False keeps only the place of the hand, for tests.
    private let draws: Bool

    public convenience init() { self.init(draws: true) }
    init(draws: Bool) {
        self.draws = draws
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.hand.forget(); self?.drop() }
        }
    }

    /// `rect` as Accessibility reports it. `from` is in Cocoa coordinates; without it only the ring is drawn.
    public func point(atAX rect: CGRect, from: CGPoint? = nil) {
        guard let main = NSScreen.screens.first, rect.width > 0, rect.height > 0, rect.width.isFinite, rect.height.isFinite, rect.origin.x.isFinite, rect.origin.y.isFinite else { return park() }
        guard let target = PointerGeometry.seen(PointerGeometry.ring(around: PointerGeometry.cocoa(fromAX: rect, mainHeight: main.frame.height)), on: NSScreen.screens.map(\.frame)) else { return park() }
        // It sets off from where it is, like a hand, and from the pill only the first time.
        let path = hand.go(to: target, from: from, now: hand.rest == nil ? nil : tip)
        generation += 1; let g = generation; isWandering = false; isParked = false; lead = 0
        guard draws else { return }
        fit()
        for (w, s) in zip(windows, NSScreen.screens) {
            (w.contentView as! OverlayView).draw(ring: target, line: path, from: hand.rest, origin: s.frame.origin, scale: s.backingScaleFactor)
            w.alphaValue = 1; w.orderFrontRegardless()
        }
        later(6, g) { $0.park() }
    }
    /// A step without a place on screen. It is not reading, so the reading movement ends too.
    func rest() { if isWandering { fade() } else { park() } }
    /// Between two steps the ring goes and the circle waits, dimmed, where the last step was.
    public func park() {
        guard hand.rest != nil, !isWandering, !isParked else { return }
        isParked = true; generation += 1
        for w in windows { (w.contentView as! OverlayView).park() }
        later(60, generation) { $0.fade() }
    }
    /// Reading or searching: the circle drifts over the window line by line, trailing its stroke. `rect` as Accessibility reports it.
    public func wander(overAX rect: CGRect) {
        guard !Motion.reduced, !isWandering, let main = NSScreen.screens.first, rect.width > 240, rect.height > 200 else { return }
        let area = PointerGeometry.cocoa(fromAX: rect, mainHeight: main.frame.height)
        guard let i = NSScreen.screens.firstIndex(where: { $0.frame.contains(CGPoint(x: area.midX, y: area.midY)) }) else { return }
        generation += 1; let g = generation; isWandering = true; isParked = false
        guard draws else { return }
        let path = PointerGeometry.reading(in: area, from: tip ?? hand.rest)      // before the windows change
        fit(); lead = i; let s = NSScreen.screens[i], w = windows[i]
        for o in windows where o !== w { o.orderOut(nil) }
        (w.contentView as! OverlayView).wander(path, origin: s.frame.origin, scale: s.backingScaleFactor)
        w.alphaValue = 1; w.orderFrontRegardless()
        later(30, g) { $0.fade() }
    }
    public func clear() { hand.lift(); fade() }
    /// Off the screen, but the next line still starts where this one ended.
    private func fade() {
        isWandering = false; isParked = false
        generation += 1; let g = generation
        guard windows.contains(where: \.isVisible) else { return }
        NSAnimationContext.runAnimationGroup({ $0.duration = Motion.reduced ? 0 : Motion.quick; for w in windows { w.animator().alphaValue = 0 } }) { [weak self] in
            MainActor.assumeIsolated { guard let self, self.generation == g else { return }; self.windows.forEach { $0.orderOut(nil); ($0.contentView as! OverlayView).still() } }
        }
    }
    /// A new request starts at the pill again.
    func forget() { hand.forget(); clear() }

    /// Where the circle is this moment, also in the middle of a movement.
    private var tip: CGPoint? {
        guard windows.indices.contains(lead), windows[lead].isVisible, windows[lead].alphaValue == 1, let p = (windows[lead].contentView as? OverlayView)?.tip else { return nil }
        return CGPoint(x: p.x + windows[lead].frame.minX, y: p.y + windows[lead].frame.minY)
    }
    private func later(_ s: Double, _ g: Int, _ f: @escaping @MainActor (PointerOverlay) -> Void) {
        guard draws else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + s) { [weak self] in if let self, self.generation == g { f(self) } }
    }
    private func fit() {
        if windows.count != NSScreen.screens.count { drop(); windows = NSScreen.screens.map { PenBoard.window($0.frame, OverlayView(frame: CGRect(origin: .zero, size: $0.frame.size))) } }
        for (w, s) in zip(windows, NSScreen.screens) { w.appearance = look; if w.frame != s.frame { w.setFrame(s.frame, display: false) } }
    }
    private func drop() { generation += 1; isWandering = false; isParked = false; windows.forEach { $0.orderOut(nil) }; windows = [] }
}

@MainActor final class OverlayView: NSView {
    private let pen = PenInk()
    /// The reading line: three strokes of different lengths on top of each other, so it is thick at the tip and thin at the end.
    private let trail = [4.6, 1.2, 2, 2.8].map { w in let l = CAShapeLayer(); l.lineWidth = w; l.fillColor = nil; l.lineCap = .round; l.lineJoin = .round; return l }
    /// The little circle at the tip of the line, the same mark as in the pill.
    private var dot = CAShapeLayer()
    private var landed: CFTimeInterval = 0
    override init(frame: CGRect) {
        super.init(frame: frame); wantsLayer = true
        layer?.addSublayer(pen.layer); trail.forEach { $0.isHidden = true; layer?.addSublayer($0) }; layer?.addSublayer(dot); dot.isHidden = true
    }
    required init?(coder: NSCoder) { nil }

    var tip: CGPoint? { dot.isHidden ? nil : (dot.presentation() ?? dot).position }

    private func ready(_ scale: CGFloat, at p: CGPoint) -> Palette {
        let pal = Palette.current(on: self), new = CALayer.circle(12, pal); new.contentsScale = scale; new.position = p
        layer?.replaceSublayer(dot, with: new); dot = new
        trail.forEach { $0.removeAllAnimations(); $0.isHidden = true; $0.contentsScale = scale }; return pal
    }

    /// `line` ends on the edge of `target`, or is nil and the ring starts at `from`.
    func draw(ring target: CGRect, line path: CGPath?, from: CGPoint? = nil, origin: CGPoint, scale: CGFloat, animated: Bool = true) {
        func here(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - origin.x, y: p.y - origin.y) }
        let box = target.offsetBy(dx: -origin.x, dy: -origin.y), way = path.map { Pen.points(of: $0).map(here) } ?? [], far = Pen.length(way)
        let start = way.last ?? from.map(here) ?? CGPoint(x: box.maxX, y: box.minY), n = way.count, moves = animated && !Motion.reduced
        // Light at the start, most ink in the swing, a little less as it turns into the ring.
        let line = Pen(way, seconds: way.isEmpty ? 0 : PointerOverlay.lineTime(for: far), softEnd: false) { u in 0.8 + 3 * pow(sin(.pi * min(1, u * 0.72)), 1.3) - 0.6 * u * u }
        let ring = Pen(PointerGeometry.lap(box, from: start, heading: n > 1 ? Pen.angle(way[n - 2], way[n - 1]) : 0), seconds: PointerOverlay.ringTime, softStart: way.isEmpty) { u in 2.5 - 0.7 * u }
        let all = line.then(ring), keep = max(0, line.pts.count - 1)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let pal = ready(scale, at: start); dot.isHidden = false
        pen.set(Motion.reduced ? ring : all, color: NSColor(hex: pal.accent).cgColor, paper: NSColor(hex: pal.surface, alpha: 0.9).cgColor, scale: scale)
        CATransaction.commit()
        guard moves else { landed = 0; return }
        let t = CACurrentMediaTime(); landed = t + all.time
        pen.write(all, at: t, keep: keep); dot.ride(line, at: t)
        dot.play("transform.scale", [1, 0.6, 1], at: t + line.time, for: 0.2)
    }

    /// The ring fades and the circle dims, once the line has arrived.
    func park() {
        guard !dot.isHidden else { return }
        guard !Motion.reduced else { CATransaction.begin(); CATransaction.setDisableActions(true); pen.layer.isHidden = true; dot.opacity = 0.6; CATransaction.commit(); return }
        let t = max(CACurrentMediaTime(), landed + 0.12); pen.fade(at: t); dot.play("opacity", [1, 0.6], at: t, for: Motion.quick)
    }
    func still() { pen.layer.isHidden = true; for l in [dot] + trail { l.removeAllAnimations(); l.isHidden = true } }

    func wander(_ path: CGPath, origin: CGPoint, scale: CGFloat) {
        func here(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - origin.x, y: p.y - origin.y) }
        let raw = Pen.points(of: path).map(here); guard let end = raw.last, let enter = raw.firstIndex(where: { hypot($0.x - end.x, $0.y - end.y) < 0.5 }) else { return }
        let lead = Array(raw[..<enter]), round = Pen.even(Array(raw[enter...])); guard round.count > 40 else { return }
        // One path: the way in from the last target, once round, and a piece of the second round, so the tail never jumps when it starts over.
        let tail = Pen.length(round) * 0.09, over = round.count / 8
        let first = lead + round[..<over], turn = Array(round[over...]) + round[1...over], all = first + turn
        let whole = Pen.length(all), u0 = Double(Pen.length(first + turn.prefix(1)) / whole), cut = Double(tail / whole), time = 5.0
        let arrive = Double(whole) * u0 / (Double(whole) * (1 - u0) / time) * 0.7, t = CACurrentMediaTime()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let pal = ready(scale, at: first[0]); dot.isHidden = false; pen.layer.isHidden = true
        let line = CGMutablePath(); line.addLines(between: all)
        for (i, l) in trail.enumerated() { l.path = line; l.isHidden = false; l.strokeColor = NSColor(hex: i == 0 ? pal.surface : pal.accent, alpha: i == 0 ? 0.9 : 1).cgColor }
        CATransaction.commit()
        func run(_ l: CALayer, _ key: String, _ a: CAAnimation, _ name: String, at: Double, for d: Double, forever: Bool) {
            a.beginTime = at; a.duration = d; a.fillMode = forever ? .forwards : .backwards; if forever { a.repeatCount = .infinity }; l.add(a, forKey: name)
        }
        func span(_ key: String, _ a: Double, _ b: Double) -> CAAnimation { let x = CABasicAnimation(keyPath: key); x.fromValue = a; x.toValue = b; return x }
        for (i, l) in trail.enumerated() {
            let own = cut * [1, 1, 0.62, 0.3][i]
            run(l, "strokeEnd", span("strokeEnd", 0, u0), "in", at: t, for: arrive, forever: false); run(l, "strokeStart", span("strokeStart", -own, u0 - own), "in2", at: t, for: arrive, forever: false)
            run(l, "strokeEnd", span("strokeEnd", u0, 1), "tip", at: t + arrive, for: time, forever: true); run(l, "strokeStart", span("strokeStart", u0 - own, 1 - own), "tail", at: t + arrive, for: time, forever: true)
        }
        func go(_ p: [CGPoint]) -> CAAnimation { let k = CAKeyframeAnimation(keyPath: "position"), c = CGMutablePath(); c.addLines(between: p); k.path = c; k.calculationMode = .paced; return k }
        run(dot, "position", go(first + turn.prefix(1)), "in", at: t, for: arrive, forever: false); run(dot, "position", go(turn), "go", at: t + arrive, for: time, forever: true)
    }
}
