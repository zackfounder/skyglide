import GlideKit
import XCTest
@testable import GlideVoice

/// Knowing the owner's voice, on speech that macOS renders to files. No microphone. These voices were not used to make VoiceBackground.
final class VoiceMatchTests: XCTestCase {
    private static let rate = WakeFromFileTests.rate
    private var folder = URL(fileURLWithPath: "/")
    override func setUp() { folder = FileManager.default.temporaryDirectory.appendingPathComponent("glide-voice-\(UUID().uuidString)") }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private static let lock = NSLock(); nonisolated(unsafe) private static var made: [String: [Float]] = [:]
    private static func say(_ t: String, _ v: String) throws -> [Float] {
        if let s = lock.withLock({ made["\(v)|\(t)"] }) { return s }
        let s = WakeFromFileTests.room(0.4) + (try WakeFromFileTests.samples(t, voice: v)) + WakeFromFileTests.room(0.3); lock.withLock { made["\(v)|\(t)"] = s }; return s
    }
    private func enrolled(_ v: String, _ l: Language = .en) throws -> VoiceMatch {
        let m = VoiceMatch(folder: folder); try m.enrol(VoiceMatch.sentences(l).map { try Self.say($0, v) }, sampleRate: Self.rate); return m
    }

    func testKnowsTheOwnerAndNotTheOthers() throws {
        let m = try enrolled("Daniel")
        for t in ["Hey Skyglide, open my notes", "Hey Skyglide, what is on my calendar today"] {
            XCTAssertNotEqual(m.matches(try Self.say(t, "Daniel"), sampleRate: Self.rate).verdict, .no, t)
            for v in ["Karen", "Jacques", "Moira"] { let c = m.matches(try Self.say(t, v), sampleRate: Self.rate); XCTAssertEqual(c.verdict, .no, "\(v) \(c)") }
        }
        // Enrolled in English, asked in French, and very soft.
        XCTAssertNotEqual(m.matches(try Self.say("Hey Skyglide, ouvre mes notes", "Daniel").map { $0 * 0.1 }, sampleRate: Self.rate).verdict, .no)
    }
    func testFrenchEnrolment() throws {
        let m = try enrolled("Jacques", .fr)
        XCTAssertNotEqual(m.matches(try Self.say("Hey Skyglide, mets un minuteur de dix minutes", "Jacques"), sampleRate: Self.rate).verdict, .no)
        XCTAssertEqual(m.matches(try Self.say("Hey Skyglide, mets un minuteur de dix minutes", "Daniel"), sampleRate: Self.rate).verdict, .no)
    }
    func testNothingToJudgeIsUnsure() throws {
        let nobody = VoiceMatch(folder: folder); XCTAssertFalse(nobody.isEnrolled)
        XCTAssertEqual(nobody.matches(try Self.say("Hey Skyglide", "Karen"), sampleRate: Self.rate), .init(verdict: .unsure, score: 0, seconds: 0))
        let m = try enrolled("Daniel")
        for s in [[], [Float](repeating: 0, count: 40000), [Float](repeating: 0.1, count: 300)] { XCTAssertEqual(m.matches(s, sampleRate: Self.rate).verdict, .unsure) }
        XCTAssertEqual(m.matches([Float](repeating: 0.1, count: 40000), sampleRate: 0).verdict, .unsure)
        XCTAssertTrue(m.matches([Float](repeating: .nan, count: 40000), sampleRate: Self.rate).verdict != .yes)
    }
    /// Kept as numbers that only this user can read, found again at the next start, and gone when forgotten.
    func testTheFile() throws {
        let m = try enrolled("Daniel"), f = folder.appendingPathComponent("voiceprint"), clip = try Self.say("Hey Skyglide, open my notes", "Daniel")
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: f.path)[.posixPermissions] as? Int, 0o600)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["voiceprint"], "no sound and no draft beside it")
        XCTAssertLessThan(try Data(contentsOf: f).count, 12_000)
        let again = VoiceMatch(folder: folder); XCTAssertTrue(again.isEnrolled); XCTAssertEqual(again.matches(clip, sampleRate: Self.rate), m.matches(clip, sampleRate: Self.rate))
        m.forget(); XCTAssertFalse(m.isEnrolled); XCTAssertFalse(FileManager.default.fileExists(atPath: f.path)); XCTAssertFalse(VoiceMatch(folder: folder).isEnrolled)
        try Data("not a voice".utf8).write(to: f); XCTAssertFalse(VoiceMatch(folder: folder).isEnrolled)
    }
    func testBadEnrolmentsChangeNothing() throws {
        let m = try enrolled("Daniel"), before = m.print, en = VoiceMatch.sentences(.en)
        XCTAssertThrowsError(try m.enrol([], sampleRate: Self.rate)) { XCTAssertEqual($0 as? VoiceMatch.Problem, .tooShort(sentence: 0)) }
        XCTAssertThrowsError(try m.enrol([try Self.say(en[0], "Karen"), try Self.say("Hello", "Karen"), try Self.say(en[2], "Karen")], sampleRate: Self.rate)) { XCTAssertEqual($0 as? VoiceMatch.Problem, .tooShort(sentence: 1)) }
        XCTAssertThrowsError(try m.enrol([try Self.say(en[0], "Karen"), try Self.say(en[1], "Jacques"), try Self.say(en[2], "Karen")], sampleRate: Self.rate)) { XCTAssertEqual($0 as? VoiceMatch.Problem, .notAlike) }
        XCTAssertEqual(m.print, before)
    }
    func testWords() {
        for l in Language.allCases {
            XCTAssertEqual(VoiceMatch.sentences(l).count, 3)
            for t in VoiceMatch.sentences(l) + [VoiceMatch.Problem.tooShort(sentence: 1), .notAlike, .notSaved].map({ $0.message(l) }) { XCTAssertFalse(t.contains("—"), t); XCTAssertNil(WakeName.find(t), t) }
        }
    }
    /// A tone keeps its pitch and its level at every microphone rate, and what is too high for 16 kHz does not fold back.
    func testAnyMicrophoneRate() {
        for r in [22050.0, 24000, 44100, 48000, 96000] {
            func tone(_ f: Double) -> [Float] { VoiceSound.at16k((0..<Int(r)).map { Float(sin(2 * .pi * f * Double($0) / r)) }, r) }
            let y = tone(1000); XCTAssertEqual(Double(y.count), 16000, accuracy: 2)
            let worst = (2000..<14000).map { abs(y[$0] - Float(sin(2 * .pi * 1000 * Double($0) / 16000))) }.max()!; XCTAssertLessThan(worst, 0.02, "\(r)")
            if r >= 24000 { XCTAssertLessThan(tone(11000)[2000..<14000].map(abs).max()!, 0.03, "\(r)") }
        }
    }

    // MARK: In the listener
    private func events(_ clip: [Float], _ m: VoiceMatch?, _ words: [(String, Double)]) async -> [WakeListener.Event] {
        let r = Heard(words), w = WakeListener(make: { NoSource() }, reader: r), out = Events(); w.onEvent = { out.add($0) }; w.answer(only: m)
        let audio = WakeFromFileTests.room(0.8) + clip + WakeFromFileTests.room(3), step = Int(Self.rate * 0.05)
        for i in stride(from: 0, to: audio.count, by: step) { w.feed(AudioChunk(samples: Array(audio[i..<min(audio.count, i + step)]), sampleRate: Self.rate)); await w.quiet() }
        return out.all.filter { switch $0 { case .level, .words, .draft: false; default: true } }
    }
    func testOnlyTheOwnerIsAnswered() async throws {
        let m = try enrolled("Daniel"), t = "Hey Skyglide, open my notes", words = [("Hey Skyglide", 0.8), ("open my notes", 1.3)]
        var e = await events(try Self.say(t, "Daniel"), m, words); XCTAssertEqual(e, [.woke, .request("open my notes")])
        e = await events(try Self.say(t, "Karen"), m, words); XCTAssertEqual(e, [], "not even the pill")
        e = await events(try Self.say(t, "Karen"), nil, words); XCTAssertEqual(e, [.woke, .request("open my notes")], "off: every voice may call")
        m.forget(); e = await events(try Self.say(t, "Karen"), m, words); XCTAssertEqual(e, [.woke, .request("open my notes")], "nobody enrolled: every voice may call")
    }
    /// Stop is for everybody: a voice that was not recognised must never keep Skyglide going.
    func testAnybodyMayStop() async throws {
        let m = try enrolled("Daniel"), e = await events(try Self.say("Hey Skyglide, stop", "Karen"), m, [("Hey Skyglide stop", 0.5)]); XCTAssertEqual(e, [.woke, .stop])
    }
    /// The name passed, the whole request does not: the pill closes and nothing is done.
    func testJudgedAgainWithTheWholeRequest() async {
        let r = Heard([("Hey Skyglide", 0.5), ("open my notes", 1.3)]), w = WakeListener(make: { NoSource() }, reader: r), out = Events(); w.onEvent = { out.add($0) }
        w.answers { $0.reduce(0) { $0 + $1.samples.count } > 16000 * 2 ? .no : .unsure }
        for (s, v) in [(1.0, Float(0.0005)), (1.6, 0.2), (3, 0.0005)] { for _ in 0..<Int(s / 0.05) { w.feed(AudioChunk(samples: Array(repeating: v, count: 800), sampleRate: 16000)); await w.quiet() } }
        XCTAssertEqual(out.all.filter { switch $0 { case .level, .words, .draft: false; default: true } }, [.woke, .dropped])
    }

    /// Only "clearly theirs", over the whole request, marks it. "Unsure" is answered and stays an unknown voice, and so is every voice while the setting is off.
    func testMarkedOnlyWhenItIsClearlyTheirs() async {
        for (verdict, own) in [(VoiceMatch.Verdict.yes, true), (.unsure, false), (nil, false)] as [(VoiceMatch.Verdict?, Bool)] {
            let r = Heard([("Hey Skyglide", 0.5), ("open my notes", 1.3)]), w = WakeListener(make: { NoSource() }, reader: r), out = Events(); w.onEvent = { out.add($0) }
            if let verdict { w.answers { _ in verdict } }
            for (s, v) in [(1.0, Float(0.0005)), (1.6, 0.2), (3, 0.0005)] { for _ in 0..<Int(s / 0.05) { w.feed(AudioChunk(samples: Array(repeating: v, count: 800), sampleRate: 16000)); await w.quiet() } }
            XCTAssertTrue(out.all.contains(.request("open my notes")), "\(String(describing: verdict))"); XCTAssertEqual(w.isOwn("open my notes"), own, "\(String(describing: verdict))"); XCTAssertFalse(w.isOwn("empty the bin"))
        }
    }

    // MARK: The lesson
    private final class Reader: AudioSource, @unchecked Sendable {
        var sink: (@Sendable (AudioChunk) -> Void)?, stops = 0, denied = false
        func prewarm() {}; func stop() { stops += 1 }
        func start(_ s: @escaping @Sendable (AudioChunk) -> Void) throws { if denied { throw SpeechFailure.noMicrophonePermission }; sink = s }
        func play(_ x: [Float]) { let rate = WakeFromFileTests.rate, n = Int(rate * 0.05); for i in stride(from: 0, to: x.count, by: n) { sink?(AudioChunk(samples: Array(x[i..<min(x.count, i + n)]), sampleRate: rate)) } }
    }
    private final class Told: @unchecked Sendable {
        private let l = NSLock(); private var v: [VoiceLesson.Event] = []
        func add(_ e: VoiceLesson.Event) { if case .level = e { return }; l.withLock { v.append(e) } }
        var all: [VoiceLesson.Event] { l.withLock { v } }
        func wait(_ n: Int) async { for _ in 0..<2000 where all.count < n { try? await Task.sleep(for: .milliseconds(10)) } }
    }
    func testTheLesson() async throws {
        let m = VoiceMatch(folder: folder), mic = Reader(), told = Told(), lesson = VoiceLesson(m, language: .en, make: { mic }) { told.add($0) }
        lesson.start(); await told.wait(1); XCTAssertEqual(told.all, [.read(0)])
        // Two voices first: it asks again, from the start.
        for (t, v) in zip(VoiceMatch.sentences(.en), ["Karen", "Jacques", "Karen"]) { mic.play(WakeFromFileTests.room(0.8) + (try Self.say(t, v)) + WakeFromFileTests.room(1.3)) }
        await told.wait(5); XCTAssertEqual(told.all, [.read(0), .read(1), .read(2), .again(VoiceMatch.Problem.notAlike.message(.en)), .read(0)]); XCTAssertFalse(m.isEnrolled)
        for t in VoiceMatch.sentences(.en) { mic.play(WakeFromFileTests.room(0.8) + (try Self.say(t, "Daniel")) + WakeFromFileTests.room(1.3)) }
        await told.wait(8); XCTAssertEqual(told.all.suffix(3), [.read(1), .read(2), .done]); XCTAssertTrue(m.isEnrolled); XCTAssertEqual(mic.stops, 1)
        XCTAssertNotEqual(m.matches(try Self.say("Hey Skyglide, open my notes", "Daniel"), sampleRate: Self.rate).verdict, .no)
    }
    func testTheLessonEndsByItself() async {
        let m = VoiceMatch(folder: folder), mic = Reader(), told = Told(), a = VoiceLesson(m, language: .fr, make: { mic }) { told.add($0) }
        a.start(); await told.wait(1); mic.play(WakeFromFileTests.room(32)); await told.wait(2); XCTAssertEqual(told.all.count, 2); XCTAssertEqual(mic.stops, 1)
        guard case .failed = told.all.last else { return XCTFail("\(told.all)") }
        let no = Reader(), t2 = Told(), b = VoiceLesson(m, language: .en, make: { no }) { t2.add($0) }; no.denied = true
        b.start(); await t2.wait(1); XCTAssertEqual(t2.all, [.failed(SpeechFailure.noMicrophonePermission.message(.en))])
        let c = Reader(), t3 = Told(), d = VoiceLesson(m, language: .en, make: { c }) { t3.add($0) }
        d.start(); await t3.wait(1); d.cancel(); c.play(WakeFromFileTests.room(1)); try? await Task.sleep(for: .milliseconds(100)); XCTAssertEqual(t3.all, [.read(0)]); XCTAssertEqual(c.stops, 1); XCTAssertFalse(m.isEnrolled)
    }

    /// GLIDE_VOICE=1: the whole way, with the real recogniser. Ten voices that were kept apart, each enrolled, all of them calling.
    func testMeasuredThroughTheListener() async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_VOICE"] == "1" else { throw XCTSkip("long") }
        let voices = ["Daniel", "Jacques", "Rocko (English (US))", "Fred", "Karen", "Moira", "Joana", "Tina", "Satu", "Flo (English (US))"], asks = ["Hey Skyglide, open my notes", "Hey Skyglide, set a timer for ten minutes", "Hey Skyglide"]
        let reader = ClipReader(); if let p = await reader.problem(.en) { throw XCTSkip("\(p)") }
        func woken(_ v: String, _ t: String, _ m: VoiceMatch?) async throws -> (pill: Bool, request: Bool) {
            let w = WakeListener(make: { NoSource() }, reader: reader), out = Events(); w.onEvent = { out.add($0) }; w.answer(only: m)
            let audio = WakeFromFileTests.room(0.8) + (try Self.say(t, v)) + WakeFromFileTests.room(t == asks[2] ? 1 : 2.5), step = Int(Self.rate * 0.05)
            for i in stride(from: 0, to: audio.count, by: step) { w.feed(AudioChunk(samples: Array(audio[i..<min(audio.count, i + step)]), sampleRate: Self.rate)); await w.quiet() }
            return (out.all.contains(.woke), out.all.contains { if case .request = $0 { true } else { false } })
        }
        var heard: [(String, String, request: Bool)] = []
        for v in voices { for t in asks { let r = try await woken(v, t, nil); if r.pill { heard.append((v, t, r.request)) } } }
        var own = (n: 0, pill: 0, asked: 0, request: 0), other = own
        for o in voices { let m = try enrolled(o); for (v, t, asked) in heard {
            let r = try await woken(v, t, m)
            if v == o { own.n += 1; own.pill += r.pill ? 1 : 0; own.asked += asked ? 1 : 0; own.request += r.request ? 1 : 0 } else { other.n += 1; other.pill += r.pill ? 1 : 0; other.asked += asked ? 1 : 0; other.request += r.request ? 1 : 0 }
        } }
        print("MEASURED voice, whole way: own voice woke \(own.pill) of \(own.n), its requests taken \(own.request) of \(own.asked); other voices woke \(other.pill) of \(other.n), their requests taken \(other.request) of \(other.asked)")
        XCTAssertGreaterThan(Double(own.request), Double(own.asked) * 0.9); XCTAssertLessThan(Double(other.request), Double(other.asked) * 0.1)
    }
}

/// Each words count as heard once that many seconds of real voice are in the clip.
private final class Heard: ClipReading, @unchecked Sendable {
    let words: [(String, Double)]; init(_ w: [(String, Double)]) { words = w }
    func problem(_ l: Language) async -> SpeechFailure? { nil }
    func prewarm(_ l: Language) async {}
    func text(_ clip: [AudioChunk], _ l: Language) async -> String? { var e = Ear(); clip.forEach { e.hear($0) }; return words.filter { $0.1 <= e.voiced + 0.02 }.map(\.0).joined(separator: " ") }
    func english(_ clip: [AudioChunk]) async -> (form: WakeName.Form?, end: Double, alone: Bool, text: String) { (nil, 0, false, "") }
}
