import CoreGraphics
import Foundation
import GlideKit

/// Plays a small game on a web page by itself, with no AI call. It reads the board from the page's words or from a picture of it, asks a solver, and moves.
/// Everything it does goes through the closures, and with them through the safety gate.
final class GamePlayer {
    enum Move { case ok, missed, ended }
    enum Result: Equatable { case over(String), unread(String), stopped }
    struct World {
        var see: () async -> Snapshot?, picture: (Snapshot) async -> (picture: GamePicture, page: CGRect)?
        /// The snapshot carries the board that the move belongs to.
        var click: (CGPoint, String, Snapshot) async -> Move, key: (String, Snapshot) async -> Move
        /// Writes a word into the field with that number and enters it.
        var write: ((Int, String, Snapshot) async -> Move)?
        var live: () -> Bool, french = false, trace: (String) -> Void = { _ in }
    }
    let w: World; var game: GameScreen
    private(set) var moves = 0      // that the board answered, for 2048
    private(set) var s: Snapshot, before: [Int], shot: GamePicture?, page = CGRect.null
    /// For 2048: the tile the user wants to reach, if they named one.
    let goal: Int?
    /// Seconds for each move. With 0 it always looks two moves ahead, so that the same page gives the same game on every Mac.
    var think: Double?
    /// For 2048: points made, whether all of them were seen, and pictures of the board that could not be right and were taken again.
    private(set) var points = 0, counted = false, rejected = 0, corrected = 0
    /// The page showed a game that had already ended, before any move.
    private(set) var isStale = false
    /// Whether a few moves may show where the tiles stand, when nothing else does, and whether they were made. Once in a job is enough.
    var mayTry = true; private(set) var tried = false
    /// Every board that a move is chosen for. For the tests, which know the truth.
    var onBoard: ((Twenty48.Board) -> Void)?
    /// The same game taken up again after something was cleared away: its moves and points go on.
    private let past: GamePlayer?
    private var eye = TileReader()
    private var last: (board: Twenty48.Board, want: Twenty48.Board, gain: Int)?
    init(_ g: GameScreen, _ s: Snapshot, _ w: World, goal: Int? = nil, after: GamePlayer? = nil) { game = g; self.s = s; self.w = w; self.goal = goal; past = after?.moves ?? 0 > 0 ? after : nil; before = GameScreen.ends(s) }
    /// The tile named in "until you reach 512". Not the 2048 in "play 2048".
    static func goal(_ said: String) -> Int? {
        let t = said.lowercased().replacingOccurrences(of: "(?<=\\d)[ ,.\u{00A0}\u{202F}](?=\\d{3}\\b)", with: "", options: .regularExpression)
        let p = "\\b(?:reach(?:es)?|hit|get to|get|gets|make|have|see|until|till|up to|jusqu['’](?:à|a|au)|atteindre|atteigne[sz]?|atteins|atteint|atteigniez|avoir|aies|ayez|obtenir|obtiennes|faire|fasses) (?:(?:to|the|a|an|at least|la|le|une?|au moins|tile|tuile|of|de|number|reach|get|see) ){0,4}(\\d{1,6})\\b(?! (?:moves?|points?|times|minutes?|seconds?|coups|fois|secondes))"
        guard let r = try? NSRegularExpression(pattern: p) else { return nil }
        return r.matches(in: t, range: NSRange(t.startIndex..., in: t)).compactMap { Range($0.range(at: 1), in: t).flatMap { Int(t[$0]) } }.last { $0 >= 8 && $0 <= 65_536 && $0 & ($0 - 1) == 0 }
    }

    func play() async -> Result {
        switch game.kind {
        case .tiles: return await tiles()
        case .letters: return await letters()
        case .spelled: return await spelled()
        case .written: return await written()
        case .sudoku: return await sudoku()
        case .mines: return await mines()
        case .pairs: return await pairs()
        case .tictactoe: return await line(3, 3)
        case .four: return await line(7, 6)
        }
    }

    // MARK: Looking
    func say(_ en: String, _ fr: String) -> String { w.french ? fr : en }
    func nap(_ ms: Double) async { try? await Task.sleep(nanoseconds: UInt64(ms * 1_000_000)) }
    @discardableResult func look() async -> Bool { guard let n = await w.see() else { return false }; s = n; return true }
    func photo() async -> Bool { guard let p = await w.picture(s) else { return false }; shot = p.picture; page = p.page; return true }
    /// Looks again until it holds, or the time is over.
    func wait(_ ms: Double, every: Double = 30, pictures: Bool = false, _ done: () -> Bool) async -> Bool {
        let end = nowMs() + ms
        while w.live() { if await look() { var ok = true; if pictures { ok = await photo() }; if ok, done() { return true } }; if nowMs() > end { return false }; await nap(every) }
        return false
    }
    /// What kind of ending the page names now that it did not name at the start: 0 won, 1 lost, 2 even.
    var end: Int? { let n = GameScreen.ends(s); return (0..<3).first { n[$0] > before[$0] } }
    private func click(_ i: Int, _ l: Lattice) async -> Move { await press(l.middle(i), "\(i % l.columns + 1), \(i / l.columns + 1)") }
    func press(_ p: CGPoint, _ name: String) async -> Move {
        for _ in 0..<3 { switch await w.click(p, name, marked()) { case .ok: return .ok; case .ended: return .ended; case .missed: await nap(400); await look() } }
        return .missed
    }
    private func marked() -> Snapshot { game.lattice.map { GameScreen.marked(s, GameScreen.mark(game.kind.rawValue, $0)) } ?? s }
    func stop(_ m: Move, _ why: String) -> Result { m == .ended || !w.live() ? .stopped : .unread(why) }

    /// Words and numbers that stand in the cells of a board.
    private func words(_ l: Lattice) -> [Int: [String]] {
        var out: [Int: [String]] = [:]
        for e in s.elements where e.isWeb || e.isFromPicture { if let f = e.frame, f.width < l.dx * 1.3, f.height < l.dy * 1.3, let i = l.index(CGPoint(x: f.midX, y: f.midY)) { let t = (e.said.isEmpty ? e.value ?? "" : e.said).trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty { out[i, default: []].append(t) } } }
        return out
    }
    /// A board of that size: among the controls the page lists, or in its picture.
    func board(_ fits: (Lattice) -> Bool) async -> Lattice? {
        let web = s.elements.filter { $0.isWeb && $0.role != "link" }.compactMap(\.frame)
        if let l = Lattice.all(web).first(where: fits) { return l }
        guard await photo(), let shot else { return nil }
        return Lattice.all(shot.patches(in: page).filter { $0.fill > 0.3 }.map(\.box)).first(where: fits)
    }

    // MARK: 2048
    /// Only digits: the "+4" that flies up beside a score is no tile.
    private static func power(_ s: String) -> Int? { s.contains { !$0.isNumber && !$0.isWhitespace && $0 != "," } ? nil : Int(s.filter { !$0.isWhitespace && $0 != "," }).flatMap { $0 >= 2 && $0 <= 131_072 && $0 & ($0 - 1) == 0 ? $0 : nil } }
    /// Only what the page itself lists. Words read out of a picture leave tiles out, and half a board is worse than none.
    private func numbers() -> [(at: CGPoint, n: Int)] { s.elements.compactMap { e in guard e.isWeb, let f = e.frame, let n = Self.power(e.said.isEmpty ? e.value ?? "" : e.said) else { return nil }; return (CGPoint(x: f.midX, y: f.midY), n) } }
    /// The same without the numbers of the score: those stand under or beside their word.
    private func onBoardPerhaps() -> [(at: CGPoint, n: Int)] {
        let names = s.elements.filter { $0.isWeb && GameScreen.has(GameScreen.fold($0.said.isEmpty ? $0.value ?? "" : $0.said), "^(score|best|high ?score|meilleur( score)?|record|points?)\\b[^0-9]*$") }.compactMap(\.frame)
        return numbers().filter { t in !names.contains { hypot($0.midX - t.at.x, $0.midY - t.at.y) < 60 } }
    }
    /// The site's own layer for the end lies over the board. The same words anywhere else, in the rules or an advert, end nothing, and neither do they on a board that can still move.
    private func endsOnBoard() -> Bool {
        guard let l = drawnBoard() ?? Self.grid(numbers().map(\.at)), tiles(l).map(Twenty48.isOver) ?? true else { return false }
        return s.elements.contains { e in e.isWeb && e.role != "link" && e.frame.map { l.frame.contains(CGPoint(x: $0.midX, y: $0.midY)) } == true && GameScreen.isEnd(e.said.isEmpty ? e.value ?? "" : e.said) }
    }
    /// Four columns and four rows at one distance, from all the places where a tile has been.
    static func grid(_ p: [CGPoint]) -> Lattice? {
        func lines(_ v: [CGFloat]) -> [CGFloat] { v.sorted().reduce(into: []) { if $0.isEmpty || $1 - $0.last! > 4 { $0.append($1) } } }
        let xs = lines(p.map(\.x)), ys = lines(p.map(\.y)); var best: (n: Int, l: Lattice)?
        for a in xs { for b in xs where b - a > 90 { let d = (b - a) / 3; for c in ys {
            let l = Lattice(first: CGPoint(x: a, y: c), dx: d, dy: d, columns: 4, rows: 4, size: CGSize(width: d * 0.9, height: d * 0.9)), on = p.filter { q in l.index(q).map { abs(l.middle($0).x - q.x) < 5 && abs(l.middle($0).y - q.y) < 0.06 * d + 3 } ?? false }.compactMap(l.index)
            guard Set(on.map { $0 % 4 }).count == 4, Set(on.map { $0 / 4 }).count == 4 else { continue }
            if on.count > best?.n ?? 0 { best = (on.count, l) }
        } } }
        return best?.l
    }
    /// Numbers that stood beside the board at the start, such as the score. A heading that stays while the page scrolls can come to lie over the board.
    private var heading: [CGPoint] = []
    private func isHeading(_ p: CGPoint, _ m: CGPoint, _ l: Lattice) -> Bool { hypot(p.x - m.x, p.y - m.y) > l.dx * 0.12 && heading.contains { abs($0.y - p.y) < 2 && abs($0.x - p.x) < 25 } }
    private func tiles(_ l: Lattice) -> Twenty48.Board? {
        var v = [Int](repeating: 0, count: 16); for t in numbers() { if let i = l.index(t.at), !isHeading(t.at, l.middle(i), l) { v[i] = max(v[i], min(t.n, 32_768)) } }
        return v.contains { $0 > 0 } ? Twenty48.board(v) : nil
    }
    /// The same board somewhere else, after the page scrolled or the window was moved: most of its tiles stand at one distance from where they were.
    private func moved(_ l: Lattice, _ boards: [Twenty48.Board]) -> Lattice? {
        let now = numbers(); var best = (n: 0, by: CGVector.zero), stay = 0, least = 0
        for b in boards {
            let v = Twenty48.tiles(b).enumerated().filter { $0.element > 0 }.map { (at: l.middle($0.offset), n: $0.element) }
            func fits(_ d: CGVector) -> Int { v.filter { t in now.contains { $0.n == t.n && abs($0.at.x - t.at.x - d.dx) < l.dx * 0.12 && abs($0.at.y - t.at.y - d.dy) < l.dy * 0.12 } }.count }
            stay = max(stay, fits(.zero)); for t in v { for n in now where n.n == t.n { let d = CGVector(dx: n.at.x - t.at.x, dy: n.at.y - t.at.y), k = fits(d); if k > best.n { best = (k, d); least = max(2, v.count * 6 / 10) } } }
        }
        guard best.n > stay, best.n >= least, least > 0, hypot(best.by.dx, best.by.dy) > l.dx * 0.12 else { return nil }
        return Lattice(first: CGPoint(x: l.first.x + best.by.dx, y: l.first.y + best.by.dy), dx: l.dx, dy: l.dy, columns: 4, rows: 4, size: l.size)
    }
    /// The board found anew, when its tiles no longer stand in the middle of their cells or the read board cannot be right.
    private func found(_ l: Lattice) async -> Lattice? {
        let now = numbers().map(\.at); guard !now.isEmpty else { return nil }
        func on(_ l: Lattice) -> Int { now.filter { p in l.index(p).map { abs(l.middle($0).x - p.x) < l.dx * 0.12 && abs(l.middle($0).y - p.y) < l.dy * 0.12 } ?? false }.count }
        func at(_ x: CGFloat, _ y: CGFloat) -> Lattice { Lattice(first: CGPoint(x: x, y: y), dx: l.dx, dy: l.dy, columns: 4, rows: 4, size: l.size) }
        if await photo(), let shot, let p = Lattice.all(shot.patches(in: page).map(\.box)).first(where: { $0.columns == 4 && $0.rows == 4 && abs($0.dx - l.dx) < l.dx * 0.1 }), on(p) >= on(l) { return hypot(p.first.x - l.first.x, p.first.y - l.first.y) > l.dx * 0.12 ? p : nil }
        var best = (n: on(l), far: CGFloat(0), l: l)
        for t in now { for i in 0..<16 { let m = l.middle(i), c = at(l.first.x + t.x - m.x, l.first.y + t.y - m.y), n = on(c), far = hypot(t.x - m.x, t.y - m.y); if far > l.dx * 0.12, n > best.n || n == best.n && best.far > 0 && far < best.far - 1 { best = (n, far, c) } } }
        return best.far > 0 ? best.l : nil
    }
    /// Whether the tiles stand beside their cells, all by the same way.
    private func isOff(_ l: Lattice) -> Bool {
        let d = numbers().compactMap { t in l.index(t.at).map { i in CGVector(dx: t.at.x - l.middle(i).x, dy: t.at.y - l.middle(i).y) } }; guard d.count > 2 else { return false }
        return d.filter { hypot($0.dx, $0.dy) > l.dx * 0.12 }.count * 2 > d.count
    }
    /// Which page this is. Keys never go to another one.
    private var place: String { String(s.address.prefix { $0 != "?" && $0 != "#" }) }
    /// The game ends here only when no tile can move any more. Everything else that holds it up is waited for or cleared: a slow slide, a page that scrolled, a panel after 2048, the user at the mouse.
    private func tiles() async -> Result {
        if let r = await drawn() { return r }
        if endsOnBoard() { isStale = true; return .unread(say("this game is already over, a new one has to be started", "cette partie est déjà finie, il faut en commencer une autre")) }
        guard !numbers().isEmpty else { return .unread(blind) }
        // A board that is drawn, with no number of the page in it: trial moves would show nothing more.
        if shot != nil, let l = drawnBoard(), tiles(l) == nil { return .unread(blind) }
        if await photo(), let shot { let l = Lattice.all(shot.patches(in: page).map(\.box)).first { $0.columns == 4 && $0.rows == 4 && $0.dx > 30 }; if let l, tiles(l) != nil { game.lattice = l } }
        var places: [CGPoint] = onBoardPerhaps().map(\.at), probes = 0, misses = 0
        // The number in a heading or a score is no tile, and the game's own name is a heading. A new board shows two tiles.
        if game.lattice == nil, Set(onBoardPerhaps().filter { $0.n != 2048 }.map(\.at).map { "\(Int($0.x)) \(Int($0.y))" }).count < 2 { return .unread(blind) }
        while game.lattice == nil {      // a few moves show where the tiles can stand
            if let l = Self.grid(places) { game.lattice = l; break }
            guard mayTry, probes < 10, misses < 60, w.live() else { return stop(.missed, blind) }
            let m = await w.key(["left", "down", "right", "down", "left", "up"][probes % 6], s); if m == .ended { return .stopped }; if m == .missed { misses += 1; await nap(500) } else { probes += 1; tried = true }
            await nap(160); await look(); places += onBoardPerhaps().map(\.at)
        }
        let brain = Twenty48(), home = place; var l = game.lattice!, known: Twenty48.Board?, want: Twenty48.Board = 0, still = 0, top = 0, won = false, over = false, since: Double?
        heading = numbers().map(\.at).filter { l.index($0) == nil }; if let b = tiles(l) { begin(b) }
        func done(_ t: String) -> Result { .over(told(t, top)) }
        /// Whether something has held the game up for that long.
        func held(_ ms: Double) -> Bool { let t = since ?? nowMs(); since = t; return nowMs() - t > ms }
        /// Waits until the board is the same twice, however slowly it slides.
        func rest() async -> Twenty48.Board? { let from = nowMs(); var last: Twenty48.Board?; _ = await wait(4_000, every: 90) { let n = self.tiles(l); defer { last = n }; return n != nil && n == last && (!self.isOff(l) || nowMs() - from > 1_500) }      // beside its cells it is still on its way
           ; return tiles(l) }
        while w.live() {
            if !home.isEmpty, !place.isEmpty, place != home { if held(120_000) { return .unread("another page is in front") }; await nap(400); await look(); continue }
            guard let b = tiles(l) else {
                if let known, let n = moved(l, [want, known]) { l = n; game.lattice = n; continue }
                if held(12_000) { return .unread("board gone") }; await nap(150); await look(); continue
            }
            if isOff(l) { _ = await rest(); if isOff(l), let n = await found(l) { l = n; game.lattice = n; w.trace("the board was found again"); if held(60_000) { return .unread("the page keeps scrolling") }; continue } }
            top = max(top, Twenty48.tiles(b).max()!); onBoard?(b)
            if let goal, top >= goal, moves > 0 || !Twenty48.isOver(b) { return .over(reached(goal, top)) }
            // What the page says only helps to understand a board that stands still. The word alone ends nothing.
            if let e = end { if e == 0 { won = true } else { over = true }; before = GameScreen.ends(s) }
            guard let best = brain.best(b, seconds: think ?? 0.008) else {
                if moves == 0 { guard await rest() == b else { continue }; isStale = true; return .unread(say("this game is already over, a new one has to be started", "cette partie est déjà finie, il faut en commencer une autre")) }
                await nap(500); guard await rest() == b else { continue }      // was still sliding
                if !over {      // a tile may have been read wrongly: the page itself has the last word
                    var goes = false; for k in Twenty48.Way.allCases where !goes { if await w.key(k.key, s) == .ended { return .stopped }; await nap(250); var n = await rest()
                        if n != b, let to = moved(l, [b]) { l = to; game.lattice = to; n = tiles(l) }      // the page has scrolled, for want of a move
                        goes = n != nil && n != b
                    }
                    if goes { counted = false; continue }
                }
                return w.live() ? done(say("The game is over", "La partie est finie")) : .stopped
            }
            // A direction that does nothing twice makes room for the others.
            let ways = Twenty48.Way.allCases.filter { Twenty48.move(b, $0) != b }, m = still < 2 ? best : ways[still % ways.count]
            want = Twenty48.move(b, m); known = b; last = (b, want, Twenty48.gain(b, m))
            switch await w.key(m.key, s) {
            case .ended: return .stopped
            case .missed: if held(180_000) { return .unread("the keys are not taken") }; await nap(300); await look(); continue      // the user has the mouse or the keyboard
            case .ok: break
            }
            // The move is on the page when its tiles are, and one more.
            if await wait(450, every: 12, { self.tiles(l).map { Self.follows($0, want) } ?? false }) { moves += 1; points += Twenty48.gain(b, m); still = 0; since = nil; continue }
            let n = await rest(); guard w.live() else { return .stopped }
            if let to = moved(l, [want, b]) { l = to; game.lattice = to; w.trace("the board has moved")
                if let n = tiles(l), Self.follows(n, want) { moves += 1; points += Twenty48.gain(b, m); still = 0; since = nil; continue }
                if held(60_000) { return .unread("the page keeps scrolling") }; continue }
            if let n, n != b { moves += 1; if Self.follows(n, want) { points += Twenty48.gain(b, m) } else { counted = false }; still = 0; since = nil; continue }
            guard n != nil else { continue }
            still += 1; w.trace("no answer \(still)")
            if still % 3 == 1, let to = await found(l) { l = to; game.lattice = to; continue }
            if let on = GameScreen(marked())?.keys["on"] { game.keys["on"] = on; if await w.click(on.mid, "on", marked()) == .ended, !w.live() { return .stopped }; await nap(400); await look() }
            else if still == 3 || still == 7 { await focus(l) }
            if still > 11 { return won ? done(say("I won", "J'ai gagné")) : over ? done(say("The game is over", "La partie est finie")) : .unread("the board does not answer") }
        }
        return .stopped
    }
    // MARK: 2048 in a picture
    private var blind: String { shot == nil ? say("no picture of this window can be taken, and the page does not name its tiles", "aucune image de cette fenêtre n'est possible, et la page ne nomme pas ses tuiles") : say("its tiles cannot be read", "ses tuiles sont illisibles") }
    private func begin(_ b: Twenty48.Board) {
        points = 0; let t = Twenty48.tiles(b).filter { $0 > 0 }; counted = t.count <= 2 && t.allSatisfy { $0 <= 4 }
        // Fewer points on the board than before is a new game.
        guard let past, let l = past.last, t.reduce(0, +) >= Twenty48.tiles(l.board).reduce(0, +) else { return }
        moves = past.moves; points = past.points; counted = past.counted
        if Self.follows(b, l.want) { moves += 1; points += l.gain } else if b != l.board { counted = false }
    }
    /// Points as counted here when the whole game was seen, else as the page writes them.
    private var score: Int? {
        if counted { return points }
        let t = GameScreen.words(s).replacingOccurrences(of: "\n", with: " "); guard let r = t.range(of: "\\bscore\\b[^0-9a-z]{0,6}\\d[\\d,. ]*", options: .regularExpression) ?? t.range(of: "\\d[\\d,. ]* points? scored", options: .regularExpression) else { return nil }
        let first = t[r].drop { !$0.isNumber }.split(separator: " ").first.map { Int($0.filter(\.isNumber)) } ?? nil
        return first.flatMap { $0 >= points && $0 < 10_000_000 ? $0 : nil }
    }
    private func told(_ t: String, _ top: Int) -> String {
        let p = score; return t + say(" after \(moves) moves. Best tile \(top)\(p.map { ", \($0) points" } ?? "").", " en \(moves) coups. Meilleure tuile \(top)\(p.map { ", \($0) points" } ?? "").")
    }
    private func reached(_ goal: Int, _ top: Int) -> String {
        if moves == 0 { return say("There is already a \(top) tile on the board, so I made no move.", "Il y a déjà une tuile \(top) sur le plateau, je n'ai donc rien joué.") }
        return told(say("The \(goal) tile is there", "La tuile \(goal) est là"), top)
    }
    private static func whole(_ v: [TileReader.Look]) -> Twenty48.Board? {
        var t: [Int] = []; for x in v { switch x { case .empty: t.append(0); case .tile(let n): t.append(min(n, 32_768)); case .unclear: return nil } }
        return t.contains { $0 > 0 } ? Twenty48.board(t) : nil
    }
    /// The board in the last picture: sixteen cells of one size.
    private func drawnBoard(like l: Lattice? = nil) -> Lattice? {
        guard let shot else { return nil }
        return Lattice.all(shot.patches(in: page).filter { $0.fill > 0.5 }.map(\.box)).first { n in n.columns == 4 && n.rows == 4 && n.dx > 30 && abs(n.dx - n.dy) < n.dx * 0.12 && l.map { abs(n.dx - $0.dx) < $0.dx * 0.06 } ?? true }
    }
    /// 2048 on a page that draws its board and names no tile. Every move is checked: the picture after it has to show what the rules say, and one new tile, twice the same. Nil when there is no such board.
    private func drawn() async -> Result? {
        if let e = past?.eye { eye = e }; let eye = eye; var l: Lattice?, b: Twenty48.Board = 0, cells: [TileReader.Cell?] = []
        func read(_ l: Lattice?) -> [TileReader.Look] { cells = l.flatMap { l in shot.map { eye.cells($0, l) } } ?? []; return cells.map(eye.look) }
        await TileReader.ready()
        // A board may still be sliding or fading in.
        let named = game.lattice ?? Self.grid(numbers().map(\.at)), from = nowMs(); var last: Twenty48.Board = 0, tries = 0
        while w.live(), nowMs() - from < 2_500 || tries < 8 {
            tries += 1
            guard await photo() else { return nil }
            if l == nil { l = drawnBoard() }
            var v = read(l)
            if v.contains(.unclear), v.filter({ $0 != .empty }).count <= 2 { for i in v.indices where v[i] == .unclear { if let n = eye.new(cells[i]) { v[i] = .tile(n) } } }      // a fresh game
            if l != nil, let n = Self.whole(v) { if n == last { b = n; eye.learn(cells, Twenty48.tiles(n)); break }; last = n } else if l != nil { l = drawnBoard() }
            if l == nil, nowMs() - from > 1_200, tries > 3 { return nil }
            await nap(60)
        }
        guard w.live() else { return .stopped }
        guard var l, b != 0 else { return nil }
        // The page's own words are quicker, when they say the same.
        if named != nil || !numbers().isEmpty, tiles(l) == b { return nil }
        game.lattice = l; begin(b); let brain = Twenty48(), home = place; var top = 0, still = 0, looked = nowMs(), since: Double?, next: Twenty48.Board = 0
        w.trace("2048 from pictures")
        func held(_ ms: Double) -> Bool { let t = since ?? nowMs(); since = t; return nowMs() - t > ms }
        enum After { case moved, same, other(Twenty48.Board), over, gone, away }
        /// Waits until the board lies still again and says what it shows.
        func settle(_ b: Twenty48.Board, _ want: Twenty48.Board) async -> After {
            let sent = nowMs(); var before: [TileReader.Cell?] = [], odd: (b: Twenty48.Board, n: Int) = (0, 0), guessed: (b: Twenty48.Board, n: Int) = (0, 0), clear = nowMs(), looks = 0, placed = nowMs()
            let goal = Twenty48.tiles(want)
            while w.live() {
                guard await photo() else { if nowMs() - clear > 12_000 { return .gone }; await nap(200); await look(); continue }
                self.game.lattice = l; var v = read(l); let quiet = TileReader.isStill(before, cells); before = cells; looks += 1
                if quiet {
                    // One tile that no lettering fits, where the rules leave one answer only.
                    let dim = v.indices.filter { v[$0] == .unclear }
                    if dim.count <= 2 { for i in dim where goal[i] == 0 { if let n = eye.new(cells[i]) { v[i] = .tile(n) } } }
                    if (1...2).contains(dim.count), dim.allSatisfy({ goal[$0] > 0 && cells[$0]?.shape != nil }), nowMs() - sent > 300 { for i in dim { v[i] = .tile(goal[i]) } }
                    if let n = Self.whole(v) {
                        clear = nowMs()
                        if Self.follows(n, want) { eye.learn(cells, Twenty48.tiles(n)); next = n; return .moved }
                        if n == b { if nowMs() - sent > 650 { return .same } }
                        else { rejected += 1; odd = odd.b == n ? (n, odd.n + 1) : (n, 1); if odd.n >= 5, nowMs() - sent > 900 { return .other(n) } }
                    }
                }
                // A tile that no reading fits, however it glows. The rest of the board shows that the move was made, and the rules leave one answer for the cell.
                let dark = v.indices.filter { v[$0] == .unclear }
                if (1...2).contains(dark.count), nowMs() - sent > 700, dark.allSatisfy({ goal[$0] > 0 }) {
                    let was = Twenty48.tiles(b); var x = v; for i in dark { x[i] = .tile(goal[i]) }
                    if v.indices.contains(where: { i in !dark.contains(i) && v[i] != (was[i] == 0 ? .empty : .tile(was[i])) }), let n = Self.whole(x), Self.follows(n, want) {
                        guessed = guessed.b == n ? (n, guessed.n + 1) : (n, 1); if guessed.n >= 3 { eye.learn(cells, Twenty48.tiles(n)); next = n; w.trace("a tile was told by the rules: \(dark.map { goal[$0] })"); return .moved }
                    }
                }
                let t = nowMs() - clear
                if t > 900, nowMs() - placed > 700 {      // something lies over it, or the page has scrolled
                    placed = nowMs(); await look(); if !home.isEmpty, !place.isEmpty, place != home { return .away }
                    if let n = drawnBoard(like: l) ?? drawnBoard(), abs(n.dx - l.dx) > l.dx * 0.06 || hypot(n.first.x - l.first.x, n.first.y - l.first.y) > 3 { l = n; game.lattice = n; before = []; w.trace("the board has moved"); continue }; w.trace("covered \(Int(t)) ms, \(v.filter { $0 == .unclear }.count) cells unclear")
                    if let on = GameScreen(marked())?.keys["on"] { game.keys["on"] = on; if await w.click(on.mid, "on", marked()) == .ended, !w.live() { return .gone }; await nap(400); clear = nowMs(); continue }
                    // The layer at the end hides the last tile. The rules know whether it can have been the last.
                    let hole = goal.indices.filter { goal[$0] == 0 }
                    if t > 1_500, hole.count == 1, [2, 4].contains(where: { n in var x = goal; x[hole[0]] = n; return Twenty48.board(x).map(Twenty48.isOver) == true }), end == 1 || t > 4_000 && v.enumerated().allSatisfy({ i, c in c == .unclear || i == hole[0] || c == .tile(goal[i]) }) { return .over }
                }
                if t > 6_000 { return .gone }
                await nap(12)
            }
            return .gone
        }
        while w.live() {
            if nowMs() - looked > 1_500 { await look(); looked = nowMs() }
            if !home.isEmpty, !place.isEmpty, place != home { if held(120_000) { return .unread(say("another page is in front", "une autre page est devant")) }; await nap(400); await look(); continue }
            top = max(top, Twenty48.tiles(b).max()!); onBoard?(b)
            if let goal, top >= goal, moves > 0 || !Twenty48.isOver(b) { if !counted { await nap(300); await look() }; return .over(reached(goal, top)) }
            guard let best = brain.best(b, seconds: think ?? 0.02) else {
                if moves == 0 { isStale = true; return .unread(say("this game is already over, a new one has to be started", "cette partie est déjà finie, il faut en commencer une autre")) }
                await nap(700); guard await photo(), let n = Self.whole(read(l)), n != b else { await look(); return w.live() ? .over(told(say("The game is over", "La partie est finie"), top)) : .stopped }
                b = n; counted = false; continue
            }
            let ways = Twenty48.Way.allCases.filter { Twenty48.move(b, $0) != b }, m = still < 2 ? best : ways[still % ways.count], want = Twenty48.move(b, m)
            self.last = (b, want, Twenty48.gain(b, m))
            switch await w.key(m.key, s) {
            case .ended: return .stopped
            case .missed: if held(180_000) { return .unread(say("the keys are not taken", "les touches ne passent pas")) }; await nap(300); await look(); continue
            case .ok: break
            }
            switch await settle(b, want) {
            case .moved: moves += 1; points += Twenty48.gain(b, m); b = next; still = 0; since = nil
            case .same:
                still += 1; w.trace("no answer \(still)"); if still == 3 || still == 7 { await look(); await focus(l) }
                if still > 11 { return .unread(say("the board does not answer", "le plateau ne répond pas")) }
            case .other(let n): w.trace("another board than the move leads to"); corrected += 1; b = n; counted = false; still = 0      // the user moved too, or took a move back
            case .over: moves += 1; points += Twenty48.gain(b, m); top = max(top, Twenty48.tiles(want).max()!); return .over(told(say("The game is over", "La partie est finie"), top))
            case .away:
                guard await wait(120_000, every: 400, { self.place == home }) else { return w.live() ? .unread(say("another page is in front", "une autre page est devant")) : .stopped }
                last = 0; var n: Twenty48.Board?; _ = await wait(4_000, every: 90, pictures: true) { let x = Self.whole(read(l)); defer { last = x ?? 0 }; if let x, x == last { n = x; return true }; return false }
                if let n, n != b { if Self.follows(n, want) { moves += 1; points += Twenty48.gain(b, m) } else { counted = false }; b = n }
            case .gone: return w.live() ? .unread(say("something lies over the board", "quelque chose couvre le plateau")) : .stopped
            }
        }
        return .stopped
    }
    /// A click on the board gives it the keys again, when nothing with a job of its own lies there.
    private func focus(_ l: Lattice) async {
        let p = l.middle(5), m = marked()
        guard !s.elements.contains(where: { ["link", "button", "popup", "menubutton", "menuitem", "textarea", "textfield"].contains($0.role) && $0.frame?.contains(p) == true }), GameScreen(m)?.isMove(p, m) == true else { return }
        _ = await w.click(p, "2, 2", m); await nap(150); await look()
    }
    static func follows(_ now: Twenty48.Board, _ want: Twenty48.Board) -> Bool {
        var more = 0; for i in 0..<16 { let a = now >> (4 * i) & 15, b = want >> (4 * i) & 15; if a == b { continue }; if b != 0 || a > 2 { return false }; more += 1 }
        return more == 1
    }

    // MARK: Words
    static func mark(_ label: String) -> (letter: Character, mark: WordGuess.Mark?)? {
        let t = label.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil), parts = t.split { !$0.isLetter }.map(String.init)
        guard let c = parts.last(where: { $0.count == 1 && $0 != "a" }) ?? parts.first(where: { $0.count == 1 }), parts.count <= 9 else { return nil }
        let has = { (w: [String]) in parts.contains { w.contains($0) } }
        let m: WordGuess.Mark? = has(["absent", "absente", "incorrect", "wrong", "miss"]) || t.contains("not in") || t.contains("pas dans") ? .absent : has(["present", "presente", "elsewhere", "misplaced", "ailleurs"]) || t.contains("mal place") || t.contains("wrong place") || t.contains("wrong spot") ? .present : has(["correct", "correcte", "hit", "exact"]) || t.contains("bien place") ? .right : nil
        return (c.first!, m)
    }
    static func mark(_ c: UInt32, blue: Bool) -> WordGuess.Mark {
        switch GamePicture.hue(c) { case .green, .cyan, .red: return .right; case .orange: return blue ? .right : .present; case .none: return .absent; default: return .present }
    }
    /// The letters of the last row that spells this word, with their marks as far as the page names them, and their places.
    func row(_ word: String) -> [(mark: WordGuess.Mark?, at: CGRect)]? {
        let top = game.keys.values.map(\.minY).min() ?? .infinity
        let l = s.elements.compactMap { e -> (Character, WordGuess.Mark?, CGRect)? in guard e.isWeb, let f = e.frame, f.maxY <= top + 4, let m = Self.mark(e.said.isEmpty ? e.value ?? "" : e.said) else { return nil }; return (m.letter, m.mark, f) }.sorted { $0.2.midY > $1.2.midY }
        for (_, _, f) in l {
            var line: [(Character, WordGuess.Mark?, CGRect)] = []
            for x in l.filter({ abs($0.2.midY - f.midY) < 5 }).sorted(by: { $0.2.midX < $1.2.midX }) { if let p = line.last, x.2.midX - p.2.midX < 8 { if p.1 == nil { line[line.count - 1] = x } } else { line.append(x) } }
            if String(line.map(\.0)) == word { return line.map { ($0.1, $0.2) } }
        }
        return nil
    }
    private func letters() async -> Result {
        let keys = game.keys, said = GameScreen.words(s), french = GameScreen.has(said, "\\b(lettres?|devinez|devine|mot du jour|entree|essais)\\b"), top = keys.values.map(\.minY).min()!
        func rows(_ l: Lattice) -> Bool { (4...11).contains(l.columns) && (4...10).contains(l.rows) && l.frame.maxY < top + 6 }
        let l = await board(rows); game.lattice = l
        let told = said.range(of: "\\b(\\d|four|five|six|seven|quatre|cinq|sept)[ -]?(letter|lettres)", options: .regularExpression).map { String(said[$0]) }
        let names: [String: Int] = ["four": 4, "five": 5, "six": 6, "seven": 7, "quatre": 4, "cinq": 5, "sept": 7]
        func count(_ t: String) -> Int? { t.first?.wholeNumberValue ?? names.first { t.hasPrefix($0.key) }?.value }
        let n: Int = l?.columns ?? told.flatMap(count) ?? 5
        var brain = WordGuess(length: n, french: french), used = 0, refused = 0; let most = l?.rows ?? 6
        guard row("") == nil, brain.next() != nil else { return .unread("no words of \(n) letters") }
        while w.live(), used < most {
            guard let g = brain.next(tries: most - used) else { return used == 0 ? .unread("no word") : .over(say("I know no word that fits these marks.", "Je ne connais aucun mot qui correspond.")) }
            for c in g { let m = await press(keys[String(c)]!.mid, String(c)); if m != .ok { return stop(m, "a key") } }
            await look(); _ = await photo()
            // Where the letters stand now, and in which colour before anything is judged.
            let typed = row(g), line = typed?.map(\.at) ?? l.map { l in (0..<n).map { l.cell((used) * n + $0) } }
            guard let line, line.count == n else { return .unread("the letters do not show") }
            func ground(_ r: CGRect) -> UInt32? { guard let shot else { return nil }; let c = l.flatMap { l in l.index(r.mid).map(l.cell) } ?? r.insetBy(dx: -r.width * 0.15 - 3, dy: -r.height * 0.05); return shot.cell(c)?.ground }
            let plain = line.map(ground), m = await press(keys["enter"]!.mid, "enter"); if m != .ok { return stop(m, "enter") }
            var last: [WordGuess.Mark] = [], marks: [WordGuess.Mark]?
            let judged = await wait(4_500, every: 60, pictures: typed == nil || !(plain.contains { $0 == nil })) {
                if let r = self.row(g), r.allSatisfy({ $0.mark != nil }) { marks = r.map { $0.mark! }; return true }
                let now = line.map(ground); guard zip(now, plain).allSatisfy({ a, b in a != nil && b != nil && GamePicture.far(a!, b!) > 16 }) else { last = []; return false }
                let blue = now.contains { GamePicture.hue($0!) == .blue } || keys.values.contains { ground($0).map(GamePicture.hue) == .blue }, k = now.map { Self.mark($0!, blue: blue) }
                defer { last = k }; if k == last { marks = k; return true }; return false
            }
            guard w.live() else { return .stopped }
            guard judged, let marks else {      // not a word for this page
                refused += 1; if refused > 6 { return .unread("no guess is taken") }
                brain.refuse(g); for _ in 0..<n { let m = await press(keys["delete"]!.mid, "delete"); if m != .ok { return stop(m, "delete") } }; continue
            }
            used += 1; w.trace("word \(used): \(g) \(marks.map(\.rawValue))")
            if marks.allSatisfy({ $0 == .right }) { return .over(say("The word is \(g.uppercased()), found in \(used) \(used == 1 ? "guess" : "guesses").", "Le mot est \(g.uppercased()), trouvé en \(used) \(used == 1 ? "essai" : "essais").")) }
            brain.learn(g, marks)
        }
        return w.live() ? .over(say("I did not find the word in \(most) guesses.", "Je n'ai pas trouvé le mot en \(most) essais.")) : .stopped
    }

    // MARK: Sudoku
    private func sudoku() async -> Result {
        guard let l = await board({ $0.columns == 9 && $0.rows == 9 }) else { return .unread("no board") }
        game.lattice = l
        func digits() -> [Int] { let t = words(l); return (0..<81).map { i in t[i]?.lazy.compactMap { Int($0) }.first { (1...9).contains($0) } ?? 0 } }
        let given = digits(); guard given.filter({ $0 > 0 }).count >= 17, let full = Sudoku.solve(given) else { return .unread("the numbers do not make one sudoku") }
        // The page's own number keys, when it has all nine.
        let pad = (1...9).map { n in s.elements.first { $0.isWeb && $0.role == "button" && $0.said.trimmingCharacters(in: .whitespaces) == "\(n)" && $0.frame.map { l.index($0.mid) == nil } == true }?.frame }
        var byKey = true, n = 0
        for i in 0..<81 where given[i] == 0 {
            guard w.live() else { return .stopped }
            let c = await click(i, l); if c != .ok { return stop(c, "a cell") }
            func put(_ key: Bool) async -> Move { if key { return await w.key("\(full[i])", marked()) }; guard let f = pad[full[i] - 1] else { return .missed }; game.keys["\(full[i])"] = f; return await press(f.mid, "\(full[i])") }
            var m = await put(byKey); if m == .ended { return .stopped }
            if n < 2 {      // the first numbers show how the page wants them
                if !(await wait(900, { digits()[i] == full[i] })) { byKey.toggle(); m = await put(byKey); if m != .ok { return stop(m, "a number") }; guard await wait(900, { digits()[i] == full[i] }) else { return stop(.missed, "a number does not show") } }
            }
            n += 1
        }
        _ = await wait(1_500) { digits() == full || self.end != nil }
        let off = (0..<81).filter { digits()[$0] != full[$0] }.count
        return off == 0 || end == 0 ? .over(say("The sudoku is solved, \(n) numbers filled in.", "Le sudoku est résolu, \(n) chiffres placés.")) : .unread("\(off) numbers do not show")
    }

    // MARK: Mines
    static func number(_ c: GamePicture.Cell) -> Int? {
        if c.ink < 0.02 { return 0 }
        let light = GamePicture.light(c.colour)
        switch GamePicture.hue(c.colour) { case .blue: return light < 45 && c.colour & 255 < 160 ? 4 : 1; case .green: return 2; case .red: return c.colour >> 16 & 255 < 150 ? 5 : 3; case .purple: return 4; case .orange, .yellow: return 5; case .cyan: return 6; case .none: return nil }
    }
    private func mines() async -> Result {
        guard let l = await board({ $0.count >= 36 && $0.columns >= 6 && $0.rows >= 6 && $0.columns <= 60 }), await photo() else { return .unread("no board") }
        game.lattice = l
        // Untouched, every cell looks like one of at most two.
        var looks: [[UInt32]] = []; func face(_ i: Int) -> [UInt32] { shot!.face(l.cell(i), inset: 0) }
        for i in 0..<l.count { let f = face(i); if !looks.contains(where: { GamePicture.differ($0, f) < 9 }) { looks.append(f) }; if looks.count > 2 { return .unread("the game has begun") } }
        let t = GameScreen.words(s), count = t.range(of: "\\b\\d{1,3} (mines|bombs|bombes)\\b", options: .regularExpression).flatMap { Int(t[$0].prefix { $0.isNumber }) }.flatMap { $0 > 0 && $0 < l.count / 2 ? $0 : nil }
        let solver = Mines(wide: l.columns, high: l.rows, mines: count); var turns = 0, guesses = 0, last: [Int] = []
        func read() -> [Int]? {
            let t = words(l); var out: [Int] = []
            for i in 0..<l.count {
                let f = face(i); if looks.contains(where: { GamePicture.differ($0, f) < 9 }) { out.append(Mines.covered); continue }
                if let n = t[i]?.lazy.compactMap({ Int($0) }).first(where: { (0...8).contains($0) }) { out.append(n); continue }
                guard let c = shot!.cell(l.cell(i)), let n = Self.number(c) else { return nil }; out.append(n)
            }
            return out
        }
        while w.live() {
            var cells: [Int]?; _ = await wait(1_600, every: 40, pictures: true) { cells = read(); return self.end != nil || cells != nil && (turns == 0 || cells != last) }
            guard w.live() else { return .stopped }
            if let e = end { return .over(e == 1 ? say("I hit a mine after \(turns) turns.", "J'ai touché une mine après \(turns) coups.") : say("All the mines are found.", "Toutes les mines sont trouvées.")) }
            guard let cells, turns == 0 || cells != last else { return turns == 0 ? .unread("no numbers") : .over(say("I hit a mine, or the board can no longer be read, after \(turns) turns.", "J'ai touché une mine, ou le plateau n'est plus lisible, après \(turns) coups.")) }
            if !cells.contains(Mines.covered) || count.map({ n in cells.filter { $0 == Mines.covered }.count == n }) == true { return .over(say("All the mines are found.", "Toutes les mines sont trouvées.")) }
            guard let next = solver.next(cells) else { return .unread("the numbers contradict each other") }
            if !next.sure, turns > 0 { guesses += 1 }
            last = cells; turns += 1
            for i in next.sure ? next.open : Array(next.open.prefix(1)) { let m = await click(i, l); if m != .ok { return stop(m, "a cell") } }
        }
        return .stopped
    }

    // MARK: Pairs
    private func pairs() async -> Result {
        guard let l = await board({ $0.count % 2 == 0 && $0.count >= 6 && $0.count <= 100 && $0.dx > 28 }), await photo() else { return .unread("no cards") }
        game.lattice = l; func face(_ i: Int) -> [UInt32] { shot!.face(l.cell(i)) }
        let back = face(0); guard (0..<l.count).allSatisfy({ GamePicture.differ(face($0), back) < 9 }) else { return .unread("the cards do not all lie face down") }
        var brain = Pairs(l.count), seen: [[UInt32]] = [], turns = 0, blank = 0
        func name(_ f: [UInt32]) -> String { if let i = seen.indices.min(by: { GamePicture.differ(seen[$0], f) < GamePicture.differ(seen[$1], f) }), GamePicture.differ(seen[i], f) < 7 { return "\(i)" }; seen.append(f); return "\(seen.count - 1)" }
        /// Turns a card and waits until its face lies still.
        func turn(_ i: Int) async -> Move? {
            let m = await click(i, l); if m != .ok { return m }
            var last: [UInt32] = [], ok = false
            ok = await wait(1_500, every: 40, pictures: true) { let f = face(i); defer { last = f }; return GamePicture.differ(f, back) > 9 && !last.isEmpty && GamePicture.differ(f, last) < 2 }
            guard ok else { return .missed }; brain.saw(i, name(face(i))); return nil
        }
        while w.live(), !brain.isOver {
            guard turns < l.count * 3, let a = brain.first() else { return .unread("too many turns") }
            if let m = await turn(a) { blank += 1; if m == .ended || blank > 3 { return stop(m, "a card does not turn") }; continue }
            guard let b = brain.second(after: a) else { return .unread("no second card") }
            if let m = await turn(b) { blank += 1; if m == .ended || blank > 3 { return stop(m, "a card does not turn") }; await nap(1_200); continue }
            blank = 0; turns += 1; let same = brain.faces[a] == brain.faces[b]
            // A pair stays open or goes away. Other cards turn back.
            let returned = await wait(same ? 500 : 3_000, every: 50, pictures: true) { self.end != nil || GamePicture.differ(face(a), back) < 9 && GamePicture.differ(face(b), back) < 9 }
            if end == 0 { break }; if same, !returned { brain.gone.formUnion([a, b]) } else if same { brain.saw(a, "\(a)?"); brain.saw(b, "\(b)?") }
        }
        return w.live() ? .over(say("All pairs found in \(turns) turns.", "Toutes les paires trouvées en \(turns) coups.")) : .stopped
    }

    // MARK: Three or four in a row
    private func line(_ columns: Int, _ rows: Int) async -> Result {
        var l = await board { $0.columns == columns && $0.rows == rows }
        if l == nil, columns == 3, await photo(), let shot { l = Lattice.hash(shot, in: page) }
        guard let l, await photo() else { return .unread("no board") }
        game.lattice = l; let empty = shot!.cell(l.cell(columns / 2))?.middle
        /// 0 for free, else a number for each kind of piece: 1 and 2.
        var kinds: [UInt32] = []
        func read() -> [Int]? {
            let t = words(l)
            return (0..<l.count).map { i -> Int in
                if columns == 3 {
                    if let c = t[i]?.first(where: { ["x", "o", "×", "✕", "❌", "⭕", "○", "0"].contains($0.lowercased()) })?.lowercased() { return ["x", "×", "✕", "❌"].contains(c) ? 1 : 2 }
                    guard let c = shot!.cell(l.cell(i)), c.ink > 0.03 else { return 0 }; return GamePicture.far(c.middle, c.ground) > 38 ? 1 : 2
                }
                guard let c = shot!.at(l.middle(i)), let empty, GamePicture.far(c, empty) > 40 else { return 0 }
                if let k = kinds.firstIndex(where: { GamePicture.far($0, c) < 60 }) { return k + 1 }
                kinds.append(c); return kinds.count
            }
        }
        guard var b = read(), columns == 3 || !b.contains(where: { $0 > 2 }) else { return .unread("the pieces") }
        var mine = 0; let brain = ConnectFour(), live = w.live; brain.stopped = { !live() }; var moves = 0
        if b.filter({ $0 != 0 }).count == 1 { mine = 3 - b.first { $0 != 0 }! } else if b.contains(where: { $0 != 0 }) { return .unread("the game has begun") }
        func won(_ v: [Int]) -> Int { columns == 3 ? TicTacToe.winner(v) : ConnectFour.Board(v).map { ConnectFour.Board.four($0.me) ? 1 : $0.lost ? -1 : 0 } ?? 0 }
        while w.live() {
            let v = b.map { $0 == 0 ? 0 : $0 == mine ? 1 : -1 }, r = won(v)
            if r != 0 { return .over(r > 0 ? say("I won in \(moves) moves.", "J'ai gagné en \(moves) coups.") : say("The computer won.", "L'ordinateur a gagné.")) }
            if !v.contains(0) { return .over(say("A draw.", "Match nul.")) }
            guard let to = columns == 3 ? TicTacToe.best(v) : ConnectFour.Board(v).flatMap({ brain.best($0, seconds: 0.25) }) else { return .unread("the pieces do not add up") }
            // In connect four the top of the column is always free to click.
            let place = columns == 3 ? to : (0..<rows).last { b[$0 * columns + to] == 0 }! * columns + to, old = b
            let m = await click(columns == 3 ? to : to, l); if m != .ok { return stop(m, "a move") }
            guard await wait(2_500, every: 40, pictures: true, { read()?[place] ?? 0 != 0 }), let now = read() else { return stop(.missed, "a move does not show") }
            moves += 1; if mine == 0 { mine = now[place] }; guard now[place] == mine else { return .unread("the pieces") }
            // Then the answer, when there is one, lying still.
            b = now; var last: [Int] = []
            func full(_ n: [Int]) -> Bool { let v = n.map { $0 == 0 ? 0 : $0 == mine ? 1 : -1 }; return won(v) != 0 || !v.contains(0) }
            guard await wait(12_000, every: 40, pictures: true, { guard let n = read() else { return false }; defer { last = n }; return n == last && (full(n) || n.filter { $0 != 0 }.count == old.filter { $0 != 0 }.count + 2) || self.end != nil }), let n = read() else { return stop(.missed, "the computer does not answer") }
            if let e = end, !full(n) { return .over([say("I won.", "J'ai gagné."), say("The computer won.", "L'ordinateur a gagné."), say("A draw.", "Match nul.")][e]) }
            b = n
        }
        return .stopped
    }
}
private extension CGRect { var mid: CGPoint { CGPoint(x: midX, y: midY) } }
