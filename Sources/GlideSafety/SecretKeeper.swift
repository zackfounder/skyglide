import AppKit
import Foundation
import GlideKit

/// Sensitive mode, and the only way from the vault to a field. The model gives a name; everything else is decided here, by the user's own words, the real address and the user's presence.
public final class SecretKeeper: SecretKeeping, @unchecked Sendable {
    public enum Turned: Sendable, Equatable {
        case on
        /// The user said no, did not answer, or stopped.
        case refused
        /// Not by the open microphone, a chat, a routine or a button a model wrote.
        case notYou
        case noEnclave, damaged
        /// A whole vault, but not the newest. The user decides.
        case older
        /// Skyglide's settings do not know this vault. It stays closed.
        case unknown
    }
    public enum Stored: Sendable, Equatable { case saved(String), no(String) }
    /// Without use, it ends after this long.
    public static let idle = 600.0

    private let vault: Vault, fields: SecretFields, presence: Presence, signatures: Signatures, gate: Gate, stop: StopSignal, shield: Shield, clock: @Sendable () -> Double, locked: @Sendable () -> Bool
    private let lock = NSLock()
    private var pass: PresencePass?, used = 0.0, era = 0, list: [SecretItem] = [], hasVault: Bool, wasUsed = false, awaiting: Set<UUID> = [], inVain = false, distrusted: [(id: UUID, words: String)] = [], turning = false, once: Once?, turnedDown: [(id: UUID, why: String)] = [], pages: [(id: UUID, ask: PageAsk)] = [], glanced: (ask: PageAsk, at: Double)?, observers: [(NotificationCenter, NSObjectProtocol)] = [], timer: DispatchSourceTimer?, ears: [(DistributedNotificationCenter, Ear)] = []
    /// A password the user gave for one request. In memory only, and gone with the end of that request or of the mode.
    private struct Once { let id: UUID, value: SecretBytes, both: Bool; var start: (app: AppRef, page: String)?, began = false }
    /// Called on the main queue whenever the mode begins or ends, or the list changes.
    public var onChange: (@Sendable () -> Void)?

    /// `clock`: seconds that also pass while the Mac sleeps. `locked`: asked again whenever a value could be used, in case the notice of a locked screen came late.
    public init(vault: Vault, fields: SecretFields, presence: Presence = SystemPresence(), signatures: Signatures = CodeSignatures(), gate: Gate, stop: StopSignal, shield: Shield = .shared, clock: @escaping @Sendable () -> Double = SecretKeeper.uptime, locked: @escaping @Sendable () -> Bool = SecretKeeper.screenIsLocked) {
        self.vault = vault; self.fields = fields; self.presence = presence; self.signatures = signatures; self.gate = gate; self.stop = stop; self.shield = shield; self.clock = clock; self.locked = locked
        hasVault = vault.exists; settle()
        stop.onStop { [weak self] in self?.end() }      // Escape twice
    }
    deinit { timer?.cancel(); for (c, o) in observers { c.removeObserver(o) }; for (c, e) in ears { c.removeObserver(e) }; pass?.end() }
    /// The screen is locked, or another user is in front.
    public static let screenIsLocked: @Sendable () -> Bool = { guard let d = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }; return d["CGSSessionScreenIsLocked"] as? Bool == true || d[kCGSessionOnConsoleKey as String] as? Bool == false }
    private final class Ear: NSObject { let f: () -> Void; init(_ f: @escaping () -> Void) { self.f = f }; @objc func heard(_ n: Notification) { f() } }
    private static let started = ContinuousClock.now
    public static let uptime: @Sendable () -> Double = { let d = started.duration(to: .now).components; return Double(d.seconds) + Double(d.attoseconds) / 1e18 }

    // MARK: The mode
    /// How much the shield hides. A task that waits for a new key keeps everything hidden until it is over, also when the mode has ended meanwhile, and so do pictures.
    /// Once the mode was on, well known keys stay hidden until Skyglide quits, whatever happens to the vault.
    private func settle() { lock.withLock { let waits = !awaiting.isEmpty; shield.expecting = waits; shield.shapes = pass != nil || waits ? .any : hasVault || wasUsed ? .known : .off } }
    public func over(_ requests: Set<UUID>) { wipe(requests); over(requests, saved: false) }
    /// Without a saved key, what the page shows may still be one. The places looked at meanwhile stay hidden after the task.
    private func over(_ requests: Set<UUID>, saved: Bool) {
        let (some, vain) = lock.withLock { () -> (Bool, Bool) in
            let n = awaiting.count; awaiting.subtract(requests); guard awaiting.count != n else { return (false, false) }
            if !saved { inVain = true }; guard awaiting.isEmpty else { return (true, false) }
            defer { inVain = false }; return (true, inVain)
        }
        if vain { shield.stayWary() }; if some { settle() }
    }
    public var isOn: Bool { live() != nil }
    /// Seconds until it ends by itself.
    public var left: Double { lock.withLock { pass == nil ? 0 : max(0, Self.idle - (clock() - used)) } }
    public var items: [SecretItem] { live() == nil ? [] : lock.withLock { list } }
    public var exists: Bool { lock.withLock { hasVault } }
    public var isMissing: Bool { vault.isMissing }
    public var canStore: Bool { vault.canStore }

    /// The pass, when the mode is on and its time has not run out.
    private func live() -> (pass: PresencePass, era: Int)? {
        let (p, e, over) = lock.withLock { (pass, era, pass != nil && clock() - used >= Self.idle) }
        if p != nil, over || locked() { end(); return nil }
        return p.map { ($0, e) }
    }
    /// Never brings back a time that has already run out.
    private func touch() { lock.withLock { if pass != nil, clock() - used < Self.idle { used = clock() } } }
    /// Words of a button that a model wrote. They came as typed, but they are not the user's: not now, and not as the earlier words of a request that goes on with them.
    public func distrust(_ r: Request) { lock.withLock { if distrusted.count > 100 { distrusted.removeFirst() }; distrusted.append((r.id, Fold(r.text).text)) } }
    public func distrusts(_ r: Request) -> Bool { lock.withLock { distrusted.contains { $0.id == r.id } } }
    /// The request with only the user's own words in it, or nil. An earlier sentence that holds the words of a button or of a routine, also with more added while the task ran, does not count.
    private func own(_ r: Request) -> Request? {
        let d = lock.withLock { distrusted }; guard SecretRules.isOwn(r), !d.contains(where: { $0.id == r.id }) else { return nil }
        var o = r; let not = d.map(\.words) + r.borrowed.map { Fold($0).text }; if !not.isEmpty { o.before = r.before.filter { b in let t = " " + Fold(b).text + " "; return !not.contains { !$0.isEmpty && t.contains(" " + $0 + " ") } } }; return o
    }
    private func isOwn(_ r: Request) -> Bool { own(r) != nil }
    /// Asks the system's question. Stop, a locked screen or sleep while it was open means no, whatever the finger said.
    private func ask(_ why: String) async -> PresencePass? {
        let start = lock.withLock { era }
        guard let p = await presence.ask(why) else { return nil }
        guard lock.withLock({ era == start }), !locked() else { p.end(); return nil }
        return p
    }
    /// A value is on the screen in Skyglide's own window, so no picture of anything is taken.
    public func showing(_ on: Bool) { shield.showing = on }
    public func keepsBack(_ said: String) -> Bool { SensitiveSkill.wish(said) != nil || OneTime.mayHold(said) }
    /// For words that are said to the end, such as those the sorter of the open microphone gets: a plain "sunflower" is no start of a password there.
    public func mayBeSecret(_ said: String, question: String) -> Bool { keepsBack(said) || OneTime.mayHold(said, question: question) || OneTime.mayBecomeOne(said, more: false) }
    public func keepsBack(_ said: String, question: String) -> Bool { keepsBack(said) || OneTime.mayHold(said, question: question) || waits(said) }
    /// Words such as "type sunflower" wait only until the page in front was looked at and asks for no password.
    private func waits(_ said: String) -> Bool {
        let ask = lock.withLock { glanced.flatMap { clock() - $0.at < Self.glanceLasts ? $0.ask : nil } }
        return OneTime.mayBecomeOne(said, page: ask) || OneTime.needsLook(said) && (ask.map { OneTime.read(said, page: $0) != nil } ?? true)
    }
    private static let glanceLasts = 4.0
    public func glance(_ said: String, in front: @Sendable () async -> AppRef?) async -> Bool {
        guard Handed.now == nil, OneTime.needsLook(said) || OneTime.mayLand(said), lock.withLock({ glanced.map { clock() - $0.at > 1 } ?? true }) else { return false }
        let ask = await asks(front); lock.withLock { glanced = (ask, clock()) }; return true
    }
    private func asks(_ front: @Sendable () async -> AppRef?) async -> PageAsk { guard let app = await front() else { return .unknown }; return await fields.asks(in: app) }
    public func ended(_ request: UUID) { shield.dropLate(request); lock.withLock { pages.removeAll { $0.id == request } } }

    /// `request`: nil from the menu or Skyglide's own window, where the user clicked.
    public func turnOn(_ request: Request? = nil, language: Language, acceptOlder: Bool = false) async -> Turned {
        if let request, !isOwn(request) { return .notYou }
        if isOn { touch(); return .on }
        guard vault.canStore else { return .noEnclave }
        guard lock.withLock({ if turning { return false }; turning = true; return true }) else { return .refused }
        defer { lock.withLock { turning = false } }
        let start = lock.withLock { era }
        // A vault that cannot be opened is no reason to ask for a finger.
        do { try vault.check(acceptOlder: acceptOlder) } catch { return Self.turned(error) }
        guard let p = await ask(pick(language, "switch on sensitive mode", "activer le mode sensible")) else { return .refused }
        do {
            if acceptOlder { try vault.acceptOlder(p) }
            let found = try vault.items(p); try vault.each(p, shield.learn)
            guard lock.withLock({ if era != start { return false }; pass = p; wasUsed = true; used = clock(); list = found; hasVault = hasVault || !found.isEmpty; return true }) else { p.end(); return .refused }
        } catch { p.end(); return Self.turned(error) }
        settle(); tick(); tell(); return .on
    }
    private static func turned(_ e: Error) -> Turned { switch e as? VaultError { case .older: .older; case .unknown: .unknown; case .locked: .refused; default: .damaged } }
    public func end() {
        wipe()
        let was: PresencePass? = lock.withLock { era += 1; defer { pass = nil; list = [] }; timer?.cancel(); timer = nil; return pass }
        settle()
        guard let was else { return }
        was.end(); tell()
    }
    private func tell() { let f = onChange; DispatchQueue.main.async { f?() } }
    private func tick() {
        let t = DispatchSource.makeTimerSource(queue: .global(qos: .utility)); t.schedule(deadline: .now() + 5, repeating: 5, leeway: .seconds(1))
        t.setEventHandler { [weak self] in _ = self?.live() }
        lock.withLock { timer?.cancel(); timer = t }; t.resume()
    }
    /// Ends the mode when the screen locks or sleeps, the Mac sleeps, or another user comes.
    public func watch(workspace: NotificationCenter = NSWorkspace.shared.notificationCenter, system: NotificationCenter = DistributedNotificationCenter.default(), app: NotificationCenter = .default) {
        let names: [(NotificationCenter, Notification.Name)] = [
            (workspace, NSWorkspace.willSleepNotification), (workspace, NSWorkspace.screensDidSleepNotification), (workspace, NSWorkspace.sessionDidResignActiveNotification), (workspace, NSWorkspace.willPowerOffNotification),
            (system, .init("com.apple.screenIsLocked")), (system, .init("com.apple.screensaver.didstart")), (app, NSApplication.willTerminateNotification)]
        // Without this a menu bar app, which is hardly ever in front, could hear of a locked screen only later.
        let ear = Ear { [weak self] in self?.end() }
        for (c, n) in names { if let d = c as? DistributedNotificationCenter { d.addObserver(ear, selector: #selector(Ear.heard), name: n, object: nil, suspensionBehavior: .deliverImmediately); lock.withLock { ears.append((d, ear)) } } }
        let new = names.filter { !($0.0 is DistributedNotificationCenter) }.map { c, n in (c, c.addObserver(forName: n, object: nil, queue: nil) { [weak self] _ in self?.end() }) }
        lock.withLock { observers += new }
    }

    // MARK: For Skyglide's own window, always with a fresh question
    public func store(name raw: String, kind: SecretKind, places typed: [String], value: SecretBytes, language l: Language) async -> Stored {
        let name = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard vault.canStore else { return .no(Self.noEnclave(l)) }
        if let r = SecretRules.refusal(name: name, value: value, l) { return .no(r) }
        var places: [SecretPlace] = []
        for t in typed.map({ $0.trimmingCharacters(in: .whitespaces) }) where !t.isEmpty {
            guard let p = SecretPlace(address: t), case .host(let h) = p else { return .no(pick(l, "Give the exact address of the site, such as vercel.com. It has to use https.", "Donnez l’adresse exacte du site, comme vercel.com. Elle doit utiliser https.")) }
            if gate.policy.blocksHost(h) { return .no(pick(l, "\(h) is a bank or a password manager. I stay out of those.", "\(h) est une banque ou un gestionnaire de mots de passe. Je n’y touche pas.")) }
            if !places.contains(p) { places.append(p) }
        }
        do { try vault.check() } catch { return .no(Self.say(error, l)) }
        let at = places.map(\.name).joined(separator: ", ")
        guard let p = await ask(at.isEmpty ? pick(l, "save “\(name)”", "enregistrer « \(name) »") : pick(l, "save “\(name)” for \(at)", "enregistrer « \(name) » pour \(at)")) else { return .no(pick(l, "Nothing was saved.", "Rien n’a été enregistré.")) }
        defer { p.end() }
        return keep(name, kind, places, value, p, l)
    }
    private func keep(_ name: String, _ kind: SecretKind, _ places: [SecretPlace], _ value: SecretBytes, _ p: PresencePass, _ l: Language) -> Stored {
        shield.learn(value)      // before it exists anywhere else
        do { let i = try vault.add(name, kind: kind, places: places, value: value, p); lock.withLock { hasVault = true; wasUsed = true; if pass != nil { list.append(i) } } } catch { return .no(Self.say(error, l)) }
        settle(); touch(); tell(); return .saved(name)
    }
    /// For the user's eyes, in Skyglide's own window only.
    public func reveal(_ i: SecretItem, language l: Language) async -> SecretBytes? { await fresh(pick(l, "show “\(i.name)”", "afficher « \(i.name) »")) { try self.vault.reveal(i.id, $0) } }
    public func remove(_ i: SecretItem, language l: Language) async -> Bool {
        guard await fresh(pick(l, "delete “\(i.name)”", "supprimer « \(i.name) »"), { try self.vault.remove(i.id, $0); return true }) == true else { return false }
        lock.withLock { list.removeAll { $0.id == i.id } }; tell(); return true
    }
    public func removeAll(language l: Language) async -> Bool {
        // A vault that cannot be opened can still be thrown away. The question comes all the same.
        guard await fresh(pick(l, "delete every saved password and key", "supprimer tous les mots de passe et clés enregistrés"), { _ in try self.vault.removeAll(); return true }) == true else { return false }
        lock.withLock { hasVault = false }; end(); tell(); return true
    }
    private func fresh<T>(_ why: String, _ f: @escaping (PresencePass) throws -> T) async -> T? {
        guard let p = await ask(why) else { return nil }
        defer { p.end() }; touch(); return try? f(p)
    }

    // MARK: A password given in the request itself
    /// Only the user's own words, typed or said. A chat, a routine, a Claude session and a button a model wrote pass through as they are: nothing is ever taken from them, so nothing of theirs can be put anywhere.
    /// Only a request such as "type ana, tab, sunflower" needs it, so any other waits for nothing.
    public func needsLook(_ r: Request) -> Bool { switch r.origin { case .voice, .typed: Handed.now == nil && !distrusts(r) && OneTime.needsLook(r.text) && !lock.withLock({ pages.contains { $0.id == r.id } }); default: false } }
    public func look(_ r: Request, in front: @Sendable () async -> AppRef?) async {
        guard needsLook(r) else { return }
        let ask = await asks(front)
        lock.withLock { if pages.count > 20 { pages.removeFirst() }; pages.append((r.id, ask)) }
    }
    /// For the history: words that gave a password away, whoever said them.
    /// What only a log in page would tell is left out as well: nobody looked at a page for the words of a chat.
    public static func gives(_ t: String) -> Bool { OneTime.read(t, page: .unknown) != nil }
    public func receive(_ r: Request, question: String) -> Request {
        switch r.origin { case .voice, .typed: break; default: return r }
        guard Handed.now == nil, !distrusts(r), SensitiveSkill.wish(r.text) == nil, let f = OneTime.read(r.text, question: question, page: lock.withLock { pages.first { $0.id == r.id }?.ask } ?? .none) else { return r }
        let l = r.language, value = f.value.map { SecretBytes($0) }
        // "Mot de passe netflix" is the one that was saved under this name.
        if f.isPlain, let v = f.value, exists { let w = Set(Fold(v).tokens); if lock.withLock({ list.contains { !w.isDisjoint(with: SecretRules.telling($0.name)) } }) { return r } }
        var clean = Request(id: r.id, text: f.text, origin: r.origin, language: l, at: r.at); clean.before = r.before; clean.borrowed = r.borrowed; clean.handsFree = r.handsFree; clean.ownVoice = r.ownVoice
        func no(_ why: String) -> Request { lock.withLock { if turnedDown.count > 20 { turnedDown.removeFirst() }; turnedDown.append((r.id, why)) }; return clean }
        if r.handsFree { return no(pick(l, "I only take a password when you hold the key or type.", "Je ne prends un mot de passe que touche maintenue ou au clavier.")) }
        guard let (_, era) = live() else { return no(Self.off(l)) }
        switch f.trouble {
        case .unclear: return no(pick(l, "I can’t tell where the password ends. Put it in quotes and ask again.", "Je ne sais pas où finit le mot de passe. Mettez-le entre guillemets et redemandez."))
        case .two: return no(pick(l, "I can only take one password at a time. Ask again with one.", "Je ne prends qu’un mot de passe à la fois. Redemandez avec un seul."))
        case nil: break
        }
        guard let value else { return no(Self.off(l)) }
        if Fold(f.text).hasAny(SecretRules.masters) { return no(pick(l, "I don’t type a master password. It opens everything else.", "Je ne saisis pas de mot de passe principal. Il ouvre tout le reste.")) }
        if SecretRules.refusal(value: value, l) != nil { return no(pick(l, "This looks like a PIN, a code, a card or a recovery phrase. I don’t fill those in.", "Cela ressemble à un code, une carte ou une phrase de récupération. Je ne les remplis pas.")) }
        let kept = lock.withLock { () -> Bool in guard self.era == era, pass != nil else { return false }; once = Once(id: r.id, value: value, both: f.both); shield.holdOnce(value, hidden: !f.isName); return true }
        guard kept else { return no(Self.off(l)) }
        touch(); return clean
    }
    public func given(_ r: Request) -> GivenSecret { lock.withLock { if let d = turnedDown.first(where: { $0.id == r.id }) { return .refused(d.why) }; return once?.id == r.id ? .ready : .none } }
    public func began(_ r: Request, in front: AppRef?) async {
        guard lock.withLock({ guard once?.id == r.id, once?.began == false else { return false }; once?.began = true; return true }), let front else { return }
        let page = await fields.page(of: front)
        lock.withLock { if once?.id == r.id { once?.start = (front, page) } }
    }
    /// The bytes are wiped as soon as the last hand lets go of them.
    private func wipe(_ ids: Set<UUID>? = nil) {
        lock.withLock { if let ids { turnedDown.removeAll { ids.contains($0.id) } }; if let o = once, ids?.contains(o.id) != false { once = nil; shield.dropOnce() } }
    }
    private func fillOnce(_ target: SecretTarget, app: AppRef?, request r: Request, _ l: Language) async -> SecretStep {
        guard let (_, era) = live() else { return .refused(Self.off(l)) }
        let gateEra = gate.era
        guard let o = lock.withLock({ once }), o.id == r.id else { return .refused(pick(l, "I forget a password as soon as its request is over. Ask again with the password in it.", "J’oublie un mot de passe dès que sa demande est finie. Redemandez en le redonnant.")) }
        guard target == .password else { return .again("A password only goes into a password field: write secret|\(Shield.gone)|password.") }
        // "Don't log in with ..." asks for nothing.
        if OneTime.isNo(r.text) { return .refused(pick(l, "You said not to, so I left the password out.", "Vous avez dit de ne pas le faire, je n’ai pas mis le mot de passe.")) }
        guard let app else { return .again("No window is known yet. Look at it first.") }
        touch()
        let spots: [SecretSpot]
        do { spots = try await fields.passwords(in: app) } catch { return Self.lost(error, target, l) }
        guard spots.count == 1 || spots.count == 2 && o.both else {
            return spots.isEmpty ? Self.lost(SecretTrouble.noField, target, l) : .refused(spots.count > 2 ? pick(l, "There are more than two password fields here, so I can’t be sure which ones you mean. Please fill them in yourself.", "Il y a plus de deux champs de mot de passe ici, je ne sais pas lesquels vous voulez. Remplissez-les vous-même.")
                : pick(l, "There are two password fields here. Ask again and say “into both fields” if you want that.", "Il y a deux champs de mot de passe ici. Redemandez en disant « dans les deux champs » si vous le voulez.")) }
        func judge() -> SecretRules.Judged {
            var at: SecretPlace?
            for s in spots {
                switch SecretRules.place(s, policy: gate.policy, signatures: signatures, once: true, l) { case .no(let why): return .no(why); case .yes(let p): if at != nil, at != p { return .no(pick(l, "The two fields belong to different sites.", "Les deux champs viennent de sites différents.")) }; at = p }
                if let why = SecretRules.wrongField(s, .password, at!, l) { return .no(why) }
            }
            return at.map { .yes($0) } ?? .no("")
        }
        let place: SecretPlace
        switch judge() { case .no(let why): return .refused(why); case .yes(let p): place = p }
        switch Self.belongs(place, spots[0].app, o.start, r.text) {
        case .here: break
        case .no: return .refused(pick(l, "This is \(place.name), not where you were when you asked. Go there and ask again, or name the site.", "Ceci est \(place.name), pas l’endroit où vous étiez. Allez-y et redemandez, ou nommez le site."))
        case .ask:
            let card = ApprovalCard(title: pick(l, "Put your password in here?", "Mettre votre mot de passe ici ?"), rows: [.init(pick(l, "Place", "Endroit"), place.detail)],
                                    warning: pick(l, "Check the name letter by letter. This place will then receive your password.", "Vérifiez le nom lettre par lettre. Cet endroit recevra votre mot de passe."), confirm: pick(l, "Put it in", "Le mettre"), refuse: pick(l, "Don’t", "Non"))
            guard case .yes = await gate.ask(card, print: "once:\(o.id):\(place)", request: r.id, epoch: gateEra) else { return .refused(pick(l, "Nothing was filled in.", "Rien n’a été rempli.")) }
            guard judge() == .yes(place) else { return .again("The page changed, so nothing was filled in. Look again.") }
        }
        @Sendable func may() -> Bool { holds(era, gateEra) && lock.withLock { once?.id == o.id } }
        guard may() else { return .refused(Self.off(l)) }
        shield.taint(app: spots[0].app.bundleID, host: { if case .host(let h) = place { h } else { nil } }())
        for s in spots {
            let done = await fields.put(o.value, in: s) { may() }
            if done == .moved, !may() { return .refused(Self.off(l)) }
            if let not = Self.failed(done, pick(l, "it yourself", "le mot de passe vous-même"), l) { return not }
        }
        touch()
        return .did(spots.count == 2 ? pick(l, "Filled in the password you gave me in both fields on \(place.name)", "Le mot de passe donné est rempli dans les deux champs sur \(place.name)") : pick(l, "Filled in the password you gave me on \(place.name)", "Le mot de passe donné est rempli sur \(place.name)"))
    }
    enum Belongs: Equatable { case here, ask, no }
    /// The page or app that was in front, or the very site the request names by its whole address. A name alone, or another part of that site, needs a look by the user: anybody can own a site that starts with the same word.
    static func belongs(_ p: SecretPlace, _ app: AppRef, _ start: (app: AppRef, page: String)?, _ words: String) -> Belongs {
        let named = OneTime.sites(words)
        switch p {
        case .host(let h):
            if let start, start.app.pid == app.pid, start.app.bundleID == app.bundleID, (SecretPlace.host(of: start.page) ?? SecretPlace.local(start.page)) == h { return .here }
            if named.contains(where: { h == $0 || h == "www." + $0 || "www." + h == $0 }) { return .here }
        case .app: if let start, start.app.pid == app.pid, start.app.bundleID == app.bundleID { return .here }
        }
        let name = SecretRules.label(p); return !name.isEmpty && name.isSubset(of: OneTime.words(words)) ? .ask : .no
    }

    // MARK: For the agent
    public func hint(for request: Request) -> String {
        guard let r = own(request) else { return "" }
        let once = given(r) == .ready ? "\nThe user gave a password in this request. Skyglide took it out, and \(Shield.gone) stands in its place. You never see it, guess it or ask for it.\n    secret|\(Shield.gone)|password   Skyglide puts it into the password field of this page, or into both when the request says so; end your reply after it\nPassword fields are never on the list, so do not look for them, select them or type into them. Fill in everything else first, then use this step, then press the button of the form instead of the return key.\n" : ""
        guard live() != nil else {
            return once.isEmpty && exists && SecretRules.speaksOf(r) ? "\nThe user keeps passwords and keys in Skyglide, but sensitive mode is off. If the request needs one of them, write secret|NAME|password and end your reply: Skyglide then tells the user how to switch it on.\n" : ""
        }
        if !once.isEmpty, lock.withLock({ list.isEmpty }) { return once }
        let names = lock.withLock { list.map { "\"\($0.name)\"" } }.joined(separator: ", "), saves = SecretRules.asksToSave(r)
        // Nothing that looks like a key is read and no picture is taken from now on, until this task is over.
        if saves { touch(); lock.withLock { _ = awaiting.insert(request.id) }; settle() }
        return once + "\nSensitive mode is on. Saved in Skyglide, by name only: \(names.isEmpty ? "nothing yet" : names). You never see, guess or write a value; \(Shield.gone) on a screen stands for one.\n"
            + (names.isEmpty ? "" : "    secret|NAME|ID         Skyglide puts that value into the field with this ID; end your reply after it\n    secret|NAME|password   the same for the page's one password field, which is never on the list\n")
            + (saves ? "    savesecret|NAME|ID     moves the key shown in this item into Skyglide under a new short name; end your reply after it\n" : "")
            + "Only for what the request itself asks. Never use copy|, keep|, put| or set| for a password or key.\n"
    }

    public func names(in words: String, for request: Request) -> [String] {
        guard isOwn(request), live() != nil else { return [] }
        let w = Set(Fold(words).tokens), near = lock.withLock { list }.filter { !SecretRules.telling($0.name).isDisjoint(with: w) }, whole = near.filter { SecretRules.telling($0.name).isSubset(of: w) }
        return (whole.count == 1 ? whole : near).map(\.name)
    }
    public func fill(_ name: String, _ target: SecretTarget, app: AppRef?, request: Request) async -> SecretStep {
        let l = request.language
        guard let r = own(request) else { return .refused(Self.notYou(l)) }
        if name == Shield.gone { return await fillOnce(target, app: app, request: r, l) }
        guard let (pass, era) = live() else { return .refused(Self.off(l)) }
        let all = lock.withLock { list }, gateEra = gate.era
        guard let item = all.first(where: { Fold($0.name).text == Fold(name).text }) else { return .again("Nothing is saved under that name. Use one of the names given, or tell the user that it is not saved yet.") }
        guard let app else { return .again("No window is known yet. Look at it first.") }
        touch()
        let spot: SecretSpot
        do { spot = try await fields.find(target, in: app) } catch { return Self.lost(error, target, l) }
        let place: SecretPlace
        switch SecretRules.place(spot, policy: gate.policy, signatures: signatures, l) { case .no(let why): return .refused(why); case .yes(let p): place = p }
        guard SecretRules.asks(r, for: item, among: all, at: place) else {
            return .refused(pick(l, "You didn’t ask me to use “\(item.name)” here. Say it by its name if you want that.", "Vous ne m’avez pas demandé d’utiliser « \(item.name) » ici. Dites son nom si vous le voulez.")) }
        if let why = SecretRules.wrongField(spot, item.kind, place, l) { return .refused(why) }

        var key = pass, own: PresencePass?
        defer { own?.end() }
        if !item.places.contains(place) {
            // An app that only looks like one it was saved for is worth a warning.
            let twin = item.places.contains { if case .app(let b, _, _) = $0, case .app(let c, _, _) = place { return b == c }; return false }
            let known = item.places.map(\.name).joined(separator: ", "), card = ApprovalCard(
                title: known.isEmpty ? pick(l, "Use “\(item.name)” here?", "Utiliser « \(item.name) » ici ?") : pick(l, "Use “\(item.name)” in a new place?", "Utiliser « \(item.name) » dans un nouvel endroit ?"),
                rows: [.init(pick(l, "New place", "Nouvel endroit"), place.detail), .init(pick(l, "Used so far", "Utilisé jusqu’ici"), known.isEmpty ? pick(l, "Nowhere yet", "Nulle part encore") : known)],
                warning: twin ? pick(l, "This app is signed by someone else than the one you allowed before.", "Cette app est signée par quelqu’un d’autre que celle que vous aviez autorisée.")
                    : !known.isEmpty ? pick(l, "You saved this for \(known), and this is another place: \(place.name). Check it letter by letter. It will then receive the value.", "Vous l’avez enregistré pour \(known), et ceci est un autre endroit : \(place.name). Vérifiez-le lettre par lettre. Il recevra ensuite la valeur.") : pick(l, "Check the name letter by letter. This place will then receive it.", "Vérifiez le nom lettre par lettre. Cet endroit le recevra ensuite."),
                confirm: pick(l, "Use it here", "Utiliser ici"), refuse: pick(l, "Don’t", "Non"))
            guard case .yes = await gate.ask(card, print: "secret:\(item.id):\(place)", request: r.id, epoch: gateEra) else { return .refused(pick(l, "Nothing was filled in.", "Rien n’a été rempli.")) }
            guard let p = await ask(pick(l, "use “\(item.name)” on \(place.name)", "utiliser « \(item.name) » sur \(place.name)")) else { return .refused(pick(l, "Nothing was filled in.", "Rien n’a été rempli.")) }
            own = p; key = p
            guard holds(era, gateEra) else { return .refused(Self.off(l)) }
            // The card can have been open for a minute. The app has to be the same one still, and still allowed.
            guard SecretRules.place(spot, policy: gate.policy, signatures: signatures, l) == .yes(place) else { return .again("The page changed, so nothing was filled in. Look again.") }
            do { try vault.allow(place, for: item.id, p); let new = try vault.items(p); lock.withLock { if self.era == era { list = new } } } catch { return .refused(Self.say(error, l)) }
        }
        guard holds(era, gateEra) else { return .refused(Self.off(l)) }
        // From here on the window counts as one that shows it.
        shield.taint(app: spot.app.bundleID, host: { if case .host(let h) = place { h } else { nil } }())
        let done: SecretPut
        // Asked once more by the hands, right before the value goes in: a stop or a locked screen counts until the last moment.
        do { done = await fields.put(try vault.value(item.id, for: place, key), in: spot) { [weak self] in self?.holds(era, gateEra) == true } } catch { return .refused(Self.say(error, l)) }
        if done == .moved, !holds(era, gateEra) { return .refused(Self.off(l)) }
        touch()
        return Self.failed(done, pick(l, "“\(item.name)” yourself. You can see it in Settings, under Privacy", "« \(item.name) » vous-même. Vous pouvez le voir dans Réglages, sous Confidentialité"), l) ?? .did(pick(l, "Filled in \(item.name) on \(place.name)", "\(item.name) rempli sur \(place.name)"))
    }
    private static func failed(_ done: SecretPut, _ what: String, _ l: Language) -> SecretStep? {
        switch done {
        case .done: return nil
        case .moved: return .again("The page changed, so nothing was filled in. Look again.")
        case .untouched: return .refused(pick(l, "This field does not let me fill it in safely. Please paste \(what).", "Ce champ ne me laisse pas le remplir de façon sûre. Collez \(what)."))
        case .wrong(let emptied): return .refused(emptied ? pick(l, "The field changed what I put in, so I emptied it. Please fill it in yourself.", "Le champ a modifié ce que j’y ai mis, je l’ai donc vidé. Remplissez-le vous-même.")
            : pick(l, "I can’t check what is in the field now. Please empty it and fill it in yourself.", "Je ne peux pas vérifier ce que contient le champ. Videz-le et remplissez-le vous-même."))
        }
    }

    public func take(_ raw: String, _ element: Int, app: AppRef?, request: Request) async -> SecretStep {
        let l = request.language, name = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let r = own(request) else { return .refused(Self.notYou(l)) }
        guard let (pass, era) = live() else { return .refused(Self.off(l)) }
        guard SecretRules.asksToSave(r) else { return .refused(pick(l, "You didn’t ask me to save a key. Say “save this key in Skyglide” if you want that.", "Vous ne m’avez pas demandé d’enregistrer une clé. Dites « enregistre cette clé dans Skyglide » si vous le voulez.")) }
        if SecretRules.refusal(name: name, l) != nil { return .again("That name does not work. Use a short plain one, such as \"Vercel API key\".") }
        guard !lock.withLock({ list.contains { Fold($0.name).text == Fold(name).text } }) else { return .again("That name is taken, and nothing saved is ever replaced. Choose another name.") }
        guard let app else { return .again("No window is known yet. Look at it first.") }
        let gateEra = gate.era, spot: SecretSpot; touch()
        do { spot = try await fields.find(.element(element), in: app) } catch { return Self.lost(error, .element(element), l) }
        let place: SecretPlace
        switch SecretRules.place(spot, policy: gate.policy, signatures: signatures, l) { case .no(let why): return .refused(why); case .yes(let p): place = p }
        var found: [SecretBytes] = []
        for b in await fields.read(spot) { for c in Self.keys(in: b) where !found.contains(where: { $0.isSame(as: c) }) { found.append(c) } }
        guard found.count == 1, let value = found.first else { return .again(found.isEmpty ? "That item holds no whole key. Take the ID of the item that shows \(Shield.gone), or press the button that reveals the key first." : "That item holds more than one key. Take the ID of the item with only the key.") }
        guard holds(era, gateEra) else { return .refused(Self.off(l)) }
        if let why = SecretRules.refusal(name: name, value: value, l) { return .refused(why) }
        shield.taint(app: spot.app.bundleID, host: { if case .host(let h) = place { h } else { nil } }())
        switch keep(name, .key, [], value, pass, l) {
        case .saved: over([request.id], saved: true); return .did(pick(l, "Saved \(name) in Skyglide", "\(name) enregistré dans Skyglide"))
        case .no(let why): return .refused(why)
        }
    }
    /// Whole keys among the words. One with dots in place of its middle is not whole.
    static func keys(in b: SecretBytes) -> [SecretBytes] {
        Shield.keys(in: b.text() ?? "").filter { w in w.utf8.allSatisfy { $0 > 32 && $0 < 127 } && !w.contains("*") && !w.contains("...") && w.range(of: "[xX]{6}", options: .regularExpression) == nil }.map { SecretBytes($0) }
    }
    private func holds(_ e: Int, _ g: Int) -> Bool { !gate.stopped(since: g) && live()?.era == e && !Task.isCancelled }

    // MARK: Words
    static func off(_ l: Language) -> String { pick(l, "Sensitive mode is off. Say “turn on sensitive mode”, then ask again.", "Le mode sensible est désactivé. Dites « active le mode sensible », puis redemandez.") }
    static func notYou(_ l: Language) -> String { pick(l, "Saved passwords and keys only work when you ask yourself, with the key held or by typing.", "Les mots de passe et clés enregistrés ne servent que si vous le demandez vous-même, touche maintenue ou au clavier.") }
    static func noEnclave(_ l: Language) -> String { pick(l, "This Mac has no Secure Enclave, so I don’t keep passwords here. Anything weaker would not be good enough.", "Ce Mac n’a pas de Secure Enclave, je n’y garde donc pas de mots de passe. Moins sûr ne suffirait pas.") }
    private static func lost(_ e: Error, _ t: SecretTarget, _ l: Language) -> SecretStep {
        switch e {
        case SecretTrouble.manyFields: return .refused(pick(l, "There are several password fields here, and I can’t be sure which one you mean. Please fill this in yourself.", "Il y a plusieurs champs de mot de passe ici, je ne sais pas lequel vous voulez. Remplissez-le vous-même."))
        case SecretTrouble.unsure: return .refused(pick(l, "This window is too big to be sure that it has only one password field. Please fill this in yourself.", "Cette fenêtre est trop grande pour être sûr qu’elle n’a qu’un champ de mot de passe. Remplissez-le vous-même."))
        case GlideError.blockedApp(let n): return .refused(pick(l, "\(n) is blocked, so I don’t touch it.", "\(n) est bloqué, je n’y touche pas."))
        default: return .again(t == .password ? "There is no password field in this window right now. It may come after the next button." : "That item is not there any more. Look again.")
        }
    }
    static func say(_ e: Error, _ l: Language) -> String {
        switch e as? VaultError {
        case .noEnclave: noEnclave(l)
        case .nameTaken: pick(l, "There is already one with this name. Choose another, or delete the old one first.", "Il y en a déjà un avec ce nom. Choisissez-en un autre, ou supprimez d’abord l’ancien.")
        case .full: pick(l, "The vault is full. Delete one first.", "Le coffre est plein. Supprimez-en un d’abord.")
        case .older: pick(l, "The vault on this Mac is an older copy than the one I wrote last. Open it from the menu to decide what to do.", "Le coffre sur ce Mac est une copie plus ancienne que la dernière. Ouvrez-le depuis le menu pour décider.")
        case .unknown: pick(l, "I don’t know this vault. My settings were restored or lost, or the vault comes from another Mac. It stays closed. Put back the settings that belong to it, or delete it and save your passwords again.", "Je ne connais pas ce coffre. Mes réglages ont été restaurés ou perdus, ou le coffre vient d’un autre Mac. Il reste fermé. Remettez les réglages qui vont avec, ou supprimez-le et enregistrez de nouveau vos mots de passe.")
        case .locked: pick(l, "I need you to confirm it’s you. Please try again.", "Vous devez confirmer que c’est vous. Réessayez.")
        case .notFound, .wrongPlace: pick(l, "I couldn’t find that in the vault.", "Je n’ai pas trouvé cela dans le coffre.")
        case .disk: pick(l, "The vault could not be written. Nothing was changed.", "Le coffre n’a pas pu être écrit. Rien n’a changé.")
        case .damaged, .unsafeFile, nil: pick(l, "The vault was changed or belongs to another Mac, so I don’t open it.", "Le coffre a été modifié ou vient d’un autre Mac, je ne l’ouvre pas.")
        }
    }
}
