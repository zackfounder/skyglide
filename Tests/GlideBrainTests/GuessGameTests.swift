import CoreGraphics
import GlideKit
import XCTest
@testable import GlideBrain

/// A word found letter by letter. Used letters go away, or stay.
private final class SpellPage: FakePage, @unchecked Sendable {
    let word: String, apart: Bool, stays: Bool; var tried: Set<Character> = [], wrong = 0; let most: Int
    init(_ w: String, apart: Bool = false, stays: Bool = false, most: Int = 8, french: Bool = false) { word = w; self.apart = apart; self.stays = stays; self.most = most; super.init(); words = french ? "Le pendu. Devinez le mot, lettre par lettre" : "Hangman. Guess the word one letter at a time" }
    var shown: [String] { word.map { tried.contains($0) ? String($0).uppercased() : "_" } }
    private var keys: [(Character, CGRect)] { "abcdefghijklmnopqrstuvwxyz".enumerated().map { ($1, CGRect(x: 120 + CGFloat($0 % 9) * 60, y: 480 + CGFloat($0 / 9) * 60, width: 50, height: 50)) } }
    override func listed() -> [ScreenElement] {
        let k = keys.filter { stays || !tried.contains($0.0) }.enumerated().map { item(100 + $0, String($1.0).uppercased(), $1.1, "button") }
        return k + (apart ? shown.enumerated().map { item(300 + $0, $1, CGRect(x: 200 + CGFloat($0) * 50, y: 300, width: 40, height: 50)) } : [item(300, shown.joined(separator: " "), CGRect(x: 200, y: 300, width: 400, height: 50))]) + [item(400, "Wrong: \(wrong)", CGRect(x: 200, y: 200, width: 100, height: 20))]
    }
    override func clicked(_ p: CGPoint) { guard let c = keys.first(where: { $0.1.contains(p) })?.0, !tried.contains(c), wrong < most else { return }; tried.insert(c); if !word.contains(c) { wrong += 1; if wrong == most { words += "\nGame over" } } else if word.allSatisfy(tried.contains) { words += "\nYou win!" } }
    var won: Bool { word.allSatisfy(tried.contains) }
}
/// A word game without a keyboard on the page: guesses are written into a field.
private final class WritePage: FakePage, @unchecked Sendable {
    enum Marks { case squares, colours, names }
    let word: String, marks: Marks; var rows: [(String, [Int])] = [], field = "", late: Bool
    init(_ w: String, _ m: Marks, late: Bool = false) { word = w; marks = m; self.late = late; super.init(); words = "Guess the 5-letter word in 6 tries" }
    private func cell(_ r: Int, _ i: Int) -> CGRect { CGRect(x: 250 + CGFloat(i) * 66, y: 160 + CGFloat(r) * 66, width: 60, height: 60) }
    override func listed() -> [ScreenElement] {
        var e = [ScreenElement(id: 1, role: "field", label: "Your guess", value: field, isWeb: true, frame: CGRect(x: 250, y: 90, width: 200, height: 36)), item(2, "Guess", CGRect(x: 470, y: 90, width: 90, height: 36), "button")]
        for (r, w) in rows.enumerated() { for (i, c) in w.0.enumerated() { e.append(item(10 + r * 10 + i, String(c).uppercased() + (marks == .names ? ", " + ["absent", "present", "correct"][w.1[i]] : ""), marks == .names ? cell(r, i) : cell(r, i).insetBy(dx: 18, dy: 12))) } }
        return e
    }
    override func draw(_ c: CGContext) { for (r, w) in rows.enumerated() { for i in 0..<5 { box(c, cell(r, i), marks == .colours ? [0x787C7E, 0xC9B458, 0x6AAA64][w.1[i]] : 0xF7F5F0); text(c, w.0.map { $0.uppercased() }[i], cell(r, i), 32, marks == .colours ? 0xFFFFFF : 0x222222) } } }
    override func pressed(_ k: String) { guard k == "return", field.count == 5, rows.count < 6 else { return }
        let m = WordGuess.marks(Array(field.utf8), for: Array(word.utf8)), v = (0..<5).map { m / [1, 3, 9, 27, 81][$0] % 3 }; rows.append((field, v)); if marks == .squares { words += "\n" + v.map { ["⬜", "🟨", "🟩"][$0] }.joined() }; if field == word { words += "\nCongratulations" }; field = "" }
    func run() async -> GamePlayer.Result { let s = snapshot(); guard let g = GameScreen(s), g.kind == .written else { return .unread("not known") }; var x = world(); x.write = { id, t, _ in guard id == 1 else { return .missed }; self.field = t; self.pressed("return"); return .ok }; return await GamePlayer(g, s, x).play() }
}
final class GuessGameTests: XCTestCase {
    func testFindsAWordLetterByLetter() async {
        for (w, n) in [("bridge", 0), ("castle", 1), ("planet", 2), ("yellow", 3), ("kitchen", 4), ("elephant", 5)] { let p = SpellPage(w, apart: n % 2 == 1, stays: n % 3 == 0), t = Date(), r = await p.play(.spelled, pictures: false); guard case .over = r else { XCTFail("\(w) \(r)"); continue }; print("GUESS \(w): \(p.clicks) letters, \(p.wrong) wrong, \(p.won), \(Int(Date().timeIntervalSince(t) * 1000)) ms"); XCTAssertTrue(p.won, w) }
        let f = SpellPage("maison", french: true); _ = await f.play(.spelled, french: true, pictures: false); XCTAssertGreaterThan(f.clicks, 5)
    }
    /// Words that nobody chose: every fortieth common one of six letters.
    func testMostWordsAreFoundWithSixMistakes() {
        let all = WordList.words(6, french: false), some = stride(from: 7, to: all.count, by: max(1, all.count / 60)).map { Array(all[$0].utf8) }; var won = 0, asked = 0
        for w in some { var b = Speller(words: all, rare: { [] }, french: false), tried: Set<UInt8> = [], bad = 0; while bad < 6, !w.allSatisfy(tried.contains), let c = b.next(w.map { tried.contains($0) ? $0 : nil }, tried: tried) { tried.insert(c); asked += 1; if !w.contains(c) { bad += 1 } }; if w.allSatisfy(tried.contains) { won += 1 } }
        print("GUESS six letters, six mistakes: \(won) of \(some.count), \(asked / max(1, some.count)) letters each"); XCTAssertGreaterThan(won * 10, some.count * 7)
    }
    func testAWordIsWrittenIntoAField() async { for (w, m) in [("crane", WritePage.Marks.squares), ("month", .squares), ("hoard", .colours), ("vivid", .names)] { let p = WritePage(w, m), t = Date(), r = await p.run(); guard case .over = r else { XCTFail("\(w) \(r)"); continue }; print("GUESS field \(w): \(p.rows.count) guesses, \(Int(Date().timeIntervalSince(t) * 1000)) ms"); XCTAssertEqual(p.rows.last?.0, w) } }
    func testKnownOnlyByItsRules() {
        let p = SpellPage("bridge"); XCTAssertEqual(GameScreen(p.snapshot())?.kind, .spelled)
        p.words = "Contacts by first letter"; XCTAssertNil(GameScreen(p.snapshot()), "an index of letters is no game")
        p.words = "Hangman for real money. Place your bet"; XCTAssertNil(GameScreen(p.snapshot()))
        let f = WritePage("crane", .squares); f.words = "Write a 5-letter code to go on"; XCTAssertNil(GameScreen(f.snapshot()))
    }
}
