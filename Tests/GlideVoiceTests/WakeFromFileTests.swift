import AVFoundation
import GlideKit
import Speech
import XCTest
@testable import GlideVoice

/// The real recognisers and the whole listener, on audio made by `say -o`. No microphone. GLIDE_WAKE=1 runs the long lists too.
final class WakeFromFileTests: XCTestCase {
    static let rate = 22050.0
    static func samples(_ text: String, voice: String) throws -> [Float] {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("glide-\(UUID().uuidString).aiff")
        defer { try? FileManager.default.removeItem(at: url) }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/say"); p.arguments = ["-v", voice, "-o", url.path, text]
        try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0, let file = try? AVAudioFile(forReading: url), file.length > 0, file.processingFormat.sampleRate == rate,
              let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else { throw XCTSkip("voice \(voice) is missing") }
        try file.read(into: b)
        let all = Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)))
        guard let a = all.firstIndex(where: { abs($0) > 0.01 }), let z = all.lastIndex(where: { abs($0) > 0.01 }) else { throw XCTSkip("silent voice") }
        return Array(all[a...z])
    }
    static func room(_ s: Double) -> [Float] { (0..<Int(rate * s)).map { _ in Float.random(in: -0.0015...0.0015) } }

    override func tearDown() async throws {
        if #available(macOS 26.0, *) { for l in await AssetInventory.reservedLocales { await AssetInventory.release(reservedLocale: l) } }
    }

    /// Plays one sentence into the listener as a microphone would, only faster, and returns what came out.
    /// "Daniel+Thomas" says the name with the first voice and the rest with the second, like a French speaker who says the English name well.
    private func voice(_ text: String, _ voice: String, _ name: String) throws -> [Float] {
        let v = voice.split(separator: "+").map(String.init); guard v.count == 2, !name.isEmpty else { return try Self.samples(text, voice: v.last!) }
        let rest = String(text.dropFirst(name.count)), gap = rest.contains("slnc") ? 0.9 : 0.06
        func level(_ a: [Float]) -> [Float] { let m = a.map(abs).max()!; return a.map { $0 * 0.5 / m } }
        return level(try Self.samples(name, voice: v[0])) + (rest.isEmpty ? [] : Self.room(gap) + level(try Self.samples(rest.replacingOccurrences(of: "[[slnc 900]]", with: ""), voice: v[1])))
    }
    /// Something like a song from the speakers: chords that change, a beat, and no silence.
    static func song(_ s: Double, _ loud: Float) -> [Float] {
        let roots: [Double] = [110, 146.8, 98, 130.8]
        return (0..<Int(rate * s)).map { i in
            let t = Double(i) / rate, r = roots[Int(t / 1.2) % 4], beat = exp(-(t.truncatingRemainder(dividingBy: 0.5)) * 9)
            let c = sin(2 * .pi * r * t) + 0.6 * sin(2 * .pi * r * 1.5 * t) + 0.4 * sin(2 * .pi * r * 2.52 * t) + beat * (Double.random(in: -1...1) + 2 * sin(2 * .pi * 60 * t))
            return Float(c) * 0.45 * loud
        }
    }
    private var song: Float = 0
    private func play(_ text: String, _ voice: String, name: String = "", _ l: Language, _ reader: any ClipReading) async throws -> [WakeListener.Event] {
        let w = WakeListener(make: { NoSource() }, reader: reader), out = Events()
        w.language = l; w.onEvent = { out.add($0) }
        var audio = Self.room(song > 0 ? 5 : 0.8) + (try self.voice(text, voice, name)) + Self.room(5.6); let step = Int(Self.rate * 0.05)
        if song > 0 { let m = Self.song(Double(audio.count) / Self.rate + 0.1, song); for i in audio.indices { audio[i] += m[i] } }
        for i in stride(from: 0, to: audio.count, by: step) { w.feed(AudioChunk(samples: Array(audio[i..<min(audio.count, i + step)]), sampleRate: Self.rate)); await w.quiet() }
        return out.all
    }

    struct Count { var tried = 0, woke = 0, right = 0, wrong: [String] = [] }
    func calls(_ l: Language, _ voices: [String], _ names: [String], _ asks: [(String, [String])], _ reader: Noted) async throws -> Count {
        var c = Count()
        for v in voices { for n in names { for (ask, words) in asks {
            guard let e = try? await play(n + ask, v, name: n, l, reader) else { continue }
            c.tried += 1; let heard = reader.take()
            let woke = e.contains(.woke), said = e.compactMap { if case .request(let t) = $0 { return t }; return nil }.first
            if woke { c.woke += 1 }
            let ok = words.isEmpty ? woke && said == nil : said.map { s in words.allSatisfy { Phrase.normal(s).contains($0) } && WakeName.find(s) == nil } ?? false
            if ok { c.right += 1 } else { c.wrong.append("\(v), \(n + ask): \(woke ? "woke" : "asleep"), \(said ?? "no request") [\(heard)]") }
        } } }
        return c
    }
    func misses(_ l: Language, _ voices: [String], _ lines: [String], _ reader: Noted) async throws -> Count {
        var c = Count()
        for v in voices { for s in lines {
            guard let e = try? await play(s, v, l, reader) else { continue }
            c.tried += 1; let heard = reader.take()
            if e.contains(.woke) { c.woke += 1; c.wrong.append("\(v), \(s): \(e.filter { if case .level = $0 { return false }; return true }) [\(heard)]") }
        } }
        return c
    }
    func report(_ what: String, _ c: Count) { print("MEASURED wake \(what): \(c.tried) tried, \(c.woke) woke, \(c.right) right"); c.wrong.forEach { print("  WRONG", $0) } }
    func ready(_ l: Language) async throws -> Noted {
        let r = Noted(); if let p = await r.problem(l) { throw XCTSkip("speech \(l.rawValue): \(p)") }
        return r
    }
    private var long: Bool { ProcessInfo.processInfo.environment["GLIDE_WAKE"] == "1" }

    static let names = ["Hey Skyglide", "Hey sky glide", "Hey sky", "Sky glide", "Skyglide", "Glide", "Hey glide"]
    static let nearEnglish = ["Hey Siri, what time is it", "The sky is blue today", "Sky News is on at six", "Hey guys, are you ready", "I use Skyglide every day", "We watched the birds glide over the lake", "Skylight windows are expensive",
        "Hi, how are you doing", "Hey Kyle, open the door", "Slide the box over here", "Skype is not working again", "Skyglide is a very good app", "Glide over to the other side", "He skied all day long", "The skyline looks great tonight",
        "Guide me through the menu", "Hey, is anyone there", "They glide through the air", "Open notes and write hello", "Did you see that hey sky thing", "Okay Google, play some music", "Hey Alexa, stop the timer", "Skydiving is dangerous", "My guide was late", "Hey, slide over"]
    static let nearFrench = ["Dis Siri, quelle heure est-il", "Le ciel est bleu aujourd'hui", "Est-ce qu'il ouvre le garage", "Et ce qui compte, c'est le résultat", "Il a glissé sur la glace", "Hé, tu viens manger ce soir", "On va faire du ski demain",
        "J'utilise Skyglide tous les jours", "Le guide est en retard", "Escalier ou ascenseur, tu choisis", "Qu'est-ce qui se passe ici", "Les églises sont fermées", "Eh bien, on y va", "La skyline de New York est belle", "Skype ne marche plus",
        "Ouvre Notes et écris bonjour", "Hé Kylian, passe le ballon", "C'est qui déjà ce type", "Glisse le fichier dans le dossier", "Dis Google, mets de la musique", "Eh, skie moins vite", "Skyglide est une bonne application"]

    func testEnglishCalls() async throws {
        let r = try await ready(.en), voices = long ? ["Samantha", "Daniel", "Karen", "Rishi", "Reed (English (US))", "Moira"] : ["Samantha"]
        let c = try await calls(.en, voices, long ? Self.names : ["Hey Skyglide", "Sky glide"], [(" open notes", ["open", "note"]), ("", []), (" [[slnc 900]] scroll down a little", ["scroll down"])], r)
        report("English calls", c); XCTAssertGreaterThan(Double(c.right), Double(c.tried) * (long ? 0.85 : 0.6))
    }
    func testFrenchCalls() async throws {
        let r = try await ready(.fr), asks = [(" ouvre le calendrier", ["ouvre", "calendrier"]), ("", []), (" [[slnc 900]] descends un peu", ["un peu"])]
        let c = try await calls(.fr, long ? ["Daniel+Thomas", "Samantha+Jacques", "Karen+Thomas", "Reed (English (US))+Jacques"] : ["Daniel+Thomas"], long ? Self.names : ["Hey Skyglide", "Hey glide"], asks, r)
        report("French calls, English name", c); XCTAssertGreaterThan(Double(c.right), Double(c.tried) * (long ? 0.7 : 0.6))
        // Made up spellings, so that a French voice says the name with a French accent. Hard for both recognisers, so only measured.
        if long { report("French calls, French accent", try await calls(.fr, ["Thomas", "Jacques"], ["Hé skaï glaïde", "Hé skaï", "Skaï glaïde", "Glaïde", "Hé glaïde"], asks, r)) }
    }
    /// The name set as "Glide", said in English by a French speaker, and with music on.
    static let accent = ["Hé glaïde", "Hey glaïd", "Eille glaïde", "Hé gla\u{EF}de"]
    func testTheNameWithAFrenchAccent() async throws {
        let r = try await ready(.en); WakeName.choose("Glide")
        let c = try await calls(.en, long ? ["Thomas+Daniel", "Jacques+Daniel", "Amélie+Daniel", "Eddy (French (France))+Daniel", "Flo (French (France))+Daniel", "Rocko (French (France))+Daniel"] : ["Thomas+Daniel"], long ? Array(Self.accent.prefix(3)) : ["Hé glaïde"], [(" open notes", ["open", "note"]), ("", [])], r)
        report("French accent, name Glide", c)
    }
    /// "Glide" and nothing before it, in English and with a French accent.
    func testJustGlide() async throws {
        let r = try await ready(.en); WakeName.choose("Glide"); let asks = [(" open notes", ["open", "note"]), (", open up Google", ["open", "google"])]
        let en = try await calls(.en, long ? ["Samantha", "Daniel", "Karen", "Rishi", "Moira"] : ["Samantha", "Daniel"], ["Glide"], asks, r); report("just Glide, English", en)
        XCTAssertGreaterThan(Double(en.right), Double(en.tried) * 0.6)
        report("just Glide, French accent", try await calls(.en, long ? ["Thomas+Daniel", "Jacques+Daniel", "Amélie+Daniel"] : ["Thomas+Daniel"], ["glaïde", "glaïd"], asks, r))
    }
    func testTheNameOverMusic() async throws {
        let r = try await ready(.en); WakeName.choose("Glide"); defer { song = 0 }
        for loud: Float in long ? [0.01, 0.03, 0.08] : [0.03] {
            song = loud
            report("over music \(loud)", try await calls(.en, long ? ["Samantha", "Daniel", "Karen"] : ["Samantha"], ["Hey glide"], [(" open notes", ["open", "note"]), (" what time is it", ["time"])], r))
        }
        print("MEASURED others record now: \(AudioUse.othersRecord), sound plays now: \(AudioUse.isPlaying)")
    }
    func testNearMisses() async throws {
        let en = try await misses(.en, long ? ["Samantha", "Daniel", "Karen", "Rishi"] : ["Samantha"], long ? Self.nearEnglish : Array(Self.nearEnglish.prefix(8)), try await ready(.en)); report("English near misses", en)
        let fr = try await misses(.fr, long ? ["Thomas", "Jacques", "Amélie"] : ["Thomas"], long ? Self.nearFrench : Array(Self.nearFrench.prefix(8)), try await ready(.fr)); report("French near misses", fr)
        XCTAssertLessThanOrEqual(en.woke + fr.woke, (en.tried + fr.tried) / 25)
    }
}

/// Remembers what the recogniser wrote, to explain a miss.
final class Noted: ClipReading, @unchecked Sendable {
    private let r = ClipReader(), lock = NSLock(); private var v: [String] = []
    /// Leaves out what the English ear wrote, which is how it was before both were compared.
    var forgetsText = false
    func take() -> String { lock.withLock { defer { v = [] }; return v.joined(separator: " / ") } }
    func problem(_ l: Language) async -> SpeechFailure? { await r.problem(l) }
    func prewarm(_ l: Language) async { await r.prewarm(l) }
    func text(_ c: [AudioChunk], _ l: Language) async -> String? { let t = await r.text(c, l); lock.withLock { v.append(t ?? "-") }; return t }
    func english(_ c: [AudioChunk]) async -> Heard { let e = await r.english(c); lock.withLock { v.append("<\(e.form.map { "\($0)" } ?? "no") \(String(format: "%.2f", e.end)) \(e.text)>") }; return (e.form, e.end, e.alone, forgetsText ? "" : e.text) }
}
final class NoSource: AudioSource, @unchecked Sendable { func prewarm() {}; func start(_ sink: @escaping @Sendable (AudioChunk) -> Void) throws {}; func stop() {} }
final class Events: @unchecked Sendable {
    private let lock = NSLock(); private var v: [WakeListener.Event] = []
    func add(_ e: WakeListener.Event) { lock.withLock { v.append(e) } }
    var all: [WakeListener.Event] { lock.withLock { v } }
}
