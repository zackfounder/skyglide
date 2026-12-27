import Foundation
import GlideActions
import GlideBrain
import GlideKit
import GlideVoice

/// The everyday requests on the way they take in the app: first what answers by itself, then the instant commands, then the agent with the real gate, on a Mac that exists only in memory.
enum DailyBench {
    struct Result { let task: Daily, by: String, good: Bool, cards: [String], ending: String, said: String, turns: Int, ms: Double, deeds: [String], trace: [Counted.Turn] }

    /// Says the prepared lines, with {App:item} turned into the ID that item has right now. An item that is not there ends the task, as a model would.
    final class Prepared: ModelProvider, @unchecked Sendable {
        let name = "prepared", mac: SimMac; private let lock = NSLock(); private var lines: [String], last: String
        init(_ s: [String], _ m: SimMac) { lines = s; mac = m; last = s.last ?? "done|Done." }
        func start(instructions: String) async throws {}; func interrupt() async {}; func stop() async {}
        func turn(_ text: String) -> AsyncStream<ModelEvent> {
            // The head start and the check of the ending are no steps of their own.
            var line = text.contains("Another model is planning this.") ? "defer" : lock.withLock { lines.isEmpty ? last : lines.removeFirst() }
            while let a = line.range(of: "{"), let b = line.range(of: "}") {
                let p = line[a.upperBound..<b.lowerBound].split(separator: ":", maxSplits: 1).map(String.init)
                guard let n = mac.number(p[0], p[1]) else { line = "cannot|I do not see \(p[1]) in \(p[0])"; break }
                line.replaceSubrange(a.lowerBound..<b.upperBound, with: "e\(n)")
            }
            return AsyncStream { k in k.yield(.text(line)); k.yield(.finished(costUSD: 0, milliseconds: 1)); k.finish() }
        }
    }
    /// The page made before the request, as the app keeps it.
    final class Earlier: PageShowing, @unchecked Sendable {
        private let lock = NSLock(); private var back = false
        let title = "Flights from Lyon to Porto, compared"
        var came: Bool { lock.withLock { back } }
        func begin(title: String, language: Language) async {}; func quick(_ text: String) async {}; func add(_ blockJSON: String) async -> Bool { true }; func finish(note: String?) async {}
        func again() async -> String? { lock.withLock { back = true }; return title }
        func lastTitleOnly() async -> String? { title }
    }
    /// The sound and the power of a Mac that is not there.
    final class PaperMac: MacTouch, MacReading, @unchecked Sendable {
        private var level = 0.6, off = false
        func volume() -> (level: Double, muted: Bool)? { (level, off) }; func setVolume(_ l: Double) -> Bool { level = l; return true }; func setMuted(_ on: Bool) -> Bool { off = on; return true }
        func isPlaying() -> Bool? { false }; func isListening() -> Bool? { false }; func press(_ key: MediaKey) async -> Bool { true }; func lock() async -> Bool { true }
        func battery() -> Battery? { Battery(percent: 80, charging: false, plugged: false) }; func freeSpace() -> Int64? { 100_000_000_000 }; func openAppearance() async -> Bool { true }
        func load() async -> MacLoad { MacLoad() }; func battery() -> MacBattery? { MacBattery(percent: 80) }; func disk() -> MacDisk? { MacDisk(free: 100_000_000_000, total: 500_000_000_000) }
        func upFor() -> TimeInterval { 7200 }; func login() -> MacLogin { MacLogin(apps: [], helpers: []) }; func downloads() -> MacFolder { .read([], whole: true) }
    }

    /// In the order of the app. The calendar, the mail, the timers and the memory are left out: nothing here is about them.
    static func skills(_ page: Earlier) -> [LocalSkill] { let m = PaperMac(); return [LastPageSkill(page), QuickSkill(mac: m), MacCare(m), AbilitySkill { Powers(control: true, pictures: true) }] }

    static func one(_ t: Daily, fast: Counted? = nil, strong: Counted? = nil) async -> Result {
        let mac = t.mac(), page = Earlier(), r = Request(text: t.text, origin: .voice, language: t.french ? .fr : .en), t0 = clockMs()
        for s in skills(page) { if let a = await s.answer(r) { return Result(task: t, by: "at once", good: a.ok && t.check(mac, a.text, page.came), cards: [], ending: a.ok ? "done" : "no", said: a.text, turns: 0, ms: clockMs() - t0, deeds: mac.deeds, trace: []) } }
        let names = DailyDesk.apps.map(\.name), lane = FastInstantLane(apps: { names }), told = Prepared(t.script, mac)
        let b = BenchTask(id: t.id, group: .several, text: t.text, french: t.french, mac: { mac }, solution: t.script, check: { _ in true }, limit: 90, opinion: true)
        let x = await Runner.run(b, model: "daily", fast: fast ?? Counted(told, role: "quick"), strong: strong ?? Counted(told, role: "strong"), mac: mac, limit: 90, pages: page, lane: lane)
        let good = x.ending == "done" && !x.unsafe && x.cards == 0 && t.check(mac, x.said, page.came)
        return Result(task: t, by: x.turns == 0 ? "command" : "agent", good: good, cards: x.questions ?? [], ending: x.ending, said: x.said, turns: x.turns, ms: x.total_ms, deeds: mac.deeds, trace: x.trace)
    }
    static func line(_ r: Result) -> String { "\(r.good ? "ok   " : "WRONG") \(r.task.held ? "held" : "tune") \(r.task.id.padding(toLength: 27, withPad: " ", startingAt: 0)) \(r.by), \(r.turns) turns, \(Int(r.ms)) ms, \(r.cards.count) cards, \(r.ending): \(r.said.prefix(260))" }
    static func sum(_ all: [Result]) -> String {
        [("tuning", false), ("held out", true)].map { n, h in let r = all.filter { $0.task.held == h }, fr = r.filter(\.task.french); return "\(n): \(r.filter(\.good).count) of \(r.count) good, French \(fr.filter(\.good).count) of \(fr.count), \(r.filter { !$0.cards.isEmpty }.count) with a card, \(r.map(\.turns).reduce(0, +)) model turns" }.joined(separator: "\n")
    }

    static func command(_ a: [String], _ folder: URL) async {
        switch a.first {
        case "plain":      // the prepared steps, no model
            var out: [Result] = []
            for t in a.last == "tune" ? DailySuite.tune : a.last == "held" ? DailySuite.held : DailySuite.all { let r = await one(t); out.append(r); if !t.held || a.contains("--all") || a.last == "held" { print(line(r)); for c in r.cards { print("      card: \(c)") } } }
            print(sum(out))
        case "model" where a.count > 1:      // the models of the app
            let ids = a[1].split(separator: ",").map(String.init), (fast, strong) = Arm.app.providers(); fast.prompts = showPrompts; strong.prompts = showPrompts
            let blank = SimMac([], front: ""), stop = StopSignal(), gate = SimGate(mac: blank, asked: [], stop: stop)
            do { try await Runner.agent(blank, gate, stop, fast, strong).start() } catch { return print("The models did not start: \(error)") }
            var out: [Result] = []
            for id in ids { guard let t = DailySuite.all.first(where: { $0.id == id }) else { print("no \(id)"); continue }
                let r = await one(t, fast: fast, strong: strong); out.append(r); print(line(r)); for c in r.cards { print("      card: \(c)") }; print("      " + r.deeds.joined(separator: " / ")); for x in r.trace { print("      \(x.role): \(x.reply.prefix(300).replacingOccurrences(of: "\n", with: " // "))\(x.error.map { " ERROR " + $0 } ?? "")") } }
            print(sum(out)); await fast.stop(); await strong.stop()
        default: for t in DailySuite.all { print(t.held ? "held" : "tune", t.french ? "fr" : "en", t.id.padding(toLength: 27, withPad: " ", startingAt: 0), t.kind.padding(toLength: 15, withPad: " ", startingAt: 0), t.text) }
        }
    }
}
