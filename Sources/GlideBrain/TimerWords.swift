import Foundation
import GlideKit

/// What a sentence about timers, alarms and reminders asks for. English and French share one grammar, because people mix them ("mets un timer").
/// The whole sentence has to fit. One word too many is nil, and then somebody smarter reads it.
enum TimerCommand: Equatable {
    case set([Wish]), left(Target?), list(TimerKind), cancel(Target), add(Double, Target?), pause(Target), resume(Target), snooze(Double?), hush

    struct Wish: Equatable { var kind: TimerKind, name = "", when: When }
    enum When: Equatable { case after(Span), at(Moment) }
    /// Which running one is meant. `name` is folded. `loose`: only a name was said, so it may be about something else.
    struct Target: Equatable { var kind: TimerKind, all = false, name = "", span: Span? = nil, clock: Clock? = nil, loose = false }
    struct Span: Equatable { var seconds = 0.0, days = 0; var total: Double { seconds + Double(days) * 86_400 } }
    enum Part: Equatable { case morning, afternoon, evening, night, am, pm }
    /// `midnight` and noon are said as words, so they are never read as something else.
    struct Clock: Equatable { var hour: Int, minute = 0, part: Part? = nil, exact = false }
    struct Day: Equatable { var offset: Int? = nil, weekday: Int? = nil, part: Part? = nil }
    struct Moment: Equatable { var clock: Clock, day: Day? = nil }
}

struct TimerWords {
    let language: Language
    private let said: String, t: [Token]
    private var i = 0, end = 0
    private var joined = false      // an "and" stood inside a length, which in a list of timers can mean two of them
    private var missing = 0         // "two timers, 5 minutes and 10 minutes": how many have to follow

    /// Nothing certain: nil.
    static func parse(_ text: String, language: Language) -> (TimerCommand, Language)? {
        guard text.utf8.count <= 400, var w = TimerWords(text, language) else { return nil }
        return w.command().map { ($0, w.language) }
    }

    // MARK: Words
    private struct Token { let key: String, range: Range<String.Index>; var comma = false, colon = false, stop = false; var isDigits: Bool { key.utf8.first.map { $0 < 58 && $0 > 47 } ?? false } }

    private static let gate: Set<String> = ["timer", "timers", "countdown", "alarm", "alarms", "reminder", "reminders", "remind", "wake", "minuteur", "minuteurs", "minuterie", "minuteries", "alarme", "alarmes", "reveil", "reveils", "rappel", "rappels", "rappelle", "rappelez", "rappeler", "reveille", "reveillez", "reveiller", "rebours", "chrono",
        "left", "longer", "remaining", "reste", "restant", "snooze", "repousse", "reporte", "decale", "minute", "minutes", "min", "mins", "seconds", "secondes", "hour", "hours", "heure", "heures", "stop", "dismiss", "quiet", "silence", "arrete", "stoppe", "eteins", "coupe", "off"]
    private static let french: Set<String> = ["minuteur", "minuteurs", "minuterie", "alarme", "alarmes", "reveil", "rappel", "rappels", "mets", "mettre", "lance", "regle", "reveille", "reveillez", "reveiller", "rappelle", "rappelez", "rappeler", "tu", "peux", "voudrais", "moi", "dans", "demain", "combien", "reste", "annule", "arrete", "supprime", "ajoute", "rajoute", "encore", "heure", "heures", "pour", "les", "des", "quels", "quelles", "mes", "reprends", "repousse", "reporte", "eteins", "coupe", "stoppe", "une", "de"]
    private static let english: Set<String> = ["set", "alarm", "alarms", "reminder", "reminders", "remind", "wake", "me", "the", "for", "hour", "hours", "how", "what", "which", "cancel", "add", "more", "another", "in", "at", "tomorrow", "my", "left", "resume", "delete", "clear", "an", "and", "dismiss", "off", "it", "start", "second", "seconds"]

    private init?(_ text: String, _ asked: Language) {
        said = text
        var out: [Token] = [], comma = false, colon = false, stop = false, p = text.startIndex
        let short: Set<String> = ["mr", "mrs", "ms", "dr", "st", "mme", "mlle", "min", "sec", "h", "m", "a", "p"]
        func at(_ q: String.Index) -> Character? { q < text.endIndex ? text[q] : nil }
        func digit(_ c: Character?) -> Bool { c.map { $0.isASCII && $0.isNumber } ?? false }
        func add(_ key: String, _ r: Range<String.Index>) { out.append(Token(key: key, range: r, comma: comma, colon: colon, stop: stop)); comma = false; colon = false; stop = false }
        while p < text.endIndex {
            let c = text[p], from = p; p = text.index(after: p)
            if digit(c) {
                while digit(at(p)) { p = text.index(after: p) }
                if let d = at(p), d == "." || d == ",", digit(at(text.index(after: p))) {       // 1.5 or 1,5
                    p = text.index(after: p); while digit(at(p)) { p = text.index(after: p) }
                }
                add(text[from..<p].replacingOccurrences(of: ",", with: "."), from..<p)
            } else if c.isLetter {
                while let n = at(p), n.isLetter { p = text.index(after: p) }
                var key = text[from..<p].folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "œ", with: "oe")
                if key == "a" || key == "p", at(p) == ".", let m = at(text.index(after: p)), m == "m" || m == "M" {        // a.m.
                    p = text.index(p, offsetBy: 2); key += "m"; if at(p) == "." { p = text.index(after: p) }
                }
                add(key, from..<p)
            } else if c.isWhitespace && !c.isNewline || "'\u{2019}\"\u{201C}\u{201D}«»".contains(c) { continue }
            else if c == "," { comma = true }
            else if c == ":" { if digit(at(p)), out.last?.range.upperBound == from, out.last?.isDigits == true { add(":", from..<p) } else { colon = true } }
            else if c == "-" || c == "\u{2011}" {     // "10-minute" and "réveille-moi" are joined, "5-10" and "-5" are not
                if out.last?.range.upperBound == from, let n = at(p), n.isLetter || out.last?.isDigits == false && digit(n) { continue }
                add("-", from..<p)
            } else if ".?!;\u{2026}".contains(c) || c.isNewline { if !(c == "." && out.last.map { short.contains($0.key) } == true) { stop = true } }
            else { add(String(c), from..<p) }
        }
        t = out
        guard out.contains(where: { Self.gate.contains($0.key) }) else { return nil }
        let fr = out.contains { Self.french.contains($0.key) }, en = out.contains { Self.english.contains($0.key) }
        language = fr == en ? asked : fr ? .fr : .en
        end = out.count
    }
    private func key(_ n: Int = 0) -> String { i + n < end ? t[i + n].key : "" }
    private var done: Bool { i >= end }
    /// Phrases that may stand here, longest first.
    private struct Phrases {
        let all: [[String]], first: [String: [[String]]]
        init(_ s: String) { all = s.split(separator: "|").map { $0.split(separator: " ").map(String.init) }.sorted { $0.count > $1.count }; first = Dictionary(grouping: all) { $0[0] } }
    }
    private static func p(_ s: String) -> Phrases { Phrases(s) }
    private mutating func take(_ list: Phrases) -> Bool { !done && list.first[t[i].key].map { take($0) } == true }
    private mutating func take(_ list: [[String]]) -> Bool {
        for w in list where i + w.count <= end && w.indices.allSatisfy({ t[i + $0].key == w[$0] }) { i += w.count; return true }
        return false
    }
    private mutating func ends(_ list: Phrases) -> Bool {
        for w in list.all where end - w.count >= i && w.indices.allSatisfy({ t[end - w.count + $0].key == w[$0] }) { end -= w.count; return true }
        return false
    }
    /// Tries one way and leaves no trace when it does not fit.
    private mutating func attempt<T>(_ f: (inout TimerWords) -> T?) -> T? { var c = self; guard let r = f(&c) else { return nil }; self = c; return r }
    private func words(_ a: Int, _ b: Int) -> String { a < b ? String(said[t[a].range.lowerBound..<t[b - 1].range.upperBound]) : "" }

    // MARK: Numbers
    private static let numbers: [String: Int] = {
        var w: [String: Int] = [:]
        for (i, n) in "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty".split(separator: " ").enumerated() { w[String(n)] = i }
        for (i, n) in "zero un deux trois quatre cinq six sept huit neuf dix onze douze treize quatorze quinze seize".split(separator: " ").enumerated() { w[String(n)] = i }
        w.merge(["une": 1, "vingt": 20, "thirty": 30, "trente": 30, "forty": 40, "quarante": 40, "fifty": 50, "cinquante": 50, "sixty": 60, "soixante": 60, "seventy": 70, "eighty": 80, "ninety": 90]) { a, _ in a }
        return w
    }()
    private mutating func number() -> Int? {
        if !done, t[i].isDigits { guard let n = Int(key()), n < 100_000 else { return nil }; i += 1; return n }
        func small(_ w: inout TimerWords) -> Int? {
            let first = w.key(); guard var v = Self.numbers[first] else { return nil }; w.i += 1
            let next = Self.numbers[w.key()] ?? -1
            if first == "quatre", ["vingt", "vingts"].contains(w.key()) { v = 80; w.i += 1; if let n = Self.numbers[w.key()], (1...16).contains(n) { v += n; w.i += 1; if n == 10, let m = Self.numbers[w.key()], (7...9).contains(m) { v += m; w.i += 1 } } }
            else if first == "dix", (7...9).contains(next) { v += next; w.i += 1 }
            else if v >= 20, w.key() == "et", ["un", "une", "onze"].contains(w.key(1)) { v += Self.numbers[w.key(1)]!; w.i += 2 }
            else if first == "soixante", (10...16).contains(next) { v += next; w.i += 1; if next == 10, let m = Self.numbers[w.key()], (7...9).contains(m) { v += m; w.i += 1 } }
            else if v >= 20, (1...9).contains(next) { v += next; w.i += 1 }
            return v
        }
        let hundred = ["hundred", "cent"]
        if key() == "cent" { i += 1; return 100 + (attempt { small(&$0) } ?? 0) }
        guard let v = attempt({ small(&$0) }) else { return nil }
        guard v < 10, hundred.contains(key()) else { return v }
        i += 1
        return v * 100 + (attempt { w in _ = w.take([["and"]]); return small(&w) } ?? 0)
    }

    // MARK: Lengths of time
    private enum Unit: Int { case second, minute, hour, day, week; var seconds: Double { [1, 60, 3600, 86_400, 604_800][rawValue] } }
    private static let units: [String: Unit] = ["hour": .hour, "hours": .hour, "hr": .hour, "hrs": .hour, "h": .hour, "heure": .hour, "heures": .hour, "minute": .minute, "minutes": .minute, "min": .minute, "mins": .minute, "mn": .minute, "m": .minute,
        "second": .second, "seconds": .second, "sec": .second, "secs": .second, "s": .second, "seconde": .second, "secondes": .second, "day": .day, "days": .day, "jour": .day, "jours": .day, "week": .week, "weeks": .week, "semaine": .week, "semaines": .week]
    private static let half = p("half an hour|half hour|a half hour|une demi heure|demi heure|une demie heure|demie heure"), quarter = p("a quarter of an hour|quarter of an hour|a quarter hour|un quart d heure|quart d heure"),
                       quarters = p("three quarters of an hour|trois quarts d heure|3 quarts d heure"), halfMinute = p("half a minute|une demi minute"),
                       andHalf = p("and a half|et demi|et demie"), andQuarter = p("and a quarter|et quart|et un quart"), and = p("and|et"), one = p("a|an"), couple = p("a couple of|a couple")

    /// One amount with its unit. `more` is for "5 more minutes".
    private mutating func amount(more: Bool = false) -> (Double, Unit)? {
        for (f, s) in [(Self.half, 1800.0), (Self.quarter, 900), (Self.quarters, 2700)] where take(f) { return (s, .minute) }
        if take(Self.halfMinute) { return (30, .second) }
        return attempt { w in
            var n = 0.0
            if w.take(Self.couple) { n = 2 }
            else if ["a", "an"].contains(w.key()) { w.i += 1; n = 1; if w.key() == "hundred" { w.i += 1; n = 100 } }
            else if !w.done, w.t[w.i].isDigits, w.key().contains(".") {
                let parts = w.key().split(separator: "."); guard parts.count == 2, parts[1].count == 1 || ["25", "50", "75"].contains(parts[1]), let v = Double(w.key()) else { return nil }
                n = v; w.i += 1
            } else { guard let v = w.number() else { return nil }; n = Double(v) }
            if w.take(Self.andHalf) { n += 0.5 }
            if more { guard w.take([["more"], ["extra"], ["additional"]]) else { return nil } }
            guard let u = Self.units[w.key()] else { return nil }
            if w.key().count == 1, !w.t[w.i - 1].isDigits { return nil }
            w.i += 1; var s = n * u.seconds
            if w.take(Self.andHalf) { guard n == n.rounded() else { return nil }; s += u.seconds / 2 } else if u == .hour, w.take(Self.andQuarter) { s += 900 } else if u == .hour, w.take([["trois", "quarts"], ["and", "three", "quarters"]]) { s += 2700 }
            return (s, u)
        }
    }
    /// "1h30", "one hour and 20 minutes".
    private mutating func span(more: Bool = false) -> TimerCommand.Span? {
        guard let (first, unit) = amount(more: more) else { return nil }
        var total = first, last = unit
        while last.rawValue > 0 {
            if last == .hour || last == .minute, !done, !t[i].comma, let extra = attempt({ w -> Int? in
                guard let n = w.number(), n > 0, n < 60, Self.units[w.key()] == nil, w.key() != ":", w.key() != "more" else { return nil }; return n
            }) { total += Double(extra) * (last == .hour ? 60 : 1); break }        // une heure trente
            let l = last; var and = false
            guard let (s, u) = attempt({ w -> (Double, Unit)? in
                and = w.take(Self.and); guard let a = w.amount(), a.1.rawValue < l.rawValue, a.0 < l.seconds else { return nil }; return a
            }) else { break }
            if and { joined = true }
            total += s; last = u
        }
        guard total >= 1, total <= 366 * 86_400 else { return nil }
        // Whole days follow the calendar, so "in 2 days" keeps the hour when the clocks change.
        return unit.rawValue >= Unit.day.rawValue && total.truncatingRemainder(dividingBy: 86_400) == 0 ? .init(days: Int(total / 86_400)) : .init(seconds: total)
    }

    // MARK: Times of day
    private static let inMorning = p("in the morning|du matin"), inAfternoon = p("in the afternoon|de l apres midi|de l aprem"), inEvening = p("in the evening|du soir"), atNight = p("at night|de la nuit"),
                       oclock = p("o clock|oclock"), past = p("past|after"), to = p("to|before"), aQuarter = p("a quarter|quarter"), sharp = p("sharp|exactly|pile"), minutes = p("minutes|minute|min|mn")
    private mutating func clock() -> TimerCommand.Clock? { attempt { w in w.plainClock() } }
    private mutating func plainClock() -> TimerCommand.Clock? {
        func hour(_ w: inout TimerWords) -> Int? { w.attempt { w in guard let h = w.number(), (0...24).contains(h) else { return nil }; return h } }
        var h = 0, m = 0, exact = false
        if let (hh, mm) = attempt({ w -> (Int, Int)? in          // half past 7, quarter to 8, ten past 6
            let add: Int
            if w.take([["half", "past"]]) { add = 30 }
            else {
                guard let n = w.take(Self.aQuarter) ? 15 : w.number(), (1..<60).contains(n) else { return nil }
                _ = n == 15 ? false : w.take(Self.minutes)
                if w.take(Self.past) { add = n } else if w.take(Self.to) { add = -n } else { return nil }
            }
            guard let h = hour(&w), (1...12).contains(h), w.key() != ":", Self.units[w.key()] == nil else { return nil }
            _ = w.take(Self.oclock); return add >= 0 ? (h, add) : (h == 1 ? 12 : h - 1, 60 + add)
        }) { h = hh; m = mm }
        else {
            if take([["noon"], ["midday"], ["midi"]]) { h = 12; exact = true } else if take([["midnight"], ["minuit"]]) { h = 0; exact = true }
            else {
                let from = i
                if !done, t[i].isDigits, key().contains(".") {        // 7.30
                    let q = key().split(separator: "."); guard q.count == 2, q[1].count == 2, let a = Int(q[0]), let b = Int(q[1]), a < 24, b < 60 else { return nil }
                    h = a; m = b; i += 1; exact = q[0].count == 2 && a < 10
                } else if !done, t[i].isDigits, (3...4).contains(key().count), let n = Int(key()), n / 100 < 24, n % 100 < 60, language == .en {      // 645
                    h = n / 100; m = n % 100; i += 1; exact = t[from].key.count == 4 && h < 10
                } else {
                    let zero = key().hasPrefix("0") && key().count == 2
                    guard let v = hour(&self) else { return nil }; h = v; exact = zero
                    if key() == ":" { guard key(1).count == 2, let mm = Int(key(1)), mm < 60 else { return nil }; m = mm; i += 2; if key() == ":" { return nil } }
                    else if ["h", "heure", "heures"].contains(key()) { i += 1; frenchMinutes(&m) }
                    else if take(Self.oclock) {}
                    else if language == .fr { guard ["am", "pm"].contains(key()) else { return nil } }       // "à 7" alone is not a time in French
                    else if ["oh", "o"].contains(key()), let n = Self.numbers[key(1)], (1...9).contains(n) { m = n; i += 2 }
                    else if !done, !t[i].comma, let mm = attempt({ w -> Int? in
                        if w.t[w.i].isDigits, w.key().count != 2 { return nil }; guard let n = w.number(), (10..<60).contains(n), Self.units[w.key()] == nil else { return nil }; return n
                    }) { m = mm }       // seven thirty
                    else if Self.units[key()] != nil { return nil }
                }
            }
            if exact, h == 12 || h == 0, m == 0 { frenchMinutes(&m) }
            if m < 0 { m += 60; h = (h + 23) % 24 }
        }
        _ = take(Self.sharp)
        var part: TimerCommand.Part?
        if take([["am"]]) { part = .am } else if take([["pm"]]) { part = .pm } else if take(Self.inMorning) { part = .morning } else if take(Self.inAfternoon) { part = .afternoon } else if take(Self.inEvening) { part = .evening } else if take(Self.atNight) { part = .night }
        if h > 12 || h == 0 || exact { if part == .am || part == .pm { guard exact, h < 10, h > 0 else { return nil } } else { exact = true } }
        if h == 24 { guard m == 0 else { return nil }; h = 0; exact = true }
        return .init(hour: h, minute: m, part: part, exact: exact)
    }
    /// What may follow "sept heures": trente, et demie, moins le quart.
    private mutating func frenchMinutes(_ m: inout Int) {
        if take(Self.andHalf) { m = 30 } else if take([["et", "quart"], ["et", "un", "quart"]]) { m = 15 } else if take([["moins", "le", "quart"], ["moins", "quart"]]) { m = -15 }
        else if let n = attempt({ w -> Int? in w.take([["moins"]]) ? w.number().flatMap { (1..<60).contains($0) ? $0 : nil } : nil }) { m = -n; _ = take(Self.minutes) }
        else if let n = attempt({ w -> Int? in guard let n = w.number(), n < 60 else { return nil }; if w.take(Self.minutes) { return n }; return Self.units[w.key()] == nil && w.key() != ":" ? n : nil }) { m = n }
    }

    private static let days: [(Phrases, TimerCommand.Day)] = [
        (p("the day after tomorrow|day after tomorrow|apres demain"), .init(offset: 2)), (p("tomorrow|demain"), .init(offset: 1)), (p("today|aujourd hui"), .init(offset: 0)), (p("tonight|cette nuit"), .init(offset: 0, part: .night)),
        (p("this morning|ce matin"), .init(offset: 0, part: .morning)), (p("this afternoon|cet apres midi|cette apres midi|cet aprem"), .init(offset: 0, part: .afternoon)), (p("this evening|ce soir"), .init(offset: 0, part: .evening)),
        (p("sunday|dimanche"), .init(weekday: 1)), (p("monday|lundi"), .init(weekday: 2)), (p("tuesday|mardi"), .init(weekday: 3)), (p("wednesday|mercredi"), .init(weekday: 4)), (p("thursday|jeudi"), .init(weekday: 5)), (p("friday|vendredi"), .init(weekday: 6)), (p("saturday|samedi"), .init(weekday: 7)),
    ]
    private mutating func day() -> TimerCommand.Day? {
        attempt { w in
            let on = w.take([["on"]])
            for (f, d) in Self.days where w.take(f) {
                if on, d.weekday == nil { return nil }
                var d = d
                if d.part == nil { if w.take([["morning"], ["matin"]]) { d.part = .morning } else if w.take([["afternoon"], ["apres", "midi"], ["aprem"]]) { d.part = .afternoon } else if w.take([["evening"], ["soir"]]) { d.part = .evening } else if w.take([["night"]]) { d.part = .night } }
                return d
            }
            return nil
        }
    }

    private static let within = p("in|dans"), until = p("until|til|till|jusqu a"), forWords = p("for|pour|de|of|d")
    /// "a" is "at" only in French.
    private mutating func at() -> Bool { take([[language == .fr ? "a" : "at"]]) }
    /// "in 20 minutes", "at 5 pm", "tomorrow at 7". Without `bare` a preposition or a day has to be there.
    private mutating func when(bare: Bool = false) -> TimerCommand.When? {
        if let s = attempt({ w -> TimerCommand.Span? in w.take(Self.within) ? w.span() : nil }) { _ = take([["from", "now"]]); return .after(s) }
        if let s = attempt({ w -> TimerCommand.Span? in guard let s = w.span(), w.take([["from", "now"]]) else { return nil }; return s }) { return .after(s) }
        return moment(bare: bare).map { .at($0) }
    }
    private mutating func moment(bare: Bool = false) -> TimerCommand.Moment? {
        attempt { w in
            var d = w.day(); let at = w.at()
            guard at || bare || d != nil, let c = w.clock() else { return nil }
            if d == nil { d = w.day() } else if w.day() != nil { return nil }
            return .init(clock: c, day: d)
        }
    }

    // MARK: Names
    private static let article: Set<String> = ["the", "my", "a", "an", "some", "le", "la", "les", "l", "mon", "ma", "mes", "des", "du", "de", "d", "un", "une", "our", "his", "her", "notre", "nos"]
    /// Words that say the sentence goes on with something else, so it is not simply a name.
    private static let notName: Set<String> = ["and", "or", "then", "when", "if", "until", "till", "don", "never", "ne", "n", "jamais", "how", "every", "each", "daily", "after", "before", "in", "at", "on", "with", "using", "via", "that", "so", "because", "but", "not", "is", "are", "et", "ou", "puis", "quand", "si", "chaque", "tous", "toutes", "apres", "avant", "dans", "avec", "sur", "que", "mais", "pas", "jusqu", "jusque", "-", ":", "for", "pour", "it", "me", "moi", "you", "app", "phone", "times", "fois"]
    private static let nouns: [String: (TimerKind, Bool)] = ["timer": (.timer, false), "timers": (.timer, true), "countdown": (.timer, false), "chrono": (.timer, false), "minuteur": (.timer, false), "minuteurs": (.timer, true), "minuterie": (.timer, false), "minuteries": (.timer, true),
        "alarm": (.alarm, false), "alarms": (.alarm, true), "alarme": (.alarm, false), "alarmes": (.alarm, true), "reveil": (.alarm, false), "reveils": (.alarm, true), "reminder": (.reminder, false), "reminders": (.reminder, true), "rappel": (.reminder, false), "rappels": (.reminder, true)]
    private mutating func noun() -> (TimerKind, many: Bool)? {
        if take([["compte", "a", "rebours"]]) { return (.timer, false) }
        guard let n = Self.nouns[key()] else { return nil }; i += 1; if n.0 == .alarm { _ = take([["clock"]]) }
        return (n.0, n.1)
    }
    /// The words from here up to `stop`, without their article.
    private mutating func name(to stop: Int, most: Int = 4) -> String? {
        var a = i; while a < stop - 1, Self.article.contains(t[a].key) { a += 1 }
        guard a < stop, stop - a <= most, !Self.article.contains(t[a].key), !(a..<stop).contains(where: { Self.notName.contains(t[$0].key) || Self.units[t[$0].key] != nil && t[$0].key.count > 1 || Self.nouns[t[$0].key] != nil || t[$0].stop || t[$0].comma }), t[a].key.contains(where: \.isLetter) else { return nil }
        i = stop; return words(a, stop)
    }

    // MARK: Setting
    private static let verbs = p("set me|set up|set|start me|start|create|make me|make|give me|put on|put|add|begin|run|i want|i need|i d like|i would like|mets moi|mets|mettez moi|mettez|mettre|lance moi|lance|lancez|lancer|demarre|demarrez|demarrer|cree moi|cree|creer|creez|regle|reglez|regler|programme|programmez|programmer|active|ajoute moi|ajoute|ajouter|fais moi|fais|commence|il me faut|je veux|je voudrais|j aimerais|j ai besoin d|donne moi")
    private static let articles = p("a new|a|an|some|des|another|the|my|one|un nouveau|une nouvelle|un autre|une autre|un|une|le|la|l|mon|ma"), called = p("called|named|labelled|labeled|appele|appelee|nomme|nommee|intitule|intitulee")
    private static let filler = p("for me|pour moi|now|starting now|from now|right now|maintenant|tout de suite")

    private mutating func wish(first: Bool, led: Bool = true) -> [TimerCommand.Wish]? {
        attempt { w in
            let from = w.i; var span = w.attempt { w -> TimerCommand.Span? in guard let s = w.span(), w.nounAhead != nil else { return nil }; return s }, early: TimerCommand.When?, name = "", count: Int?
            if span == nil {
                count = w.attempt { w -> Int? in guard let n = w.number(), (2...9).contains(n), w.noun()?.many == true else { return nil }; w.i -= 1; return n }
                if count == nil { _ = w.take(Self.articles); span = w.attempt { w in guard let s = w.span(), w.nounAhead != nil else { return nil }; return s } }
                if span == nil { early = w.attempt { w in guard let m = w.moment(bare: true), w.nounAhead == 0 else { return nil }; return .at(m) } }       // my 7 am alarm
            }
            guard let n = w.nounAhead else {      // the second of a list may leave the noun out: "and 5 minutes for the eggs"
                guard !first, early == nil else { return nil }
                _ = w.take([["one"], ["un"], ["une"]]) && w.take(Self.forWords)
                _ = w.take(Self.forWords)
                return w.tail(.timer, span: nil, early: nil, name: "", many: false, count: nil)
            }
            if n > 0 { guard led || w.i > from, !(w.i..<w.i + n).contains(where: { Self.article.contains(w.t[$0].key) }), let s = w.name(to: w.i + n) else { return nil }; name = s }
            guard let (kind, many) = w.noun() else { return nil }
            if kind == .reminder { guard span == nil, early == nil, name.isEmpty, !many else { return nil }; return w.reminder().map { [$0] } }
            return w.tail(kind, span: span, early: early, name: name, many: many, count: count)
        }
    }
    /// How far the noun is, when it is near and nothing cuts the sentence before it.
    private var nounAhead: Int? { (0...4).first { i + $0 < end && (Self.nouns[key($0)] != nil || key($0) == "compte" && key($0 + 1) == "a" && key($0 + 2) == "rebours") } }

    /// What follows the noun, in any order: how long or when, and a name.
    private mutating func tail(_ kind: TimerKind, span: TimerCommand.Span?, early: TimerCommand.When?, name: String, many: Bool, count: Int?) -> [TimerCommand.Wish]? {
        var when = span.map { TimerCommand.When.after($0) } ?? early, name = name, more: [TimerCommand.When] = [], kind = early == nil ? kind : .alarm; joined = false
        func next(_ w: inout TimerWords) -> Bool { w.done || Self.and.first[w.key()] != nil || w.t[w.i].comma }
        while !done {
            let plain = name.isEmpty
            if take(Self.filler) { continue }
            if when == nil {
                if many, kind == .timer, let list = attempt({ w -> [TimerCommand.When]? in _ = w.take(Self.forWords); return w.shared() }) { when = list[0]; more = Array(list.dropFirst()); continue }
                if kind == .timer {
                    if let s = attempt({ w -> TimerCommand.Span? in _ = w.take(Self.forWords) || plain && w.take([["to"]]); return w.span() }) { when = .after(s); continue }
                    // "until 5 pm" is a time of day, so it rings like an alarm.
                    if let m = attempt({ w -> TimerCommand.Moment? in
                        let u = w.take(Self.until); guard u || w.take(Self.forWords) || w.at() else { return nil }
                        guard let m = w.moment(bare: true), u || m.clock.exact || m.clock.part != nil else { return nil }; return m
                    }) { when = .at(m); kind = .alarm; continue }
                } else if let list = attempt({ w -> [TimerCommand.When]? in
                    _ = w.take(Self.forTimes); return w.times(many: many) ?? w.span().map { [.after($0)] }
                }) { when = list[0]; more = Array(list.dropFirst()); continue }
            }
            if name.isEmpty, let n = attempt({ w -> String? in
                let link = w.take(Self.called) || w.take(kind == .alarm ? Self.noteLinks : Self.forWords) || when == nil && w.nounless
                guard link || ["des", "du"].contains(w.key()) else { return nil }
                // The name runs to the end, to the next item, or to where the time begins.
                for stop in (w.i + 1)..<min(w.end + 1, w.i + 8) {
                    var c = w; guard let n = c.name(to: stop, most: 5) else { continue }
                    var rest = c; if next(&rest) { w = c; return n }
                    if when == nil, rest.take(Self.forWords) || rest.t[rest.i].isDigits || rest.take(Self.within) || rest.at() || Self.numbers[rest.key()] != nil { var r = c; _ = r.take(Self.forWords); if r.span() != nil || kind == .alarm && r.when(bare: true) != nil { w = c; return n } }
                }
                return nil
            }) { name = n; continue }
            break
        }
        guard let first = when, next(&self) else { return nil }
        if many, joined { return nil }
        if let count, more.count + 1 != count { guard more.isEmpty else { return nil }; missing = count - 1 }
        return ([first] + more).map { .init(kind: kind, name: name, when: $0) }
    }
    private var nounless: Bool { !done && !t[i].isDigits }
    private static let forTimes = p("for|pour|at"), noteLinks = p("to|for|pour|d|de")
    /// "5 and 10 minutes".
    private mutating func shared() -> [TimerCommand.When]? {
        attempt { w in
            var n: [Int] = []
            while let v = w.number() {
                n.append(v)
                if let u = Self.units[w.key()] { guard n.count > 1, n.allSatisfy({ $0 > 0 }) else { return nil }; w.i += 1; return n.map { .after(.init(seconds: Double($0) * u.seconds)) } }
                guard w.take(Self.and) || !w.done && w.t[w.i].comma else { return nil }
            }
            return nil
        }
    }
    /// "7, 7:15 and 7:30 tomorrow". What only the last one says counts for all.
    private mutating func times(many: Bool) -> [TimerCommand.When]? {
        guard let first = when(bare: true) else { return nil }
        guard many, case .at(let a) = first else { return [first] }
        var all = [a]
        while let m = attempt({ w -> TimerCommand.Moment? in guard w.take(Self.and) || !w.done && w.t[w.i].comma else { return nil }; return w.moment(bare: true) }) { all.append(m) }
        let last = all.last!
        for k in all.indices.dropLast() { if all[k].day == nil { all[k].day = last.day }; if all[k].clock.part == nil, !all[k].clock.exact { all[k].clock.part = last.clock.part } }
        return all.map { .at($0) }
    }

    private static let links = p("to|that|about|of|de|d|que|qu|pour"), again: Set<String> = ["every", "each", "daily", "weekly", "monthly", "chaque", "tous", "toutes", "quotidiennement"], joins: Set<String> = ["and", "then", "et", "puis", "ensuite"]
    /// Everything after "remind me". The note is only ever kept as text, it is never done.
    private mutating func reminder() -> TimerCommand.Wish? {
        let begin = i, lone = attempt { w -> TimerCommand.Day? in guard let d = w.day(), (Self.links.first[w.key()] != nil || w.key() == "not") else { return nil }; return d }     // tomorrow, to call mum at 5
        var when: TimerCommand.When?
        if lone == nil { when = attempt { w in _ = w.take([["for"], ["pour"]]); return w.when(bare: w.i > begin) } }
        if when != nil, done { return .init(kind: .reminder, when: when!) }
        let link = key(); guard !done, take(Self.links) || key() == "not" && key(1) == "to" || when != nil && t[i].colon, !done else { return nil }
        let from = i; var to = end
        if when == nil {
            // The longest ending that is a time and nothing else.
            for k in (from + 1)..<max(from + 1, end) {
                var c = self; c.i = k; guard let w = c.when(), c.done else { continue }
                when = w; to = k; break
            }
            guard var w = when, to > from else { return nil }
            if let lone { guard case .at(var m) = w, m.day == nil else { return nil }; m.day = lone; w = .at(m); when = w }
            // "that the meeting is at 5" tells when the meeting is, not when to say so.
            if ["that", "about", "of", "que", "qu"].contains(link), case .at = w { return nil }
        } else if case .at(let m) = when!, m.day == nil {
            for k in from..<end { var c = self; c.i = k; if c.day() != nil, c.done { return nil } }       // at 5, to call mum tomorrow: which day?
        }
        for k in from..<to {
            if Self.again.contains(t[k].key) { return nil }
            if Self.joins.contains(t[k].key) { var c = self; c.i = k + 1; if c.when() != nil { return nil }; if ["remind", "rappelle", "set", "wake", "reveille"].contains(c.key()) { return nil } }
        }
        i = end
        return .init(kind: .reminder, name: words(from, to), when: when!)
    }

    // MARK: Which one
    private static let whose = p("for|pour|called|named|to|about|at|de|d|a"), my = p("the|my|that|this|le|la|l|mon|ma|ce|cette|cet"), allMy = p("all of my|all of the|all my|all the|all|both|both my|tous les|tous mes|toutes les|toutes mes|mes|les|my|the|both the")
    /// "all timers", "the pasta timer", "my 7 am alarm", "le minuteur des pâtes".
    private mutating func target(tail: Bool = true) -> TimerCommand.Target? {
        if let k = attempt({ w -> TimerKind? in let every = w.take([["every"]]); if !every { _ = w.take(Self.allMy) }; guard let n = w.noun(), n.many || every else { return nil }; return n.0 }) { return .init(kind: k, all: true) }
        return attempt { w in
            _ = w.take(Self.my); var r = TimerCommand.Target(kind: .timer)
            guard let n = w.nounAhead else { return nil }
            func what(_ w: inout TimerWords, to stop: Int?) -> Bool {
                if r.kind != .timer, let c = w.attempt({ $0.clock() }) { r.clock = c; return true }
                if let s = w.attempt({ w -> TimerCommand.Span? in guard let s = w.span(), stop == nil || w.i == stop else { return nil }; return s }) { r.span = s; return true }
                if let c = w.attempt({ w -> TimerCommand.Clock? in guard let c = w.clock(), stop == nil || w.i == stop else { return nil }; return c }) { r.clock = c; return true }
                if let stop { guard let s = w.name(to: stop) else { return false }; r.name = Self.fold(s); return true }
                for e in stride(from: min(w.end, w.i + 8), to: w.i, by: -1) { if let s = w.attempt({ $0.name(to: e, most: 7) }) { r.name = Self.fold(s); return true } }
                return false
            }
            if n > 0 { guard what(&w, to: w.i + n) else { return nil } }
            guard let k = w.noun(), !k.many else { return nil }; r.kind = k.0
            if n == 0, tail, w.take(Self.whose) || ["des", "du"].contains(w.key()) { guard what(&w, to: nil) else { return nil } }
            return r
        }
    }
    /// "on the pasta", with no word for timer.
    private mutating func called() -> TimerCommand.Target? { attempt { w in w.name(to: w.end).map { .init(kind: .timer, name: Self.fold($0), loose: true) } } }
    static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    // MARK: The whole sentence
    private static let polite = p("hey|ok|okay|please|hey skyglide|ok skyglide|skyglide|can you please|can you|could you please|could you|will you|would you|s il te plait|s il vous plait|stp|peux tu|tu peux|pouvez vous|pourrais tu|est ce que tu peux|dis|alors|and|et|now"),
                       thanks = p("please|thanks|thank you|s il te plait|s il vous plait|stp|svp|merci|for me"),
                       leftPhrases = p("how long is left|how long s left|how long left|how much time is left|how much time s left|how much time left|how much time do i have left|how much time do i have|how long do i have left|how long do i have|how many minutes are left|how many minutes left|how much longer|time left|time remaining|how much time is remaining|how much time remains|how long is remaining|what is left|what s left|il reste combien de temps|il reste combien|combien il reste|combien de temps il reste|combien de temps reste t il|combien reste t il|il me reste combien de temps|il me reste combien|combien de temps il me reste|combien de temps me reste t il|combien me reste t il|temps restant|reste combien|reste combien de temps"),
                       untilTarget = p("how long until|how long till|how long before|when does|when will|check|how is|combien de temps avant que|combien de temps avant|dans combien de temps sonne|quand sonne|ou en est"),
                       onTarget = p("on|for|of|until|before|sur|pour|avant|avant que|au|du|de"), rings = p("goes off|go off|ends|end|is done|is up|finishes|finish|rings|ring|be done|sonne|doing"),
                       listStart = p("what|which|what are|which are|list|list me|show me|show|do i have any|do i have|have i got any|are there any|is there a|is there an|do i have a|do i have an|any|quels|quelles|quels sont|quelles sont|liste|liste moi|montre|montre moi|affiche|j ai des|est ce que j ai des|ai je des|est ce qu il y a des|j ai quoi comme"),
                       listEnd = p("do i have|do i have set|do i have running|are set|are running|are on|are active|have i set|have i got|are there|running|set|i have|j ai|ai je|sont en cours|sont actifs|sont actives|en cours|j ai mis|tournent|right now|en ce moment"),
                       cancels = p("cancel|stop|delete|remove|clear|end|kill|turn off|switch off|dismiss|silence|get rid of|annule|annuler|annulez|arrete|arreter|arretez|supprime|supprimer|supprimez|enleve|efface|coupe|eteins|stoppe|desactive"),
                       adds = p("add|add another|give me|give me another|another|put another|put|ajoute|ajoute encore|ajoutez|ajouter|rajoute|rajoute encore|rajouter|encore|mets encore|donne moi encore"), extends = p("extend|prolonge|allonge|rallonge"), off = p("off"), longer = p("more|extra|longer|de plus|en plus|supplementaires"),
                       takes = p("remove|take|take off|subtract|enleve|retire|enlever|retirer"), addTo = p("to|on|onto|au|a|sur|du|from|off"),
                       pauses = p("pause|suspend|suspends|mets en pause|mettez en pause|mettre en pause"), resumes = p("resume|unpause|continue|reprends|reprenez|reprendre"), puts = p("put|mets|mettez"), paused = p("on pause|on hold|en pause"),
                       snoozes = p("snooze|repousse|reporte|decale"), alone = p("snooze|rappel"),
                       wakes = p("wake me up|wake me|reveille moi|reveillez moi|me reveiller|me reveille"), reminds = p("remind me|rappelle moi|rappelez moi|me rappeler"),
                       hushes = p("stop|stop it|stop that|stop ringing|dismiss|dismiss it|quiet|silence|be quiet|turn it off|turn that off|switch it off|arrete|arrete ca|arretez|stoppe|eteins|eteins ca|coupe|coupe ca|coupe le son|c est bon arrete")

    private mutating func command() -> TimerCommand? {
        while ends(Self.thanks) {}
        if attempt({ w in w.take(Self.hushes) && w.done ? true : nil }) != nil { return .hush }
        while take(Self.polite) {}
        guard !done, !(i + 1..<max(i + 1, end)).contains(where: { t[$0].stop }) else { return nil }
        if attempt({ w in w.take(Self.hushes) && w.done ? true : nil }) != nil { return .hush }
        return attempt { w in w.changing().flatMap { w.done ? $0 : nil } } ?? attempt { w in w.asking().flatMap { w.done ? $0 : nil } } ?? attempt { w in w.creating().flatMap { w.done ? $0 : nil } }
    }

    private mutating func creating() -> TimerCommand? {
        if take(Self.wakes) {
            let loose = take([["for"], ["pour"]]); guard let n = when(bare: loose) else { return nil }
            let name = done ? "" : attempt { w in w.take([["to"], ["for"], ["pour"]]) ? w.name(to: w.end, most: 6) : nil }
            return name.map { .set([.init(kind: .alarm, name: $0, when: n)]) }
        }
        if take(Self.reminds) { return reminder().map { .set([$0]) } }
        if let r = attempt({ w -> TimerCommand.Wish? in      // in 20 minutes, remind me to call mum
            guard let n = w.when(), w.take(Self.reminds), w.take(Self.links), !w.done else { return nil }
            guard !(w.i..<w.end).contains(where: { Self.again.contains(w.t[$0].key) || Self.joins.contains(w.t[$0].key) }) else { return nil }
            let s = w.words(w.i, w.end); w.i = w.end; return .init(kind: .reminder, name: s, when: n)
        }) { return .set([r]) }
        let led = take(Self.verbs)
        guard var all = wish(first: true, led: led) else { return nil }
        let need = missing
        while !done {
            let comma = t[i].comma, and = take(Self.and); guard comma || and, let more = wish(first: false) else { return nil }
            all += more
        }
        return all.count <= 9 && (need == 0 || all.count == need + 1) ? .set(all) : nil
    }

    private mutating func asking() -> TimerCommand? {
        if take(Self.leftPhrases) {
            if done { return .left(nil) }
            guard take(Self.onTarget), let g = target() ?? called() else { return nil }; _ = take(Self.rings); return .left(g)
        }
        if let g = attempt({ w -> TimerCommand.Target? in guard w.take(Self.untilTarget), let g = w.target() else { return nil }; _ = w.take(Self.rings); return w.done ? g : nil }) { return .left(g) }
        let asks = take(Self.listStart); _ = take(Self.allMy)
        guard let n = noun(), n.many || asks else { return nil }
        let from = i; while take(Self.listEnd) {}
        guard n.many || from < i else { return nil }        // "show timer" may be an app
        return .list(n.0)
    }

    private mutating func changing() -> TimerCommand? {
        if take(Self.snoozes) {
            if done { return .snooze(nil) }
            _ = attempt { w -> TimerCommand.Target? in let g = w.target(); return g.map { $0.name.isEmpty && !$0.all && $0.span == nil && $0.clock == nil } == true ? g : nil }
            if done { return .snooze(nil) }
            _ = take([["for"], ["de"], ["d"], ["pour"], ["another"], ["by"]])
            guard let s = span(more: true) ?? span(), s.total <= 86_400 else { return nil }; return .snooze(s.total)
        }
        if take(Self.pauses) { return target().map { .pause($0) } }
        if take(Self.resumes) { return target().map { .resume($0) } }
        if let g = attempt({ w -> TimerCommand.Target? in guard w.take(Self.puts), w.ends(Self.paused), let g = w.target(), w.done else { return nil }; return g }) { return .pause(g) }
        if take(Self.extends) { guard let g = target(tail: false), take([["by"], ["de"], ["d"]]), let s = span() else { return nil }; return .add(s.total, g) }
        if let c = attempt({ w -> TimerCommand? in
            guard w.take(Self.takes), let s = w.span(), w.take(Self.addTo), let g = w.target() else { return nil }; return .add(-s.total, g)
        }) { return c }
        if let c = attempt({ w -> TimerCommand? in
            let verb = w.take(Self.adds), first = w.i > 0 ? w.t[w.i - 1].key : "", clear = ["add", "another", "ajoute", "rajoute", "encore", "ajoutez", "ajouter", "rajouter"].contains(first)
            var more = true; guard let s = w.span(more: true) ?? { more = false; return w.span() }() else { return nil }
            if w.take(Self.longer) { more = true }
            guard more || verb && clear else { return nil }
            if w.done { return .add(s.total, nil) }
            guard w.take(Self.addTo), let g = w.target() ?? w.called() else { return nil }; return .add(s.total, g)
        }) { return c }
        if take(Self.cancels) { return target().map { .cancel($0) } }
        if take([["turn"], ["switch"]]), ends(Self.off) { let g = target(); return g.map { .cancel($0) } }
        return nil
    }
}

// MARK: From words to a moment
extension TimerCommand {
    enum Resolved: Equatable { case at(Date), passed(Date), unclear }

    static func date(_ w: When, kind: TimerKind, now: Date, calendar: Calendar, language: Language) -> Resolved {
        switch w {
        case .after(let s):
            let d = s.days > 0 ? calendar.date(byAdding: .day, value: s.days, to: now)! : now; return .at(d.addingTimeInterval(s.seconds))
        case .at(let m): return date(m, kind: kind, now: now, calendar: calendar, language: language)
        }
    }
    /// "At 7" said for an alarm is the morning, "at 5" for a reminder is the afternoon. The answer always says the full time, so a wrong guess is seen at once.
    private static func date(_ m: Moment, kind: TimerKind, now: Date, calendar c: Calendar, language: Language) -> Resolved {
        let h = m.clock.hour, today = c.startOfDay(for: now), part = m.clock.part ?? m.day?.part, offset = m.day?.offset
        func at(_ day: Int, _ hour: Int) -> Date? { c.date(byAdding: .day, value: day, to: today).flatMap { c.date(bySettingHour: hour, minute: m.clock.minute, second: 0, of: $0) } }
        var hours = [h], over = false        // over: past midnight, so the next date
        if m.clock.exact, m.clock.part == nil {
            let sharp = h == 0 && m.clock.minute == 0, late = part == .night || part == .evening
            if sharp, m.day?.weekday != nil || (offset ?? 0) > 0 { return .unclear }        // midnight tomorrow: which side of it?
            if late && (6..<12).contains(h) || part == .morning && h > 12 || part == .afternoon && h < 12 { return .unclear }
            over = offset == 0 && h < 6 && (late || sharp)
            if late, !over, h < 6, offset != nil { return .unclear }
        } else {
            switch part {
            case .am: hours = [h % 12]
            case .pm: hours = [h % 12 + 12]
            case .morning: guard h < 12 else { return .unclear }
            case .afternoon: guard h == 12 || h < 8 || h > 12 else { return .unclear }; hours = [h < 12 ? h + 12 : h]
            case .evening: guard h >= 5 else { return .unclear }; if h == 12 { hours = [0]; over = offset != nil } else { hours = [h < 12 ? h + 12 : h] }
            case .night:
                if h == 12 { hours = [0]; over = offset != nil } else if h >= 6 { hours = [h < 12 ? h + 12 : h] } else { over = offset != nil }
                if over, offset != 0 { return .unclear }
            case nil:
                if h >= 13 || h == 0 { break }
                if kind == .alarm {
                    if (4...11).contains(h) { hours = offset == 0 ? [h, h + 12] : [h] } else if offset ?? 0 > 0 || m.day?.weekday != nil { return .unclear } else { hours = [h % 12, h % 12 + 12] }
                } else {
                    if h == 12 { hours = [12] } else if h < 7 { hours = [h + 12] } else { hours = language == .fr || (offset ?? 0) > 0 || m.day?.weekday != nil ? [h] : [h, h + 12] }
                }
            }
        }
        if over, let h = hours.first, h < 6, offset == 0, c.component(.hour, from: now) < 6, let d = at(0, h), d > now { return .at(d) }
        func next(_ day: Int) -> Date? { hours.compactMap { at(day + (over ? 1 : 0), $0) }.filter { $0 > now }.min() }
        if let offset { return next(offset).map { .at($0) } ?? at(offset, hours.last!).map { .passed($0) } ?? .unclear }
        if let w = m.day?.weekday { let gap = (w - c.component(.weekday, from: now) + 7) % 7; return (next(gap) ?? next(gap + 7)).map { .at($0) } ?? .unclear }
        return (next(0) ?? next(1)).map { .at($0) } ?? .unclear
    }
}
