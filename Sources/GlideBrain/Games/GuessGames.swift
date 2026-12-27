import CoreGraphics
import Foundation
import GlideKit

/// Finds a word letter by letter: the letter that is in most of the words that still fit.
struct Speller {
    private(set) var left: [[UInt8]], isRare = false; private let rare: () -> [String], order: [UInt8]
    init(words: [String], rare: @escaping () -> [String], french: Bool) { left = words.map { Array($0.utf8) }; self.rare = rare; order = Array((french ? "eaisnrtoludcmpgbvhfqyxjkwz" : "etaoinsrhldcumfpgwybvkxjqz").utf8) }
    /// `shown` holds the letters found so far, nil where one is still missing.
    mutating func next(_ shown: [UInt8?], tried: Set<UInt8>) -> UInt8? {
        let found = Set(shown.compactMap { $0 })
        func fits(_ w: [UInt8]) -> Bool { w.count == shown.count && zip(w, shown).allSatisfy { c, s in s == nil ? !tried.contains(c) && !found.contains(c) : c == s } }
        left = left.filter(fits); if left.isEmpty, !isRare { isRare = true; left = rare().map { Array($0.utf8) }.filter(fits) }
        var n = [Int](repeating: 0, count: 256); for w in left { for c in Set(w) where !tried.contains(c) { n[Int(c)] += 1 } }
        let place = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        if let c = order.filter({ n[Int($0)] > 0 }).max(by: { (n[Int($0)], -place[$0]!) < (n[Int($1)], -place[$1]!) }) { return c }
        return order.first { !tried.contains($0) && !found.contains($0) }
    }
}

extension GamePlayer {
    /// "_ A _ _ E" as the page writes it: in one text, or each place by itself. Nil when there is none or it is more than one word.
    static func pattern(_ s: Snapshot, keys: [CGRect]) -> [UInt8?]? {
        func read(_ t: String) -> [UInt8?]? {
            let t = t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).trimmingCharacters(in: .whitespacesAndNewlines), parts = t.split(whereSeparator: \.isWhitespace).map(String.init), one = parts.count == 1 ? parts[0].map(String.init) : parts
            guard (3...20).contains(one.count), one.allSatisfy({ $0.count == 1 && ("a"..."z" ~= $0 || $0 == "_") }) else { return nil }
            return one.map { $0 == "_" ? nil : $0.utf8.first! }
        }
        let texts = s.elements.filter { $0.isWeb || $0.isFromPicture }.compactMap { e -> (String, CGRect)? in guard let f = e.frame, !keys.contains(f) else { return nil }; return ((e.said.isEmpty ? e.value ?? "" : e.said), f) }
        for (t, _) in texts where t.contains("_") { if let p = read(t) { return p } }
        // One place each, side by side.
        for (t, f) in texts where t.trimmingCharacters(in: .whitespaces) == "_" { if let p = read(texts.filter { abs($0.1.midY - f.midY) < max(4, f.height) && $0.0.trimmingCharacters(in: .whitespaces).count == 1 }.sorted { $0.1.midX < $1.1.midX }.map(\.0).joined(separator: " ")) { return p } }
        for l in s.page.split(separator: "\n") where l.contains("_") { if let p = read(String(l)) { return p } }
        return nil
    }
    func spelled() async -> Result {
        let french = GameScreen.has(GameScreen.words(s), "\\b(pendu|mot|lettres?|devine[rz]?)\\b")
        guard let first = Self.pattern(s, keys: Array(game.keys.values)), first.contains(where: { $0 == nil }) else { return .unread("the hidden word does not show") }
        var brain = Speller(words: WordList.words(first.count, french: french), rare: { french ? [] : WordList.rare(first.count) }, french: french), shown = first, tried: Set<UInt8> = [], n = 0
        while w.live(), n < 26 {
            guard let c = brain.next(shown, tried: tried) else { return .unread("no letter is left") }
            tried.insert(c); let name = String(UnicodeScalar(c)); guard let key = game.keys[name] else { continue }
            let was = s.page + s.elements.map { "\($0.label)\($0.value ?? "")\($0.isOn == true)" }.joined(), m = await press(CGPoint(x: key.midX, y: key.midY), name); if m != .ok { return stop(m, "a letter") }
            n += 1; w.trace("letter \(n): \(name)")
            _ = await wait(700, every: 15) { self.end != nil || self.s.page + self.s.elements.map { "\($0.label)\($0.value ?? "")\($0.isOn == true)" }.joined() != was }
            if let k = GameScreen.letterKeys(s) { game.keys = k }
            let now = Self.pattern(s, keys: Array(game.keys.values))
            if let e = end { return .over(e == 0 ? say("The word is found, with \(n) letters asked.", "Le mot est trouvé, avec \(n) lettres demandées.") : say("The word was not found in time.", "Le mot n'a pas été trouvé à temps.")) }
            if let now, now.count == shown.count { shown = now; if !now.contains(where: { $0 == nil }) { return .over(say("The word is \(text(now)), with \(n) letters asked.", "Le mot est \(text(now)), avec \(n) lettres demandées.")) } }
            else {      // the last letter leaves no blank behind, or the page went on to another word
                return .unread("the hidden word is gone")
            }
        }
        return w.live() ? .unread("no letter helps") : .stopped
    }
    private func text(_ p: [UInt8?]) -> String { String(decoding: p.compactMap { $0 }, as: UTF8.self).uppercased() }

    // MARK: A word written into a field
    /// The marks of a guess, as coloured squares in the page's words.
    static func squares(_ page: String, _ n: Int) -> [[WordGuess.Mark]] {
        page.split(separator: "\n").compactMap { l in
            let m = l.compactMap { c -> WordGuess.Mark? in switch c { case "🟩", "🟦": .right; case "🟨", "🟧": .present; case "⬜", "⬛", "⬜️", "⬛️", "🟥": .absent; default: nil } }; return m.count == n ? m : nil
        }
    }
    func written() async -> Result {
        guard let write = w.write else { return .unread("nothing can be written") }
        let said = GameScreen.words(s), french = GameScreen.has(said, "\\b(devine[rz]?|trouve[rz]?|lettres|mot)\\b"), names = ["four": 4, "five": 5, "six": 6, "seven": 7, "quatre": 4, "cinq": 5, "sept": 7]
        guard let r = said.range(of: GameScreen.lettered, options: .regularExpression), case let t = String(said[r]), let n = t.first?.wholeNumberValue ?? names.first(where: { t.hasPrefix($0.key) })?.value, (3...8).contains(n) else { return .unread("the length is not said") }
        var brain = WordGuess(length: n, french: french), used = 0, refused = 0; guard brain.next() != nil else { return .unread("no words of \(n) letters") }
        let most = said.range(of: "\\b\\d{1,2} (tries|guesses|attempts|chances|essais|tentatives)", options: .regularExpression).flatMap { Int(said[$0].prefix { $0.isNumber }) } ?? 6
        while w.live(), used < max(most, 6) {
            guard let g = brain.next(tries: max(1, most - used)), let f = GameScreen.field(s) else { return .unread("no word or no field") }
            let old = Self.squares(s.page, n).count, m = await write(f.id, g, s); if m != .ok { return stop(m, "the field") }
            var marks: [WordGuess.Mark]?
            _ = await wait(2_500, every: 25) {
                if case let q = Self.squares(self.s.page, n), q.count > old { marks = q.last; return true }
                if let r = self.row(g), r.allSatisfy({ $0.mark != nil }) { marks = r.map { $0.mark! }; return true }
                return self.end == 0
            }
            guard w.live() else { return .stopped }
            if marks == nil, let r = row(g), await photo(), let shot {
                let now = r.compactMap { shot.cell($0.at.insetBy(dx: -$0.at.width * 0.15 - 3, dy: -$0.at.height * 0.05))?.ground }
                if now.count == n, now.contains(where: { GamePicture.hue($0) != .none }) || used > 0 { marks = now.map { Self.mark($0, blue: now.contains { GamePicture.hue($0) == .blue }) } }
            }
            if marks?.allSatisfy({ $0 == .right }) == true || end == 0 { return .over(say("The word is \(g.uppercased()), found in \(used + 1) \(used == 0 ? "guess" : "guesses").", "Le mot est \(g.uppercased()), trouvé en \(used + 1) \(used == 0 ? "essai" : "essais").")) }
            if end == 1 { return .over(say("I did not find the word in time.", "Je n'ai pas trouvé le mot à temps.")) }
            guard let marks else { refused += 1; if refused > 2 { return .unread("the marks cannot be read") }; brain.refuse(g); continue }
            used += 1; w.trace("word \(used): \(g) \(marks.map(\.rawValue))"); brain.learn(g, marks)
        }
        return w.live() ? .over(say("I did not find the word in time.", "Je n'ai pas trouvé le mot à temps.")) : .stopped
    }
}
