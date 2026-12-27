import Foundation
import GlideKit

/// "Click Continue when it appears": one control, named beforehand, pressed the moment it can be. No model is asked in between, and the safety check reviews the press like any other.
enum WhenShown {
    enum Found: Equatable { case none, one(Int), several }
    /// Text on a page is not a button, whatever it says. A word in a picture may be one: nothing else is known about it.
    private static let silent: Set = ["text", "heading", "image", "progress", "field", "textarea", "AXStaticText", "AXHeading", "AXImage", "AXTextField", "AXTextArea"]

    private static let around: Set = ["row", "cell", "group", "list", "table", "outline", "dialog"]
    /// Only the exact name, and only one that is switched on. Two with that name are for the model to tell apart.
    static func find(_ name: String, in s: Snapshot) -> Found {
        let want = Named.fold(name); guard !want.isEmpty else { return .none }
        let named = s.elements.filter { !silent.contains($0.role) && Named.fold($0.label) == want }
        // A row is named after the button in it: the button is meant.
        let all = named.filter { o in !around.contains(o.role) || !named.contains { i in i.id != o.id && !around.contains(i.role) && i.frame.map { o.frame?.contains(CGPoint(x: $0.midX, y: $0.midY)) ?? false } ?? false } }, on = all.filter { !isOff($0, s) }
        return on.isEmpty ? .none : all.count == 1 ? .one(on[0].id) : .several
    }
    /// Where the user is: the page without what stands behind ? or #, or the window's title without its numbers, which count along.
    static func place(_ s: Snapshot) -> String {
        s.address.isEmpty ? "window " + s.window.filter { !$0.isNumber } : "page " + (s.address.split(whereSeparator: { "?#".contains($0) }).first.map(String.init) ?? "")
    }
    /// The line of the control ends with it, after its name and value in quotes.
    static func isOff(_ e: ScreenElement, _ s: Snapshot) -> Bool {
        guard let l = s.text.components(separatedBy: "\n").first(where: { $0.hasPrefix("e\(e.id) ") }) else { return false }
        return l[(l.lastIndex(of: "\"").map { l.index(after: $0) } ?? l.startIndex)...].split(separator: " ").contains("disabled")
    }

    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: "^\\s*(?:please |s'il te plaît,? )?" + p + "[\\s.!]*$", options: .caseInsensitive) }
    private static let quote = "[\"\u{201C}\u{201D}«» ]*", there = "(?:appears?|shows? up|pops? up|comes? up|(?:is )?(?:there|visible|ready|enabled|available|active|clickable|shown|on (?:the )?screen))"
    private static let la = "(?:appara[iî]t|appara[iî]tra|s'affiche|arrive|(?:est|sera) (?:là|visible|prête?|active?|activée?|disponible|affichée?|cliquable))"
    private static let forms = [
        rx("(?:click|press|tap|hit|push)(?: on)?(?: the)? \(quote)(.+?)\(quote)(?: button| link| tab)?,? (?:when|once|as soon as|the moment|the second)(?: it| that)(?:'s)? \(there)(?: please)?"),
        rx("(?:when|once|as soon as|the moment)(?: the)? \(quote)(.+?)\(quote)(?: button| link| tab)? \(there),? (?:then )?(?:click|press|tap|hit|push)(?: on)? it(?: please)?"),
        rx("(?:clique[rz]?|appuie[rz]?|appuyer|presse[rz]?)(?: sur)?(?: le| la| les)?(?: bouton| lien| onglet)? \(quote)(.+?)\(quote),? (?:quand|dès qu'|dès que|aussitôt qu'|lorsqu')\\s*(?:il|elle|ça|le bouton) \(la)"),
        rx("(?:quand|dès que|aussitôt que|lorsque)(?: le| la)?(?: bouton| lien| onglet)? \(quote)(.+?)\(quote) \(la),? (?:clique[rz]?|appuie[rz]?|presse[rz]?)(?:[ -]?(?:dessus|le|la))"),
    ]
    /// The name, when the whole request says this and nothing else.
    static func name(in said: String) -> String? {
        let s = said.replacingOccurrences(of: "\u{2019}", with: "'")
        for f in forms {
            guard let m = f.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range(at: 1), in: s) else { continue }
            let n = String(s[r]).trimmingCharacters(in: .whitespaces), words = Named.fold(n).split(separator: " ").map(String.init)
            // "Click Next and then Pay", "click it" or "click on the first one" need somebody who understands them.
            guard (1...5).contains(words.count), Set(words).isDisjoint(with: ["it", "this", "dessus", "celui", "celle", "celui-ci", "that", "one", "and", "then", "or", "et", "puis", "ou", "ça", "ca", "first", "last", "second", "premier", "dernier", "every", "all", "chaque"]) else { return nil }
            return n
        }
        return nil
    }
}
