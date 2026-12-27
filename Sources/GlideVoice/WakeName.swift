import Foundation
import GlideKit
import os

/// Finds the name at the very start of what was said, in the spellings recognisers give it, and cuts it off.
/// A name anywhere else is only a word: "the sky", "a glide path" and "I use Skyglide" are never a call.
public enum WakeName {
    /// "Hey Skyglide" is a call. "Skyglide" alone is one too, but an easier one to say by accident.
    public enum Form: Sendable, Equatable { case hey, bare }
    /// The name the user chose, folded into words. Empty means the app's own: Glide, Skyglide or Sky.
    private static let chosen = OSAllocatedUnfairLock(initialState: [String]())
    public static func choose(_ name: String) {
        let w = tokens(name).map(\.word), own = w.isEmpty || find(name, own: true)?.rest == ""
        chosen.withLock { $0 = own ? [] : w }
    }
    /// The same word, or one letter off in a longer one, since a recogniser rarely knows how a name is spelled.
    private static func near(_ a: String, _ b: String, called: Bool) -> Bool {
        if a == b { return true }
        guard called || !orders.contains(a), b.count > 3, abs(a.count - b.count) < 2, a.first == b.first else { return false }
        let x = Array(a), y = Array(b); var i = 0; while i < min(x.count, y.count), x[i] == y[i] { i += 1 }
        return x[(i + (x.count >= y.count ? 1 : 0))...] == y[(i + (y.count >= x.count ? 1 : 0))...]
    }
    /// Words that begin a request. With the name Owen, "Open Google" must keep its verb and is no call. "Hey Open" and "Open, ..." still are.
    private static let orders: Set<String> = [
        "open", "opens", "close", "clear", "copy", "call", "create", "change", "check", "click", "mark", "make", "move", "mail", "mute", "more", "play", "plan", "paste", "pause", "print", "post", "read", "reply", "remind", "rename", "stop",
        "start", "send", "search", "select", "show", "save", "scroll", "skip", "find", "fill", "write", "look", "list", "load", "turn", "type", "tell", "translate", "take", "text", "next", "back", "what", "when", "where", "which", "delete", "drag", "undo", "give", "help",
        "ouvre", "ouvrez", "ouvrir", "ferme", "fermez", "cherche", "cherchez", "clique", "cliquez", "copie", "copiez", "colle", "collez", "cree", "creez", "change", "changez", "coche", "cochez", "marque", "marquez", "mets", "mettez", "montre", "montrez", "lance", "lancez", "lis", "lisez",
        "envoie", "envoyez", "ecris", "ecrivez", "efface", "effacez", "enregistre", "trouve", "trouvez", "tape", "tapez", "traduis", "traduisez", "tourne", "supprime", "supprimez", "range", "rangez", "reponds", "repondez", "rappelle", "remets", "donne", "donnez", "dis", "dites", "aide", "aidez", "annule", "annulez", "arrete", "arretez", "quel", "quelle", "quand", "comment", "combien"]
    /// More words that begin a request. After a near miss such as "a glide" one of them must follow, or nobody was called.
    private static let firsts: Set<String> = orders.union([
        "add", "book", "buy", "order", "download", "upload", "install", "update", "raise", "lower", "increase", "decrease", "dim", "lock", "unlock", "log", "go", "run", "launch", "quit", "exit", "switch", "set", "put", "get", "continue", "resume", "repeat", "explain", "describe", "summarize", "summarise", "compare", "compute",
        "calculate", "count", "convert", "draw", "paint", "design", "build", "fix", "improve", "correct", "edit", "cut", "crop", "resize", "zoom", "record", "share", "invite", "answer", "accept", "decline", "cancel", "schedule", "wake", "restart", "remove", "empty", "bring", "hide", "connect", "disconnect", "enable", "disable",
        "use", "organize", "sort", "merge", "export", "import", "please", "be", "can", "could", "would", "will", "are", "who", "why", "how", "did", "do", "does",
        "ajoute", "ajoutez", "monte", "montez", "baisse", "baissez", "allume", "allumez", "eteins", "eteignez", "fais", "faites", "va", "vas", "reviens", "descends", "remonte", "augmente", "diminue", "achete", "achetez", "commande", "reserve", "reservez", "telecharge", "installe", "explique", "decris", "resume", "calcule", "compte",
        "convertis", "dessine", "corrige", "ameliore", "modifie", "coupe", "agrandis", "reduis", "renomme", "deplace", "vide", "verrouille", "deverrouille", "quitte", "appelle", "telephone", "joue", "continue", "reprends", "recommence", "repete", "partage", "planifie", "programme", "redemarre", "affiche", "cache", "connecte", "deconnecte",
        "active", "desactive", "utilise", "organise", "trie", "prends", "prepare", "verifie", "confirme", "imprime", "exporte", "importe", "selectionne", "peux", "pourrais", "pourquoi", "qui", "quels", "quelles"])
    struct Found: Equatable { let form: Form, end: String.Index, rest: String }

    /// Any short word before "sky" will do once the first reading had the name: "Pay Sky, open Notes". These never.
    private static let never: Set<String> = ["the", "this", "that", "my", "in", "le", "ce", "un", "du", "au", "by", "blue"]

    /// The request without the name. Text without a name comes back as it was.
    public static func cut(_ text: String) -> String { find(text)?.rest ?? text }

    // Folded: lowercase, no accents.
    private static let hey: Set<String> = ["hey", "hay", "heh", "hei", "eh", "he", "ey"]
    /// Heard in place of "hey", and only believed before the whole name: "a Sky Glide", "high sky glide".
    private static let nearlyHey: Set<String> = ["high", "hi", "a", "ay", "they", "k", "et"]
    private static let fillers: Set<String> = ["um", "uh", "euh", "oh", "ok", "okay", "alors", "bon"]
    private static let sky: Set<String> = ["sky", "skye", "skai", "skay", "scai"]
    private static let glide: Set<String> = ["glide", "glides", "glyde", "glade", "glaide", "glaid", "glai", "clyde", "glider", "gleed", "bleed", "blade", "lead", "blaide"]
    /// "Skyglide" in one word: skylide, skydlide, skyde, skybleed, skygly. Not skyline, skylight, skyward, skydive or Skyler.
    private static let joined = try! NSRegularExpression(pattern: "^(sk(y|ye|ai)[gbdklcwaeiouy]{0,6}de?r?s?|sk(e|ae?|ay)gl[ai]des?|skiglides?|sk[yi]gl[iy]|skyl?y)$")
    /// "Hey Glide" without its h, as a French speaker says it, comes out as one word: Eglide, Eggly, Eglie. Or as two: "egg lai".
    private static let run = try! NSRegularExpression(pattern: "^(h?ey?|ay)gg?l(ide|yde|aide?|y|ie|ai)s?$")
    private static let lide: Set<String> = ["lie", "lied", "lai", "lide", "lyde", "laid"]
    /// After a bare name without a comma these make it part of a sentence: "Skyglide is good", "glide over the hill".
    private static let goesOn: Set<String> = ["is", "was", "were", "are", "has", "had", "s", "and", "or", "over", "through", "along", "across", "into", "toward", "towards", "past", "down", "up", "to", "by", "with", "from", "of", "in", "at", "for",
                                              "path", "paths", "ratio", "slope", "wax", "waxes", "angle", "plane", "app", "works", "looks", "seems", "est", "etait", "sont", "a", "et", "ou", "sur", "dans", "vers", "avec", "par", "de", "du", "marche", "fonctionne", "semble", "plus"]

    private struct Token { let word: String, end: String.Index, mark: Bool }
    /// The first words. `mark` means a comma, a full stop or the like follows.
    private static func tokens(_ text: String, most: Int = 8) -> [Token] {
        var out: [Token] = [], i = text.startIndex
        while i < text.endIndex, out.count < most {
            guard text[i].isLetter || text[i].isNumber else { i = text.index(after: i); continue }
            var j = i
            while j < text.endIndex, text[j].isLetter || text[j].isNumber { j = text.index(after: j) }
            let word = text[i..<j].folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US")).lowercased()
            out.append(Token(word: word, end: j, mark: text[j...].first { !$0.isWhitespace }.map { ",.;:!?…".contains($0) } ?? true))
            i = j
        }
        return out
    }
    private static func isWhole(_ w: String) -> Bool { [w, single(w)].contains { w in joined.firstMatch(in: w, range: NSRange(w.startIndex..., in: w)) != nil } }

    private static func find(_ text: String, own: Bool) -> Found? { once(text, bareAnyway: true, own: own) }
    static func find(_ text: String, again: Bool = false) -> Found? {
        guard var f = once(text, again) else { return nil }
        // People say it again when nothing seems to happen.
        for _ in 0..<2 { guard let g = once(f.rest), g.form == .hey || !chosen.withLock({ $0 }).isEmpty || f.rest.lowercased().hasPrefix("sk") else { break }
            f = Found(form: f.form == .hey ? .hey : g.form, end: text.index(text.endIndex, offsetBy: -f.rest.distance(from: g.end, to: f.rest.endIndex)), rest: g.rest) }
        return f
    }
    /// The name is there, but the sentence is about Skyglide: "Skyglide is good".
    static func isTalkedAbout(_ text: String) -> Bool {
        if find(text) == nil, once(text, bareAnyway: true) != nil { return true }
        // "Gl est une très bonne application": the French ear lost the end of the name, but not the sentence.
        let t = tokens(text, most: 3); guard t.count > 1, t[0].word.hasPrefix("gl"), t[0].word.count < 7, !t[0].mark else { return false }
        return ["est", "etait", "a", "sera", "marche", "fonctionne"].contains(t[1].word) && !(t.count > 2 && t[2].word == "ce")
    }
    /// The end of the name, when the sound was cut a moment too early: "laine baisse le volume".
    static func cutTail(_ text: String) -> String {
        let t = tokens(text, most: 2); guard t.count > 1, ["laine", "laid", "lain", "lide", "line", "haine", "said"].contains(t[0].word), !t[0].mark, firsts.contains(t[1].word) else { return text }
        return String(text[t[0].end...].drop { !$0.isLetter && !$0.isNumber && !"\"“«€$£#@/~".contains($0) })
    }
    private static func once(_ text: String, _ again: Bool = false, bareAnyway: Bool = false, own: Bool = false) -> Found? {
        let t = tokens(text), name = own ? [] : chosen.withLock { $0 }; var i = 0
        func at(_ n: Int) -> String { n < t.count ? t[n].word : "" }
        while i < 2, fillers.contains(at(i)) { i += 1 }
        /// Words that make the whole name from here: "skyglide" is 1, "sky glide" 2.
        func whole(_ n: Int, _ skies: Set<String> = sky) -> Int { isWhole(at(n)) ? 1 : skies.contains(at(n)) && glide.contains(single(at(n + 1))) ? 2 : 0 }
        func found(_ form: Form, _ count: Int) -> Found? {
            let last = i + count - 1
            if form == .bare, !bareAnyway, !t[last].mark, goesOn.contains(at(last + 1)), !(at(last + 1) == "est" && at(last + 2) == "ce") { return nil }
            let end = t[last].end
            return Found(form: form, end: end, rest: String(text[end...].drop { !$0.isLetter && !$0.isNumber && !"\"“«€$£#@/~".contains($0) }))
        }
        if !name.isEmpty {
            let called = hey.contains(at(i)) || at(i) == "hi", n = i + (called ? 1 : 0)
            guard name.indices.allSatisfy({ near(at(n + $0), name[$0], called: called || n + $0 < t.count && t[n + $0].mark && t.count > n + $0 + 1) }) else { return nil }
            return found(called ? .hey : .bare, name.count + (called ? 1 : 0))
        }
        // "Okay, sky" is how a quick "hey sky" is sometimes written.
        if i == 1, ["ok", "okay"].contains(at(0)), sky.contains(at(1)), whole(1) == 0 { return found(.bare, 1) }
        if again, i == 0, at(0).count < 5, !never.contains(at(0)), case let n = max(whole(1), sky.contains(at(1)) ? 1 : 0), n > 0 { return found(.hey, 1 + n) }
        // "Kay glide turned the volume down"
        if again, i == 0, at(0).count < 5, !never.contains(at(0)), ["glide", "glyde", "glade", "gline"].contains(at(1)), firsts.contains(at(2)) || ["turned", "opened", "closed", "stopped", "played", "showed"].contains(at(2)) || t.count == 2, let f = found(.hey, 2) { return f }
        if run.firstMatch(in: at(i), range: NSRange(at(i).startIndex..., in: at(i))) != nil { return found(.hey, 1) }
        if ["egg", "heg"].contains(at(i)), lide.contains(at(i + 1)) { return found(.hey, 2) }
        // "Hé skaï". No French sentence begins this way.
        if ["est", "es"].contains(at(i)), at(i + 1) == "sky" { return found(.hey, 2) }
        if hey.contains(at(i)) || nearlyHey.contains(at(i)) {
            let n = whole(i + 1, sky.union(["guy", "kai"])); if n > 0 { return found(.hey, 1 + n) }
            if hey.contains(at(i)) || at(i) == "et", sky.contains(at(i + 1)) { return at(i) == "et" && at(i + 1) != "sky" ? nil : found(.hey, 2) }
            if hey.contains(at(i)) || at(i) == "et", ["glide", "glides", "glyde", "glaide", "glaid", "glai", "glade", "gyde"].contains(at(i + 1)) {
                // "He glides over the ice" is a sentence.
                return at(i) == "he" && (at(i + 1) == "glides" || !t[i + 1].mark && goesOn.contains(at(i + 2))) ? nil : found(.hey, 2)
            }
            return lightHey(i)
        }
        /// "A glide, be quiet" and "I glide. Good morning" for "Hey Glide" and "Hi Glide". Only before an order: "a glide ratio" is a thing, and "I glide, you know" is talk.
        func lightHey(_ i: Int) -> Found? { ["a", "ay", "i", "hi", "high", "k", "kay"].contains(at(i)) && ["glide", "glyde", "glade", "gline"].contains(at(i + 1)) && firsts.contains(at(i + 2)) || at(i) != "a" && i + 1 < t.count && t[i + 1].mark && ["good", "hello", "thanks", "bonjour", "merci"].contains(at(i + 2)) ? found(.bare, 2) : nil }
        if let f = lightHey(i) { return f }
        let n = whole(i); if n > 0 { return found(.bare, n) }
        if at(i) == "glides", t[i].mark { return found(.bare, 1) }
        return ["glide", "glaide", "glaid", "glai", "glade", "gline", "glyde"].contains(at(i)) ? found(.bare, 1) : nil
    }

    // MARK: A French accent
    /// With a French accent neither ear writes the name: "Hé skaï" is "Escalier" to the French one and "This guy" to the English one. Either could be an
    /// ordinary sentence. Both at once, about the same sound, was never one in the real French sentences of the tests.
    private enum Accent: CaseIterable { case heySky, heyGlide, skyGlide, glide }
    private static func rule(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static func fits(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    /// What the English ear writes, at the start.
    private static let toEnglish: [(Accent, NSRegularExpression)] = [
        (.heySky, rule("^(this|its|it s|yes i|play) (guys?|guided?|guidelines?|sky|glide)\\b|^(es|is) (gai|guide)\\b")),
        (.heyGlide, rule("^(big|eg) (lights?|lids?|lide|lied?|lies|la|lines?|glait|glais|glide)\\b|^et gla(i|it|is)?\\b|^egl(ide|aide|ais|ade|ied)\\b")),
        (.skyGlide, rule("^(sky|skay|skae|ski) (glides?|glades?|glue|glen|blade|blind)\\b|^skide?lines?\\b")),
        (.glide, rule("^(the )?(glides?|glades?|glaid|glais)\\b|^(i m )?glad (it s|thats?|that s|they)\\b|^(lines?|lying)\\b"))]
    private static let stairs = rule("^(l?es?cal\\w*|scal\\w*|esc?a?y?|es[bgk]l?\\w*|et[ck]?|sky\\w*)$"), eagle = rule("^(e|ai)t?[gl]+(a|ai|aid|ad|d|id|in)?e?$"), skies = rule("^s?ky?\\w*$"), short = rule("^gl?[aeiy]{0,3}d?e?$|^gl?ine?$")
    /// "Skybllade" and "Églaïde" have letters that the ear could not decide on.
    private static func single(_ w: String) -> String { w.reduce(into: "") { if $0.last != $1 { $0.append($1) } } }

    /// The name in `french`, when `english` is what the other ear wrote for the same sound.
    static func find(_ french: String, heardAs english: String, again: Bool = false) -> Found? {
        guard chosen.withLock({ $0.isEmpty }), !isTalkedAbout(english) else { return nil }
        let e = tokens(english, most: 5).map { single($0.word) }.joined(separator: " "), t = tokens(french), w = t.map { single($0.word) }
        func at(_ n: Int) -> String { n < w.count ? w[n] : "" }
        for (kind, r) in toEnglish where fits(r, e) {
            var n = 0
            switch kind {
            case .heySky:
                if ["et", "est", "es", "eh", "he", "e", "mets"].contains(at(0)), at(1).hasPrefix("sk") && !firsts.contains(at(1)) || at(1).hasPrefix("sy") { n = 2 }
                else if at(0) == "l", at(1).hasPrefix("escal") { n = 2 }
                else if fits(stairs, at(0)) { n = 1 }
                // "Est-ce que ouvre le calendrier"
                else if at(0) == "est", at(1) == "ce" { n = 2; if ["que", "qu"].contains(at(n)) { n += 1 }; if at(n) == "il" { n += 1 } }
            case .heyGlide: if ["et", "a", "e"].contains(at(0)) || fits(eagle, at(0)) && !["elle", "ele", "el"].contains(at(0)) { n = 1 }
            case .skyGlide: if fits(skies, at(0)) { n = 1 }
            case .glide: if fits(short, at(0)) { n = 1 }
            }
            // The name was heard before, and the English ear hears it again. What the French one wrote for it goes only when it can be nothing else: a strange word
            // too many in a request does little harm, a verb that is missing does.
            if n == 0, again, kind == .heySky || kind == .heyGlide, !at(0).isEmpty {
                if ["ein", "eine", "hein", "etin", "etine", "eglin", "egline", "aglai", "aglaid"].contains(at(0)) { n = 1 } else if !["il", "elle", "on", "je", "tu", "que", "qu", "qui"].contains(at(0)) { return Found(form: .hey, end: french.startIndex, rest: french) }
            }
            guard n > 0 else { continue }
            let end = t[n - 1].end
            return Found(form: kind == .heySky || kind == .heyGlide ? .hey : .bare, end: end, rest: String(french[end...].drop { !$0.isLetter && !$0.isNumber && !"\"“«€$£#@/~".contains($0) }))
        }
        return nil
    }

    private static let onward = try! NSRegularExpression(pattern: "^(and|also|then|but|actually|instead|no|wait|hold on|make it|make that|add|change|sorry|i mean|not that|the other|et|aussi|puis|ensuite|mais|en fait|plut[oô]t|non|attends|attendez|ajoute|ajoutez|change|changez|pardon|je veux dire|pas [cç]a|l['\u{2019}]autre)\\b", options: .caseInsensitive)
    /// Words that carry on with what was just asked: "and also...", "no, the other one", "en fait...". A remark such as "yeah, I know it is true" is not.
    static func goesOn(_ s: String) -> Bool { let t = s.trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines)); return onward.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil }
    /// Anything but a sound people make while they think.
    static func isWord(_ s: String) -> Bool { let t = tokens(s).map(\.word); return !t.isEmpty && !t.allSatisfy(["um", "uh", "uhm", "hm", "hmm", "mm", "mmm", "euh", "heu", "hum", "oh", "ah", "eh"].contains) }
    /// One word that takes the last request back. "No" and "wait" alone are said to other people all the time.
    static func takesBack(_ s: String) -> Bool { ["cancel", "undo", "annule", "annulez"].contains(Phrase.normal(s)) }
    /// The first words may still turn into the name when more is heard.
    static func mayFollow(_ text: String) -> Bool {
        let t = tokens(text, most: 4).map(\.word)
        guard let first = t.first else { return true }
        if let n = chosen.withLock({ $0.first }) { return t.count <= 4 && (hey.contains(first) || first == "hi" || fillers.contains(first) || first.hasPrefix(n.prefix(2))) }
        return t.count <= 3 && (hey.contains(first) || nearlyHey.contains(first) || fillers.contains(first) || ["es", "est", "esc", "e", "g"].contains(first) || ["sk", "gl", "escal", "egl", "ela", "aig"].contains(where: first.hasPrefix))
    }

    // MARK: The request after the name
    private static let stops: Set<String> = ["stop", "stop it", "stop that", "stop now", "stop there", "stop please", "please stop", "halt", "arrete", "arrete toi", "arrete ca", "arrete tout", "arretez", "arretez tout", "stoppe", "stop stop"]
    public static func isStop(_ rest: String) -> Bool { stops.contains(Phrase.normal(rest)) }

    /// Nobody ends a request on one of these. "Turn it on" and "log in" do end, so on, in, off and up are not here.
    private static let open: [Language: Set<String>] = [
        .en: ["and", "or", "to", "the", "a", "an", "with", "for", "of", "from", "my", "but", "then", "about", "into", "called", "saying", "because", "if", "um", "uh", "your", "their"],
        .fr: ["et", "ou", "à", "de", "du", "des", "le", "les", "un", "une", "avec", "pour", "dans", "mon", "ma", "mes", "au", "aux", "puis", "que", "qui", "mais", "en", "par", "sur", "chez", "si", "euh", "son", "sa", "ses", "ce", "cette", "l", "d", "qu"],
    ]
    /// A verb alone, while the user thinks of the rest. "Play" and "close" can be whole requests.
    private static let begun: Set<String> = ["open", "open up", "search", "find", "look up", "write", "type", "send", "go", "go on", "click", "click on", "ouvre", "ouvrez", "ouvrir", "cherche", "cherchez", "recherche", "recherchez", "trouve", "trouvez", "ecris", "ecrivez", "tape", "tapez", "envoie", "envoyez", "va", "vas", "allez", "clique", "cliquez", "mets", "mettez",
        // Something that nobody can do yet: for when, for how many, to whom?
        "compare", "comparez", "translate", "traduis", "draw", "draw me", "dessine", "dessine moi", "book", "reserve", "remind me", "rappelle moi", "set a timer", "set an alarm", "set a reminder", "mets un minuteur", "mets une alarme", "mets un rappel", "book a table", "reserve une table",
        "write an email", "write a message", "send an email", "send a message", "ecris un mail", "ecris un message", "envoie un mail", "envoie un message", "find a flight", "trouve un vol", "make", "make the", "fais", "fais moi"]
    static func isUnfinished(_ rest: String, _ l: Language) -> Bool {
        if rest.hasSuffix(",") || begun.contains(tokens(rest, most: 5).map(\.word).joined(separator: " ")) { return true }
        guard let last = rest.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).last else { return false }
        return !rest.hasSuffix("?") && open[l]!.contains(String(last))
    }
}
