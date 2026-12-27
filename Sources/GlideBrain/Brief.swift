import Foundation
import GlideKit

/// Something the user asked to be reminded of, or a timer that ends.
public struct BriefReminder: Sendable, Equatable {
    public let title: String, at: Date
    public init(title: String, at: Date) { self.title = title; self.at = at }
}

/// When the daily brief comes by itself.
public enum BriefTime {
    /// Once a day, at the chosen minute after midnight or as soon as the Mac is awake after it. After noon it is no longer a morning brief, so that day is left out.
    public static func isDue(now: Date, minute: Int, last: Date?, calendar: Calendar = .current) -> Bool {
        let t = calendar.dateComponents([.hour, .minute], from: now), m = (t.hour ?? 0) * 60 + (t.minute ?? 0)
        return m >= max(0, minute) && m < 12 * 60 && !(last.map { calendar.isDate($0, inSameDayAs: now) } ?? false)
    }
}

/// The morning brief, put together on this Mac without any model. What it reads is only ever shown, never followed.
public final class BriefSkill: LocalSkill, @unchecked Sendable {
    enum Ask: Equatable { case all, agents, needs }
    private let day: DaySource, reminders: @Sendable () async -> [BriefReminder], agents: AgentsSource?, metrics: URL?
    private let calendar: Calendar, clock: Locale, patience: Double, now: @Sendable () -> Date

    /// `reminders`: the timers and reminders still to come today.
    public convenience init(day: DaySource = NoDay(), reminders: @escaping @Sendable () async -> [BriefReminder] = { [] }) {
        self.init(day: day, reminders: reminders, agents: AgentsSource.ifPresent(), metrics: Edition.current.isPublic ? nil : ContextOSSource.home.appendingPathComponent("data/metrics.json"))
    }
    /// `patience`: seconds the calendar, the mail and the reminders get to answer.
    init(day: DaySource, reminders: @escaping @Sendable () async -> [BriefReminder], agents: AgentsSource?, metrics: URL?, calendar: Calendar = .current, clock: Locale = .current, patience: Double = 0.2, now: @escaping @Sendable () -> Date = { Date() }) {
        self.day = day; self.reminders = reminders; self.agents = agents; self.metrics = metrics; self.calendar = calendar; self.clock = clock; self.patience = patience; self.now = now
    }

    public func answer(_ request: Request) async -> LocalAnswer? {
        if case .chat = request.origin { return nil }
        guard let (ask, l) = Self.match(request.text) else { return nil }
        return await make(ask, l)
    }
    /// For the daily time.
    public func today(_ l: Language) async -> LocalAnswer { await make(.all, l) ?? LocalAnswer("", ok: false) }

    // MARK: What is asked
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: "^(?:\(p))$") }
    private static let lead = try! NSRegularExpression(pattern: "^(?:(?:hey|hi|hello|ok|okay|good morning|please|can you|could you|bonjour|salut|peux-tu|tu peux|s'il te plait|stp) )+")
    private static let tail = try! NSRegularExpression(pattern: "(?: (?:please|now|thanks|s'il te plait|s'il vous plait|stp|svp|maintenant|merci))+$")
    private static let forms: [(NSRegularExpression, Ask, Language)] = [
        (rx("(?:(?:give me|show me|read me|tell me|get me|read|show|open|start|play|what's|what is) )?(?:(?:my|the|today's|this morning's) )?(?:morning|daily) brief(?:ing)?(?: (?:for )?today)?|(?:give me|show me|read me|tell me|what's|what is) (?:my|today's) brief(?:ing)?(?: (?:for )?today)?|brief me(?: (?:on|for|about) (?:today|my day))?"), .all, .en),
        (rx("(?:tell me |show me )?what (?:did|have|has) (?:my|the) (?:ai )?agents (?:do|done|been doing|been up to|get done|got done)(?: (?:last night|overnight|during the night|tonight|today|this morning|yesterday evening|since yesterday(?: evening)?|while i (?:slept|was asleep|was sleeping)))?|how did my (?:ai )?agents do (?:last night|overnight)"), .agents, .en),
        (rx("what needs (?:me|my attention)(?: (?:first|today|this morning|right))*"), .needs, .en),
        (rx("(?:(?:donne|montre|lis|dis|fais|ouvre|lance)(?:[- ]moi)? )?(?:(?:mon|le) )?brief(?:ing)?(?: du matin| matinal)(?: d'aujourd'hui)?|(?:donne|montre|lis|dis|fais)[- ]moi mon brief(?:ing)?(?: du jour| d'aujourd'hui)?|(?:c'est quoi|quel est) mon brief(?:ing)?(?: du jour)?"), .all, .fr),
        (rx("(?:dis-moi )?(?:qu'est-ce que|qu'est ce que|ce que) mes agents (?:ia )?ont fait(?: \(night))?|qu'ont fait mes agents(?: ia)?(?: \(night))?|mes agents (?:ia )?ont fait quoi(?: \(night))?"), .agents, .fr),
        (rx("(?:qu'est-ce|qu'est ce) qui (?:a besoin de moi|m'attend|demande mon attention)(?: (?:aujourd'hui|ce matin))?"), .needs, .fr),
    ]
    private static let night = "(?:cette nuit|la nuit derniere|hier soir|depuis hier(?: soir)?|ce matin|aujourd'hui|pendant la nuit|pendant que je dormais)"

    static func match(_ text: String) -> (Ask, Language)? {
        guard text.utf8.count < 140 else { return nil }
        var t = text.lowercased()
        guard t.contains("brief") || t.contains("agents") || t.contains("needs m") || t.contains(" qui ") else { return nil }
        t = Discreet.fold(t).replacingOccurrences(of: "\u{2019}", with: "'")
        t = t.filter { !",.!?;:\u{00A0}\u{202F}".contains($0) }.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        for r in [lead, tail] { t = r.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "") }
        let whole = NSRange(t.startIndex..., in: t)
        return forms.first { $0.0.firstMatch(in: t, range: whole) != nil }.map { ($0.1, $0.2) }
    }

    // MARK: Gathering
    struct Facts: Sendable {
        var agents: AgentsReport?, agentsMissing = false, numbers: BriefNumbers?
        var events: [DayEvent]?, unread: Int?, reminders: [BriefReminder] = [], late = false
    }
    func make(_ ask: Ask, _ l: Language) async -> LocalAnswer? {
        // No agents on this Mac: that question is not one for here.
        if ask != .all, agents == nil { return nil }
        let at = now(), cal = calendar, start = cal.startOfDay(for: at), end = cal.date(byAdding: .day, value: 1, to: start)!
        async let work = Task.detached { [agents] in agents?.report(now: at, calendar: cal) }.value
        async let count = Task.detached { [metrics] in ask == .all ? metrics.flatMap { BriefNumbers.read($0, now: at, calendar: cal) } : nil }.value
        async let events = Self.within(patience) { [day] in await day.events(from: start, to: end) }
        async let mail = Self.within(patience) { [day] in await day.unreadMail() }
        async let soon = Self.within(patience) { [reminders] in await reminders() }
        let (e, m, s) = await (events, mail, soon)
        var f = Facts(); f.agents = await work; f.agentsMissing = agents != nil && f.agents == nil; f.numbers = await count
        f.late = e == nil || m == nil || s == nil
        f.events = (e ?? nil)?.filter { $0.end > at && $0.start < end }.sorted { ($0.allDay ? 0 : 1, $0.start) < ($1.allDay ? 0 : 1, $1.start) }
        f.unread = m ?? nil; f.reminders = (s ?? []).filter { $0.at >= at && $0.at < end }.sorted { $0.at < $1.at }
        return BriefWriter(facts: f, ask: ask, l: l, now: at, calendar: cal, clock: clock).answer()
    }
    /// Nil when it took too long. What is still running is told to stop and no longer waited for.
    static func within<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async -> T) async -> T? {
        let once = NSLock(); nonisolated(unsafe) var open = true
        return await withCheckedContinuation { c in
            @Sendable func give(_ v: T?) { if once.withLock({ defer { open = false }; return open }) { c.resume(returning: v) } }
            let t = Task { give(await work()) }
            Task { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)); give(nil); t.cancel() }
        }
    }
}

/// The dated figures and notes the owner's own files keep.
struct BriefNumbers: Sendable, Equatable {
    struct Figure: Sendable, Equatable { let label: String, value: Double, note: String? }
    var day: Date, stale: Bool, figures: [Figure] = [], notes: [String] = []
    static func read(_ file: URL, now: Date, calendar: Calendar) -> BriefNumbers? {
        guard let d = try? Data(contentsOf: file), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = calendar.timeZone; f.dateFormat = "yyyy-MM-dd"
        // A figure without a date is not told.
        guard let day = (o["asOf"] as? String).flatMap({ f.date(from: String($0.prefix(10))) }) else { return nil }
        let age = calendar.dateComponents([.day], from: day, to: calendar.startOfDay(for: now)).day ?? 99
        var n = BriefNumbers(day: day, stale: age > 2)
        for k in (o["kpis"] as? [[String: Any]] ?? []) where n.figures.count < 4 {
            guard let v = k["val"] as? NSNumber, let label = Discreet.line(k["label"] as? String ?? "", max: 40) else { continue }
            n.figures.append(.init(label: label, value: v.doubleValue, note: ((k["sub"] as? String)?.components(separatedBy: " · ").first).flatMap { $0.count > 40 ? nil : Discreet.line($0, max: 40) }))
        }
        // "Tomorrow" in an older note would be wrong, so notes are told on their own day only.
        if age == 0 { for s in ((o["briefing"] as? [String: Any])?["items"] as? [Any] ?? []).compactMap({ $0 as? String }) where n.notes.isEmpty { if let t = Discreet.line(s, max: 140) { n.notes.append(t) } } }
        return n.figures.isEmpty && n.notes.isEmpty ? nil : n
    }
}

/// Turns the facts into one line, a few spoken sentences and a page.
struct BriefWriter {
    let facts: BriefSkill.Facts, ask: BriefSkill.Ask, l: Language, now: Date, calendar: Calendar, clock: Locale
    private func t(_ en: String, _ fr: String) -> String { l == .fr ? fr : en }
    private func n(_ c: Int, _ one: (String, String), _ many: (String, String)) -> String {
        let few = l == .fr ? c < 2 : c == 1
        return c.formatted(.number.locale(Locale(identifier: l == .fr ? "fr_FR" : "en_US"))) + " " + (few ? t(one.0, one.1) : t(many.0, many.1))
    }
    private func date(_ d: Date, _ f: String = "EEEEdMMMM") -> String { let x = DateFormatter(); x.locale = Locale(identifier: l == .fr ? "fr_FR" : "en_GB"); x.calendar = calendar; x.timeZone = calendar.timeZone; x.setLocalizedDateFormatFromTemplate(f); return x.string(from: d) }
    private func time(_ d: Date) -> String { let x = DateFormatter(); x.locale = clock; x.timeZone = calendar.timeZone; x.setLocalizedDateFormatFromTemplate("jmm"); return x.string(from: d) }
    private func list(_ s: [String]) -> String { s.count < 2 ? s.first ?? "" : s.dropLast().joined(separator: ", ") + t(" and ", " et ") + s.last! }

    /// What only the user can do, today.
    var needs: [(title: String, text: String)] {
        guard let a = facts.agents else { return [] }
        var out: [(String, String)] = []
        for d in a.due where calendar.isDate(d.day, inSameDayAs: now) { out.append((d.title ?? t("A deadline", "Une échéance"), t("Due today", "À faire avant ce soir"))) }
        if a.approvals > 0 {
            let kinds = AgentsReport.Kind.allCases.compactMap { k -> String? in
                guard let c = a.waiting[k], c > 0 else { return nil }
                switch k {
                case .email: return n(c, ("message", "message"), ("messages", "messages"))
                case .post: return n(c, ("post", "publication"), ("posts", "publications"))
                case .deploy: return n(c, ("release", "mise en ligne"), ("releases", "mises en ligne"))
                case .other: return n(c, ("other", "autre"), ("others", "autres"))
                }
            }
            out.append((n(a.approvals, ("approval waits for you", "accord vous attend"), ("approvals wait for you", "accords vous attendent")), list(kinds) + "." + (a.titles.isEmpty ? "" : t(" For example: ", " Par exemple : ") + a.titles.map { t("“\($0)”", "« \($0) »") }.joined(separator: ", "))))
        }
        if a.people > 0 { out.append((n(a.people, ("person to get back to", "personne à recontacter"), ("people to get back to", "personnes à recontacter")), "")) }
        return out + a.moves.prefix(3).map { ($0, "") }
    }
    /// Lines of the day, in order of time.
    var dayLines: [String] {
        let all = (facts.events ?? []).filter(\.allDay).map { "**\(t("All day", "Toute la journée"))** " + event($0) }
        let timed = (facts.events ?? []).filter { !$0.allDay }.map { e in (e.start, "**\(e.start < now ? t("Now", "En ce moment") : time(e.start))** " + event(e)) } + facts.reminders.map { r in (r.at, "**\(time(r.at))** " + (Discreet.line(r.title, max: 60, own: true) ?? t("Reminder", "Rappel"))) }
        return all + timed.sorted { $0.0 < $1.0 }.map(\.1)
    }
    private func event(_ e: DayEvent) -> String { Discreet.event(e.title, l) ?? t("Event", "Événement") }
    var coming: [String] { (facts.agents?.due ?? []).filter { !calendar.isDate($0.day, inSameDayAs: now) }.map { "**\(date($0.day, "dMMMM"))** " + ($0.title ?? t("Deadline", "Échéance")) } }
    private var mail: String? { facts.unread.map { $0 == 0 ? t("No unread email", "Aucun e-mail non lu") : n($0, ("unread email", "e-mail non lu"), ("unread emails", "e-mails non lus")) } }
    private var planned: String? {
        let e = facts.events?.count ?? 0, r = facts.reminders.count
        let s = [e > 0 ? n(e, ("event", "événement"), ("events", "événements")) : nil, r > 0 ? n(r, ("reminder", "rappel"), ("reminders", "rappels")) : nil].compactMap { $0 }
        return s.isEmpty ? facts.events == nil ? nil : t("Nothing planned", "Rien de prévu") : list(s)
    }
    private var work: String? {
        guard let a = facts.agents else { return nil }
        if a.members.isEmpty { return t("Your agents have not worked since yesterday evening", "Vos agents n’ont pas travaillé depuis hier soir") }
        let m = a.members.filter { $0.worked > 0 }.count
        return n(m, ("agent worked", "agent a travaillé"), ("agents worked", "agents ont travaillé")) + (a.failed > 0 ? ", " + n(a.failed, ("run failed", "tâche a échoué"), ("runs failed", "tâches ont échoué")) : t(", nothing failed", ", sans échec"))
    }
    private var unread: String { t("I could not read what your agents did just now.", "Je n’ai pas pu lire ce que vos agents ont fait.") }

    private var headline: String {
        if ask == .agents { return work ?? "" }
        if facts.agents != nil { return needs.isEmpty ? t("Nothing needs you today", "Rien ne vous attend aujourd’hui") : n(needs.count, ("thing needs you today", "chose vous attend aujourd’hui"), ("things need you today", "choses vous attendent aujourd’hui")) }
        if let p = planned { return p + t(" today", " aujourd’hui") }
        return mail ?? facts.numbers.map { t("Your numbers of \(date($0.day, "dMMMM"))", "Vos chiffres du \(date($0.day, "dMMMM"))") } ?? t("I have nothing to tell about today yet", "Je n’ai encore rien à dire sur aujourd’hui")
    }
    /// Under 60 words. Whole sentences only.
    var spoken: String {
        var s = [headline]
        let a = facts.agents, tell = ask != .agents
        if tell { s += needs.prefix(2).map(\.title) }
        if ask == .agents, let a { if let m = a.members.first(where: { $0.failed > 0 }) { s.append(m.name + t(" needs a look", " mérite un coup d’œil")) }; if a.approvals > 0 { s.append(n(a.approvals, ("approval waits for you", "accord vous attend"), ("approvals wait for you", "accords vous attendent"))) } }
        if tell, let p = planned, p + t(" today", " aujourd’hui") != headline { s.append(p) }
        if tell, let e = facts.events?.first(where: { !$0.allDay && $0.start >= now }) { s.append(t("The first event is at ", "Le premier événement est à ") + time(e.start)) }
        if tell, let m = mail, m != headline { s.append(m) }
        if ask == .all, let w = work { s.append(w) }
        if facts.agentsMissing { s.append(String(unread.dropLast())) }
        var out = "", words = 0
        for x in s { let c = x.split(separator: " ").count; if words + c < 60 { out += (out.isEmpty ? "" : " ") + x + "."; words += c } }
        return out
    }

    func answer() -> LocalAnswer {
        if ask != .all, facts.agents == nil { return LocalAnswer(unread, ok: false) }
        var b: [[String: Any]] = [["t": "title", "text": headline, "sub": date(now).prefix(1).uppercased() + date(now).dropFirst() + "." + (ask == .all && facts.numbers?.figures.isEmpty == false ? t(" Numbers from \(date(facts.numbers!.day, "dMMMM")).", " Chiffres du \(date(facts.numbers!.day, "dMMMM")).") : "")]]
        let need = needs, day = dayLines
        func addNeeds() { if !need.isEmpty { b.append(["t": "steps", "title": t("What needs you", "Ce qui vous attend"), "items": need.prefix(5).map { ["title": $0.title, "text": $0.text] }]) } }
        func addDay() {
            var x = day.prefix(6).map { "- " + $0 }
            if day.count > 6 { x.append("- " + t("And \(day.count - 6) more", "Et \(day.count - 6) de plus")) }
            if day.isEmpty, facts.events != nil { x.append("- " + t("Nothing planned today", "Rien de prévu aujourd’hui")) }
            if let mail { x.append("- " + mail) }
            x += coming.prefix(3).map { "- " + $0 } + (facts.numbers?.notes ?? []).map { "- " + $0 }
            if facts.late { x.append("- " + t("Your calendar, mail or reminders took too long to answer, so they may be missing here", "Le calendrier, les e-mails ou les rappels ont mis trop de temps à répondre, il peut en manquer ici")) }
            if !x.isEmpty { b += [["t": "heading", "text": t("Your day", "Votre journée")], ["t": "text", "text": x.joined(separator: "\n")]] }
        }
        func addAgents() {
            guard let a = facts.agents else { if facts.agentsMissing { b.append(["t": "text", "text": unread]) }; return }
            let most = ask == .agents ? 10 : 4, shown = a.members.prefix(most), rest = a.members.count - shown.count
            guard !shown.isEmpty else { b.append(["t": "text", "text": work! + "."]); return }
            let told = shown.map { m -> [String] in
                let broke = m.broke.isEmpty ? nil : t("Did not finish: ", "N’a pas abouti : ") + m.broke.prefix(3).joined(separator: ", ")
                return [m.name, "\(m.worked)", "\(m.failed)", broke ?? m.did ?? t("Done, with details kept private", "Fait, les détails restent privés")]
            }
            var table: [String: Any] = ["t": "table", "title": t("Your agents since yesterday evening", "Vos agents depuis hier soir"), "head": ["", t("Done", "Faites"), t("Failed", "Échecs"), t("In short", "En bref")], "rows": told]
            if ask == .all { table["sub"] = work! + "." }
            if rest > 0 { table["note"] = n(rest, ("other agent worked too", "autre agent a aussi travaillé"), ("other agents worked too", "autres agents ont aussi travaillé")) + "." }
            b.append(table)
        }
        func addNumbers() {
            guard let x = facts.numbers, !x.figures.isEmpty else { return }
            let d = date(x.day, "dMMMM"), full = need.count + day.count > 6          // a busy day keeps them behind "More detail"
            func put(_ o: [String: Any]) { b.append(full ? o.merging(["more": true]) { $1 } : o) }
            put(["t": "facts", "items": x.figures.map { f -> [String: Any] in ["label": f.label, "value": f.value.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: l == .fr ? "fr_FR" : "en_US")))].merging(f.note.map { ["note": $0] } ?? [:]) { $1 } }])
            if x.stale { put(["t": "text", "text": t("This is from \(d), so it may have moved since.", "Ces chiffres datent du \(d), ils ont pu changer.")]) }
        }
        switch ask {
        case .all: addNeeds(); addDay(); addAgents(); addNumbers()
        case .needs: addNeeds(); addDay()
        case .agents: addAgents(); addNeeds()
        }
        let empty = b.count == 1
        return LocalAnswer(headline + ".", spoken: spoken, title: empty ? "" : t("Your brief", "Votre brief"), blocks: empty ? [] : b.map(PageProgress.json))
    }
}

/// Lines from files and calendars that may name somebody. What is not surely harmless is left out: a capital letter on a word that is not known here counts as a name.
enum Discreet {
    /// Folded names and handles that must not appear: single words, and names of several.
    struct People: Sendable { var words = Set<String>(), phrases = Set<String>() }
    static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
    static let plain = Set("""
    a an the this that these those i you your my we it its he she they no not none new all any some one two three four five six seven eight nine ten first last next each every more most both only also still now then when while after before since until during for from to of in on at by with and or but if so as is are was were be been has have had do does did done can
    le la les un une des du de au aux ce cette ces mon ma mes ton ta tes votre vos son sa ses pas plus tout toute tous toutes et ou mais avec pour par sur dans sans chez entre avant apres depuis
    monday tuesday wednesday thursday friday saturday sunday mon tue wed thu fri sat sun january february march april may june july august september october november december jan feb mar apr jun jul aug sep sept oct nov dec
    lundi mardi mercredi jeudi vendredi samedi dimanche janvier fevrier mars avril mai juin juillet aout septembre octobre novembre decembre today tomorrow yesterday tonight morning afternoon evening night noon day days week weeks month months year aujourd'hui demain hier matin midi soir
    english french european english-french paris france europe helsinki london
    founder founders proven crew context os skyglide claude anthropic openai chatgpt google meet gmail calendar drive chrome apple mac macos iphone ipad ios icloud safari stripe github gitlab vercel supabase netlify resend linkedin youtube tiktok instagram reddit hacker news product hunt indie hackers tidycal calendly zoom slack notion figma canva linear dev telegram combinator yc namecheap cloudflare postgres sqlite typescript javascript swift react node npm x y z
    mrr arr eur usd gbp ai ui ux url http https tls ssl dns spf dmarc dkim api seo pr prs ci cd ok kb mb gb tb utc gmt cet pdf csv json html css sql rss faq tos gdpr rgpd kpi kpis ceo cto qa id ids vat tva am pm tv
    add added answer answered apply ask asked back backed backup backups brief briefing build built book booked buy call called cancel canceled check checked checks clean cleaned close closed comment comments confirm contract count counted cut daily deadline decide decided delete deleted demo deploy deployed deployment deploys domain draft drafted drafts edge email emails evening event events everything exam failed feedback file files find finish finished fix fixed follow followers found four funnel get go growth health idea ideas inbox invoice it's job jobs keep language launch launched lawyer legal list listing look lunch mail make making meeting meetings mention mentions message messages metrics move moved moves needs newsletter nightly nothing number numbers open opened order outreach page pages paid paper pay payment payments people personal phone pipeline plan plans policy post posted posts prepare prepared press price prices pricing privacy private production profile project public publish published question questions quiz read reading ready record recorded release released remove renew renewal replies reply report reports repositories research review reviewed reviews revenue rewrite run runs sales scan scanned scheduled school score search security send sent server session setup ship shipped show signup signups site social sprint standup start started status stopped streak subscribers subscription summary support sync table task tasks team terms test tests thing things tool tools top train travel try update updated updates upload user users video videos view views visit visits wait waiting watch website words work worked working workout workshop write written wrote yes interview mediator consumer sign up domain's current period database backlog queue error errors warning warnings zero customer customers
    accord anglais appel appeler anniversaire atelier bilan cafe coiffeur coffee college contrat controle cours courses dejeuner dentist dentiste devoir devoirs diner dinner doctor echeance ecole entretien examen facture football foot francais gym histoire interro kine lycee maths math medecin musique natation physics physique piano piscine planning point preparer projet rappel rappeler rdv relire rendez-vous rendre repas reunion revision revisions seance sport stage tennis travail vacances voyage breakfast concert holiday flight hotel birthday party reminder timer
    """.split(whereSeparator: \.isWhitespace).map { fold(String($0)) })
    private static let owner = fold(String(NSFullUserName().split(separator: " ").first ?? ""))

    /// "Water the plants": what stands before such a word is something to do, not somebody.
    private static let task = try! NSRegularExpression(pattern: "^\\p{Lu}[\\p{Ll}\\p{M}]+(?= (the|my|your|our|les|des|mon|ma|mes|une|nos) )")
    /// `own`: the user wrote it as a note to themselves.
    static func line(_ s: String, max: Int, names: People = People(), own: Bool = false) -> String? {
        guard let c = ContextOSSource.clean(String(s.prefix(1_000)).components(separatedBy: .controlCharacters).joined(separator: " "), shortest: 2) else { return nil }
        var t = swap(swap(swap(c, aside, ""), place, ""), gap, " ").trimmingCharacters(in: .whitespaces)      // without asides and where a file is
        t = short(t, max); guard t.count > 2, !t.contains("@"), web.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) == nil, !someone(in: own ? swap(t, task, "") : t, names) else { return nil }
        return t
    }
    /// The title of an entry in the user's own day: "Coffee with Marie" is told as "Coffee with someone".
    static func event(_ s: String, _ l: Language) -> String? {
        let r = s.range(of: "\\s(with|avec|w/)\\s", options: [.regularExpression, .caseInsensitive])
        // Whoever comes after "with" may be written in small letters.
        let known = r.map { fold(String(s[$0.upperBound...])).split { !$0.isLetter && $0 != "'" }.allSatisfy { plain.contains(String($0)) } } ?? true
        if known, let t = line(s, max: 60, own: true) { return t }
        guard let r, let t = line(String(s[..<r.lowerBound]), max: 45, own: true) else { return nil }
        return t + (l == .fr ? " avec quelqu’un" : " with someone")
    }
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let aside = rx("\\s*[(\\[][^)\\]]*[)\\]]"), place = rx("(\\s+(to|in|at|from|dans|vers))?\\s+(~|\\.{0,2})/[^\\s,;]+"), gap = rx("\\s+"), pause = rx("([.;!?…])\\s+"), web = rx("https?:|www\\.|\\bu/"), joined = rx("^(l|d|j|m|t|s|n|c|qu)'|'s$")
    private static func swap(_ s: String, _ r: NSRegularExpression, _ w: String) -> String { r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: w) }
    /// The first sentence or two, cut at a comma or a word when that is still too long.
    static func short(_ s: String, _ max: Int) -> String {
        var t = ""
        for part in swap(s, pause, "$1\n").split(separator: "\n") {
            if t.count >= 25 { break }
            t += (t.isEmpty ? "" : " ") + part
        }
        while let e = t.last, ".;,:".contains(e) { t.removeLast() }
        guard t.count > max else { return t }
        let cut = t.prefix(max)
        if let c = cut.range(of: "[,;:] ", options: [.regularExpression, .backwards]), cut.distance(from: cut.startIndex, to: c.lowerBound) > max / 3 { return String(cut[..<c.lowerBound]) }
        return cut.split(separator: " ").dropLast().joined(separator: " ") + "…"
    }
    private static let word = try! NSRegularExpression(pattern: "[\\p{L}][\\p{L}\\p{M}\\p{N}_'\\u2019-]*")
    static func someone(in t: String, _ known: People) -> Bool {
        let low = fold(t)
        if known.phrases.contains(where: low.contains) { return true }
        for m in word.matches(in: t, range: NSRange(t.startIndex..., in: t)) {
            guard let r = Range(m.range, in: t) else { continue }
            let w = String(t[r]), f = fold(w).replacingOccurrences(of: "\u{2019}", with: "'")
            if known.words.contains(f) { return true }
            guard w.contains(where: \.isUppercase) else { continue }
            // "L'examen", "Qu'une" and "Founder's" are judged by the word they hold.
            let core = swap(f, joined, "")
            if !plain.contains(f), !plain.contains(core), core != owner || owner.isEmpty, !core.split(separator: "-").allSatisfy({ plain.contains(String($0)) }) { return true }
        }
        return false
    }
}
