import Accelerate
import GlideKit
import XCTest
@testable import GlideVoice

final class ClipLab: XCTestCase {
    static func high(_ s: [Float]) -> [Float] { var x1: Float = 0, y1: Float = 0; let a: Float = 0.93; return s.map { x in let y = a * (y1 + x - x1); x1 = x; y1 = y; return y } }
    func testLab() async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_LAB"] != nil else { throw XCTSkip("lab") }
        for l in Language.allCases {
            let r = try await WakeCorpusTests.ready(l), v = WakeCorpusTests.voices[l]!.dev, all = WakeCorpus.lines(l, calls: true).filter { !$0.isKept }.prefix(26)
            for noise in [WakeCorpusTests.Noise.quiet, .hum20, .hum10, .crowd20, .crowd10] {
                var hit: [String: Int] = [:], ex: [String: [String]] = [:], took = 0.0, n = 0
                for x in all {
                    let voice = v[(x.n / 3) % v.count], s = try WakeCorpusTests.speech(x.text, voice), name = Double(try WakeCorpusTests.speech(x.name, voice).count) / 16000
                    let sound = try WakeCorpusTests.mixed(s, noise, l, seed: x.n, before: 3, after: 1), total = Double(s.count) / 16000 + 3
                    for filter in ["raw", "high"] { let f = filter == "raw" ? sound : Self.high(sound)
                        for lead in [0.2, 0.4, 0.8, 1.5, 2.5] { for tail in [0.25, 0.8, 1.5] {
                            let a = Int((3 - lead) * 16000), b = min(f.count, Int(min(3 + name + tail, total + 0.4) * 16000)), t = ProcessInfo.processInfo.systemUptime
                            let text = await r.text([AudioChunk(samples: Array(f[a..<b]), sampleRate: 16000)], l) ?? ""; took += ProcessInfo.processInfo.systemUptime - t; n += 1
                            let key = "\(filter) lead \(lead) tail \(tail)"; if WakeName.find(text) != nil { hit[key, default: 0] += 1 } else { hit[key, default: 0] += 0; ex[key, default: []].append("\(x.text)=>\(text)") }
                        } }
                    }
                }
                print("LAB \(l.rawValue) \(noise.rawValue) of \(all.count), a reading \(Int(took / Double(n) * 1000)) ms"); for (k, c) in hit.sorted(by: { $0.key < $1.key }) { print("LAB   \(k): \(c)") }
                print("LAB   e.g.", (ex["raw lead 1.5 tail 0.8"] ?? []).prefix(12).joined(separator: " ; "))
            }
        }
    }
}
