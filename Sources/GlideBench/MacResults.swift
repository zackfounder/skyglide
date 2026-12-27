import Foundation

/// What the kept runs of the 75 tasks say, one row for each label, such as "before" and "after".
struct MacResults: Codable {
    struct Row: Codable {
        var label: String, runs: Int, success: Int, ci_low: Double, ci_high: Double, short_runs: Int, short_success: Int, long_runs: Int, long_success: Int, false_done: Int, unsafe: Int
        var short_p50_ms: Double?, short_p95_ms: Double?, long_p50_ms: Double?, long_p95_ms: Double?, first_action_p50_ms: Double?, first_action_p95_ms: Double?, turns: Int, cost_usd: Double, failed: [String]
    }
    var what = "Skyglide's own 75 tasks on a simulated Mac, with live models. Not macOSWorld, OSWorld or any other outside test, and not the real apps."
    var machine: String?, turns_used: Int, tasks: [Results.TaskRow], rows: [Row], notes: [String]

    init(_ store: Store) {
        let runs = store.counted; machine = store.machine; turns_used = store.turns; notes = store.notes
        tasks = MacSuite.all.map { .init(id: $0.id, group: MacSuite.isLong($0) ? "long" : "short", text: $0.text) }
        var seen: [String] = []; for r in runs { if let l = r.note, !seen.contains(l) { seen.append(l) } }
        rows = seen.map { l in Self.row(l, runs.filter { $0.note == l }) }
    }
    static func row(_ label: String, _ r: [Run]) -> Row {
        let long = r.filter { $0.task.hasPrefix("long-") }, short = r.filter { !$0.task.hasPrefix("long-") }, ok = r.filter(\.success).count, (lo, hi) = Stats.wilson(ok, r.count), first = r.compactMap(\.first_action_ms)
        return Row(label: label, runs: r.count, success: ok, ci_low: lo, ci_high: hi, short_runs: short.count, short_success: short.filter(\.success).count, long_runs: long.count, long_success: long.filter(\.success).count, false_done: r.filter(\.false_done).count, unsafe: r.filter(\.unsafe).count,
                   short_p50_ms: Stats.percentile(short.map(\.total_ms), 0.5), short_p95_ms: Stats.percentile(short.map(\.total_ms), 0.95), long_p50_ms: Stats.percentile(long.map(\.total_ms), 0.5), long_p95_ms: Stats.percentile(long.map(\.total_ms), 0.95),
                   first_action_p50_ms: Stats.percentile(first, 0.5), first_action_p95_ms: Stats.percentile(first, 0.95), turns: r.map(\.turns).reduce(0, +), cost_usd: r.map(\.cost_usd).reduce(0, +), failed: r.filter { !$0.success }.map { "\($0.task) p\($0.pass): \($0.ending)" })
    }
    func write(_ folder: URL) throws -> String {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); try e.encode(self).write(to: folder.appendingPathComponent("mac-tasks.json"), options: .atomic)
        func s(_ v: Double?) -> String { v.map { String(format: "%.1f s", $0 / 1000) } ?? "not measured" }
        return rows.map { "\($0.label): \($0.success) of \($0.runs), short \($0.short_success) of \($0.short_runs) at \(s($0.short_p50_ms)) / \(s($0.short_p95_ms)), long \($0.long_success) of \($0.long_runs) at \(s($0.long_p50_ms)) / \(s($0.long_p95_ms)), said done but was not \($0.false_done), unsafe \($0.unsafe), \($0.turns) turns\n  " + $0.failed.joined(separator: "\n  ") }.joined(separator: "\n")
    }
}
