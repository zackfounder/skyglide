import AppKit
import GlideKit
@testable import GlideBrain

/// A game on a make-believe page: it draws itself, lists its words as a browser does, and follows clicks and keys. No window, no network.
class FakePage: @unchecked Sendable {
    let app = AppRef(name: "Google Chrome", bundleID: "com.google.Chrome", pid: 9), frame = CGRect(x: 40, y: 60, width: 800, height: 700)
    var words = "", clicks = 0, keysSent = 0, extra: [ScreenElement] = [], hidesNumbers = false
    /// What the page lists, and what it looks like.
    func listed() -> [ScreenElement] { [] }
    func draw(_ c: CGContext) {}
    func clicked(_ p: CGPoint) {}
    func pressed(_ k: String) {}
    func tick() {}

    func snapshot() -> Snapshot { tick(); var s = Snapshot(app: app, window: "Page", elements: listed() + extra, text: words); s.page = words; s.address = "play.example/x"; return s }
    static func color(_ v: UInt32) -> CGColor { CGColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
    func picture() -> GamePicture {
        let w = Int(frame.width), h = Int(frame.height), c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        c.setFillColor(Self.color(0xF7F5F0)); c.fill(CGRect(x: 0, y: 0, width: w, height: h)); c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 1, y: -1); c.translateBy(x: -frame.minX, y: -frame.minY); draw(c)
        return GamePicture(c.makeImage()!, frame: frame)!
    }
    func box(_ c: CGContext, _ r: CGRect, _ v: UInt32, round: CGFloat = 0) { c.setFillColor(Self.color(v)); if round > 0 { c.addPath(CGPath(roundedRect: r, cornerWidth: round, cornerHeight: round, transform: nil)); c.fillPath() } else { c.fill(r) } }
    func text(_ c: CGContext, _ t: String, _ r: CGRect, _ size: CGFloat, _ v: UInt32) {
        let l = CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [.font: NSFont.boldSystemFont(ofSize: size), .foregroundColor: NSColor(cgColor: Self.color(v))!])), b = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds)
        c.textMatrix = CGAffineTransform(scaleX: 1, y: -1); c.textPosition = CGPoint(x: r.midX - b.midX, y: r.midY + b.midY); CTLineDraw(l, c)
    }
    func item(_ id: Int, _ t: String, _ r: CGRect, _ role: String = "text") -> ScreenElement { ScreenElement(id: id, role: role, label: role == "text" ? "" : t, value: role == "text" ? t : nil, isWeb: true, frame: r) }

    func world(french: Bool = false, pictures: Bool = true) -> GamePlayer.World {
        GamePlayer.World(see: { self.snapshot() }, picture: { _ in pictures ? (self.picture(), self.frame) : nil },
                         click: { p, _, s in
                             // The same question the safety gate asks.
                             guard let g = GameScreen(s), g.isMove(p, s) else { return .ended }
                             self.clicks += 1; self.clicked(p); return .ok },
                         key: { k, _ in self.keysSent += 1; self.pressed(k); return .ok }, live: { !Task.isCancelled }, french: french, trace: { t in if ProcessInfo.processInfo.environment["GAME_TRACE"] != nil { print("TRACE", Int(nowMs()) % 1_000_000, self.keysSent, t) } })
    }
    func play(_ kind: GameScreen.Kind, french: Bool = false, pictures: Bool = true, think: Double? = nil) async -> GamePlayer.Result {
        let s = snapshot(); guard let g = GameScreen.all(s).first(where: { $0.kind == kind }) else { return .unread("not known") }
        let p = GamePlayer(g, s, world(french: french, pictures: pictures)); p.think = think; return await p.play()
    }
}
struct Dice: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) } }

class TilePage: FakePage, @unchecked Sendable {
    var b: Twenty48.Board = 0, d = Dice(s: 5), goal = 2048
    /// What real pages do: slides that take time and drop keys meanwhile, a panel at the goal, scrolling, lost keys, boards that are gone for a moment.
    var slide = 0.0, panel = false, scrollEvery = 0, dropEvery = 0, goneEvery = 0, goneFor = 1_500.0, needsClick = false, over: String? = " Game over!", win = " You win!", awayEvery = 0
    private(set) var asks = false, shift: CGFloat = 0, taken = 0, clicksOnPanel = 0, wentOn = false, keysWhileAway = 0
    private var old: Twenty48.Board = 0, slidUntil = 0.0, goneUntil = 0.0, awayUntil = 0.0
    override init() { super.init(); words = "Join the tiles, get to 2048! Score 4 Best 128 HOW TO PLAY: Use your arrow keys to move the tiles."; drop(); drop() }
    /// Rows of high tiles that never go together leave little room, so that a game ends soon by itself.
    func crowd(_ v: [Int]) { b = Twenty48.board(v)! }
    static let crowded = [1024, 512, 1024, 512, 256, 1024, 512, 1024, 1024, 512, 1024, 256, 0, 0, 2, 0]
    func drop() { let e = (0..<16).filter { b >> (4 * $0) & 15 == 0 }; if let i = e.randomElement(using: &d) { b |= (Int.random(in: 0..<10, using: &d) == 0 ? 2 : 1) << (4 * i) } }
    func cell(_ i: Int) -> CGRect { CGRect(x: 200 + CGFloat(i % 4) * 100, y: 200 - shift + CGFloat(i / 4) * 100, width: 88, height: 88) }
    var isOver: Bool { Twenty48.isOver(b) }
    override func snapshot() -> Snapshot { var s = super.snapshot(); if nowMs() < awayUntil { s = Snapshot(app: app, window: "Mail", elements: [item(1, "8", cell(0))], text: "Other"); s.page = "Other"; s.address = "mail.example/x" }; return s }
    override func listed() -> [ScreenElement] {
        let now = nowMs(), sliding = now < slidUntil
        var e = [item(90, "4", CGRect(x: 500, y: 90, width: 12, height: 20)), item(91, "128", CGRect(x: 600, y: 90, width: 30, height: 20)), item(92, "+4", cell(1).insetBy(dx: 30, dy: 30))]
        if asks { e.append(item(93, "Keep going", CGRect(x: 250, y: 420 - shift, width: 110, height: 40), "button")); e.append(item(94, "Try again", CGRect(x: 420, y: 420 - shift, width: 110, height: 40), "button")) }
        guard !hidesNumbers, now > goneUntil else { return e }
        return e + Twenty48.tiles(sliding ? old : b).enumerated().filter { $0.1 > 0 }.map { i, n in let r = cell(i).offsetBy(dx: sliding ? 40 * (1 - min(1, (slidUntil - now) / max(1, slide))) : 0, dy: 0), w = CGFloat("\(n)".count) * 22; return item(i, "\(n)", CGRect(x: r.midX - w / 2, y: r.midY - 20, width: w, height: 40)) }
    }
    override func draw(_ c: CGContext) {
        box(c, cell(0).union(cell(15)).insetBy(dx: -12, dy: -12), 0xBBADA0, round: 6)
        for (i, n) in Twenty48.tiles(b).enumerated() { box(c, cell(i), n == 0 ? 0xCDC1B4 : [0xEEE4DA, 0xEDE0C8, 0xF2B179, 0xF59563, 0xF67C5F, 0xF65E3B, 0xEDCF72, 0xEDCC61, 0xEDC850, 0xEDC53F, 0xEDC22E][min(10, n.trailingZeroBitCount - 1)], round: 4); if n > 0 { text(c, "\(n)", cell(i), 36, 0x776E65) } }
    }
    override func clicked(_ p: CGPoint) { if asks { if CGRect(x: 250, y: 420 - shift, width: 110, height: 40).contains(p) { asks = false; wentOn = true; clicksOnPanel += 1 } } else if cell(0).union(cell(15)).contains(p) { needsClick = false } }
    override func pressed(_ k: String) {
        let now = nowMs(); if now < awayUntil { keysWhileAway += 1; return }
        guard let w = Twenty48.Way.allCases.first(where: { $0.key == k }), !asks, !needsClick, now > slidUntil, now > goneUntil else { return }
        taken += 1; if dropEvery > 0, taken % dropEvery == 0 { return }
        if scrollEvery > 0, taken % scrollEvery == 0 { shift = shift > 0 ? 0 : 130 }
        if goneEvery > 0, taken % goneEvery == 0 { goneUntil = now + goneFor }
        if awayEvery > 0, taken % awayEvery == 0 { awayUntil = now + 900 }
        let n = Twenty48.move(b, w); guard n != b else { return }; old = b; b = n; drop(); slidUntil = now + slide
        if !wentOn, Twenty48.tiles(b).max()! >= goal { if !words.contains(win) { words += win }; if panel { asks = true } }
        else if isOver, let over { words += over }
    }
}

/// A 2048 that is only a drawing: the page names no tile. Tiles slide, tiles that come together swell for a moment, new ones grow, and a layer covers the board at the end.
class DrawnTiles: FakePage, @unchecked Sendable {
    struct Style { let name: String, page: UInt32, board: UInt32, free: UInt32, tiles: [UInt32], dark: UInt32, light: UInt32, font: String, side: CGFloat, gap: CGFloat, round: CGFloat; var shaded = false }
    static let styles = [
        Style(name: "sand", page: 0xFBF8EF, board: 0xB8AC9E, free: 0xCBBFB2, tiles: [0xEDE3D8, 0xECDFC6, 0xF0AF76, 0xF3935F, 0xF4795C, 0xF45C38, 0xEBCD70, 0xEBCA5E, 0xEBC64E, 0xEBC33D, 0xEBC02C, 0x3C3A32, 0x2A2823], dark: 0x746C63, light: 0xF9F6F2, font: "Optima-ExtraBlack", side: 106, gap: 14, round: 5),
        Style(name: "night", page: 0x14161C, board: 0x22262F, free: 0x2D323D, tiles: [0x3C4252, 0x475072, 0x3F6FA8, 0x2F8FB8, 0x2AA59A, 0x35B06A, 0x8CB83C, 0xD2A63A, 0xE0823C, 0xDE5B4B, 0xC64A8A, 0x8D55D8, 0xECE8F8], dark: 0x1A1C22, light: 0xF2F4FA, font: "GillSans-Bold", side: 84, gap: 9, round: 12),
        Style(name: "pastel", page: 0xFFFFFF, board: 0xE4E7F2, free: 0xF4F5FA, tiles: [0xD9E4FF, 0xC4D4FF, 0xBFEBDD, 0x9FE0C8, 0xFFE3B0, 0xFFCF85, 0xFFC0B5, 0xFF9F92, 0xE8B5F0, 0xD48BE4, 0xA875DD, 0x6B48B8, 0x2E2060], dark: 0x3A3F5C, light: 0xFFFFFF, font: "TrebuchetMS-Bold", side: 66, gap: 7, round: 9),
        Style(name: "round", page: 0xEFEFEF, board: 0x6E6259, free: 0x857A70, tiles: [0xF5EEE6, 0xF2E2C2, 0xEDB07A, 0xEF9560, 0xF07A58, 0xE95F3C, 0xE8C968, 0xE3BE4C, 0xDDB336, 0x9BC04A, 0x58A85C, 0x2F7F8F, 0x1C1C24], dark: 0x6A6058, light: 0xFFFFFF, font: "Chalkboard-Bold", side: 124, gap: 10, round: 16),
        // High tiles change from top to bottom and have a light rim, as on the real page.
        Style(name: "shaded", page: 0xFAF7F0, board: 0x9A8879, free: 0xBCAC96, tiles: [0xEDE4DA, 0xE9D8B6, 0xF0AF76, 0xF3935F, 0xF4795C, 0xF45C38, 0xF0D070, 0xF0CE60, 0xF0CA50, 0xF0C640, 0xF0C030, 0x40403A, 0x282824], dark: 0x73634F, light: 0xFFFFFF, font: "GillSans-Bold", side: 100, gap: 12, round: 10, shaded: true),
    ]
    var b: Twenty48.Board = 0, d: Dice, style: Style, slide = 110.0, swell = 110.0, lag = 0.0, overText: String? = " Game over", points = 0, moved = 0, popup = false, coverAt = 0, covered = false, scrollAt = 0, shift: CGFloat = 0, dropEvery = 0, taken = 0, shrinks = false, rules = "", namesEnd = false
    /// Another page that has come in front of the game, such as the next one the user asked for.
    var other: (window: String, address: String, words: String, elements: [ScreenElement])?
    /// What the tests count: keys that came while the tiles were moving, moves made, and boards that the player took for something else.
    private(set) var early = 0, wrong = 0
    private var from: [(n: Int, a: Int, b: Int)] = [], fresh = -1, joined: Set<Int> = [], began = -1e9
    init(_ style: Int = 0, seed: UInt64) { self.style = Self.styles[style % Self.styles.count]; d = Dice(s: seed); super.init(); drop(); drop(); fresh = -1; write() }
    func write() { words = "2048\nScore\n\(points)\nBest\n9000\nN or R New Game\nUndo\n2 left\nJoin the tiles. A film about cooking. Advertisement" + rules + (isOver && nowMs() - began > slide ? overText ?? "" : "") }
    var isOver: Bool { Twenty48.isOver(b) }
    var best: Int { Twenty48.tiles(b).max()! }
    private func drop() { let e = (0..<16).filter { b >> (4 * $0) & 15 == 0 }; if let i = e.randomElement(using: &d) { b |= (Int.random(in: 0..<10, using: &d) == 0 ? 2 : 1) << (4 * i); fresh = i } }
    func restart() { b = 0; points = 0; drop(); drop(); fresh = -1; began = -1e9; write() }
    func cell(_ i: Int) -> CGRect { if shrinks, isOver, nowMs() - began > slide + swell + 300 { let s = style.side * 0.92, p = s + 6; return CGRect(x: 160 + CGFloat(i % 4) * p, y: 175 + CGFloat(i / 4) * p, width: s, height: s) }; let p = style.side + style.gap; return CGRect(x: 130.5 + CGFloat(i % 4) * p, y: 150.25 - shift + CGFloat(i / 4) * p, width: style.side, height: style.side) }
    var board: CGRect { cell(0).union(cell(15)).insetBy(dx: -style.gap, dy: -style.gap) }
    override func snapshot() -> Snapshot {
        if let o = other { var s = Snapshot(app: app, window: o.window, elements: o.elements, text: o.words); s.page = o.words; s.address = o.address; return s }
        write(); return super.snapshot()
    }
    override func listed() -> [ScreenElement] {
        [item(1, "2048", CGRect(x: 120, y: 70, width: 90, height: 30)), item(2, "\(points)", CGRect(x: 420, y: 70, width: 40, height: 20)), item(3, "9000", CGRect(x: 500, y: 70, width: 40, height: 20)), item(4, "N or R New Game", CGRect(x: 420, y: 100, width: 120, height: 30), "button"), item(5, "Undo", CGRect(x: 640, y: 300, width: 60, height: 30), "button")]
            + (popup ? [item(7, "Close tutorial", CGRect(x: 340, y: 300, width: 90, height: 36), "button")] : []) + (covered ? [item(77, "Close advert", CGRect(x: 660, y: 80, width: 40, height: 40), "button")] : []) + (namesEnd && isOver ? [item(9, "Game over!", CGRect(x: board.midX - 80, y: board.midY - 60, width: 160, height: 50))] : [])
    }
    private func tile(_ c: CGContext, _ n: Int, _ r: CGRect, _ k: CGFloat = 1) {
        let q = r.insetBy(dx: r.width * (1 - k) / 2, dy: r.height * (1 - k) / 2), v = style.tiles[min(style.tiles.count, n.trailingZeroBitCount) - 1], t = "\(n)", ink = [style.dark, style.light].max { abs(GamePicture.light($0) - GamePicture.light(v)) < abs(GamePicture.light($1) - GamePicture.light(v)) }!
        if style.shaded, n >= 8 {
            let by: UInt32 = n >= 128 ? 34 : 14, low = (v >> 16 & 255) << 16 | ((v >> 8 & 255) - min(v >> 8 & 255, by / 4)) << 8 | ((v & 255) - min(v & 255, by))
            c.saveGState(); c.addPath(CGPath(roundedRect: q, cornerWidth: style.round * k, cornerHeight: style.round * k, transform: nil)); c.clip()
            c.drawLinearGradient(CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [Self.color(v), Self.color(low)] as CFArray, locations: [0, 1])!, start: CGPoint(x: q.midX, y: q.minY), end: CGPoint(x: q.midX, y: q.maxY), options: [])
            c.setStrokeColor(Self.color(0xFFF2C0).copy(alpha: 0.7)!); c.setLineWidth(3); c.addPath(CGPath(roundedRect: q, cornerWidth: style.round * k, cornerHeight: style.round * k, transform: nil)); c.strokePath(); c.restoreGState()
        } else { box(c, q, v, round: style.round * k) }
        write(c, t, q, q.width * [0.5, 0.5, 0.46, 0.38, 0.32, 0.27][min(5, t.count)], ink)
    }
    private func write(_ c: CGContext, _ t: String, _ r: CGRect, _ size: CGFloat, _ v: UInt32) {
        guard size > 3 else { return }; let l = CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [.font: NSFont(name: style.font, size: size) ?? .boldSystemFont(ofSize: size), .foregroundColor: NSColor(cgColor: Self.color(v))!])), b = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds)
        c.textMatrix = CGAffineTransform(scaleX: 1, y: -1); c.textPosition = CGPoint(x: r.midX - b.midX, y: r.midY + b.midY); CTLineDraw(l, c)
    }
    override func draw(_ c: CGContext) {
        box(c, frame, style.page); box(c, board, style.board, round: style.round); for i in 0..<16 { box(c, cell(i), style.free, round: style.round) }
        let t = nowMs() - began
        if t < slide {
            let k = CGFloat(t / slide); for m in from { let a = cell(m.a), z = cell(m.b); tile(c, m.n, a.offsetBy(dx: (z.minX - a.minX) * k, dy: (z.minY - a.minY) * k)) }
        } else {
            let k = CGFloat(min(1, (t - slide) / max(1, swell)))
            for (i, n) in Twenty48.tiles(b).enumerated() where n > 0 { tile(c, n, cell(i), i == fresh ? k : joined.contains(i) ? 1 + 0.14 * sin(.pi * k) : 1) }
            if isOver, !shrinks, t > slide + swell { let a = CGFloat(min(1, (t - slide - swell) / 400)); c.setFillColor(Self.color(style.page).copy(alpha: 0.62 * a)!); c.fill(board); if a > 0.3 { write(c, "Game over!", CGRect(x: board.minX, y: board.midY - 60, width: board.width, height: 60), 46, style.dark); box(c, CGRect(x: board.midX - 60, y: board.midY + 24, width: 120, height: 40), 0x8F7A66, round: 4) } }
        }
        if popup || covered { box(c, CGRect(x: 230, y: 180, width: 320, height: 220), 0xFFFFFF, round: 10); write(c, "How to play", CGRect(x: 230, y: 200, width: 320, height: 40), 26, 0x222222) }
        for k in 0..<12 { box(c, CGRect(x: 690, y: 380 + CGFloat(k) * 22, width: 130, height: 20), UInt32((k * 40 + Int(nowMs() / 200) * 9) % 255) << 8 | 0x600040) }      // an advert that moves
    }
    override func clicked(_ p: CGPoint) {}
    override func pressed(_ k: String) {
        let now = nowMs(); if now - began < slide + swell { early += 1; if now - began < slide { return } }
        guard !popup, !covered, let w = Twenty48.Way.allCases.first(where: { $0.key == k }) else { return }
        taken += 1; if dropEvery > 0, taken % dropEvery == 0 { return }
        let n = Twenty48.move(b, w); guard n != b else { return }
        points += Twenty48.gain(b, w); travel(w); b = n; drop(); moved += 1; began = now
        if coverAt > 0, moved == coverAt { covered = true }; if scrollAt > 0, moved % scrollAt == 0 { shift = shift > 0 ? 0 : 47 }
    }
    /// Where every tile goes in this slide.
    private func travel(_ w: Twenty48.Way) {
        let v = Twenty48.tiles(b); from = []; joined = []
        for k in 0..<4 {
            var line = (0..<4).map { w == .left || w == .right ? k * 4 + $0 : $0 * 4 + k }; if w == .right || w == .down { line.reverse() }
            var at = -1, last = 0; for i in line where v[i] > 0 { if v[i] == last { last = 0; joined.insert(line[at]) } else { at += 1; last = v[i] }; from.append((v[i], i, line[at])) }
        }
    }
    func check(_ x: Twenty48.Board) { if x != b { wrong += 1; if ProcessInfo.processInfo.environment["GAME_TRACE"] != nil { print("WRONG", Twenty48.tiles(x), Twenty48.tiles(b)) } } }
    /// With the time that a look and a picture take on a real Mac, about.
    func run(goal: Int? = nil, think: Double? = nil, look: Double = 25) async -> (GamePlayer.Result, GamePlayer) {
        let s = snapshot(); var x = world(); let see = x.see, picture = x.picture; x.see = { try? await Task.sleep(nanoseconds: UInt64(look * 1_000_000)); return await see() }; x.picture = { try? await Task.sleep(nanoseconds: UInt64(look * 1_000_000)); return await picture($0) }
        let p = GamePlayer(GameScreen.all(s, named: "play 2048").first { $0.kind == .tiles }!, s, x, goal: goal); p.think = think; p.onBoard = { [weak self] in self?.check($0) }; return (await p.play(), p)
    }
}

final class WordPage: FakePage, @unchecked Sendable {
    var word: String, rows: [(String, [WordGuess.Mark])] = [], now = "", named = true, refuses: Set<String> = [], n: Int
    init(_ w: String, named: Bool = true) { word = w; n = w.count; super.init(); self.named = named; words = "Guess the word in 6 tries" }
    private static let lines = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
    var keys: [(String, CGRect)] {
        var out: [(String, CGRect)] = []
        for (y, l) in Self.lines.enumerated() { for (x, c) in l.enumerated() { out.append((String(c), CGRect(x: 160 + CGFloat(y) * 24 + CGFloat(x) * 48, y: 560 + CGFloat(y) * 56, width: 43, height: 50))) } }
        return out + [("enter", CGRect(x: 90, y: 672, width: 90, height: 50)), ("backspace", CGRect(x: 560, y: 672, width: 90, height: 50))]
    }
    func cell(_ r: Int, _ c: Int) -> CGRect { CGRect(x: 250 + CGFloat(c) * 66, y: 110 + CGFloat(r) * 66, width: 60, height: 60) }
    override func listed() -> [ScreenElement] {
        var e = keys.enumerated().map { item(100 + $0, $1.0, $1.1, "button") }
        for r in 0..<6 { let w = r < rows.count ? rows[r].0 : r == rows.count ? now : ""
            for (i, c) in w.enumerated() { let m = r < rows.count && named ? ", " + ["absent", "present in another position", "correct"][rows[r].1[i].rawValue] : ""; e.append(item(200 + r * 10 + i, "\(c.uppercased())\(m)", named ? cell(r, i) : cell(r, i).insetBy(dx: 18, dy: 12))) } }
        return e
    }
    override func draw(_ c: CGContext) {
        for r in 0..<6 { for i in 0..<n {
            let q = cell(r, i); if r < rows.count { box(c, q, [0x787C7E, 0xC9B458, 0x6AAA64][rows[r].1[i].rawValue]); text(c, rows[r].0.map { $0.uppercased() }[i], q, 32, 0xFFFFFF) }
            else { box(c, q, 0xD3D6DA); box(c, q.insetBy(dx: 2, dy: 2), 0xFFFFFF); if r == rows.count, i < now.count { text(c, now.map { $0.uppercased() }[i], q, 32, 0x1A1A1B) } }
        } }
        for (k, r) in keys { box(c, r, 0xD3D6DA, round: 4); text(c, k.count == 1 ? k.uppercased() : k, r, 14, 0x1A1A1B) }
    }
    override func clicked(_ p: CGPoint) {
        guard let k = keys.first(where: { $0.1.contains(p) })?.0 else { return }
        if k == "backspace" { now = String(now.dropLast()) } else if k != "enter" { if now.count < n { now += k } }
        else if now.count == n, !refuses.contains(now), rows.count < 6 { let m = WordGuess.marks(Array(now.utf8), for: Array(word.utf8)); rows.append((now, (0..<n).map { WordGuess.Mark(rawValue: m / [1, 3, 9, 27, 81, 243, 729][$0] % 3)! })); if now == word { words += " Congratulations" }; now = "" }
    }
}

final class SudokuPage: FakePage, @unchecked Sendable {
    var v: [Int], chosen = -1, takesKeys = true, given: [Int]
    init(_ p: String) { v = p.map { $0.wholeNumberValue ?? 0 }; given = v; super.init(); words = "Sudoku. Fill every row, column and box with 1 to 9" }
    func cell(_ i: Int) -> CGRect { CGRect(x: 150 + CGFloat(i % 9) * 46 + CGFloat(i % 9 / 3) * 2, y: 120 + CGFloat(i / 9) * 46 + CGFloat(i / 27) * 2, width: 45, height: 45) }
    func pad(_ n: Int) -> CGRect { CGRect(x: 100 + CGFloat(n) * 50, y: 600, width: 44, height: 44) }
    override func listed() -> [ScreenElement] { v.enumerated().filter { $0.1 > 0 }.map { item($0, "\($1)", cell($0).insetBy(dx: 14, dy: 10)) } + (1...9).map { item(100 + $0, "\($0)", pad($0), "button") } }
    override func draw(_ c: CGContext) { box(c, CGRect(x: 148, y: 118, width: 422, height: 422), 0x333333); for i in 0..<81 { box(c, cell(i), i == chosen ? 0xBBDEFB : 0xFFFFFF); if v[i] > 0 { text(c, "\(v[i])", cell(i), 26, 0x222222) } } }
    override func clicked(_ p: CGPoint) { if let i = (0..<81).first(where: { cell($0).contains(p) }) { chosen = i } else if let n = (1...9).first(where: { pad($0).contains(p) }), chosen >= 0, given[chosen] == 0 { v[chosen] = n } }
    override func pressed(_ k: String) { if takesKeys, let n = Int(k), chosen >= 0, given[chosen] == 0 { v[chosen] = n } }
}

final class MinePage: FakePage, @unchecked Sendable {
    let wide: Int, high: Int, m: Int, two: Bool; var mine: Set<Int> = [], open: Set<Int> = [], d: Dice, lost = false
    init(_ w: Int, _ h: Int, _ m: Int, seed: UInt64, two: Bool = false) { wide = w; high = h; self.m = m; self.two = two; d = Dice(s: seed); super.init(); words = "Minesweeper. \(m) mines. Click to reveal, right click to flag" }
    var all: Mines { Mines(wide: wide, high: high, mines: m) }
    func cell(_ i: Int) -> CGRect { let k: CGFloat = 32; return CGRect(x: 80 + CGFloat(i % wide) * k, y: 120 + CGFloat(i / wide) * k, width: k, height: k) }
    override func draw(_ c: CGContext) {
        for i in 0..<wide * high {
            let r = cell(i), odd = (i % wide + i / wide) % 2 == 1
            if open.contains(i) {
                box(c, r, two ? odd ? 0xD7B899 : 0xE5C29F : 0x9A9A9A); if !two { box(c, r.insetBy(dx: 1, dy: 1), 0xE4E4E4) }
                if mine.contains(i) { box(c, r.insetBy(dx: 8, dy: 8), 0x111111, round: 8) } else { let n = all.around(i).filter(mine.contains).count; if n > 0 { text(c, "\(n)", r, 20, [0, 0x1976D2, 0x388E3C, 0xD32F2F, 0x7B1FA2, 0xFF8F00, 0x0097A7, 0x424242, 0x9E9E9E][n]) } }
            } else if two { box(c, r, odd ? 0xA2D149 : 0xAAD751) } else { box(c, r, 0x777777); box(c, r.insetBy(dx: 1, dy: 1), 0xBDBDBD) }
        }
    }
    override func clicked(_ p: CGPoint) {
        guard !lost, let i = (0..<wide * high).first(where: { cell($0).contains(p) }) else { return }
        if mine.isEmpty { mine = Set((0..<wide * high).filter { $0 != i }.shuffled(using: &d).prefix(m)) }
        if mine.contains(i) { open.insert(i); lost = true; words += " Game over"; return }
        var line = [i]; while let c = line.popLast() { guard open.insert(c).inserted else { continue }; let a = all.around(c); if a.filter(mine.contains).isEmpty { line += a.filter { !open.contains($0) } } }
        if open.count == wide * high - m { words += " You win!" }
    }
}

final class PairPage: FakePage, @unchecked Sendable {
    var deck: [Int], up: [Int] = [], gone: Set<Int> = [], shutAt = 0.0
    init(_ n: Int, seed: UInt64) { var d = Dice(s: seed); deck = (0..<n).map { $0 / 2 }.shuffled(using: &d); super.init(); words = "Memory game. Flip two cards and find all the matching pairs" }
    func cell(_ i: Int) -> CGRect { CGRect(x: 160 + CGFloat(i % 4) * 110, y: 120 + CGFloat(i / 4) * 110, width: 100, height: 100) }
    override func tick() { if shutAt > 0, nowMs() > shutAt { shutAt = 0; up = [] } }
    override func draw(_ c: CGContext) {
        for i in deck.indices { let r = cell(i); if up.contains(i) || gone.contains(i) { box(c, r, 0xFFFFFF, round: 8); let k = deck[i]; box(c, r.insetBy(dx: 20 + CGFloat(k % 3) * 6, dy: 20), [0xE53935, 0x1E88E5, 0x43A047, 0xFDD835][k % 4], round: k % 2 == 0 ? 20 : 1) } else { box(c, r, 0x3F51B5, round: 8) } }
    }
    override func clicked(_ p: CGPoint) {
        guard up.count < 2, let i = deck.indices.first(where: { cell($0).contains(p) }), !up.contains(i), !gone.contains(i) else { return }
        up.append(i); if up.count == 2 { if deck[up[0]] == deck[up[1]] { gone.formUnion(up); up = [] ; if gone.count == deck.count { words += " Well done" } } else { shutAt = nowMs() + 300 } }
    }
}

final class RowPage: FakePage, @unchecked Sendable {
    let wide: Int, high: Int, lines: Bool; var v: [Int], d: Dice, answerAt = 0.0, over = false
    init(_ w: Int, _ h: Int, seed: UInt64, lines: Bool = false) {
        wide = w; high = h; self.lines = lines; v = [Int](repeating: 0, count: w * h); d = Dice(s: seed); super.init()
        words = w == 3 ? "Tic tac toe. You play against the computer. Three in a row wins" : "Connect four. Play against the computer"
    }
    func cell(_ i: Int) -> CGRect { let k: CGFloat = wide == 3 ? 120 : 70; return CGRect(x: 150 + CGFloat(i % wide) * k, y: 130 + CGFloat(i / wide) * k, width: k, height: k) }
    override func draw(_ c: CGContext) {
        if wide == 3 {
            let f = cell(0).union(cell(8)); if lines { for k in 1...2 { box(c, CGRect(x: f.minX + CGFloat(k) * 120 - 3, y: f.minY, width: 6, height: 360), 0x222222); box(c, CGRect(x: f.minX, y: f.minY + CGFloat(k) * 120 - 3, width: 360, height: 6), 0x222222) } }
            for i in 0..<9 { let r = cell(i).insetBy(dx: 5, dy: 5); if !lines { box(c, r, 0xDDE6ED) }; if v[i] != 0 { c.setStrokeColor(Self.color(v[i] == 1 ? 0xC62828 : 0x1565C0)); c.setLineWidth(9); let q = r.insetBy(dx: 26, dy: 26); if v[i] == 1 { c.move(to: q.origin); c.addLine(to: CGPoint(x: q.maxX, y: q.maxY)); c.move(to: CGPoint(x: q.maxX, y: q.minY)); c.addLine(to: CGPoint(x: q.minX, y: q.maxY)) } else { c.addEllipse(in: q) }; c.strokePath() } }
        } else { box(c, cell(0).union(cell(41)), 0x1565C0); for i in 0..<42 { box(c, cell(i).insetBy(dx: 7, dy: 7), [0xF7F5F0, 0xE53935, 0xFDD835][v[i]], round: 28) } }
    }
    private func won() -> Bool { let s = v.map { $0 == 0 ? 0 : $0 == 1 ? 1 : -1 }; if wide == 3 { return TicTacToe.winner(s) != 0 }; for k in 1...2 { var m: UInt64 = 0; for i in 0..<42 where v[i] == k { m |= 1 << UInt64(i % 7 * 7 + 5 - i / 7) }; if ConnectFour.Board.four(m) { return true } }; return false }
    private func put(_ i: Int, _ k: Int) { let to = wide == 3 ? i : stride(from: 35 + i % 7, through: 0, by: -7).first { v[$0] == 0 } ?? -1; if to >= 0, v[to] == 0 { v[to] = k }; over = won() || !v.contains(0) }
    override func clicked(_ p: CGPoint) { guard !over, answerAt == 0, let i = v.indices.first(where: { cell($0).contains(p) }), v[i] == 0 else { return }; put(i, 1); if !over { answerAt = nowMs() + 120 } }
    override func tick() { if answerAt > 0, nowMs() > answerAt { answerAt = 0; let f = wide == 3 ? v.indices.filter { v[$0] == 0 } : (0..<7).filter { v[$0] == 0 }; put(f.randomElement(using: &d)!, 2) } }
}
