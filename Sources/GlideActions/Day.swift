import AppKit
import EventKit
import GlideKit

// The user's own calendar and the number of unread messages in Mail. Both are off until the user switches them on.
// Titles and places are data: they are cleaned, shown and never followed. Nothing here is logged.

// MARK: What stands behind it, small enough to be made up in tests

/// `absent`: this copy of the app may not even ask, because its Info.plist does not say why.
public enum DayAccess: Sendable, Equatable { case unknown, granted, refused, absent }
public enum DayFailure: Error, Sendable, Equatable { case noCalendar, notSaved }
/// `busy` is false for entries marked as free time.
public struct CalendarEntry: Sendable, Equatable {
    public let event: DayEvent, busy: Bool
    public init(_ e: DayEvent, busy: Bool = true) { event = e; self.busy = busy }
}
public struct SavedEvent: Sendable, Equatable {
    public let id: String, event: DayEvent, calendar: String, at: Date
    public init(id: String, event: DayEvent, calendar: String, at: Date) { self.id = id; self.event = event; self.calendar = calendar; self.at = at }
}
public enum Removal: Sendable, Equatable { case removed, changed, gone, failed }

public protocol CalendarStore: Sendable {
    /// Never asks the user.
    var access: DayAccess { get }
    /// The only call that may show the question of macOS.
    func ask() async -> Bool
    func entries(from: Date, to: Date) async -> [CalendarEntry]
    /// Into the default calendar, with nobody invited.
    func add(_ e: DayEvent) async throws -> SavedEvent
    /// Takes away only what `add` made, and only while it is as it was.
    func remove(_ s: SavedEvent) async -> Removal
}
public protocol MailCounter: Sendable {
    var running: Bool { get }
    /// Shows the question of macOS only with `ask`, and only while Mail is open.
    func access(ask: Bool) async -> DayAccess
    /// Only a number is ever asked for. Nil when Mail does not answer within a second.
    func unread() async -> Int?
}

// MARK: The day

/// `unset` is how a new user starts: nothing is read, and the first question about the calendar asks for it. `off` is a choice: then nothing is asked.
public enum DaySwitch: String, Sendable, Codable { case unset, on, off }

public final class MacDay: DaySource, @unchecked Sendable {
    let store: CalendarStore, mailbox: MailCounter
    private let lock = NSLock(); private var cal = DaySwitch.unset, post = false
    public init(calendar: CalendarStore = EventKitCalendar(), mail: MailCounter = AppleMail()) { store = calendar; mailbox = mail }

    /// Setting these never asks for anything. `switchOnCalendar` and `switchOnMail` do.
    public var calendar: DaySwitch { get { lock.withLock { cal } } set { lock.withLock { cal = newValue } } }
    public var mail: Bool { get { lock.withLock { post } } set { lock.withLock { post = newValue } } }

    /// For the switch in Settings, and for the first question. True when the calendar can be read.
    @discardableResult public func switchOnCalendar() async -> Bool {
        var a = store.access
        if a == .unknown { a = await store.ask() ? .granted : .refused }
        calendar = a == .granted ? .on : .off; return a == .granted
    }
    /// With Mail closed macOS cannot ask yet. Then the first question about mail does.
    @discardableResult public func switchOnMail() async -> DayAccess { mail = true; return mailbox.running ? await mailbox.access(ask: true) : .unknown }

    /// These two serve the morning page too, so they never ask.
    public func events(from: Date, to: Date) async -> [DayEvent]? { await entries(from: from, to: to)?.map(\.event) }
    public func unreadMail() async -> Int? {
        guard mail, mailbox.running, await mailbox.access(ask: false) == .granted else { return nil }
        return await mailbox.unread()
    }
    func entries(from: Date, to: Date) async -> [CalendarEntry]? {
        guard calendar == .on, store.access == .granted, from < to else { return nil }
        return await store.entries(from: from, to: to).filter { ($0.event.end > from || $0.event.start >= from) && $0.event.start < to }
            .sorted { a, b in
                let x = a.event, y = b.event
                return x.allDay != y.allDay ? x.allDay : x.start != y.start ? x.start < y.start : x.title < y.title
            }
    }
}

// MARK: The skill

public final class DaySkill: UndoableSkill, @unchecked Sendable {
    private let day: MacDay, now: @Sendable () -> Date, cal: Calendar, clock24: Bool?, changed: @Sendable (DaySwitch) -> Void
    private let lock = NSLock(); private var last: SavedEvent?
    /// `changed` is called when a first question switched the calendar on or off, so that Settings can keep it.
    /// `clock24` nil follows this Mac.
    public init(_ d: MacDay, now: @escaping @Sendable () -> Date = { Date() }, calendar: Calendar = .current, clock24: Bool? = nil, changed: @escaping @Sendable (DaySwitch) -> Void = { _ in }) {
        day = d; self.now = now; cal = calendar; self.clock24 = clock24; self.changed = changed
    }

    public func answer(_ r: Request) async -> LocalAnswer? {
        if case .chat = r.origin { return nil }
        guard day.calendar != .off || day.mail, let (ask, l) = DayWords.read(r.text, now: now(), calendar: cal) else { return nil }
        if ask == .mail { return day.mail ? await mail(l) : nil }
        if case .add = ask {
            // Something may be written only when the user asks for it right now.
            if case .routine = r.origin { return nil }
        }
        switch day.calendar {
        case .off: return nil
        case .unset:
            guard day.store.access != .absent else { return nil }
            let ok = await day.switchOnCalendar(); changed(day.calendar)
            if !ok { return noAccess(l) }
        case .on: if day.store.access == .unknown { _ = await day.switchOnCalendar(); changed(day.calendar) }
        }
        guard day.calendar == .on, day.store.access == .granted else { return noAccess(l) }
        guard !Task.isCancelled else { return nil }
        switch ask {
        case .agenda(let span, let part): return await agenda(span, part, Say(l, cal, clock24, now()))
        case .next: return await next(Say(l, cal, clock24, now()))
        case .free(let a, let b, let whole): return await free(a, b, whole, Say(l, cal, clock24, now()))
        case .add(let e): return await add(e, Say(l, cal, clock24, now()))
        case .mail: return nil
        }
    }

    /// When the last entry was added, while it can still be taken back. The caller compares it with the last thing the agent did.
    public var lastAdded: Date? { lock.withLock { last.flatMap { now().timeIntervalSince($0.at) < 600 ? $0.at : nil } } }
    /// Takes back the entry that was added last, within ten minutes. Nil when there is none.
    public var canUndo: Bool { lastAdded != nil }
    public func undoLast(_ l: Language) async -> LocalAnswer? {
        guard lastAdded != nil, let s = lock.withLock({ defer { last = nil }; return last }) else { return nil }
        let w = Say(l, cal, clock24, now()), n = Self.clean(s.event.title)
        guard day.store.access == .granted else { return noAccess(l) }
        switch await day.store.remove(s) {
        case .removed: return LocalAnswer(w.t("Taken back: \(n), \(w.when(s.event)).", "Annulé : \(n), \(w.when(s.event))."))
        case .gone: return LocalAnswer(w.t("\(n) is no longer in your calendar.", "\(n) n’est plus dans le calendrier."))
        case .changed: return LocalAnswer(w.t("\(n) was changed since, so I left it.", "\(n) a été modifié depuis, je n’y ai pas touché."), ok: false)
        case .failed: lock.withLock { last = s }; return LocalAnswer(w.t("I could not take back \(n). It is still in your calendar.", "Je n’ai pas pu retirer \(n). C’est toujours dans le calendrier."), ok: false)
        }
    }

    // MARK: Answers
    private func noAccess(_ l: Language) -> LocalAnswer {
        LocalAnswer(l == .en ? "I may not read your calendar. You can allow it in System Settings, Privacy & Security, Calendars." : "Je n’ai pas accès au calendrier. Cela s’autorise dans Réglages Système, Confidentialité et sécurité, Calendriers.", ok: false)
    }
    private func mail(_ l: Language) async -> LocalAnswer {
        func say(_ e: String, _ f: String, _ ok: Bool = false) -> LocalAnswer { LocalAnswer(l == .en ? e : f, ok: ok) }
        guard day.mailbox.running else { return say("Mail is not open, so I can’t tell.", "Mail n’est pas ouvert, je ne peux pas le savoir.") }
        guard await day.mailbox.access(ask: true) == .granted else { return say("I may not ask Mail. You can allow it in System Settings, Privacy & Security, Automation.", "Je n’ai pas accès à Mail. Cela s’autorise dans Réglages Système, Confidentialité et sécurité, Automatisation.") }
        guard let n = await day.mailbox.unread(), n >= 0 else { return say("Mail did not answer in time.", "Mail n’a pas répondu à temps.") }
        return n == 0 ? say("No unread messages in Mail.", "Aucun message non lu dans Mail.", true) : n == 1 ? say("One unread message in Mail.", "Un message non lu dans Mail.", true) : say("\(n) unread messages in Mail.", "\(n) messages non lus dans Mail.", true)
    }

    private func agenda(_ span: DateInterval, _ part: DayWords.Part?, _ w: Say) async -> LocalAnswer? {
        guard let all = await day.entries(from: span.start, to: span.end)?.map(\.event) else { return noAccess(w.l) }
        let d = w.day(span.start, part), D = w.upper(d)
        guard !all.isEmpty else { return LocalAnswer(w.t("Nothing in your calendar \(d).", "Rien dans le calendrier \(d).")) }
        // Today, what is over matters less than what is still to come.
        let left = all.filter { $0.end > w.now }, some = left.isEmpty || left.count == all.count ? all : left
        let list = some.prefix(3).map { w.line($0) }.joined(separator: ", "), more = some.count - 3
        let count = w.things(all.count) + (some.count < all.count ? w.t(", \(some.count) still to come", ", encore \(some.count) à venir") : left.isEmpty && cal.isDate(span.start, inSameDayAs: w.now) ? w.t(", all done", ", tout est passé") : "")
        let text = "\(D)\(w.t(": ", "\u{A0}: "))\(count). \(w.upper(list))\(more > 0 ? w.t(" and \(more) more", " et \(more) de plus") : "")."
        let rows = all.prefix(40).map { [w.hours($0, in: span), Self.clean($0.title), Self.place($0.place, w.l)] }, places = rows.contains { !$0[2].isEmpty }
        var table: [String: Any] = ["t": "table", "head": [w.t("When", "Quand"), w.t("What", "Quoi")] + (places ? [w.t("Where", "Où")] : []), "rows": rows.map { places ? $0 : Array($0.prefix(2)) }]
        if all.count > 40 { table["note"] = w.t("The first 40 of \(all.count).", "Les 40 premiers sur \(all.count).") }
        let head = w.upper(w.date(span.start))
        return LocalAnswer(text, title: head, blocks: [Self.json(["t": "title", "text": head, "sub": w.upper(count) + "."]), Self.json(table)])
    }

    private func next(_ w: Say) async -> LocalAnswer? {
        guard let to = cal.date(byAdding: .day, value: 14, to: w.now), let all = await day.entries(from: w.now, to: to)?.map(\.event).filter({ !$0.allDay }) else { return noAccess(w.l) }
        let running = all.first { $0.start <= w.now && $0.end > w.now }.map { w.t(" \(Self.clean($0.title)) is on now, until \(w.time($0.end)).", " \(Self.clean($0.title)) est en cours, jusqu’à \(w.time($0.end)).") } ?? ""
        guard let n = all.first(where: { $0.start > w.now }) else { return LocalAnswer(w.t("Nothing else in your calendar for the next 14 days.", "Rien d’autre dans le calendrier pour les 14 prochains jours.") + running) }
        let mins = Int((n.start.timeIntervalSince(w.now) / 60).rounded(.up)), soon = mins <= 90 ? w.t(", in \(mins) \(mins == 1 ? "minute" : "minutes")", ", dans \(mins) \(mins == 1 ? "minute" : "minutes")") : ""
        return LocalAnswer(w.t("Next: ", "Ensuite\u{A0}: ") + "\(Self.clean(n.title)), \(w.day(n.start)) \(w.t("at", "à")) \(w.time(n.start))\(soon)." + running)
    }

    private func free(_ a: Date, _ b: Date?, _ whole: Bool, _ w: Say) async -> LocalAnswer? {
        let start = cal.startOfDay(for: a)
        guard let end = cal.date(byAdding: .day, value: 1, to: start), let all = await day.entries(from: start, to: max(end, b ?? end)) else { return noAccess(w.l) }
        let days = all.filter { $0.event.allDay }.map { Self.clean($0.event.title) }
        let note = days.isEmpty ? "" : w.t(" All day: ", " Toute la journée\u{A0}: ") + days.prefix(2).joined(separator: ", ") + "."
        let timed = all.filter { $0.busy && !$0.event.allDay }.map(\.event), stop = b ?? a.addingTimeInterval(1)
        let hits = timed.filter { $0.start < stop && $0.end > a }
        let when = whole ? w.day(a) : b.map { "\(w.day(a)) \(w.t("from", "de")) \(w.time(a)) \(w.t("to", "à")) \(w.time($0))" } ?? "\(w.day(a)) \(w.t("at", "à")) \(w.time(a))"
        guard hits.isEmpty else {
            let l = hits.prefix(3).map { "\(Self.clean($0.title)), \(w.time($0.start)) \(w.t("to", "à")) \(w.time($0.end))" }.joined(separator: w.t("; ", "\u{A0}; "))
            let more = hits.count > 3 ? w.t(" and \(hits.count - 3) more", " et \(hits.count - 3) de plus") : ""
            return LocalAnswer(w.t("You are not free \(when): ", "Occupé \(when)\u{A0}: ") + l + more + "." + note)
        }
        let after = timed.first { $0.start >= stop }.map { w.t(" Next: ", " Ensuite\u{A0}: ") + "\(Self.clean($0.title)) \(w.t("at", "à")) \(w.time($0.start))." } ?? ""
        return LocalAnswer(w.t("You are free \(when).", "C’est libre \(when).") + (whole ? "" : after) + note)
    }

    private func add(_ e: DayEvent, _ w: Say) async -> LocalAnswer? {
        let n = Self.clean(e.title)
        // Said or heard twice must not be there twice.
        if let there = await day.entries(from: e.start, to: e.end), there.contains(where: { $0.event.title.caseInsensitiveCompare(e.title) == .orderedSame && $0.event.start == e.start }) {
            return LocalAnswer(w.t("\(n) is already in your calendar, \(w.when(e)).", "\(n) est déjà dans le calendrier, \(w.when(e))."))
        }
        guard !Task.isCancelled else { return nil }
        do {
            let s = try await day.store.add(e); lock.withLock { last = SavedEvent(id: s.id, event: s.event, calendar: s.calendar, at: now()) }
            let c = Self.clean(s.calendar)
            return LocalAnswer(w.t("Added: \(n), \(w.when(e)), in the calendar \(c). Nobody was invited.", "Ajouté\u{A0}: \(n), \(w.when(e)), dans le calendrier \(c). Personne n’a été invité."))
        } catch { return LocalAnswer((error as? DayFailure) == .noCalendar ? w.t("There is no default calendar I can write to, so nothing was added.", "Aucun calendrier par défaut où écrire, rien n’a été ajouté.") : w.t("The calendar did not save it, so nothing was added.", "Le calendrier ne l’a pas enregistré, rien n’a été ajouté."), ok: false) }
    }

    // MARK: Words
    /// One line, no control or direction marks, and short.
    static func clean(_ s: String, _ most: Int = 60) -> String {
        let t = String(String.UnicodeScalarView(s.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) ? " " : $0 })).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return t.isEmpty ? "?" : t.count > most ? t.prefix(most - 1).trimmingCharacters(in: .whitespaces) + "…" : t
    }
    static func place(_ s: String, _ l: Language) -> String { s.isEmpty ? "" : s.contains("://") ? (l == .en ? "Online" : "En ligne") : clean(s.split(whereSeparator: \.isNewline).first.map(String.init) ?? "", 48) }
    static func json(_ o: [String: Any]) -> String { (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])).map { String(decoding: $0, as: UTF8.self) } ?? "{}" }
}

/// Days and hours as the user reads them.
private struct Say {
    let l: Language, cal: Calendar, now: Date; private let loc: Locale
    init(_ l: Language, _ c: Calendar, _ h24: Bool?, _ n: Date) {
        self.l = l; cal = c; now = n
        var p = Locale.Components(identifier: l == .en ? "en_US" : "fr_FR")
        p.hourCycle = h24.map { $0 ? .zeroToTwentyThree : .oneToTwelve } ?? Locale.current.hourCycle
        loc = Locale(components: p)
    }
    func t(_ e: String, _ f: String) -> String { l == .en ? e : f }
    func upper(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
    private func style() -> Date.FormatStyle { var s = Date.FormatStyle(locale: loc, calendar: cal, timeZone: cal.timeZone); s.locale = loc; return s }
    func time(_ d: Date) -> String { style().hour().minute().format(d).replacingOccurrences(of: "\u{202F}", with: " ") }
    /// Saturday 26 December
    func date(_ d: Date) -> String {
        let y = cal.component(.year, from: d) == cal.component(.year, from: now) ? "" : " \(cal.component(.year, from: d))"
        return "\(style().weekday(.wide).format(d)) \(cal.component(.day, from: d)) \(style().month(.wide).format(d))\(y)"
    }
    func day(_ d: Date, _ p: DayWords.Part? = nil) -> String {
        let n = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: d)).day ?? 0
        if n == 0, let p { switch p { case .morning: return t("this morning", "ce matin"); case .afternoon: return t("this afternoon", "cet après-midi"); case .evening: return t("this evening", "ce soir") } }
        let base = n == 0 ? t("today", "aujourd’hui") : n == 1 ? t("tomorrow", "demain") : t("on ", "") + date(d)
        guard let p else { return base }
        return base + " " + t(p.rawValue, p == .morning ? "matin" : p == .afternoon ? "après-midi" : "soir")
    }
    /// The whole truth about one entry: the day with its date, the start and the end.
    func when(_ e: DayEvent) -> String {
        let n = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: e.start)).day ?? 0
        let d = (n == 0 ? t("today, ", "aujourd’hui, ") : n == 1 ? t("tomorrow, ", "demain, ") : "") + date(e.start)
        if e.allDay { return d + t(", all day", ", toute la journée") }
        return d + t(", \(time(e.start)) to \(time(e.end))", ", de \(time(e.start)) à \(time(e.end))")
    }
    func things(_ n: Int) -> String { n == 1 ? t("one entry", "une entrée") : t("\(n) entries", "\(n) entrées") }
    func line(_ e: DayEvent) -> String { let n = DaySkill.clean(e.title); return e.allDay ? n + t(" all day", " toute la journée") : t("\(n) at \(time(e.start))", "\(n) à \(time(e.start))") }
    func hours(_ e: DayEvent, in s: DateInterval) -> String {
        if e.allDay || (e.start <= s.start && e.end >= s.end) { return t("All day", "Toute la journée") }
        if e.start < s.start { return t("Until ", "Jusqu’à ") + time(e.end) }
        if e.end > s.end { return t("From ", "Dès ") + time(e.start) }
        return e.end == e.start ? time(e.start) : time(e.start) + t(" to ", " à ") + time(e.end)
    }
}

// MARK: The real calendar

public final class EventKitCalendar: CalendarStore, @unchecked Sendable {
    private let queue = DispatchQueue(label: "glide.calendar", qos: .userInitiated)
    private lazy var store = EKEventStore()                       // queue only, and only once it may be used
    public init() {}
    private func run<T: Sendable>(_ f: @escaping @Sendable () -> T) async -> T { await withCheckedContinuation { c in queue.async { c.resume(returning: f()) } } }

    /// Without the line in Info.plist macOS cannot show its question, so it is not asked.
    private static let mayAsk = Bundle.main.object(forInfoDictionaryKey: "NSCalendarsFullAccessUsageDescription") != nil
    public var access: DayAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: Self.mayAsk ? .unknown : .absent
        default: .refused                                         // writing alone is not enough to read
        }
    }
    public func ask() async -> Bool {
        guard access == .unknown else { return access == .granted }
        let s: EKEventStore = await withCheckedContinuation { c in queue.async { c.resume(returning: self.store) } }
        let ok = (try? await s.requestFullAccessToEvents()) ?? false
        await run { self.store.reset() }                          // it was empty until now
        return ok
    }
    public func entries(from: Date, to: Date) async -> [CalendarEntry] {
        await run {
            self.store.events(matching: self.store.predicateForEvents(withStart: from, end: to, calendars: nil)).compactMap { e in
                guard e.status != .canceled, e.attendees?.first(where: \.isCurrentUser)?.participantStatus != .declined, let a = e.startDate, let b = e.endDate else { return nil }
                return CalendarEntry(DayEvent(title: e.title ?? "", start: a, end: b, allDay: e.isAllDay, place: e.location ?? ""), busy: e.availability != .free)
            }
        }
    }
    public func add(_ d: DayEvent) async throws -> SavedEvent {
        try await run { () -> Result<SavedEvent, DayFailure> in
            guard let c = self.store.defaultCalendarForNewEvents, c.allowsContentModifications else { return .failure(.noCalendar) }
            let e = EKEvent(eventStore: self.store); e.calendar = c; e.title = d.title; e.startDate = d.start; e.isAllDay = d.allDay
            e.endDate = d.allDay ? d.end.addingTimeInterval(-1) : d.end   // an entry for the whole day ends on its own day
            do { try self.store.save(e, span: .thisEvent) } catch { return .failure(.notSaved) }
            guard let id = e.eventIdentifier else { return .failure(.notSaved) }
            return .success(SavedEvent(id: id, event: d, calendar: c.title, at: Date()))
        }.get()
    }
    public func remove(_ s: SavedEvent) async -> Removal {
        await run {
            // After a sync the id may be another one. Then only a single entry made since, with the same name and time, can be ours.
            var e = self.store.event(withIdentifier: s.id)
            if e == nil {
                let same = self.store.events(matching: self.store.predicateForEvents(withStart: s.event.start, end: s.event.end, calendars: nil)).filter { $0.title == s.event.title && $0.startDate == s.event.start && ($0.creationDate ?? .distantPast) >= s.at.addingTimeInterval(-5) }
                e = same.count == 1 ? same[0] : nil
            }
            guard let e else { return .gone }
            // Guests would be told about it, so an entry that got some is left alone.
            guard e.title == s.event.title, e.startDate == s.event.start, !e.hasAttendees, !e.hasRecurrenceRules else { return .changed }
            return (try? self.store.remove(e, span: .thisEvent)) == nil ? .failed : .removed
        }
    }
}

// MARK: The real Mail

public final class AppleMail: MailCounter, @unchecked Sendable {
    private let queue = DispatchQueue(label: "glide.mail", qos: .userInitiated)
    private let mayAsk: Bool
    public init() { mayAsk = Bundle.main.object(forInfoDictionaryKey: "NSAppleEventsUsageDescription") != nil }
    init(mayAsk: Bool) { self.mayAsk = mayAsk }
    private static let get = (AEEventClass(kAECoreSuite), AEEventID(kAEGetData))
    private var app: NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.mail").first { !$0.isTerminated && $0.isFinishedLaunching } }
    public var running: Bool { app != nil }
    private func run<T: Sendable>(_ f: @escaping @Sendable () -> T) async -> T { await withCheckedContinuation { c in queue.async { c.resume(returning: f()) } } }

    public func access(ask: Bool) async -> DayAccess {
        guard mayAsk else { return .absent }
        guard let p = app?.processIdentifier else { return .unknown }
        return await run {
            // By process and not by name, so that Mail is never started.
            let to = NSAppleEventDescriptor(processIdentifier: p)
            guard let d = to.aeDesc else { return .unknown }
            switch AEDeterminePermissionToAutomateTarget(d, Self.get.0, Self.get.1, ask) {
            case noErr: return .granted
            case OSStatus(errAEEventWouldRequireUserConsent), OSStatus(procNotFound): return .unknown
            default: return .refused
            }
        }
    }
    public func unread() async -> Int? {
        guard mayAsk, let p = app?.processIdentifier else { return nil }
        return await run { Self.unread(from: NSAppleEventDescriptor(processIdentifier: p)) }
    }

    /// `unread count of inbox`, from the dictionary of Mail itself. Get, one whole number, and nothing else can come back.
    static func question(to target: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        func property(_ code: String, of c: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
            let r = NSAppleEventDescriptor.record()
            r.setDescriptor(NSAppleEventDescriptor(typeCode: DescType(cProperty)), forKeyword: AEKeyword(keyAEDesiredClass))
            r.setDescriptor(NSAppleEventDescriptor(enumCode: OSType(formPropertyID)), forKeyword: AEKeyword(keyAEKeyForm))
            r.setDescriptor(NSAppleEventDescriptor(typeCode: NSHFSTypeCodeFromFileType("'\(code)'")), forKeyword: AEKeyword(keyAEKeyData))
            r.setDescriptor(c, forKeyword: AEKeyword(keyAEContainer))
            return r.coerce(toDescriptorType: DescType(typeObjectSpecifier))
        }
        guard let count = property("inmb", of: .null()).flatMap({ property("mbuc", of: $0) }) else { return nil }
        let e = NSAppleEventDescriptor(eventClass: get.0, eventID: get.1, targetDescriptor: target, returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        e.setParam(count, forKeyword: AEKeyword(keyDirectObject)); return e
    }
    static func unread(from target: NSAppleEventDescriptor, limit: TimeInterval = 1) -> Int? {
        let quiet = NSAppleEventDescriptor.SendOptions(rawValue: UInt(kAEDoNotPromptForUserConsent))
        guard let r = try? question(to: target)?.sendEvent(options: [.waitForReply, .neverInteract, quiet], timeout: limit),
              r.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber)).map({ $0.int32Value == 0 }) ?? true,
              let v = r.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)), [typeSInt32, typeSInt64, typeSInt16, typeUInt32].map({ DescType($0) }).contains(v.descriptorType) else { return nil }
        return Int(v.int32Value)
    }
}
