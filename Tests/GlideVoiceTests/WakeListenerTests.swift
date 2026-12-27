import GlideKit
import XCTest
@testable import GlideVoice

/// Reads "words" out of made up audio: the loud part number n stands for the word that the test gave it.
final class Script: ClipReading, @unchecked Sendable {
    private let lock = NSLock(); private var _reads: [Double] = []
    /// Words with the second at which each was fully said, in the same clock as the clip.
    var soft: Float = 0.2, hangs = false
    var words: [(String, Double)] = [], wrong: SpeechFailure?, final: String?, other = ""
    var reads: [Double] { lock.withLock { _reads } }
    func problem(_ l: Language) async -> SpeechFailure? { wrong }
    func prewarm(_ l: Language) async {}
    func text(_ clip: [AudioChunk], _ l: Language) async -> String? {
        if hangs { try? await Task.sleep(for: .seconds(3)); return nil }
        let n = clip.reduce(0) { $0 + $1.samples.filter { [soft] in $0 == soft }.count }, said = Double(n) / 16000
        lock.withLock { _reads.append(clip.reduce(0) { $0 + Double($1.samples.count) / $1.sampleRate }) }
        let t = words.filter { $0.1 <= said + 0.03 }.map(\.0).joined(separator: " ")
        return final.map { t.split(separator: " ").count > 2 ? $0 : t } ?? t
    }
    func english(_ clip: [AudioChunk]) async -> Heard { (nil, 0, false, other) }
}
final class Mic: AudioSource, @unchecked Sendable {
    static let lock = NSLock(); nonisolated(unsafe) static var open = 0, most = 0, starts = 0
    var fails = false; private var sink: (@Sendable (AudioChunk) -> Void)?
    static func reset() { lock.withLock { open = 0; most = 0; starts = 0 } }
    func prewarm() {}
    func start(_ s: @escaping @Sendable (AudioChunk) -> Void) throws { if fails { throw SpeechFailure.noMicrophone }; Mic.lock.withLock { Mic.open += 1; Mic.starts += 1; Mic.most = max(Mic.most, Mic.open) }; sink = s }
    func stop() { if sink != nil { Mic.lock.withLock { Mic.open -= 1 } }; sink = nil }
}

final class WakeListenerTests: XCTestCase {
    private var script = Script(), out = Events(), w: WakeListener!
    private final class Flag: @unchecked Sendable { var on = false }
    private let sound = Flag()
    override func setUp() { script = Script(); out = Events(); sound.on = false; let f = sound; w = WakeListener(make: { NoSource() }, reader: script, sound: { f.on }, time: { var t = WakeListener.Timing(); t.end = 0.8; t.unfinished = 2; t.goOn = 0; return t }()); w.onEvent = { [out] in out.add($0) } }

    /// Says the words, 0.3 s each, `nil` being half a second of silence, then waits.
    private func say(_ parts: [String?], then quiet: Double = 0) async {
        var t = script.words.last?.1 ?? 0
        for p in parts { if let p { t += 0.3; script.words.append((p, t)); await sound(0.3, 0.2) } else { await sound(0.5, 0.0005) } }
        await sound(quiet, 0.0005)
    }
    private func sound(_ s: Double, _ level: Float) async {
        for _ in 0..<Int((s / 0.05).rounded()) { w.feed(AudioChunk(samples: Array(repeating: level, count: 800), sampleRate: 16000)); await w.quiet() }
    }
    private var events: [WakeListener.Event] { out.all.filter { if case .level = $0 { return false }; if case .words = $0 { return false }; if case .draft = $0 { return false }; return true } }
    private func fresh() { setUp() }

    func testSameBreath() async {
        await sound(1, 0.0005); await say(["Hey", "Skyglide,", "open", "Notes"], then: 0.75)
        XCTAssertEqual(events, [.woke], "it waits for the end"); await sound(0.2, 0.0005)
        XCTAssertEqual(events, [.woke, .request("open Notes")])
        await sound(6, 0.0005); XCTAssertEqual(events.count, 2)
    }
    private func usual(playing: Bool = false) { fresh(); let f = sound; f.on = playing; w = WakeListener(make: { NoSource() }, reader: script, sound: { f.on }); w.onEvent = { [out] in out.add($0) } }
    /// "Can you go on Google ... and search for the last video": the thinking pause used to end it.
    func testAThinkingPauseDoesNotEndTheRequest() async {
        usual(); await sound(1, 0.0005); await say(["Glide", "go", "on", "Google"], then: 1); await say(["search", "videos"], then: 1.4)
        XCTAssertEqual(events, [.woke, .request("go on Google search videos")])
    }
    /// Google is open already, so nobody waits, and the thought may take longer.
    func testALongerPauseOnceItHasBegun() async {
        for begun in [true, false] {
            usual(); w.hasBegunAll = { t, _ in begun && t == "go on Google" }; await sound(1, 0.0005); await say(["Glide", "go", "on", "Google"], then: 1.9)
            if begun { await say(["search", "videos"], then: 1.4) }
            XCTAssertEqual(events, [.woke, .request(begun ? "go on Google search videos" : "go on Google")])
        }
    }
    /// "Glide, open up Google": it opens while the listening goes on.
    func testWhatIsSureIsToldBeforeTheRequestEnds() async {
        usual(); await sound(1, 0.0005); await say(["Glide", "open", "up", "Google"], then: 0.8)
        XCTAssertEqual(events, [.woke], "still listening"); XCTAssert(out.all.contains(.draft("open up Google", .breath))); XCTAssertEqual(out.all.filter { $0 == .draft("open up Google", .pause) }.count, 1)
        await say(["and", "search", "videos"], then: 1.4); XCTAssertEqual(events, [.woke, .request("open up Google and search videos")])
    }
    func testTheUserGoesOnOrChangesTheirMindWithoutTheName() async {
        usual(); await sound(1, 0.0005); await say(["Glide", "open", "Notes"], then: 3); XCTAssertEqual(events, [.woke, .request("open Notes")])
        script.words = []; w.onEvent = nil; let more = Events(); w.onEvent = { more.add($0) }
        func got() -> [WakeListener.Event] { more.all.filter { if case .level = $0 { return false }; if case .words = $0 { return false }; if case .draft = $0 { return false }; return true } }
        await say(["no", "open", "Mail"], then: 1.6); XCTAssertEqual(got(), [.woke, .request("no open Mail")])
        script.words = []; await say(["stop"], then: 1); XCTAssertEqual(got().last, .stop)
        // Later the name is needed again, one word is no request, and a video is never the user.
        for (gap, words, playing) in [(9.0, ["open", "the", "door"], false), (2.0, ["yes"], false), (2.0, ["open", "the", "door"], true)] {
            usual(playing: playing); await sound(1, 0.0005); await say(["Glide", "open", "Notes"], then: gap); script.words = []
            await say(words.map { $0 }, then: 2); XCTAssertEqual(events, [.woke, .request("open Notes")], "\(gap) \(words)")
        }
    }
    /// "Which city?" "Paris."
    func testOneWordAnswersAQuestion() async {
        for (said, question, want) in [("Paris", true, WakeListener.Event.request("Paris")), ("oui", true, .request("oui")), ("um", true, nil), ("Paris", false, nil), ("no", false, nil), ("wait", false, nil), ("cancel", false, .request("cancel"))] as [(String, Bool, WakeListener.Event?)] {
            usual(); await sound(1, 0.0005); w.invite(question: question); await say([said], then: 2.5)
            XCTAssertEqual(events, want.map { [.woke, $0] } ?? [], "\(said) \(question)")
        }
    }
    /// Many words with a short breath now and then. A sound that never dips would count as the noise of the room.
    private func talk(_ n: ClosedRange<Int>) async { for i in n { await say(["w\(i)"], then: i % 5 == 0 ? 0.1 : 0) } }
    /// An email is dictated for longer than half a minute. The end is a pause, never the middle of a word.
    func testALongRequestIsNotCut() async {
        await sound(1, 0.0005); await say(["Hey", "Skyglide", "write"]); await talk(1...120); XCTAssertEqual(events, [.woke], "39 seconds")
        await say(["end"], then: 1); XCTAssertEqual(events.count, 2); if case .request(let t)? = events.last { XCTAssert(t.hasSuffix("w120 end"), String(t.suffix(20))) } else { XCTFail() }
    }
    func testAfterTheLongestTimeAPauseIsWaitedFor() async {
        var t = WakeListener.Timing(); t.longest = 3; t.over = 2; t.goOn = 0; w = WakeListener(make: { NoSource() }, reader: script, time: t); w.onEvent = { [out] in out.add($0) }
        await sound(1, 0.0005); await say(["Hey", "Skyglide"]); await talk(1...10); XCTAssertEqual(events, [.woke], "3.8 seconds, still talking"); await sound(0.4, 0.0005)
        XCTAssertEqual(events, [.woke, .request((1...10).map { "w\($0)" }.joined(separator: " "))])
        fresh(); w = WakeListener(make: { NoSource() }, reader: script, time: t); w.onEvent = { [out] in out.add($0) }
        await sound(1, 0.0005); await say(["Hey", "Skyglide"]); await talk(1...20); XCTAssertEqual(events.count, 2, "a voice that never pauses")
    }
    /// How long after the last word a correction is heard, in seconds of audio. Reading the words themselves takes extra time on a real Mac and is not in it.
    func testHowSoonACorrectionIsHeard() async {
        for s in ["no the other one", "wait", "actually make it blue", "and also add milk", "non plutôt l'autre", "stop"] {
            usual(); if s.contains("non") { w.language = .fr }
            await sound(1, 0.0005); await say(["Glide,"] + s.split(separator: " ").map { String($0) }); var t = 0.0, draft: Double?, end: Double?
            while t < 4, end == nil {
                await sound(0.05, 0.0005); t += 0.05
                if draft == nil, out.all.contains(where: { if case .draft(let d, _) = $0 { return !d.isEmpty }; return false }) { draft = t }
                if events.contains(where: { if case .request = $0 { return true }; return $0 == .stop }) { end = t }
            }
            print("STEER heard |\(s)| draft", draft.map { String(format: "%.2f", $0) } ?? "none", "request", end.map { String(format: "%.2f", $0) } ?? "none"); XCTAssertNotNil(end, s)
        }
    }
    func testAfterAPauseAndNameOnly() async {
        await sound(1, 0.0005); await say(["Hey", "sky"], then: 3); XCTAssertEqual(events, [.woke])
        await say(["open", "Notes"], then: 1); XCTAssertEqual(events, [.woke, .request("open Notes")])
        fresh(); await sound(1, 0.0005); await say(["Skyglide"], then: 4.8); XCTAssertEqual(events, [.woke]); await sound(0.4, 0.0005); XCTAssertEqual(events, [.woke, .dropped])
    }
    func testUnfinishedWaitsLonger() async {
        await sound(1, 0.0005); await say(["Hey", "Skyglide", "open", "Notes", "and"], then: 1.6); XCTAssertEqual(events, [.woke])
        await say(["write", "hello"], then: 1); XCTAssertEqual(events, [.woke, .request("open Notes and write hello")])
        fresh(); w.language = .fr; await sound(1, 0.0005); await say(["Hey", "Skyglide", "ouvre", "Notes", "et"], then: 2.2); XCTAssertEqual(events, [.woke, .request("ouvre Notes et")], "but not for ever")
    }
    /// "Escalier" to one ear and "This guy" to the other is the name in a French accent. Neither is enough alone.
    func testAFrenchAccent() async {
        w.language = .fr; script.other = "This guy, you, you."; await sound(1, 0.0005); await say(["Escalier", "ouvre", "Notes"], then: 1); XCTAssertEqual(events, [.woke, .request("ouvre Notes")])
        fresh(); w.language = .fr; script.other = "Escalia, you."; await sound(1, 0.0005); await say(["Escalier", "de", "service"], then: 1); XCTAssertEqual(events, [])
        fresh(); script.other = "This guy"; await sound(1, 0.0005); await say(["Escalier", "ouvre", "Notes"], then: 1); XCTAssertEqual(events, [], "only in French")
    }
    func testStopAndRedirect() async {
        for word in ["stop", "arrête"] { fresh(); await sound(1, 0.0005); await say(["Skyglide", word], then: 0.5); XCTAssertEqual(events, [.woke, .stop], word) }
        fresh(); await sound(1, 0.0005); await say(["Skyglide", "stop", "the", "timer"], then: 1); XCTAssertEqual(events, [.woke, .request("stop the timer")])
    }
    func testReturnAndEscape() async {
        await sound(1, 0.0005); await say(["Hey", "Skyglide", "open", "Notes"], then: 0.1); w.finish(); await w.quiet(); await sound(0.05, 0.0005)
        XCTAssertEqual(events, [.woke, .request("open Notes")])
        fresh(); await sound(1, 0.0005); await say(["Hey", "Skyglide", "open", "Notes"], then: 0.1); w.drop(); await say(["please"], then: 2); XCTAssertEqual(events, [.woke, .dropped])
        fresh(); await sound(1, 0.0005); await say(["Hey", "Skyglide"], then: 0.6); w.finish(); await w.quiet(); await sound(0.1, 0.0005); XCTAssertEqual(events, [.woke, .dropped])
    }
    /// Talk without the name costs two or three short looks, then nothing until the next silence, and nothing of it is kept.
    func testOrdinaryTalkIsDropped() async {
        await sound(1, 0.0005); await say(Array(repeating: "blah", count: 100)); XCTAssertEqual(events, [])
        XCTAssertLessThanOrEqual(script.reads.count, 3); XCTAssertLessThan(script.reads.max() ?? 0, 3.2)
        let n = script.reads.count; await say(["Hey", "Skyglide", "open", "Notes"], then: 1); XCTAssertEqual(events, [], "the name in the middle of talk is only a word"); XCTAssertEqual(script.reads.count, n)
    }
    func testANoiseNeverReachesTheRecogniser() async {
        for _ in 0..<20 { await sound(1, 0.0005); await sound(0.05, 0.3) }
        await sound(20, 0.0005); XCTAssertEqual(script.reads.count, 0); XCTAssertEqual(events, [])
    }
    func testBareNamesWhileSoundPlays() async {
        for name in ["Glide", "Skyglide"] { fresh(); sound.on = true; await sound(1, 0.0005); await say([name, "open", "Notes"], then: 1); XCTAssertEqual(events, [.woke, .request("open Notes")], name) }
        fresh(); sound.on = true; await sound(1, 0.0005); await say(["Hey", "Skyglide", "open", "Notes"], then: 1); XCTAssertEqual(events, [.woke, .request("open Notes")])
    }
    /// The first look saw the name, the last reading does not: nothing is done.
    func testTheFinalWordsDecide() async {
        script.final = "The sky is wide open tonight"
        await sound(1, 0.0005); await say(["Hey", "sky", nil, "is", "open", "tonight"], then: 2.3); XCTAssertEqual(events, [.woke, .dropped])
    }
    /// A slammed door is over: a soft voice after it is still heard.
    func testASoftVoiceAfterALoudNoise() async {
        await sound(1, 0.0005); await sound(0.05, 0.9); await sound(1, 0.0005)
        script.soft = 0.02; for (i, t) in ["Hey", "Skyglide", "open", "Notes"].enumerated() { script.words.append((t, 0.3 * Double(i + 1))) }
        await sound(1.2, 0.02); await sound(1, 0.0005); XCTAssertEqual(events, [.woke, .request("open Notes")])
    }
    /// A recogniser that never answers must not leave the pill open, or the listening deaf.
    func testAStuckRecogniserIsGivenUp() async {
        func push(_ s: Double, _ level: Float) { for _ in 0..<Int((s / 0.05).rounded()) { w.feed(AudioChunk(samples: Array(repeating: level, count: 800), sampleRate: 16000)) } }
        await sound(1, 0.0005); await say(["Hey", "Skyglide"], then: 0.3); XCTAssertEqual(events, [.woke])
        script.hangs = true; push(0.6, 0.2); push(7, 0.0005); XCTAssertEqual(events, [.woke, .dropped])
        script.hangs = false; script.words = [("Hey", 0.9), ("Skyglide", 1.2), ("open", 1.5), ("Notes", 1.8)].map { ($0.0, $0.1 - 0.6) }
        await sound(1.2, 0.2); await sound(1, 0.0005); XCTAssertEqual(events, [.woke, .dropped, .woke, .request("open Notes")])
    }
    func testARequestEndsInALoudRoom() async {
        await sound(1, 0.0005); await say(["Hey", "Skyglide", "open", "Notes"]); await sound(6, 0.15); XCTAssertEqual(events, [.woke, .request("open Notes")])
    }

    // MARK: The microphone
    private func until(_ f: () -> Bool) async -> Bool { for _ in 0..<400 { if f() { return true }; try? await Task.sleep(for: .milliseconds(5)) }; return f() }
    private var isOpen: Bool { Mic.lock.withLock { Mic.open == 1 } }
    private var isShut: Bool { Mic.lock.withLock { Mic.open == 0 } }

    func testOpenOnlyWithNoReasonAgainst() async {
        Mic.reset(); w = WakeListener(make: { Mic() }, reader: script); w.onEvent = { [out] in out.add($0) }
        w.check(); try? await Task.sleep(for: .milliseconds(60)); XCTAssertTrue(isShut, "off until it is switched on")
        w.resume(.off); let first = await until { isOpen }; XCTAssertTrue(first)
        for p in [WakeListener.Pause.key, .privateMode, .locked, .asleep, .call, .off] {
            w.pause(p); let shut = await until { isShut }; XCTAssertTrue(shut, "\(p)")
            let other = p == .key ? WakeListener.Pause.call : .key
            w.check(); w.pause(other); w.resume(other); try? await Task.sleep(for: .milliseconds(30)); XCTAssertTrue(isShut, "another reason ending does not open it: \(p)")
            w.resume(p); let open = await until { isOpen }; XCTAssertTrue(open, "\(p)")
        }
        for _ in 0..<50 { w.pause(.key); w.resume(.key) }
        let still = await until { isOpen }; XCTAssertTrue(still); XCTAssertEqual(Mic.lock.withLock { Mic.most }, 1, "never two at once")
        w.pause(.off); let end = await until { isShut }; XCTAssertTrue(end); XCTAssertEqual(out.all.last, .microphone(false))
    }
    func testPausingWhileListening() async {
        await sound(1, 0.0005); await say(["Hey", "Skyglide", nil, "open"]); w.pause(.locked); await say(["Notes"], then: 2); XCTAssertEqual(events, [.woke, .dropped])
        fresh(); await sound(1, 0.0005); await say(["Hey", "Skyglide", nil, "open"]); w.pause(.key); await say(["Notes"], then: 2); XCTAssertEqual(events, [.woke], "the key has the pill now")
    }
    func testAMissingMicrophoneIsToldOnceAndTriedAgain() async {
        Mic.reset(); let broken = Flag(); broken.on = true
        w = WakeListener(make: { let m = Mic(); m.fails = broken.on; return m }, reader: script); w.onEvent = { [out] in out.add($0) }
        w.resume(.off); for _ in 0..<4 { try? await Task.sleep(for: .milliseconds(20)); w.check() }
        XCTAssertEqual(out.all, [.problem(SpeechFailure.noMicrophone.message(.en))]); broken.on = false
        // As in the app, which checks again and again: one check may fall while the last try is still failing.
        let open = await until { w.check(); return isOpen }; XCTAssertTrue(open); XCTAssertEqual(Mic.lock.withLock { Mic.most }, 1)
        XCTAssertEqual(out.all.filter { if case .problem = $0 { return true }; return false }.count, 1, "told once")
    }

    /// As on 27 December 2026: macOS never came back from opening the microphone. The next check opens another one, and the first is closed when it does come back.
    func testAMicrophoneThatNeverOpensIsReplaced() async {
        final class Stuck: AudioSource, @unchecked Sendable {
            let gate = DispatchSemaphore(value: 0), lock = NSLock(); var stopped = false
            func prewarm() {}; func start(_ s: @escaping @Sendable (AudioChunk) -> Void) throws { gate.wait() }; func drain() {}; func stop() { lock.withLock { stopped = true } }
        }
        Mic.reset(); let stuck = Stuck(), first = Flag(); first.on = true; var t = WakeListener.Timing(); t.opens = 0.1; let time = t
        w = WakeListener(make: { if first.on { first.on = false; return stuck }; return Mic() }, reader: script, time: time); w.onEvent = { [out] in out.add($0) }
        w.resume(.off); let open = await until { w.check(); return isOpen }; XCTAssertTrue(open); XCTAssertEqual(Mic.lock.withLock { Mic.open }, 1)
        stuck.gate.signal(); let closed = await until { stuck.lock.withLock { stuck.stopped } }; XCTAssertTrue(closed); XCTAssertTrue(isOpen)
    }

    /// However often it hangs, it is tried again, the user is told once, and the talk key does not leave the next one waiting behind a stuck one.
    func testItNeverGivesUp() async {
        final class Never: AudioSource, @unchecked Sendable { let gate: DispatchSemaphore; init(_ g: DispatchSemaphore) { gate = g }; func prewarm() {}; func start(_ s: @escaping @Sendable (AudioChunk) -> Void) throws { gate.wait() }; func drain() {}; func stop() {} }
        final class Count: @unchecked Sendable { let l = NSLock(); var n = 0; func next() -> Int { l.withLock { n += 1; return n } } }
        Mic.reset(); let gate = DispatchSemaphore(value: 0), tries = Count(); var t = WakeListener.Timing(); t.opens = 0.05; t.rest = 0.05; let time = t
        w = WakeListener(make: { if tries.next() <= 6 { return Never(gate) }; return Mic() }, reader: script, time: time); w.onEvent = { [out] in out.add($0) }
        w.resume(.off); let open = await until { w.check(); return isOpen }; XCTAssertTrue(open)
        XCTAssertEqual(out.all.filter { if case .problem = $0 { return true }; return false }.count, 1, "told once")
        for _ in 0..<6 { gate.signal() }
        w.pause(.off); let shut = await until { isShut }; XCTAssertTrue(shut); Mic.reset(); let one = Count(), stuck = DispatchSemaphore(value: 0)
        w = WakeListener(make: { if one.next() == 1 { return Never(stuck) }; return Mic() }, reader: script); w.resume(.off); try? await Task.sleep(for: .milliseconds(50))
        w.pause(.key); w.resume(.key); let after = await until { isOpen }; XCTAssertTrue(after); stuck.signal()
    }

    /// Another language may have no model on this Mac. The user has to hear about it, not find a name that never works.
    func testANewLanguageIsCheckedAgain() async {
        Mic.reset(); w = WakeListener(make: { Mic() }, reader: script); w.onEvent = { [out] in out.add($0) }
        w.resume(.off); let open = await until { isOpen }; XCTAssertTrue(open)
        script.wrong = .notInstalled; w.language = .fr; let told = await until { out.all.contains(.problem(SpeechFailure.notInstalled.message(.fr))) }
        XCTAssertTrue(told); XCTAssertTrue(isShut)
    }

    /// The part that runs all day, on one minute of quiet room and one of steady talk.
    func testIdleCost() {
        func cost(_ f: () -> Void) -> Double { var a = rusage(), b = rusage(); getrusage(RUSAGE_SELF, &a); f(); getrusage(RUSAGE_SELF, &b); func s(_ r: rusage) -> Double { Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6 }; return s(b) - s(a) }
        let room = (0..<2400).map { _ in Float.random(in: -0.001...0.001) }
        let c = cost { for _ in 0..<12000 { w.feed(AudioChunk(samples: room, sampleRate: 48000)) } }
        print(String(format: "MEASURED idle: %.4f s of processor for 600 s of quiet room at 48 kHz, %.4f %% of one core, debug build, without the microphone itself", c, c / 6))
        XCTAssertLessThan(c, 6); XCTAssertEqual(script.reads.count, 0)
    }
    func testWhoCounts() { XCTAssertTrue(AudioUse.records("us.zoom.xos")); XCTAssertTrue(AudioUse.records("com.apple.FaceTime")); XCTAssertFalse(AudioUse.records("com.apple.CoreSpeech")); XCTAssertFalse(AudioUse.records("com.apple.siri.embeddedspeech")) }
}
