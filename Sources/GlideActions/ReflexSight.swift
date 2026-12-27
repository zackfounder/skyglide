import CoreGraphics
import Foundation
import GlideKit

/// Milliseconds since the Mac started, the clock of the screen too.
func reflexNow() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }

/// One frame of one window, 4 bytes a pixel: blue, green, red, unused. It is copied out of the stream, kept in memory for as long as it is looked at, and never written or sent.
final class ReflexFrame: @unchecked Sendable {
    let width: Int, height: Int, pixels: UnsafeMutablePointer<UInt8>
    /// When the window server put it on the screen, and when it was here.
    let shown: Double, arrived: Double
    var count: Int { width * height * 4 }
    init(width: Int, height: Int, shown: Double, arrived: Double = reflexNow(), fill: (UnsafeMutablePointer<UInt8>) -> Void) {
        self.width = width; self.height = height; self.shown = shown; self.arrived = arrived
        pixels = .allocate(capacity: max(4, width * height * 4)); fill(pixels)
    }
    deinit { pixels.update(repeating: 0, count: count); pixels.deallocate() }

    struct Box: Equatable, Hashable { var x0: Int, y0: Int, x1: Int, y1: Int; var isEmpty: Bool { x1 <= x0 || y1 <= y0 } }
    /// From shares of the window to whole pixels.
    func box(_ r: CGRect) -> Box {
        func at(_ v: CGFloat, _ n: Int) -> Int { max(0, min(n, Int((v * CGFloat(n)).rounded()))) }
        return Box(x0: at(r.minX, width), y0: at(r.minY, height), x1: at(r.maxX, width), y1: at(r.maxY, height))
    }
    func share(_ b: Box) -> CGRect { CGRect(x: CGFloat(b.x0) / CGFloat(width), y: CGFloat(b.y0) / CGFloat(height), width: CGFloat(b.x1 - b.x0) / CGFloat(width), height: CGFloat(b.y1 - b.y0) / CGFloat(height)) }
    /// Differs as soon as one pixel of that part does.
    func mark(_ b: Box) -> UInt64 {
        guard !b.isEmpty else { return 0 }
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for y in b.y0..<b.y1 {
            let row = UnsafeRawPointer(pixels + (y * width + b.x0) * 4), n = (b.x1 - b.x0) * 4
            var i = 0
            while i + 8 <= n { h = (h ^ row.loadUnaligned(fromByteOffset: i, as: UInt64.self)) &* 0x9E37_79B9_7F4A_7C15; h ^= h >> 29; i += 8 }
            if i < n { h = (h ^ UInt64(row.loadUnaligned(fromByteOffset: i, as: UInt32.self))) &* 0x9E37_79B9_7F4A_7C15; h ^= h >> 29 }
        }
        return h
    }
    /// The mean brightness of small fields, 16 pixels wide. A digit that counts up changes its field, a pixel that is drawn a shade differently does not.
    func fields(_ b: Box) -> [UInt8] {
        guard !b.isEmpty else { return [] }
        let n = 16; var out: [UInt8] = []; out.reserveCapacity(((b.x1 - b.x0) / n + 1) * ((b.y1 - b.y0) / n + 1))
        for y0 in stride(from: b.y0, to: b.y1, by: n) { for x0 in stride(from: b.x0, to: b.x1, by: n) {
            var sum = 0, count = 0
            for y in stride(from: y0, to: min(y0 + n, b.y1), by: 2) { for x in stride(from: x0, to: min(x0 + n, b.x1), by: 2) { let p = pixels + (y * width + x) * 4; sum += Int(p[0]) + 2 * Int(p[1]) + Int(p[2]); count += 4 } }
            out.append(UInt8(sum / count))
        } }
        return out
    }
    static func differ(_ a: [UInt8], _ b: [UInt8]) -> Bool { a.count != b.count || zip(a, b).contains { abs(Int($0) - Int($1)) > 3 } }
    /// That part alone, as a frame of its own.
    func cut(_ b: Box) -> ReflexFrame {
        guard !b.isEmpty else { return self }; let w = b.x1 - b.x0
        return ReflexFrame(width: w, height: b.y1 - b.y0, shown: shown, arrived: arrived) { d in for y in b.y0..<b.y1 { memcpy(d + (y - b.y0) * w * 4, pixels + (y * width + b.x0) * 4, w * 4) } }
    }
    /// For Apple's text recognition, which runs on this Mac.
    func image(_ b: Box) -> CGImage? {
        guard !b.isEmpty else { return nil }
        let w = b.x1 - b.x0, h = b.y1 - b.y0
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), let d = c.data else { return nil }
        for y in 0..<h { memcpy(d + y * w * 4, pixels + ((b.y0 + y) * width + b.x0) * 4, w * 4) }
        return c.makeImage()
    }
}

/// Colours fall into 32,768 drawers, 5 bits each for red, green and blue. A look at a drawer is all that a pixel costs.
enum Drawer {
    static let count = 32_768
    @inline(__always) static func of(_ p: UnsafePointer<UInt8>) -> Int { Int(p[2] >> 3) << 10 | Int(p[1] >> 3) << 5 | Int(p[0] >> 3) }
    static func rgb(_ d: Int) -> (r: Int, g: Int, b: Int) { ((d >> 10 & 31) << 3 | 4, (d >> 5 & 31) << 3 | 4, (d & 31) << 3 | 4) }
    static func far(_ a: (r: Int, g: Int, b: Int), _ b: (r: Int, g: Int, b: Int)) -> Int { max(abs(a.r - b.r), abs(a.g - b.g), abs(a.b - b.b)) }

    /// What people call it. Pale tints are white or grey, so that warm paper is not a colour.
    static func name(_ c: (r: Int, g: Int, b: Int)) -> ReflexPlan.Name {
        let r = Double(c.r) / 255, g = Double(c.g) / 255, b = Double(c.b) / 255, v = max(r, g, b), d = v - min(r, g, b), s = v == 0 ? 0 : d / v
        if v < 0.2 { return .black }
        if s < 0.2 { return v > 0.85 ? .white : .grey }
        var h = 60 * (v == r ? (g - b) / d : v == g ? 2 + (b - r) / d : 4 + (r - g) / d); if h < 0 { h += 360 }
        switch h {
        case ..<15, 345...: return s < 0.45 && v > 0.8 ? .pink : .red
        case ..<41: return v < 0.62 ? .brown : .orange
        case ..<68: return .yellow
        case ..<165: return .green
        case ..<200: return .cyan
        case ..<257: return .blue
        case ..<292: return .purple
        default: return .pink
        }
    }
    static let names: [ReflexPlan.Name] = (0..<count).map { name(rgb($0)) }
    static func table(_ c: ReflexPlan.Colour) -> [Bool] {
        switch c {
        case .named(let n): return names.map { $0 == n }
        case .exact(let v): return near((Int(v >> 16 & 255), Int(v >> 8 & 255), Int(v & 255)))
        }
    }
    static func near(_ c: (r: Int, g: Int, b: Int), _ within: Int = 28) -> [Bool] { (0..<count).map { far(rgb($0), c) <= within } }
    /// Whatever stands out from the background.
    static func unlike(_ c: (r: Int, g: Int, b: Int), _ by: Int = 40) -> [Bool] { (0..<count).map { far(rgb($0), c) > by } }

    /// The most common colour of a part of the frame, leaving out those near `but`.
    static func main(_ f: ReflexFrame, _ b: ReflexFrame.Box, but: (r: Int, g: Int, b: Int)? = nil) -> (r: Int, g: Int, b: Int)? {
        guard !b.isEmpty else { return nil }
        var n = [Int32](repeating: 0, count: 4096); let step = max(1, min(b.x1 - b.x0, b.y1 - b.y0) / 60)
        for y in stride(from: b.y0, to: b.y1, by: step) { for x in stride(from: b.x0, to: b.x1, by: step) { let p = f.pixels + (y * f.width + x) * 4; n[Int(p[2] >> 4) << 8 | Int(p[1] >> 4) << 4 | Int(p[0] >> 4)] += 1 } }
        func rgb(_ i: Int) -> (r: Int, g: Int, b: Int) { ((i >> 8 & 15) << 4 | 8, (i >> 4 & 15) << 4 | 8, (i & 15) << 4 | 8) }
        guard let i = n.indices.filter({ n[$0] > 0 && (but == nil || far(rgb($0), but!) > 40) }).max(by: { n[$0] < n[$1] }) else { return nil }
        // The true middle of that colour, not of its drawer.
        var r = 0, g = 0, bl = 0, k = 0; let c = rgb(i)
        for y in stride(from: b.y0, to: b.y1, by: step) { for x in stride(from: b.x0, to: b.x1, by: step) { let p = f.pixels + (y * f.width + x) * 4, q = (r: Int(p[2]), g: Int(p[1]), b: Int(p[0])); if far(q, c) <= 12 { r += q.r; g += q.g; bl += q.b; k += 1 } } }
        return k == 0 ? c : (r / k, g / k, bl / k)
    }
}

/// One connected patch of pixels.
struct Blob: Equatable {
    var box: ReflexFrame.Box, count: Int, sumX: Int, sumY: Int
    /// Pixels between the first and the last of each row, so a hole or a word drawn inside does not change the outline.
    var span: Int
    var w: Int { box.x1 - box.x0 }
    var h: Int { box.y1 - box.y0 }
    var shape: ReflexPlan.Shape? {
        let fill = Double(span) / Double(w * h), side = Double(w) / Double(h)
        if fill > 0.88 { return side > 0.8 && side < 1.25 ? .square : .rectangle }
        if fill > 0.7, fill < 0.85, side > 0.85, side < 1.18 { return .circle }
        return fill > 0.4 && fill < 0.62 ? .triangle : nil
    }
    /// Nothing is drawn on it: between its edges every row has one colour. A word in a darker shade of the same colour is found too.
    func isPlain(_ f: ReflexFrame, _ t: [Bool]) -> Bool {
        let c = f.pixels + ((box.y0 + box.y1) / 2 * f.width + (box.x0 + box.x1) / 2) * 4, mid = (Int(c[0]), Int(c[1]), Int(c[2])); var odd = 0
        for y in box.y0..<box.y1 {
            var a = box.x0, b = box.x1 - 1; let row = f.pixels + y * f.width * 4
            while a < b, !t[Drawer.of(row + a * 4)] { a += 1 }
            while b > a, !t[Drawer.of(row + b * 4)] { b -= 1 }
            // The rim is soft and does not count. The first and last rows of a round thing are all rim.
            if y - box.y0 < 2 || box.y1 - y <= 2 || b - a < 8 { continue }
            for x in (a + 3)...(b - 3) { let p = row + x * 4; if abs(Int(p[0]) - mid.0) > 20 || abs(Int(p[1]) - mid.1) > 20 || abs(Int(p[2]) - mid.2) > 20 { odd += 1; if odd > 8 { return false } } }
        }
        return true
    }
    /// Rings around one middle, as on a target: the same from every side. Words run from left to right, so none can look like that, and nothing has to be read on it.
    func isRings(_ f: ReflexFrame) -> Bool { (unlike(f, most: Self.ringNoise) ?? .max) <= Self.ringNoise }
    /// Pixels an evenly drawn ring may be off by, from its edges alone.
    static let ringNoise = 2
    /// How many pixels are not found again when the thing is mirrored or turned by an eighth. Nil when it is no round thing of a usual size. Counts no further than `most`.
    func unlike(_ f: ReflexFrame, most: Int) -> Int? {
        guard w >= 16, h >= 16, abs(w - h) <= 2, w * h <= 40_000 else { return nil }
        let cx = Double(box.x0 + box.x1 - 1) / 2, cy = Double(box.y0 + box.y1 - 1) / 2, r = Double(min(w, h)) / 2 - 1.5, k = 0.5.squareRoot(); var odd = 0
        func off(_ p: UnsafeMutablePointer<UInt8>, _ x: Double, _ y: Double) -> Bool {
            let x = Int((cx + x).rounded()), y = Int((cy + y).rounded())
            // An edge between two pixels is drawn a little differently on every side, so the neighbours count too.
            for c in 0..<3 {
                var lo = 255, hi = 0
                for j in max(0, y - 1)...min(f.height - 1, y + 1) { for i in max(0, x - 1)...min(f.width - 1, x + 1) { let v = Int(f.pixels[(j * f.width + i) * 4 + c]); lo = min(lo, v); hi = max(hi, v) } }
                if Int(p[c]) < lo - 24 || Int(p[c]) > hi + 24 { return true }
            }
            return false
        }
        for y in box.y0..<box.y1 { for x in box.x0..<box.x1 {
            let dx = Double(x) - cx, dy = Double(y) - cy; guard dx * dx + dy * dy < r * r else { continue }
            let p = f.pixels + (y * f.width + x) * 4
            if off(p, -dx, dy) || off(p, dx, -dy) || off(p, dy, dx) || off(p, k * (dx - dy), k * (dx + dy)) { odd += 1; if odd > most { return odd } }
        } }
        return odd
    }
    func fits(_ s: ReflexPlan.Shape) -> Bool { shape == s || s == .rectangle && shape == .square }

    /// Runs of pixels, row by row, joined with those they touch in the row above. One pass over the pixels.
    static func find(_ f: ReflexFrame, _ b: ReflexFrame.Box, _ table: [Bool], least: Int) -> [Blob] {
        guard !b.isEmpty else { return [] }
        struct Run { var y: Int32, x0: Int32, x1: Int32 }
        var runs: [Run] = [], up: [Int32] = []; runs.reserveCapacity(1024); up.reserveCapacity(1024)
        func root(_ i: Int32) -> Int32 { var i = i; while up[Int(i)] != i { up[Int(i)] = up[Int(up[Int(i)])]; i = up[Int(i)] }; return i }
        var before = 0..<0
        table.withUnsafeBufferPointer { t in
            for y in b.y0..<b.y1 {
                var p = UnsafePointer(f.pixels + (y * f.width + b.x0) * 4), x = b.x0, open = -1, at = before.lowerBound
                let first = runs.count
                func close(_ x1: Int) {
                    let n = Int32(runs.count); runs.append(Run(y: Int32(y), x0: Int32(open), x1: Int32(x1))); up.append(n)
                    while at < before.upperBound, Int(runs[at].x1) < open { at += 1 }
                    var j = at
                    while j < before.upperBound, Int(runs[j].x0) <= x1 { let a = root(Int32(j)), c = root(n); if a != c { up[Int(max(a, c))] = min(a, c) }; j += 1 }
                }
                while x < b.x1 {
                    if t[Drawer.of(p)] { if open < 0 { open = x } } else if open >= 0 { close(x); open = -1 }
                    p += 4; x += 1
                }
                if open >= 0 { close(b.x1) }
                before = first..<runs.count
                if runs.count > 200_000 { return }      // noise, not things
            }
        }
        var out: [Int32: Blob] = [:], row: [Int32: (y: Int32, x0: Int32, x1: Int32)] = [:]
        for (i, r) in runs.enumerated() {
            let k = root(Int32(i)), n = Int(r.x1 - r.x0), sx = (Int(r.x0) + Int(r.x1) - 1) * n / 2
            if var o = out[k] {
                o.count += n; o.sumX += sx; o.sumY += Int(r.y) * n
                o.box.x0 = min(o.box.x0, Int(r.x0)); o.box.x1 = max(o.box.x1, Int(r.x1)); o.box.y1 = Int(r.y) + 1
                if var w = row[k], w.y == r.y { o.span += Int(max(w.x1, r.x1) - max(w.x0, min(w.x0, r.x0))) - Int(w.x1 - w.x0); w.x1 = max(w.x1, r.x1); row[k] = w } else { o.span += n; row[k] = (r.y, r.x0, r.x1) }
                out[k] = o
            } else { out[k] = Blob(box: .init(x0: Int(r.x0), y0: Int(r.y), x1: Int(r.x1), y1: Int(r.y) + 1), count: n, sumX: sx, sumY: Int(r.y) * n, span: n); row[k] = (r.y, r.x0, r.x1) }
        }
        return out.values.filter { max($0.w, $0.h) >= least && min($0.w, $0.h) >= 3 }.sorted { $0.count != $1.count ? $0.count > $1.count : ($0.box.y0, $0.box.x0) < ($1.box.y0, $1.box.x0) }
    }
}

// MARK: Perception
/// Something a rule was looking for. Places are shares of the window, so they hold at any scale.
struct Sighting: Equatable {
    /// The same number for as long as it is the same thing.
    var id: Int, box: CGRect, velocity = CGVector.zero, isPlain = false, words: [String] = []
    /// For dodge, catch and steer: the key that leads there, and how many seconds it stays down.
    var key: String?, hold = 0.0
    /// For a thing that has to reach a line: when it does, on the clock of reflexNow.
    var due: Double?
    var at: CGPoint { CGPoint(x: box.midX, y: box.midY) }
    func at(after seconds: Double) -> CGPoint { CGPoint(x: box.midX + velocity.dx * seconds, y: box.midY + velocity.dy * seconds) }
}
/// `blocked`: what must not be there while a rule presses is there now.
struct ReflexSeen { var rules: [[Sighting]], endings: [Bool], blocked: [Bool] = [] }
/// The plan with its areas found on this window.
struct ReflexSetting { let plan: ReflexPlan, areas: [ReflexPlan.Area: CGRect], page: CGRect; func area(_ a: ReflexPlan.Area) -> CGRect { areas[a] ?? page } }

/// Turns frames into sightings. The local one below looks at pixels. A live model can take its place here: the rules, the gate, the limits and the hands stay the same.
protocol Perception: AnyObject, Sendable {
    /// False when frames would leave this Mac. The loop then refuses to run.
    var staysOnThisMac: Bool { get }
    func begin(_ s: ReflexSetting, _ first: ReflexFrame)
    /// Called with the newest frame only, and again with the same one while nothing on the window changes.
    func see(_ f: ReflexFrame) async -> ReflexSeen
    /// That sighting was just acted on.
    func pressed(_ rule: Int, _ s: Sighting)
    /// How many of the last dodges did not move anything.
    func deaf(_ rule: Int) -> Int
    /// The other end of a drag, and the way there round what is in between.
    func partner(_ t: ReflexPlan.Thing?, of s: Sighting, in a: ReflexPlan.Area, _ f: ReflexFrame) -> CGRect?
    func way(from a: CGRect, to b: CGRect, around t: ReflexPlan.Thing?, _ f: ReflexFrame) -> [CGPoint]?
}
extension Perception {
    func partner(_ t: ReflexPlan.Thing?, of s: Sighting, in a: ReflexPlan.Area, _ f: ReflexFrame) -> CGRect? { nil }
    func way(from a: CGRect, to b: CGRect, around t: ReflexPlan.Thing?, _ f: ReflexFrame) -> [CGPoint]? { nil }
}

/// Pixels, colours, connected patches, movement and Apple's text recognition. No model, no network.
final class LocalPerception: Perception, @unchecked Sendable {
    typealias Reader = @Sendable (ReflexFrame, ReflexFrame.Box) async -> [PictureText]?
    let staysOnThisMac = true
    private struct Track { var id: Int, box: CGRect, v = CGVector.zero, seen: Double, born: Double, from: CGPoint, matches = 0, missed = 0 }
    private struct Read { var mark: UInt64, texts: [PictureText] }
    private struct Dodge { var step = 0.0, waiting: (at: Double, from: CGFloat, key: String)?, last: CGFloat = 0, deaf = 0, learned = false, walls: [String: CGFloat] = [:], held = 0.0, taps = false }
    private let read: Reader, lock = NSLock()
    private(set) var set: ReflexSetting!, first: ReflexFrame!, ground: [ReflexPlan.Part: (r: Int, g: Int, b: Int)] = [:]
    private var marked: [Int: MarkedSight] = [:], coming: [String: [Int: Sighting]] = [:], tables: [ReflexPlan.Colour: [Bool]] = [:], standing: [ReflexPlan.Part: [Bool]] = [:]
    private var tracks: [String: [Track]] = [:], next = 1, hit: Set<Int> = [], dodges: [Int: Dodge] = [:], snakes: [Int: SnakeSight] = [:], liked: [ReflexPlan.Area: (c: (r: Int, g: Int, b: Int), table: [Bool])] = [:]
    /// Where the words of a stop condition stood before the start, such as "the page says Finished" in the rules of a game. They count again once they have changed.
    private var old: [Int: [(box: ReflexFrame.Box, mark: UInt64)]] = [:], runs = 0          // under the lock
    private var reads: [ReflexPlan.Part: Read] = [:], reading: Set<ReflexPlan.Part> = []          // under the lock

    init(read: @escaping Reader = LocalPerception.vision) { self.read = read }
    static let vision: Reader = { f, b in
        guard let i = f.image(b) else { return nil }
        // One picture pixel a point here, and the reader makes small print larger by itself.
        return await PictureReader.read(WindowPicture(image: i, frame: CGRect(x: 0, y: 0, width: i.width, height: i.height), window: 0))
    }

    func begin(_ s: ReflexSetting, _ f: ReflexFrame) {
        set = s; first = f; ground = [:]; tables = [:]; standing = [:]; tracks = [:]; dodges = [:]; snakes = [:]; liked = [:]; marked = [:]; coming = [:]; let run = lock.withLock { reads = [:]; old = [:]; runs += 1; return runs }
        for (i, e) in s.plan.endings.enumerated() {
            guard case .text(let want) = e.what else { continue }
            let area = s.area(e.area), read = self.read
            Task.detached(priority: .userInitiated) { [weak self] in
                let there = (await read(f, f.box(area)) ?? []).filter { Self.says($0.label, want) }.map { t in let b = f.box(Self.place(t.box, area)); return (box: b, mark: f.mark(b)) }
                self.map { me in me.lock.withLock { if me.runs == run { me.old[i] = there } } }
            }
        }
        for r in Set((s.plan.rules.map { s.area($0.area) } + s.plan.rules.compactMap(\.unless).map { s.area($0.area) } + s.plan.endings.map { s.area($0.area) } + [s.page]).map(ReflexPlan.Part.init)) { ground[r] = Drawer.main(f, f.box(r.rect)) }
    }
    func see(_ f: ReflexFrame) async -> ReflexSeen {
        ReflexSeen(rules: set.plan.rules.enumerated().map { i, r in look(r.what, set.area(r.area), f, "r\(i)", rule: i) },
                   endings: set.plan.endings.enumerated().map { i, e in
                       let seen = look(e.what, set.area(e.area), f, "s\(i)", rule: nil)
                       guard case .text = e.what else { return !seen.isEmpty }
                       return isNew(seen, i, f)
                   }, blocked: set.plan.rules.enumerated().map { i, r in r.unless.map { !look($0.what, set.area($0.area), f, "u\(i)", rule: nil).isEmpty } ?? false })
    }
    /// Words that were there before the start and have not changed since do not end the run.
    private func isNew(_ seen: [Sighting], _ i: Int, _ f: ReflexFrame) -> Bool {
        lock.withLock {
            guard var before = old[i] else { return false }       // the first frame is still being read
            before.removeAll { f.mark($0.box) != $0.mark }; old[i] = before
            return seen.contains { s in let b = f.box(s.box); return !before.contains { $0.box.x0 < b.x1 && b.x0 < $0.box.x1 && $0.box.y0 < b.y1 && b.y0 < $0.box.y1 } }
        }
    }
    private static func says(_ label: String, _ want: String) -> Bool { " \(fold(label)) ".contains(" \(fold(want)) ") }
    private static func place(_ b: CGRect, _ area: CGRect) -> CGRect { CGRect(x: area.minX + b.minX * area.width, y: area.minY + b.minY * area.height, width: b.width * area.width, height: b.height * area.height) }
    func pressed(_ rule: Int, _ s: Sighting) { marked[rule]?.reset(); if s.key == nil { if hit.count > 500 { hit = [] }; hit.insert(s.id) }; if let k = s.key, var d = dodges[rule] { if s.hold > 0 { d.held = s.hold }; d.waiting = (reflexNow(), d.last, k); dodges[rule] = d } }

    func deaf(_ rule: Int) -> Int { dodges[rule]?.deaf ?? 0 }

    private func look(_ w: ReflexPlan.What, _ area: CGRect, _ f: ReflexFrame, _ name: String, rule: Int?) -> [Sighting] {
        switch w {
        case .thing(let t): let table = table(t, area); return follow(blobs(t, area, f), f, name).filter { !t.moving || isMoving($0, area) }.map { sighting($0, f, table) }
        case .change: return hasChanged(f, f.box(area)) ? [Sighting(id: -1, box: area)] : []
        case .text(let s): return texts(s, area, f, name)
        case .like(let a):
            let from = set.area(a), page = ground[.init(set.page)] ?? (255, 255, 255)
            guard let c = Drawer.main(f, f.box(from), but: page) else { liked[a] = nil; return [] }
            if liked[a].map({ Drawer.far($0.c, c) > 4 }) ?? true { liked[a] = (c, Drawer.near(c)) }
            let out = f.box(from), found = Blob.find(f, f.box(area), liked[a]!.table, least: least(0, area, f)).filter { b in !(b.box.x0 < out.x1 && out.x0 < b.box.x1 && b.box.y0 < out.y1 && out.y0 < b.box.y1) }
            // Another colour asked for is another question, so what was pressed for the last one counts as new.
            return follow(found, f, name + "\(Drawer.name(c))\(c.r >> 5)\(c.g >> 5)\(c.b >> 5)").map { sighting($0, f, liked[a]!.table) }
        case .heard, .order: return []      // the loop asks its ear, and its memory
        case .marked:
            // The colour it is marked with is another one, so whatever stands out counts.
            guard let rule else { return [] }; let any = table(.init(), area)
            return marked[rule, default: MarkedSight()].see(f, Blob.find(f, f.box(area), any, least: least(2.5, area, f)), any, now: reflexNow()).map { [Sighting(id: 5_000_000 + $0.id, box: $0.box)] } ?? []
        case .reaches(let t, let line): return arrivals(t, area, set.area(line), f, name)
        case .gone(let t): return blobs(t, area, f).isEmpty ? [Sighting(id: -2, box: area)] : []
        case .near(let threat, let me):
            guard let rule else { return [] }
            switch set.plan.rules[rule].act {
            case .catching: return meet(rule, threat, me, area, f, name)
            case .key: return leap(threat, me, area, f, name)
            case .steer:
                var s = snakes[rule] ?? SnakeSight(ground: ground[.init(area)] ?? (255, 255, 255)); defer { snakes[rule] = s }
                guard let k = s.key(f, f.box(area), food: table(threat, area), snake: table(me, area)) else { return [] }
                return [Sighting(id: Int(f.shown), box: area, key: k)]
            default: return dodge(rule, threat, me, area, f, name)
            }
        }
    }
    func least(_ percent: Double, _ area: CGRect, _ f: ReflexFrame) -> Int { let b = f.box(area); return max(4, Int(Double(max(b.x1 - b.x0, b.y1 - b.y0)) * (percent > 0 ? percent : 1.2) / 100)) }
    func table(_ t: ReflexPlan.Thing, _ area: CGRect) -> [Bool] {
        if let c = t.colour { if tables[c] == nil { tables[c] = Drawer.table(c) }; return tables[c]! }
        let k = ReflexPlan.Part(area); if standing[k] == nil { standing[k] = Drawer.unlike(ground[k] ?? (255, 255, 255)) }; return standing[k]!
    }
    func blobs(_ t: ReflexPlan.Thing, _ area: CGRect, _ f: ReflexFrame) -> [Blob] {
        Blob.find(f, f.box(area), table(t, area), least: least(t.least, area, f)).filter { b in t.shape.map(b.fits) ?? true }
    }

    // MARK: Movement
    private func sighting(_ t: (Track, Blob), _ f: ReflexFrame, _ table: [Bool]) -> Sighting { Sighting(id: t.0.id, box: t.0.box, velocity: t.0.v, isPlain: t.1.isPlain(f, table) || t.1.isRings(f)) }
    private func isMoving(_ t: (Track, Blob), _ area: CGRect) -> Bool { t.0.matches >= 2 && hypot(t.0.box.midX - t.0.from.x, t.0.box.midY - t.0.from.y) > 0.006 && hypot(t.0.v.dx, t.0.v.dy) > 0.02 * max(area.width, area.height) }
    /// What stood still and is suddenly somewhere else did not move there: the next target came up beside the last one. It gets its own press, and no speed.
    private func isAnother(_ t: Track, _ b: CGRect, _ f: ReflexFrame) -> Bool {
        guard max(abs(b.midX - t.box.midX), abs(b.midY - t.box.midY)) > 0.25 * max(b.width, b.height) else { return false }
        // Frames come only when something in the window changes. What moves is in every one of them.
        return t.matches > 0 ? hypot(t.v.dx, t.v.dy) < 0.05 : f.shown - t.seen > 40 || hit.contains(t.id)
    }
    /// The same patch from frame to frame: the nearest one to where it should be by now. A patch that jumps further than its own size is another one.
    private func follow(_ found: [Blob], _ f: ReflexFrame, _ name: String) -> [(Track, Blob)] {
        var old = tracks[name] ?? [], out: [(Track, Blob)] = []
        for b in found.prefix(40) {
            let box = f.share(b.box), c = CGPoint(x: box.midX, y: box.midY), reach = 0.6 * max(box.width, box.height) + 0.004
            func off(_ t: Track) -> CGFloat { let s = min(0.2, max(0, (f.shown - t.seen) / 1000)); return hypot(t.box.midX + t.v.dx * s - c.x, t.box.midY + t.v.dy * s - c.y) }
            if let i = old.indices.min(by: { off(old[$0]) < off(old[$1]) }), off(old[i]) <= reach, !isAnother(old[i], box, f) {
                var t = old.remove(at: i); let s = (f.shown - t.seen) / 1000
                if s > 0.001 {
                    let v = CGVector(dx: (c.x - t.box.midX) / s, dy: (c.y - t.box.midY) / s), k = t.matches == 0 ? 1 : 0.5
                    t.v = CGVector(dx: t.v.dx * (1 - k) + v.dx * k, dy: t.v.dy * (1 - k) + v.dy * k); t.matches += 1; t.seen = f.shown
                }
                t.box = box; t.missed = 0; out.append((t, b))
            } else { out.append((Track(id: next, box: box, seen: f.shown, born: f.shown, from: c), b)); next += 1 }
        }
        // One frame without it can be a flicker. Two mean that it is gone.
        tracks[name] = out.map(\.0) + old.compactMap { t in var t = t; if t.seen < f.shown { t.missed += 1 }; return t.missed < 2 ? t : nil }
        return out
    }

    // MARK: Change
    /// At least a thirtieth of the points look clearly different from the first frame.
    private func hasChanged(_ f: ReflexFrame, _ b: ReflexFrame.Box) -> Bool {
        guard f.width == first.width, f.height == first.height, !b.isEmpty else { return true }
        let step = max(1, min(b.x1 - b.x0, b.y1 - b.y0) / 80); var n = 0, off = 0
        for y in stride(from: b.y0, to: b.y1, by: step) { for x in stride(from: b.x0, to: b.x1, by: step) {
            let i = (y * f.width + x) * 4, p = f.pixels + i, q = first.pixels + i; n += 1
            if abs(Int(p[0]) - Int(q[0])) > 40 || abs(Int(p[1]) - Int(q[1])) > 40 || abs(Int(p[2]) - Int(q[2])) > 40 { off += 1 }
        } }
        return off * 30 >= n
    }

    // MARK: Text
    static func fold(_ s: String) -> String { AXEyes.fold(s).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") }
    /// Reading takes longer than a frame, so it goes on beside the loop. A text counts only while the pixels it was read from are still the same.
    private func texts(_ want: String, _ area: CGRect, _ f: ReflexFrame, _ name: String) -> [Sighting] {
        let b = f.box(area), k = ReflexPlan.Part(area), mark = f.mark(b), got = lock.withLock { reads[k] }
        if got?.mark != mark, lock.withLock({ reading.insert(k).inserted }) {
            let read = self.read
            Task.detached(priority: .userInitiated) { [weak self] in
                let t = await read(f, b)
                self.map { s in s.lock.withLock { s.reading.remove(k); if let t { s.reads[k] = Read(mark: mark, texts: t) } } }
            }
        }
        guard let got, got.mark == mark else { return [] }
        return got.texts.filter { Self.says($0.label, want) }.map { t in
            let r = Self.place(t.box, area)
            return Sighting(id: Int(truncatingIfNeeded: (Int(r.midX * 200) << 10 | Int(r.midY * 200)) + 1_000_000), box: r, words: [t.label])
        }
    }

    // MARK: Arriving
    /// Things on their way to a line, with the moment their middle is on its middle. A thing that has only just come is followed for a few frames first.
    private func arrivals(_ t: ReflexPlan.Thing, _ area: CGRect, _ line: CGRect, _ f: ReflexFrame, _ name: String) -> [Sighting] {
        let here = follow(blobs(t, area, f), f, name).compactMap { k, _ -> Sighting? in
            let secs = (k.seen - k.born) / 1000; guard k.matches >= 3, secs > 0.04 else { return nil }
            // Over its whole way so far, so that a pixel more or less hardly counts. Near the start the newest speed is as good.
            let v = CGVector(dx: (k.box.midX - k.from.x) / secs, dy: (k.box.midY - k.from.y) / secs), across = abs(v.dx) > abs(v.dy), speed = across ? v.dx : v.dy, gap = across ? line.midX - k.box.midX : line.midY - k.box.midY
            guard abs(speed) > 0.03, gap / speed > -0.05 else { return nil }
            var s = Sighting(id: k.id, box: k.box, velocity: v); s.due = k.seen + gap / speed * 1000; return s
        }
        // At the line it often runs into what is drawn there, or out of the area. What was about to arrive still does.
        let now = reflexNow(), late = (coming[name] ?? [:]).values.filter { k in !here.contains { $0.id == k.id } && k.due! > now - 30 && k.due! < now + 130 }
        let all = here + late; coming[name] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) }); return all.sorted { $0.due! < $1.due! }
    }

    // MARK: Catching and jumping
    /// Which key leads to where the next thing will arrive, a ball that bounces off the sides included. How far a press carries is learned on the way.
    private func meet(_ rule: Int, _ thing: ReflexPlan.Thing, _ me: ReflexPlan.Thing, _ area: CGRect, _ f: ReflexFrame, _ name: String) -> [Sighting] {
        guard case .catching(let back, let forth) = set.plan.rules[rule].act, let mine = follow(Array(blobs(me, area, f).prefix(1)), f, name + "me").first?.0 else { return [] }
        let all = follow(blobs(thing, area, f), f, name + "it").map(\.0), across = ["left", "right"].contains(back), flip = back == "right" || back == "down"
        func side(_ r: CGRect) -> (a: CGFloat, b: CGFloat) { across ? (r.minX, r.maxX) : (r.minY, r.maxY) }
        func way(_ r: CGRect) -> (a: CGFloat, b: CGFloat) { across ? (r.minY, r.maxY) : (r.minX, r.maxX) }
        let s = side(mine.box), w = way(mine.box), here = (s.a + s.b) / 2, wide = s.b - s.a, now = reflexNow(), edge = side(area)
        var d = dodges[rule] ?? Dodge(); defer { d.last = here; dodges[rule] = d }
        if let p = d.waiting {
            let went = abs(here - p.from), still = abs(here - d.last) < 0.0015
            if went > 0.002, still {
                // Held longer and yet no further: it moves once for each press.
                if d.learned, d.held > 0.09, went < d.step * 1.3 { d.taps = true }
                if !d.learned || d.taps { d.step = went; d.learned = true } else { d.step = went * 0.06 / max(0.03, d.held) }
                d.waiting = nil; d.deaf = 0
            } else if now - p.at > 260 + d.held * 1000 { d.waiting = nil; if !d.learned { d.deaf += 1 } } else { return [] }
        }
        var first: (time: Double, at: CGFloat)?
        for t in all {
            let o = side(t.box), g = way(t.box), speed = across ? t.v.dy : t.v.dx, drift = across ? t.v.dx : t.v.dy, half = (o.b - o.a) / 2
            let ahead = g.b <= w.a, gap = ahead ? w.a - g.b : g.a - w.b, comes = ahead ? speed : -speed; guard gap > 0, comes > 0.02 else { continue }
            let time = gap / comes; if let k = first, k.time <= Double(time) { continue }
            // Folded back into the field as often as it meets a side.
            let lo = edge.a + half, span = edge.b - half - lo; guard span > 0 else { continue }
            var x = ((o.a + o.b) / 2 + drift * time - lo).truncatingRemainder(dividingBy: 2 * span); if x < 0 { x += 2 * span }; if x > span { x = 2 * span - x }
            first = (Double(time), lo + x)
        }
        // Not yet: far away a guess of its path is worth little.
        guard let first, first.time < 2.5 else { return [] }
        let to = min(max(first.at, edge.a + wide / 2), edge.b - wide / 2), off = to - here; guard abs(off) > max(wide * 0.22, d.taps ? d.step * 0.55 : 0) else { return [] }
        let hold = d.taps ? 0 : d.learned ? min(0.25, max(0.03, 0.06 * abs(off) / max(0.001, d.step))) : 0.06
        return [Sighting(id: Int(f.shown), box: mine.box, key: (off < 0) != flip ? back : forth, hold: hold)]
    }
    /// Something in this lane is about to arrive: a third of a second before its middle does. That is where the jump is highest in most runners.
    private func leap(_ threat: ReflexPlan.Thing, _ me: ReflexPlan.Thing, _ area: CGRect, _ f: ReflexFrame, _ name: String) -> [Sighting] {
        guard let mine = follow(Array(blobs(me, area, f).prefix(1)), f, name + "me").first?.0.box else { return [] }
        return follow(blobs(threat, area, f), f, name + "it").map(\.0).filter { t in
            let across = abs(t.v.dx) >= abs(t.v.dy), o = t.box, speed = across ? t.v.dx : t.v.dy
            guard t.matches >= 2, abs(speed) > 0.05, across ? o.minY < mine.maxY && o.maxY > mine.minY : o.minX < mine.maxX && o.maxX > mine.minX else { return false }
            let gap = across ? (speed < 0 ? o.minX - mine.maxX : mine.minX - o.maxX) : (speed < 0 ? o.minY - mine.maxY : mine.minY - o.maxY), size = across ? o.width + mine.width : o.height + mine.height
            return gap > 0 && (gap + size / 2) / abs(speed) < 0.33
        }.map { Sighting(id: $0.id, box: $0.box, velocity: $0.v) }
    }

    // MARK: Dodging
    /// Which key leads out of the way, when something is about to arrive. The width of a step is learned from the first one.
    private func dodge(_ rule: Int, _ threat: ReflexPlan.Thing, _ me: ReflexPlan.Thing, _ area: CGRect, _ f: ReflexFrame, _ name: String) -> [Sighting] {
        guard case .dodge(let back, let forth) = set.plan.rules[rule].act, let mine = follow(Array(blobs(me, area, f).prefix(1)), f, name + "me").first?.0 else { return [] }
        let all = follow(blobs(threat, area, f), f, name + "it").map(\.0), across = back == "left" || back == "right", flip = back == "right" || back == "down"
        /// Along the keys, and along the way things come.
        func side(_ r: CGRect) -> (a: CGFloat, b: CGFloat) { across ? (r.minX, r.maxX) : (r.minY, r.maxY) }
        func way(_ r: CGRect) -> (a: CGFloat, b: CGFloat) { across ? (r.minY, r.maxY) : (r.minX, r.maxX) }
        let s = side(mine.box), w = way(mine.box), here = (s.a + s.b) / 2, wide = s.b - s.a, now = reflexNow()
        var d = dodges[rule] ?? Dodge(); defer { d.last = here; dodges[rule] = d }
        if d.step == 0 { d.step = wide * 1.6 }
        if let p = d.waiting {
            let went = abs(here - p.from), still = abs(here - d.last) < 0.002
            if went > 0.4 * wide, still { d.step = went; d.learned = true; d.waiting = nil; d.deaf = 0 }
            // It has moved before, so this is the end of the field on that side.
            else if now - p.at > 260 { d.waiting = nil; if d.learned { d.walls[p.key] = here } else { d.deaf += 1 } } else { return [] }
        }
        /// Seconds until something reaches this row at that place. Things that go away do not count.
        func left(_ x: CGFloat) -> Double {
            all.reduce(Double.infinity) { best, t in
                let o = side(t.box), g = way(t.box); guard o.a < x + wide * 0.6, o.b > x - wide * 0.6 else { return best }
                if g.a < w.b, g.b > w.a { return 0 }
                let speed = across ? t.v.dy : t.v.dx, ahead = g.b <= w.a, gap = ahead ? w.a - g.b : g.a - w.b, comes = ahead ? speed : -speed
                return comes > 0.01 ? min(best, gap / comes) : best
            }
        }
        let stay = left(here); guard stay < 0.9 else { return [] }
        let edge = side(area), middle = (edge.a + edge.b) / 2; var best: (key: String, time: Double, steps: Int, off: Double)?
        for (key, sign) in [(flip ? forth : back, CGFloat(-1)), (flip ? back : forth, 1)] {
            if let w = d.walls[key], abs(w - here) < wide * 0.4 { continue }
            // The free place may be more than one press away. Nothing on the way there may be in this row already.
            for n in 1...4 {
                let x = here + sign * d.step * CGFloat(n), time = min(3, left(x)); guard x - wide * 0.4 > edge.a, x + wide * 0.4 < edge.b, time > 0 else { break }
                let off = Double(abs(x - middle)); guard time > stay else { continue }
                if best.map({ time > $0.time || time == $0.time && (n < $0.steps || n == $0.steps && off < $0.off) }) ?? true { best = (key: key, time: time, steps: n, off: off) }
            }
        }
        return best.map { [Sighting(id: Int(f.shown), box: mine.box, key: $0.key)] } ?? []
    }

    // MARK: The whole look
    /// How much of what no rule looks at is different from the first frame, 0 to 1, and how much of the window that is.
    static func drift(_ f: ReflexFrame, from o: ReflexFrame, outside areas: [CGRect]) -> (changed: Double, outside: Double) {
        guard f.width == o.width, f.height == o.height else { return (1, 1) }
        var n = 0, off = 0, all = 0
        for i in 0..<24 { for j in 0..<32 {
            all += 1; let c = CGPoint(x: (Double(j) + 0.5) / 32, y: (Double(i) + 0.5) / 24)
            if areas.contains(where: { $0.contains(c) }) { continue }
            let k = (Int(c.y * CGFloat(f.height)) * f.width + Int(c.x * CGFloat(f.width))) * 4, p = f.pixels + k, q = o.pixels + k; n += 1
            if abs(Int(p[0]) - Int(q[0])) > 32 || abs(Int(p[1]) - Int(q[1])) > 32 || abs(Int(p[2]) - Int(q[2])) > 32 { off += 1 }
        } }
        return (n == 0 ? 0 : Double(off) / Double(n), Double(n) / Double(all))
    }
    /// The coloured things in a window, largest first.
    static func outline(_ f: ReflexFrame, _ page: CGRect) -> (ground: ReflexPlan.Name, things: [(name: ReflexPlan.Name, blob: Blob)]) {
        let b = f.box(page), g = Drawer.main(f, b).map(Drawer.name) ?? .white, least = max(6, max(b.x1 - b.x0, b.y1 - b.y0) / 50)
        let all = ReflexPlan.Name.allCases.filter { $0 != g }.flatMap { n in Blob.find(f, b, Drawer.names.map { $0 == n }, least: least).prefix(12).map { (name: n, blob: $0) } }
        return (g, Array(all.filter { min($0.blob.w, $0.blob.h) * 3 >= least }.sorted { $0.blob.count > $1.blob.count }.prefix(16)))
    }
}
