import Foundation
import GlideKit

/// Everything a quick command can read or change on this Mac. Tests use a stand in, so no test ever changes the volume, plays music or locks the screen.
public protocol MacTouch: AnyObject, Sendable {
    /// 0 to 1. Nil when the output has no volume of its own, as with many screens.
    func volume() -> (level: Double, muted: Bool)?
    func setVolume(_ level: Double) -> Bool
    func setMuted(_ on: Bool) -> Bool
    /// Another app is making sound, or is listening. Nil: unknown.
    func isPlaying() -> Bool?
    func isListening() -> Bool?
    func press(_ key: MediaKey) async -> Bool
    func lock() async -> Bool
    func battery() -> Battery?
    /// Bytes on the startup disk that can be used.
    func freeSpace() -> Int64?
    func openAppearance() async -> Bool
}
public struct Battery: Sendable, Equatable {
    public let percent: Int, charging: Bool, plugged: Bool, minutes: Int?
    public init(percent: Int, charging: Bool, plugged: Bool, minutes: Int? = nil) { self.percent = percent; self.charging = charging; self.plugged = plugged; self.minutes = minutes }
}

/// Short commands done at once, with no AI. What it is not certain of is nil and goes to the agent.
public final class QuickSkill: UndoableSkill, @unchecked Sendable {
    private let mac: MacTouch, sum: @Sendable (String, Language) -> String?, maySettings: @Sendable () -> Bool, now: @Sendable () -> Date, zone: TimeZone, halfDay: Bool
    private let lock = NSLock()
    private var before: (level: Double, muted: Bool, at: Date)?, pausedByUs = false

    /// `sum` works out plain sums. `maySettings` is false while the user's rules for System Settings are anything but allow: the agent and its gate then take that request.
    public init(mac: MacTouch = RealMac(), sum: @escaping @Sendable (String, Language) -> String? = { _, _ in nil }, maySettings: @escaping @Sendable () -> Bool = { true },
                now: @escaping @Sendable () -> Date = { Date() }, zone: TimeZone = .current, twelveHours: Bool? = nil) {
        self.mac = mac; self.sum = sum; self.maySettings = maySettings; self.now = now; self.zone = zone
        halfDay = twelveHours ?? DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current)?.contains("a") ?? false
        _ = QuickWords.phrases.count      // made now, not at the first request
    }

    /// The first question to the sound system takes a tenth of a second, so it is asked at start. Reads only. Not on the main thread.
    public func warm() { _ = mac.volume(); _ = mac.isPlaying(); _ = mac.isListening() }

    /// True when these words ask for something here. Touches nothing.
    public func knows(_ text: String, language: Language) -> Bool { QuickWords.read(text, language) != nil || sums(text, language) != nil }

    public func answer(_ request: Request) async -> LocalAnswer? {
        if case .chat = request.origin { return nil }
        guard let (ask, l) = QuickWords.read(request.text, request.language) else {
            if let (s, l) = sums(request.text, request.language) { return LocalAnswer(s, spoken: s.replacingOccurrences(of: " = ", with: l == .fr ? " égale " : " equals ")) }
            lock.withLock { before = nil; pausedByUs = false }      // the agent acts next, so an undo belongs to it from here on
            return nil
        }
        return await act(ask, l)
    }

    // MARK: Undo
    public var canUndo: Bool { lock.withLock { before.map { now().timeIntervalSince($0.at) < 300 } ?? false } }
    /// Puts the volume back to what it was before the last change. Nil when there is nothing of ours to undo.
    public func undoLast(_ l: Language) async -> LocalAnswer? { undo(l) }
    public func undo(_ l: Language) -> LocalAnswer? {
        guard canUndo, let b = lock.withLock({ () -> (level: Double, muted: Bool, at: Date)? in defer { before = nil }; return before }) else { return nil }
        guard mac.setVolume(b.level), mac.setMuted(b.muted) else { return stuck(l) }
        return LocalAnswer(b.muted ? l == .fr ? "Son de nouveau coupé" : "Muted again" : l == .fr ? "Volume remis à \(Self.percent(b.level)) %" : "Volume back to \(Self.percent(b.level))%")
    }

    // MARK: Doing it
    private func act(_ ask: QuickAsk, _ l: Language) async -> LocalAnswer? {
        let fr = l == .fr
        switch ask {
        case .time: let t = clock(zone, l); return LocalAnswer(fr ? "Il est \(t)" : "It’s \(t)")
        case .timeIn(let id, let place):
            guard let z = TimeZone(identifier: id) else { return nil }
            let t = clock(z, l), day = Self.day(now(), z) == Self.day(now(), zone) ? "" : date(now(), z, l, year: false)
            return LocalAnswer((fr ? "Il est \(t) à \(place)" : "It’s \(t) in \(place)") + (day.isEmpty ? "" : ", \(day)"))
        case .date(let n):
            var c = Calendar(identifier: .gregorian); c.timeZone = zone
            guard let d = c.date(byAdding: .day, value: n, to: now()) else { return nil }
            let s = date(d, zone, l, year: true)
            return LocalAnswer(fr ? (n == 0 ? "Nous sommes le " : n > 0 ? "Demain, le " : "Hier, le ") + s : (n == 0 ? "It’s " : n > 0 ? "Tomorrow is " : "Yesterday was ") + s)
        case .battery: return battery(l)
        case .disk:
            guard let b = mac.freeSpace() else { return LocalAnswer(fr ? "Je n’arrive pas à lire l’espace disque" : "I can’t read the free space", ok: false) }
            let g = Double(b) / 1e9, n = g.formatted(.number.precision(.fractionLength(0...(g < 10 ? 1 : 0))).locale(Self.locale(l)))
            return LocalAnswer(fr ? "\(n) Go libres sur ce Mac" : "\(n) GB free on this Mac")
        case .volume:
            guard let v = mac.volume() else { return stuck(l) }
            return LocalAnswer(v.muted ? fr ? "Le son est coupé" : "The sound is off" : fr ? "Volume à \(Self.percent(v.level)) %" : "Volume at \(Self.percent(v.level))%")
        case .volumeTo(let n):
            guard n <= 100 else { return LocalAnswer(fr ? "Le volume va de 0 à 100" : "The volume goes from 0 to 100", ok: false) }
            return set(Double(n) / 100, loud: n > 0, l)
        case .volumeBy(let n):
            guard let v = mac.volume() else { return stuck(l) }
            let next = min(max((v.level * 100).rounded() + Double(n), 0), 100) / 100
            if !v.muted, Self.percent(v.level) == Self.percent(next) { return LocalAnswer(n > 0 ? fr ? "Le volume est déjà au maximum" : "The volume is already at its highest" : fr ? "Le volume est déjà au minimum" : "The volume is already at its lowest") }
            return set(next, loud: n > 0, l)
        case .mute(let on, let bare):
            if bare, mac.isListening() == true { return nil }      // in a call it could mean the microphone
            guard let v = mac.volume() else { return stuck(l) }
            if v.muted == on { return LocalAnswer(on ? fr ? "Le son est déjà coupé" : "The sound is already off" : fr ? "Le son est déjà actif" : "The sound is already on") }
            guard mac.setMuted(on) else { return stuck(l) }
            keep(v)
            return LocalAnswer(on ? fr ? "Son coupé" : "Sound off" : fr ? "Son remis" : "Sound on")
        case .media(let k): return await media(k, l)
        case .lock:
            guard await mac.lock() else { return noKeys(l) }
            return LocalAnswer(fr ? "Je verrouille l’écran" : "Locking the screen")
        case .appearance(let dark):
            guard maySettings() else { return nil }
            guard await mac.openAppearance() else { return LocalAnswer(fr ? "Je n’arrive pas à ouvrir Réglages" : "I can’t open System Settings", ok: false) }
            return LocalAnswer(fr ? "Voici le réglage Apparence. Choisissez \(dark ? "Sombre" : "Clair")." : "Here is Appearance. Choose \(dark ? "Dark" : "Light").")
        case .convert(let c): return c.isPossible ? c.sentence(l) : LocalAnswer(fr ? "Il ne peut pas faire si froid" : "Nothing can be that cold", ok: false)
        case .undo: return undo(l)
        }
    }

    private func set(_ level: Double, loud: Bool, _ l: Language) -> LocalAnswer {
        guard let v = mac.volume(), mac.setVolume(level) else { return stuck(l) }
        keep(v)
        if loud, v.muted, !mac.setMuted(false) { return stuck(l) }
        let n = Self.percent(mac.volume()?.level ?? level)      // what the output really took
        return LocalAnswer(l == .fr ? "Volume à \(n) %" : "Volume at \(n)%")
    }
    private func keep(_ v: (level: Double, muted: Bool)) { lock.withLock { before = (v.level, v.muted, now()) } }

    /// Play and pause are one key, so it is pressed only when it will do what was said.
    private func media(_ k: MediaKey, _ l: Language) async -> LocalAnswer? {
        let fr = l == .fr, on = mac.isPlaying(), paused = lock.withLock { pausedByUs }
        switch k {
        case .play where on != false && !paused, .pause where on == nil: return nil
        case .pause where on == false, .next where on == false && !paused, .previous where on == false && !paused:
            return LocalAnswer(fr ? "Rien ne joue en ce moment" : "Nothing is playing right now", ok: false)
        default: break
        }
        guard await mac.press(k) else { return noKeys(l) }
        lock.withLock { if k != .next && k != .previous { pausedByUs = k == .pause } }
        switch k {      // the key was pressed. What the player makes of it is not known
        case .play: return LocalAnswer(fr ? "J’ai appuyé sur lecture" : "I pressed play")
        case .pause: return LocalAnswer(fr ? "J’ai appuyé sur pause" : "I pressed pause")
        case .next: return LocalAnswer(fr ? "Je passe au morceau suivant" : "Skipping to the next track")
        case .previous: return LocalAnswer(fr ? "Je reviens au morceau précédent" : "Going back a track")
        }
    }
    private func battery(_ l: Language) -> LocalAnswer {
        let fr = l == .fr
        guard let b = mac.battery() else { return LocalAnswer(fr ? "Ce Mac n’a pas de batterie" : "This Mac has no battery") }
        let left = b.minutes.flatMap { $0 > 0 ? $0 >= 60 ? "\($0 / 60) h" + ($0 % 60 > 0 ? " \($0 % 60) min" : "") : "\($0) min" : nil }
        let state = b.charging ? (fr ? "en charge" : "charging") + (left.map { fr ? ", pleine dans \($0)" : ", full in \($0)" } ?? "") : b.plugged ? (fr ? "branchée" : "plugged in") : left.map { fr ? "encore \($0)" : "\($0) left" } ?? ""
        return LocalAnswer((fr ? "Batterie à \(b.percent) %" : "Battery at \(b.percent)%") + (state.isEmpty ? "" : ", " + state))
    }
    private func stuck(_ l: Language) -> LocalAnswer { LocalAnswer(l == .fr ? "Je ne peux pas régler le volume de cette sortie audio" : "I can’t change the volume of this sound output", ok: false) }
    private func noKeys(_ l: Language) -> LocalAnswer { LocalAnswer(l == .fr ? "Il me faut l’autorisation Accessibilité pour ça" : "I need the Accessibility permission for that", ok: false) }

    // MARK: Sums
    private static let signs = ["+", "×", "*", "÷", "/", "−", "-", "%", "plus", "minus", "moins", "times", "fois", "divi", "multipl", "percent", "per cent", "pourcent", "pour cent", "x"]
    private func sums(_ text: String, _ l: Language) -> (String, Language)? {
        // "... in Calculator": the answer comes at once all the same, and the app fills in the sum behind it.
        let text = CalculatorWords.cut(text); guard text.utf8.count <= 160 else { return nil }
        let t = text.lowercased()
        guard Self.signs.contains(where: { t.contains($0) }), Numbers.isSum(text) else { return nil }
        let french = ["fois", "moins", "divisé", "divise", "multiplié", "pour cent", "pourcent", "combien", "calcule ", "ça fait", "% de"].contains { t.contains($0) } ? Language.fr : l
        // "9/11" and "24/7" are not always divisions.
        if let r = t.range(of: "\\d+/\\d+", options: .regularExpression) { let n = t[r].split(separator: "/").compactMap { Int($0) }; if n.count < 2 || n[1] == 0 || n[0] % n[1] != 0 { return nil } }
        return sum(Numbers.inDigits(text, french), french).map { ($0, french) }
    }

    // MARK: Words
    private static func locale(_ l: Language) -> Locale { Locale(identifier: l == .fr ? "fr_FR" : "en_US") }
    private static func percent(_ v: Double) -> Int { Int((v * 100).rounded()) }
    private static func day(_ d: Date, _ z: TimeZone) -> DateComponents { var c = Calendar(identifier: .gregorian); c.timeZone = z; return c.dateComponents([.year, .month, .day], from: d) }
    private func clock(_ z: TimeZone, _ l: Language) -> String {
        var c = Calendar(identifier: .gregorian); c.timeZone = z
        let p = c.dateComponents([.hour, .minute], from: now()), h = p.hour ?? 0, m = String(format: "%02d", p.minute ?? 0)
        if l == .fr { return "\(h) h \(m)" }
        return halfDay ? "\((h + 11) % 12 + 1):\(m) \(h < 12 ? "AM" : "PM")" : "\(String(format: "%02d", h)):\(m)"
    }
    private static let days = [Language.en: ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"], .fr: ["dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"]]
    private static let months = [Language.en: ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"],
                                 .fr: ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"]]
    private func date(_ d: Date, _ z: TimeZone, _ l: Language, year: Bool) -> String {
        var c = Calendar(identifier: .gregorian); c.timeZone = z
        let p = c.dateComponents([.weekday, .day, .month, .year], from: d), n = p.day ?? 1
        return "\(Self.days[l]![(p.weekday ?? 1) - 1]) \(l == .fr && n == 1 ? "1er" : "\(n)") \(Self.months[l]![(p.month ?? 1) - 1])" + (year ? " \(p.year ?? 0)" : "")
    }
}
