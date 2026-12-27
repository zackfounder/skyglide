import AVFoundation
import Speech
import XCTest
@_spi(GlideSafety) import GlideKit
@testable import GlideBrain
@testable import GlideVoice

/// End of the voice to the first step sent to the Mac, with the real recogniser and the real quick model. Nothing is opened and no microphone is used:
/// the voice is made with `say -o`, the screen is a made up one, and the hands only write down the time.
/// Runs only with GLIDE_AHEAD=1. Every request takes one real turn at most each way, the rest of the task is answered here, and the strong model is never called.
private final class Clip: AudioSource, @unchecked Sendable {
    let samples: [Float], rate: Double, spoken: Int, release: Int
    private let queue = DispatchQueue(label: "clip"), lock = NSLock()
    private var timer: DispatchSourceTimer?, position = 0, _over: Double?, _released: Double?
    init(_ s: [Float], rate: Double, gap: Double) { samples = s; self.rate = rate; spoken = s.count; release = s.count + Int(gap * rate) }
    var over: Double? { lock.withLock { _over } }
    var released: Double? { lock.withLock { _released } }
    func prewarm() {}
    func start(_ sink: @escaping @Sendable (AudioChunk) -> Void) throws {
        let step = Int(rate * 0.015), t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 0.015, leeway: .milliseconds(1))
        t.setEventHandler { [self] in
            sink(AudioChunk(samples: (position..<position + step).map { ($0 < samples.count ? samples[$0] : 0) + .random(in: -0.003...0.003) }, sampleRate: rate))
            position += step
            lock.withLock { if position >= spoken, _over == nil { _over = nowMs() }; if position >= release, _released == nil { _released = nowMs() } }
        }
        timer = t; t.resume()
    }
    func stop() { timer?.cancel(); queue.sync {} }
}
/// One real turn for each request. What follows is answered here, so the benchmark stays small.
private final class OneTurn: QuickProvider, @unchecked Sendable {
    let real: ClaudeProvider, name = "one turn"; private let lock = NSLock(); private var spent = false
    init(_ p: ClaudeProvider) { real = p }
    func next() { lock.withLock { spent = false } }
    private func first() -> Bool { lock.withLock { defer { spent = true }; return !spent } }
    private var over: AsyncStream<ModelEvent> { AsyncStream { $0.yield(.text("done|ok\n")); $0.yield(.finished(costUSD: 0, milliseconds: 0)); $0.finish() } }
    func start(instructions: String) async throws {}
    func turn(_ t: String) -> AsyncStream<ModelEvent> { turn(t, thinking: true) }
    func turn(_ t: String, thinking: Bool) -> AsyncStream<ModelEvent> { first() ? real.turn(t, thinking: thinking) : over }
    func guess(_ t: String) -> AsyncStream<ModelEvent> { real.guess(t) }
    func keepGuess() async -> Bool { let ok = await real.keepGuess(); if ok { _ = first() }; return ok }
    var canGuess: Bool { real.canGuess }
    func dropGuess() async { await real.dropGuess() }
    func interrupt() async {}
    func stop() async {}
}
private final class Planner: ModelProvider, @unchecked Sendable {
    let name = "planner"
    func start(instructions: String) async throws {}
    func turn(_ text: String) -> AsyncStream<ModelEvent> { AsyncStream { k in Task { try? await Task.sleep(for: .seconds(4)); k.yield(.text("done|ok\n")); k.yield(.finished(costUSD: 0, milliseconds: 0)); k.finish() } } }
    func interrupt() async {}
    func stop() async {}
}
private final class PaperMac: Eyes, Hands, SafetyGate, @unchecked Sendable {
    private let lock = NSLock(); private var _did: [(Action, Double)] = [], spent = 0.0
    var did: [(Action, Double)] { lock.withLock { _did } }
    var cost: Double { lock.withLock { spent } }
    func reset() { lock.withLock { _did = [] } }
    private let app = AppRef(name: "Google Chrome", bundleID: "com.google.Chrome", pid: 7)
    func frontApp() async -> AppRef? { app }
    func app(named n: String) async -> AppRef? { AppRef(name: n, bundleID: "test." + n, pid: 9) }
    func look(at a: AppRef) async throws -> Snapshot {
        try? await Task.sleep(for: .milliseconds(60))        // about what a real look takes
        let names = ["Back", "Forward", "Reload", "Address and search bar", "New Tab", "Profile", "Bookmarks", "Downloads"] + (1...90).map { "Story \($0) about the town market and what people bought there" }
        let e = names.enumerated().map { ScreenElement(id: $0.offset + 1, role: $0.offset == 3 ? "AXTextField" : $0.offset < 8 ? "AXButton" : "AXLink", label: $0.element) }
        return Snapshot(app: a, window: "Local news", elements: e, text: e.map { "e\($0.id) \($0.role.dropFirst(2).lowercased()) \"\($0.label)\"" }.joined(separator: "\n"))
    }
    func target(of action: Action, in snapshot: Snapshot?) async -> CGRect? { nil }
    func perform(_ a: AuthorizedAction) async throws -> ActionResult { lock.withLock { _did.append((a.action, nowMs())) }; return ActionResult(ok: true, summary: "did \(a.action.kind)", canUndo: false) }
    func undoLast() async throws -> ActionResult { throw GlideError.unsupported("") }
    func review(_ a: Action, app: AppRef?, snapshot: Snapshot?, request: Request) async -> Verdict { .allowed(AuthorizedAction(action: a, app: app, snapshot: snapshot, requestID: request.id, approvedByUser: false)) }
    func isBlocked(_ app: AppRef) -> Bool { false }
    func record(costUSD: Double, for request: UUID) throws { lock.withLock { spent += costUSD } }
    func log(_ line: String, request: UUID) {}
}
private final class NoPill: StatePresenter, @unchecked Sendable { nonisolated init() {}; @MainActor func show(_ s: GlideState) {}; @MainActor func point(at rect: CGRect?) {} }
private struct NoNotes: ContextSource { func facts(for request: String, limit: Int) async -> String { "" } }

final class AheadBench: XCTestCase {
    static let requests: [(Language, String)] = [
        (.en, "Open Google Chrome as a guest and go on lichess"), (.en, "Find flights from Paris to Lisbon next week"), (.en, "Open Notes, and write a short shopping list for a pasta dinner"),
        (.fr, "Trouve le train le moins cher de Paris à Lyon vendredi prochain"), (.en, "Search for cheap running shoes and sort them by price"), (.en, "Look up the weather in Rome this weekend"),
        (.fr, "Cherche une recette de crêpes facile et ouvre la première"), (.en, "Open YouTube and Gmail"), (.en, "Go to Wikipedia and find the article about Ada Lovelace"),
        (.en, "If I have a calendar event tomorrow tell me when, otherwise open the calendar"),
    ]
    /// Requests the planner leads. GLIDE_AHEAD_PLANNER=opus (as before) or sonnet (starts while the user talks) does these, with the real planner instead of the stand-in.
    static let hard: [(Language, String)] = [
        (.en, "If I have a calendar event tomorrow tell me when, otherwise open the calendar"), (.en, "Find the cheapest train from Paris to Lyon next Friday, then write the price in Notes, and add it to my calendar"),
        (.en, "Compare the three best headphones under 200 euros, then put them in a note, sorted by price"), (.en, "Look at my last email from Lea, then add the meeting to my calendar, and reply that I am coming"),
        (.fr, "Trouve la météo à Rome demain, puis écris-la dans Notes, et envoie-la à Léa par mail"), (.en, "Go to YouTube, find the latest video of MKBHD, then write a summary in Notes, and email it to me"),
    ]
    /// Asked for by number only: a long one, to see that reading ahead does not hold up the final text.
    static let long: [(Language, String)] = [(.en, "Open Notes, and make a new note about the school trip. Then look at the calendar, and find a free afternoon next week. After that, write to my teacher that the bus leaves at nine, that everybody needs a warm jacket, and that lunch is included. Then put the date in the note as well, and read it back to me")]
    private func synth(_ text: String, _ voice: String) throws -> ([Float], Double) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("glide-\(UUID().uuidString).aiff"); defer { try? FileManager.default.removeItem(at: url) }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/say"); p.arguments = ["-v", voice, "-o", url.path, text]; try p.run(); p.waitUntilExit()
        guard let f = try? AVAudioFile(forReading: url), f.length > 0, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)) else { throw XCTSkip("no voice") }
        try f.read(into: b)
        var s = Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)))
        let peak = s.map(abs).max()!; while let l = s.last, abs(l) < peak * 0.02 { s.removeLast() }
        return (s, f.processingFormat.sampleRate)
    }
    func testWithAndWithoutThinkingAhead() async throws {
        let env = ProcessInfo.processInfo.environment
        guard env["GLIDE_AHEAD"] == "1" else { throw XCTSkip("set GLIDE_AHEAD=1 to measure, it costs about 25 quick turns") }
        let most = Int(env["GLIDE_AHEAD_TURNS"] ?? "") ?? 26, gap = Double(env["GLIDE_AHEAD_GAP"] ?? "") ?? 0.4, dry = env["GLIDE_AHEAD_DRY"] == "1"
        let recogniser = BestRecogniser(), mac = PaperMac(), lane = FastInstantLane(apps: { ["Google Chrome", "Notes", "Safari", "Calendar", "Mail", "Finder"] }), head = HeadStart(lane)
        for l in Language.allCases { if let p = await recogniser.problem(l) { throw XCTSkip("\(p)") } }
        // GLIDE_AHEAD_FAKE is a stand-in for the claude binary with a known delay: it shows what Skyglide itself adds, for free.
        let claude = env["GLIDE_AHEAD_FAKE"].map { ClaudeProvider(.init(model: "claude-haiku-5-5", effort: "low", executable: $0)) } ?? ClaudeProvider.fast(); if !dry { try await claude.start(instructions: Prompts.fast) }
        let quick = OneTurn(claude)
        let which = env["GLIDE_AHEAD_PLANNER"], brain = which.map { $0 == "sonnet" ? ClaudeProvider.planner() : ClaudeProvider.strong(effort: "medium") }, second = brain.map(OneTurn.init)
        try await brain?.start(instructions: Prompts.strong)
        let agent = GlideAgent(eyes: mac, hands: mac, gate: mac, presenter: NoPill(), lane: lane, context: NoNotes(), stop: StopSignal(), fast: quick, strong: second ?? Planner() as ModelProvider,
                               routines: RoutineStore(file: FileManager.default.temporaryDirectory.appendingPathComponent("glide-ahead-\(UUID().uuidString).json")))
        agent.quietReview = { a, r in await mac.review(a, app: nil, snapshot: nil, request: r) }
        agent.onTrace = { print("  TRACE \(Int(nowMs()) % 100_000) \($0)") }
        agent.several = { lane.several($0, language: $1) }
        var voice: [Bool: [Double]] = [:], key: [Bool: [Double]] = [:]
        let only = env["GLIDE_AHEAD_ONLY"]?.split(separator: ",").compactMap { Int($0) }
        for ahead in which == nil && (only == nil || dry) ? [false, true] : [true] {
            for (i, (l, words)) in (which == nil ? Self.requests + Self.long : Self.hard).enumerated() where only?.contains(i) ?? (i < Self.requests.count) {
                guard claude.sent + (brain?.sent ?? 0) + 3 <= most || dry else { print("STOPPED at \(claude.sent) turns"); break }
                let (s, rate) = try synth(words, l == .fr ? "Jacques" : "Samantha"), clip = Clip(s, rate: rate, gap: gap), speech = LiveSpeech(source: clip, recogniser: recogniser)
                nonisolated(unsafe) var events: [String] = []; let lock = NSLock()
                @Sendable func tell(_ s: String) { lock.withLock { events.append(s) } }
                agent.onAhead = { tell($0.rawValue) }; mac.reset(); quick.next(); second?.next(); agent.forget(); head.reset()
                speech.mayAnswerEarly = { lane.isHarmless($0, language: $1) }
                speech.onRelease = { t, whole in agent.prepare(t, language: l); if ahead, whole, !dry { agent.think(ahead: t, language: l, whole: true) } }
                if ahead { speech.onDraft = { t, settled, l in
                    if dry { tell((settled ? "settled: " : "draft: ") + t) }
                    if let a = head.next(t, settled: settled, language: l) { agent.headStart(a, said: t, language: l) }
                    if !dry { if settled { agent.think(ahead: t, language: l) } else { agent.prepare(t, language: l) } }
                } }
                await speech.prewarm(l)
                let stream = speech.start(language: l, privateMode: false); agent.prepare("", language: l)
                let letGo = Task { while clip.released == nil { try? await Task.sleep(for: .milliseconds(1)) }; await speech.finish() }
                var heard = "", at = 0.0
                for await e in stream { if case .final(let t) = e { heard = t; at = nowMs(); break } }
                await letGo.value
                guard let over = clip.over, let released = clip.released else { continue }
                if dry { print("DRY ahead=\(ahead) \"\(heard)\" text +\(Int(at - released)) | \(lock.withLock { events })"); continue }
                _ = await agent.handle(Request(text: heard, origin: .voice, language: l))
                // Every step counts from the end of the voice, one done while the user still talked as nought.
                if let first = mac.did.first { voice[ahead, default: []].append(max(0, first.1 - over)); key[ahead, default: []].append(max(0, first.1 - released)) }
                let steps = mac.did.map { "\($0.0) \(Int($0.1 - released))" }.joined(separator: "; ")
                print("RUN released \(Int(released) % 100_000) ahead=\(ahead) \"\(heard)\" text +\(Int(at - released)) | \(steps.isEmpty ? "no step" : steps) | \(lock.withLock { events }) | turns \(claude.sent) + \(brain?.sent ?? 0)")
                try? await Task.sleep(for: .milliseconds(1500))
            }
        }
        for ahead in [false, true] {
            SpeedBench.summary("\(ahead ? "with" : "without") think ahead, key let go to first step", key[ahead] ?? []); SpeedBench.summary("\(ahead ? "with" : "without") think ahead, end of voice to first step", voice[ahead] ?? [])
        }
        print("MEASURED planner \(which ?? "none") \(brain?.sent ?? 0) turns, quick turns \(claude.sent), warm ups among them \(claude.warmed), cost $\(mac.cost)")
        await claude.stop(); await brain?.stop()
        if #available(macOS 26.0, *) { for l in await AssetInventory.reservedLocales { await AssetInventory.release(reservedLocale: l) } }
    }
}
