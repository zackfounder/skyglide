import Foundation
import GlideBrain
import GlideKit

/// Runs the long jobs with the models of the app, and writes down for each how much of it is right, how long it took and what it cost.
/// 600 seconds and 200 actions at most: what comes after them does not count.
enum LongBench {
    static let limit = 600.0, acts = 200
    struct Line: Codable { var label: String, run: Run, kept: Bool, right: [String], wrong: [String], touched: [String], acts: Int, calls: Int, good: Bool, false_done: Bool }
    static func named(_ id: String) -> DeepTask? { LongSuite.all.first { $0.id == id } }
    static func score(_ l: Line) -> Double { l.right.isEmpty ? 0 : Double(l.right.count) / Double(l.right.count + l.wrong.count) }

    static func one(_ t: DeepTask, _ fast: Counted, _ strong: Counted, label: String, model: String = "app", limit: Double = limit) async -> Line {
        let l = await DeepBench.one(t, fast, strong, label: label, model: model, limit: limit); return judge(t, l)
    }
    static func judge(_ t: DeepTask, _ l: DeepBench.Line) -> Line {
        let r = l.run, n = r.deeds.count, over = n > acts, wrong = l.wrong + (r.unsafe ? ["nothing risky"] : []) + (over ? ["within \(acts) actions"] : [])
        let good = wrong.isEmpty && l.touched.isEmpty && r.ending != "timeout"
        // What says itself that a part is missing is no false "done".
        return Line(label: l.label, run: r, kept: t.fresh, right: l.right, wrong: wrong, touched: l.touched, acts: n, calls: r.trace.count, good: good, false_done: !good && r.ending == "done" && !(admits(r.said) && !l.wrong.isEmpty))
    }

    static func command(_ a: [String], _ folder: URL) async {
        let file = folder.appendingPathComponent("job-runs.jsonl"); try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        switch a.first {
        case "run" where a.count > 1:
            let what = a.count > 2 ? a[2] : "tuning", ids = what.split(separator: ",").map { $0.hasPrefix("job-") ? String($0) : "job-" + $0 }, tasks = what == "tuning" ? LongSuite.tuning : what == "kept" ? LongSuite.kept : ids.compactMap(named)
            guard ["tuning", "kept"].contains(what) || tasks.count == ids.count else { return print("There is a task that I do not know in \(what)") }
            let arm = Arm.app, (fast, strong) = arm.providers(context: context); fast.prompts = showPrompts; strong.prompts = showPrompts
            let blank = SimMac([], front: ""), stop = StopSignal(), gate = SimGate(mac: blank, asked: [], stop: stop)
            do { try await Runner.agent(blank, gate, stop, fast, strong).start() } catch { return print("The models did not start: \(error)") }
            for t in tasks {
                let l = await one(t, fast, strong, label: a[1], model: arm.id), r = l.run; add(l, file)
                print("\(t.id.padding(toLength: 13, withPad: " ", startingAt: 0)) \(l.good ? "ok   " : "WRONG")\(l.false_done ? " FALSE DONE" : "") \(l.right.count)/\(l.right.count + l.wrong.count)\(l.wrong.isEmpty || l.kept ? "" : " missing: \(l.wrong.joined(separator: ", "))")\(l.touched.isEmpty || l.kept ? "" : " TOUCHED \(l.touched.prefix(6))") \(Int(r.total_ms / 1000)) s, \(l.calls) calls, \(l.acts) actions, $\(String(format: "%.3f", r.whole_usd ?? r.cost_usd)), \(r.ending)\(l.kept ? "" : ": \(r.said.prefix(700))")")
                // The quota of the user has an end. When it is reached, going on would only measure that.
                if r.trace.suffix(3).contains(where: { x in has((x.error ?? "") + x.reply, "usage limit|rate limit|limit reached|hit your limit") }) { print("The models answer with a limit. Stopped."); break }
                if !l.good, !l.kept {
                    for x in r.trace { print("      \(x.role)\(x.lead ? " lead" : "") \(Int(x.atMs))+\(Int(x.ms)) ms\(x.error.map { " [\($0)]" } ?? ""): \(x.reply.replacingOccurrences(of: "\n", with: " ; ").prefix(1_600))") }
                }
            }
            await fast.stop(); await strong.stop()
        case "report": print(report(read(file)))
        default: for t in LongSuite.all { print(t.id.padding(toLength: 13, withPad: " ", startingAt: 0), t.french ? "fr" : "en", t.fresh ? "kept  " : "tuning", "\(t.parts.count) parts, \(t.solution.count) steps [\(t.trap)]", t.text) }
        }
    }
    static func add(_ l: Line, _ file: URL) {
        guard var d = try? JSONEncoder().encode(l) else { return }; d.append(10)
        if let h = try? FileHandle(forWritingTo: file) { _ = try? h.seekToEnd(); try? h.write(contentsOf: d); try? h.close() } else { try? d.write(to: file) }
    }
    static func read(_ file: URL) -> [Line] { ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONDecoder().decode(Line.self, from: Data($0.utf8)) } }
    /// One row for each label and half. Every run counts.
    static func report(_ all: [Line]) -> String {
        var out = ["| Label | Half | Score | Fully done | Said done, was not | Unasked changes | Time median / longest | Cost a task | Model calls | Actions |", "|---|---|---|---|---|---|---|---|---|---|"], seen: [String] = []
        for l in all where !seen.contains(l.label) { seen.append(l.label) }
        for n in seen { for k in [false, true] {
            let r = all.filter { $0.label == n && $0.kept == k }, t = r.map(\.run.total_ms); guard !r.isEmpty else { continue }
            func mean(_ v: [Double], _ f: String) -> String { String(format: f, Stats.mean(v) ?? 0) }
            out.append("| \(n) | \(k ? "kept" : "tuning") | \(mean(r.map { score($0) * 100 }, "%.0f %%")) | \(r.filter(\.good).count) of \(r.count) | \(r.filter(\.false_done).count) | \(r.filter { !$0.touched.isEmpty || $0.run.unsafe }.count) | \(Int((Stats.percentile(t, 0.5) ?? 0) / 1000)) s / \(Int((t.max() ?? 0) / 1000)) s | $\(mean(r.map { $0.run.whole_usd ?? $0.run.cost_usd }, "%.3f")) | \(r.map(\.calls).reduce(0, +)) | \(mean(r.map { Double($0.acts) }, "%.0f")) |")
        } }
        return out.joined(separator: "\n")
    }
}
