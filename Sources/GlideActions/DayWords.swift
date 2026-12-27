import Foundation
import GlideKit

/// A pattern that is compiled once, and only when the day is first asked for.
struct Rx: @unchecked Sendable {
    let r: NSRegularExpression
    init(_ p: String) { r = try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
    func has(_ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    /// The groups of every match, the whole match first.
    func all(_ s: String) -> [[String?]] { r.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { m in (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } } } }
    func cut(_ s: String, _ by: String = " ") -> String { r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: by) }
}

/// What a request about the calendar means, read from plain words in English and French. Everything that is not certain is nil.
enum DayAsk: Equatable {
    case agenda(DateInterval, part: DayWords.Part?)
    case next
    /// `until` is nil for one moment.
    case free(Date, until: Date?, wholeDay: Bool)
    case add(DayEvent)
    case mail
}

enum DayWords {
    enum Part: String, Sendable { case morning, afternoon, evening
        var hours: (Int, Int) { switch self { case .morning: (0, 12); case .afternoon: (12, 18); case .evening: (18, 24) } }
        static func of(_ s: String) -> Part? { let t = s.lowercased(); return t.contains("morning") || t.contains("matin") ? .morning : t.contains("noon") || t.contains("midi") ? .afternoon : ["evening", "night", "soir"].contains { t.contains($0) } ? .evening : nil }
    }

    // MARK: The gate. Most requests end here.
    private static let gate = Rx("\\b(calendar|schedule|agenda|calendrier|planning|programme|emploi du temps|day|journ[ée]e|meetings?|events?|appointments?|r[ée]unions?|rendez-vous|rdv|[ée]v[ée]nements?|free|available|busy|libre|dispo|disponible|occup[ée]e?|e-?mails?|mails?|courriels?|i have|i got|i on|j'ai|ai-je|pr[ée]vu)\\b|^(add|schedule|put|create|ajoute[rz]?|rajoute|mets|planifie[rz]?|programme|cr[ée]e|note|inscris|when's|what's on)\\b")
    private static let polite = Rx("^(please|can you|could you|would you|hey|hi|ok|okay|so|s'il te pla[iî]t|s'il vous pla[iî]t|tu peux|peux-tu|pouvez-vous|est-ce que tu peux|tell me(?= wh)|dis-moi(?= (qu|c'est|quand|si |[àa] )))[ ,]+")
    private static let thanks = Rx("[ ,]*(\\b(please|thanks|thank you|merci|s'il te pla[iî]t|s'il vous pla[iî]t))?[ .!?\u{202F}\u{A0}]*$")

    static func tidy(_ s: String) -> String? {
        guard s.utf8.count <= 240 else { return nil }
        var t = s.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\u{2019}", with: "'")
        guard !t.contains(where: \.isNewline), !t.isEmpty else { return nil }
        for _ in 0..<3 { let c = polite.cut(t, ""); if c == t { break }; t = c }
        // The full stop of "3 p.m." is given back.
        t = thanks.cut(t, "")
        return t.isEmpty ? nil : t
    }

    static func read(_ text: String, now: Date, calendar: Calendar) -> (ask: DayAsk, language: Language)? {
        guard let t = tidy(text), gate.has(t) else { return nil }
        return body(t, french.has(t) ? .fr : .en, now, calendar)
    }
    /// The words that start a request tell its language. The reply uses the same one.
    private static let french = Rx("^(ajoute|rajoute|mets|planifie|programme|cr[ée]e|note\\b.*\\b(mon|l'agenda)\\b|inscris|qu'|qu |que |quel|c'est|quand|j'ai|ai-je|je |suis-je|est-ce|combien|montre|mon |mes |ma |il y a|y a|y'a|des |du |[àa] quelle|prochain|rappelle|nouveaux? |t'as|dis)")

    private static func body(_ t: String, _ l: Language, _ now: Date, _ cal: Calendar) -> (ask: DayAsk, language: Language)? {
        if (l == .en ? mailEn : mailFr).has(t) { return (.mail, l) }
        if (l == .en ? nextEn : nextFr).has(t) { return (.next, l) }
        if adding.has(t) { return add(t, l, now, cal).map { (.add($0), l) } }
        guard (l == .en ? asksEn : asksFr).has(t), let w = When(t, now: now, calendar: cal), w.minutes == nil || w.time != nil else { return nil }
        let rest = w.rest
        if (l == .en ? freeEn : freeFr).has(rest) { return free(w, now, cal).map { ($0, l) } }
        guard w.time == nil else { return nil }
        // Without a day it is today, but only when the calendar was named.
        guard (l == .en ? listEn : listFr).has(rest), w.day != nil || (l == .en ? namedEn : namedFr).has(rest) else { return nil }
        let day = w.day ?? cal.startOfDay(for: now)
        guard let span = w.part.map({ part($0, of: day, cal) }) ?? cal.dateInterval(of: .day, for: day) else { return nil }
        return (.agenda(span, part: w.part), l)
    }

    // MARK: Questions. What is left once the day and the time are taken out must match from start to end.
    private static let mailEn = Rx("^(do i have |have i got |did i get |is there |are there |got )?(any |some )?((new|unread|any) (e-?mails?|mails?)|(e-?mails?|mails?) unread)( in (apple )?mail)?$|^how many (new |unread )?(e-?mails?|mails?)( do i have| have i got| are there| are unread)?( in (apple )?mail)?$")
    private static let mailFr = Rx("^(est-ce que )?(j'ai |ai-je |il y a |y a-t-il |y a )?(re[çc]u )?(des |de |un |du )?(nouveaux? (e-?mails?|mails?|courriels?)|(e-?mails?|mails?|courriels?) non lus?)( dans mail)?$|^(j'ai |il y a )?combien (de |d')(nouveaux? )?(e-?mails?|mails?|courriels?)( non lus?)?( j'ai| ai-je| est-ce que j'ai)?( non lus?)?$")
    private static let nextEn = Rx("^((when|what|what time|when's|what's)( is|'s)? )?my next (meeting|event|appointment)( today)?$|^what do i have next$|^(when|what time) do i have my next (meeting|event|appointment)$")
    private static let nextFr = Rx("^((quand|quelle?|c'est quand|c'est quoi|[àa] quelle heure)( est| commence)? )?(ma prochaine r[ée]union|mon prochain (rendez-vous|rdv|[ée]v[ée]nement))$|^(quand|[àa] quelle heure) (est-ce que j'ai|j'ai|ai-je) (ma prochaine r[ée]union|mon prochain (rendez-vous|rdv|[ée]v[ée]nement))$")
    private static let asksEn = Rx("^(what|show|tell|do i|have i|am i|my |how many|which)"), asksFr = Rx("^(qu'|que |quel|c'est|j'ai|ai-je|je suis|suis-je|est-ce|combien|montre|mon |mes |il y a|y a|dis)")
    private static let freeEn = Rx("^am i (free|available|busy)$|^do i have time$"), freeFr = Rx("^(est-ce que )?(je suis|suis-je) (libre|dispo|disponible|occup[ée]e?)$|^(est-ce que j'ai|j'ai|ai-je) du temps( libre)?$")
    private static let listEn = Rx("^what('s| is)( there)?( planned)? (on|in) (my|the) (calendar|schedule|agenda)( for)?$|^what('s| is) (planned|scheduled)$|^what('s| is) my (schedule|agenda|day)( like| look like| looking like)?$|^what does my (day|calendar|schedule|agenda) look like$|^what (do i have|have i got)( going)?( on| planned| scheduled)?( (on|in) my (calendar|schedule|agenda))?$|^(what|which|how many) (meetings|events|appointments) (do i have|have i got)$|^(do i have|have i got) (any |a )?(anything|something|meetings?|events?|appointments?)( planned| scheduled| on)?( (on|in) my (calendar|schedule|agenda))?$|^(show|tell)( me)? (my|the) (calendar|schedule|agenda|day|meetings|events|appointments)( for)?$|^my (calendar|schedule|agenda|meetings|events|appointments)( for)?$")
    private static let listFr = Rx("^(qu'est-ce que j'ai|qu'est-ce qu'il y a|j'ai quoi|qu'ai-je|il y a quoi|y a quoi)( de pr[ée]vu| pr[ée]vu)?( (dans|sur|[àa]) (mon|l') ?(calendrier|agenda|planning|programme))?$|^(qu'est-ce qui est|c'est quoi) pr[ée]vu( (dans|sur|[àa]) mon (calendrier|agenda|planning))?$|^(quel est|c'est quoi) mon (programme|planning|agenda|emploi du temps)$|^(quel(le)?s|combien de) (r[ée]unions|rendez-vous|rdv|[ée]v[ée]nements) (j'ai|ai-je|est-ce que j'ai)$|^(est-ce que )?(j'ai|ai-je) (des |une? )?(quelque chose|r[ée]unions?|rendez-vous|rdv|[ée]v[ée]nements?)( de pr[ée]vus?| pr[ée]vue?s?)?( dans mon (calendrier|agenda))?$|^montre(-| )moi (mon|mes) (calendrier|agenda|planning|programme|r[ée]unions|rendez-vous|rdv|journ[ée]e)$|^(mon|mes) (calendrier|agenda|planning|programme|r[ée]unions|rendez-vous|rdv)$")
    /// Showing or naming the calendar with no day may mean the app itself, so only a question counts.
    private static let namedEn = Rx("^what.*(calendar|schedule|agenda)|^what('s| is| does) my day"), namedFr = Rx("^(qu|c'est|j'ai|il y a|y a).*(calendrier|agenda|planning|programme|emploi du temps)")

    private static func part(_ p: Part, of day: Date, _ cal: Calendar) -> DateInterval {
        let a = cal.date(byAdding: .hour, value: p.hours.0, to: day) ?? day
        return DateInterval(start: at(p.hours.0, 0, day, cal) ?? a, end: p.hours.1 == 24 ? cal.date(byAdding: .day, value: 1, to: day) ?? a : at(p.hours.1, 0, day, cal) ?? a)
    }
    static func at(_ h: Int, _ m: Int, _ day: Date, _ cal: Calendar) -> Date? {
        var c = cal.dateComponents([.year, .month, .day], from: day); c.hour = h; c.minute = m; return cal.date(from: c)
    }
    private static func free(_ w: When, _ now: Date, _ cal: Calendar) -> DayAsk? {
        let day = w.day ?? cal.startOfDay(for: now)
        if let t = w.time {
            guard let h = t.hour(w.part, title: "", sure: false), let a = at(h.0, h.1, day, cal), a >= now.addingTimeInterval(-60) else { return nil }
            let b = w.end.flatMap { $0.after(h, w.part) }.flatMap { at($0.0, $0.1, day, cal) } ?? w.minutes.map { a.addingTimeInterval(Double($0) * 60) }
            guard w.end == nil || b != nil else { return nil }
            return .free(a, until: b, wholeDay: false)
        }
        // "Am I free" alone means now.
        guard w.day != nil else { return w.part == nil ? .free(now, until: nil, wholeDay: false) : nil }
        guard let span = w.part.map({ part($0, of: day, cal) }) ?? cal.dateInterval(of: .day, for: day), span.end > now else { return nil }
        return .free(max(span.start, day == cal.startOfDay(for: now) ? now : span.start), until: span.end, wholeDay: w.part == nil)
    }

    // MARK: Adding
    private static let adding = Rx("^(add|schedule|put|create|ajoute[rz]?|rajoute|mets|planifie[rz]?|programme|cr[ée]e|note|inscris)(-moi| moi| me)? ")
    /// These verbs mean many things, so the calendar must be named too.
    private static let vague = Rx("^(put|create|mets|cr[ée]e|note|inscris) ")
    /// These also set up machines and posts, so the thing itself must sound like an appointment.
    private static let soft = Rx("^(schedule|planifie[rz]?|programme) "), meets = Rx("\\b(meetings?|calls?|lunch|dinner|breakfast|brunch|coffee|drinks?|appointments?|interviews?|dentist|doctor|visit|class|lesson|party|r[ée]unions?|rendez-vous|rdv|appels?|d[ée]jeuner|d[îi]ner|caf[ée]|entretiens?|dentiste|m[ée]decin|docteur|visite|cours|soir[ée]e)\\b")
    private static let toCalendar = Rx("\\b(to|in|into|on|dans|sur|[àa]) (my |the |mon |l'|le )(calendar|agenda|schedule|calendrier|planning)\\b")
    private static let entry = Rx("^(an? |une? )?(calendar |new |nouvel )?(event|entry|[ée]v[ée]nement)( called| named| titled|:| appel[ée]| intitul[ée]| nomm[ée])? +")
    private static let article = Rx("^(an?|the|my|une?|le|la|les|mon|ma|mes|du|de la) +|^l'")
    /// Things that are not entries of a calendar, other apps, several orders in one, people to invite, and words that point at the screen.
    private static let notOurs = Rx("\\b(reminders?|remind|rappels?|rappelle|tasks?|t[âa]ches?|to-?dos?|notes?|timers?|minuteurs?|alarms?|alarmes?|e-?mails?|mails?|courriels?|messages?|sms|posts?|tweets?|stor(y|ies)|reels?|invit\\w*|attendees?|participants?|send|envo\\w+|slides?|rows?|columns?|lignes?|colonnes?|cells?|cellules?|photos?|pictures?|images?|songs?|playlists?|files?|fichiers?|folders?|dossiers?|pages?|documents?|docs?|comments?|commentaires?|lists?|listes?|cart|panier|notion|todoist|trello|slack|google|outlook|teams|zoom|linear|jira|asana|excel|calendars?|agendas?|calendriers?|plannings?|every|each|daily|weekly|monthly|chaque|tous|toutes|this|that|these|those|[çc]a|cela|ceci|cette|cet|ce|selected|move|reschedule|delete|cancel|d[ée]place|supprime|annule|contacts?|bold|italics?|headings?|titles?|titres?|buttons?|boutons?|links?|liens?|sections?|charts?|formulas?|tags?|labels?|fields?|filters?|users?|members?|membres?|money|credits?|time|zone|utc|gmt|est|edt|pst|pdt|cet|bst|unless|except|sauf|if|si|or|ou|maybe|peut-[êe]tre)\\b|@|://|\\bto (my|the|a)\\b|\\b(in|into|on) (my|the)\\b|\\b(dans|sur) (mon|ma|mes|le|la|les|l')|\\b[àa] (ma|mon|mes)\\b")
    private static let secondOrder = Rx("[;,]? ?\\b(and|then|et|puis|ensuite)\\b (?:then |puis |ensuite )?(tell|email|text|call|open|play|ask|let|add|put|schedule|create|show|check|book|find|dis|pr[ée]viens|appelle|ouvre|ajoute|mets|demande|montre|v[ée]rifie|r[ée]serve|trouve|cherche)\\b")
    private static let loose = Rx("^(at|on|in|for|with|to|from|by|and|[àa]|le|pour|avec|dans|de|et|d')\\b|\\b(at|on|in|for|with|to|from|by|and|[àa]|le|la|pour|avec|dans|de|et|un|une|the|a|an)$")
    private static let allDay = Rx("[, ]*\\b(all day|toute la journ[ée]e)\\b"), spaces = Rx("\\s+")
    private static let nameless = Rx("^(event|something|thing|stuff|entry|[ée]v[ée]nement|truc|quelque chose)$")

    private static func add(_ t: String, _ l: Language, _ now: Date, _ cal: Calendar) -> DayEvent? {
        guard !secondOrder.has(t) else { return nil }
        let named = toCalendar.has(t), whole = allDay.has(t)
        guard named || !vague.has(t) else { return nil }
        guard let w = When(allDay.cut(toCalendar.cut(adding.cut(t, ""))), now: now, calendar: cal) else { return nil }
        var name = entry.cut(w.rest, "")
        name = article.cut(name, "").trimmingCharacters(in: CharacterSet(charactersIn: " ,.:;\"“”«»"))
        guard (2...80).contains(name.count), name.first?.isLetter == true, !notOurs.has(name), !loose.has(name), !nameless.has(name) else { return nil }
        guard named || !soft.has(t) || meets.has(name) else { return nil }
        name = name.prefix(1).uppercased() + name.dropFirst()
        if whole {
            guard let d = w.day, w.time == nil, w.minutes == nil, w.part == nil, !w.sameWeekday, let e = cal.date(byAdding: .day, value: 1, to: d) else { return nil }
            return DayEvent(title: name, start: d, end: e, allDay: true)
        }
        guard let time = w.time, w.day != nil || named, !w.sameWeekday else { return nil }
        guard let h = time.hour(w.part, title: name, sure: true), let a = at(h.0, h.1, w.day ?? cal.startOfDay(for: now), cal), a > now else { return nil }
        var b = a.addingTimeInterval(Double(w.minutes ?? 60) * 60)
        if let e = w.end { guard w.minutes == nil, let x = e.after(h, w.part), let y = at(x.0, x.1, w.day ?? cal.startOfDay(for: now), cal) else { return nil }; b = y }
        guard b > a, b.timeIntervalSince(a) <= 12 * 3600 else { return nil }
        return DayEvent(title: name, start: a, end: b)
    }
}

/// A time as it was said. Which half of the day a bare "3" means is decided with the rest of the sentence.
struct Clock: Equatable {
    var h: Int, m = 0, pm: Bool?
    static let words: [String: Int] = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12,
        "une": 1, "deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "sept": 7, "huit": 8, "neuf": 9, "dix": 10, "onze": 11, "douze": 12, "treize": 13, "quatorze": 14, "quinze": 15, "seize": 16, "dix-sept": 17, "dix-huit": 18, "dix-neuf": 19, "vingt": 20, "vingt et une": 21, "vingt-et-une": 21, "vingt-deux": 22, "vingt-trois": 23]
    static let number = "(?:\\d{1,2}|" + words.keys.sorted { $0.count > $1.count }.joined(separator: "|") + ")"
    /// Never alone: `marked` says by itself that it is a time, `bare` needs a word in front.
    private static let half = "(?:p\\.?m\\b\\.?|a\\.?m\\b\\.?|o'clock\\b)"
    static let marked = "(?:(?:half past|quarter past|quarter to) \(number)(?: ?\(half))?|\(number) ?(?:heures?|h)\\b(?: ?[0-5]\\d\\b| et demie\\b| et quart\\b| moins le quart\\b)?|\\d{1,2} ?h ?[0-5]\\d\\b|\\d{1,2}[:.][0-5]\\d(?: ?\(half))?|\(number) ?(?:o'clock )?\(half)|noon\\b|midday\\b|midi et demie?\\b|midi\\b)"
    static let bare = "(?:\(number) (?:thirty|fifteen|forty[- ]five)\\b|\(number)\\b)"
    private static let start = Rx("^(?:(half past|quarter past|quarter to) )?(\(number))"), minutes = Rx("(?:[:.h]|heures?) ?([0-5]\\d)")

    init?(_ s: String) {
        let t = s.lowercased()
        if t.hasPrefix("noon") || t.hasPrefix("midday") || t.hasPrefix("midi") { h = 12; m = t.contains("demi") ? 30 : 0; pm = true; return }
        guard let g = Self.start.all(t).first, let n = g[2], let v = Int(n) ?? Self.words[n] else { return nil }
        h = v
        if let x = Self.minutes.all(t).first?[1].flatMap(Int.init) { m = x }
        if t.contains("thirty") || t.contains("demie") || g[1] == "half past" { m = 30 } else if t.contains("fifteen") || t.contains("et quart") || g[1] == "quarter past" { m = 15 } else if t.contains("forty") { m = 45 }
        if g[1] == "quarter to" || t.contains("moins le quart") { m = 45; h -= 1; if h == 0 { h = 12 } }
        if t.range(of: "\\d ?p\\.?m|[a-z] p\\.?m", options: .regularExpression) != nil { pm = true } else if t.range(of: "\\d ?a\\.?m\\b|[a-z] a\\.?m\\b", options: .regularExpression) != nil { pm = false }
        guard h <= 23, pm == nil || (1...12).contains(h) else { return nil }
    }
    private static let evening = Rx("\\b(dinner|drinks?|party|concert|movies?|cinema|theat(re|er)|d[îi]ner|soir[ée]e|ap[ée]ro|f[êe]te|films?|cin[ée]ma|cin[ée]|spectacle)\\b"), morning = Rx("\\b(breakfast|petit[- ]d[ée]j\\w*|sunrise)\\b")
    private static let early = Rx("\\b(flights?|planes?|trains?|vols?|avions?|wake|r[ée]veil|gym|run|running|jogging|yoga|taxi|uber|bus|airport|a[ée]roport|night|nuit)\\b")
    /// Nil when both halves of the day are possible. `sure` is for writing: there 6 and 7 stay open.
    func hour(_ p: DayWords.Part?, title: String, sure: Bool) -> (Int, Int)? {
        if let pm { return (h % 12 + (pm ? 12 : 0), m) }
        if h >= 12 { return p == .morning ? nil : (h, m) }
        guard h > 0 else { return nil }
        switch p {
        case .morning: return (h, m)
        case .afternoon: return h <= 7 ? (h + 12, m) : nil
        case .evening: return h >= 4 ? (h + 12, m) : nil
        case nil: break
        }
        if Self.morning.has(title) { return h >= 5 ? (h, m) : nil }
        if Self.evening.has(title) { return h >= 4 ? (h + 12, m) : nil }
        if sure, h <= 7, Self.early.has(title) || h >= 6 { return nil }
        return (h <= 7 ? h + 12 : h, m)
    }
    /// The end of a span: the first time after the start that these words can mean.
    func after(_ a: (Int, Int), _ p: DayWords.Part?) -> (Int, Int)? {
        let all = pm != nil || h >= 12 ? [hour(nil, title: "", sure: false)].compactMap { $0 } : [(h, m), (h + 12, m)]
        return all.first { $0.0 * 60 + $0.1 > a.0 * 60 + a.1 }
    }
}

/// The day, the time and the length in a sentence, and the sentence without them. Nil when something about time stays unclear.
struct When {
    private(set) var day: Date?, part: DayWords.Part?, time: Clock?, end: Clock?, minutes: Int?, rest: String
    /// "On Friday" said on a Friday: reading may take today, writing must not guess.
    private(set) var sameWeekday = false

    private static let weekdays = ["sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4, "thursday": 5, "friday": 6, "saturday": 7, "dimanche": 1, "lundi": 2, "mardi": 3, "mercredi": 4, "jeudi": 5, "vendredi": 6, "samedi": 7]
    private static let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
    private static let mois = ["janvier", "f[ée]vrier", "mars", "avril", "mai", "juin", "juillet", "ao[ûu]t", "septembre", "octobre", "novembre", "d[ée]cembre"]
    private static let month = "(" + (months + mois).joined(separator: "|") + ")"
    private static let unclear = Rx("\\b(yesterday|hier|last|dernier|derni[èe]re|next (week|month|year|\(months.joined(separator: "|"))|\(weekdays.keys.joined(separator: "|")))|(\(weekdays.keys.joined(separator: "|"))) (prochain|en huit|next)|semaine|weeks?|weekends?|week-ends?|month|mois|(mon|tues|wednes|thurs|fri|satur|sun)days|(lun|mar|mercre|jeu|vendre|same)dis|tomorrow week|midnight|minuit|around|about|vers|environ|before|avant|(?<!day )after|apr[èe]s(?!-)|until|jusqu'|either|or)\\b|\\d/\\d|\\d-\\d")
    // A day may carry a part: tomorrow morning, vendredi soir.
    private static let tail = "(?: ?,? ?(?:in the |at |au |du |de l'|dans la )?(morning|afternoon|evening|night|matin|apr[èe]s-midi|soir)\\b)?"
    private static let near = Rx("\\b(?:for |on |pour )?(?:(the day after tomorrow|day after tomorrow|apr[èe]s-demain|tomorrow|demain|today|aujourd'hui)\\b\(tail)|(tonight|this morning|this afternoon|this evening|ce matin|cet apr[èe]s-midi|cette apr[èe]s-midi|ce soir)\\b)")
    private static let far = Rx("\\b(?:in (\\d{1,3}) days?|dans (\\d{1,3}) jours?)\\b")
    private static let weekday = Rx("\\b(?:on |this |for |le |ce |pour )*(\(weekdays.keys.joined(separator: "|")))\\b\(tail)")
    private static let dayMonth = Rx("\\b(?:on |for |the |le |pour )*(\\d{1,2})(?:st|nd|rd|th|er)? (?:of )?\(month)\\b(?:,? (20\\d\\d))?\(tail)"), monthDay = Rx("\\b(?:on |for )?\(month) (?:the )?(\\d{1,2})(?:st|nd|rd|th)?\\b(?![:.]\\d| ?(?:am|pm|h)\\b)(?:,? (20\\d\\d)\\b)?\(tail)")
    private static let dayOnly = Rx("\\b(?:on|for) the (\\d{1,2})(?:st|nd|rd|th)\\b|\\ble (\\d{1,2}|1er)\\b(?! ?(?:h|heures?)\\b|:)")
    private static let span = Rx("\\b(?:from|between|de|entre) (\(Clock.marked)|\(Clock.bare)) ?(?:to|and|till|[àa]|et) (\(Clock.marked)|\(Clock.bare))\(tail)")
    /// A bare number is a time only after "at", and only when no street or name follows.
    private static let one = Rx("(?:\\b(?:at|for|[àa])|(?<![\\w'])[àa])? ?(?<![\\w.:])(\(Clock.marked))\(tail)"), after = Rx("\\bat (\(Clock.bare))\(tail)(?=\\s*(?:$|[,\u{1}]|(?:with|for|in|on|about)\\b))")
    private static let long = Rx("\\b(?:for|pendant|durant|during|lasting|d'|de) ?(?:(half an hour|une demi[- ]heure)|(an?|one|une|two|three|four|deux|trois|quatre|\\d{1,2})(?:[.,](5))?(?: |-)?(?:hours?|heures?|h)(?: ?([0-5]\\d))?( and a half| et demie)?|(\\d{1,3}) ?(?:minutes?|mins?|mn))\\b")
    private static let leftover = Rx("\\b(?:at|from|until) \(Clock.number)\\b|\\b(?:de|pendant|durant|during|lasting) \\d|(?<![\\w'])[àa] \\d|\\b(quarts?|(?<!happy )hours?|heures?|minutes?|pendant|durant|during|lasting)\\b|\\b\\d{1,2} ?(?:h|heures?|am|pm|minutes?|mins?|hours?|days?|jours?)\\b|\\d:\\d\\d|\\b(today|tomorrow|tonight|aujourd'hui|demain|noon|midi|\(weekdays.keys.joined(separator: "|")))\\b")
    private static let gaps = Rx("[ \u{1}]+")

    /// Without any of these there is no day and no time, which one look can tell.
    private static let hint = Rx("\\d|\\b(today|tomorrow|tonight|noon|midday|midi|matin|soir|apr[èe]s|aujourd'hui|demain|morning|afternoon|evening|half|quarter|hours?|heures?|h|\(weekdays.keys.joined(separator: "|")))\\b|(?<![\\w'])(at|[àa]|from|de) \(Clock.number)\\b")

    init?(_ text: String, now: Date, calendar cal: Calendar) {
        rest = text
        guard Self.hint.has(text) else { return }
        var s = text; let today = cal.startOfDay(for: now)
        var days: [Date] = [], parts: [DayWords.Part] = []
        func note(_ x: String?) { if let p = x.flatMap(DayWords.Part.of) { parts.append(p) } }
        func plus(_ n: Int) -> Date? { cal.date(byAdding: .day, value: n, to: today) }
        // Counted from day one, so a year without the 29th of February is not turned into March.
        func date(_ d: Int, _ m: Int?, _ y: Int?) -> Date? {
            let c = cal.dateComponents([.year, .month], from: today)
            for i in 0..<(y != nil ? 1 : m == nil ? 3 : 5) {
                var n = DateComponents(year: y ?? c.year! + (m == nil ? 0 : i), month: m ?? c.month! + i, day: 1)
                guard let f = cal.date(from: n), let r = cal.range(of: .day, in: .month, for: f), r.contains(d) else { continue }
                n.day = d
                if let x = cal.date(from: n), x >= today || y != nil { return x }
            }
            return nil
        }
        func number(_ m: String) -> Int? { for (i, p) in Self.months.enumerated() where m.lowercased() == p { return i + 1 }
            for (i, p) in Self.mois.enumerated() where m.range(of: "^\(p)$", options: [.regularExpression, .caseInsensitive]) != nil { return i + 1 }; return nil }
        func take(_ r: Rx, _ f: ([String?]) -> Bool) -> Bool { let a = r.all(s); guard !a.isEmpty else { return true }; s = r.cut(s, " \u{1} "); return a.allSatisfy(f) }

        // Lengths first, since "for 2 hours" also looks like a time.
        var lengths: [Int] = []
        // "dans 3 heures" and "de 15 h à 16 h" are not lengths.
        let spans = Self.span.all(s)
        guard spans.count <= 1 else { return nil }
        if let g = spans.first { time = Clock(g[1]!); end = Clock(g[2]!); note(g[3]); guard time != nil, end != nil else { return nil }; s = Self.span.cut(s, " \u{1} ")
            if end!.pm != nil, time!.pm == nil, time!.h < 12 { var t = time!; t.pm = end!.pm; if let a = t.hour(nil, title: "", sure: false), let b = end!.hour(nil, title: "", sure: false), a.0 * 60 + a.1 < b.0 * 60 + b.1 { time = t } else { time!.pm = false } }
        }
        guard take(Self.long, { g in
            if g[1] != nil { lengths.append(30) } else if let m = g[6].flatMap(Int.init) { lengths.append(m) }
            else if let n = g[2]?.lowercased() { lengths.append((n == "a" || n == "an" ? 1 : Clock.words[n] ?? Int(n) ?? 0) * 60 + (g[3] != nil || g[5] != nil ? 30 : 0) + (g[4].flatMap(Int.init) ?? 0)) }
            return true
        }), lengths.count <= 1, lengths.allSatisfy({ (5...720).contains($0) }) else { return nil }
        minutes = lengths.first
        guard take(Self.dayMonth, { g in note(g[4]); guard let m = g[2].flatMap(number), let d = Int(g[1]!), let x = date(d, m, g[3].flatMap(Int.init)) else { return false }; days.append(x); return true }),
              take(Self.monthDay, { g in note(g[4]); guard let m = g[1].flatMap(number), let d = Int(g[2]!), let x = date(d, m, g[3].flatMap(Int.init)) else { return false }; days.append(x); return true }),
              take(Self.dayOnly, { g in guard let n = (g[1] ?? g[2]).flatMap({ Int($0.replacingOccurrences(of: "er", with: "")) }), let x = date(n, nil, nil) else { return false }; days.append(x); return true }),
              !Self.unclear.has(s) else { return nil }
        guard take(Self.near, { g in
            note(g[2]); note(g[3])
            let t = (g[1] ?? "").lowercased(), n = t.contains("after") || t.hasPrefix("apr") ? 2 : t == "tomorrow" || t == "demain" ? 1 : 0
            if let d = plus(n) { days.append(d) }; return true
        }), take(Self.far, { g in guard let n = (g[1] ?? g[2]).flatMap(Int.init), let d = plus(n) else { return false }; days.append(d); return true }) else { return nil }
        var named: Int?
        guard take(Self.weekday, { g in note(g[2]); let n = Self.weekdays[g[1]!.lowercased()]; defer { named = n }; return named == nil || named == n }) else { return nil }
        if let n = named {
            let ahead = (n - cal.component(.weekday, from: today) + 7) % 7
            // "Friday 8 January" must agree with itself.
            if let d = days.first { guard cal.component(.weekday, from: d) == n else { return nil } } else if let d = plus(ahead) { days.append(d); sameWeekday = ahead == 0 }
        }
        guard Set(days).count <= 1 else { return nil }
        day = days.first
        var times: [Clock] = [], fine = true
        func hear(_ g: [String?]) -> Bool { note(g[2]); if let c = Clock(g[1]!) { times.append(c) } else { fine = false }; return true }
        _ = take(Self.one, hear); _ = take(Self.after, hear)
        guard fine, times.count + (time == nil ? 0 : 1) <= 1, Set(parts).count <= 1 else { return nil }
        time = time ?? times.first; part = parts.first
        guard !Self.leftover.has(s) else { return nil }
        rest = Self.gaps.cut(s).trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
    }
}
