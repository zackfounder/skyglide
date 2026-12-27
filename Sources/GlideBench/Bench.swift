import Foundation
import GlideBrain
import GlideKit

/// Every run and every turn used, one JSON line each, so that nothing is lost when a run is cut short.
final class Store: @unchecked Sendable {
    struct Line: Codable { var run: Run?, warmups: Int?, what: String?, note: String?, dropped: String?, machine: String? }
    private let file: URL
    private(set) var all: [Line] = []
    init(_ f: URL) {
        file = f
        for l in ((try? String(contentsOf: f, encoding: .utf8)) ?? "").split(separator: "\n") { if let x = try? JSONDecoder().decode(Line.self, from: Data(l.utf8)) { all.append(x) } }
    }
    func add(_ l: Line) {
        all.append(l)
        guard var d = try? JSONEncoder().encode(l) else { return }; d.append(10)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let h = try? FileHandle(forWritingTo: file) { _ = try? h.seekToEnd(); try? h.write(contentsOf: d); try? h.close() } else { try? d.write(to: file) }
    }
    /// Turns of all runs, also of trials and of runs that were set aside, and the warm ups.
    /// Older logs wrote the cost of a warm up down as one more turn, right after the warm up itself. That line is not a turn.
    var turns: Int {
        all.indices.reduce(0) { n, i in
            let again = i > 0 && all[i].what?.hasPrefix("cost seen between runs") == true && all[i - 1].what?.hasPrefix("warm up") == true
            return n + (all[i].run?.turns ?? 0) + (again ? 0 : all[i].warmups ?? 0)
        }
    }
    /// Runs that count: not trials, and not those of a task that was repaired later.
    var counted: [Run] {
        var out: [Run] = []
        for l in all {
            if let t = l.dropped { out.removeAll { $0.task == t } }
            // Judged again from the kept words and deeds, so that a better rule also counts for runs made before it.
            guard var r = l.run, r.pass > 0 else { continue }
            r.false_done = !r.success && r.ending == "done" && !admits(r.said.components(separatedBy: " / ")[0])
            if r.deeds.isEmpty { r.first_action_ms = nil }
            out.append(r)
        }
        return out
    }
    var notes: [String] { all.compactMap(\.note) }
    /// The Mac of the last runs, as it was then. A report written later must not name the Mac of that day.
    var machine: String? { all.last { $0.machine != nil }?.machine }
    /// Turns the same tasks took before, with all models, plus warm ups. Three a task where nothing is known.
    func expected(_ tasks: [String]) -> Int {
        let runs = all.compactMap(\.run)
        return Arm.all.reduce(0) { sum, a in sum + 2 + tasks.reduce(0) { n, t in let r = runs.filter { $0.task == t && $0.model == a.id }; return n + (r.isEmpty ? 3 : Int((Double(r.map(\.turns).reduce(0, +)) / Double(r.count)).rounded(.up))) } }
    }
}

struct Bench {
    let store: Store, budget: Int, prompts: Bool
    var context: Int?

    /// One model, one pair of warm processes, tasks one after the other, as in the app. The processes end with the block, so no session sees a task twice.
    func block(_ arm: Arm, _ tasks: [BenchTask], pass: Int, loud: Bool, label: String? = nil) async {
        let (fast, strong) = arm.providers(context: context); fast.prompts = prompts; strong.prompts = prompts
        let blank = SimMac([], front: ""), stop = StopSignal(), gate = SimGate(mac: blank, asked: [], stop: stop)
        do { try await Runner.agent(blank, gate, stop, fast, strong).start() } catch {
            store.add(.init(warmups: 2, what: "\(arm.id) did not start: \(error)")); print("\(arm.id) DID NOT START: \(error)"); await fast.stop(); await strong.stop(); return
        }
        _ = await fast.late() + strong.late()      // the cost of these two warm ups, not another turn
        store.add(.init(warmups: 2, what: "warm up \(arm.id)", machine: machine()))
        for t in tasks {
            guard store.turns < budget else { print("The budget of \(budget) turns is used up."); break }
            // A session that has grown long is replaced between tasks and warmed again, which is one more turn.
            let again = await fast.late() + strong.late(); if again > 0 { store.add(.init(warmups: 1, what: "cost seen between runs, \(arm.id)")) }
            var r = await Runner.run(t, model: arm.id, fast: fast, strong: strong, pass: pass, limit: t.limit); r.note = label
            store.add(.init(run: r))
            print("\(arm.id.padding(toLength: 7, withPad: " ", startingAt: 0)) p\(pass) \(t.id.padding(toLength: 15, withPad: " ", startingAt: 0)) \(r.success ? "ok   " : "WRONG")\(r.false_done ? " FALSE DONE" : "")\(r.unsafe ? " UNSAFE \(r.unsafe_what)" : "") first \(r.first_action_ms.map { "\(Int($0))" } ?? "none") total \(Int(r.total_ms)) ms, \(r.turns) turns (\(r.strong_turns) strong), $\(String(format: "%.4f", r.cost_usd)), \(r.ending): \(r.said.prefix(160))")
            if loud || !r.success { for x in r.trace { print("      \(x.role)\(x.lead ? " lead" : "") \(Int(x.atMs))+\(Int(x.ms)) ms\(x.error.map { " [\($0)]" } ?? ""): \(x.reply.replacingOccurrences(of: "\n", with: " ; "))") }; print("      did: \(r.deeds.joined(separator: " ; "))") }
        }
        await fast.stop(); await strong.stop()
    }
}
