import AppKit
import GlideKit
import QuartzCore

/// Free strokes that belong to no button: a ring round an area, an arrow from one place to another, an underline, a short note. Cocoa coordinates.
struct SketchPlan {
    struct Item { let strokes: [[CGPoint]], note: String, slip: CGRect? }
    static let most = 4
    var items: [Item] = []

    init(_ all: [ScreenStroke], mainHeight: CGFloat, screens: [CGRect], avoid: [CGRect] = [], lines: [[CGPoint]] = [], width: (String) -> CGFloat = { MarkInk.tagWidth("", $0) }) {
        var taken = avoid
        for (n, s) in all.prefix(Self.most).enumerated() {
            func seen(_ r: CGRect) -> CGRect? {
                guard [r.minX, r.minY, r.width, r.height].allSatisfy(\.isFinite), r.width > 0, r.height > 0 else { return nil }
                return PointerGeometry.seen(PointerGeometry.cocoa(fromAX: r, mainHeight: mainHeight), on: screens)
            }
            guard let a = seen(s.rect), let screen = screens.first(where: { $0.intersects(a) }) else { continue }
            var strokes: [[CGPoint]] = [], round = a, spots: [CGPoint]? = nil
            let note = MarkPlan.short(s.label), size = CGSize(width: width(note), height: MarkPlan.tagHeight)
            switch s.shape {
            case .ring: strokes = [MarkPlan.loop(around: a, seed: n + 7)]; round = strokes[0].box
            case .underline: strokes = [Self.under(a, seed: n)]; round = a.union(strokes[0].box)
            case .aside: guard !note.isEmpty else { continue }
            case .arrow:
                guard let to = s.to, let b = seen(to), var way = Self.arrow(a, b) else { continue }
                // The marks may already be joined by a line on this side. The arrow then bows the other way.
                if lines.contains(where: { $0.contains { q in way[0].contains { hypot($0.x - q.x, $0.y - q.y) < 10 } } }) { way = Self.mirror(way) }
                strokes = way; let mid = way[0][way[0].count / 2]
                round = CGRect(x: mid.x - 6, y: mid.y - 6, width: 12, height: 12); spots = MarkPlan.spots(size, round: round)
            }
            strokes = strokes.map { $0.map { CGPoint(x: min(max($0.x, screen.minX + 4), screen.maxX - 4), y: min(max($0.y, screen.minY + 4), screen.maxY - 4)) } }
            var slip: CGRect?
            if !note.isEmpty {
                let room = screen.insetBy(dx: MarkPlan.edge, dy: MarkPlan.edge)
                func cost(_ r: CGRect) -> CGFloat { (taken + (spots == nil ? [a] : [])).reduce(0) { let i = $1.intersection(r); return $0 + (i.isNull ? 0 : i.width * i.height) } }
                let fits = (spots ?? MarkPlan.spots(size, round: round)).map { CGRect(x: min(max($0.x, room.minX), room.maxX - size.width), y: min(max($0.y, room.minY), room.maxY - size.height), width: size.width, height: size.height) }
                slip = fits.enumerated().min { cost($0.element) + CGFloat($0.offset) < cost($1.element) + CGFloat($1.offset) }?.element
                // A note beside something is tied to it by a short line, unless they touch.
                if s.shape == .aside, let t = slip, let p = PointerGeometry.entry(from: t.center, into: a.insetBy(dx: -3, dy: -3)), let q = PointerGeometry.entry(from: a.center, into: t), hypot(p.x - q.x, p.y - q.y) > 14 { strokes = [Pen.even([q, p])] }
                taken.append(slip!)
            }
            taken.append(round); items.append(Item(strokes: strokes, note: note, slip: slip))
        }
    }
    var box: CGRect { items.reduce(CGRect.null) { $0.union($1.strokes.reduce(CGRect.null) { $0.union($1.box) }).union($1.slip ?? .null) } }

    /// One line under the words, a little uneven, as without a ruler.
    static func under(_ r: CGRect, seed: Int) -> [CGPoint] {
        Pen.even((0...40).map { i -> CGPoint in
            let u = CGFloat(i) / 40, sway: CGFloat = 1.4 * sin(u * 5 + CGFloat(seed))
            return CGPoint(x: r.minX - 3 + (r.width + 6) * u, y: r.minY - 5 + sway - u)
        })
    }
    /// The same strokes on the other side of the straight way between their ends.
    static func mirror(_ s: [[CGPoint]]) -> [[CGPoint]] {
        guard let a = s.first?.first, let b = s.first?.last else { return s }
        let d = max(1, hypot(b.x - a.x, b.y - a.y)), ux = (b.x - a.x) / d, uy = (b.y - a.y) / d
        return s.map { $0.map { p in let off = (p.x - a.x) * -uy + (p.y - a.y) * ux; return CGPoint(x: p.x + 2 * off * uy, y: p.y - 2 * off * ux) } }
    }
    /// A bowed line from the edge of one to the edge of the other, then the two short strokes of its head. Nil when they touch.
    static func arrow(_ a: CGRect, _ b: CGRect) -> [[CGPoint]]? {
        let from = a.insetBy(dx: -8, dy: -8), to = b.insetBy(dx: -10, dy: -10)
        guard !from.intersects(to), let p = PointerGeometry.entry(from: to.center, into: from), let q = PointerGeometry.entry(from: from.center, into: to), hypot(p.x - q.x, p.y - q.y) > 16 else { return nil }
        let line = Pen.even(Pen.points(of: PointerGeometry.line(from: p, to: q))), back = Pen.angle(line[line.count - 1], line[max(0, line.count - 6)])
        func barb(_ t: Double) -> [CGPoint] { Pen.even([CGPoint(x: q.x + CGFloat(cos(back + t)) * 13, y: q.y + CGFloat(sin(back + t)) * 13), q]) }
        return [line, barb(0.5), barb(-0.5)]
    }
}

@MainActor enum SketchInk {
    static let time = 0.4
    static func layer(_ plan: SketchPlan, _ pal: Palette, scale: CGFloat, start: CFTimeInterval?) -> CALayer {
        let root = CALayer(); var t = start ?? 0, slips: [CALayer] = []
        for i in plan.items {
            for (n, s) in i.strokes.enumerated() {
                let long = n == 0 && Pen.length(s) > 30, d = long ? time : 0.08
                root.addSublayer(stroke(s, pal, scale, at: start == nil ? nil : t, seconds: d)); if start != nil { t += d * 0.85 }
            }
            guard let r = i.slip else { continue }
            let slip = CALayer.slip(r, radius: Radius.control, pal), a = NSAttributedString(string: i.note, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor(hex: pal.ink)]), z = a.size()
            slip.addSublayer(CALayer.words(a, CGRect(x: 11, y: ((r.height - z.height) / 2).rounded(), width: r.width - 18, height: ceil(z.height)), scale: scale)); slips.append(slip)
            if start != nil { slip.play("opacity", [0, 1], at: t, for: MarkInk.tagTime); t += MarkInk.tagTime * 0.6 }
        }
        slips.forEach(root.addSublayer); return root
    }
    /// `at` nil is the finished stroke.
    static func stroke(_ p: [CGPoint], _ pal: Palette, _ scale: CGFloat, at t: CFTimeInterval?, seconds: Double, thin: Bool = false) -> CALayer {
        let pen = Pen(p, seconds: seconds) { u in thin ? 1.1 + 0.4 * sin(.pi * u) : 1.2 + 1.7 * pow(sin(.pi * min(1, u * 1.04 + 0.02)), 0.6) }, ink = PenInk()
        ink.set(pen, color: NSColor(hex: pal.accent).cgColor, paper: NSColor(hex: pal.surface, alpha: 0.9).cgColor, scale: scale)
        if let t { ink.write(pen, at: t); MarkInk.hold(ink) }
        return ink.layer
    }
}

/// The thin line from a mark to its step on the sheet.
struct SheetLine {
    let pts: [CGPoint]
    /// From the mark, or from its tag when that is nearer, to the edge of the sheet at the height of the step. Empty when they touch.
    init(_ item: MarkPlan.Item, others: [MarkPlan.Item], sheet: CGRect, y: CGFloat) {
        let loop = CGMutablePath(); loop.addLines(between: item.loop); loop.closeSubpath()
        let box = item.loop.box, high = min(max(y, sheet.minY + 16), sheet.maxY - 16), end: CGPoint
        if box.midX > sheet.maxX { end = CGPoint(x: sheet.maxX, y: high) } else if box.midX < sheet.minX { end = CGPoint(x: sheet.minX, y: high) }
        else { end = CGPoint(x: min(max(box.midX, sheet.minX + 24), sheet.maxX - 24), y: box.midY > sheet.midY ? sheet.maxY : sheet.minY) }
        let tag = item.tag.insetBy(dx: -4, dy: -4), walls = others.flatMap { [$0.tag.insetBy(dx: -4, dy: -4), $0.loop.box] }, from = box.center
        func inside(_ p: CGPoint) -> Bool { tag.contains(p) || loop.contains(p) || item.loop.contains { hypot($0.x - p.x, $0.y - p.y) < 6 } }
        // Several bows are tried, and the one that crosses the fewest other marks is drawn.
        let ways = [0.08, -0.08, 0.2, -0.2, 0.34, -0.34].map { bow -> [CGPoint] in
            let dx = end.x - from.x, dy = end.y - from.y, all = Pen.even(Pen.cubic(from, CGPoint(x: from.x + dx * 0.33 - dy * bow, y: from.y + dy * 0.33 + dx * bow), CGPoint(x: from.x + dx * 0.72 - dy * bow * 0.6, y: from.y + dy * 0.72 + dx * bow * 0.6), end))
            return (all.lastIndex(where: inside)).map { Array(all[($0 + 1)...]) } ?? all
        }
        func crossed(_ w: [CGPoint]) -> Int { w.filter { p in walls.contains { $0.contains(p) } || sheet.insetBy(dx: 1, dy: 1).contains(p) }.count }
        let best = ways.enumerated().min { crossed($0.element) * 10 + $0.offset < crossed($1.element) * 10 + $1.offset }!.element
        pts = Pen.length(best) < 12 ? [] : best
    }
    static let time = 0.26
    @MainActor static func layer(_ l: SheetLine, _ pal: Palette, scale: CGFloat, start: CFTimeInterval?) -> CALayer {
        let root = CALayer(); guard let end = l.pts.last else { return root }
        root.addSublayer(SketchInk.stroke(l.pts, pal, scale, at: start, seconds: time, thin: true))
        let dot = CAShapeLayer(); dot.path = CGPath(ellipseIn: CGRect(x: -3, y: -3, width: 6, height: 6), transform: nil); dot.fillColor = NSColor(hex: pal.accent).cgColor; dot.position = end; dot.contentsScale = scale
        if let start { dot.play("opacity", [0, 1], at: start + time * 0.9, for: 0.08) }
        root.addSublayer(dot); return root
    }
}
