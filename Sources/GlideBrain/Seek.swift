import CoreGraphics
import Foundation
import GlideKit

/// Finds a hidden place with the pointer when the page says in words how near it is. No picture and no model, only what was read at each stop.
/// It knows one thing: where a better word showed, the place is no further away than where a worse one showed. Every stop so rules out part of the page.
struct Seek {
    private let size: CGSize, step: CGFloat
    private var left: [CGPoint], stops: [(at: CGPoint, rank: Int)] = [], reach: [CGFloat]
    static let most = 70

    /// - Parameter step: how far apart the places are that count as different, in the same measure as the size.
    init(_ s: CGSize, step: CGFloat) {
        size = s; self.step = max(1, step, sqrt(s.width * s.height / 6_000)); left = []
        for y in stride(from: self.step / 2, to: s.height, by: self.step) { for x in stride(from: self.step / 2, to: s.width, by: self.step) { left.append(CGPoint(x: x, y: y)) } }
        reach = [CGFloat](repeating: .infinity, count: left.count)
    }
    private static func far(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    /// Nothing could be read there, so it only counts as visited.
    mutating func skip(_ p: CGPoint) { let keep = left.indices.filter { Self.far(left[$0], p) > step * 0.5 }; reach = keep.map { min(reach[$0], Self.far(left[$0], p)) }; left = keep.map { left[$0] } }
    /// What was read at a place: 0 for the best word, higher for worse ones.
    mutating func saw(_ rank: Int, at p: CGPoint) {
        stops.append((p, rank))
        for i in left.indices { reach[i] = min(reach[i], Self.far(left[i], p)) }
        let others = stops.filter { $0.rank != rank }, slack = step      // the page rounds, and so do we
        func fits(_ c: CGPoint) -> Bool { let d = Self.far(c, p); return others.allSatisfy { let e = Self.far(c, $0.at); return $0.rank < rank ? e <= d + slack : d <= e + slack } }
        let keep = left.indices.filter { fits(left[$0]) && reach[$0] > step * 0.5 }
        // Words that fit no place at all say nothing about nearness. Then everything not yet visited is looked at.
        if keep.isEmpty { left = left.indices.filter { reach[$0] > step * 0.5 }.map { left[$0] }; stops = []; reach = left.map { _ in .infinity }; return }
        left = keep.map { left[$0] }; reach = keep.map { reach[$0] }
    }
    /// Where to rest the pointer next. Nil when nothing is left or it has gone on for too long.
    func next(after n: Int) -> CGPoint? {
        guard n < Self.most, !left.isEmpty else { return nil }
        if n == 0 { return left.min { Self.far($0, CGPoint(x: size.width / 2, y: size.height / 2)) < Self.far($1, CGPoint(x: size.width / 2, y: size.height / 2)) } }
        // Only one word so far: the place that is furthest from every stop tells most.
        let furthest = left.indices.max { reach[$0] < reach[$1] }.map { left[$0] }
        guard Set(stops.map(\.rank)).count > 1 else { return furthest }
        let m = CGPoint(x: left.map(\.x).reduce(0, +) / CGFloat(left.count), y: left.map(\.y).reduce(0, +) / CGFloat(left.count))
        // A second stop close by would hardly tell anything new, unless little is left.
        let spread = left.map { Self.far($0, m) }.max() ?? 0, fresh = left.indices.filter { reach[$0] > min(spread * 0.35, step * 6) }
        return fresh.map { left[$0] }.min { Self.far($0, m) < Self.far($1, m) } ?? furthest
    }

    /// For a single word, which says only here or not here: rows over the whole page, then once more between the first places.
    static func grid(_ s: CGSize) -> [CGPoint] {
        func rows(_ n: Int, _ off: CGFloat) -> [CGPoint] { (0..<n).flatMap { j in (0..<n).map { i in CGPoint(x: ((CGFloat(j % 2 == 0 ? i : n - 1 - i) + off) / 6 * s.width).rounded(), y: ((CGFloat(j) + off) / 6 * s.height).rounded()) } } }
        return rows(6, 0.5) + rows(5, 1)
    }
}

/// Numbers that the request wants from small to large, or the other way round. That order is counted here: a quick model sometimes writes a wrong one.
enum NumberOrder {
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: "\\b(?:" + p + ")", options: .caseInsensitive) }
    private static let small = "(?:small(?:est)?|low(?:est)?|least|petit|bas)", large = "(?:large(?:st)?|big(?:gest)?|high(?:est)?|great(?:est)?|most|grand|haut)"
    private static let up = rx("ascending|increasing|croissant|\(small)(?: number)? (?:to|first|au|en premier)\\b"), down = rx("descending|decreasing|décroissant|\(large)(?: number)? (?:to|first|au|en premier)\\b")
    /// True for from small to large, false for the other way, nil when the request names no order or more than one.
    static func wanted(_ s: String) -> Bool? {
        let s = s.replacingOccurrences(of: "\u{2019}", with: "'").precomposedStringWithCanonicalMapping
        func has(_ r: NSRegularExpression) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
        if s.range(of: "\\b(not|don't|never|except|ne|pas|sauf|then|puis)\\b", options: [.regularExpression, .caseInsensitive]) != nil { return nil }
        let u = has(up), d = has(down); return u == d ? nil : u
    }
    /// A label that is a number and nothing else.
    static func value(_ s: String) -> Double? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\u{2212}", with: "-")
        return t.range(of: "^[-+]?\\d{1,12}(\\.\\d+)?$", options: .regularExpression) == nil ? nil : Double(t)
    }
    /// What has to come first instead, when the first press of all goes to a number that is not the smallest or the largest of its kind on the page.
    static func first(_ id: Int, on s: Snapshot, request: String) -> ScreenElement? {
        guard let up = wanted(request), let e = s.elements.first(where: { $0.id == id }), e.isWeb, let v = value(e.said) else { return nil }
        let all = s.elements.filter { $0.isWeb && $0.role == e.role }.compactMap { x in value(x.said).map { (x, $0) } }; guard all.count > 2 else { return nil }
        let best = up ? all.min { $0.1 < $1.1 } : all.max { $0.1 < $1.1 }
        return best.flatMap { $0.1 == v ? nil : $0.0 }
    }
    /// The places in the wanted order, or nil when nothing has to change: no order asked for, something that is no plain number, or right already.
    static func sorted(_ names: [String], request: String) -> [Int]? {
        guard names.count > 1, let up = wanted(request) else { return nil }
        let n = names.compactMap(value); guard n.count == names.count else { return nil }
        let order = n.indices.sorted { n[$0] == n[$1] ? $0 < $1 : up ? n[$0] < n[$1] : n[$0] > n[$1] }
        return order == Array(n.indices) ? nil : order
    }
}
