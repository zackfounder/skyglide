import GlideKit
import XCTest
@testable import GlideVoice

/// What the app does with the events of the listener. Fake sound, fake recogniser, and no key is really taken.
@MainActor final class HandsFreeWiringTests: XCTestCase {
    private final class Keys: TakesKeys {
        var taken = false, enter: () -> Void = {}, escape: () -> Void = {}
        func start(enter: @escaping () -> Void, escape: @escaping () -> Void) { taken = true; self.enter = enter; self.escape = escape }
        func stop() { taken = false }
    }
    private final class App { var asking = false, typing = false, talking = false, lines: [String] = [] }
    private var app = App(), keys = Keys(), script = Script(), ear: WakeListener!, free: HandsFree!

    private func make(source: @escaping () -> any AudioSource = { NoSource() }, busy: @escaping @Sendable () -> Bool = { false }) {
        app = App(); keys = Keys(); script = Script(); let a = app
        ear = WakeListener(make: source, reader: script)
        free = HandsFree(.init(isAsking: { a.asking }, isTyping: { a.typing }, listening: { _, _ in a.talking = true; a.typing = false }, prepare: { _, _ in },
                               dropped: { a.talking = false; a.lines.append("dropped") }, submit: { t, _ in a.talking = false; a.lines.append(t) }, stop: { a.talking = false; a.lines.append("stop") },
                               microphone: { a.lines.append("microphone \($0)") }, problem: { a.lines.append($0) }), ear: ear, keys: keys, othersRecord: busy)
    }
    override func setUp() async throws { make() }
    /// Everything the listener has said so far has reached the app.
    private func settle() async { await ear.quiet(); await withCheckedContinuation { c in DispatchQueue.main.async { c.resume() } } }
    private func sound(_ s: Double, _ level: Float, settling: Bool = true) async {
        for _ in 0..<Int((s / 0.05).rounded()) { ear.feed(AudioChunk(samples: Array(repeating: level, count: 800), sampleRate: 16000)); if settling { await settle() } else { await ear.quiet() } }
    }
    private func say(_ parts: [String], then quiet: Double) async {
        for p in parts { script.words.append((p, (script.words.last?.1 ?? 0) + 0.3)); await sound(0.3, 0.2) }
        await sound(quiet, 0.0005)
    }

    func testARequestTakesTheKeysAndGivesThemBack() async {
        await sound(1, 0.0005); await say(["Hey", "Skyglide"], then: 0.5); XCTAssertTrue(keys.taken); XCTAssertTrue(app.talking)
        await say(["open", "Notes"], then: 1.5); XCTAssertEqual(app.lines, ["open Notes"]); XCTAssertFalse(keys.taken)
        make(); await sound(1, 0.0005); await say(["Hey", "Skyglide", "open"], then: 0.3); keys.escape(); await settle(); await settle()
        XCTAssertEqual(app.lines, ["dropped"]); XCTAssertFalse(keys.taken)
    }
    /// The app learns whether it was the voice that was learned, and the next request starts from nothing.
    func testOwnVoiceIsHandedOn() async {
        let v = Voice(); ear.answers { _ in v.now }
        await sound(1, 0.0005); await say(["Hey", "Skyglide", "open", "Notes"], then: 1.5); XCTAssertEqual(app.lines, ["open Notes"]); XCTAssertTrue(free.ownVoice)
        make(); v.set(.unsure); ear.answers { _ in v.now }
        await sound(1, 0.0005); await say(["Hey", "Skyglide", "open", "Notes"], then: 1.5); XCTAssertEqual(app.lines, ["open Notes"]); XCTAssertFalse(free.ownVoice)
    }
    private final class Voice: @unchecked Sendable { private let l = NSLock(); private var v = VoiceMatch.Verdict.yes; var now: VoiceMatch.Verdict { l.withLock { v } }; func set(_ n: VoiceMatch.Verdict) { l.withLock { v = n } } }
    /// The name was heard, and the talk key went down before the app got to know. Return and Escape must not stay taken.
    func testTheTalkKeyWinsOverALateEvent() async {
        await sound(1, 0.0005); script.words = [("Hey", 0.3), ("Skyglide", 0.6)]
        await sound(0.6, 0.2, settling: false)
        // The main thread is busy here: the listener wakes, and its news waits in line behind the key.
        for _ in 0..<8 { ear.feed(AudioChunk(samples: Array(repeating: 0.0005, count: 800), sampleRate: 16000)); usleep(20_000) }
        let n = free.keyDown(); for _ in 0..<5 { await settle() }
        XCTAssertFalse(keys.taken); XCTAssertFalse(app.talking); XCTAssertEqual(app.lines, [])
        free.keyDone(n); script.words = []; await say(["and", "more"], then: 2); XCTAssertEqual(app.lines, []); XCTAssertFalse(keys.taken)
    }
    /// A card opens while the user speaks, and then nothing more is said. The pill must not wait for words for ever.
    func testACardThatOpensMeanwhile() async {
        await sound(1, 0.0005); await say(["Hey", "Skyglide"], then: 0.5); app.asking = true
        await sound(0.1, 0.0005); XCTAssertFalse(keys.taken, "Return and Escape belong to the card")
        await sound(6, 0.0005); XCTAssertFalse(app.talking); XCTAssertEqual(app.lines, ["dropped"])
    }
    /// The typing line opened after the name: the listening gives way and never closes it.
    func testTypingWins() async {
        await sound(1, 0.0005); await say(["Hey", "Skyglide"], then: 0.5); app.typing = true
        await say(["open", "Notes"], then: 2); XCTAssertTrue(app.typing); XCTAssertFalse(keys.taken); XCTAssertEqual(app.lines, ["dropped"])
    }
    /// The Mac reads an answer aloud, and the answer holds the name. It must not call itself.
    func testItNeverHearsItself() async {
        let mouth = SilentMouth(), voice = SpokenAnswers(mouth: mouth); free.attend(to: voice); voice.set(on: true, language: .en)
        await sound(1, 0.0005); voice.say("Skyglide, open Notes is what you said.", language: .en); XCTAssertTrue(voice.isHeard)
        await say(["Hey", "Skyglide", "open", "Notes"], then: 1); XCTAssertEqual(app.lines, []); XCTAssertFalse(app.talking); XCTAssertEqual(script.reads.count, 0, "nothing of it is even read")
        mouth.end?(); try? await Task.sleep(for: .seconds(SpokenAnswers.tail + 0.05)); script.words = []
        // Then the user speaks, and the name works again at once.
        await say(["Hey", "Skyglide"], then: 0.5); XCTAssertTrue(app.talking); voice.say("Something late.", language: .en); XCTAssertFalse(voice.isTalking, "not over a request")
        await say(["open", "Safari"], then: 1.5); XCTAssertEqual(app.lines, ["open Safari"]); voice.say("Done.", language: .en); XCTAssertTrue(voice.isTalking)
        let n = free.keyDown(); XCTAssertFalse(voice.isTalking); voice.say("Late.", language: .en); XCTAssertFalse(voice.isTalking)
        let m = free.keyDown(); free.keyDone(n); voice.say("Late.", language: .en); XCTAssertFalse(voice.isTalking, "the second hold goes on"); free.keyDone(m); voice.say("Now.", language: .en); XCTAssertTrue(voice.isTalking)
    }
    private final class SilentMouth: Mouth, @unchecked Sendable {
        private let lock = NSLock(); private var _end: (@Sendable () -> Void)?; var end: (@Sendable () -> Void)? { lock.withLock { _end } }
        func speak(_ t: String, _ l: Language, ended: @escaping @Sendable () -> Void) { lock.withLock { _end = ended } }
        func stop() {}
        func warm(_ l: Language) {}
    }
    /// Switched on during a call: the microphone does not open even for a moment.
    func testSwitchedOnDuringACall() async {
        Mic.reset(); make(source: { Mic() }, busy: { usleep(80_000); return true })
        free.apply(on: true, privateMode: false, language: .en); try? await Task.sleep(for: .milliseconds(150)); XCTAssertEqual(Mic.lock.withLock { Mic.starts }, 0)
        make(source: { Mic() }); free.apply(on: true, privateMode: false, language: .en); try? await Task.sleep(for: .milliseconds(150)); XCTAssertEqual(Mic.lock.withLock { Mic.starts }, 1)
        free.apply(on: false, privateMode: false, language: .en); try? await Task.sleep(for: .milliseconds(100)); XCTAssertEqual(Mic.lock.withLock { Mic.open }, 0)
        XCTAssertEqual(app.lines, ["microphone true", "microphone false"])
    }
    /// The sound service stops answering in the middle of a call. It is asked again on another thread, and the listening comes back.
    func testACallCheckThatHangsIsAskedAgain() async {
        final class Asked: @unchecked Sendable { let l = NSLock(); var n = 0; func next() -> Int { l.withLock { n += 1; return n } } }
        Mic.reset(); let asked = Asked(), gate = DispatchSemaphore(value: 0)
        make(source: { Mic() }, busy: { switch asked.next() { case 1: return true; case 2: gate.wait(); return true; default: return false } })
        free.patience = (soon: 0.1, again: 0.3); free.apply(on: true, privateMode: false, language: .en); try? await Task.sleep(for: .milliseconds(80)); XCTAssertEqual(Mic.lock.withLock { Mic.starts }, 0, "a call")
        for _ in 0..<30 { free.check(); try? await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(Mic.lock.withLock { Mic.open }, 1); gate.signal(); try? await Task.sleep(for: .milliseconds(80)); XCTAssertEqual(Mic.lock.withLock { Mic.open }, 1, "a late answer is old"); free.apply(on: false, privateMode: false, language: .en)
    }
    /// The cost of asking who else uses the sound hardware, which happens every two seconds. Reads only, on this Mac as it is.
    func testCostOfTheCallCheck() {
        func processor() -> Double { var r = rusage(); getrusage(RUSAGE_SELF, &r); return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6 }
        let before = processor(), t = ContinuousClock().measure { for _ in 0..<50 { _ = AudioUse.othersRecord } }, used = processor() - before, p = ContinuousClock().measure { for _ in 0..<50 { _ = AudioUse.isPlaying } }
        print("MEASURED call check: 50 in \(t), \(used) s of processor here, playing check: 50 in \(p)")
    }
}
