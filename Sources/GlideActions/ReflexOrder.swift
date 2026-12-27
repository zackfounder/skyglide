import CoreGraphics
import Foundation
import GlideKit

/// Letters and digits that are shown one after another. Each new look is read beside the loop, while the next one is already watched for.
final class ShownSigns: @unchecked Sendable {
    private let lock = NSLock(), read: LocalPerception.Reader; private var looks: [(at: Double, words: Set<String>?)] = [], mark: UInt64 = 0, small: [UInt8] = [], tasks: [Task<Void, Never>] = []
    init(_ r: @escaping LocalPerception.Reader) { read = r }
    private(set) var changed = 0.0
    func add(_ f: ReflexFrame, _ b: ReflexFrame.Box) {
        let m = f.mark(b); guard m != mark, looks.count < 120 else { return }; mark = m
        let s = f.fields(b); guard ReflexFrame.differ(s, small) else { return }; small = s
        let i = lock.withLock { () -> Int in if !looks.isEmpty { changed = f.shown }; looks.append((f.shown, nil)); return looks.count - 1 }
        tasks.append(Task.detached(priority: .userInitiated) { [read, weak self] in let t = await Self.signs(f, b, read); self.map { s in s.lock.withLock { s.looks[i].words = t } } })
    }
    /// Single letters and digits only. A large sign alone on a page is often not seen as a word, so what stands out is also read by itself, small and three times in a row.
    static func signs(_ f: ReflexFrame, _ b: ReflexFrame.Box, _ read: LocalPerception.Reader) async -> Set<String> {
        func ones(_ t: [PictureText]?) -> Set<String> { Set((t ?? []).flatMap { $0.label.split(separator: " ") }.map { $0.lowercased() }.filter { ReflexPlan.signs.contains($0) }) }
        let whole = ones(await read(f, b)); guard whole.isEmpty || whole == ["6"] || whole == ["9"] else { return whole }
        guard let ground = Drawer.main(f, b), let big = Blob.find(f, b, Drawer.unlike(ground, 60), least: max(14, (b.y1 - b.y0) / 14)).first(where: { $0.h * 5 > $0.w * 3 && $0.w * 12 > $0.h }) else { return whole }
        if !whole.isEmpty { return [turned(f, big.box, ground)] }
        let g = big.box, high = 48, wide = max(8, g.x1 - g.x0) * high / max(1, g.y1 - g.y0), n = 3, w = (wide + 26) * n + 40, h = high + 48
        let row = ReflexFrame(width: w, height: h, shown: f.shown) { p in
            for i in 0..<(w * h) { p[i * 4] = UInt8(ground.b); p[i * 4 + 1] = UInt8(ground.g); p[i * 4 + 2] = UInt8(ground.r); p[i * 4 + 3] = 255 }
            for k in 0..<n { for y in 0..<high { for x in 0..<wide { let u = g.x0 + x * (g.x1 - g.x0) / wide, v = g.y0 + y * (g.y1 - g.y0) / high; memcpy(p + ((y + 24) * w + 20 + k * (wide + 26) + x) * 4, f.pixels + (v * f.width + u) * 4, 4) } } }
        }
        let t = (await read(row, .init(x0: 0, y0: 0, x1: w, y1: h)) ?? []).map { $0.label.lowercased().filter { !$0.isWhitespace } }.joined()
        guard let c = Dictionary(grouping: t, by: { $0 }).max(by: { $0.value.count < $1.value.count })?.key, ReflexPlan.signs.contains(String(c)) else { return [] }
        return [c == "6" || c == "9" ? turned(f, g, ground) : String(c)]
    }
    /// A 6 and a 9 are the same sign the other way up, and a lone one is easily taken for the other. A 6 is open at the upper right, a 9 at the lower left.
    static func turned(_ f: ReflexFrame, _ g: ReflexFrame.Box, _ ground: (r: Int, g: Int, b: Int)) -> String {
        var upper = 0, lower = 0; let h = g.y1 - g.y0, w = g.x1 - g.x0, third = max(1, w / 3)
        func ink(_ x: Int, _ y: Int) -> Bool { let p = f.pixels + (y * f.width + x) * 4; return Drawer.far((Int(p[2]), Int(p[1]), Int(p[0])), ground) > 60 }
        for d in (h * 22 / 100)..<max(h * 22 / 100 + 1, h * 42 / 100) { for x in 0..<third { if ink(g.x1 - 1 - x, g.y0 + d) { upper += 1 }; if ink(g.x0 + x, g.y1 - 1 - d) { lower += 1 } } }
        return upper > lower ? "9" : "6"
    }
    /// What was shown, in order. What stands there all the time, such as the number of the round, is not part of it.
    func order() async -> [String] {
        for t in tasks { await t.value }
        let all = lock.withLock { looks.map { $0.words ?? [] } }; guard all.count > 1 else { return [] }
        let fixed = Set(all.flatMap { $0 }).filter { w in all.filter { $0.contains(w) }.count * 10 > all.count * 8 }
        var out: [String] = [], before = all[0].subtracting(fixed)      // what was there at the start is from before
        for w in all.dropFirst() { let now = w.subtracting(fixed); if let new = now.subtracting(before).first, now.count == 1 { out.append(new) }; before = now }
        // Digits among digits: a round one is a nought and no letter.
        if out.filter({ $0.first!.isNumber }).count * 2 > out.count { out = out.map { ["o": "0", "i": "1", "l": "1", "s": "5", "b": "8", "z": "2", "g": "9", "q": "9"][$0] ?? $0 } }
        return out
    }
}

/// How long nothing may light up before the order is over: longer than the longest rest between two of them.
enum OrderEnd {
    static func calm(_ all: [(at: Double, until: Double)], round: Int) -> Double {
        guard all.count > 1 else { return 1_300 }
        let gap = zip(all, all.dropFirst()).map { max(0, $1.at - $0.until) }.max() ?? 0
        return min(1_300, max(round == 0 ? 700 : 500, gap * (round == 0 ? 2.5 : 1.9)))
    }
    /// A button that lights up is about as large as the others. The words beside them, and what already shone at the start, are not one.
    static func clean(_ all: [Recall.Flash], from start: Double, until now: Double) -> [Recall.Flash] {
        let f = all.filter { $0.at > start && $0.until < now }; guard f.count > 2 else { return f }
        let size = f.map { $0.box.width * $0.box.height }.sorted()[f.count / 2]
        return f.filter { let s = $0.box.width * $0.box.height; return s > size * 0.45 && s < size * 2.2 }
    }
}
