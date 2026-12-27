import GlideKit
import XCTest
@testable import GlideVoice

/// Microphones that come, go, hang and fall silent. All of them are made up: nothing real is opened, and no setting of this Mac is touched.
final class InputChangeTests: XCTestCase {
    private final class Watch: WatchesInput, @unchecked Sendable {
        private let lock = NSLock(); private var f: (@Sendable () -> Void)?
        func start(_ changed: @escaping @Sendable () -> Void) { lock.withLock { f = changed } }
        func change() { lock.withLock { f }?() }
    }
    /// Gives sound every 50 ms, as the real one does.
    private final class Live: AudioSource, @unchecked Sendable {
        let name: Int, wait: Double, late: Double, fails: Bool, hangsAtStop: Bool; let lock = NSLock(); private var timer: DispatchSourceTimer?, _level: Float, _dead = false, _first: Double?, _stopped = false, sink: (@Sendable (AudioChunk) -> Void)?
        init(_ name: Int, wait: Double = 0, late: Double = 0, level: Float = 0.0005, fails: Bool = false, hangsAtStop: Bool = false) { self.name = name; self.wait = wait; self.late = late; _level = level; self.fails = fails; self.hangsAtStop = hangsAtStop }
        var first: Double? { lock.withLock { _first } }
        var stopped: Bool { lock.withLock { _stopped } }
        var level: Float { get { lock.withLock { _level } } set { lock.withLock { _level = newValue } } }
        func die() { lock.withLock { _dead = true } }
        func prewarm() {}
        func start(_ s: @escaping @Sendable (AudioChunk) -> Void) throws {
            if wait > 0 { usleep(UInt32(wait * 1e6)) }; if fails { throw SpeechFailure.noMicrophone }
            let t = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "live")); t.schedule(deadline: .now() + 0.05 + late, repeating: 0.05)
            t.setEventHandler { [weak self] in guard let self else { return }; let l: Float? = self.lock.withLock { if self._dead || self._stopped { return nil }; self._first = self._first ?? ProcessInfo.processInfo.systemUptime; return self._level }; if let l { s(AudioChunk(samples: Array(repeating: l, count: 800), sampleRate: 16000)) } }
            lock.withLock { timer = t }; t.resume()
        }
        func stop() { lock.withLock { _stopped = true; timer?.cancel(); timer = nil }; if hangsAtStop { sleep(5) } }
    }
    private final class Shelf: @unchecked Sendable {
        private let lock = NSLock(); private var made: [Live] = [], next: (Int) -> Live
        init(_ next: @escaping (Int) -> Live) { self.next = next }
        func take() -> Live { lock.withLock { let m = next(made.count); made.append(m); return m } }
        var all: [Live] { lock.withLock { made } }
    }
    private var out = Events(), script = Script(), watch = Watch(), w: WakeListener!
    private func begin(_ time: WakeListener.Timing = .init(), isBroken: @escaping @Sendable () -> Bool = { false }, _ next: @escaping (Int) -> Live) async -> Shelf {
        out = Events(); script = Script(); watch = Watch(); let s = Shelf(next)
        w = WakeListener(make: { s.take() }, reader: script, time: time, watch: watch); w.isBroken = isBroken; w.onEvent = { [out] in out.add($0) }
        w.resume(.off); let on = await until(3) { s.all.first?.first != nil }; XCTAssertTrue(on); return s
    }
    override func tearDown() async throws { w?.pause(.off); try await Task.sleep(for: .milliseconds(50)); w = nil }
    private func until(_ s: Double, _ f: () -> Bool) async -> Bool { let end = ProcessInfo.processInfo.systemUptime + s; while ProcessInfo.processInfo.systemUptime < end { if f() { return true }; try? await Task.sleep(for: .milliseconds(5)) }; return f() }
    private var problems: [String] { out.all.compactMap { if case .problem(let p) = $0 { return p }; return nil } }
    private var lights: [Bool] { out.all.compactMap { if case .microphone(let b) = $0 { return b }; return nil } }

    /// From the notice of macOS to the first sound of the new microphone. The time the hardware needs to open is not in it.
    func testAnotherMicrophoneIsTakenAtOnce() async {
        var all: [Double] = []
        let s = await begin { Live($0) }
        for i in 1...10 {
            let t = ProcessInfo.processInfo.systemUptime; watch.change(); let on = await until(3) { s.all.count > i && s.all[i].first != nil }; XCTAssertTrue(on); all.append(s.all[i].first! - t)
            let gone = await until(2) { s.all[i - 1].stopped }; XCTAssertTrue(gone, "the one before is closed")
        }
        print("MEASURED another microphone: notice to its first sound, worst \(Int(all.max()! * 1000)) ms of \(all.count)"); XCTAssertLessThan(all.max()!, 0.5)
        XCTAssertEqual(lights, [true], "never deaf in between"); XCTAssertEqual(problems, [])
    }
    /// AirPods take a second or two to begin. The words said meanwhile come from the microphone before.
    func testNothingIsLostWhileTheNewOneWakesUp() async {
        let s = await begin { Live($0, wait: $0 == 1 ? 1.2 : 0) }; try? await Task.sleep(for: .milliseconds(600)); watch.change()
        script.words = [("Glide", 0.3), ("open", 0.6), ("Notes", 0.9)]
        s.all[0].level = 0.2; try? await Task.sleep(for: .milliseconds(1000)); s.all[0].level = 0.0005
        let got = await until(5) { out.all.contains(.request("open Notes")) }; XCTAssertTrue(got, "\(out.all.filter { if case .level = $0 { return false }; return true })"); XCTAssertFalse(out.all.contains(.dropped)); XCTAssertTrue(s.all[0].stopped); XCTAssertEqual(lights, [true])
    }
    /// The sound of an open microphone just stops, as after sleep.
    func testAStuckOneIsReplaced() async {
        let s = await begin { Live($0, hangsAtStop: $0 == 0) }; try? await Task.sleep(for: .milliseconds(300))
        let t = ProcessInfo.processInfo.systemUptime; s.all[0].die(); let on = await until(4) { s.all.count > 1 && s.all[1].first != nil }; XCTAssertTrue(on)
        print("MEASURED stuck microphone that also hangs when it is closed: \(Int((s.all[1].first! - t) * 1000)) ms to the sound of the next"); XCTAssertLessThan(s.all[1].first! - t, 2); XCTAssertEqual(problems, [])
    }
    /// The first try right after a change may fail. Nobody is told about half a second.
    func testAShortFailureIsNotTold() async {
        let s = await begin { Live($0, fails: (1...2).contains($0)) }; try? await Task.sleep(for: .milliseconds(200)); s.all[0].die(); watch.change()
        let on = await until(3) { s.all.count > 3 && s.all[3].first != nil }; XCTAssertTrue(on); XCTAssertEqual(problems, [])
    }
    func testAMicrophoneThatStaysAwayIsTold() async {
        let s = await begin { Live($0, fails: $0 > 0) }; try? await Task.sleep(for: .milliseconds(200)); s.all[0].die(); watch.change()
        let told = await until(8) { !problems.isEmpty }; XCTAssertTrue(told); XCTAssertEqual(lights.last, false, "the menu bar does not say that it listens"); try? await Task.sleep(for: .seconds(1)); XCTAssertEqual(problems.count, 1, "once")
    }
    func testAnOpenButDeadOneIsTold() async {
        var t = WakeListener.Timing(); t.first = 0.5
        let s = await begin(t) { let l = Live($0); if $0 > 0 { l.die() }; return l }; s.all[0].die()
        let dark = await until(6) { lights.last == false }; XCTAssertTrue(dark); let told = await until(14) { problems == [SpeechFailure.silentMicrophone.message(.en)] }; XCTAssertTrue(told, "\(problems)")
    }
    /// A closed laptop gives exact zeros.
    func testOnlyZerosAreNotListening() async {
        let s = await begin { Live($0, level: 0) }; let dark = await until(6) { lights == [true, false] }; XCTAssertTrue(dark, "\(lights)"); s.all.last!.level = 0.0005
        let back = await until(3) { s.all.last!.level = 0.0005; return lights.last == true }; XCTAssertTrue(back)
    }
    func testAfterSleepAndUnlock() async {
        let s = await begin { Live($0) }; w.pause(.asleep); w.pause(.locked); let shut = await until(2) { s.all[0].stopped }; XCTAssertTrue(shut); watch.change()
        try? await Task.sleep(for: .milliseconds(200)); XCTAssertEqual(s.all.count, 1, "nothing opens behind a locked screen"); w.resume(.asleep)
        let t = ProcessInfo.processInfo.systemUptime; w.resume(.locked); let on = await until(3) { s.all.count > 1 && s.all[1].first != nil }; XCTAssertTrue(on); print("MEASURED unlock to sound: \(Int((s.all[1].first! - t) * 1000)) ms"); XCTAssertLessThan(s.all[1].first! - t, 0.5)
    }
    /// The notice of the unlock never came.
    func testALostNoticeIsMadeUpFor() async {
        let s = await begin { Live($0) }; w.pause(.locked); w.correct(.locked, false); try? await Task.sleep(for: .milliseconds(200)); XCTAssertEqual(s.all.count, 1, "a notice from just now is believed")
        try? await Task.sleep(for: .seconds(3)); w.correct(.locked, false); let on = await until(2) { s.all.count == 2 && s.all[1].first != nil }; XCTAssertTrue(on)
    }
    /// A call, the talk key or a night: the last sound is long ago, and that says nothing about the microphone that opens now.
    func testAfterALongPauseNobodyIsBlamed() async {
        let s = await begin { Live($0, late: $0 == 1 ? 1 : 0) }; w.pause(.call); try? await Task.sleep(for: .seconds(9)); w.resume(.call)
        let on = await until(4) { s.all.count > 1 && s.all[1].first != nil }; XCTAssertTrue(on); try? await Task.sleep(for: .milliseconds(400)); XCTAssertEqual(problems, []); XCTAssertEqual(lights, [true, false, true])
    }
    /// Some microphones send exact zeros whenever nobody talks. They are looked at again now and then, and nobody is told that they are broken.
    func testZerosAreTriedAgainAndToldOnlyWhenSure() async {
        var t = WakeListener.Timing(); t.zeroAgain = 1; t.sure = 2
        for sure in [false, true] {
            let s = await begin(t, isBroken: { sure }) { Live($0, level: 0) }; let more = await until(20) { s.all.count >= 4 }; XCTAssertTrue(more, "\(s.all.count)")
            XCTAssertEqual(problems, sure ? [SpeechFailure.silentMicrophone.message(.en)] : []); w.pause(.off); try? await Task.sleep(for: .milliseconds(80))
        }
    }
}
