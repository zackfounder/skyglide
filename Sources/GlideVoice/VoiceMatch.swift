import Accelerate
import Foundation
import GlideKit

/// Tells whether the voice that said the name is the one that was enrolled, so that a video or a friend does not open the pill.
///
/// Off unless the user switches it on. It is a convenience and no lock: a recording or a similar voice gets through. It may only ever make
/// Skyglide ignore a call. Nothing may be allowed, or asked less often, because a voice matched.
///
/// macOS has no public way to tell voices apart, so this compares the colour of the sound (mel cepstra) with what 34 made up voices have in
/// common. The voiceprint is a list of numbers on this Mac, readable by this user only. No sound is kept.
public final class VoiceMatch: @unchecked Sendable {
    public enum Verdict: Sendable, Equatable { case yes, no, unsure }
    /// `score`: how alike, 1 at most, around 0 for a stranger. `seconds`: speech it was judged by.
    public struct Check: Sendable, Equatable { public let verdict: Verdict, score: Float, seconds: Double }
    public enum Problem: Error, Sendable, Equatable { case tooShort(sentence: Int), notAlike, notSaved
        public func message(_ l: Language) -> String {
            switch self {
            case .tooShort(let n): l == .fr ? "Je n'ai pas bien entendu la phrase \(n + 1). Pouvez-vous la relire\u{202F}?" : "I did not catch sentence \(n + 1). Could you read it again?"
            case .notAlike: l == .fr ? "Les phrases ne se ressemblent pas assez. Réessayez dans un endroit calme." : "The sentences do not sound alike enough. Try again somewhere quiet."
            case .notSaved: l == .fr ? "Je n’ai pas pu enregistrer votre voix." : "I could not save your voice."
            }
        }
    }
    /// What the user reads. Ordinary words with many different sounds, and without the name.
    public static func sentences(_ l: Language) -> [String] {
        l == .fr ? ["Le soleil du matin brille sur le vieux port, et cinq bateaux partent avant midi.", "Ma sœur garde un petit jardin où elle fait pousser des haricots, du thym et des roses jaunes.", "Tu préfères le long chemin près de la rivière, ou le plus court à travers la forêt ?"]
                 : ["The quick morning light fell over the old harbour, and five boats left before noon.", "My sister keeps a small garden where she grows beans, thyme and yellow roses.", "Would you choose the long road by the river, or the short one through the woods?"]
    }

    private let file: URL, crowd: VoiceCrowd, lock = NSLock(); private var _print: [Float]?
    /// `folder` is the app's own data folder.
    public convenience init(folder: URL) { self.init(folder: folder, crowd: .shared) }
    init(folder: URL, crowd: VoiceCrowd) { self.crowd = crowd; file = folder.appendingPathComponent("voiceprint"); _print = Self.read(file, crowd.size) }
    public var isEnrolled: Bool { print != nil }
    var print: [Float]? { lock.withLock { _print } }

    /// One recording per sentence. Nothing changes when it throws.
    public func enrol(_ samples: [[Float]], sampleRate: Double) throws {
        let clips = samples.map { VoiceSound.at16k($0, sampleRate) }, heard = clips.map(VoiceSound.frames)
        guard clips.count >= 3 else { throw Problem.tooShort(sentence: clips.count) }
        if let i = heard.firstIndex(where: { $0.seconds < 1.5 }) { throw Problem.tooShort(sentence: i) }
        // Also as they would sound in a louder or more echoing room, so that the room is not taken for the voice.
        let parts = clips.indices.map { i in ([heard[i]] + (0..<3).map { VoiceSound.frames(VoiceSound.elsewhere(clips[i], $0, seed: UInt64(i * 3 + $0 + 1))) }).map(crowd.counts) }
        // Each sentence must be known by the others: one of them could be somebody else, or a television.
        for i in clips.indices {
            let others = crowd.colour(parts.indices.filter { $0 != i }.flatMap { parts[$0] }, hold: 24), own = crowd.colour([parts[i][0]], hold: 4)
            if vDSP.dot(others, own) < Self.floor(heard[i].seconds) { throw Problem.notAlike }
        }
        let new = crowd.colour(parts.flatMap { $0 }, hold: 24)
        guard new.allSatisfy(\.isFinite), Self.write(new, file) else { throw Problem.notSaved }
        lock.withLock { _print = new }
    }
    /// `unsure` when nobody is enrolled or too little was said. Callers ignore the call on `no` only.
    public func matches(_ samples: [Float], sampleRate: Double) -> Check {
        guard let mine = print else { return Check(verdict: .unsure, score: 0, seconds: 0) }
        let heard = VoiceSound.frames(VoiceSound.at16k(samples, sampleRate)), s = heard.seconds
        guard s >= Self.least else { return Check(verdict: .unsure, score: 0, seconds: s) }
        let score = vDSP.dot(mine, crowd.colour([crowd.counts(heard)], hold: 4)), low = Self.floor(s)
        return Check(verdict: score < low ? .no : score < low + 0.1 ? .unsure : .yes, score: score, seconds: s)
    }
    public func forget() { lock.withLock { _print = nil }; try? FileManager.default.removeItem(at: file) }

    /// Less speech than this says nothing.
    static let least = 0.3
    /// Under this it is somebody else. Short speech has fewer sounds in common with the voiceprint, so less is asked of it.
    /// Set on made up voices that the measurements do not use, low on purpose: people change from day to day more than those voices do.
    static let floors: [(seconds: Double, score: Float)] = [(0.4, 0.14), (0.9, 0.16), (1.6, 0.2), (3, 0.23)]
    static func floor(_ s: Double) -> Float {
        guard let i = floors.firstIndex(where: { $0.seconds > s }) else { return floors.last!.score }
        guard i > 0 else { return floors[0].score }
        let a = floors[i - 1], b = floors[i]; return a.score + (b.score - a.score) * Float((s - a.seconds) / (b.seconds - a.seconds))
    }

    // MARK: The file
    private static let sign = Data("SKV1".utf8)
    private static func read(_ f: URL, _ size: Int) -> [Float]? {
        guard let d = try? Data(contentsOf: f), d.count == sign.count + size * 4, d.prefix(4) == sign else { return nil }
        let v = [Float](unsafeUninitializedCapacity: size) { b, n in _ = d.dropFirst(4).copyBytes(to: b); n = b.count }
        return v.allSatisfy(\.isFinite) ? v : nil
    }
    /// Never readable by others, not even while it is written.
    private static func write(_ v: [Float], _ f: URL) -> Bool {
        let fm = FileManager.default, tmp = f.appendingPathExtension("new"); try? fm.removeItem(at: tmp)
        try? fm.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard fm.createFile(atPath: tmp.path, contents: sign + v.withUnsafeBytes { Data($0) }, attributes: [.posixPermissions: 0o600]) else { return false }
        if rename(tmp.path, f.path) == 0 { return true }
        try? fm.removeItem(at: tmp); return false
    }
}

/// Speech as short frames of 19 cepstra, only those where somebody speaks.
struct VoiceSound {
    static let bands = 30, size = 19, window = 400, hop = 160
    /// Frame after frame.
    var x: [Float] = []
    var count: Int { x.count / Self.size }
    var seconds: Double { Double(count * Self.hop) / 16000 }

    private static let half = 257
    private static let hamming = vDSP.window(ofType: Float.self, usingSequence: .hamming, count: window, isHalfWindow: false)
    private static let fft = vDSP.FFT(log2n: 9, radix: .radix2, ofType: DSPSplitComplex.self)!
    /// Bins by bands, and bands by cepstra, ready to be multiplied from the right.
    private static let mel: [Float] = {
        func m(_ f: Float) -> Float { 1127 * log(1 + f / 700) }
        let low = m(100), step = (m(7000) - low) / Float(bands + 1)
        return (0..<half).flatMap { k in (0..<bands).map { b in max(0, 1 - abs(m(Float(k) * 31.25) - low - step * Float(b + 1)) / step) } }
    }()
    private static let cosines: [Float] = (0..<bands).flatMap { b in (1...size).map { c in cos(Float.pi * Float(c) * (Float(b) + 0.5) / Float(bands)) * sqrt(2 / Float(bands)) } }
    private static let hush: [Float] = (0..<bands).map { 3 / (1 + Float($0) * 0.25) }

    static func frames(_ s: [Float]) -> VoiceSound {
        let n = (s.count - window) / hop + 1; guard s.count >= window, n > 5 else { return VoiceSound() }
        var loud = [Float](repeating: 0, count: n), power = [Float](repeating: 0, count: n * half), pre = s
        s.withUnsafeBufferPointer { p in
            for t in 0..<n { var e: Float = 0; vDSP_measqv(p.baseAddress! + t * hop, 1, &e, vDSP_Length(window)); loud[t] = 10 * log10(e + 1e-12) }
            var k: Float = -0.97; vDSP_vsma(p.baseAddress!, 1, &k, p.baseAddress! + 1, 1, &pre[1], 1, vDSP_Length(s.count - 1))
        }
        let order = loud.sorted(), peak = order[Int(Double(n) * 0.95)], low = order[Int(Double(n) * 0.05)], gate = max(peak - 25, min(low + 8, peak - 12))
        guard peak > -75 else { return VoiceSound() }
        var re = [Float](repeating: 0, count: 256), im = re, buf = [Float](repeating: 0, count: 512)
        for t in 0..<n where loud[t] > gate {
            pre.withUnsafeBufferPointer { vDSP_vmul($0.baseAddress! + t * hop, 1, hamming, 1, &buf, 1, vDSP_Length(window)) }
            re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { i in
                var z = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                buf.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &z, 1, 256) }
                fft.forward(input: z, output: &z)
                let top = i[0]; i[0] = 0
                power.withUnsafeMutableBufferPointer { vDSP_zvmags(&z, 1, $0.baseAddress! + t * half, 1, 256); $0[t * half + 256] = top * top }
            } }
        }
        let on = (0..<n).filter { loud[$0] > gate }, T = on.count
        var heard = [Float](); heard.reserveCapacity(T * half); for t in on { heard += power[t * half..<(t + 1) * half] }
        var m = times(heard, mel, T, half, bands)
        // The same soft noise under every clip, as loud as a set part of its speech: a quiet room and a loud one then look alike.
        let under = vDSP.mean(m) * 0.12589, base = hush.map { $0 * under + 1e-12 }
        for t in 0..<T { for b in 0..<bands { m[t * bands + b] += base[b] } }
        return VoiceSound(x: times(vForce.log(m), cosines, T, bands, size))
    }
    static func times(_ a: [Float], _ b: [Float], _ rows: Int, _ inner: Int, _ columns: Int) -> [Float] {
        var c = [Float](repeating: 0, count: rows * columns); vDSP_mmul(a, 1, b, 1, &c, 1, vDSP_Length(rows), vDSP_Length(columns), vDSP_Length(inner)); return c
    }

    /// Any microphone rate to 16 kHz.
    static func at16k(_ s: [Float], _ rate: Double) -> [Float] {
        let r = Int(rate.rounded()); guard r != 16000 else { return s }; guard r >= 8000, r <= 384_000, s.count > 1 else { return [] }
        var a = r, b = 16000; while b != 0 { (a, b) = (b, a % b) }
        let up = 16000 / a, down = r / a, wide = max(1, Double(r) / 16000), side = Int(12 * wide), n = 2 * side + 1
        // One small filter for each place that an output can have between two inputs.
        let filters = (0..<up).map { p -> [Float] in
            let f = (0..<n).map { i -> Double in
                let t = Double(i - side) - Double(p) / Double(up), u = t / Double(side + 1), c = t / wide * 0.94
                return (abs(c) < 1e-9 ? 1 : sin(.pi * c) / (.pi * c)) * 0.5 * (1 + cos(.pi * u))
            }, sum = f.reduce(0, +)
            return f.map { Float($0 / sum) }
        }
        let pad = [Float](repeating: 0, count: side), x = pad + s + pad + [0]
        return x.withUnsafeBufferPointer { p in (0..<(s.count * up / down)).map { i in var v: Float = 0; vDSP_dotpr(p.baseAddress! + i * down / up, 1, filters[i * down % up], 1, &v, vDSP_Length(n)); return v } }
    }

    /// The same speech with noise, or with noise and the echo of a room. Always the same for the same seed.
    static func elsewhere(_ s: [Float], _ kind: Int, seed: UInt64) -> [Float] {
        var state = seed, x = s
        func hiss(_ n: Int) -> [Float] {
            (0..<n).map { _ in state &+= 0x9E37_79B9_7F4A_7C15; var z = state; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; z ^= z >> 31
                // Two halves of one number added: close enough to noise.
                return Float(z >> 40) / 8_388_608 + Float(z & 0xFF_FFFF) / 8_388_608 - 2 }
        }
        if kind == 2 {
            var h = hiss(4000); for i in h.indices { h[i] *= i < 80 ? 0 : exp(-6.9 * Float(i) / 5600) }
            let g = sqrt(0.25 / vDSP.sumOfSquares(h)); h = h.map { $0 * g }; h[0] = 1
            x = vDSP.convolve([Float](repeating: 0, count: h.count - 1) + s, withKernel: Array(h.reversed()))
        }
        let power = vDSP.mean(x.map { $0 * $0 }.sorted().suffix(max(1, x.count / 2)))
        var slow: Float = 0; let noise = hiss(x.count).map { v -> Float in slow = 0.95 * slow + 0.3 * v; return slow + 0.1 * v }
        let level = sqrt(power * pow(10, -[Float(10), 20, 25][kind] / 10) / max(1e-12, vDSP.meanSquare(noise)))
        return vDSP.add(x.prefix(noise.count), vDSP.multiply(level, noise))
    }
}

/// What many voices have in common: 128 typical sounds. A voice is how it differs from them.
struct VoiceCrowd {
    static let shared = VoiceCrowd(VoiceBackground.numbers)
    let sounds: Int, size: Int
    /// Mean, 1 / variance, what a clip usually has already, and how much each number counts.
    private let mean: [Float], tight: [Float], usual: [Float], weight: [Float], share: [Float], ready: [Float], start: [Float]

    /// `n`: a share for each sound, then the four tables.
    init(_ n: [Float]) {
        let D = VoiceSound.size, M = n.count / (1 + 4 * D), S = M * D; sounds = M; size = S
        func table(_ i: Int) -> [Float] { Array(n[M + i * S..<M + (i + 1) * S]) }
        share = Array(n[0..<M]); mean = table(0); tight = table(1); usual = table(2); weight = table(3)
        var r = [Float](repeating: 0, count: 2 * S), k = share.map { log($0) }
        for m in 0..<M { for d in 0..<D { let u = mean[m * D + d], i = tight[m * D + d]; r[d * M + m] = u * i; r[(D + d) * M + m] = -0.5 * i; k[m] += 0.5 * log(i) - 0.5 * u * u * i } }
        ready = r; start = k
    }
    /// How often each typical sound was heard, and how far from it this voice was.
    func counts(_ s: VoiceSound) -> (n: [Float], f: [Float]) {
        let T = s.count, M = sounds, D = VoiceSound.size; guard T > 0 else { return ([Float](repeating: 0, count: M), [Float](repeating: 0, count: size)) }
        var both = [Float](repeating: 0, count: 2 * T * D)
        for t in 0..<T { for d in 0..<D { let v = s.x[t * D + d]; both[2 * t * D + d] = v; both[(2 * t + 1) * D + d] = v * v } }
        var g = VoiceSound.times(both, ready, T, 2 * D, M)
        for t in 0..<T {
            let r = t * M..<(t + 1) * M; var row = vDSP.add(g[r], start); row = vForce.exp(vDSP.add(-vDSP.maximum(row), row)); g.replaceSubrange(r, with: vDSP.divide(row, vDSP.sum(row)))
        }
        var turned = [Float](repeating: 0, count: T * M); vDSP_mtrans(g, 1, &turned, 1, vDSP_Length(M), vDSP_Length(T))
        var f = VoiceSound.times(turned, s.x, M, T, D); let n = (0..<M).map { vDSP.sum(turned[$0 * T..<($0 + 1) * T]) }
        for m in 0..<M { for d in 0..<D { let i = m * D + d; f[i] = (f[i] - n[m] * mean[i]) * sqrt(tight[i]) } }
        return (n, f)
    }
    /// One direction for all that was heard. `hold` keeps sounds that were hardly heard near the crowd.
    func colour(_ parts: [(n: [Float], f: [Float])], hold: Float) -> [Float] { let v = vDSP.multiply(vDSP.subtract(raw(parts, hold: hold), usual), weight); return vDSP.divide(v, sqrt(vDSP.sumOfSquares(v)) + 1e-9) }
    func raw(_ parts: [(n: [Float], f: [Float])], hold: Float) -> [Float] {
        var n = [Float](repeating: 0, count: sounds), f = [Float](repeating: 0, count: size); let D = VoiceSound.size
        for p in parts { vDSP.add(n, p.n, result: &n); vDSP.add(f, p.f, result: &f) }
        for m in 0..<sounds { let g = sqrt(share[m]) / (n[m] + hold); for d in 0..<D { f[m * D + d] *= g } }
        return f
    }
}
