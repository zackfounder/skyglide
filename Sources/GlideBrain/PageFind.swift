import Foundation
import GlideKit

/// "The flights table", "yesterday's report about scooters", "la page sur les moteurs": which kept page is meant, if any.
/// The words must ask to see something that was there before, and a kept page must carry them. Any doubt is a nil, and the request goes on.
enum PageFind {
    struct Ask: Equatable { var subject: [String] = [], kind: PageKind?, time: ClosedRange<Date>?, isBack = false, hasNoun = false }

    static func fold(_ s: String) -> [String] {
        s.replacingOccurrences(of: "œ", with: "oe").folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX")).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static func phrases(_ s: String) -> [[String]] { s.split(separator: "|").map { $0.split(separator: " ").map(String.init) }.sorted { $0.count > $1.count } }

    private static let polite = phrases("please|hey|ok|okay|so|and|now|actually|let s|wait|um|uh|hmm|can you|could you|would you|will you|can i|could i|may i|let me|i want you to|i d like you to|i want to|i d like to|i need to|i need|i want|skyglide|glide|just|quickly|s il te plait|s il vous plait|stp|svp|alors|bon|euh|dis|maintenant|tu peux|peux tu|pouvez vous|vous pouvez|tu pourrais|pourrais tu|est ce que tu peux|est ce que je peux|je peux|je veux|je voudrais|j aimerais|on peut|il me faut|vite")
    /// Asks for something that was there.
    private static let strong = phrases("reopen|re open|open up again|bring back|bring me back|put back|pull up|pull back up|reshow|show again|see again|look at again|rouvre|rouvrir|rouvrez|reouvre|reouvrir|remontre|remontrer|remontrez|remets|remettre|remettez|reaffiche|reafficher|refais voir|refais moi voir|fais revoir|fais moi revoir|revoir|revoyons")
    /// The same, but also said about places and searches, so the kind of page has to be named: "find the flights table".
    private static let mild = phrases("bring me|bring|get back|get me back|pull|find|dig up|find me|dig out|retrouve|retrouver|ressors|ressortir|retourne a|retourne sur|retourne|reviens a|reviens sur|reviens|ramene|where is|where s|where did|ou est|ou sont|c est ou|elle est ou|il est ou|go back to|take me back to")
    private static let weak = phrases("show|open|see|display|bring up|give|look at|have a look at|take a look at|view|get|let me see|montre|montrer|montrez|affiche|afficher|affichez|ouvre|ouvrir|ouvrez|voir|fais voir|regarder|donne|passe")
    private static let me = phrases("me|moi|us|nous|up")
    private static let definite = set("the that this those these my your our le la les l ce cet cette ces mon ma mes ton ta tes votre vos notre nos yesterday last today celui celle"), indefinite = set("a an some another new any more un une des nouveau nouvelle autre")
    /// Things that are not our page, and work to be done on it or anew.
    private static let foreign = set("tab tabs window windows file files document documents doc docs folder folders app apps browser chrome safari firefox arc website site web link url email emails mail mails excel word sheet sheets spreadsheet spreadsheets numbers keynote notion google note notes wikipedia pdf photo photos image images picture pictures video videos code terminal contents screen desktop dock message messages song music playlist calendar setting settings preferences folder reminder reminders timer and but without instead sort add remove change make create write compare draw design update updated latest current newest onglet onglets fenetre fenetres fichier fichiers document documents dossier dossiers navigateur lien tableur courriel courriels mail mails navigation musique chanson calendrier reglages ecran bureau rappel mais sans trie ajoute enleve change plutot matieres bord fais cree ecris compare dessine actualise actuel actuels how why what when which who comment pourquoi quand quel quelle qui")
    private static let nouns = set("design designs page pages table tables tableau tableaux comparison comparisons comparatif comparaison chart charts graph graphs graphique graphiques courbe infographic infographie diagram schema overview report rapport poster posters flyer flyers affiche affiches logo logos logotype banner banniere brochure prospectus certificate certificat invitation invitations presentation presentations slide slides slideshow slideshows deck decks diaporama diaporamas diapo diapos diapositive diapositives explanation explainer explication explications guide summary resume list liste recipes recipe recettes recette drawing drawings dessin dessins illustration 3d model modele animation fiche lesson lecon")
    /// The user may well have a file of this kind, so "find the report about scooters" is left to those who look for files.
    private static let alsoFiles = set("report reports rapport rapports presentation presentations slide slides slideshow slideshows deck decks diaporama diaporamas diapo diapos diapositive diapositives logo logos logotype poster posters flyer flyers affiche affiches banner banniere brochure prospectus certificate certificat invitation invitations guide summary resume list liste fiche lesson lecon drawing drawings dessin dessins illustration model modele animation recipe recipes recette recettes")
    private static let opening = phrases("open|ouvre|ouvrir|ouvrez|get")
    private static let vague = set("thing things stuff one ones truc trucs machin chose celui celle")
    private static let again = phrases("again|back|once more|from before|from earlier|earlier|before|encore une fois|encore|a nouveau|de nouveau|de tout a l heure|tout a l heure|d avant|de tantot|deja")
    /// "You made", "que tu as faite", "I asked for".
    private static let made = try! NSRegularExpression(pattern: " (?:(?:that |which )?(?:you|we|i) (?:just |ve |had |have |already )?(?:did|made|drew|built|wrote|created|showed|gave|prepared|done|asked for|looked at|had|saw|opened)(?: (?:for )?me)?|que (?:tu|vous|j|je|on) (?:(?:m |me |nous )?(?:as|avez|avais|aviez|ai|a|avait) )?(?:deja )?(?:fait|faite|cree|creee|montre|montree|dessine|dessinee|prepare|preparee|donne|donnee|demande|demandee|regarde|regardee|vu|vue))(?= )")
    private static let plain = set("since depuis the a an all any some every of on for with about to from in at or my your our me us i this that these those it its is are was did go last same big small nice whole full long short pretty illustrated comparative s le la les l un une des de du d sur avec pour par dans ou en a au aux mon ma mes ton ta tes votre vos notre nos ce cet cette ces tous toutes tout toute dernier derniere meme grand grande petit petite beau belle joli jolie illustre illustree qui que qu y j ai as parlait parle parlant showing explaining explains explained explique expliquait under between")

    static func read(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> Ask? {
        guard text.count < 160 else { return nil }
        var w = fold(text); while let i = w.indices.dropLast().first(where: { w[$0] == "slide" && w[$0 + 1] == "show" }) { w[i] = "slideshow"; w.remove(at: i + 1) }; guard w.count > 1 else { return nil }
        func drop(_ list: [[String]]) -> Bool { for p in list where w.count >= p.count && Array(w.prefix(p.count)) == p { w.removeFirst(p.count); return true }; return false }
        while drop(polite) {}
        var ask = Ask()
        var isMild = false, isOpening = false
        if drop(strong) { ask.isBack = true } else if drop(mild) { isMild = true } else if drop(opening) { isOpening = true } else if !drop(weak) { guard let f = w.first, definite.contains(f) else { return nil } }
        while drop(me) {}; while drop(polite) {}
        // A new thing is asked for with "a" or "some". What was there is "the", or nothing at all after "reopen".
        guard let f = w.first, !indefinite.contains(f), definite.contains(f) || ask.isBack || isMild else { return nil }
        var t = " " + w.joined(separator: " ") + " "
        if let r = made.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)).flatMap({ Range($0.range, in: t) }) { t.removeSubrange(r); ask.isBack = true }
        ask.time = PageTime.take(&t, now: now, calendar: calendar)
        for a in again { let p = " " + a.joined(separator: " ") + " "; if t.contains(p) { t = t.replacingOccurrences(of: p, with: " "); ask.isBack = true } }
        w = t.split(separator: " ").map(String.init)
        guard Set(w).isDisjoint(with: foreign) else { return nil }
        ask.kind = w.compactMap { PageKind.said[$0] }.first; ask.hasNoun = w.contains(where: nouns.contains)
        if !ask.hasNoun, !w.contains(where: vague.contains), !ask.isBack { return nil }
        // Here the user must say that it was there before, or name a thing that is only ever a page.
        if isMild || isOpening, !ask.isBack, ask.hasNoun, w.allSatisfy({ !nouns.contains($0) || alsoFiles.contains($0) }) { return nil }
        ask.subject = w.filter { !plain.contains($0) && !nouns.contains($0) && !vague.contains($0) }
        return ask.subject.isEmpty && ask.time == nil && !(ask.isBack && ask.kind != nil) ? nil : ask      // "that poster design again" is the newest of its kind
    }

    private static func same(_ a: String, _ b: String) -> Bool {
        if a == b || WordPairs.same(a, b) { return true }; let n = min(a.count, b.count); guard n >= 4, abs(a.count - b.count) <= 3 else { return false }
        return a.prefix(max(4, n - 1)) == b.prefix(max(4, n - 1))
    }
    /// The newest page that carries what was said best.
    static func find(_ a: Ask, in titles: [PageShelf.Title]) -> PageShelf.Title? {
        let kinds = titles.filter { a.kind == nil || $0.kinds.contains(a.kind!) }
        guard !a.subject.isEmpty else { return a.hasNoun ? kinds.first { a.time?.contains($0.at) ?? true } : nil }
        var best: (PageShelf.Title, Double)?
        for t in titles.sorted(by: { $0.at > $1.at }) {
            let main = a.subject.filter { s in t.words.contains { same(s, $0) } }.count, more = a.subject.filter { s in !t.words.contains { same(s, $0) } && t.more.contains { same(s, $0) } }.count
            let inTime = a.time?.contains(t.at) == true, hits = main + more, n = a.subject.count
            // One word may be off when most of it fits and the words, or the time, surely mean a page from before.
            guard main > 0, hits == n || hits * 2 > n && (a.isBack || inTime) || hits * 2 == n && inTime && a.hasNoun else { continue }
            let score = Double(main) + Double(more) / 2 + (inTime ? 1.5 : 0) + (a.kind.map(t.kinds.contains) == true ? 0.5 : 0)
            if best == nil || score > best!.1 { best = (t, score) }
        }
        return best?.0
    }
}

/// "Yesterday", "ce matin", "vendredi dernier", "il y a deux jours": a stretch of time in the past.
enum PageTime {
    private static let numbers = ["one": 1, "a": 1, "two": 2, "couple": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "un": 1, "une": 1, "deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "sept": 7]
    private static let weekdays = ["sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4, "thursday": 5, "friday": 6, "saturday": 7, "dimanche": 1, "lundi": 2, "mardi": 3, "mercredi": 4, "jeudi": 5, "vendredi": 6, "samedi": 7]
    private static let part = "(?: (morning|afternoon|evening|night|matin|apres midi|aprem|soir))?", lead = "(?:(?:from|of|on|de|du|d|le|l) )?"
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: " \(lead)(?:\(p))(?= )") }
    private static let ago = [rx("(\\d+|[a-z]+) (days?|weeks?) ago"), rx("il y a (\\d+|[a-z]+) (jours?|semaines?)")]
    private static let weekday = rx("(?:last |on )?(sunday|monday|tuesday|wednesday|thursday|friday|saturday|dimanche|lundi|mardi|mercredi|jeudi|vendredi|samedi)\(part)(?: s)?( dernier| passe)?")
    private static let near: [(NSRegularExpression, Int)] = [(rx("(?:the day before yesterday|avant hier)\(part)"), 2), (rx("(?:yesterday|hier|last(?= night))\(part)(?: s)?"), 1), (rx("(?:this|ce|cet|cette) (morning|afternoon|evening|matin|apres midi|aprem|soir)(?: s)?"), 0), (rx("(?:today|aujourd hui)(?: s)?"), 0)]
    private static let week = rx("(?:last week|la semaine derniere|semaine derniere|la semaine passee)(?: s)?"), thisWeek = rx("(?:this week|cette semaine|earlier this week|the other day|l autre jour)(?: s)?")

    /// Finds the time and takes its words out.
    static func take(_ t: inout String, now: Date, calendar c: Calendar) -> ClosedRange<Date>? {
        func cut(_ r: NSRegularExpression) -> [String]? {
            guard let m = r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let all = Range(m.range, in: t) else { return nil }
            let g = (1..<max(1, m.numberOfRanges)).map { Range(m.range(at: $0), in: t).map { String(t[$0]) } ?? "" }; t.removeSubrange(all); return g
        }
        let today = c.startOfDay(for: now)
        func day(_ back: Int, _ part: String = "") -> ClosedRange<Date>? {
            guard let d = c.date(byAdding: .day, value: -back, to: today) else { return nil }
            func at(_ h: Double) -> Date { d.addingTimeInterval(h * 3600) }
            switch part { case "morning", "matin": return d...at(12.5); case "afternoon", "apres midi", "aprem": return at(11.5)...at(18.5); case "evening", "soir", "night": return at(16.5)...at(28); default: return d...at(24).addingTimeInterval(-1) }
        }
        for r in ago { if let g = cut(r), let n = Int(g[0]) ?? numbers[g[0]] { let weeks = g[1].hasPrefix("week") || g[1].hasPrefix("sem"); return weeks ? day(n * 7 + 3)!.lowerBound...day(max(0, n * 7 - 3))!.upperBound : day(n) } }
        for (r, n) in near { if let g = cut(r) { return day(n, g.first ?? "") } }
        if cut(week) != nil, let w = c.dateInterval(of: .weekOfYear, for: now)?.start, let from = c.date(byAdding: .day, value: -8, to: w) { return from...max(w, day(5)!.upperBound) }
        if cut(thisWeek) != nil { return day(7)!.lowerBound...now }
        if let g = cut(weekday), let n = weekdays[g[0]] { let back = (c.component(.weekday, from: now) - n + 7) % 7; return day(back == 0 ? 7 : back, g[1]) }
        return nil
    }
    static func said(_ d: Date, _ l: Language, now: Date = Date(), calendar c: Calendar = .current) -> String {
        let n = c.dateComponents([.day], from: c.startOfDay(for: d), to: c.startOfDay(for: now)).day ?? 0
        if n <= 0 { return l == .en ? "today" : "aujourd’hui" }; if n == 1 { return l == .en ? "yesterday" : "hier" }
        let f = DateFormatter(); f.locale = Locale(identifier: l == .en ? "en_GB" : "fr_FR"); f.timeZone = c.timeZone; f.dateFormat = n < 7 ? "EEEE" : "d MMMM"; return f.string(from: d)
    }
}

/// The day a page was made, as people say it.
public enum PageDay { public static func said(_ d: Date, _ l: Language) -> String { PageTime.said(d, l) } }
