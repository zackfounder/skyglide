import AppKit
import QuartzCore

/// One stroke of the pen: where the tip goes, how wide the ink is there, and when the tip passes. Pure numbers, so it can be tested without a screen.
struct Pen {
    private(set) var pts: [CGPoint] = [], wide: [CGFloat] = [], when: [Double] = []
    var time: Double { when.last ?? 0 }

    /// `width` gets the way along the stroke, 0 to 1. A real hand slows down in tight curves, at the start and at the end, and leaves more ink on the way down.
    init(_ raw: [CGPoint], seconds: Double, softStart: Bool = true, softEnd: Bool = true, width: (CGFloat) -> CGFloat) {
        pts = Pen.even(raw); guard pts.count > 1 else { pts = []; return }
        let n = pts.count - 1; var sum = 0.0, turnWas = 0.0
        when = [0]
        for i in 0..<n {
            let u = (Double(i) + 0.5) / Double(n), a = Pen.angle(pts[i], pts[i + 1]), b = i + 2 <= n ? Pen.angle(pts[i + 1], pts[i + 2]) : a
            let step = max(0.01, Double(hypot(pts[i + 1].x - pts[i].x, pts[i + 1].y - pts[i].y))), bend = abs(Pen.wrap(b - a)) / step
            turnWas = i == 0 ? bend : turnWas * 0.6 + bend * 0.4
            let go = (softStart ? Pen.ramp(u / 0.3) : 1) * (softEnd ? Pen.ramp((1 - u) / 0.35) : 1)
            sum += step * pow(1 + turnWas * 60, 1 / 3) / go; when.append(sum)
        }
        when = when.map { $0 / sum * seconds }
        wide = pts.indices.map { i in
            let a = pts[max(0, i - 1)], b = pts[min(n, i + 1)], down = (a.y - b.y) / max(0.01, hypot(b.x - a.x, b.y - a.y))
            return max(0.4, width(CGFloat(i) / CGFloat(n)) * (1 + 0.16 * down))
        }
    }
    /// Carries on without lifting the pen.
    func then(_ next: Pen) -> Pen {
        guard !pts.isEmpty else { return next }; guard !next.pts.isEmpty else { return self }
        var p = self; let t = time
        p.pts += next.pts.dropFirst(); p.wide += next.wide.dropFirst(); p.when += next.when.dropFirst().map { $0 + t }; return p
    }
    func from(_ i: Int) -> Pen { var p = self; p.pts = Array(pts.dropFirst(i)); p.wide = Array(wide.dropFirst(i)); p.when = when.dropFirst(i).map { $0 - when[i] }; return p }

    /// The same moments for the circle at the tip and for the ink, so they can never drift apart. `along` is the share of the length.
    func moments(_ count: Int = 40) -> [(t: Double, at: CGPoint, along: Double)] {
        guard pts.count > 1 else { return [] }
        var far = [0.0]; for i in 1..<pts.count { far.append(far[i - 1] + Double(hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y))) }
        var i = 0; let all = max(0.01, far.last!)
        return (0...count).map { k in
            let t = time * Double(k) / Double(count)
            while i < pts.count - 2, when[i + 1] < t { i += 1 }
            let f = min(1, max(0, (t - when[i]) / max(1e-9, when[i + 1] - when[i]))), a = pts[i], b = pts[i + 1]
            return (time == 0 ? 0 : t / time, CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f), (far[i] + (far[i + 1] - far[i]) * f) / all)
        }
    }
    /// The middle of the stroke, for the mask that reveals it.
    var spine: CGPath { let p = CGMutablePath(); if pts.count > 1 { p.addLines(between: pts) }; return p }
    /// The ink itself: both sides of the stroke, with round ends. `rim` makes it wider, for the paper edge underneath.
    func ribbon(rim: CGFloat = 0) -> CGPath {
        let p = CGMutablePath(), n = pts.count - 1; guard n > 0 else { return p }
        func dir(_ i: Int) -> CGFloat { CGFloat(Pen.angle(pts[max(0, i - 1)], pts[min(n, i + 1)])) }
        func side(_ i: Int, _ s: CGFloat) -> CGPoint { let a = dir(i) + s * .pi / 2, w = wide[i] / 2 + rim; return CGPoint(x: pts[i].x + cos(a) * w, y: pts[i].y + sin(a) * w) }
        p.move(to: side(0, 1)); for i in 1...n { p.addLine(to: side(i, 1)) }
        p.addArc(center: pts[n], radius: wide[n] / 2 + rim, startAngle: dir(n) + .pi / 2, endAngle: dir(n) - .pi / 2, clockwise: true)
        for i in stride(from: n, through: 0, by: -1) { p.addLine(to: side(i, -1)) }
        p.addArc(center: pts[0], radius: wide[0] / 2 + rim, startAngle: dir(0) - .pi / 2, endAngle: dir(0) + .pi / 2, clockwise: true)
        p.closeSubpath(); return p
    }

    // MARK: Curves
    private static func ramp(_ x: Double) -> Double { let c = min(1, max(0, x)); return 0.25 + 0.75 * c * c * (3 - 2 * c) }
    static func angle(_ a: CGPoint, _ b: CGPoint) -> Double { Double(atan2(b.y - a.y, b.x - a.x)) }
    static func wrap(_ a: Double) -> Double { atan2(sin(a), cos(a)) }
    static func length(_ p: [CGPoint]) -> CGFloat { zip(p, p.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) } }
    /// The same line with points at equal distances, close enough that no corner shows.
    static func even(_ p: [CGPoint]) -> [CGPoint] {
        let all = length(p); guard p.count > 1, all > 0.5 else { return [] }
        let n = min(700, max(16, Int(all / 2.5))), step = all / CGFloat(n); var out = [p[0]], i = 0, done: CGFloat = 0
        for k in 1..<n {
            let want = CGFloat(k) * step
            while i < p.count - 2, done + hypot(p[i + 1].x - p[i].x, p[i + 1].y - p[i].y) < want { done += hypot(p[i + 1].x - p[i].x, p[i + 1].y - p[i].y); i += 1 }
            let d = hypot(p[i + 1].x - p[i].x, p[i + 1].y - p[i].y), f = d == 0 ? 0 : (want - done) / d
            out.append(CGPoint(x: p[i].x + (p[i + 1].x - p[i].x) * f, y: p[i].y + (p[i + 1].y - p[i].y) * f))
        }
        return out + [p[p.count - 1]]
    }
    static func cubic(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> [CGPoint] {
        (0...64).map { let t = CGFloat($0) / 64, s = 1 - t, w = (s * s * s, 3 * s * s * t, 3 * s * t * t, t * t * t)
            return CGPoint(x: a.x * w.0 + b.x * w.1 + c.x * w.2 + d.x * w.3, y: a.y * w.0 + b.y * w.1 + c.y * w.2 + d.y * w.3) }
    }
    static func points(of path: CGPath) -> [CGPoint] {
        var out: [CGPoint] = []
        path.applyWithBlock { e in
            let p = e.pointee.points, was = out.last ?? .zero
            switch e.pointee.type {
            case .moveToPoint, .addLineToPoint: out.append(p[0])
            case .addQuadCurveToPoint: let c = p[0], d = p[1]; out += cubic(was, CGPoint(x: was.x + (c.x - was.x) * 2 / 3, y: was.y + (c.y - was.y) * 2 / 3), CGPoint(x: d.x + (c.x - d.x) * 2 / 3, y: d.y + (c.y - d.y) * 2 / 3), d).dropFirst()
            case .addCurveToPoint: out += cubic(was, p[0], p[1], p[2]).dropFirst()
            default: if let f = out.first { out.append(f) }
            }
        }
        return out
    }
}

/// Draws a pen stroke with plain Core Animation shapes: the paper edge, the ink, and while it is being written a mask that follows the tip.
/// The window server moves the mask, so the app does nothing per frame, and nothing at all once the stroke is finished.
@MainActor final class PenInk {
    static let rim: CGFloat = 1.3
    let layer = CALayer(); private let edge = CAShapeLayer(), ink = CAShapeLayer(); private var round = 0
    init() { layer.addSublayer(edge); layer.addSublayer(ink) }

    func set(_ pen: Pen, color: CGColor, paper: CGColor, scale: CGFloat) {
        round += 1; layer.removeAllAnimations(); layer.mask = nil; layer.opacity = 1; layer.isHidden = pen.pts.isEmpty
        for l in [edge, ink] { l.contentsScale = scale }
        edge.fillColor = paper; ink.fillColor = color; shape(pen)
    }
    private func shape(_ pen: Pen) {
        edge.path = pen.ribbon(rim: Self.rim); ink.path = pen.ribbon()
        let box = edge.path!.boundingBoxOfPath.insetBy(dx: -8, dy: -8); guard !box.isNull, !box.isInfinite else { return }
        layer.bounds = box; layer.position = CGPoint(x: box.midX, y: box.midY)      // only this box is ever composited
    }
    /// Writes the stroke from `start`. The part before `keep` is let go again, its tail follows the tip.
    func write(_ pen: Pen, at start: CFTimeInterval, keep: Int = 0) {
        let m = pen.moments(); guard !m.isEmpty else { return }
        // Four masks on top of each other. When the tail is let go the wide one leaves first, so the tail stays pointed.
        let full = (pen.wide.max() ?? 3) * 1.1 + 2 * Self.rim + 1, g = round, mask = CALayer(), cuts = (keep > 0 ? [full, 2.7, 1.9, 1.1] : [full]).map { w in
            let l = CAShapeLayer(); l.path = pen.spine; l.fillColor = nil; l.strokeColor = CGColor(gray: 0, alpha: 1); l.lineWidth = w; l.lineCap = .round; l.lineJoin = .round; l.contentsScale = ink.contentsScale; return l
        }
        cuts.forEach(mask.addSublayer); mask.bounds = layer.bounds; mask.position = CGPoint(x: layer.bounds.midX, y: layer.bounds.midY); layer.mask = mask
        for l in cuts { l.play("strokeEnd", m.map(\.along), times: m.map(\.t), at: start, for: pen.time) }
        var end = pen.time
        if keep > 0, keep < pen.pts.count {
            let part = Double(Pen.length(Array(pen.pts[0...keep])) / Pen.length(pen.pts)), leave = pen.when[keep] * 0.75, chase = max(0.2, pen.when[keep])
            end = max(end, leave + chase)
            for (i, l) in cuts.enumerated() { l.play("strokeStart", (0...12).map { let x = Double($0) / 12, lag = 0.07 * Double(i); return part * max(0, min(1, x * x * (3 - 2 * x) * (1 + lag) - lag)) }, times: (0...12).map { Double($0) / 12 }, at: start + leave, for: chase) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (start - CACurrentMediaTime()) + end + 0.05) { [weak self] in
            guard let self, self.round == g else { return }
            CATransaction.begin(); CATransaction.setDisableActions(true); self.shape(pen.from(keep)); self.layer.mask = nil; CATransaction.commit()
        }
    }
    func fade(at t: CFTimeInterval, for d: Double = Motion.quick) { layer.play("opacity", [1, 0], at: t, for: d) }
}

extension CALayer {
    /// One animation that holds its first value before and its last value after.
    @discardableResult func play(_ key: String, _ values: [Any], times: [Double]? = nil, at t: CFTimeInterval, for d: Double, _ curve: CAMediaTimingFunctionName = .easeOut) -> CAKeyframeAnimation {
        let a = CAKeyframeAnimation(keyPath: key); a.values = values; a.keyTimes = times.map { $0.map { NSNumber(value: $0) } }; a.duration = max(0.01, d); a.beginTime = t
        a.fillMode = .both; a.isRemovedOnCompletion = false; if times == nil { a.timingFunction = CAMediaTimingFunction(name: curve) }
        add(a, forKey: key); return a
    }
    /// Rides on the tip of the pen.
    func ride(_ pen: Pen, at t: CFTimeInterval) { let m = pen.moments(); if !m.isEmpty { play("position", m.map { NSValue(point: $0.at) }, times: m.map(\.t), at: t, for: pen.time) } }
    static func circle(_ size: CGFloat, _ pal: Palette) -> CAShapeLayer { let l = CAShapeLayer(); l.path = CGPath(ellipseIn: CGRect(x: -size / 2, y: -size / 2, width: size, height: size), transform: nil); l.lineWidth = 2.5; l.fillColor = NSColor(hex: pal.surface).cgColor; l.strokeColor = NSColor(hex: pal.accent).cgColor; return l }
    /// A small sheet of paper, as in the pill.
    static func slip(_ r: CGRect, radius: CGFloat, _ pal: Palette) -> CAShapeLayer {
        let l = CAShapeLayer(); l.path = CGPath(roundedRect: CGRect(origin: .zero, size: r.size), cornerWidth: radius, cornerHeight: radius, transform: nil); l.frame = r; l.shadowPath = l.path
        l.fillColor = NSColor(hex: pal.surface).cgColor; l.strokeColor = NSColor(hex: pal.line).cgColor; l.lineWidth = 1
        l.shadowColor = NSColor(hex: pal.shadow).cgColor; l.shadowOpacity = Float(pal.shadowOpacity); l.shadowRadius = 8; l.shadowOffset = CGSize(width: 0, height: -3); return l
    }
    static func words(_ s: NSAttributedString, _ r: CGRect, scale: CGFloat) -> CATextLayer {
        let l = CATextLayer(); l.string = s; l.frame = r; l.contentsScale = scale; l.truncationMode = .end; l.isWrapped = false; return l
    }
}

/// Click-through windows, one per display, for what Skyglide draws over other apps. They cannot take a click, a key or the focus.
@MainActor final class PenBoard {
    private(set) var windows: [NSWindow] = []; private var generation = 0, leaving = false
    var isUp: Bool { !windows.isEmpty && !leaving }

    static func window(_ frame: CGRect, _ view: NSView) -> NSWindow {
        let w = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false; w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false; w.ignoresMouseEvents = true
        w.level = NSWindow.Level(NSWindow.Level.popUpMenu.rawValue + 1) // above open menus, because Skyglide presses menu items too
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]; w.hidesOnDeactivate = false; w.animationBehavior = .none
        w.setAccessibilityElement(false); w.setAccessibilityHidden(true)
        view.frame = CGRect(origin: .zero, size: frame.size); w.contentView = view; w.setFrame(frame, display: false); return w
    }
    /// `draw` works in Cocoa coordinates of the whole desk, and is asked once for each display that `area` touches.
    func show(_ area: CGRect, look: NSAppearance?, _ draw: (Palette, CGFloat) -> CALayer) {
        generation += 1; close()
        for s in NSScreen.screens where s.frame.intersects(area) {
            let v = NSView(); v.wantsLayer = true
            let w = Self.window(s.frame, v); w.appearance = look
            CATransaction.begin(); CATransaction.setDisableActions(true)
            let l = draw(.current(on: v), s.backingScaleFactor); l.position = CGPoint(x: -s.frame.minX, y: -s.frame.minY); v.layer?.addSublayer(l)
            CATransaction.commit(); w.orderFrontRegardless(); windows.append(w)
        }
    }
    func hide() {
        guard isUp else { return }
        generation += 1; leaving = true; let g = generation, old = windows
        guard !Motion.reduced else { return close() }
        NSAnimationContext.runAnimationGroup({ $0.duration = Motion.quick; for w in old { w.animator().alphaValue = 0 } }) { [weak self] in
            MainActor.assumeIsolated { if let self, self.generation == g { self.close() } }
        }
    }
    private func close() { windows.forEach { $0.orderOut(nil) }; windows = []; leaving = false }
}
extension Palette {
    @MainActor static func current(on v: NSView) -> Palette {
        .current(dark: v.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua, moreContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
    }
}
