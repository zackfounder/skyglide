import Foundation

/// One finished or stopped task of today, in a few words.
public struct DayTask: Sendable, Equatable, Identifiable { public let id: UUID, asked: String, ended: String, at: Date }

/// The last ten tasks of today, so that "do the same for London" or "go on with the report" finds what it is about.
/// In memory only: gone at midnight, when Skyglide closes, and when the user says so. Nothing from private mode, sensitive mode or a chat gets in.
final class DayTasks: @unchecked Sendable {
    static let most = 10
    struct One { let id: UUID, past: GlideAgent.Past, asked: String, words: Set<String> }
    private var all: [One] = []      // oldest first; only touched with the agent's lock held
    var clock: () -> Date = Date.init
    /// "Send that to him" names nothing, so it means the last task only while that one is fresh. In seconds.
    var fresh = 600.0

    func add(_ p: GlideAgent.Past, id: UUID, asked: String, from: UUID?) {
        var p = p; p.ending = Self.short(p.ending, 500); p.lines = p.lines.suffix(6).map { Self.short($0, 160) }; p.course = nil; p.wants = p.wants.suffix(6).map { Self.short($0, 400) }; p.asks = Self.short(p.asks, 600); p.question = nil
        // "Change it to a later one" is still about the train, so the words of the task it grew out of stay with it.
        let old = from.flatMap { f in all.first { $0.id == f }?.words } ?? []
        all.append(One(id: id, past: p, asked: Self.short(asked, 200), words: old.union(TaskWords.content(asked)).union(TaskWords.content(Self.short(p.ending, 200)))))
        if all.count > Self.most { all.removeFirst(all.count - Self.most) }
    }
    func clear() { all = [] }
    var tasks: [One] { let now = clock(); all.removeAll { !Calendar.current.isDate($0.past.at, inSameDayAs: now) }; return all }
    /// The task these words refer to. Nil: they ask for something by themselves. `here`: something is selected that they may mean.
    func meant(by text: String, here: Bool = false) -> One? { let all = tasks; return TaskWords.pick(text, all, isFresh: !here && all.last.map { clock().timeIntervalSince($0.past.at) < fresh } ?? false) }
    private static func short(_ s: String, _ n: Int) -> String { s.count > n ? s.prefix(n) + "…" : s }
}

/// Whether a request leans on an earlier one. The words must say so: "that", "the same", "again", "finish the ...". One word in common is not enough.
enum TaskWords {
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    static func fold(_ s: String) -> [String] { var w = PageFind.fold(s), i = 0; while i + 1 < w.count { if w[i] == "week", w[i + 1] == "end" { w[i] = "weekend"; w.remove(at: i + 1) }; i += 1 }; return w }
    /// Days, months and hours. Two requests for the same Friday have nothing to do with each other.
    private static let time = set("today tonight tomorrow yesterday day days date dates week weeks weekend month months year years morning afternoon evening night noon midnight hour hours minute minutes am pm monday tuesday wednesday thursday friday saturday sunday january february march april june july august september october november december aujourd hui demain hier jour jours journee semaine semaines mois annee annees an ans matin matinee apres midi aprem soir soiree nuit minuit heure heures lundi mardi mercredi jeudi vendredi samedi dimanche janvier fevrier mars avril mai juin juillet aout septembre octobre novembre decembre prochain prochaine")
    private static let nearby = set("this these ce cet cette ces"), ownDays = set("today tonight tomorrow yesterday aujourd demain hier")
    private static func isNumber(_ s: String) -> Bool { s.first!.isNumber && s.allSatisfy { $0.isNumber || "hamp".contains($0) } }
    /// Without the "this" of "this Friday" and "ce matin", without "this email", which is the one on the screen, and without the "that" that only joins two halves of a sentence.
    private static func plainly(_ w: [String]) -> [String] {
        var out: [String] = [], i = 0
        while i < w.count {
            let x = w[i], y = i + 1 < w.count ? w[i + 1] : "", z = i + 2 < w.count ? w[i + 2] : ""
            if nearby.contains(x) || x == "that", !ownDays.contains(y), time.contains(y) || !y.isEmpty && isNumber(y) && time.contains(z) || ["coming", "next", "last"].contains(y) && time.contains(z) { i += 1; continue }
            if nearby.contains(x), onScreen.contains(y) { i += 2; continue }
            if x == "that", i > 0, joins.contains(y) { i += 1; continue }
            out.append(x); i += 1
        }
        return out
    }
    private static let joins = set("the i we he she they you my our his her there")

    /// Points at something said or done before.
    private static let pointing = set("that this it those these them him her same too also again instead ca cela ceci lui leur meme memes pareil aussi encore celui celle deja lequel laquelle rest reste")
    /// Says a second time, or goes on.
    private static let repeating = set("redonne remontre rouvre reouvre reopen redis redire rappelle redo repeat resend refais refaire renvoie renvoyer relis relance retry continue finish resume complete termine terminer finis finir continuer reprends reprendre poursuis")
    /// Does something with what is there already.
    private static let using = set("change modify edit move postpone reschedule finish complete continue resume send forward share save print copy paste put add remove cancel redo rewrite fix correct shorten book reserve reply answer attach rename translate reread call modifie modifier changer deplace decale reporte finis finir termine terminer continue continuer reprends reprendre envoie envoyer transfere transferer partage partager enregistre sauvegarde imprime imprimer copie colle mets mettre ajoute ajouter rajoute enleve retire annule annuler refais refaire reecris corrige corriger raccourcis reserve reserver reponds repondre joins renomme traduis traduire appelle appeler rends")
    /// Asks what an earlier answer was.
    private static let past = set("was were did said had found etait etaient disait coutait avait avais trouve deja again")
    private static let definite = set("the that this those these my his her le la les l ce cet cette ces mon ma mes du des au aux")
    private static let indefinite = set("two three four five six deux trois quatre cinq a an some another new un une nouveau nouvelle nouvel autre")
    private static let empty = set("there the a an all any some of on for with about to from in at or and but if my your our me us i you he she we they is are was were be been do does did have has had can could would will should please just now then so what who when where which how why much many go get make let s t re ve ll d m not no yes ok hey need want like one ones thing up out off over into as by le la les l un une des de du et ou mais si mon ma mes ton ta tes son sa ses votre vos notre nos je tu il elle on nous vous ils elles ce cet cette ces est sont suis es ete etre a ai as ont avez avoir ne n pas plus que qu qui quoi quel quelle quels quelles quand comment combien pourquoi dans sur avec pour par en y au aux se me te moi toi peux peut pouvez veux voudrais fait faire fais va vas aller stp svp merci done message task")
    private static let verbs = set("check look find write open show tell give search read see use take keep set start stop turn run play try wait help work explain compare verifie regarde cherche trouve ecris ecrire ouvre montre dis donne lis lire vois prends garde lance joue essaie aide explique cree creer create draft note")

    /// Between "the" and the word it belongs to stands none of these: in "the weather in Paris" only the weather is known.
    private static let between = set("in at on for from about with into near of to a en dans sur pour par avec vers chez de d")
    private static let about = set("about regarding concerning for on pour sur concernant")

    static func content(_ s: String) -> Set<String> { content(fold(s)) }
    private static func content(_ w: [String]) -> Set<String> { Set(w.enumerated().filter { i, x in !(isNumber(x) && (i > 0 && time.contains(w[i - 1]) || i + 1 < w.count && time.contains(w[i + 1]))) }.map(\.element).filter { !time.contains($0) && ($0.count > 1 || $0.first!.isNumber) && !empty.contains($0) && !verbs.contains($0) && !pointing.contains($0) && !using.contains($0) && !repeating.contains($0) }) }
    private static func same(_ a: String, _ b: String) -> Bool {
        if a == b || WordPairs.same(a, b) { return true }; let n = min(a.count, b.count); return n >= 4 && abs(a.count - b.count) <= 3 && a.prefix(max(4, n - 1)) == b.prefix(max(4, n - 1))
    }

    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static func has(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    private static let polite = "^(?:(?:ok|okay|please|now|and|then|so|hey|great|thanks|good|perfect|yes|alors|et|maintenant|merci|super|parfait|oui|bon|skyglide|can you|could you|would you|will you|i want you to|i d like you to|tu peux|peux tu|pouvez vous|est ce que tu peux|s il te plait|s il vous plait) )*"
    /// About the task before and nothing else: "do the same for London", "send that to him", "mets ça dans une note", "again but in blue".
    private static let bare = [rx(polite + "(?:do |make |try )?(?:it |that |this )?(?:the )?(?:exact )?same(?: thing| one| search)?(?: again| but| for| with| in| to| on| from| as|$)"), rx(polite + "(?:(?:fais|refais|fait|faites) )?(?:la |le |exactement la )?(?:meme chose|pareil|idem)(?: pour| avec| en| mais| a| dans| sur|$)"),
                               rx(polite + "(?:send|forward|email|text|share|save|print|copy|paste|put|add|attach|translate|shorten|rewrite|redo|repeat|finish|change|undo|read|turn|move) (?:it|that|this|them|those)(?: again| back)?(?: to| in| into| as| for| with| on| by| out| under| shorter| longer| later|$)"),
                               rx(polite + "(?:do|try) (?:it|that|this) (?:again|over|once more)"),
                               rx(polite + "(?:envoie|transfere|partage|enregistre|imprime|copie|colle|mets|ajoute|joins|traduis|raccourcis|reecris|refais|repete|termine|finis|change|redis|relis|lis)(?: moi)?(?: (?:le|la|les))?(?: lui| leur)?(?: ca| cela)(?: a| au| dans| en| sur| pour| par| comme| plus|$)"), rx(polite + "(?:envoie|transfere|montre|donne) (?:le|la|les) (?:lui|leur)"),
                               rx(polite + "(?:redis|repete|rappelle)(?: moi)? (?:combien|quand|ou|quel|quelle|ce que)"), rx(polite + "(?:refais|recommence|continue|reprends|redo|repeat)(?: (?:it|that|ca|le|la))?$"), rx(polite + "(?:what|how much|how long|when|where|who) (?:was|were|did) (?:it|that|they|he|she)(?: again| cost| say|$)"), rx("^(?:c etait|c est) (?:combien|quoi|quand|ou) deja$")]
    /// "That app", "this window": what is on the screen, not a task.
    private static let onScreen = set("app window tab screen page button dock icon menu picture pictures image images photo photos video videos song music volume brightness light sound wifi website site link links file files folder folders document documents text field paragraph sentence word email emails mail message messages desktop fenetre onglet ecran bouton icone chanson musique son lumiere lien fichier fichiers dossier texte phrase mot paragraphe appli application")
    private static let goingOn = rx(polite + "(?:go on|carry on|keep going|continue|resume|finish|complete|pick up|go back to|get back to|continue|reprends|reprendre|termine|terminer|finis|finir|poursuis|retourne|reviens)(?: (?:with|on|writing|working on|a|sur|avec|ecrire|d ecrire|de))* (?:the|that|my|le|la|les|l|mon|ma|mes|ce|cette) ")

    static func goesOn(_ text: String) -> Bool { has(goingOn, fold(text).joined(separator: " ")) }
    static func pick(_ text: String, _ tasks: [DayTasks.One], isFresh: Bool) -> DayTasks.One? {
        guard !tasks.isEmpty, text.count < 240 else { return nil }
        let all = fold(text), w = plainly(all), t = w.joined(separator: " "); guard w.count > 1 else { return nil }
        // "Send Sam a message about the meeting" makes something new. What it is about is no sign of the task before.
        let new = w.firstIndex(where: using.contains).flatMap { v in w[(v + 1)...].prefix(4).firstIndex(where: indefinite.contains) }, topic = new.flatMap { n in w[n...].firstIndex(where: about.contains) } ?? w.count
        let own = content(w), points = w.contains(where: pointing.contains), uses = w.prefix(8).contains(where: using.contains), repeats = w.contains(where: repeating.contains), asksBack = w.indices.contains { past.contains(w[$0]) && (w[$0] != "trouve" || $0 > 0 && ["as", "a", "ai", "avais", "avait", "avez"].contains(w[$0 - 1])) } || t.contains("en est ou") || t.contains("ou en est"), goes = has(goingOn, t)
        /// The words in common that are named as something known: "the letter", "that Lyon train". "A train to Lyon" is a new one.
        func shared(_ o: DayTasks.One) -> (all: Int, known: Bool) {
            var n = 0, known = false
            for (i, x) in w.enumerated() where own.contains(x) && o.words.contains(where: { same(x, $0) }) {
                n += 1; guard i < topic else { continue }
                let near = w[max(0, i - 3)..<i], lead = near.lastIndex(where: between.contains).map { near[($0 + 1)...] } ?? near; if lead.contains(where: definite.contains), !lead.contains(where: indefinite.contains) { known = true }
            }
            return (n, known)
        }
        var best: (DayTasks.One, Int)?
        for o in tasks.reversed() {
            let (n, known) = shared(o); guard n > 0 else { continue }
            // Pointing with "that" or "too" and one word of the task; working on "the" thing it was about; or asking what the answer was.
            guard goes && known || points && (known || uses || repeats || asksBack || n > 1) || known && (uses || repeats) || asksBack && (known || n > 1) else { continue }
            if best == nil || n > best!.1 { best = (o, n) }
        }
        if let b = best { return b.0 }
        // "How much was it this weekend again": what they name is a day, and they ask what was said about it.
        if own.isEmpty, asksBack, let o = tasks.last(where: { !Set(fold($0.asked)).intersection(time).isDisjoint(with: w) }) { return o }
        // Nothing in common, so only words that are about a task and nothing else, and then it is the last one, soon after it.
        return isFresh && bare.contains { has($0, t) } && Set(all).isDisjoint(with: onScreen) ? tasks.last : nil
    }
    private static let this = rx(polite + "(?:(?:send|forward|email|text|share|save|print|copy|paste|put|add|attach|translate|shorten|rewrite|change|read|turn|explain|summari[sz]e|fix|correct|make|look up|search for) (?:it|that|this|them|these|those)|(?:envoie|transfere|partage|enregistre|imprime|copie|colle|mets|ajoute|joins|traduis|raccourcis|reecris|resume|explique|corrige|change|lis)(?: moi)?(?: lui| leur)? (?:ca|cela|ceci))(?: |$)")
    /// "Translate this into French": with something selected, that is what they mean.
    static func isAboutThis(_ text: String) -> Bool { text.count < 240 && has(this, fold(text).joined(separator: " ")) }
    /// "It" and "that" may still be what was just made. "This" is not.
    static func saysThis(_ text: String) -> Bool { !Set(fold(text)).isDisjoint(with: ["this", "these", "ceci"]) }

    private static let starts = rx(polite + "(?:open|write|find|search|look up|look for|show|make|create|play|start|book|buy|call|tell|explain|compare|check|draw|design|translate|set|turn|what|who|when|where|how|why|which|is|are|does|do|ouvre|ecris|trouve|cherche|montre|fais|cree|joue|lance|reserve|achete|appelle|dis|explique|compare|verifie|dessine|traduis|mets|quel|quelle|quels|quelles|qui|quand|ou|comment|combien|pourquoi|est ce) ")
    /// A request of its own: a whole order or question that points at nothing and shares nothing with the task before.
    static func standsAlone(_ text: String, after p: GlideAgent.Past) -> Bool {
        let w = plainly(fold(text)); guard w.count > 1, has(starts, w.joined(separator: " ")), w.allSatisfy({ !pointing.contains($0) }) else { return false }
        let old = content((p.wants + [p.asks, String(p.ending.prefix(300))]).joined(separator: " ")), own = content(w)
        return !own.isEmpty && !own.contains { x in old.contains { same(x, $0) } }
    }
}
