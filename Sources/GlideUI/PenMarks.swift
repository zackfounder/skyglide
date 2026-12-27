import AppKit
import GlideKit
import QuartzCore

/// Where the hand-drawn loops, their paper tags and the lines between them go. Cocoa coordinates, no screen needed.
struct MarkPlan {
    struct Item { let number: String, label: String, target: CGRect, loop: [CGPoint], tag: CGRect }
    static let most = 5, longest = 40, tagHeight: CGFloat = 28, gap: CGFloat = 8, edge: CGFloat = 6
    var items: [Item] = [], links: [[CGPoint]] = []

    /// A single mark needs no number, unless a step on the sheet beside it has one (`numbered`).
    /// `screens` are the display frames, `avoid` is what a tag should not cover, such as the pill.
    init(_ marks: [ScreenMark], mainHeight: CGFloat, screens: [CGRect], avoid: [CGRect] = [], numbered: Bool = false, width: (String, String) -> CGFloat = MarkInk.tagWidth) {
        let good = marks.filter { [$0.rect.minX, $0.rect.minY, $0.rect.width, $0.rect.height].allSatisfy(\.isFinite) && $0.rect.width > 0 && $0.rect.height > 0 }.prefix(Self.most)
        var found: [(ScreenMark, CGRect, CGRect)] = []
        for m in good {
            let r = PointerGeometry.cocoa(fromAX: m.rect, mainHeight: mainHeight)
            func share(_ s: CGRect) -> CGFloat { let i = s.intersection(r); return i.isNull ? 0 : i.width * i.height }
            guard let s = screens.max(by: { share($0) < share($1) }), share(s) > 0 else { continue }       // out of sight, so there is nothing to circle
            found.append((m, r.intersection(s), s))
        }
        let targets = found.map { $0.1.insetBy(dx: -8, dy: -8) }
        for (i, (m, r, s)) in found.enumerated() {
            let label = Self.short(m.label)
            let number = !numbered && found.count == 1 && m.number == 1 && !label.isEmpty ? "" : "\(m.number)"
            let room = s.insetBy(dx: Self.edge, dy: Self.edge), loop = Self.loop(around: r, seed: m.number).map { CGPoint(x: min(max($0.x, s.minX + 4), s.maxX - 4), y: min(max($0.y, s.minY + 4), s.maxY - 4)) }
            let size = CGSize(width: min(width(number, label), room.width), height: Self.tagHeight), taken = items.map(\.tag)
            let others = targets.enumerated().filter { $0.offset != i }.map(\.element)
            func cost(_ t: CGRect) -> CGFloat {
                func over(_ all: [CGRect], _ w: CGFloat) -> CGFloat { all.reduce(0) { let x = $1.intersection(t); return $0 + (x.isNull ? 0 : x.width * x.height * w) } }
                return over([r], 8) + over(taken, 6) + over(others, 4) + over(avoid, 4)
            }
            let box = loop.box, spots = Self.spots(size, round: box).map { p in CGRect(x: min(max(p.x, room.minX), room.maxX - size.width), y: min(max(p.y, room.minY), room.maxY - size.height), width: size.width, height: size.height) }
            let tag = spots.enumerated().min { cost($0.element) + CGFloat($0.offset) < cost($1.element) + CGFloat($1.offset) }!.element
            items.append(Item(number: number, label: label, target: r, loop: loop, tag: tag))
        }
        // Beside a sheet the numbers show the order, and the one line on the screen is the one that leads to the sheet.
        links = numbered ? [] : zip(items, items.dropFirst()).map { Self.link($0, $1) }
    }
    /// The places of an earlier plan, unless something now lies over one of its tags.
    mutating func keep(_ was: MarkPlan, clearOf avoid: [CGRect]) { if items.count == was.items.count, !was.items.contains(where: { i in avoid.contains { $0.intersects(i.tag) } }) { items = was.items } }
    static func short(_ s: String) -> String {
        let l = revealed(s.split(whereSeparator: \.isWhitespace).joined(separator: " "))
        return l.count > longest ? l.prefix(longest - 1).trimmingCharacters(in: .whitespaces) + "…" : l
    }

    /// Beside first, then under, then over: the first spot that covers nothing wins.
    static func spots(_ z: CGSize, round b: CGRect) -> [CGPoint] {
        let mid = b.midY - z.height / 2, under = b.minY - gap - z.height, over = b.maxY + gap
        return [CGPoint(x: b.maxX + gap, y: mid), CGPoint(x: b.minX - gap - z.width, y: mid), CGPoint(x: b.midX - z.width / 2, y: under), CGPoint(x: b.midX - z.width / 2, y: over),
                CGPoint(x: b.minX, y: under), CGPoint(x: b.maxX - z.width, y: under), CGPoint(x: b.minX, y: over), CGPoint(x: b.maxX - z.width, y: over)]
    }
    /// A loop drawn by hand: it starts at the top left, runs a little past its own start, and is never quite even. Same number, same loop.
    static func loop(around r: CGRect, seed: Int) -> [CGPoint] {
        let k = 3.3 + min(9, max(0, Double(min(r.width, r.height)) - 30) / 22), s = Double(seed), w = Double(r.width) / 2, h = Double(r.height) / 2, sweep = 2 * Double.pi * 1.07, from = Double.pi * (0.66 + 0.03 * sin(s * 2.4))
        var a = w + 9, b = h + 8; while pow(w / a, k) + pow(h / b, k) > 0.82 { a += 1; b += 1 }       // wide enough for the corners
        let raw = (0...220).map { i -> CGPoint in
            let u = Double(i) / 220, t = from + u * sweep, c = cos(t), n = sin(t)
            let out = 1.5 * sin(2 * t + s * 1.9) + 1.1 * sin(3 * t + s * 2.7) + (u - 0.35) * 5      // the slow drift keeps start and end apart
            let x = pow(abs(c), 2 / k) * (c < 0 ? -1 : 1) * (a + out), y = pow(abs(n), 2 / k) * (n < 0 ? -1 : 1) * (b + out)
            return CGPoint(x: r.midX + x, y: r.midY + y)
        }
        return Pen.even(raw)
    }
    /// From one loop to the next, stopping just short of both and of their tags. Empty when they touch.
    static func link(_ a: Item, _ b: Item) -> [CGPoint] {
        func shape(_ i: Item) -> CGPath { let p = CGMutablePath(); p.addLines(between: i.loop); p.closeSubpath(); return p }
        let pa = shape(a), pb = shape(b), all = Pen.even(Pen.points(of: PointerGeometry.line(from: a.loop.box.center, to: b.loop.box.center)))
        let tags = [a.tag, b.tag].map { $0.insetBy(dx: -4, dy: -4) }
        func clear(_ p: CGPoint) -> Bool { !tags.contains { $0.contains(p) } && !pa.contains(p) && !pb.contains(p) && !(a.loop + b.loop).contains { hypot($0.x - p.x, $0.y - p.y) < 6 } }
        // The longest free piece, so no stub is left between a loop and its tag.
        let out = all.split { !clear($0) }.max { $0.count < $1.count }.map(Array.init) ?? []; return Pen.length(out) < 14 ? [] : out
    }
}
extension Array where Element == CGPoint {
    var box: CGRect { reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) } }
}
extension CGRect { var center: CGPoint { CGPoint(x: midX, y: midY) } }

/// Turns a plan into layers. `start` nil draws the finished marks without movement.
@MainActor enum MarkInk {
    static let loopTime = 0.42, tagTime = 0.18, linkTime = 0.22
    nonisolated private static var digit: NSFont { .serif(16) }
    nonisolated private static var text: NSFont { .systemFont(ofSize: 13, weight: .medium) }
    nonisolated static func tagWidth(_ number: String, _ label: String) -> CGFloat {
        let n = number.isEmpty ? 0 : ceil((number as NSString).size(withAttributes: [.font: digit]).width) + 1, l = label.isEmpty ? 0 : min(280, ceil((label as NSString).size(withAttributes: [.font: text]).width) + 2)
        return 22 + n + l + (n > 0 && l > 0 ? 8 : 0)
    }
    /// `only` draws that one again while the others stand still.
    static func layer(_ plan: MarkPlan, _ pal: Palette, scale: CGFloat, start all: CFTimeInterval?, only: String? = nil) -> CALayer {
        let root = CALayer(), ink = NSColor(hex: pal.accent).cgColor, paper = NSColor(hex: pal.surface, alpha: 0.9).cgColor; var t = all ?? 0
        var strokes: [CALayer] = [], tags: [CALayer] = []
        for (i, m) in plan.items.enumerated() {
            let start = only == nil || only == m.number ? all : nil
            // Light when it lands, full in the turn, and off the paper with a flick.
            let pen = Pen(m.loop, seconds: loopTime) { u in 1.1 + 2.1 * pow(sin(.pi * min(1, u * 1.04 + 0.02)), 0.6) * (0.85 + 0.15 * cos(u * 9)) }, loop = PenInk()
            loop.set(pen, color: ink, paper: paper, scale: scale); strokes.append(loop.layer)
            if start != nil { loop.write(pen, at: t); hold(loop) }
            let tag = Self.tag(m, pal, scale); tags.append(tag)
            if start != nil, only == nil { t += loopTime * 0.8; tag.play("opacity", [0, 1], at: t, for: tagTime); tag.play("transform.translation.y", [-4, 0], at: t, for: tagTime); t += tagTime * 0.6 }
            if i < plan.links.count, !plan.links[i].isEmpty {
                let line = Pen(plan.links[i], seconds: linkTime) { u in 0.9 + 0.5 * sin(.pi * u) }, l = PenInk()
                l.set(line, color: ink, paper: paper, scale: scale); strokes.insert(l.layer, at: 0)
                if start != nil, only == nil { l.write(line, at: t); hold(l); t += linkTime * 0.8 }
            }
        }
        (strokes + tags).forEach(root.addSublayer); return root
    }
    /// A stroke tidies up after itself when it is written, so it has to live that long.
    static func hold(_ p: PenInk) { DispatchQueue.main.asyncAfter(deadline: .now() + 4) { _ = p } }
    private static func tag(_ m: MarkPlan.Item, _ pal: Palette, _ scale: CGFloat) -> CALayer {
        let slip = CALayer.slip(m.tag, radius: Radius.control, pal); var x: CGFloat = 11
        func put(_ s: String, _ f: NSFont, _ c: UInt, drop: CGFloat) {
            guard !s.isEmpty else { return }
            let a = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: NSColor(hex: c)]), z = a.size(), w = min(ceil(z.width) + 1, m.tag.width - x - 8)
            slip.addSublayer(CALayer.words(a, CGRect(x: x, y: ((m.tag.height - z.height) / 2 + drop).rounded(), width: w, height: ceil(z.height)), scale: scale)); x += w + 8
        }
        put(m.number, digit, pal.fill, drop: 0); put(m.label, text, pal.ink, drop: 0); return slip
    }
}
extension NSFont {
    static func serif(_ size: CGFloat) -> NSFont {
        let f = NSFont.systemFont(ofSize: size, weight: .medium); return f.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? f
    }
}

/// Which window a mark sits on, so the marks leave when it moves, closes or is covered. Only the place of windows is read, never their content.
struct MarkWatch: Equatable {
    let id: Int, bounds: CGRect
    static func under(_ p: CGPoint, in list: [[String: Any]], me: Int32) -> MarkWatch? {
        for w in list where w[kCGWindowLayer as String] as? Int == 0 && w[kCGWindowOwnerPID as String] as? Int32 != me {
            guard let b = w[kCGWindowBounds as String] as? [String: CGFloat], let r = CGRect(dictionaryRepresentation: b as CFDictionary), r.contains(p), let id = w[kCGWindowNumber as String] as? Int else { continue }
            return MarkWatch(id: id, bounds: r)
        }
        return nil
    }
}

/// Teaching marks over the user's own app. They only show: nothing is pressed, and clicks go straight through to the app.
@MainActor final class MarksOverlay {
    static let stay = 20.0
    var gone: () -> Void = {}
    private let board = PenBoard(); private var timer: Timer?, until = Date.distantPast
    /// What is drawn now.
    private(set) var plan: MarkPlan?; private let free = PenBoard(); private var spots: [CGPoint] = [], strokeSpots: [CGPoint] = [], marks: [ScreenMark] = [], look: NSAppearance?
    private var screens: NSObjectProtocol?
    init() {
        screens = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.clear() } }
    }
    /// With a sheet beside them (`stays`) the marks carry their numbers and wait as long as the sheet does.
    func show(_ marks: [ScreenMark], avoid: [CGRect], look: NSAppearance?, stays: Bool = false) {
        guard let main = NSScreen.screens.first else { return leave() }
        let plan = MarkPlan(marks, mainHeight: main.frame.height, screens: NSScreen.screens.map(\.frame), avoid: avoid, numbered: stays)
        self.plan = plan; self.marks = marks; self.look = look
        guard !plan.items.isEmpty else { return leave() }
        let start = Motion.reduced ? nil : CACurrentMediaTime() + 0.05
        board.show(plan.items.reduce(CGRect.null) { $0.union($1.loop.box).union($1.tag) }, look: look) { MarkInk.layer(plan, $0, scale: $1, start: start) }
        spots = marks.prefix(MarkPlan.most).map { CGPoint(x: $0.rect.midX, y: $0.rect.midY) }; watch(stays)
    }
    /// Free strokes, on a board of their own, with the same rules for when they leave.
    func sketch(_ all: [ScreenStroke], avoid: [CGRect], look: NSAppearance?, stays: Bool = false) {
        guard let main = NSScreen.screens.first else { return }
        let p = SketchPlan(all, mainHeight: main.frame.height, screens: NSScreen.screens.map(\.frame), avoid: avoid + (plan?.items.flatMap { [$0.tag, $0.loop.box] } ?? []), lines: plan?.links ?? [])
        guard !p.items.isEmpty else { if plan == nil { leave() }; return }
        let start = Motion.reduced ? nil : CACurrentMediaTime() + 0.05
        free.show(p.box, look: look) { SketchInk.layer(p, $0, scale: $1, start: start) }
        strokeSpots = all.prefix(SketchPlan.most).map { CGPoint(x: $0.rect.midX, y: $0.rect.midY) }; watch(stays)
    }
    private func watch(_ stays: Bool) {
        let spots = self.spots + strokeSpots, was = Self.under(spots)
        until = stays ? .distantFuture : Date().addingTimeInterval(Self.stay); timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { guard let self else { return }; if Date() >= self.until || Self.under(spots) != was { self.clear() } }
        }
        timer?.tolerance = 0.1
    }
    /// Draws one of them once more, for the step the user points at, and lets them all stay.
    func again(_ n: Int, avoid: [CGRect] = []) {
        guard board.isUp, let main = NSScreen.screens.first, let was = plan else { return }
        var p = MarkPlan(marks, mainHeight: main.frame.height, screens: NSScreen.screens.map(\.frame), avoid: avoid, numbered: true)
        // The tags keep their places. Only one that had no number yet becomes a little wider, and one the sheet would cover moves.
        if p.items.count > 1 { p.keep(was, clearOf: avoid) }
        plan = p; until = .distantFuture; let start = Motion.reduced ? nil : CACurrentMediaTime() + 0.02
        board.show(p.items.reduce(CGRect.null) { $0.union($1.loop.box).union($1.tag) }, look: look) { MarkInk.layer(p, $0, scale: $1, start: start, only: "\(n)") }
    }
    private static func under(_ p: [CGPoint]) -> [MarkWatch?] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return p.map { MarkWatch.under($0, in: list, me: ProcessInfo.processInfo.processIdentifier) }
    }
    func clear() { if timer != nil || board.isUp { leave() } }
    /// Always says so, also when nothing was drawn. Otherwise Escape would stay taken from the user's apps.
    private func leave() { timer?.invalidate(); timer = nil; plan = nil; spots = []; strokeSpots = []; board.hide(); free.hide(); gone() }
}
