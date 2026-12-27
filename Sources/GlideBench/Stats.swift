import Foundation

enum Stats {
    /// Wilson score interval, 95 percent. Honest for few runs and for rates near 0 or 1.
    static func wilson(_ good: Int, _ n: Int) -> (Double, Double) {
        guard n > 0 else { return (0, 1) }
        let z = 1.959964, p = Double(good) / Double(n), m = Double(n), d = 1 + z * z / m
        let mid = (p + z * z / (2 * m)) / d, half = z * (p * (1 - p) / m + z * z / (4 * m * m)).squareRoot() / d
        return (max(0, mid - half), min(1, mid + half))
    }
    /// The smallest value that at least this share of the runs does not exceed. Always a value that was measured, never one in between.
    static func percentile(_ v: [Double], _ p: Double) -> Double? {
        guard !v.isEmpty else { return nil }
        let s = v.sorted(); return s[min(s.count - 1, max(0, Int((p * Double(s.count)).rounded(.up)) - 1))]
    }
    static func mean(_ v: [Double]) -> Double? { v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }
    /// Exact two-sided sign test on tasks where only one of two models succeeded.
    static func sign(_ a: Int, _ b: Int) -> Double {
        let n = a + b; guard n > 0 else { return 1 }
        func choose(_ k: Int) -> Double { (0..<k).reduce(1.0) { $0 * Double(n - $1) / Double($1 + 1) } }
        return min(1, 2 * (0...min(a, b)).map(choose).reduce(0, +) / pow(2, Double(n)))
    }
}
/// The same shuffled order every time for one seed.
struct Seeded: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) } }
