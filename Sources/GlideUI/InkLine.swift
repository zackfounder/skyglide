import SwiftUI

/// The last sound levels of the voice, oldest first. Each one keeps its place on the paper while the paper moves.
final class VoiceTrail {
    static let length = 48, rate = 30.0
    private(set) var levels = [CGFloat](repeating: 0, count: length)
    private(set) var count = 0        // how many were ever drawn, so the pen's own wave moves with the paper
    private var waiting: [CGFloat] = [], last: CGFloat = 0, idle = 0, clock: TimeInterval?

    func clear() { levels = .init(repeating: 0, count: Self.length); count = 0; waiting = []; last = 0; idle = 0; clock = nil }
    func hear(_ level: Double) {
        waiting.append(level.isFinite ? CGFloat(min(1, max(0, level))) : 0)
        if waiting.count > Self.length { waiting.removeFirst() }
    }
    /// Sound arrives in small bursts. The paper moves evenly, and never falls more than four levels behind.
    func roll(to now: TimeInterval) {
        guard let c = clock else { clock = now; return draw() }
        let steps = Int((now - c) * Self.rate + 0.001); guard steps > 0 else { return }
        clock = c + Double(steps) / Self.rate
        for _ in 0..<min(steps, Self.length) { draw() }
        while waiting.count > 4 { draw() }
    }
    private func draw() {
        if !waiting.isEmpty { last = waiting.removeFirst(); idle = 0 } else { idle += 1 }
        if idle > 8 { last = 0 }        // no sound for a quarter of a second: the key is up, so the line calms down
        levels.append(max(Self.height(last), levels[Self.length - 1] * 0.78)); levels.removeFirst(); count += 1    // up at once, down softly
    }
    /// A quiet room measures about 0.15, and that is a flat line.
    static func height(_ level: CGFloat) -> CGFloat { min(1, max(0, (level - 0.15) / 0.65)) }
}

/// Everything the pen shows at one moment. All shapes have the same number of points, so one can always bend into the next.
struct InkPose: Equatable {
    static let n = VoiceTrail.length, box = CGSize(width: 72, height: 34), short: CGFloat = 28
    static let target = CGPoint(x: 66.5, y: 10)
    var points: [CGPoint]
    var ring: CGFloat = 0, squeeze: CGFloat = 1, dot: CGFloat = 0, gap: CGFloat = 0, clay: CGFloat = 0

    private static func along(_ f: (CGFloat) -> CGPoint) -> [CGPoint] { (0..<n).map { f(CGFloat($0) / CGFloat(n - 1)) } }
    static let start = InkPose(points: along { _ in CGPoint(x: 10, y: 17) }, dot: 1.7, clay: 1)
    static func flat(_ width: CGFloat, dot: CGFloat = 0) -> InkPose { InkPose(points: along { CGPoint(x: 1 + $0 * (width - 2), y: 17) }, dot: dot) }
    static func broken() -> InkPose { var p = flat(box.width); p.gap = 0.09; return p }
    /// Runs toward the circle. At 1 it touches it.
    static func reaching(_ reach: CGFloat, clay: CGFloat) -> InkPose {
        InkPose(points: along { let u = $0 * reach; return CGPoint(x: 1 + u * 61, y: 23 - pow(u, 2.2) * 10.5) }, ring: 1, clay: clay)
    }
    static func voice(_ levels: [CGFloat], count: Int) -> InkPose {
        InkPose(points: levels.enumerated().map { i, v in
            let n = CGFloat(count - levels.count + i), wave = sin(n * 0.68) * 0.78 + sin(n * 0.29 + 1) * 0.22
            return CGPoint(x: 1 + CGFloat(i) * 67 / CGFloat(levels.count - 1), y: 17 - wave * v * min(1, CGFloat(i) / 10) * 14)
        }, dot: 1, clay: 1)
    }
    /// For Reduce Motion: the same stroke in one place, only its height follows the voice.
    static func voice(still level: CGFloat) -> InkPose { voice(.init(repeating: VoiceTrail.height(level), count: n), count: n) }
    static func thinking(_ phase: CGFloat) -> InkPose {
        InkPose(points: along { u in CGPoint(x: 1 + u * 70, y: 17 - (sin(u * 13 - phase) * 0.62 + sin(u * 23 - phase * 1.4) * 0.38) * sin(.pi * u) * 4.5) })
    }
    static let tick: InkPose = {
        let a = CGPoint(x: 3, y: 18), b = CGPoint(x: 10, y: 25.5), c = CGPoint(x: 26, y: 8), turn: CGFloat = 0.3
        return InkPose(points: along { u in
            if u < turn { let t = u / turn; return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
            let t = (u - turn) / (1 - turn), m = CGPoint(x: 16.5, y: 15.5), s = 1 - t        // the upstroke bows a little, like one from a hand
            return CGPoint(x: s * s * b.x + 2 * s * t * m.x + t * t * c.x, y: s * s * b.y + 2 * s * t * m.y + t * t * c.y)
        })
    }()

    /// The line as one filled shape, a little wider toward the tip, like a pen that presses harder as it goes.
    var stroke: Path {
        var path = Path(), last: (at: CGPoint, r: CGFloat)?
        func add(_ c: CGPoint, _ u: CGFloat) {
            if abs(u - 0.5) < gap { last = nil; return }
            let r = 0.7 + 0.45 * u
            if let l = last {
                if abs(l.at.x - c.x) + abs(l.at.y - c.y) < 0.05 { return }      // still a dot
                let dx = c.x - l.at.x, dy = c.y - l.at.y, x = -dy / hypot(dx, dy), y = dx / hypot(dx, dy)
                path.addLines([CGPoint(x: l.at.x + x * l.r, y: l.at.y + y * l.r), CGPoint(x: l.at.x - x * l.r, y: l.at.y - y * l.r), CGPoint(x: c.x - x * r, y: c.y - y * r), CGPoint(x: c.x + x * r, y: c.y + y * r)])
                path.closeSubpath()
            }
            path.move(to: CGPoint(x: c.x + r, y: c.y)); path.addArc(center: c, radius: r, startAngle: .zero, endAngle: .degrees(360), clockwise: false); path.closeSubpath()
            last = (c, r)
        }
        for i in points.indices {
            if i > 0 { // one more point in between, on a smooth curve through its four neighbours
                let a = points[max(0, i - 2)], b = points[i - 1], c = points[i], d = points[min(points.count - 1, i + 1)]
                add(CGPoint(x: (9 * (b.x + c.x) - a.x - d.x) / 16, y: (9 * (b.y + c.y) - a.y - d.y) / 16), (CGFloat(i) - 0.5) / CGFloat(points.count - 1))
            }
            add(points[i], CGFloat(i) / CGFloat(points.count - 1))
        }
        return path
    }

    /// `lead` lets the left end move first, so the line is pulled into its new shape instead of fading into it.
    func toward(_ o: InkPose, _ t: CGFloat, lead: CGFloat = 0) -> InkPose {
        func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
        if t >= 1 { return o }
        let e = Self.ease(t)
        return InkPose(points: zip(points, o.points).enumerated().map { i, p in
            let k = lead == 0 ? e : Self.ease((t - CGFloat(i) / CGFloat(Self.n - 1) * lead) / (1 - lead))
            return CGPoint(x: mix(p.0.x, p.1.x, k), y: mix(p.0.y, p.1.y, k))
        }, ring: mix(ring, o.ring, Self.ease(t * (o.ring < ring ? 3 : 1))), squeeze: o.squeeze, dot: mix(dot, o.dot, e), gap: mix(gap, o.gap, e), clay: mix(clay, o.clay, e))
    }
    static func ease(_ t: CGFloat) -> CGFloat { 1 - pow(1 - min(1, max(0, t)), 3) }
}

/// Remembers what is on the paper, so every new state starts from the line already there.
final class InkHand {
    struct Key: Equatable { var kind = PillKind.hidden, step = 0, ticks = false, opening = 0 }
    static let hold = 0.05, open = 0.12, bend = 0.2, tick = 0.45, run = 0.28, press = 0.18, settled = 0.7
    private var key = Key(), from = InkPose.start, shown = InkPose.start, since = 0.0, wait = 0.0

    func pose(_ k: Key, level: Double, trail: VoiceTrail, now: TimeInterval, still: Bool) -> InkPose {
        if k != key { wait = key.kind == .hidden || k.opening != key.opening ? Self.hold : 0; from = wait > 0 ? .start : shown; since = now; key = k }
        let t = max(0, now - since - wait)       // the first dot is held just long enough to be seen
        if still { shown = Self.rest(k, level: level); return shown }
        switch k.kind {
        case .listening: trail.roll(to: now); shown = from.toward(.voice(trail.levels, count: trail.count), t / Self.open)
        case .thinking: shown = from.toward(.thinking(CGFloat((t * 3).truncatingRemainder(dividingBy: 10 * .pi))), t / Self.bend)
        case .acting:
            var p = InkPose.reaching(0.1 + 0.9 * InkPose.ease(t / Self.run), clay: 1)
            let down = (t - Self.run) / Self.press; if down > 0, down < 1 { p.squeeze = 1 - 0.4 * sin(.pi * down) }
            shown = from.toward(p, t / Self.open)
        case .done where k.ticks:
            shown = from.toward(.tick, t / Self.tick, lead: 0.35)
            shown.clay = 1 - min(1, max(0, (t - Self.tick) / 0.15))      // wet while it moves, then dry
        default: shown = from.toward(Self.rest(k, level: level), t / Self.bend)
        }
        return shown
    }
    /// Where each state comes to rest. With Reduce Motion this is all there is.
    static func rest(_ k: Key, level: Double) -> InkPose {
        switch k.kind {
        case .hidden: .start
        case .listening: .voice(still: CGFloat(level))
        case .thinking: .thinking(0.4)
        case .acting: .reaching(1, clay: 1)
        case .approval: .reaching(0.8, clay: 0)       // stops just short of the circle
        case .help: .broken()
        case .typing: .flat(InkPose.short - 2, dot: 1)       // the pen is down and waits
        case .done: k.ticks ? .tick : .flat(InkPose.short)
        }
    }
}

/// The pen line at the front of the pill.
struct InkView: View {
    let content: PillContent, trail: VoiceTrail
    var opening = 0, frozen = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.ink) private var ink
    @State private var hand = InkHand()
    @State private var settled = false
    private var key: InkHand.Key { .init(kind: content.kind, step: content.step, ticks: content.ticks, opening: opening) }
    private var still: Bool { reduced || frozen }
    private var endless: Bool { content.kind == .listening || content.kind == .thinking }
    private var width: CGFloat { content.kind == .done || content.kind == .typing ? InkPose.short : InkPose.box.width }

    var body: some View {
        Color.clear.frame(width: width, height: InkPose.box.height).overlay(alignment: .leading) {
            TimelineView(.animation(minimumInterval: endless && settled ? 1 / 30 : 1 / 60, paused: still || (settled && !endless))) { _ in
                // Not the timeline's own date: that one is old when the clock was paused.
                let p = frozen && content.kind == .listening ? InkPose.voice(trail.levels, count: trail.count)
                    : hand.pose(key, level: content.level, trail: trail, now: Date.timeIntervalSinceReferenceDate, still: still)
                Canvas { g, _ in Self.draw(p, ink, in: g) }
            }.frame(width: InkPose.box.width + 4, height: InkPose.box.height)
        }
        .onChange(of: key, initial: true) { settled = false }
        .task(id: key) { try? await Task.sleep(for: .seconds(InkHand.settled)); if !Task.isCancelled { settled = true } }
        .accessibilityHidden(true)
    }
    static func draw(_ p: InkPose, _ ink: Ink, in g: GraphicsContext) {
        let color = GraphicsContext.Shading.color(Color(hex: Palette.mix(ink.p.ink, ink.p.accent, p.clay))), n = p.points.count
        g.fill(p.stroke, with: color)
        if p.dot > 0.02 { let r = 2.6 * p.dot, c = p.points[n - 1]; g.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: color) }
        if p.ring > 0.02 { let r = 4.5 * p.ring * p.squeeze, c = InkPose.target; g.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: color, lineWidth: 2) }
    }
}

extension Palette {
    static func mix(_ a: UInt, _ b: UInt, _ t: CGFloat) -> UInt {
        [16, 8, 0].reduce(0) { sum, shift in
            let x = CGFloat(a >> shift & 255), y = CGFloat(b >> shift & 255)
            return sum | UInt((x + (y - x) * min(1, max(0, t))).rounded()) << shift
        }
    }
}
