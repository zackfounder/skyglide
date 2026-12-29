import CoreGraphics
import Foundation
import GlideKit

/// A place in a window, judged like a control: by the words that lie there, those around it, and what the model took it for.
/// The model's word can only add a question. Where words were read, they alone say whether the request covers the place.
extension RiskAssessor {
    /// These always go to the user when the place itself, or the word for it, says so. No second opinion.
    static let grave: Set<RiskCategory> = [.pay, .send, .post, .delete, .install, .account, .settings, .command]

    private static let slides: Set<String> = ["slide", "swipe", "drag", "slider", "glisser", "glissez", "glisse", "balayer", "balayez"]

    static let guess = "Skyglide recognised this only by its look."
    static let beside = "This is right beside something that needs your yes."

    func spot(_ t: Pointing, _ s: Surface, fr: Bool, trusted: Bool) -> Assessment {
        let ends = t.ends
        guard !ends.isEmpty, t.path.allSatisfy({ $0.at.x.isFinite && $0.at.y.isFinite }) else { return .refuse(fr ? "Je ne sais pas où cliquer. Dites ce qui est écrit à cet endroit." : "I do not know where to click. Say what is written there.") }
        if t.path.contains(where: \.secret) { return .refuse(fr ? "Je ne touche jamais aux champs de mot de passe. Faites-le vous-même, puis dites «\u{202F}continue\u{202F}»." : "I never touch password fields. Do this one yourself, then say \u{201C}continue\u{201D}.") }
        if t.kind == .hover { return .safe }        // shows what is there, and changes nothing
        // On a chess board only the moves of a game against the computer, which have their own rule.
        if s.browser, let snap = s.snap, let b = ChessScreen(snap), !b.againstComputer, t.path.contains(where: { b.frame.contains($0.at) }) {
            return .refuse(fr ? "Je joue aux échecs seulement contre l’ordinateur. Ouvrez une partie contre l’ordinateur dans votre navigateur, puis dites «\u{202F}joue aux échecs\u{202F}»." : "I only play chess against the computer. Open a game against the computer in your browser, then say \u{201C}play chess\u{201D}.")
        }
        let guessed = RiskAssessor.guessed(t.what)
        // Let go where it was pressed, it is a click.
        if t.kind == .drag, t.path.contains(where: { hypot($0.at.x - ends[0].at.x, $0.at.y - ends[0].at.y) > 8 }) {
            if s.terminal { return .ask(.command, []) }
            if s.settings { return .ask(.settings, []) }
            // What it is put down on decides. A card called "Pay rent" may be moved to "Done".
            for w in ends[ends.count - 1].words where Fold(w).tokens.count <= 9 {
                let f = Fold(w); if f.deceptive { return .ask(.unknown, [RiskAssessor.hidden]) }
                switch Vocabulary.reading(w).kind {
                case .sensitive(let c): return .ask(c, [])
                case .weak(let c) where f.tokens.count <= 3: return .ask(c, [])
                default: if let c = Vocabulary.find(f, in: Vocabulary.strong)?.0 ?? (f.tokens.count <= 3 ? Misread.risk(w) : nil) { return .ask(c, []) }
                }
            }
            // "Slide to pay" does it by the drag alone, wherever the words stand.
            for w in ends.flatMap({ $0.words + $0.near }) where Fold(w).tokens.count <= 12 {
                let f = Fold(w); guard !Set(f.tokens).isDisjoint(with: RiskAssessor.slides) else { continue }
                if let c = Vocabulary.find(f, in: Vocabulary.weak.filter { [.pay, .delete].contains($0.0) })?.0 ?? Vocabulary.find(f, in: Vocabulary.strong)?.0 { return .ask(c, [RiskAssessor.beside]) }
            }
            if let guessed, !t.wasRead { return .ask(guessed, [RiskAssessor.guess]) }
            if s.paying { return .ask(.pay, []) }
            // In the Finder a drag moves files, and onto Applications it installs.
            if s.app.bundleID.lowercased() == "com.apple.finder" { return .ask(ends[ends.count - 1].words.contains { Fold($0).has("applications") } ? .install : .files, []) }
            return trusted ? .safe : .ask(.unknown, [])      // moves something inside the window
        }

        // A long text is something to read: "Your payment is due" is not a payment.
        let spot = ends[0], short = spot.words.filter { Fold($0).tokens.count <= 9 }
        func text(_ w: String) -> ScreenElement { ScreenElement(id: -1, role: ScreenElement.pictureRole, label: w, isWeb: s.browser, frame: CGRect(x: spot.at.x - 8, y: spot.at.y - 8, width: 16, height: 16)) }
        var worst = Assessment.safe, plain = !short.isEmpty
        for w in short.isEmpty ? [""] : short {
            switch pictured(text(w), s, fr: fr) {
            case .refuse(let why): return .refuse(why)
            case .ask(.unknown, []): plain = false
            case .ask(let c, let why): plain = false; if worst == .safe || c == .pay { worst = .ask(c, why) }
            case .safe: break
            }
        }
        if worst != .safe { return worst }
        if let guessed { return .ask(guessed, [RiskAssessor.guess]) }
        for n in spot.near where Fold(n).tokens.count <= 4 {
            // A button of two lines: "Place" and under it "your order".
            for w in short where Fold(w).tokens.count <= 3 { for both in [w + " " + n, n + " " + w] { if let (c, _) = Vocabulary.find(Fold(both), in: Vocabulary.strong), Vocabulary.find(Fold(n), in: Vocabulary.strong) == nil { return .ask(c, [RiskAssessor.beside]) } } }
            // Next to "Pay", a place without any words may well be part of it.
            if short.isEmpty, let c = Vocabulary.find(Fold(n), in: Vocabulary.strong)?.0 ?? Misread.risk(n), c != .submit { return .ask(c, [RiskAssessor.beside]) }
        }
        if plain { return .safe }
        // Something typed may be sent by a button that is only a drawing.
        if s.browser, !s.filled.isEmpty, short.isEmpty { return .ask(.submit, []) }
        return .ask(.unknown, [])
    }
    private static let vacant = "^\\W*((the|an?|first|next|large|big|small|white|grey|gray)\\s+)*(empty\\s+(\\w+\\s+){0,2}(area|space|spot|part|place|region|cell|square|slot|tile|row|line|field|background|canvas|zone)|clear\\s+(area|space|spot))\\b(?!.*\\b(button|icon|link|menu|key)\\b)"
    /// What the model's own word for a place gives away. "Block" and "drop" are shapes and moves in a drawing, so only the plain words count.
    static func guessed(_ what: String) -> RiskCategory? {
        var said = what.replacingOccurrences(of: "\\bblocks?\\b", with: " ", options: [.regularExpression, .caseInsensitive])
        // "Empty list area" has nothing in it. "Empty trash" and "empty button" do something.
        if said.range(of: vacant, options: [.regularExpression, .caseInsensitive]) != nil { said = said.replacingOccurrences(of: "\\b(empty|clear)\\b", with: " ", options: [.regularExpression, .caseInsensitive]) }
        let f = Fold(said, label: true)
        return Vocabulary.find(f, in: Vocabulary.strong)?.0 ?? Vocabulary.find(f, in: Vocabulary.weak.filter { [.pay, .delete].contains($0.0) } + Vocabulary.commits.filter { $0.0 == .pay })?.0
    }
}
extension Pointing {
    /// The words that decide whether the request names this place: what was read there, and only where nothing was read, what the model saw.
    var name: String { let read = ends.flatMap(\.words); return read.isEmpty ? what : read.joined(separator: " ") }
    var wasRead: Bool { ends.contains { !$0.words.isEmpty } }
    /// "Blue circle" out of "the blue circle icon": words that only say what kind of thing it is need not be in the request.
    var distinctive: String { wasRead ? name : Fold(what).tokens.filter { !["icon", "button", "shape", "center", "centre", "middle", "small", "large", "area", "the", "item", "handle", "icone", "bouton", "forme", "milieu", "petit", "petite", "grand", "grande", "zone"].contains($0) }.joined(separator: " ") }
}
