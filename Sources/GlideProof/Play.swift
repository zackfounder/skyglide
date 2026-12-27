import AppKit
import GlideActions
import GlideKit
import GlideProofKit
import GlideSafety

/// Our own small games. They show what the fast loop can do and say nothing about other people's tests, so they are kept apart from the web tasks.
struct PlayRun: Codable, Sendable {
    let game: String, seed: Int
    /// "claude" when Claude wrote the rules, or the rules given on the command line.
    let by: String
    var held = false, passed = false, page = PlayState(), why = "", words = "", costUSD = 0.0
    /// Of the fast loop alone, and only when the rules were given: middle and slowest, in milliseconds.
    var shown: [Double] = [], decided: [Double] = [], checked: [Double] = [], sent: [Double] = [], way = "", frames = 0, seconds = 0.0
}
struct PlayReport: Codable, Sendable {
    var note = "Four small games made for Skyglide and graded by the page itself. Not a public test and not comparable with one."
    var build: String, mac: String, system: String, models: [String], date: Date, runs: [PlayRun] = []
    var sensitive: Bool?
}
/// Remembers that a sign was asked for. The page has no pill.
private final class Told: @unchecked Sendable { let lock = NSLock(); var n = 0 }

@MainActor func runPlay(only: [String], rules: String?, passes: Int, file: URL, idle: Double, limit: Double, note: String? = nil) async -> Int32 {
    let games = ["light", "drift", "canal", "echo"] + (note == nil ? [] : ["squares", "bell"]), wanted = only.isEmpty ? games : only
    guard Set(wanted).isSubset(of: games) else { print("The games are \(games.joined(separator: ", "))."); return 2 }
    guard CGPreflightScreenCaptureAccess() else { print("This terminal has no Screen Recording permission, so no window can be watched."); return 3 }
    let plan: ReflexPlan?
    do { plan = try rules.map { try ReflexPlan($0) } } catch { print("The rules are not right. \((error as? ReflexProblem)?.text ?? "\(error)")"); return 2 }
    let doer = Skyglide(), here = Report.here(agent: "real", models: doer.models, seed: 1, passes: passes), code = JSONEncoder()
    code.outputFormatting = [.prettyPrinted, .sortedKeys]; code.dateEncodingStrategy = .iso8601
    guard !FileManager.default.fileExists(atPath: file.path) else { print("\(file.path) already exists. Choose another name."); return 2 }
    var report = PlayReport(build: here.build, mac: here.mac, system: here.system, models: plan == nil ? doer.models : [], date: Date()); if let note { report.note = note }; report.sensitive = SensitiveRun.isWanted; if SensitiveRun.isWanted { report.note += SensitiveRun.note }
    print("\(wanted.count * passes) rounds. Waiting for the Mac to be left alone for \(Int(idle)) seconds.")
    let until = nowMs() + limit * 1000
    while Hand.idle < idle { if nowMs() > until { print("The Mac stayed in use."); return 5 }; try? await Task.sleep(for: .seconds(1)) }
    let own = FileManager.default.temporaryDirectory.appendingPathComponent("glide-play-\(UUID().uuidString.prefix(6))"), hand = Hand(), page = PageApp()
    try? FileManager.default.createDirectory(at: own, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    defer { page.close(); try? FileManager.default.removeItem(at: own) }
    if plan == nil { do { try await doer.warm() } catch { print("The models did not start: \(error)"); return 3 } }
    for seed in 1...passes { for game in wanted where !hand.felt && nowMs() < until {
        var r = PlayRun(game: game, seed: seed, by: rules ?? "claude")
        let state = own.appendingPathComponent("state.json"); try? FileManager.default.removeItem(at: state)
        func now() -> PlayState? { try? JSONDecoder().decode(PlayState.self, from: Data(contentsOf: state)) }
        do {
            let app = try await page.open(play: game, seed: seed, state: state, dir: own), stop = StopSignal(), place = Place(folder: own, own: own, page: app, store: nil), box = Reply<(Answer, ReflexReport?)>()
            let began = nowMs()
            Task.detached {
                if let plan { let (a, r) = await doer.react(plan, in: place, stop: stop); box.set((a, r)) }
                else { box.set((await doer.work(web: "Play this game to the end, exactly as the page explains it.", in: place, stop: stop), nil)) }
            }
            while now()?.done != true, box.answer == nil, !hand.felt, nowMs() - began < (rules == nil && note != nil ? 150_000 : 90_000) { try? await Task.sleep(for: .milliseconds(20)) }
            if box.answer == nil { try? await Task.sleep(for: .milliseconds(1_500)) }        // it may see for itself that the round is over
            for _ in 0..<500 where box.answer == nil { if !stop.isStopped { stop.stop() }; try? await Task.sleep(for: .milliseconds(20)) }
            if hand.felt { page.close(); break }
            r.held = true; r.page = now() ?? PlayState(); r.passed = r.page.done && r.page.reward == 1
            if let (a, f) = box.answer?.a { r.words = a.words; r.costUSD = a.costUSD; if let f { r.shown = f.shown; r.decided = f.decided; r.checked = f.checked; r.sent = f.sent; r.way = f.way; r.frames = f.frames; r.seconds = f.seconds } }
            r.why = r.passed ? "" : r.page.done ? "graded \(r.page.good) good, \(r.page.bad) bad, \(r.page.missed) missed" : "not finished"
        } catch { r.why = "the page did not open: \(error)" }
        page.close(); report.runs.append(r)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true); try? code.encode(report).write(to: file, options: .atomic)
        func ms(_ v: [Double]) -> String { v.isEmpty ? "-" : String(format: "%.1f ms (slowest %.1f)", ReflexReport.middle(v)!, v.max()!) }
        print("\(r.passed ? "pass" : r.held ? "MISS" : "not held")  \(game) \(seed)  good \(r.page.good), bad \(r.page.bad), missed \(r.page.missed)  page felt it after \(ms(r.page.reactions))  \(r.why)")
        if plan != nil { print("      screen to here \(ms(r.shown)), here to decision \(ms(r.decided)), gate \(ms(r.checked)), click \(ms(r.sent)), way \(r.way), \(r.frames) frames in \(String(format: "%.1f", r.seconds)) s\n      \(r.words)") } else if !r.passed { print("      \(r.words.prefix(200))") }
    } }
    if plan == nil { await doer.quit() }
    let held = report.runs.filter(\.held); print("\(held.filter(\.passed).count) of \(held.count) passed\(hand.felt ? ". Ended early, someone is using the Mac" : "")")
    return hand.felt ? 5 : 0
}

extension Skyglide {
    /// The fast loop alone, with rules from the command line: presses Start the ordinary way, then runs them. No model, no cost.
    func react(_ plan: ReflexPlan, in p: Place, stop: StopSignal) async -> (Answer, ReflexReport?) {
        guard let app = p.page, let s = try? build(p, stop, web: true) else { return (Answer(said: .nothing, words: "could not be set up"), nil) }
        let r = Request(text: "play this game", origin: .typed, language: .en), told = Told()
        return await WorkingFor.$origin.withValue(.typed) {
            guard let look = try? await s.eyes.look(at: app), let go = look.elements.first(where: { $0.label == "Start" }), case .allowed(let ok) = await s.gate.review(.press(element: go.id), app: app, snapshot: look, request: r),
                  (try? await s.hands.perform(ok))?.ok == true, let fresh = try? await s.eyes.look(at: app) else { return (Answer(said: .needsHelp, words: "Start could not be pressed"), nil) }
            var out = await s.reflex.run(plan, app: app, snapshot: fresh, request: r, live: { !stop.isStopped }, show: { n in told.lock.withLock { told.n = n }; return true }), runs = 1
            // The most presses of one run is a limit of the app. In the app the model then writes the next line, here the same line runs again, through the same gate, for the time that is left.
            while out.end == .presses, out.seconds < plan.seconds - 1, runs < 10, !stop.isStopped, let look = try? await s.eyes.look(at: app) {
                var rest = plan; rest.seconds = plan.seconds - out.seconds
                let n = await s.reflex.run(rest, app: app, snapshot: look, request: r, live: { !stop.isStopped }, show: { n in told.lock.withLock { told.n = n }; return true }); runs += 1
                out.end = n.end; out.presses += n.presses; out.seconds += n.seconds; out.frames += n.frames; out.shown += n.shown; out.decided += n.decided; out.checked += n.checked; out.sent += n.sent; if n.presses == 0 { break }
            }
            await s.reflex.stopListening()
            return (Answer(said: .done, words: out.line() + (runs > 1 ? " In \(runs) runs, since one run ends at \(plan.presses) presses." : "")), out)
        }
    }
}
