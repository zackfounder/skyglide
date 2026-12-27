import Foundation

/// Fills in a sudoku of nine by nine. Row by row, 0 for an empty cell.
enum Sudoku {
    /// The only solution. Nil when there is none, or more than one: then the page was not read right.
    static func solve(_ given: [Int]) -> [Int]? {
        guard given.count == 81, given.allSatisfy({ (0...9).contains($0) }) else { return nil }
        var g = given, row = [Int](repeating: 0, count: 9), col = row, box = row
        for i in 0..<81 where g[i] != 0 { let b = 1 << g[i], r = i / 9, c = i % 9, x = r / 3 * 3 + c / 3; guard (row[r] | col[c] | box[x]) & b == 0 else { return nil }; row[r] |= b; col[c] |= b; box[x] |= b }
        var found: [Int]?, count = 0, budget = 400_000
        func go() {
            budget -= 1; guard budget > 0, count < 2 else { return }
            // The cell with the fewest choices, then the number with the fewest places.
            var at = -1, free = 0, least = 10
            for i in 0..<81 where g[i] == 0 { let f = 0x3FE & ~(row[i / 9] | col[i % 9] | box[i / 27 * 3 + i % 9 / 3]), n = f.nonzeroBitCount; if n < least { least = n; at = i; free = f; if n < 2 { break } } }
            guard at >= 0 else { count += 1; if found == nil { found = g }; return }
            let r = at / 9, c = at % 9, x = r / 3 * 3 + c / 3
            while free != 0 { let b = free & -free; free &= free - 1; g[at] = b.trailingZeroBitCount; row[r] |= b; col[c] |= b; box[x] |= b; go(); row[r] &= ~b; col[c] &= ~b; box[x] &= ~b; g[at] = 0 }
        }
        go(); return count == 1 && budget > 0 ? found : nil
    }
}
