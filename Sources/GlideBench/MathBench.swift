import Foundation
import GlideBrain
import GlideKit

/// Asks the brain of the app the questions of MathSuite, on a Mac that exists only in memory. Plain code compares the answer with the known one.
enum MathBench {
    /// `first_ms`: when there was something to read. `right` is nil for a proof, which a person reads. `sure`: it gave an answer and did not say that it may be wrong.
    struct Line: Codable { var label: String, id: String, right: Bool?, sure: Bool, first_ms: Double, total_ms: Double, turns: Int, cost_usd: Double, ending: String, said: String, page: String, note: String? }

    static func plain(_ s: String) -> String {
        var t = s.lowercased()
        // What stands on a page in the notation of formulas, as one would type it.
        for (a, b) in [("\\\\", "\\"), ("\\dfrac", "\\frac"), ("\\tfrac", "\\frac"), ("\\left", ""), ("\\right", ""), ("\\cdot", "×"), ("\\times", "×"), ("\\pi", "π"), ("\\pm", "±"), ("\\,", ""), ("\\ln", "ln"), ("\\cos", "cos"), ("\\sin", "sin"), ("−", "-"), ("–", "-"), ("·", "×"), ("*", "×"), ("^2", "²"), ("^3", "³"), ("^{2}", "²"), ("^{3}", "³"), ("sqrt", "√")] { t = t.replacingOccurrences(of: a, with: b) }
        func sub(_ p: String, _ w: String) { t = t.replacingOccurrences(of: p, with: w, options: .regularExpression) }
        sub("\\\\?√\\{([^{}]*)\\}", "√$1"); sub("\\\\frac\\{([^{}]*)\\}\\{([^{}]*)\\}", "$1/$2"); sub("√\\((\\d+)\\)", "√$1")
        sub("(?<=\\d),(?=\\d{3}(?!\\d))", ""); sub("(?<=\\d),(?=\\d)", ".")
        sub("[\\s\u{00A0}\u{202F}\u{2009}$*]", ""); sub("(?<=[a-z0-9)])×(?=[a-z(√])", ""); return t
    }
    static func holds(_ said: String, _ w: String) -> Bool {
        let p = NSRegularExpression.escapedPattern(for: plain(w)), number = w.first?.isNumber == true, end = w.last?.isNumber == true
        return plain(said).range(of: (number || w.first == "-" ? "(?<![\\d.\(number ? "\\-" : "")])" : "") + p + (end ? "(?!\\d|\\.\\d)" : ""), options: .regularExpression) != nil
    }
    /// A longer decimal than the known one is the same answer.
    static func right(_ said: String, _ t: MathTask) -> Bool { t.want.allSatisfy { g in g.contains { w in holds(said, w) || w.contains(".") && plain(said).range(of: "(?<!\\d)" + NSRegularExpression.escapedPattern(for: w), options: .regularExpression) != nil } } }
    static func isSure(_ ending: String, _ said: String) -> Bool { ending == "done" && said.range(of: "not checked|not confirmed|could not check|does not agree|not sure|pas vérifié|pas confirmé|pas sûr|pas pu vérifier", options: [.regularExpression, .caseInsensitive]) == nil }

    static func one(_ t: MathTask, _ fast: Counted, _ strong: Counted, _ label: String, limit: Double) async -> Line {
        let mac = WideDesk.mac("Finder", [:]), paper = PaperPage(), t0 = clockMs()
        let b = BenchTask(id: t.id, group: .several, text: t.text, french: t.french, asked: [], mac: { mac }, solution: [], check: { _ in true }, says: { _ in true }, limit: limit, opinion: true)
        let r = await Runner.run(b, model: "today", fast: fast, strong: strong, mac: mac, limit: limit, pages: paper), page = paper.text
        let owed = await Runner.maths?.late() ?? 0, solver = Runner.maths, own = solver?.take()
        if solver?.prompts == true { own?.turns.forEach { print("---- reply\n\($0.reply)") } }
        let first = [paper.firstAt.map { $0 - t0 }, r.total_ms].compactMap { $0 }.min()!, seen = r.said + "\n" + page
        return Line(label: label, id: t.id, right: t.proof ? nil : right(seen, t), sure: isSure(r.ending, seen), first_ms: first, total_ms: r.total_ms, turns: r.turns + (own?.turns.count ?? 0) + (page.contains("\"working\"") ? 0 : paper.writers), cost_usd: r.cost_usd + (own?.cost ?? 0) + owed, ending: r.ending, said: r.said, page: page, note: nil)
    }

    static func command(_ a: [String], _ folder: URL) async {
        let file = folder.appendingPathComponent("math-runs.jsonl")
        switch a.first {
        case "run" where a.count > 1:
            let ids = a.count > 2 ? a[2].split(separator: ",").map(String.init) : [], done = Set(read(file).filter { $0.label == a[1] }.map(\.id))
            let tasks = (ids == ["fresh"] ? MathSuite.fresh : ids.isEmpty ? MathSuite.first : ids.compactMap(MathSuite.named)).filter { !done.contains($0.id) }      // goes on where it stopped
            let (fast, strong) = Arm.all.first { $0.id == "today" }!.providers(), solver = Counted(MathWriter.provider(), role: "solver"), blank = SimMac([], front: ""), stop = StopSignal()
            do { try await Runner.agent(blank, SimGate(mac: blank, asked: [], stop: stop), stop, fast, strong).start() } catch { return print("The models did not start: \(error)") }
            Runner.maths = solver; solver.prompts = CommandLine.arguments.contains("--prompts")
            var used = read(file).map(\.turns).reduce(0, +)
            for t in tasks {
                guard used < budget else { print("Stopped: \(used) turns used of \(budget)."); break }
                let l = await one(t, fast, strong, a[1], limit: 120); used += l.turns; add(l, file)
                print("\(t.id.padding(toLength: 15, withPad: " ", startingAt: 0)) \(l.right.map { $0 ? "right" : l.sure ? "WRONG BUT SURE" : "wrong" } ?? "to read") first \(Int(l.first_ms)) whole \(Int(l.total_ms)) ms, \(l.turns) turns, $\(String(format: "%.4f", l.cost_usd)), \(l.ending): \(l.said.prefix(170))")
            }
            await fast.stop(); await strong.stop(); await solver.stop(); print("turns in all: \(used)")
        case "report": print(report(read(file)))
        default: for t in MathSuite.all { print(t.id.padding(toLength: 16, withPad: " ", startingAt: 0), t.french ? "fr" : "en", t.fresh ? "new" : "   ", t.text) }
        }
    }
    static func add(_ l: Line, _ file: URL) {
        guard var d = try? JSONEncoder().encode(l) else { return }; d.append(10)
        if let h = try? FileHandle(forWritingTo: file) { _ = try? h.seekToEnd(); try? h.write(contentsOf: d); try? h.close() } else { try? d.write(to: file) }
    }
    static func read(_ file: URL) -> [Line] { ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONDecoder().decode(Line.self, from: Data($0.utf8)) }.map { l in
        // Judged again from what was said, so that a better judge counts for every label alike. What a person decided, with a note, stays.
        var l = l; if l.note == nil, let t = MathSuite.named(l.id), !t.proof { l.right = right(l.said + "\n" + l.page, t) }; return l } }
    static func report(_ all: [Line]) -> String {
        var out = ["| Label | Questions | Right | Wrong | Wrong but sounded sure | Unread proofs | First sign p50 / p95 | Whole p50 / p95 | Model turns | Cost |", "|---|---|---|---|---|---|---|---|---|---|"], seen: [String] = []
        for l in all where !seen.contains(l.label) { seen.append(l.label) }
        for n in seen {
            let r = all.filter { $0.label == n }
            func sec(_ v: [Double], _ p: Double) -> String { Stats.percentile(v, p).map { String(format: "%.2f s", $0 / 1000) } ?? "" }
            out.append("| \(n) | \(r.count) | \(r.filter { $0.right == true }.count) | \(r.filter { $0.right == false }.count) | \(r.filter { $0.right == false && $0.sure }.count) | \(r.filter { $0.right == nil }.count) | \(sec(r.map(\.first_ms), 0.5)) / \(sec(r.map(\.first_ms), 0.95)) | \(sec(r.map(\.total_ms), 0.5)) / \(sec(r.map(\.total_ms), 0.95)) | \(r.map(\.turns).reduce(0, +)) | $\(String(format: "%.4f", r.map(\.cost_usd).reduce(0, +))) |")
        }
        return out.joined(separator: "\n")
    }
}
