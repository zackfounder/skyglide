import AppKit
import GlideKit

public enum TimerKind: String, Codable, Sendable { case timer, alarm, reminder }

/// Something that will ring. A reminder's name is a note to read, never something to do.
public struct TimerItem: Codable, Sendable, Equatable, Identifiable {
    /// The time on the clock the user said. It stays 7:00 when the Mac travels to another time zone.
    public struct Wall: Codable, Sendable, Equatable { let year, month, day, hour, minute: Int }
    public let id: UUID, kind: TimerKind, name: String, language: Language
    public internal(set) var due: Date
    /// The whole length of a timer. Zero for a time of day.
    public internal(set) var seconds: Double
    /// What was left when it was paused. Nil while it runs.
    public internal(set) var left: Double?
    var wall: Wall?
    init(kind: TimerKind, name: String = "", language: Language = .en, due: Date, seconds: Double = 0, wall: Wall? = nil) {
        id = UUID(); self.kind = kind; self.name = name; self.language = language; self.due = due; self.seconds = seconds; self.wall = wall
    }
    public func remaining(_ now: Date) -> Double { max(0, left ?? due.timeIntervalSince(now)) }
}

/// One that is due now. `late` is how many seconds it should have rung before, for example because the Mac slept.
public struct TimerFired: Sendable, Equatable {
    public let item: TimerItem, late: Double, title: String, detail: String
    public var language: Language { item.language }
    public var kind: TimerKind { item.kind }
}

/// Makes the sound. Called on one queue, one call at a time.
public protocol TimerRinging: AnyObject, Sendable {
    /// `forAWhile` repeats gently for up to a minute, otherwise it is heard once.
    func ring(forAWhile: Bool); func hush()
}

/// Keeps the timers, writes them down and lets them ring. Safe to call from any thread.
public final class TimerCenter: @unchecked Sendable {
    public static let ringSeconds = 60.0, recently = 1800.0, most = 100
    public static var defaultFile: URL { Edition.current.data.appendingPathComponent("timers.json") }
    /// Both are called on the center's own queue.
    public var onFire: @Sendable (TimerFired) -> Void { get { lock.withLock { fire } } set { lock.withLock { fire = newValue } } }
    /// The list changed, or a sound began or ended.
    public var onChange: @Sendable () -> Void { get { lock.withLock { change } } set { lock.withLock { change = newValue } } }

    private let file: URL, now: @Sendable () -> Date, calendar: @Sendable () -> Calendar, ringer: TimerRinging
    private let lock = NSLock(), queue = DispatchQueue(label: "glide.timers", qos: .userInitiated), disk = DispatchQueue(label: "glide.timers.file", qos: .userInitiated)
    private var all: [TimerItem] = [], rung: [(item: TimerItem, at: Date)] = [], ringing: Set<UUID> = [], round = 0
    private var fire: @Sendable (TimerFired) -> Void = { _ in }, change: @Sendable () -> Void = {}
    private var source: DispatchSourceTimer?, started = false, watching: [(NotificationCenter, NSObjectProtocol)] = []

    public init(file: URL = TimerCenter.defaultFile, ringer: TimerRinging = SoftTone(), now: @escaping @Sendable () -> Date = { Date() }, calendar: @escaping @Sendable () -> Calendar = { Calendar.autoupdatingCurrent }) {
        self.file = file; self.ringer = ringer; self.now = now; self.calendar = calendar
        if let d = try? Data(contentsOf: file) {
            if let r = try? JSONDecoder().decode([TimerItem].self, from: d) { all = r }
            else { try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("damaged-\(Int(Date().timeIntervalSince1970))")) }       // never overwrite what we cannot read
        }
    }
    deinit { source?.cancel(); for (c, o) in watching { c.removeObserver(o) } }

    /// Set `onFire` first: what fell due while Skyglide was closed rings now.
    public func start() {
        lock.withLock {
            guard !started else { return }; started = true
            let again: @Sendable (Notification) -> Void = { [weak self] n in self?.clockMoved(zone: n.name == .NSSystemTimeZoneDidChange) }
            for (c, n) in [(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification), (.default, .NSSystemClockDidChange), (.default, .NSSystemTimeZoneDidChange)] {
                watching.append((c, c.addObserver(forName: n, object: nil, queue: nil, using: again)))
            }
            keepWall(); arm()
        }
        check()
    }
    public func stop() { lock.withLock { started = false; source?.cancel(); source = nil }; hush(); flush() }
    /// Everything is on disk when this returns.
    func flush() { disk.sync {} }

    /// Soonest first, paused ones last.
    public var items: [TimerItem] { lock.withLock { all.sorted { ($0.left == nil ? 0 : 1, $0.due) < ($1.left == nil ? 0 : 1, $1.due) } } }
    public var isRinging: Bool { lock.withLock { !ringing.isEmpty } }
    /// Those that ring now, or rang in the last half hour, newest first.
    var recent: [TimerItem] { let t = now(); return lock.withLock { rung.filter { t.timeIntervalSince($0.at) < Self.recently }.reversed().map(\.item) } }
    public var ringingItems: [TimerItem] { lock.withLock { rung.map(\.item).filter { ringing.contains($0.id) } } }

    // MARK: Changes. False means it works but could not be written down.
    @discardableResult func add(_ new: [TimerItem]) -> Bool { edit { $0 += new } }
    @discardableResult public func cancel(_ ids: Set<UUID>) -> Bool { edit { $0.removeAll { ids.contains($0.id) } } }
    @discardableResult public func pause(_ ids: Set<UUID>) -> Bool {
        let t = now(); return edit { for i in $0.indices where ids.contains($0[i].id) && $0[i].left == nil && $0[i].kind == .timer { $0[i].left = max(1, $0[i].due.timeIntervalSince(t)) } }
    }
    @discardableResult public func resume(_ ids: Set<UUID>) -> Bool {
        let t = now(); return edit { for i in $0.indices where ids.contains($0[i].id) { if let l = $0[i].left { $0[i].due = t.addingTimeInterval(l); $0[i].left = nil } } }
    }
    @discardableResult public func extend(_ id: UUID, by s: Double) -> Bool {
        edit { for i in $0.indices where $0[i].id == id { if let l = $0[i].left { $0[i].left = l + s } else { $0[i].due += s }; $0[i].seconds = max(0, $0[i].seconds + s); $0[i].wall = nil } }
    }
    /// Rings again later. What rang before is quiet from now on.
    @discardableResult func again(_ item: TimerItem, in s: Double) -> Bool {
        hush(); lock.withLock { rung.removeAll { $0.item.id == item.id } }
        return add([TimerItem(kind: item.kind, name: item.name, language: item.language, due: now().addingTimeInterval(s), seconds: item.kind == .timer ? s : 0)])
    }
    private func edit(_ f: (inout [TimerItem]) -> Void) -> Bool {
        let (ok, tell) = lock.withLock { () -> (Bool, @Sendable () -> Void) in f(&all); let ok = save(); arm(); return (ok, change) }
        queue.async(execute: tell); return ok
    }
    /// Written in order on a queue of its own. A busy disk may take longer than an answer should, so only a failure known by then is told.
    private func save(wait: DispatchTimeInterval = .milliseconds(2)) -> Bool {
        guard let d = try? JSONEncoder().encode(all) else { return false }
        let done = DispatchSemaphore(value: 0), ok = Flag(), file = self.file
        disk.async { ok.value = Self.write(d, file); done.signal() }
        return done.wait(timeout: .now() + wait) == .timedOut || ok.value
    }
    private final class Flag: @unchecked Sendable { var value = false }
    /// Readable by this user only, from the first byte on.
    private static func write(_ d: Data, _ file: URL) -> Bool {
        let fm = FileManager.default, folder = file.deletingLastPathComponent(), next = folder.appendingPathComponent(".\(file.lastPathComponent).new")
        func once() -> Bool { fm.createFile(atPath: next.path, contents: d, attributes: [.posixPermissions: 0o600]) && rename(next.path, file.path) == 0 }
        if once() { return true }
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); return once()
    }

    // MARK: Time
    /// A wall clock deadline also counts the time the Mac slept, so it passes at the latest when the Mac wakes.
    private func arm() {
        source?.cancel(); source = nil
        guard started, let first = all.filter({ $0.left == nil }).map(\.due).min() else { return }
        let s = DispatchSource.makeTimerSource(queue: queue), t = max(0, first.timeIntervalSince(now()))
        s.schedule(wallDeadline: .now() + t, leeway: .milliseconds(20)); s.setEventHandler { [weak self] in self?.check() }; s.resume(); source = s
    }
    private func clockMoved(zone: Bool) {
        lock.withLock { if zone { NSTimeZone.resetSystemTimeZone(); keepWall() }; arm() }
        queue.async { [weak self] in self?.check() }
    }
    private func keepWall() {
        let c = calendar()
        for i in all.indices { if let w = all[i].wall, let d = c.date(from: DateComponents(year: w.year, month: w.month, day: w.day, hour: w.hour, minute: w.minute)) { all[i].due = d } }
    }
    /// Lets everything ring that is due. Never the same one twice: it is off the list, and the list written, before anybody hears of it.
    func check() {
        let t = now()
        let (due, fire, change, mine, loud) = lock.withLock { () -> ([TimerFired], @Sendable (TimerFired) -> Void, @Sendable () -> Void, Int, Bool) in
            guard started else { return ([], self.fire, self.change, round, false) }
            let due = all.filter { $0.left == nil && $0.due <= t }.sorted { $0.due < $1.due }
            let loud = rung.contains { ringing.contains($0.item.id) && $0.item.kind == .alarm }
            if !due.isEmpty {
                all.removeAll { i in due.contains { $0.id == i.id } }; _ = save(wait: .seconds(1))
                rung = Array((rung.filter { t.timeIntervalSince($0.at) < Self.recently } + due.map { ($0, t) }).suffix(20)); ringing.formUnion(due.map(\.id)); round += 1
            }
            arm(); let c = calendar()
            return (due.map { TimerText.fired($0, late: t.timeIntervalSince($0.due), now: t, calendar: c) }, self.fire, self.change, round, loud)
        }
        guard !due.isEmpty else { return }
        // A long missed alarm is news, not a reason to ring for a minute. A timer that ends meanwhile never cuts an alarm short.
        let long = loud || due.contains { $0.kind == .alarm && $0.late < 900 }
        queue.async { [weak self, ringer] in
            guard let self, self.lock.withLock({ self.round == mine && !self.ringing.isEmpty }) else { return }
            ringer.ring(forAWhile: long)
        }
        due.forEach(fire); change()
        queue.asyncAfter(deadline: .now() + (long ? Self.ringSeconds : SoftTone.length)) { [weak self] in if self?.lock.withLock({ self?.round == mine }) == true { self?.hush() } }
    }
    /// Escape twice, "stop" and the button all come here. Never waits for the sound hardware. True when something rang.
    @discardableResult public func hush() -> Bool {
        let (was, tell) = lock.withLock { () -> (Bool, @Sendable () -> Void) in defer { ringing = []; round += 1 }; return (!ringing.isEmpty, change) }
        guard was else { return false }
        queue.async { [ringer] in ringer.hush(); tell() }; return true
    }
}

/// Timers, alarms and reminders in plain words. No AI, and nothing leaves the Mac.
public final class TimerSkill: LocalSkill, @unchecked Sendable {
    public let center: TimerCenter
    private let now: @Sendable () -> Date, calendar: @Sendable () -> Calendar
    public init(center: TimerCenter, now: @escaping @Sendable () -> Date = { Date() }, calendar: @escaping @Sendable () -> Calendar = { Calendar.autoupdatingCurrent }) {
        self.center = center; self.now = now; self.calendar = calendar
        DispatchQueue.global(qos: .utility).async { _ = TimerWords.parse("set a timer", language: .en) }       // the word lists are ready before the first request
    }

    public func answer(_ r: Request) async -> LocalAnswer? {
        if case .chat = r.origin { return nil }
        return reply(r.text, language: r.language)
    }
    /// The button on the card. Five minutes more for what rang last.
    public func snooze(language: Language) -> LocalAnswer? { reply("snooze", language: language) }
    func reply(_ text: String, language: Language) -> LocalAnswer? {
        guard let (command, l) = TimerWords.parse(text, language: language) else { return nil }
        let say = TimerText(l: l, now: now(), calendar: calendar()), all = center.items
        switch command {
        case .set(let wishes): return set(wishes, say, all)
        case .hush: return center.hush() ? .init(say.t("Stopped.", "Arrêté.")) : nil
        case .left(let g):
            guard let g else { let run = all.filter { $0.kind == .timer }; return run.isEmpty ? nil : .init(say.left(run)) }
            return choose(g, all, say) { .init(say.left($0)) }
        case .list(let k):
            let some = all.filter { $0.kind == k }
            if some.isEmpty { return k == .reminder ? nil : .init(say.none(k)) }       // the Reminders app may have some
            return .init(say.list(some))
        case .cancel(let g):
            // "Stop the alarm" means the one that rings.
            let loud = pick(g, center.ringingItems); if !loud.isEmpty, !g.all || pick(g, all).isEmpty { center.hush(); return .init(say.t("Stopped.", "Arrêté.")) }
            return choose(g, all, say) { some in noted(center.cancel(Set(some.map(\.id))), say.cancelled(some), say) }
        case .pause(let g): return timers(g, all, say) { some in noted(center.pause(Set(some.map(\.id))), say.paused(some), say) }
        case .resume(let g):
            return timers(g, all, say) { some in
                guard some.contains(where: { $0.left != nil }) else { return .init(say.t("It’s already running.", "Il tourne déjà."), ok: false) }
                return noted(center.resume(Set(some.map(\.id))), say.t("Running again. ", "C’est reparti. ") + say.left(some.map { var i = $0; if let x = i.left { i.due = say.now.addingTimeInterval(x); i.left = nil }; return i }), say)
            }
        case .add(let s, let g):
            let here = g.map { pick($0, all) } ?? all.filter { $0.kind == .timer }
            if here.isEmpty || g == nil && center.isRinging {       // it just rang: more time for the same thing
                guard s > 0, let last = center.recent.first(where: { i in g.map { !pick($0, [i]).isEmpty } ?? (i.kind == .timer || center.isRinging) }) else { return g?.loose ?? true ? nil : .init(say.missing(g!), ok: false) }
                return noted(center.again(last, in: s), say.again(last, s), say)
            }
            guard here.count == 1 else { return .init(say.which(here), ok: false) }
            guard here[0].remaining(say.now) + s > 0 else { return .init(say.t("Less than that is left. ", "Il reste moins que ça. ") + say.left(here), ok: false) }
            var i = here[0]; if let x = i.left { i.left = x + s } else { i.due += s }
            return noted(center.extend(i.id, by: s), i.kind == .timer ? say.left([i]) : say.list([i]), say)
        case .snooze(let s):
            guard let last = center.recent.first else { return nil }
            return noted(center.again(last, in: s ?? 300), say.again(last, s ?? 300), say)
        }
    }

    private func set(_ wishes: [TimerCommand.Wish], _ say: TimerText, _ all: [TimerItem]) -> LocalAnswer? {
        var new: [TimerItem] = [], said: [TimerItem] = []
        for w in wishes {
            switch TimerCommand.date(w.when, kind: w.kind, now: say.now, calendar: say.calendar, language: say.l) {
            case .unclear: return nil
            case .passed(let d): return .init(say.t("\(say.clock(d)) has already passed today.", "\(say.clock(d)), c’est déjà passé aujourd’hui."), ok: false)
            case .at(let d):
                var wall: TimerItem.Wall?, s = 0.0
                if case .at = w.when { let c = say.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: d); wall = .init(year: c.year!, month: c.month!, day: c.day!, hour: c.hour!, minute: c.minute!) }
                else if w.kind == .timer { s = d.timeIntervalSince(say.now) }
                let i = TimerItem(kind: w.kind, name: w.name, language: say.l, due: d, seconds: s, wall: wall)
                said.append(i)
                if wall == nil || !(all + new).contains(where: { $0.kind == i.kind && $0.name == i.name && $0.due == d }) { new.append(i) }        // asked twice, rings once
            }
        }
        guard all.count + new.count <= TimerCenter.most else { return .init(say.t("That’s too many at once. Cancel some first.", "Il y en a trop à la fois. Annulez-en d’abord."), ok: false) }
        return noted(center.add(new), say.set(said), say)
    }
    private func noted(_ ok: Bool, _ text: String, _ say: TimerText) -> LocalAnswer { ok ? .init(text) : .init(text + say.t(" I couldn’t save it, so keep Skyglide open.", " Je n’ai pas pu l’enregistrer, laissez Skyglide ouvert.")) }

    private func pick(_ g: TimerCommand.Target, _ from: [TimerItem]) -> [TimerItem] {
        let c = calendar(), same = from.filter { i in
            guard i.kind == g.kind else { return false }
            if let s = g.span { return i.seconds > 0 && abs(i.seconds - s.total) < 1 }
            if let k = g.clock { let d = c.dateComponents([.hour, .minute], from: i.due); return d.minute == k.minute && (k.exact || k.part == .am || k.part == .morning ? d.hour == k.hour % 24 : [.pm, .afternoon, .evening].contains(k.part) ? d.hour == k.hour % 12 + 12 : d.hour! % 12 == k.hour % 12) }
            return true
        }
        guard !g.name.isEmpty else { return same }
        let exact = same.filter { TimerWords.fold($0.name) == g.name }; if !exact.isEmpty { return exact }
        let want = Set(g.name.split(separator: " ")); return same.filter { want.isSubset(of: Set(TimerWords.fold($0.name).split(separator: " "))) }
    }
    /// One clear match, or all when all were asked for. Otherwise says what there is.
    private func choose(_ g: TimerCommand.Target, _ all: [TimerItem], _ say: TimerText, _ f: ([TimerItem]) -> LocalAnswer) -> LocalAnswer? {
        let some = pick(g, all)
        if some.isEmpty { return g.loose || !all.contains { $0.kind == g.kind } && !g.all && g.name.isEmpty || g.kind == .reminder ? nil : .init(say.missing(g), ok: false) }      // perhaps another app's
        return some.count == 1 || g.all ? f(some) : .init(say.which(some), ok: false)
    }
    private func timers(_ g: TimerCommand.Target, _ all: [TimerItem], _ say: TimerText, _ f: ([TimerItem]) -> LocalAnswer) -> LocalAnswer? { g.kind == .timer ? choose(g, all, say, f) : nil }
}

/// The words of the answers.
struct TimerText {
    let l: Language, now: Date, calendar: Calendar
    func t(_ en: String, _ fr: String) -> String { l == .en ? en : fr }

    /// 5400: "1 hour 30 minutes".
    static func length(_ s: Double, _ l: Language) -> String {
        let n = Int(s.rounded()), parts = [(n / 86_400, "day", "jour"), (n / 3600 % 24, "hour", "heure"), (n / 60 % 60, "minute", "minute"), (n % 60, "second", "seconde")].filter { $0.0 > 0 }
        return parts.isEmpty ? (l == .en ? "0 seconds" : "0 seconde") : parts.map { "\($0.0) \(l == .en ? $0.1 : $0.2)\($0.0 > 1 ? "s" : "")" }.joined(separator: " ")
    }
    func length(_ s: Double) -> String { Self.length(s, l) }
    func clock(_ d: Date) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: d), h = c.hour!, m = String(format: "%02d", c.minute!)
        return l == .en ? "\((h + 11) % 12 + 1):\(m) \(h < 12 ? "AM" : "PM")" : "\(h):\(m)"
    }
    /// "today", "tomorrow", "Monday", "Monday 4 January".
    func day(_ d: Date) -> String {
        let n = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: d)).day!
        if n == 0 { return t("today", "aujourd’hui") }; if n == 1 { return t("tomorrow", "demain") }
        let f = DateFormatter(); f.calendar = calendar; f.timeZone = calendar.timeZone; f.locale = Locale(identifier: l == .en ? "en_GB" : "fr_FR"); f.dateFormat = n < 7 ? "EEEE" : "EEEE d MMMM"
        return f.string(from: d)
    }
    private func at(_ d: Date) -> String { l == .en ? "\(clock(d)) \(calendar.isDate(d, inSameDayAs: now) || day(d) == "tomorrow" ? "" : "on ")\(day(d))" : "\(day(d)) à \(clock(d))" }
    private func upper(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
    private func noun(_ k: TimerKind, _ n: Int = 1) -> String {
        let w = switch k { case .timer: t("timer", "minuteur"); case .alarm: t("alarm", "alarme"); case .reminder: t("reminder", "rappel") }; return n == 1 ? w : w + "s"
    }
    /// "Pasta timer", "Minuteur pâtes".
    private func title(_ i: TimerItem) -> String { i.name.isEmpty ? upper(noun(i.kind)) : i.kind == .timer ? l == .en ? "\(upper(i.name)) timer" : "Minuteur \(i.name)" : upper(i.name) }

    func set(_ s: [TimerItem]) -> String {
        guard s.count == 1, let i = s.first else { return t("Set. ", "C’est noté. ") + s.map { row($0) }.joined(separator: ", ") + "." }
        let wait = i.due.timeIntervalSince(now)
        switch i.kind {
        case .timer: return t("\(title(i)) set for \(length(i.seconds)).", "\(title(i)) lancé pour \(length(i.seconds)).")
        case .alarm:
            let name = i.name.isEmpty ? "" : t(": \(i.name)", "\u{00A0}: \(i.name)")
            return i.wall == nil ? t("Alarm set, it rings in \(length(wait))\(name).", "Alarme réglée, elle sonne dans \(length(wait))\(name).") : t("Alarm set for \(at(i.due))\(name).", "Alarme réglée pour \(at(i.due))\(name).")
        case .reminder:
            let when = i.wall == nil ? t("in \(length(wait))", "dans \(length(wait))") : t("at \(at(i.due))", at(i.due))
            return i.name.isEmpty ? t("I’ll remind you \(when).", "Je vous préviens \(when).") : t("I’ll remind you \(when): \(i.name).", "Je vous le rappelle \(when)\u{00A0}: \(i.name).")
        }
    }
    private func row(_ i: TimerItem) -> String {
        guard i.kind == .timer else { return "\(title(i)) \(l == .en ? "at " : "")\(at(i.due))" }
        return "\(title(i)) \(length(max(1, i.remaining(now).rounded(.up))))\(i.left == nil ? "" : t(" (paused)", " (en pause)"))"
    }
    func list(_ s: [TimerItem]) -> String { s.prefix(6).map(row).joined(separator: ", ") + (s.count > 6 ? t(" and \(s.count - 6) more", " et \(s.count - 6) de plus") : "") + "." }
    func left(_ s: [TimerItem]) -> String {
        guard s.count == 1, let i = s.first else { return list(s) }
        let r = length(max(1, i.remaining(now).rounded(.up))), name = i.name.isEmpty ? "" : t(" for \(i.name)", " pour \(i.name)")
        return t("\(r) left\(i.kind == .timer ? name : "")", "Il reste \(r)\(i.kind == .timer ? name : "")") + (i.left == nil ? "." : t(", paused.", ", en pause."))
    }
    func none(_ k: TimerKind) -> String { k == .alarm ? t("No alarms are set.", "Aucune alarme n’est réglée.") : t("No \(noun(k, 2)) are running.", "Aucun \(noun(k)) en cours.") }
    func missing(_ g: TimerCommand.Target) -> String {
        g.name.isEmpty && g.span == nil && g.clock == nil ? none(g.kind) : g.name.isEmpty ? t("I can’t find that \(noun(g.kind)).", "Je ne trouve pas \(g.kind == .alarm ? "cette alarme" : "ce \(noun(g.kind))").") : t("I can’t find a \(noun(g.kind)) called \(g.name).", "Je ne trouve pas \(g.kind == .alarm ? "d’alarme" : "de \(noun(g.kind))") «\u{00A0}\(g.name)\u{00A0}».")
    }
    func which(_ s: [TimerItem]) -> String { t("Which one? ", s.first?.kind == .alarm ? "Laquelle\u{202F}? " : "Lequel\u{202F}? ") + list(s) }
    func cancelled(_ s: [TimerItem]) -> String {
        guard s.count == 1, let i = s.first else { return l == .en ? "\(s.count) \(noun(s[0].kind, 2)) cancelled." : "\(s.count) \(noun(s[0].kind, 2)) annulé\(s[0].kind == .alarm ? "e" : "")s." }
        return i.kind == .timer || i.name.isEmpty ? t("\(title(i)) cancelled.", "\(title(i)) annulé\(i.kind == .alarm ? "e" : "").") : t("Cancelled: \(i.name).", "Annulé\u{00A0}: \(i.name).")
    }
    func paused(_ s: [TimerItem]) -> String { s.count == 1 ? t("Paused, \(length(max(1, s[0].remaining(now).rounded(.up)))) left.", "En pause, il reste \(length(max(1, s[0].remaining(now).rounded(.up)))).") : t("\(s.count) timers paused.", "\(s.count) minuteurs en pause.") }
    func again(_ i: TimerItem, _ s: Double) -> String { i.kind == .timer ? set([TimerItem(kind: .timer, name: i.name, due: now.addingTimeInterval(s), seconds: s)]) : t("It rings again in \(length(s)).", "Ça sonnera encore dans \(length(s)).") }

    /// What to show when it rings. Honest when it is late.
    static func fired(_ i: TimerItem, late: Double, now: Date, calendar: Calendar) -> TimerFired {
        let s = TimerText(l: i.language, now: now, calendar: calendar), isLate = late >= 60, title: String
        switch i.kind {
        case .timer: title = i.name.isEmpty ? s.t("Time’s up", "C’est terminé") : s.t("\(s.upper(i.name)): time’s up", "\(s.upper(i.name))\u{00A0}: c’est terminé")
        case .alarm: title = !i.name.isEmpty ? s.upper(i.name) : isLate ? s.t("Your \(s.clock(i.due)) alarm", "Votre alarme de \(s.clock(i.due))") : s.t("It’s \(s.clock(i.due))", "Il est \(s.clock(i.due))")
        case .reminder: title = i.name.isEmpty ? s.t("Your reminder", "Votre rappel") : s.upper(i.name)
        }
        let how = length((late / 60).rounded(.down) * 60, i.language)
        return .init(item: i, late: max(0, late), title: title, detail: isLate ? s.t("\(how) late. The Mac was asleep or Skyglide was closed.", "\(how) de retard. Le Mac dormait ou Skyglide était fermé.") : "")
    }
}
