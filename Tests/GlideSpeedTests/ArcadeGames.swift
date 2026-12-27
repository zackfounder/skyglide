import CoreGraphics
import Foundation

// Ten small practice games of Skyglide's own. The first five are for tuning, the last five were written at the same time and are only played to measure.

private let paper: UInt32 = 0xf3efe6, ink: UInt32 = 0x1c2733, red: UInt32 = 0xdc2626, blue: UInt32 = 0x2563eb, green: UInt32 = 0x16a34a, yellow: UInt32 = 0xeab308, purple: UInt32 = 0x9333ea, orange: UInt32 = 0xf97316, grey: UInt32 = 0x7b8794
private func far(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
/// Whether a short straight move touches a box.
private func hits(_ a: CGPoint, _ b: CGPoint, _ r: CGRect) -> Bool { let n = max(1, Int(far(a, b) / 3)); return (0...n).contains { r.contains(CGPoint(x: a.x + (b.x - a.x) * CGFloat($0) / CGFloat(n), y: a.y + (b.y - a.y) * CGFloat($0) / CGFloat(n))) } }

// MARK: To tune on
/// Remembering an order that grows, level after level.
final class Lanterns: Cabinet {
    static let looks: [UInt32] = [red, green, blue, yellow, purple, orange]
    var order: [Int] = [], given = 0, level = 0, since = 0.0, shows = true, pressed: (Int, Double)?
    init(_ s: Int) { super.init("Lanterns", ["Six lanterns light up one after another.", "Watch the order. When the page says Your turn,", "click the lanterns in the same order.", "The next round starts by itself and is one longer.", "One mistake ends the game. There are six rounds."], seed: s) }
    override var score: Int { level * 1000 / 6 }
    static func at(_ i: Int) -> CGPoint { CGPoint(x: 200 + CGFloat(i % 3) * 200, y: 230 + CGFloat(i / 3) * 190) }
    private func next() { while order.count < 3 + level { let n = dice.pick(6); order.append(n) }; since = t; shows = true; given = 0 }
    override func begin() { next() }
    override func tick(_ dt: Double) { if shows, t - since > 900 + Double(order.count) * 700 { shows = false; since = t }; if !shows, t - since > 12_000 { over = true } }
    private var lit: Int? { if shows { let s = t - since - 900; guard s >= 0 else { return nil }; let i = Int(s / 700); return i < order.count && s - Double(i) * 700 < 450 ? order[i] : nil }; return pressed.flatMap { t - $0.1 < 150 ? $0.0 : nil } }
    override func down(_ p: CGPoint) {
        guard !shows, let i = (0..<6).first(where: { far(Self.at($0), p) < 62 }) else { return }
        if given == 0 { reactions.append(t - since) }; pressed = (i, t); since = t
        guard order[given] == i else { over = true; return }
        given += 1; if given == order.count { level += 1; if level == 6 { over = true } else { next() } }
    }
    override func paint(_ p: Pen) { p.ground(0x222b38); p.text(shows ? "Watch" : "Your turn", 400, 80, 34, 0xffffff, middle: true); p.text("Round \(level + 1)", 60, 570, 18, 0xffffff)
        for i in 0..<6 { let c = Self.looks[i], on = lit == i; p.disc(Self.at(i), 62, on ? c : (c >> 2) & 0x3f3f3f); if on { p.disc(Self.at(i), 30, 0xffffff) } } }
}
/// Reacting to a picture or a sound, and holding back on a false one.
final class NightWatch: Cabinet {
    enum Sign: CaseIterable { case go, colour, shape, beep, falseBeep }
    var signs: [Sign] = [], i = -1, since = 0.0, right = 0, answered = false, sounded = false
    init(_ s: Int) { super.init("Night watch", ["Press the space bar as soon as a green circle appears.", "Do not press for any other sign:", "not for a green square, not for a red circle.", "In the second half you also hear beeps.", "Press space for a beep too, but not while a red square is shown."], seed: s)
        signs = dice.mixed([.go, .go, .go, .go, .colour, .colour, .shape, .shape]) + dice.mixed([.go, .go, .beep, .beep, .beep, .falseBeep, .falseBeep, .colour]) }
    override var score: Int { right * 1000 / signs.count }
    override func begin() { since = t - 600 }
    override func tick(_ dt: Double) {
        if i >= 0, t - since > 1_100, !answered { answered = true; if ![.go, .beep].contains(signs[i]) { right += 1 } }
        if t - since > 1_800 { i += 1; if i == signs.count { over = true; return }; since = t + dice.from(0, 500); answered = false; sounded = false }
        if i >= 0, !sounded, t - since > 100, [.beep, .falseBeep].contains(signs[i]) { sounded = true; beep() }
    }
    override func key(_ k: String, _ d: Bool) { guard d, k == "space", i >= 0, t >= since, !answered else { return }; answered = true; if [.go, .beep].contains(signs[i]) { right += 1; reactions.append(t - since - (signs[i] == .beep ? 100 : 0)) } }
    override func paint(_ p: Pen) {
        p.ground(paper); p.text("Sign \(max(0, i) + 1) of \(signs.count)", 60, 570, 18); guard i >= 0, t >= since, t - since < 1_100 else { return }
        switch signs[i] { case .go: p.disc(CGPoint(x: 400, y: 280), 80, green); case .colour: p.disc(CGPoint(x: 400, y: 280), 80, red); case .shape: p.box(CGRect(x: 320, y: 200, width: 160, height: 160), green); case .falseBeep: p.box(CGRect(x: 320, y: 200, width: 160, height: 160), red); case .beep: break }
    }
}
/// Drawing a path round things that may not be touched.
final class GardenHose: Cabinet {
    var level = 0, stones: [CGRect] = [], tap = CGPoint.zero, flower = CGPoint.zero, line: [CGPoint] = [], pause = 0.0, since = 0.0
    init(_ s: Int) { super.init("Garden hose", ["Hold the mouse on the blue tap and draw the hose", "to the yellow flower without letting go.", "The hose may not touch a grey stone.", "If it does, the garden starts again.", "There are five gardens, one after another, in 75 seconds."], seed: s) }
    override var score: Int { level * 200 }
    override func begin() { next() }
    private func next() {
        line = []; since = t; tap = CGPoint(x: 80, y: dice.from(150, 500)); flower = CGPoint(x: 720, y: dice.from(150, 500)); stones = []
        for k in 0...min(3, level) { let x = 190 + CGFloat(k) * (level > 2 ? 140 : 170), gap = dice.from(130, 420), top = dice.unit() < 0.5; stones.append(top ? CGRect(x: x, y: 90, width: 46, height: gap) : CGRect(x: x, y: 640 - gap - 90, width: 46, height: gap)) }
        // One stone always lies on the straight way.
        stones.append(CGRect(x: 640, y: (tap.y + 9 * flower.y) / 10 - 60, width: 30, height: 80))
    }
    override func tick(_ dt: Double) { if t > 75_000 { over = true } }
    override func down(_ p: CGPoint) { if far(p, tap) < 28, t > pause { line = [p] } }
    override func move(_ p: CGPoint) {
        guard let a = line.last else { return }; if stones.contains(where: { hits(a, p, $0) }) { line = []; pause = t + 500; return }; line.append(p)
    }
    override func up(_ p: CGPoint) { guard !line.isEmpty else { return }; if far(p, flower) < 30 { reactions.append(t - since); level += 1; if level == 5 { over = true } else { next() } } else { line = [] } }
    override func paint(_ p: Pen) { p.ground(0xdcefd5); p.text("Garden \(level + 1)", 60, 50, 20); for s in stones { p.box(s, grey) }; p.disc(tap, 22, blue); p.disc(flower, 22, yellow); p.line(line, blue, 6) }
}
/// Dragging things to the place they belong to.
final class SortingShelf: Cabinet {
    static let looks: [UInt32] = [red, blue, green, yellow, purple]
    var level = 0, parcels: [(k: Int, at: CGPoint, done: Bool)] = [], shelves: [Int] = [], taken: (Int, CGPoint)?, right = 0, wrong = 0, since = 0.0
    init(_ s: Int) { super.init("Sorting shelf", ["Coloured parcels lie at the bottom.", "Drag each parcel onto the shelf at the top", "that has a stripe of the same colour.", "When all lie there, new parcels come by themselves.", "Three rounds of four parcels, 60 seconds."], seed: s) }
    override var score: Int { max(0, (right - wrong) * 1000 / 12) }
    override func begin() { next() }
    private func next() { let k = Array(dice.mixed([0, 1, 2, 3, 4]).prefix(4)); shelves = dice.mixed(k); since = t; parcels = k.enumerated().map { ($0.element, CGPoint(x: 140 + CGFloat($0.offset) * 170 + dice.from(-25, 25), y: dice.from(430, 510)), false) } }
    static func shelf(_ i: Int) -> CGRect { CGRect(x: 40 + CGFloat(i) * 185, y: 90, width: 165, height: 150) }
    override func tick(_ dt: Double) { if t > 60_000 { over = true } }
    override func down(_ p: CGPoint) { if let i = parcels.firstIndex(where: { !$0.done && abs($0.at.x - p.x) < 32 && abs($0.at.y - p.y) < 32 }) { taken = (i, parcels[i].at) } }
    override func move(_ p: CGPoint) { if let k = taken { parcels[k.0].at = p } }
    override func up(_ p: CGPoint) {
        guard let k = taken else { return }; taken = nil
        guard let s = (0..<4).first(where: { Self.shelf($0).contains(p) }) else { parcels[k.0].at = k.1; return }
        if shelves[s] == parcels[k.0].k { right += 1; reactions.append(t - since); parcels[k.0].done = true; parcels[k.0].at = CGPoint(x: Self.shelf(s).midX, y: 170) } else { wrong += 1; parcels[k.0].at = k.1 }
        if parcels.allSatisfy(\.done) { level += 1; if level == 3 { over = true } else { next() } }
    }
    override func paint(_ p: Pen) { p.ground(paper); p.text("Round \(level + 1)", 60, 50, 20); for i in 0..<4 { let r = Self.shelf(i); p.frame(r, ink); p.box(CGRect(x: r.minX + 6, y: r.minY + 6, width: r.width - 12, height: 26), Self.looks[shelves[i]]) }
        for a in parcels { p.box(CGRect(x: a.at.x - 32, y: a.at.y - 32, width: 64, height: 64), Self.looks[a.k]) } }
}
/// Playing notes at the right moment.
final class Rails: Cabinet {
    static let keys = ["d", "f", "j", "k"], line: CGFloat = 480, speed = 0.3
    var notes: [(lane: Int, at: Double, hit: Bool)] = [], points = 0.0, extra = 0, shown = 0.0
    init(_ s: Int) { super.init("Rails", ["Notes fall down four rails.", "Press the key of the rail, D, F, J or K, exactly when", "the note is on the white line.", "Within 50 ms counts full, within 120 ms counts half.", "Pressing when no note is there costs points. 40 notes."], seed: s) }
    override var score: Int { Int(max(0, points - Double(extra) * 0.25) * 25) }
    override func begin() { var a = 2_500.0, last = -1; for _ in 0..<40 { var l = dice.pick(4); if l == last { l = (l + 1) % 4 }; last = l; notes.append((l, a, false)); a += [350, 500, 700][dice.pick(3)]; if dice.unit() < 0.15 { notes.append(((l + 2) % 4, a, false)); a += 500 } }; notes = Array(notes.prefix(40)) }
    override func tick(_ dt: Double) { if let l = notes.last, t > l.at + 900 { over = true } }
    override func key(_ k: String, _ d: Bool) {
        guard d, let l = Self.keys.firstIndex(of: k) else { return }
        guard let i = notes.indices.filter({ notes[$0].lane == l && !notes[$0].hit && abs(notes[$0].at - t) < 200 }).min(by: { abs(notes[$0].at - t) < abs(notes[$1].at - t) }) else { extra += 1; return }
        notes[i].hit = true; let off = t - notes[i].at; reactions.append(off); points += abs(off) <= 50 ? 1 : abs(off) <= 120 ? 0.5 : 0
    }
    override func paint(_ p: Pen) {
        p.ground(0x151b26); for i in 0..<4 { let x = 220 + CGFloat(i) * 100; p.box(CGRect(x: x, y: 40, width: 80, height: 480), 0x202939); p.text(Self.keys[i].uppercased(), x + 40, 556, 26, 0xffffff, middle: true) }
        p.box(CGRect(x: 210, y: Self.line - 2, width: 400, height: 4), 0xffffff)
        for n in notes where !n.hit { let y = Self.line - (n.at - t) * Self.speed; if y > 50, y < 510 { p.box(CGRect(x: 226 + CGFloat(n.lane) * 100, y: y - 11, width: 68, height: 22), [0x22d3ee, 0xf97316, 0x22c55e, 0xec4899][n.lane]) } }
    }
}

// MARK: Kept aside
/// Following one of several that look the same.
final class Beetles: Cabinet {
    var level = 0, at: [CGPoint] = [], from: [CGPoint] = [], to: [CGPoint] = [], mark = 0, since = 0.0, moves = 0, right = 0
    init(_ s: Int) { super.init("Beetles", ["Five beetles look the same.", "One of them turns white for a moment.", "Then they all run and change places.", "When they stand still, click the one that was white.", "Five rounds. The next one starts by itself."], seed: s) }
    override var score: Int { right * 200 }
    static func home(_ i: Int) -> CGPoint { CGPoint(x: 140 + CGFloat(i) * 130, y: 300) }
    override func begin() { next() }
    private func next() { at = (0..<5).map(Self.home); from = at; to = at; mark = dice.pick(5); since = t; moves = -1 }
    private var step: Double { max(420, 900 - Double(level) * 110) }
    private var all: Int { 4 + level }
    override func tick(_ dt: Double) {
        let s = t - since - 1_700; guard s >= 0 else { return }; let m = Int(s / step)
        if m > moves { at = to; from = to; moves = m; if m < all { let a = dice.pick(5); var b = dice.pick(5); if a == b { b = (b + 2) % 5 }; to.swapAt(a, b) } }
        if m < all { let k = (s - Double(m) * step) / step, e = CGFloat(k * k * (3 - 2 * k)); for i in 0..<5 { let a = from[i], b = to[i], bow = sin(e * .pi) * abs(b.x - a.x) * 0.28 * (b.x > a.x ? 1 : -1); at[i] = CGPoint(x: a.x + (b.x - a.x) * e, y: a.y + bow) } } else { at = to }
        if s > Double(all) * step + 9_000 { answer(false) }
    }
    private func answer(_ ok: Bool) { if ok { right += 1; reactions.append(t - since - 1_700 - Double(all) * step) }; level += 1; if level == 5 { over = true } else { next() } }
    override func down(_ p: CGPoint) { guard t - since - 1_700 > Double(all) * step, let i = at.indices.first(where: { far(at[$0], p) < 40 }) else { return }; answer(i == mark) }
    override func paint(_ p: Pen) { p.ground(0xe7dcc4); p.text("Round \(level + 1)", 60, 570, 18); for i in at.indices { let w = t - since; p.disc(at[i], 36, i == mark && w > 400 && w < 1_300 ? 0xffffff : 0x7c2d12) } }
}
/// Two things at once: a key that is held by a lamp, and a boat that keeps clear of rocks.
final class Lighthouse: Cabinet {
    var lamp: [(Double, Double)] = [], held = false, good = 0.0, x: CGFloat = 600, rocks: [(CGPoint, Bool)] = [], hit = 0, came = 0.0, change = 0.0
    init(_ s: Int) { super.init("Lighthouse", ["Do two things at once for 30 seconds.", "Hold the space bar down as long as the lamp on the left is blue.", "Let it go when the lamp is dark.", "On the right, move the orange boat out of the way", "of the grey rocks with the left and right arrow keys."], seed: s)
        var a = 1_500.0; while a < 30_000 { let n = dice.from(1_200, 2_600); lamp.append((a, a + n)); a += n + dice.from(1_000, 2_200) } }
    private var on: Bool { lamp.contains { t >= $0.0 && t < $0.1 } }
    override var score: Int { max(0, min(500, Int((good / 30_000 - 0.45) / 0.5 * 500))) + max(0, 500 - hit * 100) }
    override func tick(_ dt: Double) {
        if held == on { good += dt }
        if t - came > 1_100, t < 28_000 { came = t; rocks.append((CGPoint(x: 470 + CGFloat(dice.pick(4)) * 88, y: 40), false)); if dice.unit() < 0.5 { rocks[rocks.count - 1].0.x = x } }
        for i in rocks.indices { rocks[i].0.y += CGFloat(dt) * 0.22; if !rocks[i].1, abs(rocks[i].0.x - x) < 52, abs(rocks[i].0.y - 520) < 40 { rocks[i].1 = true; hit += 1 } }
        rocks.removeAll { $0.0.y > 620 }; if t > 30_000 { over = true }
    }
    override func key(_ k: String, _ d: Bool) { if k == "space" { if d != held, d == on, let e = lamp.last(where: { (d ? $0.0 : $0.1) <= t }) { reactions.append(t - (d ? e.0 : e.1)) }; held = d }; if d, k == "left" { x = max(470, x - 88) }; if d, k == "right" { x = min(734, x + 88) } }
    override func paint(_ p: Pen) { p.ground(0xe8eef4); p.box(CGRect(x: 396, y: 0, width: 6, height: 600), ink); p.disc(CGPoint(x: 200, y: 250), 90, on ? blue : 0x3b4252); p.box(CGRect(x: 170, y: 340, width: 60, height: 200), 0xc9b9a0)
        for r in rocks { p.box(CGRect(x: r.0.x - 26, y: r.0.y - 20, width: 52, height: 40), grey) }; p.box(CGRect(x: x - 24, y: 500, width: 48, height: 40), orange) }
}
/// Remembering what was shown and typing it.
final class Flashes: Cabinet {
    var level = 0, digits: [Int] = [], since = 0.0, given = 0, right = 0
    init(_ s: Int) { super.init("Flashes", ["Digits flash up one after another.", "Remember them. When the page says Now type them,", "type all digits in the same order on the keyboard.", "The next round starts by itself and is one longer.", "Four rounds, the first one with four digits."], seed: s) }
    override var score: Int { right * 250 }
    override func begin() { next() }
    private func next() { digits = (0..<4 + level).map { _ in dice.pick(10) }; since = t; given = 0 }
    private var asks: Bool { t - since > 900 + Double(digits.count) * 900 }
    private func end(_ ok: Bool) { if ok { right += 1 }; level += 1; if level == 4 { over = true } else { next() } }
    override func tick(_ dt: Double) { if t - since > 900 + Double(digits.count) * 900 + 12_000 { end(false) } }
    override func key(_ k: String, _ d: Bool) { guard d, asks, let n = Int(k) else { return }; if given == 0 { reactions.append(t - since - 900 - Double(digits.count) * 900) }; guard digits[given] == n else { return end(false) }; given += 1; if given == digits.count { end(true) } }
    override func paint(_ p: Pen) { p.ground(paper); p.text("Round \(level + 1)", 60, 570, 18); let s = t - since - 900
        if asks { p.text("Now type them", 400, 200, 34, middle: true); p.text(digits.prefix(given).map(String.init).joined(separator: " "), 400, 320, 40, middle: true) } else if s >= 0, case let i = Int(s / 900), i < digits.count, s - Double(i) * 900 < 600 { p.text("\(digits[i])", 400, 360, 170, middle: true) } }
}
/// Moving things to click and others to leave alone, with a button between the levels.
final class Fireflies: Cabinet {
    var level = 0, flies: [(at: CGPoint, v: CGVector, good: Bool, born: Double)] = [], got = 0, bad = 0, all = 0, since = 0.0, rest = false, came = 0.0
    static let next = CGRect(x: 320, y: 380, width: 160, height: 50)
    init(_ s: Int) { super.init("Fireflies", ["Click the yellow fireflies while they fly past.", "Leave the red wasps alone, they cost a point.", "After each level click the button Next.", "Three levels of twelve seconds, each one faster."], seed: s) }
    override var score: Int { all == 0 ? 0 : max(0, (got - bad) * 1000 / max(1, all)) }
    override func begin() { since = t }
    override func tick(_ dt: Double) {
        guard !rest else { if t - since > 25_000 { over = true }; return }
        let speed = 0.10 + Double(level) * 0.06
        if t - since < 10_500, t - came > 620 { came = t; let good = dice.unit() < 0.65, left = dice.unit() < 0.5; if good { all += 1 }; flies.append((CGPoint(x: left ? -20 : 820, y: dice.from(100, 480)), CGVector(dx: (left ? 1 : -1) * speed, dy: dice.from(-0.03, 0.03)), good, t)) }
        for i in flies.indices { flies[i].at.x += flies[i].v.dx * dt; flies[i].at.y += flies[i].v.dy * dt + sin(t / 180 + Double(i)) * 0.6 }
        flies.removeAll { $0.at.x < -40 || $0.at.x > 840 }
        if t - since > 12_000 { flies = []; level += 1; since = t; if level == 3 { over = true } else { rest = true } }
    }
    override func down(_ p: CGPoint) {
        if rest { if Self.next.contains(p) { rest = false; since = t }; return }
        guard let i = flies.indices.min(by: { far(flies[$0].at, p) < far(flies[$1].at, p) }), far(flies[i].at, p) < 26 else { return }
        if flies[i].good { got += 1; reactions.append(t - flies[i].born) } else { bad += 1 }; flies.remove(at: i)
    }
    override func paint(_ p: Pen) { p.ground(0x1f2a44); if rest { p.text("Level \(level) done", 400, 260, 36, 0xffffff, middle: true); p.button(Self.next, "Next"); return }; p.text("Level \(level + 1)", 60, 570, 18, 0xffffff); for f in flies { p.disc(f.at, 20, f.good ? 0xfacc15 : red) } }
}
/// A line through the gaps of several walls, from one dot to the next.
final class Maze: Cabinet {
    var level = 0, walls: [CGRect] = [], a = CGPoint.zero, b = CGPoint.zero, line: [CGPoint] = [], since = 0.0
    init(_ s: Int) { super.init("Paper maze", ["Draw one line from the green dot to the red dot.", "Keep the mouse button down all the way.", "The line may not cross a black wall.", "A crossed wall wipes the line and you begin again.", "Four mazes, one after another, in 75 seconds."], seed: s) }
    override var score: Int { level * 250 }
    override func begin() { next() }
    private func next() {
        line = []; since = t; a = CGPoint(x: dice.from(80, 720), y: 90); b = CGPoint(x: dice.from(80, 720), y: 540); walls = []
        let n = 2 + level; for k in 0..<n { let y = 170 + CGFloat(k) * 300 / CGFloat(max(1, n - 1)), gap = dice.from(60, 680), w = 84 - CGFloat(level) * 6; walls += [CGRect(x: 0, y: y, width: gap, height: 14), CGRect(x: gap + w, y: y, width: 800 - gap - w, height: 14)] }
    }
    override func tick(_ dt: Double) { if t > 75_000 { over = true } }
    override func down(_ p: CGPoint) { if far(p, a) < 24 { line = [p] } }
    override func move(_ p: CGPoint) { guard let q = line.last else { return }; if walls.contains(where: { hits(q, p, $0) }) { line = []; return }; line.append(p) }
    override func up(_ p: CGPoint) { guard !line.isEmpty else { return }; if far(p, b) < 26 { reactions.append(t - since); level += 1; if level == 4 { over = true } else { next() } } else { line = [] } }
    override func paint(_ p: Pen) { p.ground(0xffffff); p.text("Maze \(level + 1)", 20, 40, 18); for w in walls { p.box(w, 0x111111) }; p.disc(a, 18, green); p.disc(b, 18, red); p.line(line, blue, 4) }
}

enum Arcade {
    static let tune: [(String, (Int) -> Cabinet)] = [("lanterns", { Lanterns($0) }), ("watch", { NightWatch($0) }), ("hose", { GardenHose($0) }), ("shelf", { SortingShelf($0) }), ("rails", { Rails($0) })]
    static let aside: [(String, (Int) -> Cabinet)] = [("beetles", { Beetles($0) }), ("lighthouse", { Lighthouse($0) }), ("flashes", { Flashes($0) }), ("fireflies", { Fireflies($0) }), ("maze", { Maze($0) })]
}
