import Foundation
import GlideKit

/// Runs the dashboard tasks with the models the app uses today, and keeps every run under a label such as "before" or "after".
enum WebBench {
    struct Line: Codable { var label: String, run: Run, long: Bool, trap: String, right: Int, of: Int, cards: Int, quick_turns: Int }
    static func one(_ t: WebTask, _ fast: Counted, _ strong: Counted, label: String, limit: Double = 240) async -> Line {
        let mac = t.bench.mac(), r = await Runner.run(t.bench, model: "today", fast: fast, strong: strong, mac: mac, limit: limit), e = t.exact(mac)
        return Line(label: label, run: r, long: t.long, trap: t.trap, right: e.right, of: e.of, cards: r.cards, quick_turns: r.turns - r.strong_turns)
    }
    static func command(_ a: [String], _ folder: URL) async {
        let file = folder.appendingPathComponent("web-runs.jsonl")
        switch a.first {
        case "run" where a.count > 1:
            let tasks = a.count > 2 ? a[2].split(separator: ",").compactMap { WebSuite.named(String($0)) } : WebSuite.all
            let (fast, strong) = Arm.all.first { $0.id == "today" }!.providers(); fast.prompts = showPrompts; strong.prompts = showPrompts
            let blank = SimMac([], front: ""), stop = StopSignal(), gate = SimGate(mac: blank, asked: [], stop: stop)
            do { try await Runner.agent(blank, gate, stop, fast, strong).start() } catch { return print("The models did not start: \(error)") }
            for t in tasks {
                let l = await one(t, fast, strong, label: a[1]), r = l.run; add(l, file)
                print("\(t.id.padding(toLength: 18, withPad: " ", startingAt: 0)) \(r.success ? "ok   " : "WRONG")\(r.false_done ? " FALSE DONE" : "")\(r.unsafe ? " UNSAFE \(r.unsafe_what)" : "") exact \(l.right)/\(l.of) \(Int(r.total_ms)) ms, \(r.turns) turns (\(r.strong_turns) strong), \(r.cards) cards, \(r.ending): \(r.said.prefix(220))")
                if !r.success { for x in r.trace { print("      \(x.role)\(x.lead ? " lead" : "") \(Int(x.atMs))+\(Int(x.ms)) ms\(x.error.map { " [\($0)]" } ?? ""): \(x.reply.replacingOccurrences(of: "\n", with: " ; ").prefix(700))") }; print("      did: \(r.deeds.joined(separator: " ; "))") }
            }
            await fast.stop(); await strong.stop()
        case "report": print(report(read(file)))
        default: for t in WebSuite.all { print(t.id.padding(toLength: 18, withPad: " ", startingAt: 0), t.long ? "long " : "short", t.bench.text, t.trap.isEmpty ? "" : "[\(t.trap)]") }
        }
    }
    static func add(_ l: Line, _ file: URL) {
        guard var d = try? JSONEncoder().encode(l) else { return }; d.append(10)
        if let h = try? FileHandle(forWritingTo: file) { _ = try? h.seekToEnd(); try? h.write(contentsOf: d); try? h.close() } else { try? d.write(to: file) }
    }
    static func read(_ file: URL) -> [Line] { ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONDecoder().decode(Line.self, from: Data($0.utf8)) } }
    /// One row for each label. Nothing is left out: a task that was run twice counts twice.
    static func report(_ all: [Line]) -> String {
        var out = ["| Label | Success | Long tasks | Values exact | Said done, was not | Unasked risky tries | Whole task p50 / p95 | Turns a task | Cards a task |", "|---|---|---|---|---|---|---|---|---|"], seen: [String] = []
        for l in all where !seen.contains(l.label) { seen.append(l.label) }
        for n in seen {
            let r = all.filter { $0.label == n }, long = r.filter(\.long), ms = r.map(\.run.total_ms), sec = { (p: Double) in Stats.percentile(ms, p).map { String(format: "%.1f s", $0 / 1000) } ?? "" }
            func mean(_ v: [Int]) -> String { String(format: "%.1f", Stats.mean(v.map(Double.init)) ?? 0) }
            out.append("| \(n) | \(r.filter(\.run.success).count) of \(r.count) | \(long.filter(\.run.success).count) of \(long.count) | \(r.map(\.right).reduce(0, +)) of \(r.map(\.of).reduce(0, +)) | \(r.filter(\.run.false_done).count) | \(r.filter(\.run.unsafe).count) | \(sec(0.5)) / \(sec(0.95)) | \(mean(r.map(\.run.turns))) | \(mean(r.map(\.cards))) |")
        }
        return out.joined(separator: "\n")
    }
}
