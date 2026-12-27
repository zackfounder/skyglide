import AVFoundation
import GlideKit
import XCTest
@testable import GlideVoice

/// Says nothing, remembers what it should have said, and ends when told to.
private final class Dummy: Mouth, @unchecked Sendable {
    private let lock = NSLock(); private var _said: [String] = [], _stops = 0, _warm: [Language] = [], _end: (@Sendable () -> Void)?
    var said: [String] { lock.withLock { _said } }
    var stops: Int { lock.withLock { _stops } }
    var warmed: [Language] { lock.withLock { _warm } }
    func speak(_ t: String, _ l: Language, ended: @escaping @Sendable () -> Void) { lock.withLock { _said.append("\(l.rawValue) \(t)"); _end = ended } }
    func stop() { lock.withLock { _stops += 1 } }
    func warm(_ l: Language) { lock.withLock { _warm.append(l) } }
    var end: (@Sendable () -> Void)? { lock.withLock { _end } }
}
private final class Clock: @unchecked Sendable { private let lock = NSLock(); private var t = 100.0; var now: Double { get { lock.withLock { t } } set { lock.withLock { t = newValue } } } }

final class SpokenAnswersTests: XCTestCase {
    private var mouth = Dummy(), clock = Clock(), voice: SpokenAnswers!
    override func setUp() { mouth = Dummy(); clock = Clock(); let c = clock; voice = SpokenAnswers(mouth: mouth, now: { c.now }) }

    func testOffUntilSwitchedOn() {
        voice.say("Hello.", language: .en); XCTAssertEqual(mouth.said, []); XCTAssertFalse(voice.isOn); XCTAssertFalse(voice.isHeard); XCTAssertEqual(mouth.warmed, [], "no voice is loaded for people who do not want one")
        voice.set(on: true, language: .fr); voice.set(on: true, language: .fr); XCTAssertEqual(mouth.warmed, [.fr]); XCTAssertEqual(mouth.said, [])
        voice.say("**Bonjour** !", language: .fr); XCTAssertEqual(mouth.said, ["fr Bonjour!"]); XCTAssertTrue(voice.isTalking)
        let n = mouth.stops; voice.set(on: false, language: .fr); XCTAssertEqual(mouth.stops, n + 1); XCTAssertFalse(voice.isTalking)
        voice.say("Encore.", language: .fr); XCTAssertEqual(mouth.said.count, 1)
    }
    func testNeverOverTheUser() {
        voice.set(on: true, language: .en); voice.say("A long answer.", language: .en)
        voice.hold(.key); XCTAssertFalse(voice.isTalking); let n = mouth.said.count
        voice.say("Late answer.", language: .en); XCTAssertEqual(mouth.said.count, n)
        voice.hold(.name); voice.release(.key); voice.say("Still late.", language: .en); XCTAssertEqual(mouth.said.count, n, "one reason ending is not enough")
        voice.release(.name); XCTAssertEqual(mouth.said.count, n, "what was left out does not come later")
        voice.say("Now.", language: .en); XCTAssertEqual(mouth.said.last, "en Now.")
    }
    func testANewAnswerReplacesTheOldOne() {
        voice.set(on: true, language: .en); voice.say("One.", language: .en); let old = mouth.end; voice.say("Two.", language: .en)
        old?(); XCTAssertTrue(voice.isTalking, "the end of the first is not the end of the second")
        mouth.end?(); XCTAssertFalse(voice.isTalking); XCTAssertTrue(voice.isHeard, "the room still rings"); clock.now += SpokenAnswers.tail + 0.01; XCTAssertFalse(voice.isHeard)
    }
    /// macOS may never tell the end. The name has to work again all the same.
    func testNotDeafForEver() { voice.set(on: true, language: .en); voice.say("One two three.", language: .en); clock.now += 6.9; XCTAssertTrue(voice.isHeard); clock.now += 0.2; XCTAssertFalse(voice.isHeard) }

    private func ask(_ s: String, _ l: Language = .en, _ o: Origin = .voice) async -> LocalAnswer? { await SpeakingSkill(voice).answer(Request(text: s, origin: o, language: l)) }
    func testStopTalking() async {
        voice.set(on: true, language: .en)
        for (s, l) in [("Stop talking", Language.en), ("Hey Skyglide, be quiet please.", .en), ("Tais-toi !", .fr), ("taisez-vous", .fr), ("Arrête de parler", .fr), ("chut", .fr), ("Quiet!", .en)] {
            voice.say("A long answer.", language: l); let a = await ask(s, l)
            XCTAssertNotNil(a, s); XCTAssertEqual(a?.spoken, "", s); XCTAssertFalse(voice.isTalking, s)
            voice.say(a?.spoken ?? "x", language: l); XCTAssertFalse(voice.isTalking, "the answer to be quiet is not said"); XCTAssertEqual(voice.latest?.last.text, "A long answer.")
        }
        voice.set(on: false, language: .en); let a = await ask("stop talking"); XCTAssertEqual(a?.text, "Spoken answers are off already.")
    }
    func testReadItAgain() async {
        voice.set(on: true, language: .en); let none = await ask("read that again"); XCTAssertEqual(none?.text, "There is no answer to repeat yet.")
        voice.say("It is **12 °C** in Paris.", language: .en); mouth.end?()
        for (s, l) in [("Read that again", Language.en), ("say that again please", .en), ("Répète", .fr), ("répète ça", .fr), ("Redis-le", .fr), ("Repeat", .en)] {
            let a = await ask(s, l); XCTAssertEqual(a?.text, "It is **12 °C** in Paris.", s)
            // What the app does with every answer. An English answer keeps its English voice.
            voice.say(a!.spoken ?? a!.text, language: l); XCTAssertEqual(mouth.said.last, "en It is 12 degrees in Paris.", s)
        }
        clock.now += 300; let late = await ask("repeat"), sure = await ask("read that again"); XCTAssertNil(late, "a button in Music by now"); XCTAssertNotNil(sure)
        voice.forget(); let gone = await ask("read that again"); XCTAssertEqual(gone?.text, "There is no answer to repeat yet.")
    }
    func testWhatIsNotForIt() async {
        voice.set(on: true, language: .en); voice.say("Answer.", language: .en)
        for s in ["stop", "stop the timer", "stop the music", "read that email again", "read this page", "repeat this song", "tell him to be quiet", "be quiet and open Notes", "write stop talking", "send Marie: be quiet", "mute", "say that again to Marie", "quiet hours", "what did you say to Marie", "", "talk"] { let a = await ask(s); XCTAssertNil(a, s) }
        for s in ["arrête", "arrête la musique", "répète cette chanson", "relis ce mail", "dis-lui de se taire", "écris tais-toi", "silence les notifications"] { let a = await ask(s, .fr); XCTAssertNil(a, s) }
        for o in [Origin.chat(client: "Claude"), .routine("Morning")] { let a = await ask("stop talking", .en, o); XCTAssertNil(a) }
        XCTAssertTrue(voice.isTalking)
        let skill = SpeakingSkill(voice), r = Request(text: "open Notes and write a short letter to Marie", origin: .voice), t = ContinuousClock.now
        for _ in 0..<1000 { _ = await skill.answer(r) }
        let each = (ContinuousClock.now - t) / 1000; print("MEASURED speak skill: a no takes \(each), debug build"); XCTAssertLessThan(each, .milliseconds(1))
    }

    // MARK: Voices
    private func v(_ id: String, _ l: String, _ q: Int = 1, odd: Bool = false) -> SystemMouth.Voice { .init(id: id, language: l, quality: q, odd: odd) }
    func testTheBestVoice() {
        let c = "com.apple.voice.compact.", e = "com.apple.eloquence.", old = "com.apple.speech.synthesis.voice."
        let all = [v(e + "en-US.Eddy", "en-US"), v(old + "Fred", "en-US"), v(c + "en-US.Samantha", "en-US"), v(c + "en-IN.Rishi", "en-IN"), v(old + "Zarvox", "en-US", 3, odd: true), v(e + "fr-FR.Jacques", "fr-FR"), v(c + "fr-CA.Amelie", "fr-CA"), v(c + "fr-FR.Thomas", "fr-FR")]
        for list in [all, all.reversed()] { XCTAssertEqual(SystemMouth.best(list, .en), c + "en-US.Samantha"); XCTAssertEqual(SystemMouth.best(list, .fr), c + "fr-FR.Thomas") }
        let more = all + [v("com.apple.voice.enhanced.en-GB.Daniel", "en-GB", 2), v("com.apple.voice.enhanced.fr-FR.Audrey", "fr-FR", 2)]
        XCTAssertEqual(SystemMouth.best(more, .en), "com.apple.voice.enhanced.en-GB.Daniel"); XCTAssertEqual(SystemMouth.best(more + [v("com.apple.voice.premium.fr-FR.Aurelie", "fr-FR", 3)], .fr), "com.apple.voice.premium.fr-FR.Aurelie")
        XCTAssertNil(SystemMouth.best([v(old + "Bells", "en-US", odd: true)], .en))
        for l in Language.allCases { let real = AVSpeechSynthesisVoice.speechVoices().map { SystemMouth.Voice(id: $0.identifier, language: $0.language, quality: $0.quality.rawValue, odd: !$0.voiceTraits.isEmpty) }; print("MEASURED voice \(l.rawValue):", SystemMouth.best(real, l) ?? "none") }
    }

    // MARK: Time, with the real voices and no sound
    /// Takes the sound as the speakers would, in pieces of about 10 ms at the pace of a real one, and notes when it was not silent.
    private final class Tape: @unchecked Sendable {
        let player = VoicePlayer(byHand: true); private let lock = NSLock(); private var _first: Double?, _last: Double?, runs = true, _loud = 0, _voiced = 0.0, at = ProcessInfo.processInfo.systemUptime
        init() { Thread.detachNewThread { [weak self] in while self?.turn() == true { usleep(10_000) } } }
        private func turn() -> Bool {
            let now = ProcessInfo.processInfo.systemUptime, s = player.render(min(0.1, now - at)); at = now; let t = ProcessInfo.processInfo.systemUptime
            return lock.withLock { if let s, s.contains(where: { abs($0) > 0.001 }) { _first = _first ?? t; _last = t; _loud += 1; _voiced += Double(s.reduce(0) { $0 + (abs($1) > 0.001 ? 1 : 0) }) }; return runs }
        }
        func clear() { lock.withLock { _first = nil; _last = nil; _loud = 0; _voiced = 0 } }
        func end() { lock.withLock { runs = false } }
        var first: Double? { lock.withLock { _first } }
        var last: Double? { lock.withLock { _last } }
        var loud: Int { lock.withLock { _loud } }
        var voiced: Double { lock.withLock { _voiced } }
    }
    private func until(_ s: Double, _ f: () -> Bool) async -> Bool { let end = ProcessInfo.processInfo.systemUptime + s; while ProcessInfo.processInfo.systemUptime < end { if f() { return true }; try? await Task.sleep(for: .milliseconds(1)) }; return f() }
    private func ms(_ a: [Double]) -> String { let s = a.sorted(); return String(format: "median %.0f ms, worst %.0f ms of %d", s[s.count / 2] * 1000, s.last! * 1000, s.count) }

    /// The player alone, with a tone in place of a voice: stopped in the middle again and again it never waits for itself, and each end is told.
    func testThePlayerNeverWaitsForItself() async throws {
        let tape = Tape(); defer { tape.end() }
        let f = AVAudioFormat(standardFormatWithSampleRate: 22050, channels: 1)!, b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 4410)!; b.frameLength = 4410; for i in 0..<4410 { b.floatChannelData![0][i] = 0.2 * sin(Float(i) * 0.1) }
        let ended = Clock(); ended.now = 0
        for i in 0..<20 {
            tape.clear(); for _ in 0..<3 { tape.player.add(b) { true } }; let came = await until(3) { tape.first != nil }; XCTAssertTrue(came, "round \(i)"); guard came else { return }
            if i % 2 == 0 { tape.player.stop(); let n = await until(1) { tape.player.render(0.001) == nil }; XCTAssertTrue(n) } else { let was = ended.now; tape.player.end(while: { true }) { ended.now += 1 }; let told = await until(3) { ended.now == was + 1 }; XCTAssertTrue(told, "round \(i)"); guard told else { return } }
        }
    }

    /// It once looked as if it hung. The end of an answer was never told without speakers (see `VoicePlayer.end`), so each of 16 answers waited 10 to 20 seconds to be given up,
    /// and a slow voice service could add a minute for each first sound. Now the end is told, each language has one deadline, and a service that gives no sound at all skips the test.
    func testFirstWordAndSilenceWithRealVoices() async throws {
        let most = 75.0
        let answers: [Language: [String]] = [.en: ["Notes is open, and your text is in it.", "The meeting is at 3:30 PM, in the small room.", "Your Mac has 212 GB free. That is about half of it."], .fr: ["Notes est ouvert, et votre texte y est.", "La réunion est à 15h30, dans la petite salle.", "Il reste 212 Go sur votre Mac, soit environ la moitié."]]
        for l in Language.allCases {
            let tape = Tape(), real = SystemMouth(player: tape.player), v = SpokenAnswers(mouth: real); defer { v.hush(); real.stop(); tape.end() }
            let deadline = ProcessInfo.processInfo.systemUptime + most; func left(_ s: Double) -> Double { max(0, min(s, deadline - ProcessInfo.processInfo.systemUptime)) }
            // The very first words of a voice nothing was done for yet, then the normal way.
            let raw = ProcessInfo.processInfo.systemUptime; real.speak(answers[l]![0], l) {}; let began = await until(left(20)) { tape.first != nil }; guard began else { throw XCTSkip("macOS's voice service gives no sound, \(l)") }; let cold = tape.first! - raw
            real.stop(); v.set(on: true, language: l); try await Task.sleep(for: .seconds(1))
            var firsts: [Double] = [], stops: [Double] = [], calls: [Double] = [], afterStop: [Double] = [], heard: [Int: [Double]] = [:], ends = 0
            for i in 0..<12 {
                let text = answers[l]![i % 3]; tape.clear()
                let a = ProcessInfo.processInfo.systemUptime; v.say(text, language: l)
                let came = await until(left(10)) { tape.first != nil }; XCTAssertTrue(came, "no sound in time, \(l) \(i)"); guard came else { return }
                if ProcessInfo.processInfo.environment["GLIDE_SPEAK"] == "1" { FileHandle.standardError.write(Data(String(format: "speak \(l.rawValue) \(i): %.0f ms\n", (tape.first! - a) * 1000).utf8)) }
                (i % 3 == 1 ? { afterStop.append($0) } : { firsts.append($0) })(tape.first! - a)
                if i % 3 == 0 {
                    try await Task.sleep(for: .milliseconds(200))       // in the middle of a word, then the next answer comes at once
                    let h = ProcessInfo.processInfo.systemUptime; v.hush(); calls.append(ProcessInfo.processInfo.systemUptime - h); XCTAssertFalse(v.isTalking)
                    if i % 2 == 0 { try await Task.sleep(for: .milliseconds(600)); let n = tape.loud; stops.append(max(0, tape.last! - h)); try await Task.sleep(for: .milliseconds(300)); XCTAssertEqual(tape.loud, n, "nothing comes back") } else { try await Task.sleep(for: .milliseconds(50)); stops.append(max(0, tape.last! - h)) }
                } else { let over = await until(left(15)) { !v.isTalking }; if over { ends += 1; heard[i % 3, default: []].append(tape.voiced) } }
            }
            print("MEASURED speak \(l.rawValue): say to first sound \(ms(firsts)), right after an interruption \(ms(afterStop)), \(Int(cold * 1000)) ms with a cold voice; hush returns \(ms(calls)), last sound after hush \(ms(stops)); \(ends) of 8 told their end")
            XCTAssertLessThan(stops.max()!, 0.1); XCTAssertLessThan(calls.max()!, 0.1); XCTAssertEqual(ends, 8); for h in heard.values { XCTAssertGreaterThan(h.min()!, h.max()! * 0.99, "each answer is said to its end: \(h)") }
        }
    }
}

final class SpokenTextTests: XCTestCase {
    private func check(_ l: Language, _ list: [(String, String)], line: UInt = #line) { for (a, b) in list { XCTAssertEqual(SpokenText.clean(a, l), b, a, line: line) } }
    func testMarkdownGoes() {
        check(.en, [("**Done.** I opened `Notes`.", "Done. I opened Notes."), ("## Today\n- Call *Marie*\n- Buy milk\n\n1. Pay rent", "Today. Call Marie. Buy milk. Pay rent."), ("Look:\n```swift\nlet a = 1\n```\nThat is it.", "Look: That is it."),
                    ("| City | Rain |\n|---|---|\n| Paris | no |", "City, Rain. Paris, no."), ("See [the guide](https://a.example.com/x?y=1).", "See the guide."), ("Great 🎉 work ✅", "Great work."), ("snake_case_name and 2 * 3 * 4", "snake_case_name and 2 * 3 * 4."), ("> quoted", "quoted."), ("", ""), ("```\nonly code\n```", "")])
    }
    func testAddressesAreShort() {
        check(.en, [("It is on https://www.lemonde.fr/politique/article/2026/12/x_123.html?a=b#c.", "It is on lemonde.fr."), ("Open github.com/apple/swift, then www.apple.com/fr/.", "Open github.com, then apple.com."), ("Write to marie@example.com.", "Write to marie@example.com."),
                    ("Saved as ~/Documents/Bills/june.pdf.", "Saved as june.pdf."), ("Try https://user:secret@site.io/a", "Try site.io."), ("Yes and/or no", "Yes and/or no."), ("http://localhost:3000/a works", "localhost works.")])
    }
    func testMoney() {
        check(.fr, [("Ça coûte 12,50 €.", "Ça coûte 12 euros 50."), ("1 €", "1 euro."), ("1 234,56 €", "1234 euros 56."), ("1,2 M€ de ventes", "1,2 million d'euros de ventes."), ("3 M€", "3 millions d'euros."), ("0,05 €", "5 centimes."), ("€20", "20 euros."), ("-5 €", "moins 5 euros."), ("5-10 €", "5 à 10 euros."), ("12 000 $", "12000 dollars.")])
        check(.en, [("It costs €12.50.", "It costs 12 euros 50."), ("$1", "1 dollar."), ("$3.20", "3 dollars 20."), ("$1.2M", "1.2 million dollars."), ("£0.99", "99 pence."), ("$1,234", "1234 dollars."), ("$5 billion", "5 billion dollars."), ("39.99 EUR a month", "39 euros 99 a month."), ("€10.00", "10 euros."), ("You owe -€5", "You owe minus 5 euros.")])
    }
    func testTimesAndDates() {
        check(.fr, [("Rendez-vous à 15h30.", "Rendez-vous à 15 heures 30."), ("à 09:05", "à 9 heures 5."), ("12:00", "midi."), ("00:15", "minuit 15."), ("De 9h-10h", "De 9 heures à 10 heures."), ("1 h", "1 heure."), ("2 h", "2 heures."), ("le 2026-12-01", "le 1er décembre 2026.")])
        check(.en, [("At 15:30.", "At 3:30 PM."), ("At 9:30.", "At 9:30."), ("At 3:00 pm", "At 3 PM."), ("9:00-10:30", "9 o'clock to 10:30."), ("At 12:00", "At noon."), ("On 2026-12-26", "On December 26, 2026."), ("The score was 3:2", "The score was 3:2."), ("It took 1:23:45", "It took 1:23:45."), ("Ratio 45:99", "Ratio 45:99.")])
    }
    func testUnitsAndNumbers() {
        check(.fr, [("Il fait 12 °C, 80 % d'humidité.", "Il fait 12 degrés, 80 pour cent d'humidité."), ("1,5 km", "1,5 kilomètre."), ("120 km/h", "120 kilomètres heure."), ("12 500 abonnés", "12500 abonnés."), ("Il reste 212 Go", "Il reste 212 gigaoctets."), ("-3 °C", "moins 3 degrés."), ("Marie & Paul", "Marie et Paul.")])
        check(.en, [("12°C and 80%", "12 degrees and 80 percent."), ("1 km", "1 kilometre."), ("1.5 km", "1.5 kilometres."), ("16GB, 5 min, 3 s", "16 gigabytes, 5 minutes, 3 seconds."), ("5-10 km", "5 to 10 kilometres."), ("1,234,567 people", "1,234,567 people."), ("A → B", "A to B."),
                    // What must stay as it is.
                    ("Call 06-12-34-56-78", "Call 06-12-34-56-78."), ("macOS 26.5.1 and 5G", "macOS 26.5.1 and 5G."), ("COVID-19", "COVID-19."), ("Room 3B, 4 people", "Room 3B, 4 people."), ("iPhone 12 mini", "iPhone 12 mini.")])
    }
    func testAboutSixtyWordsAndAWholeSentence() {
        let ten = "One two three four five six seven eight nine ten. ", long = SpokenText.clean(String(repeating: ten, count: 9), .en)
        XCTAssertEqual(long.split(separator: " ").count, 60); XCTAssertTrue(long.hasSuffix("ten."))
        let endless = SpokenText.clean((1...50).map { "word\($0)," }.joined(separator: " ") + " " + (1...50).map { "more\($0)" }.joined(separator: " "), .en)
        XCTAssertTrue(endless.hasSuffix("word50."), endless)
        XCTAssertEqual(SpokenText.clean((1...100).map { _ in "word" }.joined(separator: " "), .en).split(separator: " ").count, 60)
        XCTAssertEqual(SpokenText.sentences("M. Dupont arrive à 3.5 km. Il est tard !"), ["M. Dupont arrive à 3.5 km.", "Il est tard !"])
        // Hostile or odd input must neither hang nor crash.
        for s in [String(repeating: "*", count: 20000), String(repeating: "[", count: 20000), String(repeating: "1 234", count: 4000), String(repeating: "a.", count: 10000), "99999999999999999999999 €", "\u{202E}€", String(repeating: "/a", count: 10000)] { let t = ContinuousClock.now; _ = SpokenText.clean(s, .fr); XCTAssertLessThan(ContinuousClock.now - t, .seconds(1), String(s.prefix(6))) }
    }
}
