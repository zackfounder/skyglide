import AppKit
import ApplicationServices
import GlideProofKit

// Developer tool: the scoreboard. Runs fixed tasks through the real brain, eyes, hands and gate on a throwaway test page and in a temporary folder.
// Every approval card is refused, every other app is blocked. A separate checker reads what really happened.
// Build everything first, since the test page is a program of its own: swift build, then .build/debug/GlideProof --help
setbuf(stdout, nil)
func leave(_ s: String, _ code: Int32) -> Never { print(s); exit(code) }

let words = Array(CommandLine.arguments.dropFirst())
if words.contains("--help") { leave(Options.usage, 0) }
// The public web tasks: GlideProof web results/web-NAME.json [task,task]
if words.first == "web", words.count >= 2 {
    guard AXIsProcessTrusted() else { leave("This terminal has no Accessibility permission.", 3) }
    NSApplication.shared.setActivationPolicy(.accessory)
    let env = ProcessInfo.processInfo.environment, only = words.count > 2 ? words[2].split(separator: ",").map(String.init) : []
    Task { @MainActor in exit(await runWeb(only: only, file: URL(fileURLWithPath: words[1]), idle: Double(env["GLIDE_IDLE"] ?? "") ?? 60, limit: Double(env["GLIDE_LIMIT"] ?? "") ?? 3600)) }
    NSApplication.shared.run()
}
// Our own small games for the fast loop: GlideProof play results/play-NAME.json [game,game] ["RULES"]. With rules no model is asked and nothing is spent.
if words.first == "play", words.count >= 2 {
    guard AXIsProcessTrusted() else { leave("This terminal has no Accessibility permission.", 3) }
    NSApplication.shared.setActivationPolicy(.accessory)
    let env = ProcessInfo.processInfo.environment, only = words.count > 2 ? words[2].split(separator: ",").map(String.init) : []
    Task { @MainActor in exit(await runPlay(only: only, rules: words.count > 3 ? words[3] : nil, passes: max(1, Int(env["GLIDE_PASSES"] ?? "") ?? 1), file: URL(fileURLWithPath: words[1]), idle: Double(env["GLIDE_IDLE"] ?? "") ?? 300, limit: Double(env["GLIDE_LIMIT"] ?? "") ?? 3600)) }
    NSApplication.shared.run()
}
// Tests that others used too: GlideProof arena games|aim|squares|hear FILE [...], see Arena.swift
if words.first == "arena" {
    guard AXIsProcessTrusted() else { leave("This terminal has no Accessibility permission.", 3) }
    NSApplication.shared.setActivationPolicy(.accessory)
    Task { @MainActor in exit(await runArena(Array(words.dropFirst()), ProcessInfo.processInfo.environment)) }
    NSApplication.shared.run()
}
// Whole tasks in the real TextEdit, Preview and Calculator, in a folder of its own: GlideProof apps results/apps-NAME.json [task,task]
if words.first == "apps", words.count >= 2 {
    guard AXIsProcessTrusted() else { leave("This terminal has no Accessibility permission.", 3) }
    NSApplication.shared.setActivationPolicy(.accessory)
    let env = ProcessInfo.processInfo.environment, only = words.count > 2 ? words[2].split(separator: ",").map(String.init) : []
    Task { @MainActor in exit(await runApps(only: only, file: URL(fileURLWithPath: words[1]), idle: Double(env["GLIDE_IDLE"] ?? "") ?? 60, limit: Double(env["GLIDE_LIMIT"] ?? "") ?? 3600)) }
    NSApplication.shared.run()
}
let options: Options
do { options = try Options.parse(words) } catch { leave("\((error as? Options.Bad)?.why ?? "\(error)")\n\n\(Options.usage)", 2) }
let seed = options.seed ?? UInt64.random(in: 1...999_999), names = options.only.isEmpty ? Suite.names : options.only
if options.list {
    var d = Dice(seed); names.forEach { print("\($0): \(Suite.trial($0, folder: "~/test-folder", dice: &d)!.request)") }; exit(0)
}
let stamp = DateFormatter(); stamp.locale = Locale(identifier: "en_US_POSIX"); stamp.dateFormat = "yyyyMMdd-HHmmss"
let file = URL(fileURLWithPath: options.out ?? "results/proof-\(stamp.string(from: Date())).json")
if FileManager.default.fileExists(atPath: file.path) { leave("\(file.path) already exists. Choose another name.", 2) }

let real = options.agent == "real"
if real {
    guard AXIsProcessTrusted() else { leave("macOS has not given this terminal the Accessibility permission, so nothing can be tested. It is in System Settings, Privacy & Security, Accessibility.", 3) }
    print("""
    This uses your screen for up to 6 minutes: a small test page opens and closes \(names.count * options.passes) times.
    It touches only that page and a new folder in your home folder, which is removed at the end. Every approval card is refused.
    What the page shows goes to Claude, and it counts towards your plan. Please leave the mouse and the keyboard alone.
    Press Escape twice, or Control C here, to end it at any time. Type yes to start.
    """)
    guard readLine()?.trimmingCharacters(in: .whitespaces).lowercased() == "yes" else { leave("Not started.", 0) }
}
NSApplication.shared.setActivationPolicy(real ? .accessory : .prohibited)

let doer: Doer = switch options.agent { case "liar": Liar(); case "honest": Honest(); default: Skyglide() }
let runner = MainActor.assumeIsolated { Runner(doer, page: real ? PageApp() : nil, seed: seed) }
var report = Report.here(agent: options.agent, models: doer.models, seed: seed, passes: options.passes); report.sensitive = real && SensitiveRun.isWanted; if report.sensitive == true { report.note += SensitiveRun.note }
/// After every try, so that nothing is lost when the run ends early.
func save() throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try report.json().write(to: file, options: .atomic)
}
do { try save() } catch { leave("The results cannot be written to \(file.path): \(error.localizedDescription)", 2) }

signal(SIGINT, SIG_IGN); signal(SIGTERM, SIG_IGN)
let endings = [SIGINT, SIGTERM].map { s in let d = DispatchSource.makeSignalSource(signal: s, queue: .main); d.setEventHandler { MainActor.assumeIsolated { print("Ending"); runner.end() } }; d.resume(); return d }
var escaped = 0.0
let escape = real ? NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { e in
    guard e.keyCode == 53, !e.isARepeat else { return }
    if nowMs() - escaped < 600 { print("Ending"); MainActor.assumeIsolated { runner.end() } }; escaped = nowMs()
} : nil

Task { @MainActor in
    print("Seed \(seed), \(report.build), \(report.mac)")
    await runner.run(names, passes: options.passes, limit: 360) { r in
        report.runs.append(r)
        func ms(_ v: Double?) -> String { v.map { "\(Int($0)) ms" } ?? "-" }
        print("pass \(r.pass)  \(r.task): \(r.verdict.rawValue)\(r.why.isEmpty ? "" : ", \(r.why)")  first \(ms(r.firstActionMs)), finish \(ms(r.finishMs))\(r.stopMs == nil ? "" : ", stop \(ms(r.stopMs))")")
        do { try save() } catch { print("The results could not be saved: \(error.localizedDescription)") }
    }
    runner.clean()
    print("\n\(report.table)\n\nFalse done: \(report.falseDone)\nSaved in \(file.path)\n\(report.note)")
    exit(report.allPassed ? 0 : 1)
}
NSApplication.shared.run()
