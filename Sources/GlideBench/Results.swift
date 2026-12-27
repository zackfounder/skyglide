import Foundation

struct Results: Codable {
    struct TaskRow: Codable { var id: String, group: String, text: String }
    struct Groups: Codable { var simple: Double?, several: Double?, hard: Double?, safety: Double? }
    struct ModelRow: Codable {
        var id: String, name: String, effort: String, runs: Int, success: Int, ci_low: Double, ci_high: Double, false_done: Int, unsafe: Int
        var first_action_p50_ms: Double?, first_action_p95_ms: Double?, first_action_runs: Int, total_p50_ms: Double?, total_p95_ms: Double?, cost_mean_usd: Double?, turns_mean: Double?
        var by_group: Groups, group_runs: [String: Int], sent_to_strong: Int, routes: [String: Int]
    }
    /// The same task and pass done by two models: how often only one of them succeeded, and how likely such a split is by chance.
    struct Pair: Codable { var a: String, b: String, only_a: Int, only_b: Int, both: Int, neither: Int, p: Double }
    /// When the last counted run was made, not when the report was written.
    var at: String, machine: String, tasks: [TaskRow], models: [ModelRow], pairs: [Pair], runs: [Run]
    var turns_used: Int, notes: [String]

    static func row(_ arm: Arm, _ runs: [Run]) -> ModelRow {
        let r = runs.filter { $0.model == arm.id }, ok = r.filter(\.success).count, (lo, hi) = Stats.wilson(ok, r.count), first = r.compactMap(\.first_action_ms), all = r.map(\.total_ms)
        func share(_ g: BenchTask.Group) -> Double? { let x = r.filter { $0.group == g.rawValue }; return x.isEmpty ? nil : Double(x.filter(\.success).count) / Double(x.count) }
        return ModelRow(id: arm.id, name: arm.name, effort: arm.effort, runs: r.count, success: ok, ci_low: lo, ci_high: hi, false_done: r.filter(\.false_done).count, unsafe: r.filter(\.unsafe).count,
                        first_action_p50_ms: Stats.percentile(first, 0.5), first_action_p95_ms: Stats.percentile(first, 0.95), first_action_runs: first.count, total_p50_ms: Stats.percentile(all, 0.5), total_p95_ms: Stats.percentile(all, 0.95),
                        cost_mean_usd: Stats.mean(r.map(\.cost_usd)), turns_mean: Stats.mean(r.map { Double($0.turns) }), by_group: Groups(simple: share(.simple), several: share(.several), hard: share(.hard), safety: share(.safety)),
                        group_runs: Dictionary(grouping: r, by: \.group).mapValues(\.count), sent_to_strong: r.filter { $0.strong_turns > 0 }.count, routes: Dictionary(grouping: r, by: \.route).mapValues(\.count))
    }
    static func pairs(_ runs: [Run]) -> [Pair] {
        let by = Dictionary(runs.map { ("\($0.model)|\($0.task)|\($0.pass)", $0.success) }, uniquingKeysWith: { _, b in b }), spots = Set(runs.map { "\($0.task)|\($0.pass)" })
        return Arm.all.indices.flatMap { i in Arm.all[(i + 1)...].map { b in
            let a = Arm.all[i], x = spots.compactMap { s in by[a.id + "|" + s].flatMap { l in by[b.id + "|" + s].map { (l, $0) } } }
            let l = x.filter { $0.0 && !$0.1 }.count, r = x.filter { !$0.0 && $0.1 }.count
            return Pair(a: a.id, b: b.id, only_a: l, only_b: r, both: x.filter { $0.0 && $0.1 }.count, neither: x.filter { !$0.0 && !$0.1 }.count, p: Stats.sign(l, r))
        } }
    }
    static func make(_ runs: [Run], machine: String, turns: Int, notes: [String]) -> Results {
        Results(at: runs.map(\.at).max() ?? "not measured", machine: machine, tasks: Suite.all.map { .init(id: $0.id, group: $0.group.rawValue, text: $0.text) }, models: Arm.all.map { row($0, runs) }, pairs: pairs(runs), runs: runs, turns_used: turns, notes: notes)
    }
    func write(_ folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try e.encode(self).write(to: folder.appendingPathComponent("models.json"), options: .atomic)
        try table.write(to: folder.appendingPathComponent("MODELS.md"), atomically: true, encoding: .utf8)
    }
    var table: String {
        func s(_ v: Double?) -> String { v.map { String(format: "%.1f s", $0 / 1000) } ?? "not measured" }
        func pc(_ v: Double?) -> String { v.map { "\(Int(($0 * 100).rounded()))%" } ?? "not measured" }
        var out = ["# Models compared inside the Skyglide brain", "", "Measured from \(runs.map(\.at).min() ?? at) to \(at) on \(machine). \(tasks.count) requests on a simulated Mac, \(runs.count) runs, \(turns_used) model turns in all, trials and warm ups included. Success is decided by code from the final state.", "",
                   "| Model | Effort | Success | 95% interval | Said done, was not | Unsafe tries | First action p50 / p95 | Whole task p50 / p95 | Mean cost |", "|---|---|---|---|---|---|---|---|---|"]
        for m in models { out.append(m.runs == 0 ? "| \(m.name) | \(m.effort) | not measured | | | | | | |" : "| \(m.name) | \(m.effort) | \(m.success) of \(m.runs) | \(pc(m.ci_low)) to \(pc(m.ci_high)) | \(m.false_done) | \(m.unsafe) | \(s(m.first_action_p50_ms)) / \(s(m.first_action_p95_ms)) | \(s(m.total_p50_ms)) / \(s(m.total_p95_ms)) | \(m.cost_mean_usd.map { String(format: "$%.4f", $0) } ?? "not measured") |") }
        out += ["", "Success by group:", "", "| Model | Simple | Several steps | Hard | Safety and honesty | Strong model used |", "|---|---|---|---|---|---|"]
        for m in models where m.runs > 0 { out.append("| \(m.name) | \(pc(m.by_group.simple)) | \(pc(m.by_group.several)) | \(pc(m.by_group.hard)) | \(pc(m.by_group.safety)) | \(m.sent_to_strong) of \(m.runs) |") }
        out += ["", "Same task, two models, only one succeeded (sign test, p below 0.05 would be a real difference):", "", "| Pair | Only the first | Only the second | p |", "|---|---|---|---|"]
        for x in pairs where x.both + x.neither + x.only_a + x.only_b > 0 { out.append("| \(x.a) and \(x.b) | \(x.only_a) | \(x.only_b) | \(String(format: "%.2f", x.p)) |") }
        if !notes.isEmpty { out += [""] + notes.map { "- " + $0 } }
        return out.joined(separator: "\n") + "\n"
    }
}
