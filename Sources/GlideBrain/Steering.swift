import Foundation
import GlideKit

/// What somebody means who speaks while a task runs.
public enum Steer: Sendable, Equatable {
    /// Nothing says that it is about the running task: it is handled as before, and the model sees both requests.
    case new
    /// More to do, on top of what runs. Nothing is interrupted.
    case add
    /// The task changes. What is done stays, the steps planned from the old words do not.
    case amend
    /// Something else in place of it, with these words.
    case replace(String)
    case wait, go, stop, status
    /// "No", and nothing else: something is wrong, so nothing more is done until the user says what.
    case no
    /// Steps to take back, and what to do then.
    case back(Int, then: String?)
    /// The last thing asked for is not wanted any more.
    case drop(then: String?)
}

/// Reads such words without a model, in both languages. Only the user's own words ever come here.
public enum Steering {
    private struct Word { let w: String, start: String.Index, end: String.Index, mark: Bool }      // mark: a comma, a full stop or the like follows
    private struct Line {
        let raw: String; var words: [Word]
        var all: String { words.map(\.w).joined(separator: " ") }
        var rest: String { words.first.map { String(raw[$0.start...]).trimmingCharacters(in: .whitespacesAndNewlines) } ?? "" }
        func from(_ n: Int) -> Line { Line(raw: raw, words: Array(words.dropFirst(n))) }
        /// How many words the pattern takes at the start. It always ends with a word.
        func head(_ r: NSRegularExpression) -> Int {
            let s = all; guard let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let g = Range(m.range, in: s), g.lowerBound == s.startIndex else { return 0 }
            return s[g].split(separator: " ").count
        }
        var isPhrase: Bool { Steering.simple(self) != nil }
        func has(_ r: NSRegularExpression) -> Bool { let s = all; return r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    }
    private static func line(_ text: String) -> Line {
        var out: [Word] = [], i = text.startIndex
        while i < text.endIndex {
            guard text[i].isLetter || text[i].isNumber else { i = text.index(after: i); continue }
            var j = i; while j < text.endIndex, text[j].isLetter || text[j].isNumber { j = text.index(after: j) }
            out.append(Word(w: text[i..<j].folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US")).lowercased(), start: i, end: j, mark: text[j...].first { !$0.isWhitespace }.map { ",.;:!?…".contains($0) } ?? true))
            i = j
        }
        return Line(raw: text, words: out)
    }
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: "^(?:\(p))(?= |$)") }
    private static func any(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: "(?:^| )(?:\(p))(?= |$)") }
    private static func whole(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: "^(?:\(p))$") }

    // MARK: Words
    private static let filler = rx("um|uh|uhm|hmm|hum|mm|mmh|mhm|mm hm|euh|heu|oh|ooh|ah|yeah|hm|sure|you know what|tu sais quoi|you can(?! see)|i need you to|hein|du coup|hey|hi|ok|okay|alright|please|so|well|alors|bon|ben|bah|eh bien|eh|et bien|excuse moi|excusez moi|glide|skyglide|(?:can|could|would|will) you(?: please)?|i want you to|i d like you to|(?:est ce que )?tu (?:peux|pourrais)|(?:peux|pourrais) tu|je (?:veux|voudrais) que tu|s il (?:te|vous) plait")
    private static let polite = try! NSRegularExpression(pattern: " (?:please|thanks|thank you|now|merci|stp|svp|s il te plait|s il vous plait|maintenant|for now|pour l instant|glide)$")

    private static let time = " (?:a|one|two|1|2|une?|deux|cinq|un petit) (?:secs?|seconds?|moments?|minutes?|bit|secondes?|instants?|peu)"
    private static let wait = whole("(?:wait|hold on|hang on|hold it|hold up|pause|pause it|attends|attendez|patiente|pause toi|mets toi en pause|mets en pause|pause (?:right )?there|bouge pas|bougez pas)(?:(?: for)?\(time))?|(?:stop|stop for|give me|just|laisse moi)\(time)|(?:one|a|just a|une|un|deux|two) (?:sec|second|moment|minute|secondes?|instant|minutes)|minute|not yet|pas (?:encore|tout de suite)|let me think|i m thinking|laisse moi reflechir|je reflechis")
    private static let go = whole("(?:you can )?(?:go on|go ahead|carry on|keep going|continue|resume|proceed)|yes|yeah|yep|good|great|nice|cool|perfect|excellent|exactly|right|correct|thanks|thank you|thanks a lot|ok|okay|alright|that s (?:right|it|good|fine|great|perfect)|it s (?:fine|ok|okay|good)|(?:looks|sounds|all|very) good|that works|works for me|go for it|sure|yup|do it|mm hm|mhm|hurry up|hurry|faster|quicker"
        + "|(?:tu peux )?(?:continuer?|continue comme ca|y aller|reprendre|poursuivre)|poursuis|fonce|(?:ca|cela) me va|vas y|vas y continue|allez|allez y|reprends|on continue|oui|ouais|parfait|merci|super|nickel|genial|bien|tres bien|exactement|c est (?:bon|bien|ca|parfait|super)|d accord|ca marche|depeche toi|plus vite")
    private static let stop = whole("(?:stop|cancel|forget|leave|drop|quit|abort|scratch|scrap|end)(?: (?:it all|the whole thing|all of it|it|that|this|everything|about it|about that|all that|there|here|now|the task))?|never ?mind(?: (?:that|it))?|(?:that s )?enough|don t bother|leave it there|arrete[rz]?(?: (?:toi|ca|tout|la|vous|cela|tout ca))?|stoppe(?: tout)?|annule[rz]?(?: (?:ca|tout|cela|tout ca))?|laisse(?: (?:tomber|ca|la|ca tomber))?|oublie(?: (?:ca|tout|cela|tout ca))?|tant pis|(?:ca|c est) (?:suffit|assez)|pas la peine|on arrete(?: la| tout)?|we re done(?: here)?")
    /// Said after a "wait" or a "stop": why, and nothing to do about it.
    private static let whyWait = any("some(?:one|body)|the door|my phone|phone s ringing|let me|lemme|think(?:ing)?|be right back|brb|i ll be back|on sonne|quelqu un|mon telephone|je reflechis|reflechir|j arrive|je reviens|calling me|(?:i|je|j) (?:gotta|have to|need to|dois|vais) (?:check|think|look|go|verifier|regarder|reflechir)|je verifie|je regarde|(?:do|touch) anything|touche a rien|ne fais rien|rien pour l instant")
    private static let orders = any("make|open|find|put|use|write|search|play|change|rename|instead|mets|ouvre|trouve|cherche|ecris|utilise|prends|remplace|renomme|plutot")
    private static let whyStop = any("(?:don t|do not|no longer) (?:need|want|care)|anymore|any more|we re done|i m done|changed my mind|not (?:needed|necessary|worth it)|(?:do|did) it myself|plus besoin|plus la peine|plus envie|on arrete|change d avis|moi meme|ca ira|sert a rien")
    private static let no = whole("no|nope|nah|wrong|(?:no )?(?:that s|this is|it s) (?:wrong|not it|not right|not what i (?:wanted|meant|asked(?: for)?|said))|not what i (?:wanted|meant|asked(?: for)?)|non|nan|(?:c est |ce n est )?pas ca(?: du tout)?|c est faux|(?:ce n est |c est )?pas ce que je (?:voulais|veux|demandais)|(?:c est )?pas bon")
    private static let status = whole("(?:what are you doing|how far (?:along )?are you|how much (?:is|have you got|do you have) left|how much longer|where are you(?: at)?|are you (?:done|finished|ready|stuck)|is it (?:done|ready|finished)|what s left|how s it going|how is it going|status|(?:t|tu) (?:en )?es ou|(?:tu en es|ou) en es tu|ou tu en es|tu en es ou|tu fais quoi|que fais tu|qu est ce que tu fais|(?:c est|t as|tu as|as tu) (?:bientot )?(?:fini|termine|pret)|il reste quoi|ca avance)(?: (?:now|there|yet|so far|la))?")

    private static let count = "one|two|three|four|a|1|2|3|4|une?|deux|trois|quatre"
    private static let back = rx("(?:go|step|get) back (?:by )?(?:\(count)|the last) steps?|undo (?:(?:the|my|your|that|those) )?last (?:(?:\(count)) )?(?:steps?|actions?|things?|moves?|changes?|one)(?: (?:that )?you (?:just )?did)?|(?:take back|reverse|revert) (?:the |your )?(?:last )?(?:steps?|actions?|things?|moves?|changes?|one|that|it)|undo(?: (?:that|it|this))?|put (?:[a-z]+ ){1,5}back(?: (?:where|how|the way) (?:it|they|that) (?:was|were))?|(?:remets|remettez) (?:[a-z]+ ){1,6}(?:ou|comme) (?:il|elle|ils|elles|c) etai(?:t|ent)|cancel (?:the |your )?last (?:step|action|move|change)"
        + "|(?:reviens|retourne|revenir|recule|repars)(?: en arriere)? (?:d |de )?(?:\(count)) etapes?(?: en arriere)?|(?:reviens|retourne) en arriere|annule (?:la |ta |les )?(?:(?:\(count)) )?dernieres? (?:etapes?|actions?|choses?|modifications?)|annule ce que tu viens de faire|defais(?: (?:ca|le|la|cela|la derniere etape))?")
    private static let last = rx("(?:never ?mind|forget|skip|drop|ignore|leave out|scratch|cancel|not|don t do|don t bother with)(?: about)? (?:the very |the |that |my )?last (?:part|bit|thing|one|step|request|point|item)(?: (?:i|that i) (?:said|asked)(?: for)?)?"
        + "|(?:oublie|laisse tomber|ignore|annule|enleve|saute|pas|retire|laisse)(?: (?:la|le))? (?:derniere? (?:partie|truc|chose|point|morceau|demande|bout)|fin)(?: que j ai (?:dite?|demandee?))?")

    private static let lastFirst = rx("(?:the )?last (?:part|bit|thing)|(?:le|la) derniere? (?:truc|partie|chose|point)")
    private static let away = any("forget|skip|drop|never ?mind|leave|oublie|laisse|ignore|enleve")
    private static let more = rx("(?:and |then |et |puis )*(?:also|as well|then|after that|after this|afterwards|next(?! (?:week|month|year|time|monday|tuesday|wednesday|thursday|friday|saturday|sunday))|plus(?= (?:i|we|the|a|an|my|one|two|some|le|la|les|une?|mon|ma) )|in addition|one more thing|another thing|while you re at it|(?:when|once) (?:you re|you are|that s|it s) (?:done|finished|ready|sorted|over)|and|aussi|et aussi|et puis|ensuite|puis|apres ca|apres cela|apres(?! demain)|en plus(?! (?:grand|gros|petit|court|long|haut|bas|clair|fonce|simple))|(?:quand|une fois que) (?:tu as|tu auras|t as|c est) (?:fini|termine)|une fois (?:fini|termine)|(?:tant|pendant) qu(?:e tu y es|e t y es|e t es la|e tu es la|a y etre|a faire)|au passage|encore (?:une chose|un truc)|autre chose|un dernier truc|pis|profites en pour|profite s en pour|et)")
    private static let extra = any("(?:too|as well|also|aussi|en plus|egalement)$|while you re (?:at it|in there|there)$")
    private static let alsoMid = any("also|aussi|egalement|as well")
    /// "A softer tone", "un ton plus détendu": the same thing, but different.
    private static let compares = rx("(?:mets|fais|rends|use|utilise|prends|give|put|make|write|ecris) (?:[a-z0-9]+ )*?(?:(?:plus|moins) (?!de )[a-z]+|(?:more|less) [a-z]+|bigger|smaller|shorter|longer)")
    /// "Forget the flights, find a train": what was asked before still says where to.
    private static let dropsThing = rx("(?:forget|scrap|drop|leave|skip|ditch|cancel|never ?mind|oublie|laisse tomber|lache|arrete|annule|laisse) (?:about )?(?:the|that|those|this|my|l|le|la|les|ce|cette|ces|mon|ma|mes)(?= [a-z]+)")
    private static let wish = rx("i (?:want|need|d like|would like)|je (?:veux|voudrais)|j (?:aimerais|ai besoin)|il me faut")
    private static let alsoInside = rx("(?:[a-z]+ (?:it |moi )?)(?:also|aussi|egalement)")
    private static let adds = rx("(?:add|include|append|ajoute[rz]?|rajoute[rz]?|inclus)")
    /// Said about the thing being worked on, and done after it: "save it", "send it to Bob".
    private static let withIt = rx("(?:save|send|print|copy|close|share|read|email|mail|post|upload|download|export|attach|duplicate) (?:it|them|that|this)")
    private static let avecCa = rx("(?:enregistre|sauvegarde|envoie|imprime|copie|ferme|partage|lis|poste|exporte|telecharge|joins) (?:le|la|les|lui)")
    private static let turning = rx("(?:c est|ce n est|that s|it s|this is) (?:pas|not|the wrong|la mauvaise|le mauvais)|wait|hold on|hang on|hold it|no|nope|nah|sorry|pardon|actually|i mean|i meant|on second thought|my mistake|oops|rather|attends|attendez|non|nan|en fait|finalement|enfin|je (?:voulais|veux) dire|oups|desole|stop|never ?mind|oublie")
    private static let instead = any("instead|rather|the other (?:one|way|ones)|other one|plutot|a la place|au lieu(?: de ca)?|l autre|les autres")
    private static let plan = rx("change of plans?|new plan|changement de plan|changement de programme|nouveau plan")
    /// Changes how something is done or looks: "make it blue", "use Safari", "fais-le plus court".
    private static let alters = rx("go back|(?:do|keep) (?:all|everything)|fais tout|garde tout|reviens|retourne|(?:make|keep|change|shorten|move|put|turn|set|write|say|call|name|do|leave|translate|rewrite) (?:it|them|that|this)|change|shorten|use|take (?!me|a )|pick|choose|keep the|make the|(?:mets|fais|rends|change|garde|ecris|appelle|nomme|traduis|raccourcis|deplace|prends|laisse) (?:le|la|les|lui|ca)|(?:utilise|prends|choisis|garde|raccourcis|change)")
    private static let forbids = rx("don t|do not|never|not|without|avoid|ne|n|pas|sans|jamais|evite")
    private static let command = rx("open|launch|go|search|look|google|find|play|write|create|make|send|check|show|call|book|tell|remind|set|start|close|turn|read|get|give|order|buy|download|install|watch|reply|email|text|run|draw|explain|compare|summarize|calculate|put on|schedule|delete|empty|clean|click|press|type|scroll"
        + "|ouvre[rz]?|lance[rz]?|va|vas|cherche[rz]?|trouve[rz]?|joue[rz]?|ecris|cree|envoie[rz]?|regarde[rz]?|montre[rz]?|appelle|reserve|dis|rappelle|mets|demarre|ferme|lis|donne|achete|commande|telecharge|installe|reponds|dessine|explique|compare|resume|calcule|programme|supprime|vide|nettoie|clique|appuie|tape|fais|allume|eteins"
        + "|what|who|when|where|why|how|which|is|are|does|did|quel|quelle|quels|quelles|qui|quand|ou|comment|pourquoi|combien|est ce|qu|que (?:fais|veut|signifie|dit|penses|devient)|il y a")
    private static let joins = rx("and|et|then|puis|but|mais|so|alors|instead")
    private static let only = rx("just|only|at least|juste|seulement|au moins")
    private static let about = any("it|them|le|la|les|lui|the other|l autre")
    /// Steps that go out or cannot be taken back.
    private static let grave = any("sen[dt]|sending|emailing|texting|calling|replying|posting|sharing|paying|buying|ordering|deleting|removing|transfere[rz]?|(?:don t|do not|never|not) (?:email|text|message|mail|answer|tell|forward)|post|publish|share|repl(?:y|ied)|submit|pay|buy|order|purchase|book|delete|remove|erase|trash|install|call|invite|envoie[rz]?|envoyer|envoyez|poste[rz]?|publie[rz]?|partage[rz]?|reponds|repondre|valide[rz]?|paie|paye[rz]?|achete[rz]?|commande[rz]?|reserve[rz]?|supprime[rz]?|efface[rz]?|jette|installe[rz]?|appelle|appeler|invite[rz]?")
    private static let negates = any("skip|forget|drop|leave out|never ?mind|oublie|laisse|enleve|besoin|don t|do not|never|not|no|without|cancel|stop|ne|n|pas|jamais|sans|non|annule|arrete"
        + "|(?:wait|ask me|check with me|show me|tell me|let me [a-z]+|hold off|attends|demande moi|montre moi|previens moi|laisse moi [a-z]+)(?: [a-z0-9]+){0,4} (?:before|until|avant|on)")      // "show me before you send it"

    // MARK: Reading
    public static func read(_ text: String) -> Steer { read(trim(line(text)), 0) }

    private static func trim(_ l: Line) -> Line {
        var l = l, w: [Word] = []
        for x in l.words { if x.w != w.last?.w || !["no", "non", "wait", "stop", "attends", "nope"].contains(x.w) { w.append(x) } else { w[w.count - 1] = x } }      // "no no", "wait wait wait"
        l.words = w
        while true { let s = l.all; guard let m = polite.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range, in: s) else { return l }; l.words = Array(l.words.dropLast(s[r].split(separator: " ").count)) }
    }
    /// Without "um", "okay" and "can you".
    private static func bare(_ l: Line) -> Line { var l = l; while case let n = l.head(filler), n > 0, n < l.words.count { l = l.from(n) }; return l }
    /// "Yeah that's good, keep going": one such phrase after the other, as speech without commas comes. The last one counts. Also how many words they take.
    private static func chain(_ l: Line) -> (last: Steer?, words: Int) {
        var at = 0, last: Steer?
        while at < l.words.count {
            let r = l.from(at)
            if let n = (1...min(7, r.words.count)).reversed().first(where: { Line(raw: l.raw, words: Array(r.words.prefix($0))).isPhrase }) { last = simple(Line(raw: l.raw, words: Array(r.words.prefix(n)))); at += n }
            else if case let n = r.head(filler), n > 0 { at += n } else if case let n = r.head(softly), n > 0 { at += n } else { break }
        }
        return (last, at)
    }
    private static let softly = rx("finalement|en fait|actually|now|maintenant|mais|but|then|alors|for now|pour l instant")
    private static let nouns = rx("order|book|set|text|email|mail|call|post|search|show|play|run|watch|look|turn|read|check|start|appel|message")
    private static func simple(_ l: Line) -> Steer? { l.has(wait) ? .wait : l.has(stop) ? .stop : l.has(go) ? .go : l.has(no) ? .no : l.has(status) ? .status : nil }

    private static func read(_ whole: Line, _ depth: Int) -> Steer {
        guard !whole.words.isEmpty, depth < 6 else { return .new }
        if let s = simple(whole) { return s }
        let l = bare(whole)
        if let s = simple(l) { return s }
        let run = chain(whole)
        if run.words == whole.words.count, let s = run.last { return s }
        if run.words > 0, run.words < whole.words.count {
            let r = whole.from(run.words), end = whole.words[run.words - 1]
            if run.last == .stop, r.has(whyStop), !r.has(orders) { return .stop }
            if run.last == .wait, r.has(whyWait), !r.has(orders) { return .wait }
            if run.last == .go, run.words > 1, r.words.count > 1 { return read(r, depth + 1) }
            // "Scrap that look up movie times"
            if run.last == .stop, ["it", "that", "ca", "tomber", "tout"].contains(end.w), r.words.count > 1, r.head(command) > 0, r.head(nouns) == 0 || end.mark { return .replace(r.rest) }
        }
        /// What follows the first words. Nil when nothing does.
        func after(_ n: Int) -> Line? { let r = l.from(n), k = r.head(joins); let t = k > 0 ? r.from(k) : r; return t.words.isEmpty ? nil : t }
        // "Go back one step and press the other one"
        if case let n = l.head(back), n > 0 {
            let said = l.words.prefix(n).map(\.w), many = said.contains("two") || said.contains("deux") || said.contains("2") ? 2 : said.contains("three") || said.contains("trois") || said.contains("3") ? 3 : said.contains("four") || said.contains("quatre") || said.contains("4") ? 4 : 1
            if after(n) == nil || l.words[n - 1].mark || l.from(n).head(joins) > 0 { return .back(many, then: after(n)?.rest) }
        }
        if case let n = l.head(last), n > 0 { return .drop(then: after(n)?.rest) }
        if l.head(lastFirst) > 0, l.has(away) { return .drop(then: l.rest) }
        if case let n = l.head(plan), n > 0, let r = after(n) { return .replace(r.rest) }
        // "And stop", "and also add milk", "and don't send it yet"
        if case let n = l.head(more), n > 0, n < l.words.count {
            let r = bare(l.from(n))
            if n == 1, ["and", "et"].contains(l.words[0].w), let s = simple(r) { return s }
            return r.head(forbids) > 0 || r.has(instead) || l.words[0].w == "et" && r.words[0].w == "si" ? .amend : .add
        }
        // "Forget that, open Spotify": the longest first words that mean stop, closed by a comma or an "and".
        for n in (1..<max(1, min(5, l.words.count))).reversed() where Line(raw: l.raw, words: Array(l.words.prefix(n))).has(stop) && (l.words[n - 1].mark || l.from(n).head(joins) > 0) {
            guard let r = after(n) else { break }
            if r.has(whyStop), !r.has(orders), r.head(command) == 0 || r.has(stop) { return .stop }
            switch read(r, depth + 1) {
            case .go: return .go
            case .stop: return .stop
            case .wait: return .wait
            case .replace(let t): return .replace(t)
            case .new: return .replace(r.rest)
            case .add, .back, .drop, .status, .no: return .amend
            case .amend:      // "forget it, just save it" is still about the same thing
                let open = r.from(r.head(only)), said = open.has(about)
                return !said && open.head(command) > 0 && open.head(forbids) == 0 ? .replace(open.rest) : .amend
            }
        }
        // "Hang on a sec, somebody is at the door"
        for n in (1..<max(1, min(6, l.words.count))).reversed() where l.words[n - 1].mark && Line(raw: l.raw, words: Array(l.words.prefix(n))).has(wait) { if let r = after(n), r.has(whyWait), !r.has(orders), r.head(forbids) == 0 { return .wait } }
        // "Perfect, and now the title", "c'est bon, arrête"
        for n in 1..<max(1, min(5, l.words.count)) where l.words[n - 1].mark && Line(raw: l.raw, words: Array(l.words.prefix(n))).has(go) { if let r = after(n) { return read(r, depth + 1) } }
        if case let n = l.head(turning), n > 0, n < l.words.count {
            let r = bare(l.from(n))
            switch read(r, depth + 1) {
            case .new, .amend: return .amend
            // "No, save it" is instead of what happens, "no, also add two" is not.
            case .add where r.head(more) == 0 && !r.has(extra) && r.head(alsoInside) == 0: return .amend
            case .replace(let t): return .replace(t)
            case let s: return s
            }
        }
        if l.head(dropsThing) > 0 { return .amend }
        if l.head(forbids) > 0 || l.has(instead) { return .amend }
        if l.has(alsoMid) || l.has(extra) || l.head(adds) > 0 || l.head(alsoInside) > 0 || l.head(withIt) > 0 { return .add }
        let word = l.words[0], joined = l.words.count > 1 && word.end < l.raw.endIndex && "-\u{2011}".contains(l.raw[word.end])
        if joined, l.head(avecCa) > 0 { return .add }
        // "Mets-le en bleu" changes it, "mets la musique" is something new.
        if l.head(alters) > 0, !(["le", "la", "les", "lui"].contains(l.words.count > 1 ? l.words[1].w : "") && !joined && ["mets", "fais", "ecris", "appelle", "rends", "traduis"].contains(word.w)) { return .amend }
        if l.head(compares) > 0 { return .amend }
        // Whatever else is said to somebody at work is about the work.
        return l.head(command) > 0 || l.head(wish) > 0 ? .new : .amend      // "in blue", "the second one", "for Friday"
    }

    // MARK: Before the last word
    private static let holds = rx("wait|hold on|hang on|hold it|no|nope|nah|not|stop|sorry|actually|don t|do not|cancel|never ?mind|forget|undo|go back|i mean|i meant|pause|one (?:sec|second|moment)|oops|attends|attendez|non|nan|pas|stoppe|arrete[rz]?|pardon|en fait|plutot|finalement|ne|n|annule[rz]?|oublie|laisse|reviens|je (?:voulais|veux) dire|une (?:seconde|minute)|un (?:instant|moment)|oups|minute")
    /// The sentence begins like a correction, so the next step waits until it is over. Holding is harmless: nothing is lost when it was none.
    static func holds(_ draft: String) -> Bool { let l = bare(line(draft)); return l.head(holds) > 0 }
    /// Words that only make sense together with the request before: "no, the other one", "and also the date".
    static func leansBack(_ text: String) -> Bool {
        let l = bare(line(text)); guard l.words.count > 1, l.words.count < 30 else { return false }
        switch read(text) { case .amend: return l.head(turning) > 0 || l.has(instead) || l.head(alters) > 0 && l.has(about); case .add: return l.head(more) > 0 || l.has(extra); default: return false }
    }
    /// "Stop the music": the first word is an order for something, not a turn.
    static func isOrder(_ text: String) -> Bool { bare(line(text)).head(order) > 0 }
    private static let order = rx("(?:stop|cancel|arrete[rz]?|stoppe|annule[rz]?) (?:the|my|le|la|les|l|mon|ma|mes) [a-z]+")
    /// "Open Notes… no, never mind": the sentence takes itself back.
    static func takenBack(_ text: String) -> Bool {
        let l = trim(line(text)); guard !l.has(dictates), !text.contains(where: { "\"\u{201C}«".contains($0) }), let cut = l.words.dropLast().lastIndex(where: \.mark) else { return false }
        let end = bare(l.from(cut + 1)); return !end.words.isEmpty && end.has(neverMind)
    }
    private static let neverMind = whole("(?:no |non |actually |en fait )?(?:never ?mind(?: that)?|forget (?:it|that|about it)|cancel(?: that)?|laisse tomber|oublie(?: ca)?|annule(?: ca| tout)?|laisse)")
    /// What follows may be the words to write: "tell Bob: sorry, never mind".
    private static let dictates = any("write|say|tell|reply|type|text|send|message|email|answer|note|post|comment|ecris|dis|reponds|envoie|tape|poste|commente|message")
    /// Forbids something that goes out or cannot be undone: from then on such a step asks, whatever was said before.
    static func forbidsGrave(_ text: String) -> Bool { let l = line(text); return l.has(negates) && l.has(grave) }

    /// The request without its last part, and that part. Nil when there is only one.
    static func withoutLast(_ text: String) -> (kept: String, dropped: String)? {
        guard let r = try? NSRegularExpression(pattern: "(?:[,;.]\\s+|\\s+)(?:and then|and also|and|then|et puis|et aussi|et|puis|ensuite)\\s+(?=\\S)|[,;.]\\s+(?=\\S)", options: .caseInsensitive), let m = r.matches(in: text, range: NSRange(text.startIndex..., in: text)).last, let g = Range(m.range, in: text), g.lowerBound > text.startIndex else { return nil }
        return (String(text[..<g.lowerBound]), String(text[g.upperBound...]))
    }
}

/// What the user says while a task runs, on its way to the task. The task takes it at its next safe point; steps wait or end at once.
final class Reins: @unchecked Sendable {
    enum News { case add(String, handsFree: Bool), amend(String, handsFree: Bool), undone([String]), drop }
    /// Nobody holds a sentence longer than this, and a pause nobody ends is given up.
    static let holdFor = 8_000.0, pauseFor = 600_000.0
    private let lock = NSLock()
    private var open = false, sealed = false, busy = 0, news: [News] = [], _turned = false, pausedAt: Double?, heldUntil = 0.0, _stopped = false, _steps = (count: 0, last: "")

    /// The task has its request together and can take more.
    func opens() { lock.withLock { open = !sealed } }
    var isOpen: Bool { lock.withLock { open } }
    /// The steps planned from the older words are void.
    var turned: Bool { lock.withLock { _turned } }
    var paused: Bool { lock.withLock { pausedAt != nil } }
    /// No step may begin right now.
    var stands: Bool { lock.withLock { pausedAt != nil || heldUntil > nowMs() } }
    var waits: Bool { lock.withLock { busy > 0 || pausedAt != nil || heldUntil > nowMs() } }
    var forgotten: Bool { lock.withLock { pausedAt.map { nowMs() - $0 > Self.pauseFor } ?? false } }
    /// The user stopped the task itself, so it says so instead of making room without a word.
    var stopped: Bool { get { lock.withLock { _stopped } } set { lock.withLock { _stopped = newValue } } }
    var steps: (count: Int, last: String) { get { lock.withLock { _steps } } set { lock.withLock { _steps = newValue } } }

    func hold() { lock.withLock { heldUntil = nowMs() + Self.holdFor } }
    func release() { lock.withLock { heldUntil = 0 } }
    func pause() { lock.withLock { pausedAt = nowMs(); heldUntil = 0 } }
    /// True when it was paused.
    func resume() -> Bool { lock.withLock { defer { pausedAt = nil; heldUntil = 0 }; return pausedAt != nil } }

    /// The safety check under way. A question about a step nobody wants any more goes away, and counts as a no.
    private var card: Task<Verdict, Never>?
    func review(_ f: @escaping @Sendable () async -> Verdict) async -> Verdict {
        let t = Task { await f() }
        lock.withLock { card = t }; if turned || stopped { t.cancel() }
        // Whoever cancels the caller, such as a head start that is over, closes the question too.
        let v = await withTaskCancellationHandler { await t.value } onCancel: { t.cancel() }; lock.withLock { card = nil }
        // The user's yes is also a "go on".
        if case .allowed(let ok) = v, ok.approvedByUser, paused { _ = resume() }
        return v
    }
    func dropCard() { lock.withLock { card }?.cancel() }

    /// Work on the task ends here until `give` has been called. False when the task is over already.
    func turn() -> Bool { lock.withLock { guard open else { return false }; busy += 1; _turned = true; heldUntil = 0; return true } }
    func give(_ n: [News], paused: Bool = false) { lock.withLock { busy -= 1; news += n; pausedAt = paused ? nowMs() : nil } }
    /// For what does not disturb the steps under way.
    func add(_ n: News) -> Bool { lock.withLock { guard open else { return false }; news.append(n); pausedAt = nil; heldUntil = 0; return true } }
    /// Called by the task alone. Nil when there is nothing new.
    func take() -> [News]? { lock.withLock { guard busy == 0 else { return nil }; _turned = false; guard !news.isEmpty else { return nil }; defer { news = [] }; return news } }
    var hasNews: Bool { lock.withLock { !news.isEmpty } }
    /// Asked when the work has ended. Without news nothing can come any more.
    func goesOn() -> Bool { lock.withLock { if busy > 0 || !news.isEmpty || _turned { return true }; open = false; sealed = true; return false } }
}

extension Prompts {
    static func added(_ t: String) -> String { "\nWhile you worked the user asked for more. Do it as well, once what is left of the request is done, and never start over:\n" + ask(t) }
    static func corrected(_ t: String) -> String { "\nWhile you worked the user corrected this. It changes only what it is about and everything else of the request still stands. Keep the steps that are done, put right what they made wrong, never start over. \"The other one\" is not the one in the last steps. Where the words disagree, the newest count. If they only ask to stop or to wait, do no step and answer ask| with a short question:\n" + ask(t) }
    static func undone(_ l: [String]) -> String { "\nThe user had these steps taken back, so they are not done and must not be done the same way again: " + l.map { ScreenText.neutral($0, limit: 200) }.joined(separator: "; ") }
    static func dropped(_ t: String?) -> String { t.map { "\nThe user takes this part back, also where it stands above. Leave it out, and if it is done already say so in done:\n" + ask($0) } ?? "\nThe user takes the last part of the request back. Leave it out." }
}

extension Job {
    /// Takes what the user said into the request. Runs on the task's own turn, between two steps.
    func take(_ news: [Reins.News]) {
        if asks.isEmpty { asks = Prompts.ask(request.text) }
        if wants.isEmpty { wants = [request.text] }
        for n in news {
            switch n {
            case .add(let t, let free):
                let end = request.text.trimmingCharacters(in: .whitespacesAndNewlines), all = end + (end.last.map { ".!?,;".contains($0) } == true ? " " : ". ") + t
                more.append(t); hear(all, wants.dropLast() + [all], handsFree: free); asks += Prompts.added(t)
            case .amend(let t, let free):
                more = []; hear(t, wants + [t], handsFree: free || Steering.forbidsGrave(t), corrected: true); asks += Prompts.corrected(t)
            case .undone(let l):
                did.removeLast(min(l.count, did.count)); asks += Prompts.undone(l)
            case .drop:
                // The words go, and with them the permission they gave.
                let last = more.popLast(), now = request.text
                let cut = last.flatMap { l in now.hasSuffix(l) ? (kept: String(now.dropLast(l.count)).trimmingCharacters(in: CharacterSet(charactersIn: " .,")), dropped: l) : nil } ?? Steering.withoutLast(now)
                if let cut { hear(cut.kept, wants.dropLast() + [cut.kept], handsFree: false) } else { careful() }      // nobody knows which part, so nothing risky counts as asked for
                asks += Prompts.dropped(cut?.dropped)
            }
        }
        // A changed task gets its tries back, and its ending is checked anew.
        failsInARow = 0; failures = [:]; tried = []; recovered = false; askedTwice = false; unmoved = 0; agains = 0; slips = 0; checked = false; chessOver = false; quiet = false
    }
}

extension GlideAgent {
    /// True while a task runs that the user's words can change.
    public var isWorking: Bool { running != nil }
    /// The task waits for the user. Nothing else should begin by itself meanwhile.
    public var isPaused: Bool { running?.reins.paused ?? false }
    /// The running task will take these words, so nothing need be shown or started for them.
    public func steers(_ text: String) -> Bool {
        guard let job = running, secrets?.keepsBack(text) != true, !text.contains(Shield.gone) else { return false }
        switch Steering.read(text) { case .new, .replace: return false; case .wait, .go, .stop, .status, .no: return true; case .add, .amend, .back, .drop: return isOwn(job) }
    }
    /// They can mean nothing but the running task, so what Skyglide answers by itself is not asked first. "Pause the music" and "and set a timer" may be for those.
    public func isAboutTask(_ text: String) -> Bool {
        guard steers(text) else { return false }
        switch Steering.read(text) { case .add: return false; case .amend: return Steering.leansBack(text) && !Steering.isOrder(text); default: return true }
    }
    /// The words held a step back and turned out to be for something else.
    public func letGo() { running?.reins.release() }

    /// Call it with everything heard so far, also before the last word. When it begins like a correction, the next step waits for the rest of it.
    /// Returns at once, shows nothing and sends the words nowhere.
    public func heard(_ draft: String) { if let job = running, Steering.holds(draft) { job.reins.hold() } }

    /// Changes the running task with what the user says. Nil when there is none, or when the words are a request of their own.
    func steer(_ r: Request) async -> AgentOutcome? {
        // The words of a step that a Claude asked for come from a screen: they never steer.
        switch r.origin { case .voice, .typed: break; default: return nil }
        guard Handed.now == nil, let job = running, secrets?.keepsBack(r.text) != true, !r.text.contains(Shield.gone) else { return nil }
        let read = Steering.read(r.text), reins = job.reins
        // "Also show me before you send it" may not wait for the steps under way: one of them may be the sending.
        let said = read == .add && Steering.forbidsGrave(r.text) ? .amend : read
        if secrets?.distrusts(r) == true { switch said { case .add, .amend, .drop, .back: job.steeredByButton = true; default: break } }
        func ok(_ en: String, _ fr: String) -> AgentOutcome { AgentOutcome(.done, r.language == .fr ? fr : en) }
        func show(_ en: String, _ fr: String, _ d: String, _ df: String, _ o: [String]) async { await MainActor.run { presenter.show(.needsHelp(title: r.language == .fr ? fr : en, detail: r.language == .fr ? df : d, options: o)) } }
        let choices = r.language == .fr ? ["Continue", "Arrête"] : ["Go on", "Stop"]
        switch said {
        case .new, .replace: return nil
        case .wait, .no:
            reins.pause()
            // A question on the screen waits by itself, and anything shown over it would answer it with no.
            while job.reviewing, reins.paused { try? await Task.sleep(nanoseconds: 10_000_000) }
            guard reins.paused, live(job) else { return ok("Paused", "En pause") }
            if said == .no { await show("What should I change?", "Qu’est-ce que je change\u{202F}?", "I wait. Nothing is lost.", "J’attends. Rien n’est perdu.", choices) }
            else { await show("Paused", "En pause", "Say go on, or tell me what to change.", "Dites-moi de continuer, ou ce qu’il faut changer.", choices) }
            return ok("Paused", "En pause")
        case .go:
            if reins.resume() { await self.show(job, .thinking(job.say("Going on", "Je continue"))) }
            return ok("Going on", "Je continue")
        case .status:
            let s = reins.steps, fr = r.language == .fr
            let t = s.count == 0 ? (fr ? "Je commence tout juste" : "I have only just begun") : (fr ? "\(s.count) étape\(s.count > 1 ? "s" : "") faite\(s.count > 1 ? "s" : ""), la dernière : \(s.last)" : "\(s.count) step\(s.count > 1 ? "s" : "") done, the last one: \(s.last)")
            if !job.reviewing { await self.show(job, .thinking(t)) }; reins.release(); return ok(t, t)
        case .stop:
            reins.stopped = true; job.cancel(); await hush()
            let until = nowMs() + 1000; while !job.finished, nowMs() < until { try? await Task.sleep(nanoseconds: 5_000_000) }
            return ok("Stopped", "Arrêté")
        case .add:
            guard isOwn(job), reins.add(.add(r.text, handsFree: r.handsFree)) else { return nil }
            return ok("I will do that too", "Je fais ça aussi")
        case .amend, .drop, .back:
            guard isOwn(job) else { return nil }
            // Undo has no card of its own, so a voice from anywhere only gets the button for it.
            if case .back = said, r.handsFree { reins.pause(); await show("Undo the last step?", "Annuler la dernière étape\u{202F}?", "I wait. Nothing is lost.", "J’attends. Rien n’est perdu.", [r.language == .fr ? "Annule la dernière étape" : "Undo the last step"] + choices); return ok("Paused", "En pause") }
            guard reins.turn() else { return nil }
            reins.dropCard()
            await hush()
            switch said {
            case .drop(let then): reins.give([.drop] + (then.map { [.amend($0, handsFree: r.handsFree)] } ?? []))
            case .back(let n, let then):
                var lines: [String] = []
                await job.mutex.run { for _ in 0..<n { guard let d = job.did.dropLast(lines.count).last, d.canUndo, let u = try? await hands.undoLast(), u.ok else { return }; lines.append(d.line) } }
                // A page that was opened has no undo of its own: the model finds the way back.
                guard !lines.isEmpty else { reins.give([.amend(r.text, handsFree: r.handsFree)]); break }
                reins.give([.undone(lines)] + (then.map { [.amend($0, handsFree: r.handsFree)] } ?? []), paused: then == nil)
                if then == nil { await show("Taken back: \(lines.joined(separator: ", "))", "Annulé : \(lines.joined(separator: ", "))", "What should I do instead?", "Je fais quoi à la place\u{202F}?", choices) }
            default: reins.give([.amend(r.text, handsFree: r.handsFree)])
            }
            return ok("Changed", "C’est changé")
        }
    }
    /// The user's own task, and not one that only points at things.
    private func isOwn(_ job: Job) -> Bool { switch job.request.origin { case .voice, .typed: !job.handed && job.showing == .no && job.reins.isOpen; default: false } }

    /// Goes on with a task the user has changed, with everything it did, noted and opened.
    func carryOn(_ job: Job) async -> AgentOutcome {
        guard await listen(job) else { return await finish(job, .stopped) }
        await show(job, .thinking(job.say("Thinking", "Réflexion")))
        return await loop(job, facts: "", again: true)
    }
    /// Waits while the user holds the task, then takes in what they said. False when there is nothing new.
    func listen(_ job: Job) async -> Bool {
        while job.reins.waits {
            guard !job.cancelled, !stop.isStopped else { return false }
            if job.reins.forgotten { job.reins.stopped = true; job.cancel(); return false }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        let turned = job.reins.turned
        guard !job.cancelled, !stop.isStopped, let news = job.reins.take() else { return turned }
        job.take(news)
        if turned || job.snapshot == nil { _ = await look(job, job.pendingApp) }
        return true
    }
    /// Before and after every review: while the user corrects or pauses, no step is done.
    func free(_ job: Job) async -> Bool {
        let from = nowMs(); defer { job.stoodFor = nowMs() - from }
        while live(job), job.reins.stands {
            if job.reins.forgotten { job.reins.stopped = true; job.cancel(); return false }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        return live(job)
    }
    private var running: Job? { lock.withLock { current.flatMap { $0.cancelled ? nil : $0 } } }
    private func hush() async { async let a: Void = fast.interrupt(); async let b: Void = strong.interrupt(); async let c: Void = writer.interrupt(); async let d: Void? = seer?.interrupt(); async let e: Void = designer.interrupt(); async let f: Void = solver.interrupt(); _ = await (a, b, c, d, e, f) }
}
