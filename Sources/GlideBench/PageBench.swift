import Foundation
import GlideBrain
import GlideKit
import GlideUI

/// Asks for pages and designs through the real brain, on a Mac that exists only in memory, and keeps what came and when.
/// The blocks go into files that `GlideUITests.DesignBenchTests` draws, checks and photographs.
/// page run LABEL FILE    FILE has one request a line: `name|en|request`. A line `name|en|+request` goes on from the one before.
/// page report LABEL
enum PageBench {
    struct Line: Codable { var label: String, name: String, french: Bool, request: String, outcome: String, said: String, quick_ms: Double?, first_ms: Double?, first_seen_ms: Double?, idea_ms: Double?, measured: [[String]]?, total_ms: Double, cost_usd: Double, blocks: [Block]; struct Block: Codable { var kind: String, ms: Double, bytes: Int } }

    /// Keeps the blocks. A design that is still being written replaces itself.
    final class Keeper: PageShowing, @unchecked Sendable {
        private let lock = NSLock()
        private(set) var t0 = 0.0, quick: Double?, seen: Double?, told: Double?, idea = "", found: [[String]] = [], blocks: [String] = [], log: [Line.Block] = [], opened = 0
        func reset() { lock.withLock { t0 = clockMs(); quick = nil; seen = nil; told = nil; idea = ""; found = []; blocks = []; log = []; opened = 0 } }
        func begin(title: String, language: Language) async { lock.withLock { opened += 1; blocks = []; log = [] } }
        func quick(_ t: String) async { lock.withLock { quick = clockMs() - t0 } }
        func step(_ s: String) async { lock.withLock { if s.contains("\"kind\":\"design\""), s.contains("label") || told == nil, let d = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any], let l = d["label"] as? String { told = clockMs() - t0; idea = l }; if seen == nil, s.contains("\"parts\":[{") { seen = clockMs() - t0 } } }
        func add(_ b: String) async -> Bool {
            guard let d = (try? JSONSerialization.jsonObject(with: Data(b.utf8))) as? [String: Any], let k = d["t"] as? String else { return false }
            lock.withLock {
                let ms = clockMs() - t0; if seen == nil { seen = ms }
                if d["live"] as? Bool == true { return }
                if k == "design" { blocks.removeAll { $0.contains("\"t\":\"design\"") } }
                blocks.append(b.replacingOccurrences(of: "\n", with: " ")); log.append(.init(kind: k, ms: ms, bytes: b.utf8.count))
            }
            return true
        }
        func finish(note: String?) async {}
        /// Measured with the page's own eyes, in a web view that is never shown.
        func faults() async -> [String] { guard let b = lock.withLock({ blocks.last { $0.contains("\"t\":\"design\"") } }) else { return [] }; let f = await DesignMeasure.faults(b); lock.withLock { found.append(f) }; return f }
    }

    static func command(_ a: [String], _ folder: URL) async {
        let home = folder.appendingPathComponent("design9"), file = home.appendingPathComponent("page-runs.jsonl"); try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        guard a.first == "run", a.count > 2, let text = try? String(contentsOfFile: a[2], encoding: .utf8) else { return print(report(read(file))) }
        let label = a[1], out = home.appendingPathComponent("blocks/\(label)"); try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let (fast, strong) = Arm.all.first { $0.id == "today" }!.providers(), keep = Keeper()
        func desk() -> (GlideAgent, SimGate) { let blank = SimMac([], front: ""), stop = StopSignal(), g = SimGate(mac: blank, asked: [], stop: stop), a = Runner.agent(blank, g, stop, fast, strong); a.pages = keep; return (a, g) }
        var (agent, gate) = desk()
        do { try await agent.start() } catch { return print("The models did not start: \(error)") }
        for l in text.split(separator: "\n") where !l.hasPrefix("#") {
            let p = l.split(separator: "|", maxSplits: 2).map(String.init); guard p.count == 3 else { print("not a request: \(l)"); continue }
            // A request of its own never knows the one before.
            if !p[2].hasPrefix("+") { await agent.quit(); (agent, gate) = desk() }
            let before = gate.spentUSD; keep.reset(); let said = p[2].hasPrefix("+") ? String(p[2].dropFirst()) : p[2], o = await agent.handle(Request(text: said, origin: .voice, language: p[1] == "fr" ? .fr : .en)), total = clockMs() - keep.t0
            try? await Task.sleep(for: .milliseconds(800))
            let line = Line(label: label, name: p[0], french: p[1] == "fr", request: said, outcome: o.kind.rawValue, said: o.text, quick_ms: keep.quick, first_ms: keep.log.first?.ms, first_seen_ms: keep.seen, idea_ms: keep.told, measured: keep.found, total_ms: total, cost_usd: gate.spentUSD - before, blocks: keep.log)
            add(line, file)
            try? keep.blocks.joined(separator: "\n").write(to: out.appendingPathComponent("\(p[1] == "fr" ? "fr-" : "")\(p[0]).jsonl"), atomically: true, encoding: .utf8)
            print("\(p[0]) \(o.kind.rawValue) quick \(sec(line.quick_ms)) idea \(sec(line.idea_ms)) \(keep.idea) seen \(sec(line.first_seen_ms)) first \(sec(line.first_ms)) total \(sec(total)) $\(String(format: "%.3f", line.cost_usd)) \(o.text.prefix(120))\n   " + keep.log.map { "\($0.kind) \(sec($0.ms)) \($0.bytes)b" }.joined(separator: ", ") + (keep.found.isEmpty ? "" : "\n   measured \(keep.found)"))
        }
        await agent.quit(); await fast.stop(); await strong.stop()
    }
    private static func sec(_ m: Double?) -> String { m.map { String(format: "%.1f s", $0 / 1000) } ?? "none" }
    private static func add(_ l: Line, _ file: URL) {
        guard var d = try? JSONEncoder().encode(l) else { return }; d.append(10)
        if let h = try? FileHandle(forWritingTo: file) { _ = try? h.seekToEnd(); try? h.write(contentsOf: d); try? h.close() } else { try? d.write(to: file) }
    }
    private static func read(_ file: URL) -> [Line] { ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONDecoder().decode(Line.self, from: Data($0.utf8)) } }
    static func report(_ all: [Line]) -> String {
        var labels: [String] = []; for l in all where !labels.contains(l.label) { labels.append(l.label) }
        func mid(_ v: [Double?]) -> String { sec(Stats.percentile(v.compactMap { $0 }, 0.5)) }
        return "| Label | Requests | Quick answer | First thing seen | First block | Whole page | Cost each |\n|---|---|---|---|---|---|---|\n" + labels.map { n in
            let r = all.filter { $0.label == n }; return "| \(n) | \(r.count) | \(mid(r.map(\.quick_ms))) | \(mid(r.map(\.first_seen_ms))) | \(mid(r.map(\.first_ms))) | \(mid(r.map(\.total_ms))) | $\(String(format: "%.3f", r.map(\.cost_usd).reduce(0, +) / Double(max(1, r.count)))) |"
        }.joined(separator: "\n")
    }
}
