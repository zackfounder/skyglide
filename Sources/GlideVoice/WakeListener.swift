import Accelerate
import AVFoundation
import Foundation
import GlideKit
import os

/// Tells voice from the room by loudness alone, cheaply enough to run all day. It knows nothing about words.
struct Ear {
    static let frame = 0.02
    private static let faintest: Float = 0.0025                        // -52 dB
    private var rest: [Float] = [], recent: [Bool] = [], peak: Float = 0
    /// The quietest moment of each of the last four seconds. The room is as loud as the quietest of them.
    private var lows: [Float] = [], low = Float.infinity, lowFrames = 0
    /// Seconds since the last voice, and seconds of voice since `forget`.
    private(set) var silence = 10.0, voiced = 0.0
    /// Loud for about a tenth of a second within the last fifth: more than a key press.
    var speaking: Bool { recent.reduce(0) { $0 + ($1 ? 1 : 0) } >= 5 }

    mutating func hear(_ c: AudioChunk) {
        let step = max(1, Int(c.sampleRate * Self.frame))
        rest += c.samples
        var i = 0
        rest.withUnsafeBufferPointer { p in
            while i + step <= p.count { var rms: Float = 0; vDSP_rmsqv(p.baseAddress! + i, 1, &rms, vDSP_Length(step)); add(rms); i += step }
        }
        rest.removeFirst(i)
    }
    private mutating func add(_ rms: Float) {
        low = min(low, rms); lowFrames += 1
        if lowFrames >= 50 { lows.append(low); if lows.count > 4 { lows.removeFirst() }; low = .infinity; lowFrames = 0 }
        // Three times the room, and not far under the voice, so that a voice further away does not hold a request open.
        let loud = rms > max(Self.faintest, (lows.min() ?? 0.001) * 3, peak * 0.04)
        recent.append(loud); if recent.count > 10 { recent.removeFirst() }
        if loud { silence = 0; voiced += Self.frame; peak = max(peak, rms) } else { silence += Self.frame }
    }
    mutating func forget() { voiced = 0; peak = 0; recent = [] }
}

/// Waits for "Hey Skyglide" with no key held, then takes the request that follows.
///
/// Off until `resume(.off)`. While it runs the microphone is open, and everything stays on this Mac: loudness is watched all the time, and the
/// on-device recogniser reads only the first seconds of a stretch of speech that follows a silence. Sound that does not start with the name
/// is dropped from memory at once. No sound and none of its words are ever stored, logged or sent.
///
/// The name only opens the pill. The request itself is what the recogniser reads once the voice has ended, and the name must be there again.
public final class WakeListener: @unchecked Sendable {
    /// `dropped` ends what `woke` began when no request came.
    public enum Event: Sendable, Equatable { case microphone(Bool), woke, level(Double), words(String), draft(String, Quiet), request(String), stop, dropped, problem(String) }
    /// Every reason to keep the microphone closed. It opens when none is left.
    public enum Pause: Sendable, Hashable { case off, key, privateMode, locked, asleep, call }

    /// True while this Mac's own voice may be in the room. `AudioUse.isPlaying` leaves Skyglide itself out, so it has to say so here. Set it before the listening begins.
    var isSelfTalking: @Sendable () -> Bool = { false }
    /// True when a microphone that gives only zeros cannot be just a quiet one.
    var isBroken: @Sendable () -> Bool = { AudioUse.inputIsBroken }
    /// What was said has been done already, so a longer wait for the rest costs nobody anything. Set it before the listening begins.
    var hasBegunAll: @Sendable (String, Language) -> Bool = { _, _ in false }
    /// Called in order on a private queue.
    public var onEvent: (@Sendable (Event) -> Void)?

    struct Timing {
        /// Silence before a call, and a pause long enough to look at the words.
        var gap = 0.3, pause = 0.2, draft = 0.3
        /// When to look for the name while the voice goes on, in seconds after it began.
        var looks = [0.7, 1.1, 1.8, 2.6]
        /// A look before this may have cut the name in two. It can find the name, but never decides that there is none.
        var early = 1.0
        /// People stop for about a second in the middle of a request, to think.
        var end = 1.2, unfinished = 2.2, nothing = 5.0, steady = 2.0
        /// As long as with the talk key. After it the next short pause ends the request, and a voice that never pauses is cut a little later.
        var longest = 120.0, over = 10.0
        var before = 0.4
        /// After a request the user may go on, or change their mind, without the name.
        var goOn = 6.0
        /// Seconds of sound that go by before a recogniser that does not answer is given up.
        var stuck = 6.0
        /// Seconds a microphone may take to open.
        var opens = 5.0
        /// The first wait after three that never opened.
        var rest = 10.0
        /// An open microphone hands sound on every twentieth of a second, even in a silent room. This long without any and it is replaced. A new one may take `first`.
        var stall = 0.8, first = 3.0
        /// Exact zeros: how often another try, and after how many seconds of them the user is told, if it is certain.
        var zeroAgain = 45.0, sure = 10.0
        /// How often that is looked at.
        var pulse = 0.25
    }
    private enum State { case idle, ignoring, candidate, awake }
    private struct Draft { let rest: String?, voiced: Double, own: Bool; var told: Quiet? }

    private let make: () -> any AudioSource, reader: any ClipReading, sound: @Sendable () -> Bool, time: Timing
    private let queue = DispatchQueue(label: "glide.wake", qos: .userInitiated)
    /// An open microphone with a queue of its own: one that hangs in macOS holds up no other.
    private struct Line { let source: any AudioSource, session: Int; let queue = DispatchQueue(label: "glide.wake.audio", qos: .userInitiated) }
    // Only touched on `queue`.
    private var pauses: Set<Pause> = [.off], l = Language.en, source: Line?, opening = false, session = 0
    private var state = State.idle, ear = Ear(), clip: [AudioChunk] = [], seconds = 0.0, looked = 0, blanks = 0, round = 0, busy = false, waited = 0.0, frozen: Double?
    private var lookedAt = -1.0, drafted = (voiced: -1.0, at: 0.0), draft: Draft?, shown = "", shownAt = 0.0, called = WakeName.Form.hey, meter = LevelMeter()
    private var openedAt = 0.0, hung = 0, notBefore = 0.0
    private var lastChunk = 0.0, restarted = 0.0, told: String?
    /// The microphone before a change. It goes on until the new one gives sound, so that no word is lost in between.
    private var old: Line?, closing = DispatchGroup(), pulse: (any DispatchSourceTimer)?, since: [Pause: Double] = [:]
    /// `flowing`: the newest microphone has given sound. `hearing`: what the app was told last. `lastSound`: from any microphone.
    private var flowing = false, hearing = false, wasOpen = false, lastSound = 0.0, lostAt: Double?, brokenAt = -Double.infinity, stalls = 0, zeros = 0.0, zeroTry = -Double.infinity, zerosSince: Double?, silent = false, rested = true
    private let watch: (any WatchesInput)?
    /// Sound heard so far, in seconds, until when nobody has to say the name, and whether this one was said with it.
    private var heard = 0.0, openUntil = -1.0, askedUntil = -1.0, invited = false, asked = false, named = true
    /// How the request under way began. Any thread may read it.
    public var call: Called { calling.withLock { $0 } }
    private let calling = OSAllocatedUnfairLock(initialState: Called.hey)
    /// The last request, when the whole of it was clearly spoken by the voice that was learned. "Unsure" is not enough. Any thread may ask.
    func isOwn(_ request: String) -> Bool { owned.withLock { $0 == request } }
    private let owned = OSAllocatedUnfairLock(initialState: String?.none)
    /// How often the talk key took over. Only for `onEvent`, which runs on the same queue.
    private(set) var holds = 0
    /// Recogniser calls so far, for the tests and the cost estimate.
    private(set) var reads = 0

    public convenience init() { self.init(make: { QueueMicrophone() }, reader: ClipReader(), sound: { AudioUse.isPlaying }, watch: InputWatch()) }
    init(make: @escaping () -> any AudioSource, reader: any ClipReading, sound: @escaping @Sendable () -> Bool = { false }, time: Timing = Timing(), watch: (any WatchesInput)? = nil) {
        self.make = make; self.reader = reader; self.sound = sound; self.time = time; self.watch = watch
        watch?.start { [weak self] in self?.queue.async { self?.inputChanged() } }
    }
    deinit { pulse?.cancel(); for l in [source, old] { if let l { l.queue.async { l.source.stop() } } } }

    /// Whose voice it is. Nil: every voice may call. A voice that is not theirs is ignored. One that clearly is theirs is marked with `isOwn`, and what that allows is decided in the gate.
    private var owner: (@Sendable ([AudioChunk]) -> VoiceMatch.Verdict)?
    public func answer(only voice: VoiceMatch?) {
        answers(only: voice.map { v in { clip in v.matches(clip.flatMap(\.samples), sampleRate: clip.first?.sampleRate ?? 0).verdict } })
    }
    func answers(only o: (@Sendable ([AudioChunk]) -> VoiceMatch.Verdict)?) { queue.async { [self] in owner = o } }

    // MARK: Switches
    public var language: Language { get { queue.sync { l } } set { queue.async { [self] in guard newValue != l else { return }; l = newValue; told = nil; drop(tell: true); if source != nil || opening { close(); settle() } } } }
    public func resume(_ p: Pause) { queue.async { [self] in open(for: p) } }
    public func pause(_ p: Pause) {
        queue.async { [self] in
            if p == .key { holds += 1 }
            guard pauses.insert(p).inserted else { return }
            since[p] = now()
            drop(tell: p != .key)                                       // whoever holds the key has a new request, and the pill with it
            settle()
        }
    }
    private func open(for p: Pause) { if pauses.remove(p) != nil, p == .asleep || p == .locked { notBefore = 0; hung = 0 }; settle() }
    /// What macOS says itself about the screen, now and then. A notice that it was unlocked can be lost, and the name would never work again.
    func correct(_ p: Pause, _ holds: Bool) {
        if holds { return pause(p) }
        queue.async { [self] in if pauses.contains(p), now() - (since[p] ?? 0) > 3 { open(for: p) } }
    }
    /// Forget what is being said. The listening goes on.
    public func drop() { queue.async { [self] in openUntil = -1; askedUntil = -1; drop(tell: true) } }
    /// For a few seconds the name is not needed. Asked something, any answer counts. After a request only words that clearly go on with it do:
    /// people talk to each other while Skyglide works, and a remark must not take the place of the task.
    public func invite(question: Bool = false) { queue.async { [self] in openUntil = heard + time.goOn; if question { askedUntil = openUntil } } }
    /// Return: the request is complete, whatever the silence says.
    public func finish() { queue.async { [self] in guard state == .awake else { return }; freeze(); step() } }
    /// Call every few seconds: tries again after a missing microphone and after one that went quiet.
    public func check() { queue.async { [self] in unhang(); settle(); checkFlow() } }

    private func settle() {
        guard pauses.isEmpty else { return close() }
        if pulse == nil {
            let t = DispatchSource.makeTimerSource(queue: queue); t.schedule(deadline: .now() + time.pulse, repeating: time.pulse, leeway: .milliseconds(50))
            t.setEventHandler { [weak self] in self?.beat() }; pulse = t; t.resume()
        }
        guard source == nil, !opening else { return }
        guard now() >= notBefore else { return }
        opening = true; openedAt = now(); session += 1; let s = session, l = self.l
        Task { [weak self, reader] in
            let why = await reader.problem(l)
            self?.queue.async { self?.open(s, why) }
        }
    }
    private func open(_ s: Int, _ why: SpeechFailure?) {
        guard s == session else { return }
        guard pauses.isEmpty else { opening = false; return }
        if let why { opening = false; return tell(why) }
        warm()
        let line = Line(source: make(), session: s), before = old == nil ? closing : nil, patience = min(0.25, time.opens / 4)
        source = line; flowing = false; zeros = 0; lastChunk = now(); openedAt = now(); if rested { rested = false; lastSound = now() }
        line.queue.async { [weak self, queue] in
            // Never two at once when the last one closes as it should. One that hangs is not waited for.
            if before?.wait(timeout: .now() + patience) == .timedOut { queue.async { if let self, self.closing === before { self.closing = DispatchGroup() } } }
            var failure: SpeechFailure?
            do { try line.source.start { c in queue.async { self?.arrived(c, s) } } } catch { failure = (error as? SpeechFailure) ?? .noMicrophone }
            queue.async {
                guard let self, self.session == s else { return }
                self.opening = false; self.lastChunk = self.now()
                guard let failure else { self.hung = 0; self.notBefore = 0; if !self.silent { self.told = nil }; self.lostAt = nil; self.wasOpen = true; return self.hears(true) }
                self.source = nil; if let o = self.old { self.end(o); self.old = nil }
                self.hears(false); let lost = self.lostAt ?? self.now(); self.lostAt = lost
                // While devices change a first try may fail. The user is told when it stays that way.
                if !self.wasOpen || failure != .noMicrophone || self.now() - lost > 2 { self.drop(tell: true); self.tell(failure) }
            }
        }
    }
    private func arrived(_ c: AudioChunk, _ s: Int) {
        if s == session, source != nil {
            lastChunk = now(); if !flowing { flowing = true; if let o = old { end(o); old = nil } }
            // A dead or muted microphone gives exact zeros. So do some good ones while nobody talks, so the menu bar shows it and the user is told only when it is certain.
            if c.samples.contains(where: { $0 != 0 }) { zeros = 0; zeroTry = -.infinity; zerosSince = nil; if silent { silent = false; told = nil }; hears(true) } else { zeros += Double(c.samples.count) / c.sampleRate; zerosSince = zerosSince ?? now(); if zeros >= 3 { hears(false) } }
        } else if s != old?.session { return }
        lastSound = now(); hear(c)
    }
    private func hears(_ on: Bool) { if on != hearing { hearing = on; onEvent?(.microphone(on)) } }
    private func end(_ line: Line) { let g = closing; g.enter(); line.queue.async { line.source.drain(); line.source.stop(); g.leave() } }
    private func close() {
        pulse?.cancel(); pulse = nil
        session += 1; opening = false; flowing = false; reset()
        for l in [source, old] { if let l { end(l) } }
        source = nil; old = nil; hears(false); rested = true; lostAt = nil; zerosSince = nil; zeroTry = -.infinity
    }
    private func inputChanged() {
        guard pauses.isEmpty else { return }
        stalls = 0; zeroTry = -.infinity; zerosSince = nil; notBefore = 0; hung = 0
        reopen(handOver: true)
    }
    /// Another microphone in place of this one. What is being said goes on: the new one takes over in the middle of a request.
    private func reopen(handOver: Bool) {
        guard let s = source else { if !opening { settle() }; return }       // one that is still to open takes the new microphone by itself
        if handOver, flowing { old = s } else { end(s) }
        source = nil; session += 1; opening = true; openedAt = now(); open(session, nil)
    }
    /// Said once, not at every new try.
    private func tell(_ why: SpeechFailure) { let m = why.message(l); if told != m { told = m; onEvent?(.problem(m)) } }
    /// Four times a second while it listens, or should: nothing here may end in silence that nobody is told about.
    private func beat() {
        unhang()
        if source == nil, !opening, now() - openedAt > (lostAt.map { now() - $0 < 3 } == true ? time.pulse : 2) { settle() }
        checkFlow()
        guard wasOpen else { return }
        let deaf = now() - lastSound
        if deaf > 1.5 { hears(false) }
        if deaf > 3, state == .awake { drop(tell: true) }
        if let z = zerosSince, now() - z > time.sure, !silent, now() - brokenAt > time.sure { brokenAt = now(); if isBroken() { silent = true; tell(.silentMicrophone) } }
        if deaf > 8, source != nil, !opening { tell(.silentMicrophone) }
    }
    private func checkFlow() {
        guard source != nil, !opening, now() - restarted > min(8, pow(2, Double(stalls))) else { return }
        if flowing, stalls > 0, now() - restarted > 20 { stalls = 0 }
        let dead = zeros >= min(3, time.zeroAgain) && now() - zeroTry > time.zeroAgain
        guard dead || now() - lastChunk > (flowing ? time.stall : time.first) else { return }
        if dead { zeroTry = now() }
        restarted = now(); if !dead { stalls += 1 }; reopen(handOver: dead)
    }
    /// macOS never answered. That thread is given up, and a new one opens the microphone. After three in a row the user is told, and it goes on
    /// trying with longer and longer waits, a minute at most: every try leaves a thread behind until macOS answers it.
    private func unhang() {
        guard opening, now() - openedAt > (source == nil ? time.opens * 4 : time.opens) else { return }
        hung += 1
        if hung < 3, source != nil { return reopen(handOver: false) }
        drop(tell: true); close(); if hung >= 3 { notBefore = now() + min(time.rest * Double(hung - 2), time.rest * 6); tell(.noMicrophone) }
        settle()
    }
    private func now() -> Double { ProcessInfo.processInfo.systemUptime }
    private func warm() { let l = self.l; Task { [reader] in await reader.prewarm(l) } }

    // MARK: Sound
    func hear(_ c: AudioChunk) {
        // Its own words are never a call, and never the start of one. A request that has begun goes on: the voice falls silent for it.
        if state != .awake, isSelfTalking() { if state != .idle || !clip.isEmpty { reset() }; return }
        ear.hear(c); let long = Double(c.samples.count) / c.sampleRate; heard += long
        waited = busy ? waited + long : 0
        if waited > time.stuck { return drop(tell: true) }
        switch state {
        case .ignoring: if ear.silence >= time.gap { reset() }
        case .idle:
            // Only the last moment is kept, so that the first sound of the name is not lost.
            clip.append(c); seconds += long
            while let f = clip.first, seconds - Double(f.samples.count) / f.sampleRate > time.before { seconds -= Double(f.samples.count) / f.sampleRate; clip.removeFirst() }
            if ear.silence >= time.gap { ear.forget() }                 // a door that slammed must not hide a soft voice after it
            if ear.speaking { state = .candidate; invited = heard <= openUntil; asked = heard <= askedUntil; round += 1; looked = 0; blanks = 0; lookedAt = -1; seconds = 0.1 }
        case .candidate: clip.append(c); seconds += long; step()
        case .awake:
            if frozen == nil { clip.append(c) }
            seconds += long; if seconds >= time.longest, ear.silence >= time.draft || seconds >= time.longest + time.over { freeze() }
            meter.add(c).forEach { onEvent?(.level($0)) }
            step()
        }
    }
    private func reset() { state = .idle; clip = []; seconds = 0; round += 1; busy = false; waited = 0; frozen = nil; draft = nil; drafted = (-1, 0); shown = ""; meter = LevelMeter(); ear.forget() }
    private func ignore() { reset(); state = .ignoring }
    private func drop(tell: Bool) { let was = state == .awake; if state != .idle { ignore() }; if was, tell { onEvent?(.dropped) } }

    private func step() {
        guard !busy else { return }
        switch state {
        case .candidate:
            let paused = ear.silence >= time.pause && lookedAt != ear.voiced, due = looked < time.looks.count && seconds >= time.looks[looked]
            if paused, ear.voiced < 0.14 { if ear.silence >= time.gap { ignore() }; return }      // a knock, a cough, a key
            if paused || due { while looked < time.looks.count, seconds >= time.looks[looked] { looked += 1 }; look() }
            else if looked >= time.looks.count || ear.silence >= 1 { ignore() }
        case .awake: listen()
        default: break
        }
    }

    // MARK: The name
    private func look() {
        busy = true; reads += 1; lookedAt = ear.voiced; let r = round, l = self.l, clip = self.clip, owner = self.owner
        Task { [weak self, reader] in
            let text = await reader.text(clip, l) ?? ""
            var form = WakeName.find(text)?.form, alone = WakeName.find(text)?.rest.isEmpty == true
            if form == nil, l == .fr, !WakeName.isTalkedAbout(text) {
                let e = await reader.english(clip); (form, alone) = (e.form, e.alone)
                if form == nil, let f = WakeName.find(text, heardAs: e.text) { (form, alone) = (f.form, f.rest.isEmpty) }
            }
            let stop = WakeName.find(text).map { WakeName.isStop($0.rest) } ?? false      // anybody may stop it
            let stranger = form != nil && !stop && owner?(clip) == .no
            self?.queue.async { [form, alone] in self?.looked(r, text, form, alone: alone, stranger: stranger) }
        }
    }
    private func looked(_ r: Int, _ text: String, _ form: WakeName.Form?, alone: Bool, stranger: Bool) {
        guard r == round else { return }
        busy = false
        if let form {
            if stranger { return ignore() }
            if form == .bare {
                // "Glide" may still become "Glide is a nice word", so the next word or a pause decides.
                if alone, ear.silence < time.pause, looked < time.looks.count { return }
            }
            state = .awake; called = form; named = true; shownAt = seconds; calling.withLock { $0 = form == .hey ? .hey : .name }
            onEvent?(.woke); return listen()
        }
        // Going on right after a request: "and search for the last video", "no, the other one". Never while this Mac plays sound.
        // Asked something, one word is a whole answer: "Paris". After a request one word counts only when it can mean nothing else.
        let many = text.split(separator: " ").count > 1
        if invited, !sound(), WakeName.isStop(text) || (asked ? many || WakeName.isWord(text) : many ? WakeName.goesOn(text) : WakeName.takesBack(text)), !WakeName.isTalkedAbout(text) {
            state = .awake; called = .hey; named = false; shownAt = seconds; calling.withLock { [asked] in $0 = asked ? .answer : .onward }; onEvent?(.woke); return listen()
        }
        if seconds < time.early, ear.silence < time.pause { return }
        if text.isEmpty { blanks += 1 }
        if blanks > 1 || !invited && !WakeName.mayFollow(text) || looked >= time.looks.count { ignore() }
    }

    // MARK: The request
    /// No more is added to the request. What is there is read once more and used.
    private func freeze() { if frozen == nil { frozen = ear.voiced } }
    private func listen() {
        guard !busy else { return }
        let heard = frozen ?? ear.voiced, hurry = frozen != nil
        if let d = draft {
            let whole = d.voiced == heard, rest = d.rest ?? ""
            if whole, hurry || ear.silence >= time.draft, WakeName.isStop(rest) { ignore(); onEvent?(.stop); return }
            let limit = hurry ? 0 : d.rest == nil ? time.unfinished : rest.isEmpty ? time.nothing : WakeName.isUnfinished(rest, l) || ear.silence >= time.end && ear.silence < time.unfinished && hasBegunAll(rest, l) ? time.unfinished : time.end
            if !rest.isEmpty {
                let quiet: Quiet = !whole || ear.silence < time.draft ? .talking : ear.silence < Quiet.long ? .breath : .pause
                if d.told != quiet { draft?.told = quiet; onEvent?(.draft(rest, quiet)) }
            }
            // In a loud room the voice never seems to stop. No new words for a while means the same.
            let steady = seconds - shownAt >= (rest.isEmpty ? limit + 1.5 : max(time.steady, limit + 1)) && drafted.at - shownAt >= time.steady - 1
                // It is being done already, so a thought in the middle is not the end, also when they talk on right now.
                && (rest.isEmpty || seconds - shownAt >= time.unfinished + 1 || !hasBegunAll(rest, l))
            if whole && ear.silence >= limit || steady {
                let said = d.rest; ignore(); askedUntil = -1; openUntil = said?.isEmpty == false ? self.heard + time.goOn : -1
                owned.withLock { $0 = d.own ? said : nil }
                onEvent?(said.map { $0.isEmpty ? .dropped : .request($0) } ?? .dropped); return
            }
        }
        // A longer request is read again less often.
        if drafted.voiced != heard, hurry || ear.silence >= time.draft || drafted.voiced < 0 || seconds - drafted.at >= max(1, seconds / 8) { write() }
    }
    /// Reads everything said so far as if it were over. If nothing is said after it, that is the request.
    private func write() {
        busy = true; reads += 1; let r = round, l = self.l, clip = self.clip, voiced = frozen ?? ear.voiced, sure = called == .hey, named = self.named, owner = self.owner; drafted = (voiced, seconds)
        Task { [weak self, reader] in
            var rest = named ? await Self.request(in: clip, l, reader, sure: sure) : await reader.text(clip, l).map { WakeName.cut($0) }
            // The name alone is little to know a voice by. With the whole request it is judged again, and so is one said without the name.
            var own = false
            if let t = rest, !t.isEmpty, !WakeName.isStop(t), let v = owner?(clip) { own = v == .yes; if v == .no { rest = nil } }
            self?.queue.async { [rest, own] in self?.wrote(r, Draft(rest: rest, voiced: voiced, own: own)) }
        }
    }
    /// Nil when the name is not there after all.
    private static func request(in clip: [AudioChunk], _ l: Language, _ reader: any ClipReading, sure: Bool) async -> String? {
        if l == .fr {
            let e = await reader.english(first(clip, 4))
            if e.form != nil, e.end > 0 {
                // The French ear gets only what comes after the name, so it cannot mix the two. A moment of the room first: a clip that begins with a word loses it.
                if let t = await reader.text(first(clip, 0.3) + cut(clip, to: e.end), l), !t.isEmpty { return WakeName.cutTail(WakeName.cut(t)) }
                // Nothing was said after the name, or the name was not timed well: nobody needs this long to say it.
                return e.end < 1.8 ? "" : await reader.text(clip, l).flatMap { WakeName.find($0, again: sure)?.rest } ?? ""
            }
            guard let t = await reader.text(clip, l) else { return nil }
            return (WakeName.find(t, again: sure) ?? WakeName.find(t, heardAs: e.text, again: true))?.rest
        }
        guard let t = await reader.text(clip, l), let f = WakeName.find(t, again: sure) else { return nil }
        return f.rest
    }
    private static func first(_ clip: [AudioChunk], _ most: Double) -> [AudioChunk] { var n = 0.0; return Array(clip.prefix { c in defer { n += Double(c.samples.count) / c.sampleRate }; return n < most }) }
    static func cut(_ clip: [AudioChunk], to end: Double) -> [AudioChunk] {
        var left = end, out: [AudioChunk] = []
        for c in clip {
            let n = Int(left * c.sampleRate)
            if n <= 0 { out.append(c) } else if n < c.samples.count { out.append(AudioChunk(samples: Array(c.samples[n...]), sampleRate: c.sampleRate)) }
            left -= Double(c.samples.count) / c.sampleRate
        }
        return out
    }
    private func wrote(_ r: Int, _ d: Draft) {
        guard r == round else { return }
        busy = false; draft = d
        let text = d.rest ?? ""
        if text != shown { shown = text; shownAt = drafted.at; onEvent?(.words(text)) }
        listen()
    }

    // MARK: Tests
    /// Waits until nothing is being read.
    func quiet() async {
        while await withCheckedContinuation({ c in queue.async { [self] in c.resume(returning: busy) } }) { try? await Task.sleep(for: .milliseconds(1)) }
    }
    func feed(_ c: AudioChunk) { queue.sync { hear(c) } }
}
