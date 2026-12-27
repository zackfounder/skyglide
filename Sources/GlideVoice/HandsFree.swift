import AppKit
import Carbon.HIToolbox
import GlideKit

/// Connects "Hey Skyglide" to the app: when the microphone may be open, and what the pill shows. No safety decision is made here.
/// A request that comes out is marked `handsFree`, and the gate asks more often for those. `ownVoice` says whether it was the voice that was learned.
@MainActor public final class HandsFree {
    public struct Callbacks {
        /// A card waits for an answer. Hearing the name must neither hide it nor answer it.
        var isAsking: () -> Bool, isTyping: () -> Bool
        var listening: (_ words: String, _ level: Double) -> Void
        /// Reads the window ahead of the request, on this Mac only.
        var prepare: (String, Language) -> Void
        /// What was said so far, and how quiet it is now: what is certain already can begin.
        var draft: (String, Quiet, Language) -> Void
        var dropped: () -> Void
        var submit: (String, Language) -> Void, stop: () -> Void
        var microphone: (Bool) -> Void, problem: (String) -> Void
        public init(isAsking: @escaping () -> Bool, isTyping: @escaping () -> Bool, listening: @escaping (_ words: String, _ level: Double) -> Void, prepare: @escaping (String, Language) -> Void, draft: @escaping (String, Quiet, Language) -> Void = { _, _, _ in }, dropped: @escaping () -> Void,
                    submit: @escaping (String, Language) -> Void, stop: @escaping () -> Void, microphone: @escaping (Bool) -> Void, problem: @escaping (String) -> Void) {
            self.isAsking = isAsking; self.isTyping = isTyping; self.listening = listening; self.prepare = prepare; self.draft = draft; self.dropped = dropped
            self.submit = submit; self.stop = stop; self.microphone = microphone; self.problem = problem
        }
    }
    /// Set right before `submit`: this request was clearly spoken by the voice Skyglide learned. Never true while "only my voice" is off.
    public private(set) var ownVoice = false
    private let ear: WakeListener, keys: any TakesKeys, call: Callbacks, othersRecord: @Sendable () -> Bool, screen: @Sendable () -> (locked: Bool, asleep: Bool)?
    private var awake = false, words = "", level = 0.0, isOn = false, language = Language.en, holds = 0, checking: Double?, inCall = false, voice: SpokenAnswers?

    public convenience init(_ c: Callbacks) { self.init(c, ear: WakeListener(), keys: ListeningKeys(), othersRecord: { AudioUse.othersRecord }, screen: Self.screenNow) }
    init(_ c: Callbacks, ear: WakeListener, keys: any TakesKeys, othersRecord: @escaping @Sendable () -> Bool, screen: @escaping @Sendable () -> (locked: Bool, asleep: Bool)? = { nil }) {
        call = c; self.ear = ear; self.keys = keys; self.othersRecord = othersRecord; self.screen = screen
        // One queue to the next, so that the order stays. An event from before the talk key went down may arrive after it, and carries the older number.
        ear.onEvent = { [weak self, weak ear] e in let n = ear?.holds ?? 0; DispatchQueue.main.async { MainActor.assumeIsolated { self?.heard(e, n) } } }
        let ws = NSWorkspace.shared.notificationCenter, system = DistributedNotificationCenter.default()
        func on(_ c: NotificationCenter, _ n: Notification.Name, _ f: @escaping @Sendable (WakeListener) -> Void) { c.addObserver(forName: n, object: nil, queue: nil) { [ear] _ in f(ear) } }
        for n in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] { on(ws, n) { $0.pause(.asleep) } }
        for n in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] { on(ws, n) { $0.resume(.asleep) } }
        on(ws, NSWorkspace.sessionDidResignActiveNotification) { $0.pause(.locked) }
        on(ws, NSWorkspace.sessionDidBecomeActiveNotification) { $0.resume(.locked) }
        on(system, .init("com.apple.screenIsLocked")) { $0.pause(.locked) }
        on(system, .init("com.apple.screenIsUnlocked")) { $0.resume(.locked) }
    }

    /// Spoken answers and open ears together: the voice falls silent for the talk key and for a request, and the name is not listened for while it speaks.
    public func attend(to v: SpokenAnswers) { voice = v; ear.isSelfTalking = { [weak v] in v?.isHeard ?? false } }

    /// Tells whether everything said so far has begun already. Then the end of the request is waited for a little longer.
    public func waitsLonger(when begun: @escaping @Sendable (String, Language) -> Bool) { ear.hasBegunAll = begun }

    public func apply(on: Bool, privateMode: Bool, language l: Language) {
        // Closed until the first check has seen that nobody else is recording.
        if on, !isOn { ear.pause(.call) }
        isOn = on; language = l; ear.language = l
        if privateMode { ear.pause(.privateMode) } else { ear.resume(.privateMode) }
        if on { check(); ear.resume(.off) } else { ear.pause(.off) }
    }
    /// Only the enrolled voice may call. Nil, or a voice that is not enrolled: everybody may.
    public func answer(only voice: VoiceMatch?) { ear.answer(only: voice) }
    /// The talk key went down. It always wins, and gets the microphone and the pill. Give the number back when its listening ends.
    public func keyDown() -> Int { holds += 1; voice?.hold(.key); forget(); ear.pause(.key); return holds }
    public func keyDone(_ n: Int) { if n == holds { voice?.release(.key); ear.resume(.key) } }
    /// The user has just spoken with the key, or was asked something: they may go on without the name.
    /// How the last request began: by name, or without it.
    public var called: Called { ear.call }
    public func invite(question: Bool = false) { ear.invite(question: question) }
    /// Stop: what was being said goes too.
    public func drop() { forget(); ear.drop() }
    /// Every two seconds: another app in a call has the microphone to itself.
    public func check() {
        guard isOn else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if let c = checking {
            // The sound service does not answer. That must not keep the ears shut, unless a call was going on when it last did.
            if now - c > patience.soon { if !inCall { ear.resume(.call) }; ear.check() }
            guard now - c > patience.again * pow(2, Double(min(unanswered, 5))) else { return }
            unanswered += 1; checks = DispatchQueue(label: "glide.calls", qos: .utility)      // that thread is given up. Each time it waits longer, so that few are left behind
        }
        checking = now; asked += 1; let mine = asked
        checks.async { [weak self, ear, othersRecord, screen] in
            if let s = screen() { ear.correct(.locked, s.locked); ear.correct(.asleep, s.asleep) }
            let busy = othersRecord()
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self, self.asked == mine else { return }          // an answer from long ago
                self.checking = nil; self.inCall = busy; self.unanswered = 0
                if busy { ear.pause(.call) } else { ear.resume(.call) }
                ear.check()
            } }
        }
    }
    /// Seconds without an answer: when the ears open all the same, and when it is asked again on another thread.
    var patience = (soon: 6.0, again: 30.0)
    private var asked = 0, unanswered = 0, checks = DispatchQueue(label: "glide.calls", qos: .utility)
    /// Nil when macOS does not say.
    private nonisolated static let screenNow: @Sendable () -> (locked: Bool, asleep: Bool)? = {
        guard let d = CGSessionCopyCurrentDictionary() as? [String: Any] else { return nil }
        return ((d["CGSSessionScreenIsLocked"] as? Bool ?? false) || !(d[kCGSessionOnConsoleKey as String] as? Bool ?? true), CGDisplayIsAsleep(CGMainDisplayID()) != 0)
    }

    private func forget() { awake = false; words = ""; level = 0; voice?.release(.name); keys.stop() }
    /// The user began to write, or the name was no call. The pill goes back to what it showed.
    private func leave() { forget(); ear.drop(); call.dropped() }
    private func show() {
        if call.isTyping() { return leave() }
        // With a card open, Return and Escape belong to the card.
        if call.isAsking() { return keys.stop() }
        call.listening(words, level)
        // After the pill: what it showed before may still hold Escape until now.
        keys.start(enter: { [ear] in ear.finish() }, escape: { [ear] in ear.drop() })
    }
    private func heard(_ e: WakeListener.Event, _ hold: Int) {
        switch e {
        case .microphone(let open): return call.microphone(open)
        case .problem(let why): return call.problem(why)
        default: guard hold == holds else { return }                    // the talk key took over in between
        }
        switch e {
        case .woke:
            guard !call.isTyping() else { return ear.drop() }           // the user is writing to Skyglide already
            voice?.hold(.name); awake = true; words = ""; level = 0
            show(); call.prepare("", language)
        case .level(let v): guard awake else { return }; level = v; show()
        case .words(let t): guard awake else { return }; words = t; show(); call.prepare(t, language)
        case .draft(let t, let q): guard awake, !call.isTyping(), !call.isAsking() else { return }; call.draft(t, q, language)
        case .request(let t): guard awake else { return }; if call.isTyping() { return leave() }; ownVoice = ear.isOwn(t); forget(); call.submit(t, language)
        case .stop: guard awake else { return }; forget(); call.stop()
        case .dropped: guard awake else { return }; forget(); call.dropped()
        case .microphone, .problem: break
        }
    }
}

@MainActor protocol TakesKeys: AnyObject {
    /// Again and again while listening goes on: only the first call takes the keys.
    func start(enter: @escaping () -> Void, escape: @escaping () -> Void)
    func stop()
}
/// Return and Escape from any app, only while a request without a key is being heard.
@MainActor final class ListeningKeys: TakesKeys {
    private static let sign: OSType = 0x474C4448 // GLDH
    private var hot: [EventHotKeyRef] = [], handler: EventHandlerRef?, enter: () -> Void = {}, escape: () -> Void = {}
    func start(enter: @escaping () -> Void, escape: @escaping () -> Void) {
        self.enter = enter; self.escape = escape
        guard hot.isEmpty else { return }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetEventDispatcherTarget(), { _, e, me in
                var id = EventHotKeyID()
                GetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                guard id.signature == 0x474C4448, let me else { return OSStatus(eventNotHandledErr) }
                MainActor.assumeIsolated { let k = Unmanaged<ListeningKeys>.fromOpaque(me).takeUnretainedValue(); id.id == 1 ? k.enter() : k.escape() }
                return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        for (i, k) in [kVK_Return, kVK_Escape].enumerated() {
            var ref: EventHotKeyRef?
            if RegisterEventHotKey(UInt32(k), 0, EventHotKeyID(signature: Self.sign, id: UInt32(i + 1)), GetEventDispatcherTarget(), 0, &ref) == noErr, let ref { hot.append(ref) }
        }
    }
    func stop() { hot.forEach { UnregisterEventHotKey($0) }; hot = [] }
}
