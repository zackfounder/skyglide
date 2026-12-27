import XCTest
import GlideKit
@testable import GlideActions
@testable import GlideBrain
@testable import GlideVoice

/// Sound, keys and screen of a Mac that does not exist.
private final class StandIn: MacTouch, @unchecked Sendable {
    var level = 0.4, muted = false, playing = true
    func volume() -> (level: Double, muted: Bool)? { (level, muted) }
    func setVolume(_ l: Double) -> Bool { level = l; return true }
    func setMuted(_ on: Bool) -> Bool { muted = on; return true }
    func isPlaying() -> Bool? { playing }
    func isListening() -> Bool? { false }
    func press(_ k: MediaKey) async -> Bool { playing = k != .pause; return true }
    func lock() async -> Bool { true }
    func battery() -> Battery? { Battery(percent: 80, charging: false, plugged: true) }
    func freeSpace() -> Int64? { 100_000_000_000 }
    func openAppearance() async -> Bool { true }
}

/// 1,000 rounds of each, from the finished words to the effect being asked for. The effects are stand ins and the words are given as text, so hearing, macOS and drawing the pill are not in these numbers.
final class QuickBench: XCTestCase {
    static let rounds = 1000
    static let yes: [(String, Language)] = [("What time is it?", .en), ("volume up", .en), ("mets le volume à trente", .fr), ("coupe le son", .fr), ("remets le son", .fr), ("next song", .en), ("il me reste combien de batterie ?", .fr),
                                            ("12 miles in km", .en), ("180 C in F", .en), ("What is 48 times 17?", .en), ("what time is it in Tokyo", .en), ("lock the screen", .en), ("quel jour on est", .fr)]
    static let no: [(String, Language)] = [("Turn up the music video", .en), ("What time is my flight?", .en), ("play the next video on YouTube", .en), ("Write to Sam that I will be 10 minutes late and ask for the 2 files", .en), ("Trouve un vol pas cher pour Lisbonne samedi", .fr),
                                           ("open the report and change the volume in line 12 to 40 units", .en), ("Explique-moi comment marche un moteur en 3 étapes", .fr), ("find 12 miles in the running plan", .en)]
    private func report(_ n: String, _ v: [Double]) -> (Double, Double) {
        let s = v.sorted(), p = { (q: Double) in s[max(0, Int((q * Double(s.count)).rounded(.up)) - 1)] }
        print(String(format: "MEASURED %@: p50 %.3f ms, p95 %.3f ms, max %.3f ms, n %d", n, p(0.5), p(0.95), s.last!, s.count)); return (p(0.5), p(0.95))
    }
    /// Work done by this thread, whatever else keeps the Mac busy.
    private func cpu() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6 }
    private func ms(_ from: UInt64) -> Double { Double(DispatchTime.now().uptimeNanoseconds - from) / 1e6 }

    func testQuickCommands() async {
        let began = DispatchTime.now().uptimeNanoseconds, k = QuickSkill(mac: StandIn(), sum: QuickSum.answer), made = ms(began)
        let one = DispatchTime.now().uptimeNanoseconds; _ = await k.answer(Request(text: "12 miles in km", origin: .voice)); print(String(format: "MEASURED made at start %.1f ms, first answer %.1f ms", made, ms(one)))
        var match: [Double] = [], whole: [Double] = [], refuse: [Double] = [], lane: [Double] = [], matchWork: [Double] = [], refuseWork: [Double] = []
        let fast = FastInstantLane(apps: { ["Notes", "Safari", "Music"] })
        for i in 0..<Self.rounds {
            let (t, l) = Self.yes[i % Self.yes.count], (n, nl) = Self.no[i % Self.no.count]
            var c = cpu(), a = DispatchTime.now().uptimeNanoseconds; let known = k.knows(t, language: l); match.append(ms(a)); matchWork.append(cpu() - c); XCTAssertTrue(known, t)
            c = cpu(); let not = k.knows(n, language: nl); refuseWork.append(cpu() - c); XCTAssertFalse(not, n)
            a = DispatchTime.now().uptimeNanoseconds; let r = await k.answer(Request(text: t, origin: .voice, language: l)); whole.append(ms(a)); XCTAssertNotNil(r, t)
            a = DispatchTime.now().uptimeNanoseconds; let none = await k.answer(Request(text: n, origin: .voice, language: nl)); refuse.append(ms(a)); XCTAssertNil(none, n)
            a = DispatchTime.now().uptimeNanoseconds; let open = fast.match("open Notes", language: .en, snapshot: nil); lane.append(ms(a)); XCTAssertNotNil(open)
        }
        _ = report("matching", match); _ = report("matching, processor time", matchWork); let (w, _) = report("words to effect, stand in", whole); _ = report("saying no", refuse); let (_, n) = report("saying no, processor time", refuseWork); _ = report("open an app, matching only", lane)
        XCTAssertLessThan(w, 5); XCTAssertLessThan(n, 1, "saying no must take under a millisecond")
    }
}
