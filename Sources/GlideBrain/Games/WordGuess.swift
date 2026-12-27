import Foundation

/// Finds a hidden word from the marks its guesses get. Picks the guess that leaves the fewest words on average.
struct WordGuess {
    enum Mark: Int, Sendable { case absent = 0, present, right }
    let length: Int
    private let pool: [[UInt8]], rare: () -> [String]
    private(set) var left: [[UInt8]], tried: Set<[UInt8]> = [], seen: [(word: [UInt8], marks: Int)] = [], isRare = false

    init(length: Int, words: [String], rare: @escaping () -> [String] = { [] }) {
        self.length = length; self.rare = rare; pool = words.map { Array($0.utf8) }.filter { $0.count == length }; left = pool
    }
    init(length: Int, french: Bool) { self.init(length: length, words: WordList.words(length, french: french), rare: { french ? [] : WordList.rare(length) }) }

    /// The marks a guess would get if that were the word, as one number: three to the power of the place.
    static func marks(_ guess: [UInt8], for word: [UInt8]) -> Int {
        let n = guess.count; var out = 0, p = 1
        return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 128) { have in
            have.initialize(repeating: 0)
            for i in 0..<n where guess[i] != word[i] { have[Int(word[i] & 127)] += 1 }
            for i in 0..<n {
                let c = Int(guess[i] & 127)
                if guess[i] == word[i] { out += 2 * p } else if have[c] > 0 { have[c] -= 1; out += p }
                p *= 3
            }
            return out
        }
    }
    static func code(_ m: [Mark]) -> Int { m.reversed().reduce(0) { $0 * 3 + $1.rawValue } }
    /// False when no word fits any more, so something was read wrong or the word is not known.
    @discardableResult mutating func learn(_ guess: String, _ marks: [Mark]) -> Bool {
        let g = Array(guess.lowercased().utf8), m = Self.code(marks); guard g.count == length, marks.count == length else { return false }
        tried.insert(g); seen.append((g, m)); left = left.filter { Self.marks(g, for: $0) == m }
        if left.isEmpty, !isRare { isRare = true; let s = seen; left = rare().map { Array($0.utf8) }.filter { w in w.count == length && s.allSatisfy { Self.marks($0.word, for: w) == $0.marks } } }
        return !left.isEmpty
    }
    /// The page did not take this word.
    mutating func refuse(_ guess: String) { let g = Array(guess.lowercased().utf8); tried.insert(g); left.removeAll { $0 == g } }

    /// Plurals and verb endings are seldom the word that is looked for.
    private static func weight(_ w: [UInt8]) -> Double { let n = w.count; guard n > 3 else { return 1 }; if w[n - 1] == 115, w[n - 2] != 115, w[n - 2] != 117, w[n - 2] != 105 { return 0.08 }; return w[n - 1] == 100 && w[n - 2] == 101 ? 0.35 : 1 }
    /// - Parameter tries: how many guesses are left, this one included.
    func next(tries: Int = 6) -> String? {
        let open = left.filter { !tried.contains($0) }
        guard !open.isEmpty else { return nil }
        if seen.isEmpty, let f = first() { return f }
        if open.count <= 2 || tries <= 1 { return open.max { Self.weight($0) < Self.weight($1) }.map(Self.text) }
        // Any word may be asked, also one that cannot be it, when it tells more. Not when nearly all words are still open: those that split best are among them.
        // Of very many, an even sample of a few hundred says as much.
        let some = open.count > 900 ? stride(from: 0, to: open.count, by: open.count / 450).map { open[$0] } : open
        let w = some.map(Self.weight), total = w.reduce(0, +), asked = open.count > 300 ? open : pool.filter { !tried.contains($0) } + (isRare ? open : [])
        let can = Set(open); var best: (score: Double, word: [UInt8])?, size = [Double](repeating: 0, count: Int(pow(3, Double(length))))
        for g in asked {
            var used: [Int] = []; used.reserveCapacity(64)
            for (i, x) in some.enumerated() { let m = Self.marks(g, for: x); if size[m] == 0 { used.append(m) }; size[m] += w[i] }
            // Expected information, and a little more for a word that may be the one.
            var s = 0.0; for m in used { let p = size[m] / total; s -= p * log2(p); size[m] = 0 }
            if can.contains(g) { s += Self.weight(g) / total * (tries <= 2 ? 6 : 1.5) }
            if best == nil || s > best!.score + 1e-9 { best = (s, g) }
        }
        return best.map { Self.text($0.word) }
    }
    private static func text(_ w: [UInt8]) -> String { String(decoding: w, as: UTF8.self) }
    /// Worked out once for five letters. For other lengths the word with the most common letters, each once.
    private func first() -> String? {
        if length == 5 { for f in ["slate", "crane", "tales", "aires", "taire", "saine"] where !tried.contains(Array(f.utf8)) && pool.contains(Array(f.utf8)) { return f } }
        var n = [Int](repeating: 0, count: 128); for w in pool { for c in Set(w) { n[Int(c & 127)] += 1 } }
        return pool.filter { !tried.contains($0) }.max { a, b in Set(a).reduce(0) { $0 + n[Int($1 & 127)] } < Set(b).reduce(0) { $0 + n[Int($1 & 127)] } }.map(Self.text)
    }
}
