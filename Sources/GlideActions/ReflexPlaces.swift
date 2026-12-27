import CoreGraphics
import Foundation
import GlideKit

// Where a drag or a line goes: found in the newest frame, so a page that puts everything elsewhere in the next round needs no new rules.
extension LocalPerception {
    /// The largest thing of that look in that area, nil: of the colour of what is taken. Never the thing itself.
    func partner(_ t: ReflexPlan.Thing?, of s: Sighting, in a: ReflexPlan.Area, _ f: ReflexFrame) -> CGRect? {
        let area = set.area(a), own = f.box(s.box), found: [Blob]
        if let t { found = blobs(t, area, f) } else {
            guard let c = Drawer.main(f, own, but: ground[.init(set.page)]) else { return nil }
            found = Blob.find(f, f.box(area), Drawer.near(c), least: least(0, area, f))
        }
        return found.first { b in !(b.box.x0 < own.x1 && own.x0 < b.box.x1 && b.box.y0 < own.y1 && own.y0 < b.box.y1) }.map { f.share($0.box) }
    }
    /// A line from one box to the other that keeps clear of everything of that look, nil: of all that stands out. In shares of the window.
    func way(from a: CGRect, to b: CGRect, around t: ReflexPlan.Thing?, _ f: ReflexFrame) -> [CGPoint]? {
        let page = f.box(set.page), wall = table(t ?? ReflexPlan.Thing(), set.page)
        return ReflexWay.find(f, page, from: f.box(a), to: f.box(b), wall: wall)?.map { CGPoint(x: $0.x / CGFloat(f.width), y: $0.y / CGFloat(f.height)) }
    }
}

/// The shortest line on a page that does not touch what is in the way.
enum ReflexWay {
    static func find(_ f: ReflexFrame, _ page: ReflexFrame.Box, from a: ReflexFrame.Box, to b: ReflexFrame.Box, wall: [Bool]) -> [CGPoint]? {
        let cell = max(3, max(page.x1 - page.x0, page.y1 - page.y0) / 160), w = (page.x1 - page.x0) / cell, h = (page.y1 - page.y0) / cell
        guard w > 2, h > 2 else { return nil }
        func inside(_ x: Int, _ y: Int, _ r: ReflexFrame.Box) -> Bool { x >= r.x0 - 3 && x < r.x1 + 3 && y >= r.y0 - 3 && y < r.y1 + 3 }      // their own soft rims are no wall
        var solid = [Bool](repeating: false, count: w * h)
        for j in 0..<h { for i in 0..<w {
            var n = 0
            for y in (page.y0 + j * cell)..<(page.y0 + (j + 1) * cell) { for x in (page.x0 + i * cell)..<(page.x0 + (i + 1) * cell) where wall[Drawer.of(f.pixels + (y * f.width + x) * 4)] && !inside(x, y, a) && !inside(x, y, b) { n += 1 } }
            solid[j * w + i] = n > 1
        } }
        // Cells to the nearest wall, counted in steps of one.
        var room = solid.map { $0 ? 0 : Int.max }, line = room.indices.filter { room[$0] == 0 }, k = 0
        while k < line.count { let c = line[k]; k += 1; let x = c % w, y = c / w
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)] { let u = x + dx, v = y + dy; if u >= 0, v >= 0, u < w, v < h, room[v * w + u] == .max { room[v * w + u] = room[c] + 1; line.append(v * w + u) } } }
        func at(_ r: ReflexFrame.Box) -> Int { min(h - 1, max(0, ((r.y0 + r.y1) / 2 - page.y0) / cell)) * w + min(w - 1, max(0, ((r.x0 + r.x1) / 2 - page.x0) / cell)) }
        let start = at(a), goal = at(b)
        for clear in [5, 3, 2, 1] {
            guard let p = path(room, w, h, start, goal, clear) else { continue }
            // Corners only: a hand draws straight lines between them.
            func free(_ a: Int, _ b: Int) -> Bool { let ax = Double(a % w), ay = Double(a / w), bx = Double(b % w), by = Double(b / w), n = max(1, Int(max(abs(bx - ax), abs(by - ay)) * 2))
                return (0...n).allSatisfy { let t = Double($0) / Double(n), c = Int((ay + (by - ay) * t).rounded()) * w + Int((ax + (bx - ax) * t).rounded()); return room[c] >= clear || near(c, start, w, clear) || near(c, goal, w, clear) } }
            var out = [p[0]], i = 0
            while i < p.count - 1 { var j = p.count - 1; while j > i + 1, !free(p[i], p[j]) { j -= 1 }; out.append(p[j]); i = j }
            var points = out.map { CGPoint(x: Double(page.x0 + ($0 % w) * cell) + Double(cell) / 2, y: Double(page.y0 + ($0 / w) * cell) + Double(cell) / 2) }
            points[0] = CGPoint(x: Double(a.x0 + a.x1) / 2, y: Double(a.y0 + a.y1) / 2); points[points.count - 1] = CGPoint(x: Double(b.x0 + b.x1) / 2, y: Double(b.y0 + b.y1) / 2)
            return points.count <= 120 ? points : nil
        }
        return nil
    }
    /// Close to both ends the line may be nearer to a wall than elsewhere, or a dot beside one could never be left.
    private static func near(_ c: Int, _ e: Int, _ w: Int, _ clear: Int) -> Bool { max(abs(c % w - e % w), abs(c / w - e / w)) <= clear }
    private static func path(_ room: [Int], _ w: Int, _ h: Int, _ a: Int, _ b: Int, _ clear: Int) -> [Int]? {
        var cost = [Double](repeating: .infinity, count: w * h), from = [Int](repeating: -1, count: w * h), heap: [(Double, Int)] = [(0, a)]; cost[a] = 0
        func guess(_ c: Int) -> Double { let dx = Double(abs(c % w - b % w)), dy = Double(abs(c / w - b / w)); return max(dx, dy) + 0.414 * min(dx, dy) }
        func push(_ e: (Double, Int)) { heap.append(e); var i = heap.count - 1; while i > 0, heap[(i - 1) / 2].0 > heap[i].0 { heap.swapAt(i, (i - 1) / 2); i = (i - 1) / 2 } }
        func pop() -> (Double, Int) { let t = heap[0], l = heap.removeLast(); if !heap.isEmpty { heap[0] = l; var i = 0; while true { var m = i; for c in [2 * i + 1, 2 * i + 2] where c < heap.count && heap[c].0 < heap[m].0 { m = c }; if m == i { break }; heap.swapAt(i, m); i = m } }; return t }
        while !heap.isEmpty {
            let (d, c) = pop(); if c == b { var p = [b], k = b; while k != a { k = from[k]; p.append(k) }; return p.reversed() }
            if d > cost[c] + guess(c) + 1e-6 { continue }
            let x = c % w, y = c / w
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)] {
                let u = x + dx, v = y + dy; guard u >= 0, v >= 0, u < w, v < h, case let n = v * w + u, room[n] > 0, room[n] >= clear || near(n, a, w, clear) || near(n, b, w, clear) else { continue }
                let e = cost[c] + (dx != 0 && dy != 0 ? 1.414 : 1); if e < cost[n] - 1e-9 { cost[n] = e; from[n] = c; push((e + guess(n), n)) }
            }
        }
        return nil
    }
}
