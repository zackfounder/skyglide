import CoreGraphics
import Foundation
import GlideKit

extension Gate {
    /// Whether the picture of a window may be read, from what its ordinary look says. Never of a blocked app or site.
    /// Nor where a saved password or key was put or stands. Every camera asks here, also the ones for games that do not look through the shield.
    /// A browser that does not say where it is could be showing a bank, so then it is no.
    public func mayPicture(_ s: Snapshot) -> Bool {
        guard !isBlocked(s.app), policy.blockedSite(in: s) == nil, shield.mayPicture(s) else { return false }
        let hosts = [Surface.host(of: s), s.address.isEmpty ? nil : URLComponents(string: "https://" + s.address)?.host].compactMap { $0 }
        return hosts.isEmpty ? !Surface.isBrowser(s.app) : !hosts.contains(where: policy.blocksHost)
    }
}

extension RiskAssessor {
    /// A text read from a picture. Nobody says whether it is a button, so none of the exceptions for known controls hold,
    /// no app counts as calm, and only words that are plainly harmless go through without a question.
    func pictured(_ e: ScreenElement, _ s: Surface, fr: Bool) -> Assessment {
        let note = fr ? "Ce texte vient d'une image de la fenêtre. Il peut contenir une petite erreur." : "This text was read from a picture of the window. It can hold a small mistake."
        let (kind, _, f) = Vocabulary.reading(e.label)
        if Secrets.isSecureField(role: "", label: e.label) { return .refuse(fr ? "Je ne touche jamais aux champs de mot de passe, de carte ou de code. Faites-le vous-même, puis dites «\u{202F}continue\u{202F}»." : "I never touch password, card or code fields. Do this one yourself, then say \u{201C}continue\u{201D}.") }
        func ask(_ c: RiskCategory) -> Assessment { .ask(c, f.deceptive ? [RiskAssessor.hidden, note] : [note]) }
        if s.terminal { return ask(.command) }
        if RiskAssessor.programs.contains(where: { e.label.lowercased().hasSuffix("." + $0) }) { return ask(.install) }
        switch kind { case .sensitive(let c), .weak(let c): return ask(c); default: break }
        // "Pav now" and "Deiete" are what a risky word looks like after a small reading mistake.
        if let c = Misread.risk(e.label) { return ask(c) }
        // A button of several lines comes as several texts: "Place" and under it "your order".
        if let snap = s.snap, let c = Misread.block(e, in: snap) { return ask(c) }
        if f.deceptive { return ask(.unknown) }
        if s.settings { return ask(.settings) }
        // Where something is written or paid, the fields are out of sight, so even "Next" may carry it out.
        if s.paying { return ask(.pay) }
        if s.composing || s.chat { return ask(.send) }
        if s.store { return ask(.install) }
        if s.account { return ask(.account) }
        if s.shop || s.social { return .ask(.unknown, [note]) }
        // "OK" and "Continue" do what the words around them say, as with a real button.
        if kind == .confirm, let c = context(e, s) ?? (s.snap.map { Surface.near(e, in: $0).contains { !Secrets.hits(Surface.price, $0.label).isEmpty } } == true ? .pay : nil) {
            return .ask(c, [fr ? "Ce texte dit seulement « \(Fold.visible(e.label)) ». Regardez ce qu'il va faire." : "The text only says \"\(Fold.visible(e.label))\". Look at what it will do.", note])
        }
        return kind == .harmless ? .safe : .ask(.unknown, [])       // without a reason, so the user's own words or the second opinion can settle it
    }
    static let programs: Set<String> = ["dmg", "pkg", "mpkg", "app", "command", "terminal", "mobileconfig", "scpt", "workflow", "shortcut", "sh", "exe", "jar"]
}

enum Misread {
    /// Letters that text recognition takes for one another fall together.
    static func bones(_ s: String) -> String {
        var t = Fold(s).text
        for (a, b) in [("rn", "m"), ("vv", "w"), ("cl", "d")] { t = t.replacingOccurrences(of: a, with: b) }
        return String(t.map { ["v": "y", "i": "l", "1": "l", "j": "l", "0": "o", "5": "s", "8": "b", "9": "g", "q": "g"][$0] ?? $0 })
    }
    private static let risky: [(RiskCategory, [String])] = Vocabulary.strong.map { ($0.0, $0.1.map(bones)) }
    static func risk(_ label: String) -> RiskCategory? {
        let t = " \(bones(label.replacingOccurrences(of: "|", with: "l").replacingOccurrences(of: "!", with: "i"))) "
        return risky.first { $0.1.contains { t.contains(" \($0) ") } }?.0
    }
    /// The risk of what this text says together with the lines above and below it and the words beside it, when they stand close enough to be one button.
    static func block(_ e: ScreenElement, in s: Snapshot) -> RiskCategory? {
        let all = s.elements.filter { $0.isFromPicture && $0.id != e.id }
        /// The next text in one direction. `across` is for words on the same line.
        func next(_ a: ScreenElement, _ way: CGFloat, across: Bool) -> ScreenElement? {
            guard let f = a.frame, f.height > 0 else { return nil }
            return all.first { o in
                guard let g = o.frame, g.height > 0, max(f.height, g.height) < 1.6 * min(f.height, g.height) else { return false }
                if across { let gap = way > 0 ? g.minX - f.maxX : f.minX - g.maxX; return abs(f.midY - g.midY) < f.height / 2 && gap > -0.5 * f.height && gap < 1.2 * f.height }
                let gap = way > 0 ? g.minY - f.maxY : f.minY - g.maxY
                return abs(f.midX - g.midX) < max(f.width, g.width) / 2 && gap > -0.5 * f.height && gap < 0.5 * f.height && (g.midY - f.midY) * way > 0
            }
        }
        for across in [false, true] {
            var before: [ScreenElement] = [], after: [ScreenElement] = []
            while before.count < 2, let n = next(before.first ?? e, -1, across: across) { before.insert(n, at: 0) }
            while after.count < 2, let n = next(after.last ?? e, 1, across: across) { after.append(n) }
            let row = (before + [e] + after).map(\.label), i = before.count
            for a in 0...i { for b in i..<row.count where b > a {
                let t = row[a...b].joined(separator: " ")
                if case .sensitive(let c) = Vocabulary.reading(t).kind { return c }
                if let c = risk(t) { return c }
            } }
        }
        return nil
    }
}
