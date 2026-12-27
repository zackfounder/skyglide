import CoreGraphics
import Foundation

/// A small game on a web page, known by its rules and its parts, never by the name of the site. The safety gate and the player go by the same reading.
public struct GameScreen: Sendable, Equatable {
    public enum Kind: String, Sendable, CaseIterable { case tiles, letters, sudoku, mines, pairs, tictactoe, four
        /// A word found letter by letter, and one whose guesses are written into a field.
        case spelled, written
        /// Somebody has to sit on the other side.
        public var hasOpponent: Bool { self == .tictactoe || self == .four }
    }
    public let kind: Kind
    /// Where the board lies, once it was found.
    public var lattice: Lattice?
    /// The keys drawn on the page: single letters, "enter" and "delete".
    public var keys: [String: CGRect] = [:]

    /// Skyglide's own mark for a board that was found in a picture. No page can make one: roles come from macOS.
    public static let boardRole = "pictureboard"
    public static func mark(_ kind: String, _ l: Lattice) -> ScreenElement {
        ScreenElement(id: -7, role: boardRole, label: "\(kind) \(l.columns) \(l.rows)", isWeb: true, frame: CGRect(x: l.first.x - l.dx / 2, y: l.first.y - l.dy / 2, width: l.dx * CGFloat(l.columns), height: l.dy * CGFloat(l.rows)))
    }
    public static func marked(_ s: Snapshot, _ e: ScreenElement) -> Snapshot {
        var n = Snapshot(app: s.app, window: s.window, elements: s.elements.filter { $0.role != boardRole } + [e], text: s.text, takenAt: s.takenAt)
        n.page = s.page; n.address = s.address; n.links = s.links; n.unnamed = s.unnamed; n.isDrawing = s.isDrawing; return n
    }

    // MARK: Words
    public static func has(_ t: String, _ pattern: String) -> Bool { t.range(of: pattern, options: .regularExpression) != nil }
    public static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).replacingOccurrences(of: "’", with: "'") }
    /// Playing for money is never done here.
    static let price = "[€$£¥]\\s?\\d|\\d\\s?[€$£¥]"
    static let money = "\\b(place (a |your )?bets?|bet now|wagers?|jackpot|casino|cash ?out|stakes?|deposit|parier|paris sportifs|mise minimum|votre mise|ta mise)\\b"
    static let person = "\\b(waiting for (an |your |the other )?(opponent|player)|looking for (an )?opponent|searching for (an )?opponent|opponent found|recherche d'un adversaire|en attente d'un (adversaire|joueur)|ranked match|partie classee|share (this|the) link|partagez? (ce|le) lien|your opponent is|votre adversaire est)\\b"
    static let computer = "\\b((vs\\.?|versus|against|play|beat) (the |a |an )?(computer|bot|ai|cpu|machine|robot)|(contre|battez|bats) (l'|un |le |la )?(ordinateur|ordi|ia|robot|machine)|computer'?s turn|computer (is thinking|thinks|plays|moves)|ai (is thinking|turn)|l'ordinateur (reflechit|joue)|au tour de l'ordinateur)\\b"
    /// Whether the page itself says that a machine plays the other side, and nothing on it speaks of a person.
    static func isMachine(_ t: String) -> Bool { has(t, computer) && !has(t, person) }

    private static func slides(_ t: String) -> Bool { has(t, "\\b(join|merge|combine|combining|slide|fusionne[rz]?|assemble[rz]?)\\b") && has(t, "\\b(tiles?|numbers?|tuiles?|nombres?|chiffres?|2048)\\b") }
    private static func kinds(_ t: String) -> [Kind] {
        var k: [Kind] = []
        if slides(t) || has(t, "\\b2048\\b") && has(t, "\\b(score|best|meilleur)\\b") && has(t, "\\b(new game|restart|undo|nouvelle partie|recommencer|annuler)\\b") { k.append(.tiles) }
        if has(t, "\\bsudoku\\b") || has(t, "\\b(rows?|lignes?)\\b") && has(t, "\\b(columns?|colonnes?)\\b") && has(t, "\\b(1 (to|through|a) 9|1-9)\\b") { k.append(.sudoku) }
        if has(t, "\\b(mines?|bombs?|bombes?|minesweeper|demineur)\\b"), has(t, "\\b(flags?|flagged|drapeaux?|uncover|reveal|minesweeper|demineur|decouvrir)\\b") { k.append(.mines) }
        if has(t, "\\b(memory|pairs?|paires?|matching)\\b"), has(t, "\\b(cards?|cartes?|flip|match|retourne[rz]?|tiles?)\\b") { k.append(.pairs) }
        if has(t, "\\b(tic[ -]?tac[ -]?toe|noughts and crosses|morpion|(3|three|trois) (in a row|a la suite|d'affilee))\\b") { k.append(.tictactoe) }
        if has(t, "\\b(connect (four|4)|puissance (4|quatre)|(4|four|quatre) (in a row|a la suite|d'affilee|alignes))\\b") { k.append(.four) }
        return k
    }
    /// Everything the page says, without its links: "Play against the computer" in a menu says nothing about this game.
    public static func words(_ s: Snapshot) -> String {
        let t = s.page.isEmpty ? s.elements.filter { $0.isWeb || $0.isFromPicture }.map { $0.said.isEmpty ? $0.value ?? "" : $0.said }.joined(separator: "\n") : s.page
        return fold(s.elements.filter { $0.isWeb && ["link", "button", "tab", "menuitem"].contains($0.role) && $0.label.count > 9 }.reduce(t) { $0.replacingOccurrences(of: $1.label, with: " ") })
    }

    /// A page that speaks of a chess game, for a board without letters along its edges.
    public static func isChess(_ s: Snapshot) -> Bool { let t = fold(s.window + " " + s.page); return has(t, "\\b(chess|echecs|stockfish)\\b") }

    // MARK: Reading
    public init?(_ s: Snapshot) { guard let g = Self.all(s).first else { return nil }; self = g }
    /// Every game this page could be, the surest first.
    public static func all(_ s: Snapshot) -> [GameScreen] {
        let t = words(s); guard t.count < 60_000, !has(t, money) else { return [] }; let priced = has(t, price)
        var out: [GameScreen] = []; let keys = keyboard(s)
        if let keys { var g = GameScreen(.letters); g.keys = keys; out.append(g) }
        else if has(t, spelling), let k = letterKeys(s) { var g = GameScreen(.spelled); g.keys = k; out.append(g) }
        else if has(t, "\\b(guess|devine[rz]?|trouve[rz]?)\\b"), has(t, lettered), field(s) != nil { out.append(GameScreen(.written)) }
        out += kinds(t).filter { !$0.hasOpponent || isMachine(t) }.map(GameScreen.init)
        if out.contains(where: { $0.kind == .tiles }), !slides(t), !names2048(s) { out.removeAll { $0.kind == .tiles } }
        // A price beside a 2048 is an advert: that game takes four arrow keys and nothing else.
        if priced { out.removeAll { $0.kind != .tiles } }
        // The mark counts only together with the words of the same game.
        if let m = s.elements.first(where: { $0.role == boardRole }), let f = m.frame, case let p = m.label.split(separator: " "), p.count == 3, let c = Int(p[1]), let r = Int(p[2]), c > 0, r > 0, let i = out.firstIndex(where: { $0.kind.rawValue == p[0] }) { let l = Lattice(f, columns: c, rows: r); out[i].lattice = l
            // The number keys beside a sudoku.
            if out[i].kind == .sudoku { for e in s.elements where e.isWeb && e.role == "button" { if let n = Int(e.said.trimmingCharacters(in: .whitespaces)), (1...9).contains(n), let f = e.frame, f.width < 200, l.index(CGPoint(x: f.midX, y: f.midY)) == nil { out[i].keys["\(n)"] = f } } }
            // The panel after 2048 lies on the board and asks whether to go on.
            if out[i].kind == .tiles { let won = ends(s)[0] > 0; for e in s.elements where e.isWeb && ["button", "text", "group"].contains(e.role) { if let f = e.frame, l.frame.contains(CGPoint(x: f.midX, y: f.midY)), f.height < l.dy * 1.2, goesOn(e.said.isEmpty ? e.value ?? "" : e.said, won) { out[i].keys["on"] = f } } }
            out.insert(out.remove(at: i), at: 0)
        }
        return out
    }
    private init(_ k: Kind) { kind = k }
    /// The same for the player, which also knows what the user asked for: "play 2048" on a page that carries this name, even when its few words say nothing about tiles.
    public static func all(_ s: Snapshot, named said: String) -> [GameScreen] {
        let g = all(s); guard !g.contains(where: { $0.kind == .tiles }), has(said, "2048"), names2048(s), !has(words(s), money) else { return g }
        return g + [GameScreen(.tiles)]
    }
    /// A page that is a 2048 itself, by its address, its title or its heading. One that only links to it, or speaks of it, is not.
    public static func names2048(_ s: Snapshot) -> Bool {
        if has(s.window + " " + s.address.prefix { $0 != "?" && $0 != "#" }, "2048") { return true }
        let on = s.elements.filter { $0.isWeb && has($0.said.isEmpty ? $0.value ?? "" : $0.said, "\\b2048\\b") }
        return on.isEmpty ? has(String(s.page.prefix(4_000)), "\\b2048\\b") : on.contains { $0.role != "link" && has(fold($0.said.isEmpty ? $0.value ?? "" : $0.said).trimmingCharacters(in: .whitespacesAndNewlines), "^(play |the |jouer a )?2048\\b.{0,30}$") }
    }
    /// The site's words for a lost game, alone in one element.
    public static func isEnd(_ t: String) -> Bool { t.count < 30 && has(fold(t), endings[1].pattern) }

    /// What names each game in a request. A new game gets a line here, and those of its words that say nothing alone go into `vague`.
    static let own: [Kind?: String] = [
        .tiles: "2048 tile tiles tuile tuiles thousand forty eight mille quarante huit number numbers",
        .letters: "word words wordle mot mots letters",
        .sudoku: "sudoku",
        .mines: "mine mines minesweeper demineur sweeper",
        .pairs: "memory pair pairs paires card cards cartes concentration",
        .tictactoe: "tic tac toe tictactoe morpion noughts crosses",
        .four: "connect four 4 puissance quatre",
        nil: "chess echecs echec lichess stockfish blitz bullet rapid checkmate mate black white noirs blancs",
    ]
    static let vague = list("number numbers word words mot mots four eight forty white black 4")
    private static func list(_ s: String) -> Set<String> { Set(s.split(whereSeparator: \.isWhitespace).map(String.init)) }
    /// Words that point at the game in front.
    private static let front = list("this here ce cet cette ici")
    /// Words around a game that name none: which one, how well, how long, and where the page is open.
    private static let loose = list("""
        that it its the a an my your our me us you please now again more one ones another new next last first time times any some all whole complete entire current open free online of to in on at with by and or
        ca cela le la les un une des du de l d m moi nous toi s il te plait vous maintenant encore autre nouveau nouvelle prochain prochaine premier premiere dernier derniere sur dans tout toute
        game games puzzle puzzles board page match level round rounds move moves turn turns jeu jeux partie parties grille plateau niveau manche manches coup coups
        against computer bot ai opponent contre ordinateur adversaire win score scores points high higher highest best better well good great nice fun perfect easy hard quick fast slow short long full small big little bit while hard possible
        meilleur meilleure mieux bien bon bonne vite facile difficile rapide petit petite grand grande court courte longue fois peu gagner fond max maximum
        perfectly carefully quickly slowly properly seriously really actually automatically autonomously continuously intelligently optimally completely entirely fully normally strategically smartly efficiently patiently safely flawlessly brilliantly nicely endlessly constantly repeatedly correctly wisely alone yourself forever nonstop just
        parfaitement prudemment rapidement lentement serieusement vraiment automatiquement correctement intelligemment completement normalement patiemment calmement seul seule toujours
        second seconds minute minutes min mins hour hours day seconde secondes heure heures
        chrome safari strawberry arc firefox edge brave browser navigateur tab onglet site website
        """)
    /// Whether a request to play means the game in front. "Play this" does, and so does its name, or no name at all. "Play Krillion" over an open 2048 means another one. `kind` nil stands for chess.
    public static func isMeant(_ said: String, _ kind: Kind?, _ s: Snapshot) -> Bool {
        let t = fold(said), mine = list(own[kind] ?? ""); func words(_ x: Substring) -> [String] { x.split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        if !mine.subtracting(vague).isDisjoint(with: words(t[...])) { return true }
        let here = " " + words(fold(s.window + " " + s.address + " " + s.page.prefix(6_000))[...]).joined(separator: " ") + " "
        /// What stands after the verb, up to where a new thought begins: how long, how well, until when.
        func after(_ verbs: String) -> [[String]] {
            guard let r = try? NSRegularExpression(pattern: "\\b(?:\(verbs))\\b((?:(?!\\b(?:and|then|until|till|as|so|but|for|like|with|without|during|than|because|if|when|while|et|puis|jusqu|mais|pendant|comme|avec|sans|durant|si|quand|\(verbs))\\b)[^,.;:!?\n])*)") else { return [] }
            return r.matches(in: t, range: NSRange(t.startIndex..., in: t)).compactMap { Range($0.range(at: 1), in: t).map { words(t[$0]) } }
        }
        func names(_ w: [String]) -> [String] { w.filter { $0.count > 1 && !loose.contains($0) && !front.contains($0) && (Int($0) == nil || $0 == "2048") } }
        func isHere(_ w: String) -> Bool { mine.contains(w) || w.count > 2 && here.contains(" " + w + " ") }
        let played = after("play|win|beat|solve|joue[rz]?|gagne[rz]?|bats|resous|resoudre")
        if played.contains(where: { !front.isDisjoint(with: $0) }) { return true }
        // "Open Krillion and play it"
        if after("open|launch|visit|go to|ouvre|lance|visite|va sur").map(names).contains(where: { !$0.isEmpty && !$0.contains(where: isHere) }) { return false }
        let named = played.map(names).filter { !$0.isEmpty }; return named.isEmpty || named.contains { $0.contains(where: isHere) }
    }
    private static func goesOn(_ t: String, _ won: Bool) -> Bool { has(fold(t).trimmingCharacters(in: .whitespacesAndNewlines), won ? "^(keep (going|playing)|play on|continue( playing)?|continuer( a jouer| la partie)?)[!.]?$" : "^(keep (going|playing)|continue playing|continuer a jouer)[!.]?$") }

    /// All 26 letters, a key that enters and one that deletes: a keyboard drawn on the page. Only word games have one.
    public static func keyboard(_ s: Snapshot) -> [String: CGRect]? {
        let web = s.elements.filter { $0.isWeb && $0.frame != nil && $0.frame!.width < 200 && $0.frame!.height < 120 }
        for buttons in [true, false] {
            var k: [String: CGRect] = [:]
            for e in web where buttons ? e.role == "button" : e.role == "text" || e.role == "button" || e.role == "image" {
                let w = fold(e.said).split { !$0.isLetter && $0 != "⌫" && $0 != "↵" && $0 != "⏎" }.map(String.init); guard let a = w.first, w.count <= 4 else { continue }
                let letter = a.count == 1 && a.first!.isASCII && a.first!.isLetter ? a : ["add", "letter", "key", "lettre", "touche"].contains(a) && w.count > 1 && w[1].count == 1 ? w[1] : nil
                let name = letter ?? (["enter", "entree", "submit", "valider", "return", "↵", "⏎"].contains(a) ? "enter" : ["delete", "backspace", "effacer", "supprimer", "back", "del", "⌫"].contains(a) ? "delete" : nil)
                // The letters of the guesses stand above the keys.
                if let name { if let old = k[name], old.midY >= e.frame!.midY { continue }; k[name] = e.frame! }
            }
            if k.count == 28 { return k }
        }
        return nil
    }

    static let spelling = "\\b(hangman|pendu|(guess|find|spell) (the |a )?(hidden |secret |missing )?(word|letters?)|devine[rz]? (le|un|les) (mot|lettres?)|trouve[rz]? (le|un) mot|(wrong|incorrect|missed) (guesses|letters)|(mauvaises )?lettres (fausses|ratees|manquantes))\\b"
    /// "a word of 5 letters", "5-letter word".
    public static let lettered = "\\b(\\d|four|five|six|seven|quatre|cinq|sept)[ -]?(letters?|lettres?)\\b"
    /// Letters to press, one by one, with no key that enters a word. Used ones may be gone, so not all have to be there.
    public static func letterKeys(_ s: Snapshot) -> [String: CGRect]? {
        var k: [String: CGRect] = [:]
        for e in s.elements where e.isWeb && e.role == "button" { if let f = e.frame, f.width < 120, f.height < 120, case let t = fold(e.said).trimmingCharacters(in: .whitespacesAndNewlines), t.count == 1, let c = t.first, c.isASCII, c.isLetter { if k[t] != nil { return nil }; k[t] = f } }
        return k.count >= 8 ? k : nil
    }
    /// The one field of the page that a word can be written into.
    public static func field(_ s: Snapshot) -> ScreenElement? {
        let f = s.elements.filter { $0.isWeb && ["AXTextField", "AXTextArea"].contains($0.axRole) && $0.frame != nil }; return f.count == 1 ? f[0] : nil
    }

    /// Whether a click here is a move in this game: on its board or on one of its keys, and on nothing that has a job of its own.
    public func isMove(_ p: CGPoint, _ s: Snapshot) -> Bool {
        guard lattice?.index(p) != nil || keys.values.contains(where: { $0.contains(p) }) else { return false }
        return !s.elements.contains { ["link", "popup", "menubutton", "menuitem", "textarea"].contains($0.role) && $0.frame?.contains(p) == true }
    }

    /// The keys of a word game carry names such as "enter" and "delete", which elsewhere do more.
    public func isKey(_ e: ScreenElement) -> Bool { (kind == .letters || kind == .tiles) && e.label.count <= 20 && keys.values.contains { $0 == e.frame } }

    /// "Play and don't stop" says no to stopping, not to playing.
    public static func withoutUrging(_ t: String) -> String {
        t.replacingOccurrences(of: "(?i)\\b(don['’]?t|do not|never|without)( ever)? (stop(ping)?|quit(ting)?|paus(e|ing)|giv(e|ing) up)\\b|\\b(ne |n['’])(t['’]|vous )?(arr[eê]te[rz]?|abandonne[rz]?|l[aâ]che[rz]?)( pas| jamais)|\\bne (jamais |pas )?(t['’]|s['’])?arr[eê]ter\\b|\\bsans (jamais )?(t['’]|s['’]|vous )?arr[eê]ter\\b", with: " ", options: .regularExpression)
    }

    // MARK: The end
    private static let endings: [(won: Bool?, pattern: String)] = [
        (true, "\\b(you win|you won|you've won|you did it|you solved|congratulations|well done|solved!|bravo|felicitations|gagne|vous avez gagne|tu as gagne|x wins|o wins|player wins)\\b"),
        (false, "\\b(game over|you lose|you lost|you died|computer wins|computer won|better luck|perdu|partie terminee|fin de (la )?partie|l'ordinateur a gagne)\\b"),
        (nil, "\\b(it's a (draw|tie)|draw!|tie game|match nul|egalite)\\b"),
    ]
    /// How often each kind of ending is named. The rules may name one too, so only a new mention counts.
    public static func ends(_ s: Snapshot) -> [Int] {
        let t = fold(s.page.isEmpty ? s.elements.map(\.said).joined(separator: "\n") : s.page), r = NSRange(t.startIndex..., in: t)
        return endings.map { e in (try? NSRegularExpression(pattern: e.pattern))?.numberOfMatches(in: t, range: r) ?? 0 }
    }
}
