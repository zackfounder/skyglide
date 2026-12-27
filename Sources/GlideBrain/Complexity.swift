import Foundation

/// A free, instant guess at which model should lead. The fast model can still answer "defer".
enum Complexity {
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
    private static func count(_ r: NSRegularExpression, _ s: String) -> Int { r.numberOfMatches(in: s, range: NSRange(s.startIndex..., in: s)) }

    private static let condition = rx("(^|[\\s,.;])(if|unless|otherwise|depending on|whichever|si|sinon|sauf si|selon)\\s|(^|\\s)s['\u{2019}]il")
    private static let math = rx("\\b(percent|per cent|pour ?cent|tax|vat|tva|average|moyenne|sum of|add up|total of|somme|difference between|convert|convertis)\\b|\\d\\s?%")
    private static let calc = rx("\\b(calculate|compute|calcule[rz]?|times|minus|divided by|multiplied|plus|moins|fois|divisé|calculator|calculatrice)\\b|\\d\\s*[+*/×÷-]\\s*\\d")
    private static let bulk = rx("\\b(each|every|everything|all (the|my)|chaque|tous|toutes|tidy|organi[sz]e|range[rz]?|trie[rz]?|compare|summari[sz]e|résume[rz]?)\\b")
    private static let step = rx("\\b(then|and then|after that|next(?! (mon|tues|wednes|thurs|fri|satur|sun)day| (week|weekend|month|year|summer|winter|spring|one|episode|video|song|page|train|flight|meeting|event)\\b)|finally|puis|ensuite|après|enfin)\\b")
    private static let order = rx("\\b(then|after|next|once|when|until|before|first|wait|finally|puis|ensuite|après|dès que|quand|jusqu'à|avant|d'abord|attends|attendez|attendre|enfin)\\b")
    private static let quotes = "[\"\u{201C}«][^\"\u{201D}»]*[\"\u{201D}»]"
    /// The request says what comes first, so a step waits until the one before it can be seen.
    static func isOrdered(_ s: String) -> Bool { count(order, s.replacingOccurrences(of: quotes, with: "", options: .regularExpression)) > 0 }
    private static let named = rx("\\b(wait|pause|attends|attendez|attendre)( for| pendant)? (\\d{1,2}([.,]\\d)?|an?|one|une?) ?(s|secs?|seconds?|secondes?)\\b")
    /// The seconds a request wants between two steps. Longer ones are the model's to plan.
    static func pause(_ s: String) -> Double? {
        guard let m = named.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range(at: 3), in: s) else { return nil }
        let n = Double(s[r].replacingOccurrences(of: ",", with: ".")) ?? 1
        return n <= 10 ? n : nil
    }
    private static let join = rx(",|;|\\b(and|et)\\b")
    private static let place = rx("\\b(in|into|from|to|using|with|dans|depuis|vers|avec|sur)\\s+(my |the |mon |ma |la |le |l['\u{2019}])?(textedit|calculator|calculatrice|notes|mail|safari|chrome|finder|calendar|calendrier|reminders|rappels|messages|pages|numbers|keynote|slack|notion|preview|aperçu|music|musique|maps|plans|figma|xcode|terminal|word|excel|powerpoint|outlook|this page|cette page|page|spreadsheet|tableau)\\b")

    private static let app = rx("\\b(textedit|calculator|calculatrice|safari|chrome|finder|calendar|calendrier|rappels|reminders|keynote|slack|spotify|figma|xcode|whatsapp|discord|telegram|notion|obsidian|notes|mail|messages|system settings|réglages système)\\b")
    /// The single app a request names, or nil when it names none or several.
    static func onlyApp(_ s: String) -> String? {
        let quoted = s.replacingOccurrences(of: "[\"\u{201C}«][^\"\u{201D}»]*[\"\u{201D}»]", with: "", options: .regularExpression)
        let bare = quoted.split(separator: ":", maxSplits: 1).first.map(String.init) ?? quoted      // what follows a colon is text to type
        let found = Set(app.matches(in: bare, range: NSRange(bare.startIndex..., in: bare)).compactMap { Range($0.range, in: bare).map { bare[$0].lowercased() } })
        return found.count == 1 ? found.first.map { $0 == "chrome" ? "Google Chrome" : $0 } : nil
    }

    private static let loop = rx("\\b(again and again|over and over|(full|whole|entire) game|play (the|this|that|a) [a-z ]{0,20}game|keep (doing|playing|going|trying)|until (the end|it ends|it is over|i say|you (win|lose))|encore et encore|sans arrêt|toute la partie|joue[rsz]? (à|au|une))\\b")
    private static let rhythm = rx("\\b(every|each|per (second|minute)|until|while|repeat(edly)?|times|chaque|tou(s|tes) les|jusqu|pendant|fois|répète[rz]?)\\b|\\bjusqu['\u{2019}]")
    /// "Every 30 seconds", "until I say stop": the user asked for the same thing again and again.
    static func hasRhythm(_ s: String) -> Bool { count(rhythm, s) > 0 || repeats(s) || pause(s) != nil }
    private static let ending = rx("\\b(wait|attends|attendez|attendre)\\b[^.;]{0,40}(\\b(until|till|for (it|this|that|the .{1,40}) to|que|la fin)\\b|\\bjusqu)|\\b(once|when|as soon as|dès que|quand|lorsque|une fois que) (the|my|this|le|la|les|l['\u{2019}]|mon|ma|ce|cette)\\b[^.;,]{0,60}\\b(finished|finishes|done|complete[ds]?|over|ended|ready|loaded|fini|finie|finis|terminée?s?|prête?s?|chargée?s?)\\b")
    private static let again = rx("\\b(every|each|times|keep|while|repeat(edly)?|chaque|tou(s|tes) les|fois(?! (que|fini|finie|terminée?))|pendant|répète[rz]?)\\b")
    /// "Wait until the export is finished, then close it": the user knows that this may take long, and nothing is to be done meanwhile.
    static func waitsForTheEnd(_ s: String) -> Bool { let bare = s.replacingOccurrences(of: quotes, with: "", options: .regularExpression); return count(ending, bare) > 0 && count(again, bare) == 0 }
    /// The same few steps many times, such as a game.
    static func repeats(_ s: String) -> Bool { count(loop, s) > 0 }
    static func needsCalculation(_ s: String) -> Bool { count(calc, s) + count(math, s) > 0 }
    static func isComplex(_ s: String) -> Bool {
        let quoted = s.replacingOccurrences(of: "[\"\u{201C}«][^\"\u{201D}»]*[\"\u{201D}»]", with: "\"\"", options: .regularExpression) // text to type is not a plan
        if count(condition, quoted) > 0 || count(math, quoted) > 0 { return true }
        let places = Set(place.matches(in: quoted, range: NSRange(quoted.startIndex..., in: quoted)).compactMap { Range($0.range(at: 3), in: quoted).map { quoted[$0].lowercased() } }).count
        let steps = count(step, quoted), joins = count(join, quoted), many = count(bulk, quoted)
        return places > 1 || steps > 1 || joins > 3 || (steps > 0 && joins + many > 1) || (many > 0 && joins > 1) || quoted.count > 280
    }
}
