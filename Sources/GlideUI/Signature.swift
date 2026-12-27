import AppKit
import GlideKit
import QuartzCore

extension Say {
    /// What the signature says: the real number of steps and the real time.
    static func signed(steps: Int, seconds: Double, _ l: Language) -> String {
        let s = max(1, Int(seconds.rounded())), what = l == .en ? "\(steps) steps" : "\(steps) étapes"
        let time = s < 60 ? (l == .en ? "\(s) second\(s == 1 ? "" : "s")" : "\(s) seconde\(s == 1 ? "" : "s")")
            : s < 3600 ? "\(s / 60) min" + (s % 60 > 0 ? " \(s % 60) s" : "") : "\(s / 3600) h" + (s % 3600 / 60 > 0 ? " \(s % 3600 / 60) min" : "")
        return "\(what), \(time)".replacingOccurrences(of: "(\\d) ", with: "$1\u{00A0}", options: .regularExpression)
    }
}

/// The ending of a longer job: the pen comes back from the last target and signs above the pill in one stroke. Cocoa coordinates.
struct SignaturePlan {
    static let travel = 0.36, writing = 0.84, hold = 1.4       // 1.2 s of movement, then time to read
    let slip: CGRect, words: CGRect, pen: Pen, keep: Int

    init(words size: CGSize, over pill: CGRect, from: CGPoint?, screen: CGRect) {
        let room = screen.insetBy(dx: 8, dy: 8), w = min(size.width + 150, room.width), h = size.height + 48
        slip = CGRect(x: min(max(pill.midX - w / 2, room.minX), room.maxX - w).rounded(), y: min(max(pill.maxY + 12, room.minY), room.maxY - h).rounded(), width: w, height: h)
        words = CGRect(x: slip.minX + 24, y: slip.maxY - 15 - size.height, width: size.width, height: size.height)
        let line = Self.flourish(from: CGPoint(x: slip.minX + 20, y: slip.minY + 18), width: w - 36)
        let write = Pen(line, seconds: Self.writing, softStart: from == nil) { u in
            (0.9 + 2.7 * pow(min(1, u / 0.35), 0.8)) * pow(max(0, min(1, (1.01 - u) / 0.28)), 0.8) + 0.3
        }
        guard let from, hypot(from.x - line[0].x, from.y - line[0].y) > 40 else { pen = write; keep = 0; return }
        // It arrives already moving in the direction of the first word.
        let far = hypot(from.x - line[0].x, from.y - line[0].y), k = min(260, far * 0.45), d = Pen.angle(line[0], line[1])
        let lift = CGPoint(x: from.x + (line[0].x - from.x) * 0.25, y: from.y + min(70, far * 0.12))
        let come = Pen(Pen.cubic(from, lift, CGPoint(x: line[0].x - cos(d) * k, y: line[0].y - sin(d) * k), line[0]), seconds: Self.travel, softEnd: false) { u in 1 + 2.2 * sin(.pi * u * 0.96) * (1 - 0.35 * u) }
        pen = come.then(write); keep = max(0, come.pts.count - 1)
    }
    /// A long line with one loop near its end. The direction turns smoothly, so the loop is as round and quick as one made by a hand.
    static func flourish(from a: CGPoint, width: CGFloat) -> [CGPoint] {
        var p = [CGPoint.zero], x = 0.0, y = 0.0; let n = 600
        for i in 0..<n {
            let s = (Double(i) + 0.5) / Double(n), turn = 2 * Double.pi / (1 + exp(-(s - 0.71) / 0.043)), way = -0.06 + 0.2 * s * s + turn
            x += cos(way); y += sin(way); p.append(CGPoint(x: x, y: y))
        }
        let k = width / p.box.width
        return Pen.even(p.map { CGPoint(x: a.x + ($0.x + $0.y * 0.4) * k, y: a.y + $0.y * k) })
    }
}

@MainActor enum SignatureInk {
    static func title(_ s: String, _ pal: Palette) -> NSAttributedString { NSAttributedString(string: s, attributes: [.font: NSFont.serif(22), .foregroundColor: NSColor(hex: pal.ink)]) }
    static func size(_ s: String) -> CGSize { let z = title(s, .light).size(); return CGSize(width: ceil(z.width) + 2, height: ceil(z.height)) }
    /// `start` nil is the still end state, for Reduce Motion.
    static func layer(_ plan: SignaturePlan, _ s: String, _ pal: Palette, scale: CGFloat, start: CFTimeInterval?) -> CALayer {
        let root = CALayer(), ink = PenInk(), slip = CALayer.slip(plan.slip, radius: Radius.card, pal)
        let clip = CALayer(); clip.masksToBounds = true; clip.anchorPoint = .zero; clip.bounds = CGRect(origin: .zero, size: plan.words.size); clip.position = CGPoint(x: plan.words.minX - plan.slip.minX, y: plan.words.minY - plan.slip.minY)
        clip.addSublayer(CALayer.words(title(s, pal), CGRect(origin: .zero, size: plan.words.size), scale: scale)); slip.addSublayer(clip)
        ink.set(start == nil ? plan.pen.from(plan.keep) : plan.pen, color: NSColor(hex: pal.accent).cgColor, paper: NSColor(hex: pal.surface, alpha: 0.9).cgColor, scale: scale)
        root.addSublayer(slip); root.addSublayer(ink.layer)
        guard let start else { return root }
        let begin = start + plan.pen.when[plan.keep]
        slip.play("opacity", [0, 1], at: max(start, begin - 0.16), for: 0.16)
        clip.play("bounds.size.width", [0, plan.words.width], at: begin, for: SignaturePlan.writing * 0.62, .easeInEaseOut)       // the words come out from under the pen
        ink.write(plan.pen, at: start, keep: plan.keep); MarkInk.hold(ink)
        let dot = CALayer.circle(10, pal); dot.position = plan.pen.pts.last!; dot.opacity = 0; dot.contentsScale = scale; root.addSublayer(dot)
        dot.ride(plan.pen, at: start); dot.play("opacity", [1, 1, 0], times: [0, 0.9, 1], at: start, for: plan.pen.time)
        return root
    }
}

/// Shows the signature, once, and gets out of the way: any key ends it.
@MainActor final class SignatureOverlay {
    private let board = PenBoard(); private var watchers: [Any] = [], round = 0
    func sign(steps: Int, seconds: Double, over pill: CGRect, from: CGPoint?, _ l: Language, look: NSAppearance?) {
        guard let s = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: pill.midX, y: pill.midY)) }) ?? NSScreen.main else { return }
        round += 1; let r = round, still = Motion.reduced, words = Say.signed(steps: steps, seconds: seconds, l)
        let plan = SignaturePlan(words: SignatureInk.size(words), over: pill, from: still ? nil : from, screen: s.frame), start = still ? nil : CACurrentMediaTime() + 0.03
        board.show(plan.slip.union(plan.pen.pts.box), look: look) { SignatureInk.layer(plan, words, $0, scale: $1, start: start) }
        stopWatching()
        // Only that a key went down is used, never which one. Skyglide's own keys do not count.
        let key: (NSEvent) -> Void = { [weak self] e in if e.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) != Int64(getpid()) { self?.end() } }
        watchers = [NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .flagsChanged], handler: key), NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { key($0); return $0 }].compactMap { $0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + (still ? 0 : plan.pen.time) + SignaturePlan.hold) { [weak self] in if self?.round == r { self?.end() } }
    }
    func end() { round += 1; stopWatching(); board.hide() }
    private func stopWatching() { watchers.forEach(NSEvent.removeMonitor); watchers = [] }
}
