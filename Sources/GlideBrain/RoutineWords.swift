import Foundation
import GlideKit

/// What a sentence about the list of routines asks for: "run Tidy every day at 8", "renomme la routine Courrier en Lettres".
/// The whole sentence has to fit. Deleting and renaming need the word "routine", since the same words are said about files.
enum RoutineWords {
    enum Ask: Equatable { case list, rename(String, String), delete(String), daily(String, Int), onlyWhenAsked(String), otherDays(String) }

    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: "^(?:\(p))$", options: .caseInsensitive) }
    private static let polite = try! NSRegularExpression(pattern: "^(?:(?:please|ok|okay|hey|and|now|can you|could you|would you|will you|i want you to|i'd like you to|s'il te plaît|s'il vous plaît|peux-tu|tu peux|pouvez-vous|est-ce que tu peux|je veux que tu|et|maintenant)[, ]+)+|[, ]+(?:please|for me|from now on|s'il te plaît|s'il vous plaît|stp|désormais|dorénavant)$", options: .caseInsensitive)
    private static let the = "(?:the |my |our |la |ma |mes |les |notre )?", name = "(.{1,60}?)", quote = CharacterSet(charactersIn: " \"\u{201C}\u{201D}«»\u{202F}\u{00A0},")
    private static let list = rx("(?:what are|which are|list|show(?: me)?|tell me|read(?: me)?|open|what's in|quelles sont|liste|montre(?:-moi)?|affiche(?:-moi)?|donne(?:-moi)?|dis-moi) (?:all )?(?:of )?(?:toutes )?(?:my|the|our|mes|les|nos) (?:saved |daily )?routines(?: enregistrées)?|(?:my|mes) routines|(?:what|which) routines (?:do i have|are there|have i saved)|quelles routines (?:ai-je|j'ai|est-ce que j'ai)")
    private static let renames = [rx("(?:rename|call) \(the)routine (?:called |named )?\(name) (?:to|as|into) (.{1,60})"), rx("(?:rename) \(the)\(name) routine (?:to|as|into) (.{1,60})"), rx("(?:renomme|renommer|renommez) \(the)routine (?:appelée |nommée )?\(name) (?:en|comme) (.{1,60})")]
    private static let deletes = [rx("(?:delete|remove|erase|forget|get rid of|supprime|supprimer|supprimez|efface|effacer|retire|enlève|oublie) \(the)routine (?:called |named |appelée |nommée )?\(name)"), rx("(?:delete|remove|erase|forget|get rid of) \(the)\(name) routine")]
    private static let start = "(?:run|start|play|do|launch|schedule|set|lance|lancer|lancez|démarre|exécute|programme|programmer|planifie|fais)", asked = "(?:routine )?"
    /// What part of the day the words name, which settles "at 7".
    private static let every = "(?:every ?day|daily|each day|once a day|every (?:single )?(morning|afternoon|evening|night)|tous les (?:jours|(matins|après-midis?|soirs))|chaque (?:jour|(matin|après-midi|soir)))"
    private static let days = "(?:every|each|on|tous les|chaque|le) (?:other day|week|month|weekdays?|weekends?|mondays?|tuesdays?|wednesdays?|thursdays?|fridays?|saturdays?|sundays?|lundis?|mardis?|mercredis?|jeudis?|vendredis?|samedis?|dimanches?|semaines?|mois|week-ends?)"
    private static let clock = "(?:at|for|à|pour|vers) (.{1,20})"
    private static let dailies = [rx("\(start) \(the)\(asked)\(name)(?: to run)? \(every)(?: \(clock))?"), rx("\(start) \(the)\(asked)\(name)(?: to run)? \(clock) \(every)")], first = rx("\(every)(?: \(clock))?,? \(start) \(the)\(asked)\(name)")
    private static let others = [rx("\(start) \(the)\(asked)\(name)(?: to run)? \(days)(?: \(clock))?"), rx("\(days)(?: \(clock))?,? \(start) \(the)\(asked)\(name)")]
    private static let stops = [rx("(?:stop running|stop starting|don't run|do not run|never run|unschedule|arrête de lancer|arrêtez de lancer|arrête de faire) \(the)\(asked)\(name)(?: \(every))?(?: any ?more| any longer)?"), rx("(?:ne lance plus|ne lancez plus|ne fais plus|déprogramme) \(the)\(asked)\(name)(?: \(every))?"),
                                rx("only run \(the)\(asked)\(name) when i ask"), rx("(?:lance|lancez) \(the)\(asked)\(name) (?:seulement|uniquement) (?:sur demande|quand je (?:le |la )?demande)")]

    static func parse(_ said: String) -> Ask? {
        guard said.utf8.count <= 240 else { return nil }
        // Nearly every request ends here.
        let low = said.lowercased(); guard ["routine", "every", "daily", "each day", "once a day", "tous les", "chaque", "running", "run ", "lance", "programme", "schedule"].contains(where: { low.contains($0) }) else { return nil }
        var t = said.replacingOccurrences(of: "\u{2019}", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: " .!?\n\u{202F}\u{00A0}"))
        while let r = polite.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)).flatMap({ Range($0.range, in: t) }), !r.isEmpty { t.removeSubrange(r) }
        func groups(_ r: NSRegularExpression) -> [String?]? {
            r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)).map { m in (1..<m.numberOfRanges).map { Range(m.range(at: $0), in: t).map { t[$0].trimmingCharacters(in: quote) } } }
        }
        if groups(list) != nil { return .list }
        for r in renames { if let g = groups(r), let a = g[0], let b = g[1], !a.isEmpty, !b.isEmpty { return .rename(a, b) } }
        for r in deletes { if let g = groups(r), let a = g[0], !a.isEmpty { return .delete(a) } }
        for r in stops { if let g = groups(r), let a = g[0], !a.isEmpty { return .onlyWhenAsked(a) } }
        // The name comes first, then the part of the day and the time in either order; or the day comes first.
        if let g = groups(dailies[0]), let n = g[0], let m = minutes(g[4], g[1] ?? g[2] ?? g[3]) { return .daily(n, m) }
        if let g = groups(dailies[1]), let n = g[0], let m = minutes(g[1], g[2] ?? g[3] ?? g[4]) { return .daily(n, m) }
        if let g = groups(first), let n = g[4], let m = minutes(g[3], g[0] ?? g[1] ?? g[2]) { return .daily(n, m) }
        if let g = groups(others[0]), let n = g[0] { return .otherDays(n) }
        if let g = groups(others[1]), let n = g[1] { return .otherDays(n) }
        return nil
    }
    /// Minutes after midnight. The timers already read every way to say a time. "Every morning" with no time is nine o'clock.
    private static func minutes(_ clock: String?, _ part: String?) -> Int? {
        let p = part?.lowercased() ?? "", late = ["afternoon", "evening", "night", "soir", "soirs"].contains(p) || p.hasPrefix("après")
        guard let c = clock else { return p.isEmpty ? nil : p.hasPrefix("m") ? 540 : p.hasPrefix("a") ? 840 : 1140 }
        for (s, l) in [("set an alarm at \(c)", Language.en), ("mets une alarme à \(c)", .fr)] {
            guard case (.set(let w), _)? = TimerWords.parse(s, language: l), w.count == 1, case .at(let m) = w[0].when, m.day == nil, w[0].name.isEmpty else { continue }
            var h = m.clock.hour; let isLate = late || [.afternoon, .evening, .night, .pm].contains(m.clock.part)
            if !m.clock.exact { if isLate, h < 12 { h += 12 } else if h == 12, m.clock.part == .am { h = 0 } else if m.clock.part == nil, p.isEmpty, l == .en, h < 6 { h += 12 } }      // "every day at 5" is said about the afternoon
            return h % 24 * 60 + m.clock.minute
        }
        return nil
    }
}

/// The list of routines by voice, with no AI: shows it, renames, sets a time, and deletes after asking.
public final class RoutineSkill: LocalSkill, @unchecked Sendable {
    private let store: RoutineStore, ask: @Sendable (ApprovalCard) async -> Bool
    public init(_ s: RoutineStore, ask: @escaping @Sendable (ApprovalCard) async -> Bool) { store = s; self.ask = ask }

    /// "Run Tidy", when Tidy is only written down: the request to make instead. One with kept steps is for the agent to repeat.
    public func words(for said: String) -> (name: String, request: String)? {
        guard case .run(let n)? = RoutineCommand.parse(said), let r = store.named(n), r.steps.isEmpty else { return nil }
        if case .run(let m)? = RoutineCommand.parse(r.request), store.named(m)?.steps.isEmpty == true { return nil }      // a routine that only starts another, or itself: the agent says so
        return (r.name, r.request)
    }

    public func answer(_ r: Request) async -> LocalAnswer? {
        // Only the user's own words: never a chat client or another routine.
        switch r.origin { case .voice, .typed: break; case .routine, .chat: return nil }
        guard let c = RoutineWords.parse(r.text) else { return nil }
        let en = r.language == .en
        func say(_ e: String, _ f: String) -> String { en ? e : f }
        func quoted(_ n: String) -> String { say("\u{201C}\(n)\u{201D}", "«\u{202F}\(n)\u{202F}»") }
        func row(_ n: String) -> ApprovalCard.Row { .init("Routine", n) }
        /// A voice from anywhere in the room may have said it, so the user confirms.
        func sure(_ title: String, _ rows: [ApprovalCard.Row], _ yes: String) async -> Bool { r.handsFree ? await ask(ApprovalCard(title: title, rows: rows, warning: nil, confirm: yes, refuse: say("No", "Non"))) : true }
        let left = LocalAnswer(say("Left as it was.", "Rien n’a changé.")), failed = LocalAnswer(say("I could not change that routine just now. Please try again.", "Je n’ai pas pu modifier cette routine. Réessayez."), ok: false)
        func none(_ n: String) -> LocalAnswer { LocalAnswer(say("I have no routine called \(quoted(n)). Say \u{201C}show my routines\u{201D} to see them.", "Je n’ai pas de routine appelée \(quoted(n)). Dites «\u{202F}montre mes routines\u{202F}» pour les voir."), ok: false) }
        func change(_ id: UUID, _ f: (inout Routine) -> Void) -> Bool { (try? store.edit { l in if let i = l.firstIndex(where: { $0.id == id }) { f(&l[i]) } }) != nil }

        switch c {
        case .list:
            let all = store.routines
            if all.isEmpty { return LocalAnswer(say("No routines yet. After a task, say \u{201C}save this as\u{201D} and a name.", "Aucune routine pour l’instant. Après une tâche, dites «\u{202F}enregistre ça sous\u{202F}» et un nom.")) }
            let lines = all.map { x in x.name + (x.dailyAt.map { say(", every day at ", ", tous les jours à ") + Self.time($0, r.language) + (x.isOn ? "" : say(" (off)", " (désactivée)")) } ?? "") }
            if all.count <= 4 { return LocalAnswer(say("Your routines: ", "Vos routines\u{202F}: ") + lines.joined(separator: "; ") + ".") }
            func block(_ o: [String: String]) -> String { (try? JSONSerialization.data(withJSONObject: o, options: .sortedKeys)).map { String(decoding: $0, as: UTF8.self) } ?? "" }
            let title = say("Your routines", "Vos routines")
            return LocalAnswer(say("You have \(all.count) routines.", "Vous avez \(all.count) routines."), title: title, blocks: [block(["t": "title", "text": title, "sub": say("Say \u{201C}run\u{201D} and a name.", "Dites «\u{202F}lance\u{202F}» et un nom.")]), block(["t": "text", "text": lines.map { "- " + $0.replacingOccurrences(of: "**", with: "") }.joined(separator: "\n")])])
        case .rename(let a, let b):
            guard let x = store.named(a) else { return none(a) }
            if let y = store.named(b), y.id != x.id { return LocalAnswer(say("There is already a routine called \(quoted(y.name)). Pick another name.", "Il y a déjà une routine appelée \(quoted(y.name)). Choisissez un autre nom."), ok: false) }
            guard await sure(say("Rename this routine?", "Renommer cette routine\u{202F}?"), [row(x.name), .init(say("New name", "Nouveau nom"), b)], say("Rename", "Renommer")) else { return left }
            return change(x.id) { $0.name = b } ? LocalAnswer(say("\(quoted(x.name)) is now called \(quoted(b)).", "\(quoted(x.name)) s’appelle maintenant \(quoted(b)).")) : failed
        case .daily(let n, let m):
            guard let x = store.named(n) else { return r.text.range(of: "routine", options: .caseInsensitive) == nil ? nil : none(n) }
            let t = Self.time(m, r.language)
            guard await sure(say("Run this every day?", "Lancer tous les jours\u{202F}?"), [row(x.name), .init(say("Time", "Heure"), t)], say("Run every day", "Lancer tous les jours")) else { return left }
            return change(x.id) { $0.dailyAt = m; $0.isOn = true } ? LocalAnswer(say("\(quoted(x.name)) will run every day at \(t).", "\(quoted(x.name)) se lancera tous les jours à \(t).")) : failed
        case .onlyWhenAsked(let n):
            guard let x = store.named(n) else { return nil }
            guard x.dailyAt != nil else { return LocalAnswer(say("\(quoted(x.name)) only runs when you ask.", "\(quoted(x.name)) ne se lance que sur demande.")) }
            guard await sure(say("Stop running this every day?", "Ne plus lancer tous les jours\u{202F}?"), [row(x.name)], say("Stop", "Arrêter")) else { return left }
            return change(x.id) { $0.dailyAt = nil } ? LocalAnswer(say("\(quoted(x.name)) now only runs when you ask.", "\(quoted(x.name)) ne se lance plus que sur demande.")) : failed
        case .otherDays(let n):
            guard let x = store.named(n) else { return nil }
            return LocalAnswer(say("A routine can run every day at one time, not on single days yet. Say \u{201C}run \(x.name) every day at 8\u{201D}.", "Une routine peut se lancer tous les jours à une heure, pas encore certains jours. Dites «\u{202F}lance \(x.name) tous les jours à 8\u{202F}h\u{202F}»."), ok: false)
        case .delete(let n):
            guard let x = store.named(n) else { return none(n) }
            guard await ask(ApprovalCard(title: say("Delete this routine?", "Supprimer cette routine\u{202F}?"), rows: [row(x.name), .init(say("What it does", "Ce qu’elle fait"), x.request)], warning: say("This cannot be undone.", "C’est définitif."), confirm: say("Delete", "Supprimer"), refuse: say("Keep it", "Garder"))) else { return left }
            return (try? store.edit { $0.removeAll { $0.id == x.id } }) != nil ? LocalAnswer(say("\(quoted(x.name)) is deleted.", "\(quoted(x.name)) est supprimée.")) : failed
        }
    }
    static func time(_ m: Int, _ l: Language) -> String { l == .en ? String(format: "%d:%02d %@", (m / 60 + 11) % 12 + 1, m % 60, m < 720 ? "AM" : "PM") : String(format: "%d:%02d", m / 60, m % 60) }
}
