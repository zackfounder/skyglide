import AVFoundation
import Foundation
import GlideKit
import Speech

/// Hold to talk speech. Both modes run fully on the device, so `privateMode` changes nothing here: there is no cloud path.
///
/// Permissions: Microphone (NSMicrophoneUsageDescription). Speech Recognition (NSSpeechRecognitionUsageDescription) is needed
/// for the older recogniser on macOS 14 and 15. `start` never prompts: it reports `.failed` when something is missing.
///
/// Events: `.level` about 30 per second, `.partial` as words arrive, then exactly one `.final` or `.failed`, and the stream ends.
/// `.final("")` means nothing was heard. A cancelled stream ends with neither.
public final class LiveSpeech: SpeechInput, @unchecked Sendable {
    private let source: any AudioSource, recogniser: any Recogniser
    private let tail: TimeInterval, finalTimeout: TimeInterval, maxDuration: TimeInterval
    private let audioQueue = DispatchQueue(label: "glide.audio", qos: .userInteractive)
    private let lock = NSLock()
    private var current: Session?, earlier: [Session] = []           // let go already, and still being read

    /// Says whether a finished sentence may be answered from its draft (see `Session.draftIfQuiet`). Set once, before use.
    /// Without it every answer waits for the normal final text.
    public var mayAnswerEarly: (@Sendable (String, Language) -> Bool)?
    /// What was heard when the key was let go. `complete` is true when it covers everything that was said. Otherwise it is only
    /// the beginning, and a second call with the whole follows if it is ready before the final text. Never act on it: `.final` decides.
    public var onRelease: (@Sendable (_ text: String, _ complete: Bool) -> Void)?
    /// What has been said so far, while the key is still down. `settled` is true when the voice has really paused after it, not only taken a breath.
    /// More may follow, so never do anything with it that the final text could take back.
    public var onDraft: (@Sendable (_ text: String, _ settled: Bool, Language) -> Void)?
    /// The voice has been quiet for so long after these words that the last name is over.
    public var onPause: (@Sendable (_ text: String, Language) -> Void)?
    /// After an early answer, whether the normal final text agreed. For the speed log, no words.
    public var onEarlyChecked: (@Sendable (_ agreed: Bool) -> Void)?

    /// `tail` keeps listening a moment after release, because people let go on the last syllable. It ends sooner when the voice had already stopped.
    public convenience init(tail: TimeInterval = 0.08) { self.init(source: Microphone(), recogniser: BestRecogniser(), tail: tail) }

    init(source: any AudioSource, recogniser: any Recogniser, tail: TimeInterval = 0.08, finalTimeout: TimeInterval = 3, maxDuration: TimeInterval = 120) {
        self.source = source; self.recogniser = recogniser; self.tail = tail; self.finalTimeout = finalTimeout; self.maxDuration = maxDuration
    }

    // MARK: Setup, for launch and onboarding

    /// Call at launch and when the language changes. Loads the model and prepares the audio engine. The microphone stays off.
    public func prewarm(_ language: Language) async {
        audioQueue.async { [source] in source.prewarm() }
        await recogniser.prewarm(language)
    }
    /// Nil when ready, else a sentence for the user. Never prompts.
    public func problem(_ language: Language) async -> String? {
        if !Microphone.authorized { return SpeechFailure.noMicrophonePermission.message(language) }
        return await recogniser.problem(language)?.message(language)
    }
    /// Shows the system prompts that are still undecided. Onboarding only.
    public static func requestPermissions() async -> Bool {
        let mic = await AVCaptureDevice.requestAccess(for: .audio)
        if #available(macOS 26.0, *) { return mic }
        let speech = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) } }
        return mic && speech
    }
    /// Downloads Apple's speech model for a language when it is missing. Onboarding only, after the user agreed.
    public static func installModel(_ language: Language) async throws {
        if #available(macOS 26.0, *) { try await AnalyzerRecogniser.install(language) }
    }

    // MARK: SpeechInput

    public func start(language: Language, privateMode: Bool) -> AsyncStream<SpeechEvent> {
        let (stream, events) = AsyncStream.makeStream(of: SpeechEvent.self)
        let session = Session(language: language, events: events, recogniser: recogniser)
        session.mayAnswerEarly = mayAnswerEarly; session.onRelease = onRelease; session.onDraft = onDraft; session.onPause = onPause
        // A request that was just spoken is read to its end. One whose key never went up is replaced.
        let old = lock.withLock { () -> Session? in defer { current = session }; if let c = current, c.isReleased { earlier.append(c) }; return current }
        if let old { if !old.isReleased { old.cancel() }; closeMicrophone(old) }
        events.onTermination = { [weak self, weak session] reason in
            guard case .cancelled = reason, let session else { return }   // the consumer walked away
            session.cancel()
            self?.closeMicrophone(session)
        }
        // Audio first. It queues in the session until the recogniser is ready, so no captured word is lost.
        audioQueue.async { [weak self, source] in
            guard session.isOpen else { return }
            do {
                session.microphoneOn = true
                try source.start { session.hear($0) }
            } catch {
                session.microphoneOn = false
                session.fail(((error as? SpeechFailure) ?? .noMicrophone).message(language))
                self?.forget(session)
            }
        }
        let work = Task(priority: .userInitiated) { [weak self, recogniser] in
            do {
                let text = try await recogniser.transcribe(session.audio, language: language) { session.partial($0) }
                if let early = session.early { self?.onEarlyChecked?(Phrase.normal(early) == Phrase.normal(text)) }
                session.succeed(text)
            } catch is CancellationError {
                session.cancel()
            } catch {
                session.fail(((error as? SpeechFailure) ?? .unavailable).message(language))
            }
            self?.closeMicrophone(session)
            self?.forget(session)
            Task.detached { await recogniser.prewarm(language) }     // ready for the next hold
        }
        session.setWork(work)
        Task { [weak self, maxDuration] in
            try? await Task.sleep(for: .seconds(maxDuration))
            if session.isOpen { await self?.finish(session) }
        }
        return stream
    }

    public func finish() async {
        guard let session = lock.withLock({ current }) else { return }
        await finish(session)
    }
    public func cancel() async {
        guard let session = lock.withLock({ () -> Session? in defer { current = nil }; return current }) else { return }
        session.cancel()
        closeMicrophone(session)
    }
    /// Stop: what was said before and is still being read goes too.
    public func cancelAll() async {
        let all = lock.withLock { () -> [Session] in defer { earlier = [] }; return earlier }
        for s in all { s.cancel(); closeMicrophone(s) }
        await cancel()
    }

    /// Safe to call twice for one hold.
    private func finish(_ session: Session) async {
        guard session.release() else { return }
        let until = ProcessInfo.processInfo.systemUptime + tail
        while !session.voiceIsOver, case let left = until - ProcessInfo.processInfo.systemUptime, left > 0 { try? await Task.sleep(for: .seconds(min(left, 0.01))) }
        closeMicrophone(session)
        Task { [finalTimeout] in
            try? await Task.sleep(for: .seconds(finalTimeout))
            session.giveUpWaiting()
        }
    }
    private func closeMicrophone(_ session: Session) {
        audioQueue.async { [source] in
            // Another hold may own the microphone by now: only its owner may close it.
            // The words first: turning the hardware off takes time and nobody should wait for it.
            let mine = session.microphoneOn
            if mine { source.drain() }
            session.endAudio()
            if mine { session.microphoneOn = false; source.stop(); source.prewarm() }
        }
    }
    private func forget(_ session: Session) { lock.withLock { if current === session { current = nil }; earlier.removeAll { $0 === session } } }
}

/// One hold of the key.
private final class Session: @unchecked Sendable {
    let audio: AsyncStream<AudioChunk>
    var microphoneOn = false                                         // only touched on LiveSpeech.audioQueue
    private let audioFeed: AsyncStream<AudioChunk>.Continuation, events: AsyncStream<SpeechEvent>.Continuation
    private let language: Language, lock = NSLock()
    private var meter = LevelMeter(), last = "", open = true, work: Task<Void, Never>?
    private let recogniser: any Recogniser
    private var voice = VoiceTracker(), chunks: [AudioChunk] = [], seconds = 0.0, released = false, ended = false
    private var draft: (stretch: Int, text: String?)?, drafts = 0, answered: String?, toldWhole = false
    var mayAnswerEarly: (@Sendable (String, Language) -> Bool)?, onRelease: (@Sendable (String, Bool) -> Void)?, onDraft: (@Sendable (String, Bool, Language) -> Void)?, onPause: (@Sendable (String, Language) -> Void)?
    private var drafting = 0

    init(language: Language, events: AsyncStream<SpeechEvent>.Continuation, recogniser: any Recogniser) {
        self.language = language; self.events = events; self.recogniser = recogniser
        (audio, audioFeed) = AsyncStream.makeStream(of: AudioChunk.self)
    }
    var isReleased: Bool { lock.withLock { released } }
    var isOpen: Bool { lock.withLock { open } }
    func setWork(_ t: Task<Void, Never>) { if lock.withLock({ work = t; return !open }) { t.cancel() } }
    func hear(_ chunk: AudioChunk) {
        audioFeed.yield(chunk)
        let levels = lock.withLock { () -> [Double] in
            guard open else { return [] }
            voice.add(chunk)
            if seconds < Self.longest { chunks.append(chunk) }
            seconds += Double(chunk.samples.count) / chunk.sampleRate
            return released ? [] : meter.add(chunk)                 // after release nothing may queue up in front of the final text
        }
        levels.forEach { events.yield(.level($0)) }
        draftIfQuiet()
    }
    func endAudio() { audioFeed.finish(); lock.withLock { ended = true }; answerEarly() }

    // MARK: Draft
    // Apple's recogniser gives a short sentence no text at all until the audio ends, then all its words in one burst, so a "stable
    // partial" does not exist and the first words of a burst look like a whole command. Instead, once the voice has paused, a second
    // recogniser reads everything said so far as if it were over. If the key is let go and nothing more was said, that is the whole
    // sentence, read to its end. If the voice goes on, the draft is thrown away. The main recogniser is never disturbed.
    // A long request is read again at every pause too, one reading at a time, so that work on it can begin before it is over.
    static let pause = 0.1, short = 6.0, longest = 40.0, mostDrafts = 14, settled = 0.2
    /// The voice stopped well before now, so there is no last syllable to wait for.
    var voiceIsOver: Bool { lock.withLock { voice.heardVoice && !voice.isUnsure && voice.silence >= 0.12 } }

    private func draftIfQuiet() {
        guard mayAnswerEarly != nil || onRelease != nil || onDraft != nil else { return }
        let job: (Int, [AudioChunk])? = lock.withLock {
            guard open, !ended, voice.heardVoice, !voice.isUnsure, voice.silence >= Self.pause, seconds < Self.longest, drafts < Self.mostDrafts, drafting == 0 || seconds < Self.short, draft?.stretch != voice.stretch else { return nil }
            drafts += 1; drafting += 1; draft = (voice.stretch, nil)
            return (voice.stretch, chunks)
        }
        guard let (stretch, heard) = job else { return }
        Task(priority: .userInitiated) { [self] in
            defer { lock.withLock { drafting -= 1 } }
            guard await recogniser.canDraft(language) else { return }
            let (audio, feed) = AsyncStream.makeStream(of: AudioChunk.self)
            heard.forEach { feed.yield($0) }; feed.finish()
            guard let text = try? await recogniser.transcribe(audio, language: language, partial: { _ in }), !text.isEmpty else { return }
            lock.withLock { if draft?.stretch == stretch { draft = (stretch, text) } }
            answerEarly()
            Task { await tell(text, after: stretch) }
            await recogniser.prewarm(language)                       // for the next pause of this hold
        }
    }
    /// Tells the draft at once, and once more when the voice stays quiet after it.
    private func tell(_ text: String, after stretch: Int) async {
        guard let onDraft else { return }
        var told = false, settled = false
        while true {
            let (on, quiet, long) = lock.withLock { (open && !released && !ended, voice.stretch == stretch && voice.silence >= Self.settled, voice.stretch == stretch && voice.silence >= Quiet.long) }
            guard on else { return }
            if quiet, !settled { settled = true; told = true; onDraft(text, true, language) }
            if long { onPause?(text, language); return }
            if !told { told = true; onDraft(text, false, language) }
            guard lock.withLock({ voice.stretch == stretch }) else { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }
    /// The draft, when nothing was said after it. Call with the lock held.
    private var wholeDraft: String? { draft?.stretch == voice.stretch && !voice.isUnsure ? draft?.text : nil }
    /// False when the key was already let go.
    func release() -> Bool {
        let over = voiceIsOver
        guard let (text, whole) = lock.withLock({ () -> (String, Bool)? in
            guard !released else { return nil }
            released = true
            let whole = over ? wholeDraft : nil
            toldWhole = whole != nil
            return (whole ?? last, whole != nil)
        }) else { return false }
        if !text.isEmpty { onRelease?(text, whole) }
        return true
    }
    /// Only after the key was let go and the last sound was heard.
    private func answerEarly() {
        guard let (text, told) = lock.withLock({ () -> (String, Bool)? in
            guard released, ended, open, let t = wholeDraft else { return nil }
            defer { toldWhole = true }
            return (t, toldWhole)
        }) else { return }
        if !told { onRelease?(text, true) }
        guard let may = mayAnswerEarly, may(text, language) else { return }
        lock.withLock { if open { answered = text } }
        succeed(text)
    }
    var early: String? { lock.withLock { answered } }
    func partial(_ text: String) {
        guard lock.withLock({ () -> Bool in guard open, text != last, !text.isEmpty else { return false }; last = text; return true }) else { return }
        events.yield(.partial(text))
        // The older recogniser cannot read ahead. There, words that stand still through a pause are the draft.
        guard let onDraft else { return }
        Task { [self] in
            guard await !recogniser.canDraft(language) else { return }
            try? await Task.sleep(for: .seconds(Self.settled))
            if lock.withLock({ open && !released && last == text && !voice.isUnsure && voice.silence >= Self.settled }) { onDraft(text, true, language) }
        }
    }
    private func close(_ event: SpeechEvent?) {
        guard lock.withLock({ () -> Bool in defer { open = false }; return open }) else { return }
        if let event { events.yield(event) }
        events.finish()
    }
    func succeed(_ text: String) { close(.final(text)) }
    func fail(_ message: String) { close(.failed(message)); audioFeed.finish() }
    func cancel() { close(nil); audioFeed.finish(); lock.withLock { work }?.cancel() }
    /// The recogniser is stuck: what we heard so far is better than nothing.
    func giveUpWaiting() {
        guard isOpen else { return }
        let text = lock.withLock { last }
        close(text.isEmpty ? .failed(SpeechFailure.unavailable.message(language)) : .final(text))
        lock.withLock { work }?.cancel()
    }
}
