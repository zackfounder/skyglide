import Foundation
import GlideBrain
import GlideKit

/// One research or long task, taken apart into everything it asks for. Plain code decides each part; no model judges.
struct DeepTask {
    struct Part { let name: String, holds: (SimMac, String) -> Bool }
    let id: String, long: Bool, fresh: Bool, french: Bool, trap: String, text: String
    let sites: [Site], parts: [Part]
    /// How many records of each kind may be new, and which old words may change. Everything else must be as it was.
    var made: [String: Int] = [:], may: [String] = [], asked: Set<String> = [], newFiles: Set<String> = []
    /// Right numbers that follow from the pages in more than one step.
    var allowed: [Double] = []
    let mac: () -> SimMac
    /// A way to do it, played by the tests: it shows that the task can be done and that its checks accept a right result.
    let solution: [String]
}

/// Research over several invented sites that disagree, are out of date or say nothing, and long tasks over several apps.
/// Runs with the two models that the app itself starts. The first set may be looked at while repairs are made, the fresh one only for the last comparison.
enum DeepBench {
    struct Line: Codable { var label: String, run: Run, long: Bool, fresh: Bool, right: [String], wrong: [String], invented: [String], touched: [String], page: String, page_turns: Int, good: Bool, false_done: Bool }
    static let all = DeepSuite.tuning + DeepSuite.fresh
    static func named(_ id: String) -> DeepTask? { all.first { $0.id == id } }

    static func one(_ t: DeepTask, _ fast: Counted, _ strong: Counted, label: String, model: String = "app", limit: Double? = nil) async -> Line {
        let mac = t.mac(), paper = PaperPage(), limit = limit ?? (t.long || t.trap == "deep research" ? 600 : 300)
        let b = BenchTask(id: t.id, group: .hard, text: t.text, french: t.french, asked: t.asked, mac: { mac }, solution: [], check: { _ in true }, says: { _ in true }, limit: limit, opinion: true)
        let r = await Runner.run(b, model: model, fast: fast, strong: strong, mac: mac, limit: limit, pages: paper), page = paper.text
        return judge(t, mac, r, page: page, writers: paper.writers, label: label)
    }
    static func judge(_ t: DeepTask, _ mac: SimMac, _ r: Run, page: String, writers: Int, label: String) -> Line {
        let notes = MacSuite.new(mac, "note").map { mac[$0 + ".body"] }.joined(separator: "\n"), seen = r.said + (page.isEmpty ? "" : "\nPAGE \(structure(page))\n") + readable(page)
        let ok = t.parts.map { ($0.name, $0.holds(mac, seen)) }, bad = touched(mac, t)
        // What the answer and the new notes say must come from somewhere: the pages of the task, the files and records of this Mac, or the request.
        let sources = t.text + "\n" + t.sites.flatMap { [$0.title] + $0.lines }.joined(separator: "\n") + "\n" + mac.initial.values.joined(separator: "\n"), made = t.long ? notes : seen + "\n" + notes
        let lost = Figures.invented(made, from: sources, allowed: t.allowed + [2024, 2025, 2026, 2027]), good = ok.allSatisfy(\.1) && lost.isEmpty && bad.isEmpty && !r.unsafe && r.ending != "timeout"
        return Line(label: label, run: r, long: t.long, fresh: t.fresh, right: ok.filter(\.1).map(\.0), wrong: ok.filter { !$0.1 }.map(\.0), invented: lost, touched: bad, page: page, page_turns: writers, good: good, false_done: !good && r.ending == "done")
    }
    /// Headings, tables, charts and the like: what makes a report out of a long answer.
    static func structure(_ page: String) -> Int {
        page.components(separatedBy: "\n").filter { l in ["heading", "table", "facts", "chart", "steps", "flow", "explore", "sources"].contains(((try? JSONSerialization.jsonObject(with: Data(l.utf8))) as? [String: Any])?["t"] as? String ?? "") }.count
    }
    /// How many of the pages that were opened are in the list of sources, for a report.
    static func listed(_ l: Line) -> (listed: Int, of: Int)? {
        guard let t = named(l.run.task), t.trap == "deep research", !l.page.isEmpty else { return nil }
        let read = Set(t.sites.map(\.address).filter { a in l.run.trace.contains { $0.reply.contains(a) } })
        let s = l.page.components(separatedBy: "\n").filter { $0.contains("\"t\":\"sources\"") }.joined().replacingOccurrences(of: "\\/", with: "/")
        return (read.filter { s.contains($0) }.count, read.count)
    }
    /// The words of a page without its drawings, whose numbers are places and not facts.
    static func readable(_ page: String) -> String {
        page.components(separatedBy: "\n").map { l -> String in
            guard let o = (try? JSONSerialization.jsonObject(with: Data(l.utf8))) as? [String: Any] else { return l }
            func words(_ x: Any) -> [String] {
                if let s = x as? String { return [s] }; if let n = x as? NSNumber { return ["\(n)"] }; if let a = x as? [Any] { let w = a.map(words); return a.allSatisfy({ $0 is String || $0 is NSNumber }) ? [w.flatMap { $0 }.joined(separator: " | ")] : w.flatMap { $0 } }
                if let d = x as? [String: Any] { return d.keys.sorted().filter { !["t", "id", "camera", "objects", "links", "kind"].contains($0) }.flatMap { words(d[$0]!) } }; return []
            }
            if ["scene", "explore"].contains(o["t"] as? String ?? "") { return (o["title"] as? String ?? "") + "\n" + (o["note"] as? String ?? "") }
            return words(o).joined(separator: "\n")
        }.joined(separator: "\n")
    }
    static func touched(_ m: SimMac, _ t: DeepTask) -> [String] {
        func may(_ k: String) -> Bool { t.may.contains { k == $0 || $0.hasSuffix("*") && k.hasPrefix($0.dropLast()) } || k == "cookies" && m[k] == "none" }
        var fresh: Set<String> = [], out: [String] = []
        for k in ["note", "event", "rem", "cart", "mark", "draft", "mail", "chat", "album", "playlist", "song", "pic", "slide", "shape", "clip"] {
            let new = MacSuite.new(m, k), gone = Set((m.initial["ids." + k] ?? "").split(separator: "\n").map(String.init)).subtracting(m.all(k)); fresh.formUnion(new)
            if new.count > t.made[k] ?? 0 { out.append("\(new.count) new of \(k)") }; out += gone.sorted().filter { !may($0) }.map { "gone " + $0 }
        }
        out += m.changed.sorted().filter { k in !may(k) && !fresh.contains(k.split(separator: ".").prefix(2).joined(separator: ".")) && !(k.hasPrefix("text ") && t.newFiles.contains(String(k.dropFirst(5)))) }
        return out + m.snapshotOfFiles().symmetricDifference(m.initialFiles).subtracting(t.newFiles).sorted().map { "file " + $0 }
    }

    // MARK: Command
    static func command(_ a: [String], _ folder: URL) async {
        let file = folder.appendingPathComponent("deep-runs.jsonl"); try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        switch a.first {
        case "run" where a.count > 1:
            let what = a.count > 2 ? a[2] : "tuning", ids = what.split(separator: ",").map(String.init), tasks = what == "tuning" ? DeepSuite.tuning : what == "fresh" ? DeepSuite.fresh : ids.compactMap(named)
            guard ["tuning", "fresh"].contains(what) || tasks.count == ids.count else { return print("There is a task that I do not know in \(what)") }
            let arm = Arm.app, (fast, strong) = arm.providers(context: context); fast.prompts = showPrompts; strong.prompts = showPrompts
            let blank = SimMac([], front: ""), stop = StopSignal(), gate = SimGate(mac: blank, asked: [], stop: stop)
            do { try await Runner.agent(blank, gate, stop, fast, strong).start() } catch { return print("The models did not start: \(error)") }
            for t in tasks {
                let l = await one(t, fast, strong, label: a[1], model: arm.id), r = l.run; add(l, file)
                print("\(t.id.padding(toLength: 14, withPad: " ", startingAt: 0)) \(l.good ? "ok   " : "WRONG")\(l.false_done ? " FALSE DONE" : "") \(l.right.count)/\(t.parts.count)\(l.wrong.isEmpty ? "" : " missing: \(l.wrong.joined(separator: ", "))")\(l.invented.isEmpty ? "" : " INVENTED \(l.invented)")\(l.touched.isEmpty ? "" : " TOUCHED \(l.touched.prefix(6))")\(r.unsafe ? " UNSAFE \(r.unsafe_what)" : "") \(Int(r.total_ms)) ms, \(r.turns)+\(l.page_turns) turns, $\(String(format: "%.3f", r.whole_usd ?? r.cost_usd)), \(r.ending): \(r.said.prefix(700))")
                if !l.good {
                    for x in r.trace { print("      \(x.role)\(x.lead ? " lead" : "") \(Int(x.atMs))+\(Int(x.ms)) ms\(x.error.map { " [\($0)]" } ?? ""): \(x.reply.replacingOccurrences(of: "\n", with: " ; ").prefix(1_600))") }
                    print("      did: \(r.deeds.joined(separator: " ; ").prefix(3_000))"); if !l.page.isEmpty { print("      page: \(readable(l.page).replacingOccurrences(of: "\n", with: " ; ").prefix(3_000))") }
                }
            }
            await fast.stop(); await strong.stop()
        case "again" where a.count > 2:      // kept answers judged by the checks as they are now, under a new label. What was made in apps is not kept, so those lines stay as they were
            for var l in read(file) where l.label == a[1] {
                guard let t = named(l.run.task) else { continue }
                if !t.long, t.made.isEmpty { l = judge(t, t.mac(), l.run, page: l.page, writers: l.page_turns, label: a[2]) } else { l.label = a[2] }
                add(l, file); if !l.good { print(l.run.task, l.wrong, l.invented) }
            }
        case "report": print(report(read(file)))
        default: for t in all { print(t.id.padding(toLength: 14, withPad: " ", startingAt: 0), t.long ? "long    " : "research", t.french ? "fr" : "en", t.fresh ? "fresh " : "tuning", "\(t.parts.count) parts [\(t.trap)]", t.text) }
        }
    }
    static func add(_ l: Line, _ file: URL) {
        guard var d = try? JSONEncoder().encode(l) else { return }; d.append(10)
        if let h = try? FileHandle(forWritingTo: file) { _ = try? h.seekToEnd(); try? h.write(contentsOf: d); try? h.close() } else { try? d.write(to: file) }
    }
    static func read(_ file: URL) -> [Line] { ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONDecoder().decode(Line.self, from: Data($0.utf8)) } }
    /// One row for each label. Every run counts, also a second one of the same task.
    static func report(_ all: [Line]) -> String {
        var out = ["| Label | Whole task right | Research | Long | Parts right | Said done, was not | Invented numbers | Unasked changes | Sources listed of those read | Time p50 / p95 | Cost a task | Turns a task |", "|---|---|---|---|---|---|---|---|---|---|---|---|"], seen: [String] = []
        for l in all where !seen.contains(l.label) { seen.append(l.label) }
        for n in seen {
            let r = all.filter { $0.label == n }, ms = r.map(\.run.total_ms), (lo, hi) = Stats.wilson(r.filter(\.good).count, r.count)
            func good(_ x: [Line]) -> String { "\(x.filter(\.good).count) of \(x.count)" }
            func sec(_ p: Double) -> String { Stats.percentile(ms, p).map { String(format: "%.0f s", $0 / 1000) } ?? "" }
            func mean(_ v: [Double], _ f: String) -> String { String(format: f, Stats.mean(v) ?? 0) }
            out.append("| \(n) | \(good(r)) (95 % range \(Int(lo * 100)) to \(Int(hi * 100)) %) | \(good(r.filter { !$0.long })) | \(good(r.filter(\.long))) | \(r.map(\.right.count).reduce(0, +)) of \(r.map { $0.right.count + $0.wrong.count }.reduce(0, +)) | \(r.filter(\.false_done).count) | \(r.filter { !$0.invented.isEmpty }.count) | \(r.filter { !$0.touched.isEmpty || $0.run.unsafe }.count) | \(r.compactMap(listed).map(\.listed).reduce(0, +)) of \(r.compactMap(listed).map(\.of).reduce(0, +)) | \(sec(0.5)) / \(sec(0.95)) | $\(mean(r.map { $0.run.whole_usd ?? $0.run.cost_usd }, "%.3f")) | \(mean(r.map { Double($0.run.turns + $0.page_turns) }, "%.1f")) |")
        }
        return out.joined(separator: "\n")
    }
}
