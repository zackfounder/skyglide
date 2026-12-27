import AVFoundation
import GlideKit
import Speech
import XCTest
@testable import GlideVoice

/// Plays samples in real time, like a microphone would. The live microphone is never opened in these tests.
private final class FakeSource: AudioSource, @unchecked Sendable {
    let samples: [Float], rate: Double, startDelay: TimeInterval
    private let queue = DispatchQueue(label: "fake"), lock = NSLock()
    private var timer: DispatchSourceTimer?, position = 0, on = false
    private(set) var starts = 0, stops = 0, ended = XCTestExpectation(description: "audio ended")
    init(_ samples: [Float], rate: Double, startDelay: TimeInterval = 0) { self.samples = samples; self.rate = rate; self.startDelay = startDelay }
    var isOn: Bool { lock.withLock { on } }
    func prewarm() {}
    func start(_ sink: @escaping @Sendable (AudioChunk) -> Void) throws {
        Thread.sleep(forTimeInterval: startDelay)
        lock.withLock { on = true; starts += 1; position = 0 }
        let step = Int(rate * 0.02), t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 0.02, leeway: .milliseconds(1))
        t.setEventHandler { [self] in
            guard position < samples.count else { ended.fulfill(); t.cancel(); return }
            let end = min(samples.count, position + step)
            sink(AudioChunk(samples: Array(samples[position..<end]), sampleRate: rate)); position = end
        }
        timer = t; t.resume()
    }
    func stop() { timer?.cancel(); queue.sync {}; lock.withLock { on = false; stops += 1 } }
}
private final class FakeRecogniser: Recogniser, @unchecked Sendable {
    var startDelay = 0.0, stuck = false, error: SpeechFailure?
    private(set) var heard = 0
    func problem(_ language: Language) async -> SpeechFailure? { nil }
    func prewarm(_ language: Language) async {}
    func transcribe(_ audio: AsyncStream<AudioChunk>, language: Language, partial: @escaping @Sendable (String) -> Void) async throws -> String {
        if let error { throw error }
        try await Task.sleep(for: .seconds(startDelay))
        partial("open")
        for await c in audio { heard += c.samples.count }
        if stuck { try await Task.sleep(for: .seconds(30)) }
        try Task.checkCancellation()
        return "open notes"
    }
}
private final class Box<T>: @unchecked Sendable { private let lock = NSLock(); private var v: [T] = []; func add(_ x: T) { lock.withLock { v.append(x) } }; var all: [T] { lock.withLock { v } } }
/// The first call of a hold is the real one, slow to end. Later calls are drafts. The text depends on how many stretches of sound it was given.
private final class Drafter: Recogniser, @unchecked Sendable {
    let words: [String], mainDelay: Double, main: String?; private let lock = NSLock(); private var calls = 0
    init(words: [String], mainDelay: Double, main: String?) { self.words = words; self.mainDelay = mainDelay; self.main = main }
    func problem(_ language: Language) async -> SpeechFailure? { nil }
    func prewarm(_ language: Language) async {}
    func canDraft(_ language: Language) async -> Bool { true }
    func transcribe(_ audio: AsyncStream<AudioChunk>, language: Language, partial: @escaping @Sendable (String) -> Void) async throws -> String {
        let isMain = lock.withLock { calls += 1; return calls == 1 }
        var stretches = 0, loud = false
        for await c in audio { let now = c.samples.contains { abs($0) > 0.1 }; if now, !loud { stretches += 1 }; loud = now }
        let text = stretches == 0 ? "" : words[min(stretches, words.count) - 1]
        try await Task.sleep(for: .seconds(isMain ? mainDelay : 0.03))
        return isMain ? main ?? text : text
    }
}
private struct Heard { var levels = 0, partials: [String] = [], finals: [String] = [], failures: [String] = [], endedAt = Date() }
private func collect(_ s: AsyncStream<SpeechEvent>) -> Task<Heard, Never> {
    Task {
        var h = Heard()
        for await e in s {
            switch e {
            case .level: h.levels += 1
            case .partial(let t): h.partials.append(t)
            case .final(let t): h.finals.append(t); h.endedAt = Date()
            case .failed(let t): h.failures.append(t); h.endedAt = Date()
            }
        }
        return h
    }
}

final class LiveSpeechTests: XCTestCase {
    private let second = [Float](repeating: 0.1, count: 16000)
    /// The last words can arrive a moment before the microphone is off. It has a second for it.
    private func off(_ s: FakeSource, line: UInt = #line) async { for _ in 0..<100 where s.isOn { try? await Task.sleep(for: .milliseconds(10)) }; XCTAssertFalse(s.isOn, line: line) }

    func testAudioCapturedWhileTheRecogniserLoadsIsKept() async throws {
        let source = FakeSource(second, rate: 16000), r = FakeRecogniser(); r.startDelay = 0.6
        let speech = LiveSpeech(source: source, recogniser: r, tail: 0)
        let events = collect(speech.start(language: .en, privateMode: true))
        await fulfillment(of: [source.ended], timeout: 5)
        await speech.finish()
        let h = await events.value
        XCTAssertEqual(r.heard, 16000)
        XCTAssertEqual(h.finals, ["open notes"]); XCTAssertEqual(h.partials, ["open"]); XCTAssertEqual(h.failures, [])
        XCTAssertTrue((28...31).contains(h.levels), "\(h.levels) levels in one second")
        await off(source)
    }
    func testCancelEndsWithNoFinalAndClosesTheMicrophone() async throws {
        let source = FakeSource(second, rate: 16000), speech = LiveSpeech(source: source, recogniser: FakeRecogniser())
        let events = collect(speech.start(language: .en, privateMode: false))
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(source.isOn)
        await speech.cancel()
        let h = await events.value
        XCTAssertEqual(h.finals, []); XCTAssertEqual(h.failures, [])
        try await Task.sleep(for: .milliseconds(100))
        await off(source)
    }
    func testANewHoldReplacesTheOldOne() async throws {
        let source = FakeSource(second, rate: 16000), speech = LiveSpeech(source: source, recogniser: FakeRecogniser(), tail: 0)
        let first = collect(speech.start(language: .en, privateMode: false))
        try await Task.sleep(for: .milliseconds(100))
        let next = collect(speech.start(language: .fr, privateMode: false))
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(source.isOn)
        await speech.finish()
        let a = await first.value, b = await next.value
        XCTAssertEqual(a.finals, []); XCTAssertEqual(b.finals, ["open notes"])
        await off(source)
    }
    /// The key goes down again before the text of the first request is there.
    func testARequestThatIsStillBeingReadSurvivesTheNextPress() async throws {
        for stop in [false, true] {
            let source = FakeSource(second, rate: 16000), r = FakeRecogniser(), speech = LiveSpeech(source: source, recogniser: r, tail: 0); r.startDelay = 0.3
            let first = collect(speech.start(language: .en, privateMode: false)); try await Task.sleep(for: .milliseconds(100)); await speech.finish()
            let next = collect(speech.start(language: .en, privateMode: false)); try await Task.sleep(for: .milliseconds(60))
            if stop { await speech.cancelAll() } else { await speech.cancel() }      // a mere tap
            let a = await first.value, b = await next.value
            XCTAssertEqual(a.finals, stop ? [] : ["open notes"]); XCTAssertEqual(b.finals, []); await off(source)
        }
    }
    func testVeryShortTapWithASlowMicrophone() async throws {
        let source = FakeSource(second, rate: 16000, startDelay: 0.3), speech = LiveSpeech(source: source, recogniser: FakeRecogniser(), tail: 0)
        let events = collect(speech.start(language: .en, privateMode: false))
        await speech.finish()
        let h = await events.value
        XCTAssertEqual(h.finals.count, 1)
        try await Task.sleep(for: .milliseconds(100))
        await off(source)
    }
    func testStuckRecogniserStillAnswers() async throws {
        let r = FakeRecogniser(); r.stuck = true
        let speech = LiveSpeech(source: FakeSource(second, rate: 16000), recogniser: r, tail: 0, finalTimeout: 0.3)
        let events = collect(speech.start(language: .en, privateMode: false))
        try await Task.sleep(for: .milliseconds(200))
        await speech.finish()
        let h = await events.value
        XCTAssertEqual(h.finals, ["open"])
    }
    func testAForgottenMicrophoneClosesItself() async throws {
        let source = FakeSource(second, rate: 16000), speech = LiveSpeech(source: source, recogniser: FakeRecogniser(), tail: 0, maxDuration: 0.3)
        let h = await collect(speech.start(language: .en, privateMode: false)).value
        XCTAssertEqual(h.finals.count, 1)
        try await Task.sleep(for: .milliseconds(100))      // the words come first, then the hardware goes off
        await off(source)
    }
    func testErrorsAreReportedInTheUsersLanguage() async throws {
        let r = FakeRecogniser(); r.error = .notInstalled
        let source = FakeSource(second, rate: 16000), speech = LiveSpeech(source: source, recogniser: r)
        let h = await collect(speech.start(language: .fr, privateMode: false)).value
        XCTAssertEqual(h.failures, [SpeechFailure.notInstalled.message(.fr)])
        try await Task.sleep(for: .milliseconds(100))
        await off(source)
    }

    // MARK: Early answers
    /// Loud for each `true`, near silence for each `false`, a tenth of a second each.
    private func sound(_ s: String) -> [Float] { s.flatMap { c in (0..<1600).map { _ in c == "x" ? Float.random(in: -0.3...0.3) : Float.random(in: -0.001...0.001) } } }
    /// Runs one hold and lets go once the whole sound has played.
    private func hold(_ s: String, _ l: Language = .en, words: [String], mainDelay: Double = 0.6, main: String? = nil, allow: Bool = true) async -> (Heard, released: Date, told: [(String, Bool)], agreed: [Bool], beforeRelease: Int) {
        let source = FakeSource(sound(s), rate: 16000), r = Drafter(words: words, mainDelay: mainDelay, main: main), speech = LiveSpeech(source: source, recogniser: r)
        let told = Box<(String, Bool)>(), agreed = Box<Bool>()
        let lane = FastInstantLane(apps: { ["Notes"] })
        speech.mayAnswerEarly = { allow && lane.isHarmless($0, language: $1) }
        speech.onRelease = { told.add(($0, $1)) }; speech.onEarlyChecked = { agreed.add($0) }
        let events = collect(speech.start(language: l, privateMode: true))
        await fulfillment(of: [source.ended], timeout: 10)
        let before = told.all.count, released = Date()
        await speech.finish(); await speech.finish()                                  // the app may call it twice
        let h = await events.value
        try? await Task.sleep(for: .seconds(mainDelay + 0.3))                          // time for a second answer, which must not come
        await off(source)
        return (h, released, told.all, agreed.all, before)
    }
    func testAFinishedCommandIsAnsweredFromTheDraftAndOnlyOnce() async {
        for (l, text) in [(Language.en, "Open Notes."), (.fr, "Ouvre Notes")] {
            let r = await hold("xxxx...", l, words: [text])
            XCTAssertEqual(r.0.finals, [text]); XCTAssertEqual(r.0.failures, [])
            XCTAssertLessThan(r.0.endedAt.timeIntervalSince(r.released), 0.3, "the normal final text takes 0.6 s here")
            XCTAssertEqual(r.agreed, [true]); XCTAssertEqual(r.beforeRelease, 0, "nothing may leave while the key is down")
            XCTAssertEqual(r.told.map(\.0), [text]); XCTAssertEqual(r.told.map(\.1), [true])
        }
    }
    func testADifferentFinalTextNeverMakesASecondAnswer() async {
        let r = await hold("xxxx...", words: ["Open Notes"], main: "Open Safari")
        XCTAssertEqual(r.0.finals, ["Open Notes"]); XCTAssertEqual(r.agreed, [false])
    }
    func testNothingIsAnsweredEarlyWhenTheSentenceWentOn() async {
        for (l, first, whole) in [(Language.en, "Open Notes", "Open Notes and write hello"), (.fr, "Ouvre Notes", "Ouvre Notes et écris bonjour")] {
            for s in ["xxxx..xxxx...", "xxxx....xxxx...", "xxxx...xx"] {               // a pause, then more words, also right up to the release
                let r = await hold(s, l, words: [first, whole])
                XCTAssertEqual(r.0.finals, [whole], s); XCTAssertEqual(r.agreed, [], s)
                XCTAssertGreaterThan(r.0.endedAt.timeIntervalSince(r.released), 0.5, "it waited for the final text")
                XCTAssertFalse(r.told.contains { $0.0 == first && $0.1 }, "the beginning is never called complete")
            }
        }
    }
    func testASentenceForTheModelWaitsButIsToldEarly() async {
        let r = await hold("xxxx...", words: ["Write to Marie"])
        XCTAssertEqual(r.0.finals, ["Write to Marie"]); XCTAssertGreaterThan(r.0.endedAt.timeIntervalSince(r.released), 0.5)
        XCTAssertEqual(r.told.last?.0, "Write to Marie"); XCTAssertEqual(r.told.last?.1, true)
        let no = await hold("xxxx...", words: ["Open Notes"], allow: false)
        XCTAssertEqual(no.0.finals, ["Open Notes"]); XCTAssertEqual(no.agreed, [])
    }
    func testVoiceTracker() {
        func track(_ parts: [(ms: Int, level: Float)]) -> VoiceTracker {
            var t = VoiceTracker()
            for p in parts { t.add(AudioChunk(samples: (0..<p.ms * 16).map { $0 % 2 == 0 ? p.level : -p.level }, sampleRate: 16000)) }
            return t
        }
        let voice: Float = 0.3, room: Float = 0.002, soft: Float = 0.03
        XCTAssertFalse(track([(500, 0.001)]).heardVoice)
        XCTAssertEqual(track([(400, voice), (200, room)]).silence, 0.2, accuracy: 0.011)
        XCTAssertEqual(track([(400, voice), (200, room), (20, voice)]).stretch, 1)                  // the click of the key
        XCTAssertTrue(track([(400, voice), (200, room), (20, voice)]).isUnsure)
        XCTAssertEqual(track([(400, voice), (200, room), (60, voice)]).stretch, 2)                  // a word
        XCTAssertEqual(track([(400, voice), (90, room), (10, soft)]).stretch, 2)                    // the t of "notes"
        XCTAssertEqual(track([(400, voice), (300, soft)]).silence, 0, accuracy: 0.001)              // a soft ending is still voice
    }

    func testRingKeepsOrderAcrossWrapAround() {
        let ring = SampleRing(capacity: 10)
        var next: Float = 0
        for _ in 0..<5 {
            var block = (0..<7).map { _ -> Float in next += 1; return next }
            block.withUnsafeMutableBytes { raw in
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: 28, mData: raw.baseAddress))
                ring.write(&list, frames: 7)
            }
            XCTAssertEqual(ring.drain(), Array(stride(from: next - 6, through: next, by: 1)))
        }
        XCTAssertEqual(ring.drain(), [])
    }
    func testResamplingKeepsTheLength() throws {
        let c = ChunkConverter(to: AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!)
        var frames = 0
        for _ in 0..<100 { frames += Int(c.convert(AudioChunk(samples: [Float](repeating: 0.2, count: 480), sampleRate: 48000))?.frameLength ?? 0) }
        frames += Int(c.finish()?.frameLength ?? 0)
        XCTAssertEqual(Double(frames), 16000, accuracy: 40)
    }
    func testUtteranceJoiner() {
        var j = UtteranceJoiner()
        XCTAssertEqual(j.add("open", utteranceEnded: false), "open")
        XCTAssertEqual(j.add("open notes", utteranceEnded: true), "open notes")
        XCTAssertEqual(j.add("and", utteranceEnded: false), "open notes and")
        XCTAssertEqual(j.add("open notes and write", utteranceEnded: false), "open notes and write")
    }
}

/// Real recogniser, audio made by `say -o`. Skips when the model or permission is missing. Never prompts or downloads.
final class SpeechFromFileTests: XCTestCase {
    private func samples(_ text: String, voice: String) throws -> ([Float], Double) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("glide-\(UUID().uuidString).aiff")
        defer { try? FileManager.default.removeItem(at: url) }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/say"); p.arguments = ["-v", voice, "-o", url.path, text]
        try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0, let file = try? AVAudioFile(forReading: url), file.length > 0,
              let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else { throw XCTSkip("voice \(voice) is missing") }
        try file.read(into: b)
        return (Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength))), file.processingFormat.sampleRate)
    }
    /// Leave no language reservation behind for the test runner.
    override func tearDown() async throws {
        if #available(macOS 26.0, *) { for l in await AssetInventory.reservedLocales { await AssetInventory.release(reservedLocale: l) } }
    }
    private func run(_ language: Language, voice: String, _ cases: [(say: String, words: [String], action: Action?)]) async throws {
        let r = BestRecogniser()
        if let p = await r.problem(language) { throw XCTSkip("speech \(language.rawValue): \(p)") }
        let lane = FastInstantLane(apps: { ["Notes", "Safari"] })
        var delays: [Double] = []
        for c in cases {
            let (audio, rate) = try samples(c.say, voice: voice)
            let source = FakeSource(audio, rate: rate), speech = LiveSpeech(source: source, recogniser: r)
            await speech.prewarm(language)
            let events = collect(speech.start(language: language, privateMode: true))
            await fulfillment(of: [source.ended], timeout: 30)
            let released = Date()
            await speech.finish()
            let h = await events.value
            let ms = h.endedAt.timeIntervalSince(released) * 1000
            delays.append(ms)
            print("MEASURED speech \(language.rawValue): end of audio to final \(Int(ms)) ms, \(h.partials.count) partials, \"\(h.finals.first ?? h.failures.first ?? "")\"")
            XCTAssertEqual(h.finals.count, 1, "\(h.failures)")
            let text = Phrase.normal(h.finals.first ?? "")
            for w in c.words { XCTAssertTrue(text.contains(w), "\"\(text)\" should contain \(w)") }
            if let a = c.action { XCTAssertEqual(lane.match(h.finals.first ?? "", language: language, snapshot: nil), a) }
        }
        let sorted = delays.sorted()
        print("MEASURED speech \(language.rawValue) summary: median \(Int(sorted[sorted.count / 2])) ms, max \(Int(sorted.last!)) ms, n \(sorted.count), includes the 80 ms tail")
        XCTAssertLessThan(sorted[sorted.count / 2], 2500)
    }

    /// The real recogniser must never answer with the beginning of a longer sentence, however long the pause in the middle.
    func testAPauseInTheMiddleNeverActsOnTheBeginning() async throws {
        let r = BestRecogniser(), lane = FastInstantLane(apps: { ["Notes", "Safari", "Mail"] })
        var early = 0
        for (l, voice, say, word) in [(Language.en, "Samantha", "Open Notes [[slnc 250]] and write hello", "hello"), (.en, "Samantha", "Open Safari [[slnc 500]] then open Mail", "mail"),
                                      (.fr, "Jacques", "Ouvre l'application Notes [[slnc 250]] et écris bonjour", "bonjour"), (.fr, "Jacques", "Passe sur Mail [[slnc 500]] et lis le premier message", "message")] {
            if let p = await r.problem(l) { throw XCTSkip("speech \(l.rawValue): \(p)") }
            let (audio, rate) = try samples(say, voice: voice), source = FakeSource(audio, rate: rate), speech = LiveSpeech(source: source, recogniser: r)
            speech.mayAnswerEarly = { lane.isHarmless($0, language: $1) }
            let said = Box<String>()
            speech.onRelease = { t, whole in if whole { said.add(t) } }
            await speech.prewarm(l)
            let events = collect(speech.start(language: l, privateMode: true))
            await fulfillment(of: [source.ended], timeout: 30)
            await speech.finish()
            let h = await events.value
            print("MEASURED pause \(l.rawValue): \"\(h.finals.first ?? "")\"")
            XCTAssertEqual(h.finals.count, 1); XCTAssertTrue(Phrase.normal(h.finals.first ?? "").contains(word), h.finals.first ?? "")
            for t in said.all { XCTAssertTrue(Phrase.normal(t).contains(word), t); early += 1 }
        }
        print("MEASURED pause: \(early) of 4 whole sentences were ready before the final text")
    }

    func testEnglish() async throws {
        try await run(.en, voice: "Samantha", [
            ("Open Notes", ["open", "notes"], .openApp("Notes")),
            ("Scroll down a little bit please", ["scroll down"], .scroll(element: nil, lines: 4)),
            ("Switch to Safari", ["switch", "safari"], .switchTo("Safari")),
            ("Find the last email from Marie and write a short reply saying I will be there on Friday", ["email", "reply", "friday"], nil),
            ("Create a new note with the title groceries", ["new note", "groceries"], nil),
        ])
    }
    func testFrench() async throws {
        try await run(.fr, voice: "Jacques", [
            ("Ouvre Notes", ["notes"], .openApp("Notes")),
            ("Descends un peu s'il te plaît", ["un peu"], .scroll(element: nil, lines: 4)),
            ("Clique sur le bouton nouveau document", ["clique", "nouveau document"], nil),
            ("Trouve le dernier message de Marie et prépare une réponse courte pour vendredi", ["dernier message", "reponse", "vendredi"], nil),
            ("Crée une nouvelle note avec le titre courses", ["nouvelle note", "course"], nil),   // "course" and "courses" sound the same
        ])
    }

    /// A long request is read at its pauses while the key is still down, and the final text still decides.
    func testDraftsAreToldWhileTheKeyIsDown() async throws {
        let loud = [Float](repeating: 0.2, count: 16000 * 7), rest = [Float](repeating: 0, count: 16000 * 7 / 10), more = [Float](repeating: 0.2, count: 8000)
        let source = FakeSource(loud + rest + more + rest, rate: 16000), speech = LiveSpeech(source: source, recogniser: Drafter(words: ["open notes", "open notes and write"], mainDelay: 0.05, main: "final words"), tail: 0)
        let told = Box<String>(); speech.onDraft = { t, settled, _ in told.add((settled ? "settled " : "draft ") + t) }
        let events = collect(speech.start(language: .en, privateMode: false))
        await fulfillment(of: [source.ended], timeout: 12); let before = told.all
        XCTAssertTrue(before.contains("settled open notes"), "\(before)"); XCTAssertEqual(before.last, "settled open notes and write")
        await speech.finish(); let h = await events.value
        XCTAssertEqual(h.finals, ["final words"]); XCTAssertEqual(told.all, before, "nothing after the key is up")
    }
}
