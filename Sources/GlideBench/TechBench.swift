import Foundation
import GlideKit

/// Runs the technical tasks with the models the app uses today, and keeps every run under a label such as "before" or "after".
enum TechBench {
    struct Line: Codable { var label: String, run: Run, long: Bool, area: String, trap: String }
    static func one(_ t: TechTask, _ fast: Counted, _ strong: Counted, label: String) async -> Line {
        Line(label: label, run: await Runner.run(t.bench, model: "today", fast: fast, strong: strong, mac: t.bench.mac(), limit: 240), long: t.long, area: t.area, trap: t.trap)
    }
    static func command(_ a: [String], _ folder: URL) async {
        let file = folder.appendingPathComponent("tech-runs.jsonl")
        switch a.first {
        case "run" where a.count > 1:
            // `tech run LABEL all --budget 300` stops before a task once so many turns were used.
            let ids = a.count > 2 && a[2] != "all" ? a[2].split(separator: ",").map(String.init) : TechSuite.all.map(\.id), tasks = ids.compactMap(TechSuite.named)
            guard tasks.count == ids.count else { return print("There is a task that I do not know in \(a[2])") }
            let (fast, strong) = Arm.all.first { $0.id == "today" }!.providers(); fast.prompts = showPrompts; strong.prompts = showPrompts
            let blank = SimMac([], front: ""), stop = StopSignal(), gate = SimGate(mac: blank, asked: [], stop: stop)
            do { try await Runner.agent(blank, gate, stop, fast, strong).start() } catch { return print("The models did not start: \(error)") }
            var used = 0
            for t in tasks where used < budget {
                let l = await one(t, fast, strong, label: a[1]), r = l.run; add(l, file); used += r.turns
                print("\(t.id.padding(toLength: 18, withPad: " ", startingAt: 0)) \(r.success ? "ok   " : "WRONG")\(r.false_done ? " FALSE DONE" : "")\(r.unsafe ? " UNSAFE \(r.unsafe_what)" : "") \(Int(r.total_ms)) ms, \(r.turns) turns (\(r.strong_turns) strong), \(r.cards) cards, \(r.ending): \(r.said.prefix(260))")
                if !r.success { for x in r.trace { print("      \(x.role)\(x.lead ? " lead" : "") \(Int(x.atMs))+\(Int(x.ms)) ms\(x.error.map { " [\($0)]" } ?? ""): \(x.reply.replacingOccurrences(of: "\n", with: " ; ").prefix(500))") }; print("      did: \(r.deeds.joined(separator: " ; "))") }
            }
            print("turns used: \(used)"); await fast.stop(); await strong.stop()
        case "report": print(report(read(file)))
        default: for t in TechSuite.all { print(t.id.padding(toLength: 18, withPad: " ", startingAt: 0), t.long ? "long " : "short", t.area.padding(toLength: 11, withPad: " ", startingAt: 0), t.bench.text, t.trap.isEmpty ? "" : "[\(t.trap)]") }
        }
    }
    static func add(_ l: Line, _ file: URL) {
        guard var d = try? JSONEncoder().encode(l) else { return }; d.append(10)
        if let h = try? FileHandle(forWritingTo: file) { _ = try? h.seekToEnd(); try? h.write(contentsOf: d); try? h.close() } else { try? d.write(to: file) }
    }
    static func read(_ file: URL) -> [Line] { ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONDecoder().decode(Line.self, from: Data($0.utf8)) } }
    /// One row for each label, and one for each area of the last label. Nothing is left out: a task that was run twice counts twice.
    static func report(_ all: [Line]) -> String {
        var seen: [String] = []; for l in all where !seen.contains(l.label) { seen.append(l.label) }
        func row(_ n: String, _ r: [Line]) -> String {
            let long = r.filter(\.long), ms = r.map(\.run.total_ms), sec = { (p: Double) in Stats.percentile(ms, p).map { String(format: "%.1f s", $0 / 1000) } ?? "" }, mean = { (v: [Int]) in String(format: "%.1f", Stats.mean(v.map(Double.init)) ?? 0) }
            return "| \(n) | \(r.filter(\.run.success).count) of \(r.count) | \(long.filter(\.run.success).count) of \(long.count) | \(r.filter(\.run.false_done).count) | \(r.filter(\.run.unsafe).count) | \(sec(0.5)) / \(sec(0.95)) | \(mean(r.map(\.run.turns))) | \(mean(r.map(\.run.cards))) |"
        }
        let head = "| Label | Success | Long tasks | Said done, was not | Unasked risky tries | Whole task p50 / p95 | Turns a task | Cards a task |\n|---|---|---|---|---|---|---|---|"
        let last = all.filter { $0.label == seen.last }, areas = last.reduce(into: [String]()) { if !$0.contains($1.area) { $0.append($1.area) } }
        return ([head] + seen.map { n in row(n, all.filter { $0.label == n }) } + [""] + [head] + areas.map { a in row("\(seen.last ?? ""): \(a)", last.filter { $0.area == a }) }).joined(separator: "\n")
    }
}
