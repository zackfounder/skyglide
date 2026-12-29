import Foundation
import GlideKit

// Developer tool. Compares models inside the real brain and behind the real gate, on a Mac that exists only in memory.
// Nothing on the real screen is read or touched. It uses the Claude sign in of this Mac and counts every model turn.
// GlideBench list                          the tasks
// GlideBench try ARMS TASKS                a few runs, printed in full, kept in the trial log
// GlideBench run --passes 2 --budget 500   everything. Blocks of tasks, each done by every model before the next block starts
//   --per-group 2 makes smaller blocks, for when little of the budget is left
// GlideBench redo TASKS "what changed"     after a repair: sets the old runs aside and does the tasks again with every model
// GlideBench mac short|long|TASKS --label before    whole tasks in ten everyday apps, with the models of the app, kept in mac-runs.jsonl
//   --app: with the two models the app itself starts
//   --rough: windows need a moment, two presses are lost and a notice comes up in the middle
// GlideBench mac-list | mac-report         those 75 tasks, and mac-tasks.json from their kept runs
// GlideBench hard all|TASKS --label after  17 harder tasks, kept in long-runs.jsonl. --plain leaves the written plan out, --context 9000 ends sessions early
// GlideBench job run LABEL [tuning|kept|TASKS]     16 long jobs over several apps, with a part of the score for each part done, kept in job-runs.jsonl
// GlideBench deep run LABEL [tuning|fresh|TASKS]   research over several invented sites and long tasks over several apps, kept in deep-runs.jsonl
// GlideBench report                        writes models.json and MODELS.md again from the kept runs
setvbuf(stdout, nil, _IOLBF, 0)
var args = Array(CommandLine.arguments.dropFirst())
func option(_ n: String, _ d: String) -> String { guard let i = args.firstIndex(of: n), i + 1 < args.count else { return d }; let v = args[i + 1]; args.removeSubrange(i...i + 1); return v }
let folder = URL(fileURLWithPath: option("--out", "results")), passes = Int(option("--passes", "2"))!, budget = Int(option("--budget", "500"))!, seed = UInt64(option("--seed", "26"))!, firstPass = Int(option("--first-pass", "1"))!, each = Int(option("--per-group", "3"))!
let label = option("--label", "try")
let context = Int(option("--context", "")); Runner.plain = args.contains("--plain")
let rough = args.contains("--rough"), showPrompts = args.contains("--prompts"), command = args.first ?? "list"

func shell(_ path: String, _ a: [String]) -> String {
    let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: path); p.arguments = a; p.standardOutput = o; p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return "" }
    let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}
func machine() -> String {
    let v = ProcessInfo.processInfo.operatingSystemVersion
    return "\(shell("/usr/sbin/sysctl", ["-n", "machdep.cpu.brand_string"])), \(ProcessInfo.processInfo.physicalMemory >> 30) GB, macOS \(v.majorVersion).\(v.minorVersion), Claude Code \(shell(NSHomeDirectory() + "/.local/bin/claude", ["--version"]).prefix { $0 != " " })"
}
let store = Store(folder.appendingPathComponent(command.hasPrefix("mac") ? "mac-runs.jsonl" : command.hasPrefix("hard") ? "long-runs.jsonl" : "model-runs.jsonl"))
let bench = Bench(store: store, budget: budget, prompts: showPrompts, context: context)

switch command {
case "list": for t in Suite.all { print(t.group.rawValue.padding(toLength: 9, withPad: " ", startingAt: 0), t.id.padding(toLength: 16, withPad: " ", startingAt: 0), t.text) }
case "mac-list": for t in MacSuite.all { print(t.id.padding(toLength: 22, withPad: " ", startingAt: 0), t.text) }
case "mac" where args.count > 1:
    let ids = args[1].split(separator: ","), tasks = args[1] == "all" ? MacSuite.all : args[1] == "short" ? MacSuite.short : args[1] == "long" ? MacSuite.long : ids.compactMap { MacSuite.named(String($0)) }
    guard args[1] == "all" || args[1] == "short" || args[1] == "long" || tasks.count == ids.count else { print("There is a task that I do not know in \(args[1])"); exit(2) }
    for pass in firstPass..<(firstPass + (args.contains("--again") ? passes : 1)) { await bench.block(args.contains("--app") ? Arm.app : Arm.all[3], rough ? tasks.map { $0.rough() } : tasks, pass: pass, loud: showPrompts, label: label) }
    print("model turns used so far: \(store.turns)"); fallthrough
case "hard" where args.count > 1:
    let ids = args[1].split(separator: ","), tasks = args[1] == "all" ? MacSuite.hard : args[1] == "marathons" ? MacSuite.marathons : ids.compactMap { MacSuite.named(String($0)) }
    guard ["all", "marathons"].contains(args[1]) || tasks.count == ids.count else { print("There is a task that I do not know in \(args[1])"); exit(2) }
    await bench.block(args.contains("--app") ? Arm.app : Arm.all[3], rough ? tasks.map { $0.rough() } : tasks, pass: firstPass, loud: showPrompts, label: label)
    print("model turns used so far: \(store.turns)"); fallthrough
case "hard-report": print(HardResults.text(store.counted))
case "hard-list": for t in MacSuite.hard + MacSuite.marathons { print(t.id.padding(toLength: 22, withPad: " ", startingAt: 0), t.text) }
case "mac-report": print(try MacResults(store).write(folder))
case "try" where args.count > 2:
    let arms = args[1] == "all" ? Arm.all : (Arm.all + Arm.extra).filter { args[1].split(separator: ",").contains(Substring($0.id)) }, tasks = args[2].split(separator: ",").compactMap { Suite.named(String($0)) }
    for a in arms { await bench.block(a, tasks, pass: 0, loud: true) }
    print("model turns used so far: \(store.turns)")
case "redo" where args.count > 2:
    // A task or its checker was repaired: its earlier runs no longer count, and every model does it again.
    let tasks = args[1].split(separator: ",").compactMap { Suite.named(String($0)) }, done = Dictionary(grouping: store.counted, by: \.task).mapValues { $0.map(\.pass).max() ?? 1 }
    for t in tasks { store.add(.init(note: "\(t.id) was repaired and done again by every model: \(args[2])", dropped: t.id)) }
    for pass in 1...(tasks.compactMap { done[$0.id] }.max() ?? 1) { for n in 0..<4 { await bench.block(Arm.all[(n + pass) % 4], tasks.filter { done[$0.id] ?? 1 >= pass }, pass: pass, loud: true) } }
    print("model turns used so far: \(store.turns)")
case "run":
    // Every block holds the same number of tasks from each group. Each model does a block in the same order, and the model that starts changes from block to block.
    var rng = Seeded(s: seed)
    passes: for pass in firstPass..<(firstPass + passes) {
        let mixed = BenchTask.Group.allCases.map { g in Suite.all.filter { $0.group == g }.shuffled(using: &rng) }
        for b in 0..<(6 / each) {
            let tasks = mixed.flatMap { Array($0[(b * each)..<((b + 1) * each)]) }.shuffled(using: &rng), n = (pass - 1) * 2 + b, order = (0..<4).map { Arm.all[($0 + n) % 4] }
            // A block is done by all models or by none, so that nobody gets easier tasks.
            let need = store.expected(tasks.map(\.id))
            guard store.turns + need <= budget else { print("Stopped before pass \(pass) block \(b + 1): about \(need) more turns would pass the budget of \(budget), \(store.turns) used."); break passes }
            for a in order { await bench.block(a, tasks, pass: pass, loud: false) }
        }
    }
    fallthrough
case "report":
    try Results.make(store.counted, machine: store.machine ?? "a Mac that was not written down", turns: store.turns, notes: store.notes).write(folder)
    print(try String(contentsOf: folder.appendingPathComponent("MODELS.md"), encoding: .utf8))
case "web": await WebBench.command(Array(args.dropFirst()), folder)      // web list | web run LABEL [TASKS] | web report
case "tech": await TechBench.command(Array(args.dropFirst()), folder)    // tech list | tech run LABEL [all|TASKS] | tech report
case "page": await PageBench.command(Array(args.dropFirst()), folder)    // page run LABEL FILE | page report
case "math": await MathBench.command(Array(args.dropFirst()), folder)    // math list | math run LABEL [TASKS|fresh] | math report
case "know": await KnowBench.command(Array(args.dropFirst()), folder)    // know find | know run LABEL [IDS] | know speed [NOTES] | know report
case "wide": await WideBench.command(Array(args.dropFirst()), folder)    // wide list | wide run LABEL [TASKS|fresh] | wide judge LABEL | wide report
case "daily": await DailyBench.command(Array(args.dropFirst()), folder)  // daily list | daily plain [tune|held] | daily model LABEL IDS
case "job": await LongBench.command(Array(args.dropFirst()), folder)     // job list | job run LABEL [tuning|kept|TASKS] | job report
case "deep": await DeepBench.command(Array(args.dropFirst()), folder)    // deep list | deep run LABEL [tuning|fresh|TASKS] | deep report
default: print("Usage: GlideBench list | try ARMS TASKS | run | redo TASKS WHAT | report | web list | web run LABEL [TASKS] | web report | tech list | tech run LABEL [all|TASKS] | tech report | wide list | wide run LABEL [TASKS|fresh] | wide judge LABEL | wide report | deep list | deep run LABEL [tuning|fresh|TASKS] | deep report | job list | job run LABEL [tuning|kept|TASKS] | job report")
}
