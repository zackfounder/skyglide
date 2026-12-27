import AVFoundation
import GlideKit
import Speech
import XCTest
@testable import GlideVoice

/// The whole listener with the real recogniser on the sentences of `WakeCorpus`, spoken into files by macOS's voices and mixed with noise. No microphone and no speakers.
/// GLIDE_CORPUS=dev or kept. GLIDE_CORPUS_OUT writes a line for each sentence, GLIDE_CORPUS_CACHE keeps the sound between runs.
final class WakeCorpusTests: XCTestCase {
    static let rate = 16_000.0
    private static let env = ProcessInfo.processInfo.environment
    static let voices: [Language: (dev: [String], kept: [String])] = [
        .en: (["Samantha", "Daniel", "Karen", "Rishi", "Eddy (English (US))"], ["Moira", "Tessa", "Reed (English (US))", "Flo (English (UK))"]),
        .fr: (["Thomas", "Jacques", "Flo (French (France))", "Rocko (French (France))"], ["Amélie", "Sandy (French (France))", "Shelley (French (France))", "Eddy (French (France))"])]

    // MARK: Sound
    /// Speech from a file, at 16 kHz, without the silence around it, always equally loud.
    static func speech(_ text: String, _ voice: String) throws -> [Float] {
        let folder = env["GLIDE_CORPUS_CACHE"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.temporaryDirectory
        let key = "\(voice)|\(text)".utf8.reduce(UInt64(5381)) { ($0 &* 33) ^ UInt64($1) }, url = folder.appendingPathComponent("wake-\(key).wav")
        if !FileManager.default.fileExists(atPath: url.path) {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/say"); p.arguments = ["-v", voice, "-o", url.path, "--data-format=LEF32@16000", text]
            try p.run(); p.waitUntilExit(); guard p.terminationStatus == 0 else { throw XCTSkip("voice \(voice) is missing") }
        }
        defer { if env["GLIDE_CORPUS_CACHE"] == nil { try? FileManager.default.removeItem(at: url) } }
        let f = try AVAudioFile(forReading: url); guard f.length > 0, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)) else { throw XCTSkip("no sound") }
        try f.read(into: b); let all = Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)))
        guard let a = all.firstIndex(where: { abs($0) > 0.005 }), let z = all.lastIndex(where: { abs($0) > 0.005 }) else { throw XCTSkip("silent voice") }
        let s = Array(all[a...z]), g = 0.05 / rms(s); return s.map { max(-1, min(1, $0 * g)) }
    }
    static func rms(_ s: [Float]) -> Float { (s.reduce(0) { $0 + $1 * $1 } / Float(max(1, s.count))).squareRoot() }
    struct Dice: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s = s &* 6364136223846793005 &+ 1442695040888963407; var x = s; x ^= x >> 33; x = x &* 0xff51afd7ed558ccd; x ^= x >> 33; return x } }
    /// A fan or a street: more low than high sounds.
    static func hum(_ n: Int, _ d: inout Dice) -> [Float] { var a: Float = 0, b: Float = 0; return (0..<n).map { _ in let w = Float.random(in: -1...1, using: &d); a = 0.97 * a + 0.03 * w; b = 0.8 * b + 0.2 * w; return a * 3 + b * 0.6 + w * 0.05 } }
    /// Four people talking at once somewhere else.
    static func crowd(_ n: Int, _ l: Language, _ d: inout Dice) throws -> [Float] {
        var out = [Float](repeating: 0, count: n); let v = voices[l]!.dev, t = l == .en ? WakeCorpus.notEn : WakeCorpus.notFr
        for k in 0..<4 { var i = -Int.random(in: 0..<16000, using: &d); while i < n { for x in try speech(t[Int.random(in: (t.count - 25)..<t.count, using: &d)], v[k % v.count]) { if i >= 0, i < n { out[i] += x }; i += 1 } } }
        return out
    }
    enum Noise: String, CaseIterable { case quiet, hum20, hum10, crowd20, crowd10
        var under: Float? { switch self { case .quiet: nil; case .hum20, .crowd20: 20; case .hum10, .crowd10: 10 } } }

    // MARK: One sentence
    struct Heard { var woke: Double?, request: String?, at: Double?, stopped = false, dropped = false, events: [String] = [], reads = 0 }
    /// Gives the sound to the listener as a microphone does. Times are in seconds of sound, and the time the recogniser took on this Mac is added.
    static func play(_ sound: [Float], _ l: Language, _ reader: any ClipReading, time: WakeListener.Timing = .init()) async -> Heard {
        let w = WakeListener(make: { NoSource() }, reader: reader, time: time), out = Events(); w.language = l; w.onEvent = { out.add($0) }
        var h = Heard(), seen = 0; let step = Int(rate * 0.05)
        for i in stride(from: 0, to: sound.count, by: step) {
            let t = ProcessInfo.processInfo.systemUptime; w.feed(AudioChunk(samples: Array(sound[i..<min(sound.count, i + step)]), sampleRate: rate)); await w.quiet()
            let took = ProcessInfo.processInfo.systemUptime - t, now = Double(i + step) / rate + took, all = out.all
            for e in all[seen...] {
                switch e {
                case .woke: h.woke = h.woke ?? now
                case .request(let r): if h.request == nil { h.request = r; h.at = now }
                case .stop: h.stopped = true; h.at = h.at ?? now
                case .dropped: h.dropped = true
                default: break
                }
                if case .level = e { continue }; h.events.append(String(format: "%.2f ", now) + "\(e)")
            }
            seen = all.count
        }
        h.reads = w.reads; return h
    }
    static func mixed(_ voice: [Float], _ noise: Noise, _ l: Language, seed: Int, before: Double = 1.5, after: Double = 3) throws -> [Float] {
        var d = Dice(s: UInt64(seed) &* 7919 &+ 17); let a = Int(rate * before), n = a + voice.count + Int(rate * after)
        var out = (0..<n).map { _ in Float.random(in: -0.0005...0.0005, using: &d) }; for (i, x) in voice.enumerated() { out[a + i] += x }
        if let db = noise.under { let m = noise.rawValue.hasPrefix("hum") ? hum(n, &d) : try crowd(n, l, &d), g = 0.05 * pow(10, -db / 20) / rms(m); for i in 0..<n { out[i] += m[i] * g } }
        return out
    }
    override func tearDown() async throws { if #available(macOS 26.0, *) { for l in await AssetInventory.reservedLocales { await AssetInventory.release(reservedLocale: l) } } }
    static func ready(_ l: Language) async throws -> Noted { let r = Noted(); if let p = await r.problem(l) { throw XCTSkip("speech \(l.rawValue): \(p)") }; return r }
    static func middle(_ a: [Double]) -> String { guard !a.isEmpty else { return "none" }; let s = a.sorted(); return String(format: "median %.2f s, 9 of 10 under %.2f s", s[s.count / 2], s[min(s.count - 1, s.count * 9 / 10)]) }

    func testCorpus() async throws {
        guard let part = Self.env["GLIDE_CORPUS"] else { throw XCTSkip("long") }
        let kept = part == "kept"; var log = ""
        for l in Language.allCases where Self.env["GLIDE_CORPUS_L"].map({ $0 == l.rawValue }) ?? true {
            let r = try await Self.ready(l), names = kept ? Self.voices[l]!.kept : Self.voices[l]!.dev; _ = r.take()
            for noise in Noise.allCases where Self.env["GLIDE_CORPUS_NOISE"].map({ $0.contains(noise.rawValue) }) ?? true {
                for calls in [true, false] {
                    var woke = 0, tried = 0, lags: [Double] = [], ends: [Double] = [], right = 0, asked = 0
                    for x in WakeCorpus.lines(l, calls: calls) where x.isKept == kept {
                        let v = names[(x.n / 3 + noise.hashOf) % names.count]
                        let voice = try Self.speech(x.text, v), h = await Self.play(try Self.mixed(voice, noise, l, seed: x.n), l, r), heard = r.take(); tried += 1
                        var line = "\(l.rawValue)\t\(noise.rawValue)\t\(calls ? "call" : "not")\t\(h.woke == nil ? "asleep" : "woke")\t\(v)\t\(x.text)"
                        if let t = h.woke { woke += 1; if calls { let end = 1.5 + Double(try Self.speech(x.name, v).count) / Self.rate; lags.append(max(0, t - end)); line += String(format: "\tlag %.2f", t - end) } }
                        if calls, x.text != x.name { asked += 1; if h.request != nil || h.stopped { right += 1; ends.append(h.at! - 1.5 - Double(voice.count) / Self.rate) } }
                        log += line + "\t\(h.request ?? (h.stopped ? "STOP" : "-"))\t[\(heard)]\n"
                    }
                    print("MEASURED corpus \(part) \(l.rawValue) \(noise.rawValue) \(calls ? "calls" : "others"): \(woke) of \(tried) woke" + (calls ? ", name to listening \(Self.middle(lags)); request came \(right) of \(asked), \(Self.middle(ends)) after the voice" : ""))
                    if let o = Self.env["GLIDE_CORPUS_OUT"] { try log.write(toFile: o, atomically: true, encoding: .utf8) }
                }
            }
        }
    }
}
private extension WakeCorpusTests.Noise { var hashOf: Int { Self.allCases.firstIndex(of: self)! } }
