import AVFAudio
import GlideKit

/// Skyglide's own sound: three soft notes like a struck wooden bar, made here from plain sine waves. Never changes the volume of the Mac.
public final class SoftTone: TimerRinging, @unchecked Sendable {
    static let rate = 44_100, length = 4.0
    private var player: AVAudioPlayer?      // only touched from the center's queue
    public init() {}

    public func ring(forAWhile: Bool) {
        player?.stop()
        guard let p = try? AVAudioPlayer(data: Self.wave) else { return }
        p.numberOfLoops = forAWhile ? Int(TimerCenter.ringSeconds / Self.length) - 1 : 0
        p.volume = forAWhile ? 0.35 : 0.7; player = p; p.play()
        if forAWhile { p.setVolume(1, fadeDuration: 20) }        // it wakes softly and then a little more
    }
    public func hush() { player?.stop(); player = nil }

    /// Four seconds, mono, 16 bit: the notes and then quiet, so repeating it breathes.
    static let samples: [Float] = {
        var out = [Float](repeating: 0, count: Int(Double(rate) * length))
        let notes: [(at: Double, hz: Double, loud: Double)] = [(0, 523.25, 0.8), (0.24, 659.25, 0.75), (0.48, 783.99, 0.9)]
        for n in notes {
            for (times, part, fade) in [(1.0, 1.0, 1.9), (2, 0.18, 3.5), (3.93, 0.10, 9)] {      // the slightly high fourth partial is what sounds like wood
                let first = Int(n.at * Double(rate)), step = 2 * Double.pi * n.hz * times / Double(rate)
                for k in first..<out.count {
                    let s = Double(k - first) / Double(rate); if s > 3.2 { break }
                    out[k] += Float(sin(Double(k - first) * step) * exp(-s * fade) * min(1, s / 0.012) * min(1, (3.2 - s) / 0.3) * part * n.loud)
                }
            }
        }
        let top = out.map(abs).max() ?? 1; return out.map { $0 / top * 0.5 }
    }()
    static let wave: Data = {
        var d = Data(); func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let bytes = samples.count * 2
        d += Data("RIFF".utf8); put(UInt32(36 + bytes)); d += Data("WAVEfmt ".utf8); put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16))
        d += Data("data".utf8); put(UInt32(bytes)); for s in samples { put(Int16(s * 32_767)) }
        return d
    }()
}
