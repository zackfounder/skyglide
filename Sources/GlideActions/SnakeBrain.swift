import Foundation

/// Where a snake goes next. It takes the shortest way to the food when it can still follow its own tail afterwards, else it follows the tail and waits for a better moment.
struct SnakeBrain {
    let wide: Int, high: Int
    static let steps: [(key: String, x: Int, y: Int)] = [("right", 1, 0), ("left", -1, 0), ("down", 0, 1), ("up", 0, -1)]
    private func next(_ c: Int, _ s: Int) -> Int? { let x = c % wide + Self.steps[s].x, y = c / wide + Self.steps[s].y; return x >= 0 && y >= 0 && x < wide && y < high ? y * wide + x : nil }

    /// The way from the head to a cell, without the head. A part of the body is no wall once it has moved on.
    private func way(_ body: [Int], to goal: Int) -> [Int]? {
        var free = [Int](repeating: 0, count: wide * high); for (i, c) in body.enumerated() { free[c] = max(free[c], body.count - i) }
        var from = [Int](repeating: -2, count: free.count), line = [body[0]], at = 0, far = [Int](repeating: 0, count: free.count); from[body[0]] = -1
        while at < line.count {
            let c = line[at]; at += 1
            for s in 0..<4 { guard let n = next(c, s), from[n] == -2, far[c] + 1 >= free[n] else { continue }
                from[n] = c; far[n] = far[c] + 1; if n == goal { var p = [n], q = c; while q != body[0] { p.append(q); q = from[q] }; return p.reversed() }; line.append(n) }
        }
        return nil
    }
    private func room(_ body: [Int]) -> Int {
        var shut = Set(body.dropLast()), line = [body[0]], n = 0
        while let c = line.popLast() { n += 1; for s in 0..<4 { if let k = next(c, s), shut.insert(k).inserted { line.append(k) } } }
        return n
    }
    private func moved(_ body: [Int], _ c: Int, grows: Bool) -> [Int] { [c] + (grows ? body : Array(body.dropLast())) }

    /// - Parameter body: the cells of the snake, its head first.
    func key(_ body: [Int], food: Int?) -> String? {
        guard let head = body.first else { return nil }
        func name(_ c: Int) -> String? { (0..<4).first { next(head, $0) == c }.map { Self.steps[$0].key } }
        func safe(_ b: [Int]) -> Bool { b.count < 4 || way(b, to: b[b.count - 1]) != nil }
        if let food, let p = way(body, to: food) {
            var b = body; for c in p { b = moved(b, c, grows: c == food) }
            if safe(b), p[0] != body.last { return name(p[0]) }
        }
        let open = (0..<4).compactMap { next(head, $0) }.filter { !body.dropLast().contains($0) }.map { c -> (c: Int, tail: Int, room: Int) in
            let b = moved(body, c, grows: c == food); return (c, way(b, to: b[b.count - 1])?.count ?? -1, room(b))
        }
        // The longest way to the tail leaves the most time for a way to the food to open.
        // Into the cell the tail is leaving only when nothing else is safe: some games end there.
        func rank(_ o: (c: Int, tail: Int, room: Int)) -> (Int, Int, Int) { (o.tail < 0 ? 0 : o.c == body.last ? 1 : 2, o.tail, o.room) }
        return open.max { rank($0) < rank($1) }.flatMap { name($0.c) }
    }
}

/// Finds the cells of a snake game in the pixels: the size of a cell from the food, the order of the body from when each cell was first covered.
struct SnakeSight {
    let ground: (r: Int, g: Int, b: Int)
    private var field: ReflexFrame.Box?, brain: SnakeBrain?, foods: [CGPoint] = [], since: [Int: Double] = [:], head = -1, goal: Int?, way = "", moved = 0.0, tick = 0.0, pressed = -1, tries = 0
    init(ground: (r: Int, g: Int, b: Int)) { self.ground = ground }

    private mutating func grid(_ food: Blob, _ f: ReflexFrame) -> Bool {
        guard let q = field else { return false }
        let w = Double(q.x1 - q.x0), h = Double(q.y1 - q.y0), size = Double(max(food.w, food.h)), c = CGPoint(x: Double(food.box.x0 + food.box.x1) / 2 - Double(q.x0), y: Double(food.box.y0 + food.box.y1) / 2 - Double(q.y0))
        if !foods.contains(where: { hypot($0.x - c.x, $0.y - c.y) < 3 }) { foods.append(c) }
        guard foods.count == 1 || brain == nil || foods.count < 8 else { return true }
        var best: (off: Double, n: Int, m: Int)?
        for n in max(5, Int(w / (size * 1.7)))...max(5, Int((w / max(3, size * 0.94)).rounded())) {
            let p = w / Double(n), m = (h / p).rounded(); guard m >= 5, n <= 60, m <= 60 else { continue }
            func out(_ v: Double, _ p: Double) -> Double { let k = v / p - 0.5; return abs(k - k.rounded()) }
            let off = abs(h / p - m) * 0.5 + foods.reduce(0) { $0 + out($1.x, p) + out($1.y, h / m) } / Double(foods.count) + (p - size) / p * 0.12
            if best.map({ off < $0.off }) ?? true { best = (off, n, Int(m)) }
        }
        guard let best, best.off < 0.3 else { return brain != nil }
        if brain?.wide != best.n || brain?.high != best.m { brain = SnakeBrain(wide: best.n, high: best.m); since = [:]; head = -1 }
        return true
    }

    mutating func key(_ f: ReflexFrame, _ area: ReflexFrame.Box, food: [Bool], snake: [Bool]) -> String? {
        if field == nil { field = Blob.find(f, area, Drawer.near(ground), least: 40).first?.box }
        guard let q = field else { return nil }
        let bite = Blob.find(f, q, food, least: 4).first; if let bite, !grid(bite, f) { return nil }
        guard let brain else { return nil }
        let pw = Double(q.x1 - q.x0) / Double(brain.wide), ph = Double(q.y1 - q.y0) / Double(brain.high), now = f.shown
        func cell(_ x: Double, _ y: Double) -> Int { min(brain.high - 1, max(0, Int(y / ph))) * brain.wide + min(brain.wide - 1, max(0, Int(x / pw))) }
        if let bite { goal = cell(Double(bite.box.x0 + bite.box.x1) / 2 - Double(q.x0), Double(bite.box.y0 + bite.box.y1) / 2 - Double(q.y0)) }
        var on: Set<Int> = []
        for c in 0..<brain.wide * brain.high {
            var n = 0; for (a, b) in [(0.5, 0.5), (0.35, 0.35), (0.65, 0.35), (0.35, 0.65), (0.65, 0.65)] {
                let x = min(f.width - 1, q.x0 + Int((Double(c % brain.wide) + a) * pw)), y = min(f.height - 1, q.y0 + Int((Double(c / brain.wide) + b) * ph)); if snake[Drawer.of(f.pixels + (y * f.width + x) * 4)] { n += 1 }
            }
            if n >= 3 { on.insert(c) }
        }
        guard !on.isEmpty else { return nil }
        // The head went where the tail was a moment ago: the same cells are covered, only time tells.
        if head >= 0, tick > 0, now - moved > tick * 1.25, on.count == since.count, let s = SnakeBrain.steps.first(where: { $0.key == way }), let tail = since.min(by: { $0.value < $1.value })?.key {
            let x = head % brain.wide + s.x, y = head / brain.wide + s.y; if x >= 0, y >= 0, x < brain.wide, y < brain.high, y * brain.wide + x == tail { since[tail] = moved + tick; head = tail; moved += tick }
        }
        let fresh = on.subtracting(since.keys), first = since.isEmpty; since = since.filter { on.contains($0.key) }
        for c in fresh { since[c] = now }
        if first { moved = now; return nil }
        if fresh.count == 1, let n = fresh.first {
            // The new head lies beside the old one. Which way it goes follows from both.
            let near = SnakeBrain.steps.filter { s in let x = n % brain.wide - s.x, y = n / brain.wide - s.y; return x >= 0 && y >= 0 && x < brain.wide && y < brain.high && (head < 0 ? on.contains(y * brain.wide + x) : y * brain.wide + x == head) }
            if let s = near.first { way = s.key }
            if head >= 0 { let t = now - moved; tick = tick == 0 ? t : tick * 0.7 + t * 0.3 }
            head = n; moved = now; tries = 0
        } else if fresh.count > 1 { head = -1 }      // a new game, or frames that were missed
        guard head >= 0 else {
            // It waits for the first key.
            guard now - moved > 600, tries < 12 else { return nil }; moved = now; tries += 1; return ["right", "up", "left", "down"][(tries - 1) % 4]
        }
        // Once for each cell, right after the head came in. Later it could be too late for this cell, and turn the snake in the next one.
        guard pressed != head, tick == 0 || now - moved < tick * 0.55 else { return nil }
        let body = [head] + since.filter { $0.key != head }.sorted { $0.value > $1.value }.map(\.key)
        guard let k = brain.key(body, food: goal), k != way, ReflexSteer.opposite[k] != way else { return nil }
        pressed = head; return k
    }
}
enum ReflexSteer { static let opposite = ["left": "right", "right": "left", "up": "down", "down": "up"] }
