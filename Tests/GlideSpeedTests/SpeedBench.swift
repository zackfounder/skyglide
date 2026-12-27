import AppKit
import AVFoundation
import Speech
import XCTest
import GlideKit
import GlideSafety
@testable import GlideActions
@testable import GlideBrain
@testable import GlideVoice

/// Key release to first action, with everything real except the microphone, the pill and the models.
/// Runs only when GLIDE_SPEED_STUB holds the path of a small throwaway app: that app is the only one it opens.
/// The voice is made with `say -o`, never played, and room noise is added at -50 dB.
private final class RoomSource: AudioSource, @unchecked Sendable {
    let samples: [Float], rate: Double, release: Int
    private let queue = DispatchQueue(label: "room"), lock = NSLock()
    private var timer: DispatchSourceTimer?, position = 0, releasedAt: Double?
    init(_ s: [Float], rate: Double, gap: Double) { samples = s; self.rate = rate; release = s.count + Int(gap * rate) }
    var released: Double? { lock.withLock { releasedAt } }
    func prewarm() {}
    func start(_ sink: @escaping @Sendable (AudioChunk) -> Void) throws {
        let step = Int(rate * 0.015), t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 0.015, leeway: .milliseconds(1))
        t.setEventHandler { [self] in
            sink(AudioChunk(samples: (position..<position + step).map { ($0 < samples.count ? samples[$0] : 0) + .random(in: -0.003...0.003) }, sampleRate: rate))
            position += step
            if position >= release { lock.withLock { if releasedAt == nil { releasedAt = nowMs() } } }
        }
        timer = t; t.resume()
    }
    func stop() { timer?.cancel(); queue.sync {} }
}
private final class Quiet: StatePresenter, ApprovalPresenter, @unchecked Sendable {
    nonisolated init() {}
    @MainActor func show(_ s: GlideState) {}
    @MainActor func point(at rect: CGRect?) {}
    nonisolated func ask(_ c: ApprovalCard) async -> Bool { false }
}
private final class Mute: ModelProvider, @unchecked Sendable {
    let name = "mute"
    func start(instructions: String) async throws {}
    func turn(_ text: String) -> AsyncStream<ModelEvent> { AsyncStream { $0.yield(.failed("no model")); $0.finish() } }
    func interrupt() async {}
    func stop() async {}
}
private struct Nothing: ContextSource { func facts(for request: String, limit: Int) async -> String { "" } }
/// The same system call as AXHands.open, but always for the throwaway app, whatever name was asked for.
private final class StubHands: Hands, @unchecked Sendable {
    let stub: URL; private let lock = NSLock(); private(set) var asked: [Action] = [], sent: Double?, landed: Double?
    init(_ u: URL) { stub = u }
    func reset() { lock.withLock { asked = []; sent = nil; landed = nil } }
    func target(of action: Action, in snapshot: Snapshot?) async -> CGRect? { nil }
    func perform(_ a: AuthorizedAction) async throws -> ActionResult {
        lock.withLock { asked.append(a.action); if sent == nil { sent = nowMs() } }
        if case .openApp(let n) = a.action { _ = AXHands.appURL(n); _ = AXEyes.running(n) }
        let c = NSWorkspace.OpenConfiguration(); c.activates = false; c.addsToRecentItems = false
        _ = try await NSWorkspace.shared.openApplication(at: stub, configuration: c)
        lock.withLock { if landed == nil { landed = nowMs() } }
        return ActionResult(ok: true, summary: "Opened", canUndo: false)
    }
    func undoLast() async throws -> ActionResult { throw GlideError.unsupported("") }
}

final class SpeedBench: XCTestCase {
    private func synth(_ text: String, _ voice: String) throws -> ([Float], Double) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("glide-\(UUID().uuidString).aiff"); defer { try? FileManager.default.removeItem(at: url) }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/say"); p.arguments = ["-v", voice, "-o", url.path, text]; try p.run(); p.waitUntilExit()
        guard let f = try? AVAudioFile(forReading: url), f.length > 0, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)) else { throw XCTSkip("no voice") }
        try f.read(into: b)
        var s = Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)))
        let peak = s.map(abs).max()!
        while let l = s.last, abs(l) < peak * 0.02 { s.removeLast() }        // so the gap starts where the voice really ends
        return (s, f.processingFormat.sampleRate)
    }
    static func summary(_ n: String, _ v: [Double]) {
        guard !v.isEmpty else { return }
        let s = v.sorted(); print("MEASURED \(n): p50 \(Int(s[(s.count - 1) / 2])) ms, p95 \(Int(s[Int((Double(s.count - 1) * 0.95).rounded(.up))])) ms, max \(Int(s.last!)) ms, n \(s.count)")
    }

    func testReleaseToFirstAction() async throws {
        guard let path = ProcessInfo.processInfo.environment["GLIDE_SPEED_STUB"] else { throw XCTSkip("set GLIDE_SPEED_STUB to measure") }
        let stub = URL(fileURLWithPath: path), id = try XCTUnwrap(Bundle(url: stub)?.bundleIdentifier)
        let recogniser = BestRecogniser(), out = Quiet(), stop = StopSignal(), dir = FileManager.default.temporaryDirectory.appendingPathComponent("glide-speed-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let gate = Gate(presenter: out, eyes: nil, stop: stop, folder: dir), hands = StubHands(stub), lane = FastInstantLane()
        let eyes = AXEyes(isBlocked: { _ in true })             // nothing on this Mac may be read here
        let agent = GlideAgent(eyes: eyes, hands: GuardedHands(hands, gate: gate), gate: gate, presenter: out, lane: lane, context: Nothing(), stop: stop, fast: Mute(), strong: Mute(),
                               routines: RoutineStore(file: dir.appendingPathComponent("r.json")))
        func quitStub() async { for a in NSRunningApplication.runningApplications(withBundleIdentifier: id) { a.forceTerminate() }; try? await Task.sleep(for: .milliseconds(400)) }
        var text: [Double] = [], sent: [Double] = [], landed: [String: [Double]] = ["app closed": [], "app running": []], byGap: [Double: [Double]] = [:]
        let phrases: [(Language, String, String)] = [(.en, "Samantha", "Open Notes"), (.en, "Samantha", "Switch to Safari"), (.en, "Samantha", "Please open the calendar"),
                                                     (.fr, "Jacques", "Ouvre l'application Notes"), (.fr, "Jacques", "Ouvre le calendrier"), (.fr, "Jacques", "Passe sur Mail")]
        for l in Language.allCases { if let p = await recogniser.problem(l) { throw XCTSkip("\(p)") } }
        await quitStub()
        var misses = 0
        for state in ["app closed", "app running"] {
            for gap in [0.05, 0.15, 0.3] {
                for (l, voice, words) in phrases {
                    let (s, rate) = try synth(words, voice), source = RoomSource(s, rate: rate, gap: gap), speech = LiveSpeech(source: source, recogniser: recogniser)
                    Self.configure(speech, lane)
                    await speech.prewarm(l); hands.reset()
                    let stream = speech.start(language: l, privateMode: true)
                    let releasing = Task { while source.released == nil { try? await Task.sleep(for: .milliseconds(1)) }; await speech.finish() }
                    var heard = "", at = 0.0
                    for await e in stream { if case .final(let t) = e { heard = t; at = nowMs(); break } }
                    guard let t0 = source.released, case let a? = lane.match(heard, language: l, snapshot: nil) else { misses += 1; print("MISHEARD \(words) -> \(heard)"); await releasing.value; continue }
                    // The agent opens, then comes forward: the first landing is what counts.
                    _ = await agent.handle(Request(text: heard, origin: .voice, language: l)); await releasing.value
                    guard let x = hands.sent, let y = hands.landed else { misses += 1; print("NO ACTION for \(a)"); continue }
                    text.append(at - t0); sent.append(x - t0); landed[state]!.append(y - t0); byGap[gap, default: []].append(y - t0)
                    print("RUN \(state), gap \(Int(gap * 1000)): text \(Int(at - t0)), sent \(Int(x - t0)), done \(Int(y - t0)) \"\(heard)\"")
                    if state == "app closed" { await quitStub() }
                }
            }
        }
        await quitStub()
        Self.summary("release to text", text); Self.summary("release to action sent", sent)
        for (k, v) in landed.sorted(by: { $0.key < $1.key }) { Self.summary("release to first action done, \(k)", v) }
        for (k, v) in byGap.sorted(by: { $0.key < $1.key }) { Self.summary("release to first action done, key let go \(Int(k * 1000)) ms after the last word", v) }
        Self.summary("release to first action done, all", landed.values.flatMap { $0 })
        print("MEASURED misheard or no action: \(misses)")
        if #available(macOS 26.0, *) { for l in await AssetInventory.reservedLocales { await AssetInventory.release(reservedLocale: l) } }
    }
    private static func configure(_ s: LiveSpeech, _ lane: FastInstantLane) {
        s.mayAnswerEarly = { lane.isHarmless($0, language: $1) }
        s.onEarlyChecked = { print("MEASURED early answer, final text \($0 ? "agreed" : "DIFFERED")") }
    }
}
