import Foundation
import GlideKit

/// What a short command asks for. Reading one touches nothing, so it can be asked as often as needed.
public enum QuickAsk: Sendable, Equatable {
    case time, timeIn(zone: String, place: String), date(days: Int), battery, disk
    case volume, volumeBy(Int), volumeTo(Int), mute(Bool, bare: Bool)
    case media(MediaKey), lock, appearance(dark: Bool), convert(Conversion), undo
}
public enum MediaKey: String, Sendable, CaseIterable { case play, pause, next, previous }

/// Reads whole phrases in English and French. One word it does not know makes it nil, and the agent takes the request.
enum QuickWords {
    static func read(_ text: String, _ l: Language) -> (ask: QuickAsk, language: Language)? {
        guard text.utf8.count <= 120, let s = clean(text) else { return nil }
        if let p = phrases[s] { return (p.ask, p.language ?? l) }
        return volume(s, l) ?? place(s) ?? Conversion.read(s, l).map { (.convert($0), $1) }
    }

    // MARK: Cleaning
    private static let opening = ["hey skyglide", "ok skyglide", "skyglide", "hey glide", "ok glide", "hey", "ok", "okay", "please", "um", "uh", "euh", "alors", "can you", "could you", "would you", "will you", "can you tell me", "could you tell me", "tell me",
        "s il te plait", "s il vous plait", "stp", "svp", "peux tu", "tu peux", "est ce que tu peux", "pourrais tu", "pouvez vous", "pourriez vous", "tu peux me dire", "peux tu me dire", "dis moi", "dites moi"].sorted { $0.count > $1.count }.map { $0 + " " }
    private static let closing = ["please", "thanks", "thank you", "now", "right now", "for me", "s il te plait", "s il vous plait", "stp", "svp", "merci", "maintenant", "pour moi"].sorted { $0.count > $1.count }.map { " " + $0 }

    /// Lower case, no accents, no marks but those inside a number. Nil when it holds two sentences or a line of its own.
    static func clean(_ text: String) -> String? {
        let c = Array(text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US")))
        var out = ""; out.reserveCapacity(c.count + 8)
        for (i, x) in c.enumerated() {
            let before = i > 0 ? c[i - 1] : " ", after = i + 1 < c.count ? c[i + 1] : " "
            switch x {
            case ",", ".": out += before.isNumber && after.isNumber ? String(x) : " | "
            case ";", ":", "!", "?", "…", "\n", "\r": out += " | "
            case "'", "\u{2019}", "`", "\"", "“", "”", "«", "»": out += " "
            case "-", "‑", "−": out += before.isLetter && after.isLetter ? " " : "-"
            case "°", "º": out += " degree "
            default: if x.isWhitespace { out += " " } else { if before.isNumber && x.isLetter { out += " " }; out.append(x) }
            }
        }
        var s = out.split(separator: " ").joined(separator: " "), old = ""
        while s != old {
            old = s
            while s.hasPrefix("|") { s = String(s.dropFirst()).trimmingCharacters(in: .whitespaces) }
            while s.hasSuffix("|") { s = String(s.dropLast()).trimmingCharacters(in: .whitespaces) }
            if let p = opening.first(where: { s.hasPrefix($0) }) { s = String(s.dropFirst(p.count)) }
            if let p = closing.first(where: { s.hasSuffix($0) }) { s = String(s.dropLast(p.count)) }
        }
        return s.isEmpty || s.contains("|") ? nil : s
    }

    // MARK: Whole phrases. "(a|b|) c" stands for "a c", "b c" and "c".
    private static let table: [(QuickAsk, Language?, [String])] = [
        (.time, .en, ["what time is it", "what time it is", "(what s|what is|) the time", "(what s|what is|) the current time", "current time", "time", "do you have the time"]),
        (.time, .fr, ["quelle heure (est il|il est|est ce)", "(il est|c est) quelle heure", "(quelle est|donne moi|) l heure", "l heure actuelle", "(tu as|t as) l heure", "heure"]),
        (.date(days: 0), .en, ["(what s|what is|) (the|today s) date", "(what s|what is) the date today", "date", "what date is (it|today)", "what date is it today", "(what|which) day is (it|today)", "(what|which) day is it today", "what day it is", "(what|which) day of the week is it"]),
        (.date(days: 0), .fr, ["(quelle est|donne moi|c est quoi|) la date", "(quelle est|donne moi|) la date (d aujourd hui|du jour)", "on est le combien", "le combien (sommes nous|on est)", "on est (quel jour|quelle date)", "quel jour (on est|sommes nous|est on|est ce)", "quel jour (sommes nous|on est|est on) aujourd hui", "quelle date (on est|sommes nous)", "(quel jour est ce|c est quel jour) aujourd hui"]),
        (.date(days: 1), .en, ["(what|which) day is (it |)tomorrow", "(what s|what is) (tomorrow s date|the date tomorrow)"]),
        (.date(days: 1), .fr, ["(on est|c est) quel jour demain", "quel jour (on est|sommes nous|serons nous|on sera) demain", "quelle est la date de demain"]),
        (.date(days: -1), .en, ["(what|which) day was (it |)yesterday", "(what s|what is|what was) yesterday s date"]),
        (.date(days: -1), .fr, ["quel jour (on etait|etions nous) hier", "quelle (est|etait) la date d hier"]),
        (.battery, .en, ["battery", "battery (level|percentage|life|status)", "(what s|what is|how s|how is|check|) (my|the) battery", "(what s|what is|check|) (my|the) battery (level|percentage|at|status)", "how much battery (do i have|is left|do i have left|is there|have i got|have i got left)", "(is my mac|am i) charging", "is (my|the) battery charging"]),
        (.battery, .fr, ["batterie", "(quel est le|) niveau de (la |ma |)batterie", "(il me reste combien de|combien il me reste de|combien me reste t il de|combien de) batterie", "combien de batterie (il me reste|me reste t il|j ai|reste t il|il reste)", "(il reste combien de|j ai combien de) batterie", "(est ce que |)(mon mac|la batterie|ma batterie) (charge|est en charge)"]),
        (.disk, .en, ["(free|) (disk|storage) space", "(free|available) (disk|) space on (my|this) mac", "how much (disk|storage) space (do i have|is left|is free|do i have left|is available|have i got left)", "how much (free |)(space|storage|disk space) (do i have left|is left|do i have|is there|is free) on (my|this) mac", "how full is my disk"]),
        (.disk, .fr, ["espace disque", "espace (disque |)(libre|disponible)", "(combien d espace disque|combien d espace libre|combien de place) (il me reste|me reste t il|il reste|reste t il|j ai) sur (mon|ce|le) (mac|disque)", "combien d espace disque (il me reste|me reste t il|il reste|reste t il|j ai)", "il (me |)reste combien d espace disque", "(il me reste|il reste|j ai) combien (de place|d espace) sur (mon|ce|le) (mac|disque)"]),
        (.volume, .en, ["volume level", "(what s|what is|how loud is) (the|my) volume", "(what s|what is) the volume (at|level)"]),
        (.volume, .fr, ["niveau (du volume|du son)", "(quel est le|le) niveau (du volume|du son)", "(quel est le volume|le volume est a combien)"]),
        (.volumeBy(10), .en, ["volume up", "(turn|crank) (the |my |)(volume|sound) up", "(turn|crank) up (the |my |)(volume|sound)", "turn it up", "(raise|increase) (the |my |)(volume|sound)", "louder", "make it louder", "a (bit|little) louder", "(turn|put) (the |)volume up a (bit|little)", "turn it up a (bit|little)"]),
        (.volumeBy(10), .fr, ["(monte|augmente|montez|augmentez|monter|augmenter|hausse) (le |)(volume|son)", "(monte|augmente) un peu (le |)(volume|son)", "(monte|augmente) (le |)(volume|son) un peu", "plus fort", "un peu plus fort", "(mets|met) (le son |le volume |)plus fort", "volume plus fort"]),
        (.volumeBy(-10), .en, ["volume down", "turn (the |my |)(volume|sound) down", "turn down (the |my |)(volume|sound)", "turn it down", "(lower|decrease|reduce) (the |my |)(volume|sound)", "quieter", "make it quieter", "a (bit|little) quieter", "(turn|put) (the |)volume down a (bit|little)", "turn it down a (bit|little)"]),
        (.volumeBy(-10), .fr, ["(baisse|diminue|reduis|baissez|diminuez|baisser|diminuer) (le |)(volume|son)", "(baisse|diminue) un peu (le |)(volume|son)", "(baisse|diminue) (le |)(volume|son) un peu", "moins fort", "un peu moins fort", "(mets|met) (le son |le volume |)moins fort", "volume moins fort"]),
        (.mute(true, bare: true), .en, ["mute"]), (.mute(false, bare: true), .en, ["unmute"]),
        (.mute(true, bare: false), .en, ["mute (the |my |)(sound|volume|audio|mac|computer|speakers)", "turn (the |)sound off", "turn off (the |)sound", "sound off"]),
        (.mute(false, bare: false), .en, ["unmute (the |my |)(sound|volume|audio|mac|computer|speakers)", "turn (the |)sound (back |)on", "turn (back |)on (the |)sound", "sound on"]),
        (.mute(true, bare: false), .fr, ["(coupe|coupez|couper|enleve|desactive) (le |)(son|volume)", "(mets|met) (le son|le mac|mon mac) en (sourdine|muet)", "(mets|met) en sourdine"]),
        (.mute(false, bare: false), .fr, ["(remets|remet|retablis|reactive|remettre|rallume) (le |)(son|volume)", "enleve la sourdine"]),
        (.media(.play), nil, ["play"]), (.media(.pause), nil, ["pause"]),
        (.media(.play), .en, ["play (the |some |my |)music", "resume (the |my |)(music|song|playback)", "press play", "hit play"]),
        (.media(.play), .fr, ["(mets|met) (de |)la musique", "joue (de |)la musique", "(remets|relance|reprends) la (musique|lecture)", "lance la lecture", "lecture"]),
        (.media(.pause), .en, ["(pause|stop) (the |my |this |)(music|song|track|playback)", "pause it", "press pause", "hit pause"]),
        (.media(.pause), .fr, ["(mets|met) (en |sur |)pause", "(mets|met) (la musique|la chanson) (en|sur) pause", "(arrete|coupe|stoppe) la musique"]),
        (.media(.next), .en, ["(play |skip to |)(the |)next (song|track)", "skip (this |the |)(song|track)", "next (song|track)"]),
        (.media(.next), .fr, ["(passe a la |mets la |la |)(chanson|musique|piste) suivante", "(passe au |mets le |le |)(morceau|titre) suivant"]),
        (.media(.previous), .en, ["(play |go back to |)(the |)previous (song|track)"]),
        (.media(.previous), .fr, ["(reviens a la |mets la |la |)(chanson|musique|piste) precedente", "(reviens au |mets le |le |)(morceau|titre) precedent"]),
        (.lock, .en, ["lock (the |my |this |)(screen|mac|computer)"]),
        (.lock, .fr, ["(verrouille|verrouiller|verrouillez) (l ecran|mon ecran|le mac|mon mac|l ordinateur|mon ordinateur|l ordi|la session|ma session)"]),
        (.appearance(dark: true), .en, ["dark mode", "dark mode on", "(turn on|enable|activate|switch on|switch to|go to|use) dark mode", "(turn|switch) dark mode on", "(turn off|disable) light mode"]),
        (.appearance(dark: true), .fr, ["mode sombre", "(active|mets|passe en|passe au|mets le|active le|passe le mac en|mets le mac en|mets toi en) mode sombre"]),
        (.appearance(dark: false), .en, ["light mode", "dark mode off", "(turn on|enable|activate|switch on|switch to|go to|use) light mode", "(turn|switch) dark mode off", "(turn off|disable) dark mode"]),
        (.appearance(dark: false), .fr, ["mode clair", "(active|passe en|passe au|mets le|active le|passe le mac en|mets le mac en) mode clair", "(desactive|enleve) le mode sombre"]),
        (.undo, .en, ["undo", "undo (that|it|this)", "put it back"]), (.undo, .fr, ["annule", "annule (ca|cela)", "remets comme avant"]),
    ]
    static func expand(_ p: String) -> [String] {
        guard let a = p.firstIndex(of: "("), let b = p[a...].firstIndex(of: ")") else { return [p.split(separator: " ").joined(separator: " ")] }
        return p[p.index(after: a)..<b].split(separator: "|", omittingEmptySubsequences: false).flatMap { expand(String(p[..<a]) + $0 + String(p[p.index(after: b)...])) }
    }
    static let phrases: [String: (ask: QuickAsk, language: Language?)] = {
        var d: [String: (ask: QuickAsk, language: Language?)] = [:]
        for (ask, l, all) in table { for p in all { for s in expand(p) { assert(d[s] == nil || d[s]!.ask == ask, "\(s) has two meanings"); d[s] = (ask, l) } } }
        return d
    }()

    // MARK: Volume with a number
    private static let level = "(?: (?:level|on my mac|of my mac|du mac|de mon mac))?"
    private static let volumes: [(NSRegularExpression, Language?, (String) -> Int)] = [
        // Groups: way (may be empty), amount.
        ("^()(?:volume|son) (?:to |at |a )?(.+)$", nil, { _ in 0 }),
        ("^(?:(?:set|put|turn|change|bring|raise|lower|increase|decrease|reduce) )(?:up |down )?(?:(?:the|my) )?()(?:volume|sound)\(level)(?: up| down)? (?:to|at) (.+)$", .en, { _ in 0 }),
        ("^(?:(?:mets|met|mettre|mettez|regle|monte|baisse|augmente|diminue|descends) )(?:(?:le|mon) )?()(?:volume|son)\(level) (?:a|sur) (.+)$", .fr, { _ in 0 }),
        ("^(?:turn |bring )?(?:(?:the|my) )?(?:volume|sound) (up|down) by (.+)$", .en, { $0 == "up" ? 1 : -1 }),
        ("^(raise|increase|lower|decrease|reduce|turn up|turn down) (?:(?:the|my) )?(?:volume|sound) by (.+)$", .en, { ["raise", "increase", "turn up"].contains($0) ? 1 : -1 }),
        ("^(monte|augmente|baisse|diminue|reduis) (?:le )?(?:volume|son) de (.+)$", .fr, { ["monte", "augmente"].contains($0) ? 1 : -1 }),
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1, $0.2) }
    private static let levels = ["max": 100, "maximum": 100, "the max": 100, "the maximum": 100, "full": 100, "fond": 100, "half": 50, "la moitie": 50, "moitie": 50, "min": 0, "minimum": 0, "the minimum": 0]

    private static func volume(_ s: String, _ l: Language) -> (ask: QuickAsk, language: Language)? {
        guard s.contains("volume") || s.contains("sound") || s.contains("son ") else { return nil }
        let all = NSRange(s.startIndex..., in: s)
        for (r, lang, way) in volumes {
            guard let m = r.firstMatch(in: s, range: all), let a = Range(m.range(at: 1), in: s), let b = Range(m.range(at: 2), in: s) else { continue }
            let sign = way(String(s[a])); var n = String(s[b])
            if sign == 0, let v = levels[n] { return (.volumeTo(v), lang ?? (["fond", "moitie", "la moitie"].contains(n) ? .fr : l)) }
            for e in ["%", " percent", " per cent", " pour cent", " pourcent"] where n.hasSuffix(e) { n = String(n.dropLast(e.count)).trimmingCharacters(in: .whitespaces); break }
            guard let v = Numbers.value(n.split(separator: " ").map(String.init), lang ?? l), v >= 0, v <= 1000 else { continue }
            return (sign == 0 ? .volumeTo(Int(v.rounded())) : .volumeBy(sign * Int(v.rounded())), lang ?? l)
        }
        return nil
    }

    // MARK: The time somewhere else
    private static let asksPlace: [(String, Language)] = [("what time is it in ", .en), ("what s the time in ", .en), ("what is the time in ", .en), ("current time in ", .en), ("time in ", .en),
        ("quelle heure est il a ", .fr), ("il est quelle heure a ", .fr), ("quelle heure il est a ", .fr), ("l heure a ", .fr), ("quelle est l heure a ", .fr)]
    static let places: [String: String] = {
        var d: [String: String] = [:], twice: Set<String> = []
        for id in TimeZone.knownTimeZoneIdentifiers {
            let p = id.split(separator: "/")
            guard p.count == 2, ["Europe", "Asia", "America", "Africa", "Australia", "Pacific"].contains(p[0]) else { continue }
            let n = p[1].replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ").lowercased()
            if d[n] != nil { twice.insert(n) }; d[n] = id
        }
        for n in twice { d[n] = nil }
        for (id, names) in ["Europe/London": "londres", "Europe/Moscow": "moscou", "Asia/Shanghai": "beijing,pekin", "America/Los_Angeles": "san francisco,seattle,la", "America/New_York": "washington,boston,miami,new york city",
                            "America/Toronto": "montreal", "Europe/Zurich": "geneva,geneve", "Europe/Brussels": "bruxelles", "Europe/Lisbon": "lisbonne", "Europe/Vienna": "vienne", "Europe/Warsaw": "varsovie", "Europe/Athens": "athenes",
                            "Europe/Copenhagen": "copenhague", "Asia/Singapore": "singapour", "Asia/Kolkata": "mumbai,bombay,delhi,new delhi,bangalore", "Europe/Madrid": "barcelona,barcelone", "Europe/Rome": "milan",
                            "Europe/Paris": "marseille,lyon,nice,bordeaux,toulouse", "Asia/Dubai": "abu dhabi", "Asia/Hong_Kong": "hongkong", "Africa/Cairo": "le caire", "Africa/Algiers": "alger"] {
            for n in names.split(separator: ",") { d[String(n)] = id }
        }
        return d
    }()
    private static func place(_ s: String) -> (ask: QuickAsk, language: Language)? {
        for (lead, l) in asksPlace where s.hasPrefix(lead) {
            let n = String(s.dropFirst(lead.count))
            guard let id = places[n] else { return nil }
            return (.timeIn(zone: id, place: n == "la" ? "LA" : n.capitalized), l)
        }
        return nil
    }
}

/// Numbers in digits or in words, English and French.
enum Numbers {
    private static let small: [String: Int] = {
        var d: [String: Int] = ["une": 1, "zero": 0]
        for (i, n) in "one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen".split(separator: " ").enumerated() { d[String(n)] = i + 1 }
        for (i, n) in "un deux trois quatre cinq six sept huit neuf dix onze douze treize quatorze quinze seize".split(separator: " ").enumerated() { d[String(n)] = i + 1 }
        for (n, v) in ["twenty": 20, "vingt": 20, "vingts": 20, "thirty": 30, "trente": 30, "forty": 40, "fourty": 40, "quarante": 40, "fifty": 50, "cinquante": 50, "sixty": 60, "soixante": 60, "seventy": 70, "eighty": 80, "ninety": 90] { d[n] = v }
        return d
    }()
    static func isWord(_ w: String) -> Bool { small[w] != nil || ["hundred", "cent", "cents", "thousand", "mille"].contains(w) }

    static func value(_ words: [String], _ l: Language) -> Double? {
        guard let first = words.first, words.count <= 10 else { return nil }
        if words.count > 1, ["-", "minus", "moins"].contains(first) { return value(Array(words.dropFirst()), l).map { -$0 } }
        if first.hasPrefix("-"), first.count > 1 { return value([String(first.dropFirst())] + words.dropFirst(), l).map { -$0 } }
        if first.first!.isNumber { return digits(words, l) }
        if let i = words.firstIndex(where: { ["point", "virgule"].contains($0) }), i > 0 {
            let tail = words[(i + 1)...].map { w in small[w].flatMap { $0 < 10 ? "\($0)" : nil } ?? (Int(w) != nil ? w : "?") }.joined()
            guard let whole = value(Array(words[..<i]), l), !tail.isEmpty, tail.allSatisfy(\.isNumber) else { return nil }
            return Double("\(Int(whole)).\(tail)")
        }
        if ["a", "an"].contains(first) { return words.count == 1 ? 1 : ["hundred", "thousand"].contains(words[1]) ? value(["one"] + words.dropFirst(), l) : nil }
        var total = 0, now = 0, last = "", joined = false
        for (i, w) in words.enumerated() {
            if ["and", "et"].contains(w) { guard i > 0, i + 1 < words.count, !joined else { return nil }; joined = true; continue }
            joined = false
            if ["hundred", "cent", "cents"].contains(w) { guard now < 10, i == 0 || now > 0 || total > 0 else { return nil }; now = max(now, 1) * 100 }
            else if ["thousand", "mille"].contains(w) { guard total == 0, i == 0 || now > 0 else { return nil }; total = max(now, 1) * 1000; now = 0 }
            else if let n = small[w] {
                let rest = now % 100
                if n == 20, last == "quatre" { now += 76 }                                       // quatre-vingts
                else if n == 0 { guard words.count == 1 else { return nil } }
                else {
                    guard n < 10 ? rest == 0 || rest >= 20 && rest % 10 == 0 : rest == 0 || n < 20 && (rest == 60 || rest == 80) else { return nil }
                    now += n
                }
            } else { return nil }
            last = w
        }
        return Double(total + now)
    }
    private static func digits(_ words: [String], _ l: Language) -> Double? {
        guard words.count == 1 || words[0].count <= 3 && words.dropFirst().allSatisfy({ $0.count >= 3 && $0.prefix(3).allSatisfy(\.isNumber) && ($0.count == 3 || ",.".contains($0.dropFirst(3).first!)) }) else { return nil }
        var s = words.joined()
        guard s.count <= 15, s.allSatisfy({ $0.isASCII && $0.isNumber || $0 == "," || $0 == "." }) else { return nil }
        let groups = s.split(separator: ",", omittingEmptySubsequences: false)
        if l == .en, groups.count > 1, groups.dropFirst().allSatisfy({ $0.prefix(3).count == 3 && ($0.count == 3 || $0.dropFirst(3).first == ".") }) { s = groups.joined() } else { s = s.replacingOccurrences(of: ",", with: ".") }
        return s.filter { $0 == "." }.count <= 1 ? Double(s) : nil
    }

    /// Lower case words. A dash between two letters parts them, as in "vingt-cinq".
    static func pieces(_ text: String) -> [String] {
        let c = Array(text.lowercased()); var out = ""
        for (i, x) in c.enumerated() { out.append(x == "-" && i > 0 && i + 1 < c.count && c[i - 1].isLetter && c[i + 1].isLetter ? " " : x == "\u{2019}" ? "'" : x) }
        return out.split(whereSeparator: \.isWhitespace).map(String.init)
    }
    private static let around = Set("what what's whats is does how much calculate compute work out tell me hey skyglide ok please can could you equals equal make makes by of per percent plus minus times divided multiplied and a quel est le resultat de combien font fait ca c'est calcule calculer calculez dis moi peux tu s'il te plait stp fois moins divise multiplie par pour pourcent egal egale point virgule x".split(separator: " ").map(String.init))
    /// Nothing but numbers, signs and the words people put around a sum. Cheap, so that anything else is let go at once.
    static func isSum(_ text: String) -> Bool {
        var digits = 0
        for w in pieces(text) {
            let bare = w.trimmingCharacters(in: .punctuationCharacters).folding(options: .diacriticInsensitive, locale: nil)
            if w.contains(where: \.isNumber) { guard w.allSatisfy({ $0.isNumber || "+-−×x*÷/%.,=?!".contains($0) }) else { return false }; digits += 1 }
            else if isWord(bare) { digits += 1 } else if !bare.isEmpty, !around.contains(bare), !"+−×÷=".contains(bare) { return false }
        }
        return digits > 0
    }

    /// "twenty five times four" → "25 times 4", for the part that reads sums.
    static func inDigits(_ text: String, _ l: Language) -> String {
        var out: [String] = [], run: [String] = []
        func flush() { if !run.isEmpty { if let v = value(run.map { $0.folding(options: .diacriticInsensitive, locale: nil) }, l) { out.append(String(Int(v))) } else { out += run }; run = [] } }
        for w in pieces(text) {
            let bare = w.trimmingCharacters(in: .punctuationCharacters), end = String(w.dropFirst(bare.count))
            if w.hasPrefix(bare), isWord(bare.folding(options: .diacriticInsensitive, locale: nil)), !(["cent", "cents"].contains(bare) && ["pour", "per"].contains(out.last ?? "") && run.isEmpty) { run.append(bare); if !end.isEmpty { flush(); out.append(end) } }
            else { flush(); out.append(w) }
        }
        flush(); return out.joined(separator: " ")
    }
}

/// "12 miles in km". Only units with one meaning: no pint, ton, cup or currency.
public struct Conversion: Sendable, Equatable {
    let amount: Double, from: Int, to: Int      // places in `units`
    struct Unit: Sendable { let kind: String, factor: Double, en: String, fr: String }

    private static let list: [(String, Double, String, String, String)] = [
        ("length", 0.001, "mm", "mm", "mm,millimeter,millimeters,millimetre,millimetres"), ("length", 0.01, "cm", "cm", "cm,centimeter,centimeters,centimetre,centimetres"),
        ("length", 1, "m", "m", "m,meter,meters,metre,metres"), ("length", 1000, "km", "km", "km,kms,kilometer,kilometers,kilometre,kilometres,k m"),
        ("length", 0.0254, "in", "pouces", "in,inch,inches,pouce,pouces"), ("length", 0.3048, "ft", "pieds", "ft,foot,feet,pied,pieds"), ("length", 0.9144, "yd", "yards", "yd,yard,yards"),
        ("length", 1609.344, "miles", "miles", "mi,mile,miles"), ("length", 1852, "nautical miles", "milles marins", "nautical mile,nautical miles,mille marin,milles marins"),
        ("mass", 0.001, "g", "g", "g,gram,grams,gramme,grammes"), ("mass", 1e-6, "mg", "mg", "mg,milligram,milligrams,milligramme,milligrammes"), ("mass", 1, "kg", "kg", "kg,kgs,kilo,kilos,kilogram,kilograms,kilogramme,kilogrammes"),
        ("mass", 0.45359237, "lb", "lb", "lb,lbs,pound,pounds,livre,livres"), ("mass", 0.028349523125, "oz", "oz", "oz,ounce,ounces,once,onces"), ("mass", 6.35029318, "stone", "stone", "stone,stones"), ("mass", 1000, "tonnes", "tonnes", "tonne,tonnes"),
        ("volume", 1, "l", "l", "l,liter,liters,litre,litres"), ("volume", 0.001, "ml", "ml", "ml,milliliter,milliliters,millilitre,millilitres"), ("volume", 0.01, "cl", "cl", "cl,centiliter,centiliters,centilitre,centilitres"),
        ("volume", 3.785411784, "US gallons", "gallons américains", "gallon,gallons,us gallon,us gallons,gal,gallon americain,gallons americains"),
        ("time", 1, "seconds", "secondes", "s,sec,second,seconds,seconde,secondes"), ("time", 60, "minutes", "minutes", "min,mins,minute,minutes"), ("time", 3600, "hours", "heures", "h,hr,hrs,hour,hours,heure,heures"),
        ("time", 86400, "days", "jours", "day,days,jour,jours"), ("time", 604800, "weeks", "semaines", "week,weeks,semaine,semaines"),
        ("speed", 1 / 3.6, "km/h", "km/h", "km/h,kmh,kph,kilometers per hour,kilometres per hour,kilometres heure,kilometres par heure,km heure"), ("speed", 0.44704, "mph", "mph", "mph,miles per hour,miles par heure,miles heure"),
        ("speed", 1, "m/s", "m/s", "m/s,meters per second,metres per second,metres par seconde"), ("speed", 1852 / 3600, "knots", "nœuds", "knot,knots,noeud,noeuds"),
        ("area", 1, "m²", "m²", "m²,m2,m 2,sqm,square meter,square meters,square metre,square metres,metre carre,metres carres"), ("area", 0.09290304, "sq ft", "pieds carrés", "sq ft,sqft,square foot,square feet,pied carre,pieds carres"),
        ("area", 10000, "hectares", "hectares", "ha,hectare,hectares"), ("area", 4046.8564224, "acres", "acres", "acre,acres"), ("area", 1e6, "km²", "km²", "km²,km2,km 2,square kilometer,square kilometers,square kilometre,square kilometres,kilometre carre,kilometres carres"),
        ("energy", 1, "kJ", "kJ", "kj,kilojoule,kilojoules"), ("energy", 4.184, "kcal", "kcal", "kcal,kilocalorie,kilocalories"),
        ("heat", 0, "°C", "°C", "c,celsius,centigrade,degree c,degrees c,degree celsius,degrees celsius,degre celsius,degres celsius,degre c,degres c"),
        ("heat", 0, "°F", "°F", "f,fahrenheit,degree f,degrees f,degree fahrenheit,degrees fahrenheit,degre fahrenheit,degres fahrenheit,degre f,degres f"),
        ("heat", 0, "K", "K", "k,kelvin,kelvins"),
    ]
    static let units: [Unit] = list.map { Unit(kind: $0.0, factor: $0.1, en: $0.2, fr: $0.3) }
    private static let names: [String: Int] = { var d: [String: Int] = [:]; for (i, u) in list.enumerated() { for n in u.4.split(separator: ",") { d[String(n)] = i } }; return d }()
    private static let french: Set<String> = ["en", "combien", "convertis", "convertir", "font", "fait"]
    private static let leads = ["what is", "what s", "what are", "how much is", "how much are", "convert", "combien font", "combien fait", "combien ca fait", "c est combien", "ca fait combien", "convertis", "convertir", "convertissez"].map { $0 + " " }
    private static let middles = [" c est combien", " ca fait combien", " font combien", " fait combien", " is how much", " how much is that"]
    private static let many: [(String, [String], Language)] = [("how many ", [" are there in ", " are in ", " is in ", " in ", " is ", " are "], .en),
        ("combien de ", [" y a t il dans ", " il y a dans ", " font ", " fait ", " dans ", " en ", " pour "], .fr), ("combien d ", [" y a t il dans ", " il y a dans ", " font ", " fait ", " dans ", " en ", " pour "], .fr)]

    static func read(_ s: String, _ l: Language) -> (Conversion, Language)? {
        for (lead, joints, lang) in many where s.hasPrefix(lead) {
            let rest = s.dropFirst(lead.count)
            for j in joints { if let r = rest.range(of: j), let to = names[String(rest[..<r.lowerBound])] { return make(String(rest[r.upperBound...]), to, lang).map { ($0, lang) } } }
            return nil
        }
        var t = s, known: Language?
        if let p = leads.first(where: { t.hasPrefix($0) }) { t = String(t.dropFirst(p.count)); if ["combien", "c", "ca", "convertis", "convertir", "convertissez"].contains(p.split(separator: " ")[0]) { known = .fr } }
        let w = t.split(separator: " ").map(String.init)
        for i in w.indices.reversed() where i > 0 && ["in", "into", "to", "en"].contains(w[i]) {
            guard let to = names[w[(i + 1)...].joined(separator: " ")] else { continue }
            var left = w[..<i].joined(separator: " ")
            if let m = middles.first(where: { left.hasSuffix($0) }) { left = String(left.dropLast(m.count)) }
            let lang = known ?? (w[i] == "en" ? .fr : .en)
            if let c = make(left, to, lang) { return (c, lang) }
        }
        return nil
    }
    private static func make(_ q: String, _ to: Int, _ l: Language) -> Conversion? {
        let w = q.split(separator: " ").map(String.init), kind = units[to].kind
        guard w.count >= 2, w.count <= 10 else { return nil }
        for i in 1..<w.count {
            let name = w[i...].joined(separator: " ")
            if let n = Numbers.value(Array(w[..<i]), l) {
                // Said without its scale: from degrees to Celsius can only start at Fahrenheit, and the other way round.
                if kind == "heat", ["degree", "degrees", "degre", "degres"].contains(name), units[to].en != "K" { return Conversion(amount: n, from: names[units[to].en == "°C" ? "f" : "c"]!, to: to) }
                if let from = names[name] { return units[from].kind == kind && from != to && (n >= 0 || kind == "heat") ? Conversion(amount: n, from: from, to: to) : nil }
                // Five feet ten.
                if kind == "length", ["foot", "feet", "ft"].contains(w[i]) {
                    let end = ["inch", "inches", "in"].contains(w.last!) ? w.count - 1 : w.count
                    if i + 1 < end, let inches = Numbers.value(Array(w[(i + 1)..<end]), l), inches >= 0, inches < 12, n >= 0, to != names["in"]! { return Conversion(amount: n * 12 + inches, from: names["in"]!, to: to) }
                }
            }
        }
        return nil
    }

    var result: Double {
        let a = Self.units[from], b = Self.units[to]
        guard a.kind == "heat" else { return amount * a.factor / b.factor }
        let c = a.en == "°C" ? amount : a.en == "K" ? amount - 273.15 : (amount - 32) / 1.8
        return b.en == "°C" ? c : b.en == "K" ? c + 273.15 : c * 1.8 + 32
    }
    /// Nothing is colder than absolute zero.
    var isPossible: Bool { let a = Self.units[from].en; return Self.units[from].kind != "heat" || amount >= (a == "°C" ? -273.15 : a == "K" ? 0 : -459.67) }
    func sentence(_ l: Language) -> LocalAnswer {
        let r = result, digits: Double = abs(r) >= 1 || r == 0 ? 100 : pow(10, 2 - floor(log10(abs(r)))), short = (r * digits).rounded() / digits
        func show(_ v: Double, _ u: Int) -> String {
            let n = v.formatted(.number.precision(.fractionLength(0...9)).locale(Locale(identifier: l == .fr ? "fr_FR" : "en_US"))), unit = l == .fr ? Self.units[u].fr : Self.units[u].en
            // "1 hour", "1,5 heure"
            let one = l == .fr ? abs(v) < 2 : v == 1, name = one && unit.count > 3 && unit.hasSuffix("s") && !unit.contains(" ") ? String(unit.dropLast()) : unit
            return n + " " + name
        }
        let a = show(amount, from), b = show(short, to), exact = abs(short - r) <= abs(r) * 1e-9
        return LocalAnswer("\(a) \(exact ? "=" : "≈") \(b)", spoken: l == .fr ? "\(a), ça fait \(b)" : "\(a) is \(b)")
    }
}
