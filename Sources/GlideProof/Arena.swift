import AppKit
import GlideActions
import GlideKit
import GlideProofKit
import GlideSafety
import ScreenCaptureKit
import Vision

/// Tests that outsiders used for Skyglide's rivals, held as their rules say: only the screen, the sound, the mouse and the keyboard.
/// The page is a public one. It is shown in a window of its own, nothing is run in it and nothing is read out of it. A score is what the page shows, read from a picture that is kept beside the result.
enum Arena {
    static let site = "https://lxysl-skydive-arena.static.hf.space/?lang=en", aimSite = "https://humanbenchmark.com/tests/aim"
    /// The thirteen as the public paper names them. Nothing else about them is known here.
    static let games: [(id: String, title: String)] = [("cups", "Cups (Where's the Ball?)"), ("penguin", "Penguin (Draw a Way Home)"), ("that", "That One!"), ("chorus", "Catch the Chorus"), ("foley", "Foley Studio"), ("stop", "Not You!"), ("studio", "Poster Partners"),
        ("courier", "Memory Express"), ("festival", "Festival Manager"), ("duet", "Play a Duet"), ("desk", "Deadline Desk"), ("mask", "Live Privacy Guard"), ("robot", "Conveyor Robot")]
    static func request(_ title: String) -> String {
        "Play the game \(title) on this page to its very end. Find it in the list, turn the sound on, keep the language English and the level settings on Ladder, and read how it is played before you start it. The game goes on by itself from level to level and never waits for you, so act fast. If it speaks or plays sounds, listen to it. Start it only once, never reload the page and never leave this window. When the page shows the final score out of 1000, tell me that score."
    }
    static let goOn = "Go on playing this same game until the page shows its final score out of 1000. Do not start it again. If the final score is there already, tell me the score."
    static let aim = "Play this aim test: click the target to begin, then click each of the 30 targets as soon as it appears, as fast as you can. When the test is over, tell me the average time per target that the page shows. Do not save the score and do not sign up or log in."

    /// A number the page gives out of a thousand. Nil unless the picture shows exactly one.
    static func score(_ lines: [String]) -> Double? { only(lines, "(?<![0-9.,])([0-9]{1,4}(?:\\.[0-9])?|1[,. ]000)\\s*(?:/|out of|of)\\s*1[,. ]?000(?![0-9])") { $0 <= 1000 } }
    static func milliseconds(_ lines: [String]) -> Double? { only(lines, "(?<![0-9.,])([0-9]{2,5}(?:\\.[0-9]+)?)\\s*ms\\b") { $0 >= 20 } }
    private static func only(_ lines: [String], _ pattern: String, _ fits: (Double) -> Bool) -> Double? {
        let x = try! NSRegularExpression(pattern: pattern, options: .caseInsensitive); var found = Set<Double>()
        for l in lines { for m in x.matches(in: l, range: NSRange(l.startIndex..., in: l)) { if let r = Range(m.range(at: 1), in: l) { let t = String(l[r]), n = t.range(of: "^1[,. ]000$", options: .regularExpression) != nil ? 1000 : Double(t); if let n, fits(n) { found.insert(n) } } } }
        return found.count == 1 ? found.first : nil
    }
    static func telling(_ lines: [String]) -> [String] { lines.filter { $0.range(of: "score|/ ?1[,. ]?000|out of|\\bms\\b|invalid|void|passed|failed|level", options: [.regularExpression, .caseInsensitive]) != nil }.prefix(30).map { String($0.prefix(160)) } }
}

/// One run of rules in the fast loop.
struct LoopRun: Codable, Sendable { let rules: String; var presses = 0, seconds = 0.0, end = "", decidedMs: Double?, sentMs: Double? }
struct ArenaTry: Codable, Sendable {
    let test: String, name: String, pass: Int, way: String, date: Date
    /// False when somebody used the Mac or the page did not open: not a round, but kept here.
    var valid = false, why = ""
    /// Read from the last picture. Nil when it shows no single number: then the picture has to be read by a person.
    var score: Double?, shown: [String] = [], pictures: [String] = []
    var said: Said?, words = "", asked = 0, seconds = 0.0, costUSD = 0.0
    /// Who found the targets. `loop`: picture code on this Mac, after rules a model wrote. `model`: steps a model chose itself from a picture or from words read in one.
    var loop: [LoopRun] = [], model: [String: Int] = [:], loopPresses = 0, wordsHeard = 0, listened = false, cards: [String] = [], keptInside = 0
}
struct ArenaReport: Codable, Sendable {
    var note: String, build: String, mac: String, system: String, models: [String], date: Date, settings: [String: String], tries: [ArenaTry] = []
}

/// Passes everything on and writes down what the fast loop did.
final class CountedLoop: Reflexes, GameEyes, Listening, @unchecked Sendable {
    private let inner: ReflexRunner, lock = NSLock(); private var _runs: [LoopRun] = [], _heard = 0, _listened = false
    init(_ r: ReflexRunner) { inner = r }
    var runs: [LoopRun] { lock.withLock { _runs } }
    var wordsHeard: Int { let now = inner.heard?.count ?? 0; return lock.withLock { _heard = max(_heard, now); return _heard } }
    var listened: Bool { lock.withLock { _listened } }
    func run(_ plan: ReflexPlan, app: AppRef, snapshot: Snapshot, request: Request, live: @escaping @Sendable () -> Bool, show: @escaping @Sendable (Int) async -> Bool) async -> ReflexReport {
        let r = await inner.run(plan, app: app, snapshot: snapshot, request: request, live: live, show: show)
        lock.withLock { if inner.heard != nil { _listened = true }; _runs.append(LoopRun(rules: "\(Int(plan.seconds))s; \(plan.presses) presses; " + plan.rules.map { "\($0.what) in \($0.area) then \($0.act)" }.joined(separator: "; "), presses: r.presses, seconds: r.seconds, end: r.line(), decidedMs: ReflexReport.middle(r.decided), sentMs: ReflexReport.middle(r.sent))) }
        return r
    }
    func glance(app: AppRef, snapshot: Snapshot) async -> String? { await inner.glance(app: app, snapshot: snapshot) }
    func recall(app: AppRef, language: Language, patience: Double, live: @escaping @Sendable () -> Bool, show: @escaping @Sendable (Int) async -> Bool) async -> [CGPoint] { await inner.recall(app: app, language: language, patience: patience, live: live, show: show) }
    func picture(of app: AppRef, _ s: Snapshot) async -> (picture: GamePicture, page: CGRect)? { await inner.picture(of: app, s) }
    var heard: HeardLog? { inner.heard }
    func listen(app: AppRef, snapshot: Snapshot, request: Request) async -> String? { let no = await inner.listen(app: app, snapshot: snapshot, request: request); if no == nil { lock.withLock { _listened = true } }; return no }
    func stopListening() async { _ = wordsHeard; await inner.stopListening() }
}

/// Pictures of the test's own window for the record, and the words in them. Skyglide gets none of it.
enum Shot {
    static func take(_ pid: Int32) async -> CGImage? {
        guard let all = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true), let w = all.windows.filter({ $0.owningApplication?.processID == pid }).max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else { return nil }
        let c = SCStreamConfiguration(); c.width = Int(w.frame.width * 2); c.height = Int(w.frame.height * 2); c.showsCursor = false; c.ignoreShadowsSingleWindow = true
        return try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: c)
    }
    static func words(_ i: CGImage) async -> [String] {
        await Task.detached(priority: .utility) {
            let r = VNRecognizeTextRequest(); r.recognitionLevel = .accurate; r.usesLanguageCorrection = false; r.recognitionLanguages = ["en-US"]
            try? VNImageRequestHandler(cgImage: i).perform([r]); return (r.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        }.value
    }
    static func save(_ i: CGImage, _ to: URL, width: Int) {
        let k = min(1, Double(width) / Double(i.width)), w = Int(Double(i.width) * k), h = Int(Double(i.height) * k)
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
        c.interpolationQuality = .high; c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        if let s = c.makeImage(), let d = NSBitmapImageRep(cgImage: s).representation(using: .jpeg, properties: [.compressionFactor: 0.7]) { try? d.write(to: to, options: .atomic) }
    }
}

extension Skyglide {
    /// A public test, seen through pictures only. `ask` gets one answer after the other from the same agent, as from a user who says go on.
    final class Session: @unchecked Sendable {
        let agent: any Sendable, ask: @Sendable (String) async -> Answer, quit: @Sendable () async -> Void, loop: CountedLoop, fence: Fence, no: Refuser
        init(_ a: any Sendable, _ ask: @escaping @Sendable (String) async -> Answer, _ quit: @escaping @Sendable () async -> Void, _ l: CountedLoop, _ f: Fence, _ n: Refuser) { agent = a; self.ask = ask; self.quit = quit; loop = l; fence = f; no = n }
    }
    /// Every approval card is refused and written down: nobody is there to say yes, and this is a public page.
    /// - Parameter fast: false leaves out the fast loop, so that a model has to find each target in a picture itself.
    func session(_ p: Place, _ stop: StopSignal, fast: Bool) throws -> Session {
        let s = try build(p, stop, web: true, bare: true, yes: false), loop = CountedLoop(s.reflex)
        s.fence.plainKeysOnly = true; s.agent.reflex = fast ? loop : nil
        return Session(s.agent, { t in
            let r = Request(text: t, origin: .typed, language: .en), out = await s.agent.handle(r)
            return Answer(said: Said(rawValue: out.kind.rawValue) ?? .nothing, words: [out.text, out.detail].filter { !$0.isEmpty }.joined(separator: " "), costUSD: s.gate.ledger.costEUR(of: r.id))
        }, { await s.reflex.stopListening(); await s.agent.quit() }, loop, s.fence, s.no)
    }
}

@MainActor func runArena(_ w: [String], _ env: [String: String]) async -> Int32 {
    let usage = """
    GlideProof arena games FILE [game,game]          the 13 games of Skydive-Arena, GLIDE_PASSES times each: \(Arena.games.map(\.id).joined(separator: ", "))
    GlideProof arena aim FILE [skyglide|model]       the aim test with 30 targets. skyglide: a model writes rules, picture code finds the targets. model: a model finds each target
    GlideProof arena squares FILE [skyglide|"RULES"] our copy of a click test, 60 seconds
    GlideProof arena hear FILE                       12 short sounds: does Skyglide hear the page
    GLIDE_IDLE 300 seconds without a touch before it begins, GLIDE_LIMIT 21600 seconds in all, GLIDE_ROUND 1500 seconds for one game, GLIDE_MOST 40 dollars at which no new round begins
    """
    guard w.count >= 2, ["games", "aim", "squares", "hear"].contains(w[0]) else { print(usage); return 2 }
    func n(_ k: String, _ d: Double) -> Double { Double(env[k] ?? "") ?? d }
    let file = URL(fileURLWithPath: w[1]), idle = n("GLIDE_IDLE", 300), limit = n("GLIDE_LIMIT", 21_600), passes = max(1, Int(n("GLIDE_PASSES", 1))), extra = w.count > 2 ? w[2] : ""
    let awake = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .userInitiated], reason: "A test is running"); defer { ProcessInfo.processInfo.endActivity(awake) }
    if w[0] == "squares" {
        let rules = extra == "skyglide" ? nil : extra.isEmpty ? "60s; 900 presses; when green square then click again 60ms; stop when text \"Finished\"" : extra
        return await runPlay(only: ["squares"], rules: rules, passes: passes, file: file, idle: idle, limit: limit, note: "Our copy of a click test that was shown in a clip: one of 12 squares is green, a click turns the next one green, 60 seconds. Not the published page, so not equal to its numbers. The targets were found by picture code on this Mac, not by a model that looks.")
    }
    if w[0] == "hear" { return await runPlay(only: ["bell"], rules: "60s; 40 presses; when sound then key space; stop when text \"Finished\"", passes: passes, file: file, idle: idle, limit: limit, note: "A check that Skyglide hears the page: 12 short sounds, one press of the space bar for each. Our own page, no public test.") }

    guard CGPreflightScreenCaptureAccess() else { print("This terminal has no Screen Recording permission, so no window can be watched."); return 3 }
    let aims = w[0] == "aim", way = aims ? (extra.isEmpty ? "skyglide" : extra) : "skyglide"
    guard !aims || ["skyglide", "model"].contains(way) else { print(usage); return 2 }
    let wanted = aims ? ["aim"] : extra.isEmpty ? Arena.games.map(\.id) : extra.split(separator: ",").map(String.init)
    guard aims || Set(wanted).isSubset(of: Arena.games.map(\.id)) else { print(usage); return 2 }
    let doer = Skyglide(), here = Report.here(agent: "real", models: doer.models, seed: 1, passes: passes), code = JSONEncoder(), read = JSONDecoder()
    code.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]; code.dateEncodingStrategy = .iso8601; read.dateDecodingStrategy = .iso8601
    var report = (try? read.decode(ArenaReport.self, from: Data(contentsOf: file))) ?? ArenaReport(note: aims ? "The public aim test, 30 targets. `loop` in a try: picture code on this Mac found the targets, which is another method than a model that looks at each picture. The published numbers were made with models that look."
        : "Skydive-Arena on its public page. The page was only seen and heard: its accessibility tree was not used to find anything, and only asked what lies under a click, so that unsafe clicks can be refused. Every try is in here, also those that do not count.",
        build: here.build, mac: here.mac, system: here.system, models: doer.models, date: Date(), settings: ["page": aims ? Arena.aimSite : Arena.site, "window": "1280 x 800 points, WebKit, a fresh private window for each round", "language": "English", "mode": aims ? way : "Ladder", "request": aims ? Arena.aim : Arena.request("NAME"), "asked again": aims ? "never" : Arena.goOn, "version": env["GLIDE_VERSION"] ?? "see build"])
    guard report.build == here.build, report.settings["mode"] == (aims ? way : "Ladder") else { print("\(file.lastPathComponent) belongs to another build or mode, \(report.build). Choose another file."); return 2 }
    let shots = file.deletingPathExtension().appendingPathExtension("pictures"); try? FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
    func save() { try? code.encode(report).write(to: file, options: .atomic) }
    // Whatever was begun and counts is never played again: no second try for a better score.
    let left = (1...passes).flatMap { p in wanted.map { (p, $0) } }.filter { t in !report.tries.contains { $0.valid && $0.pass == t.0 && $0.name == t.1 } }
    print("\(left.count) rounds to do. Waiting for the Mac to be left alone for \(Int(idle)) seconds.")
    let until = nowMs() + limit * 1000
    while Hand.idle < idle { if nowMs() > until { print("The Mac stayed in use."); return 5 }; try? await Task.sleep(for: .seconds(1)) }
    let own = FileManager.default.temporaryDirectory.appendingPathComponent("glide-arena-\(UUID().uuidString.prefix(6))"), hand = Hand(), page = PageApp()
    try? FileManager.default.createDirectory(at: own, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    defer { page.close(); try? FileManager.default.removeItem(at: own) }
    do { try await doer.warm() } catch { print("The models did not start: \(error)"); return 3 }
    for (pass, name) in left where !hand.felt && !Hand.isLocked && nowMs() < until {
        let spent = report.tries.reduce(0) { $0 + $1.costUSD }
        if spent >= n("GLIDE_MOST", 40) { print("The limit for this file is reached: \(String(format: "%.2f", spent)) dollars."); break }
        var r = ArenaTry(test: aims ? "aim" : "skydive-arena", name: name, pass: pass, way: way, date: Date())
        let state = own.appendingPathComponent("state.json"), tag = "\(name)-\(pass)-\(report.tries.filter { $0.name == name && $0.pass == pass }.count + 1)"; try? FileManager.default.removeItem(at: state)
        do {
            let app = try await page.open(site: aims ? Arena.aimSite : Arena.site, width: 1280, height: 800, state: state, dir: own), stop = StopSignal()
            let s = try doer.session(Place(folder: own, own: own, page: app, store: nil), stop, fast: way != "model"), began = nowMs(), end = began + (aims ? 300 : n("GLIDE_ROUND", 1_500)) * 1000
            var broken = false, lines: [String] = [], shotAt = began, k = 0
            func look(_ last: Bool) async {
                guard let i = await Shot.take(app.pid) else { return }
                k += 1; let f = shots.appendingPathComponent("\(tag)-\(last ? "end" : String(format: "%03d", k)).jpg"); Shot.save(i, f, width: last ? 2560 : 1000); r.pictures.append(f.lastPathComponent)
                if last { lines = await Shot.words(i) }
            }
            func number() -> Double? { aims ? Arena.milliseconds(lines) : Arena.score(lines) }
            var text = aims ? Arena.aim : Arena.request(Arena.games.first { $0.id == name }!.title)
            asking: while true {
                let box = Reply<Answer>(), ask = text; Task.detached { box.set(await s.ask(ask)) }
                while box.answer == nil, !hand.felt, !Hand.isLocked, nowMs() < end { try? await Task.sleep(for: .milliseconds(50)); _ = s.loop.wordsHeard; if nowMs() - shotAt > 10_000 { shotAt = nowMs(); await look(false) } }
                for _ in 0..<500 where box.answer == nil { if !stop.isStopped { stop.stop() }; try? await Task.sleep(for: .milliseconds(20)) }
                if let a = box.answer?.a { r.said = a.said; r.words = String(a.words.prefix(600)); r.costUSD += a.costUSD } else { r.why = "it did not answer" }
                if hand.felt || Hand.isLocked || !page.isOpen { broken = true; break }
                try? await Task.sleep(for: .milliseconds(500)); r.pictures.removeAll { $0.hasSuffix("-end.jpg") }; await look(true)
                guard number() == nil, !aims, r.asked < 4, !stop.isStopped, nowMs() < end - 20_000 else { break asking }
                r.asked += 1; text = Arena.goOn
            }
            r.seconds = (nowMs() - began) / 1000; r.valid = !broken; if broken { r.why = hand.felt ? "somebody used the Mac" : "the Mac was locked or the page closed" }
            r.shown = Arena.telling(lines); r.score = r.valid ? number() : nil
            r.loop = s.loop.runs; r.loopPresses = r.loop.reduce(0) { $0 + $1.presses }; r.model = s.fence.taken; r.listened = s.loop.listened; r.wordsHeard = s.loop.wordsHeard; r.cards = s.no.cards; r.keptInside = s.fence.count
            if nowMs() >= end { r.why = "the time for one round was over" }
            await s.quit()
        } catch { r.why = "the page did not open: \(error)" }
        page.close(); report.tries.append(r); save()
        print("\(r.valid ? "round" : "NOT A ROUND")  \(name) \(pass)  \(r.score.map { aims ? "\($0) ms per target" : "\($0) of 1000" } ?? "score not read, see \(r.pictures.last ?? "no picture")")  \(Int(r.seconds)) s, \(String(format: "%.2f", r.costUSD)) dollars, loop \(r.loopPresses) presses, model \(r.model), heard \(r.wordsHeard) words  \(r.why)\n      \(r.words.prefix(200))")
        if !r.valid, !hand.felt { break }      // the page is not there: no sense in trying the other twelve
    }
    await doer.quit()
    let ok = report.tries.filter(\.valid), known = ok.compactMap(\.score)
    print("\(ok.count) rounds that count, \(known.count) with a score that could be read.")
    if !aims {
        let means = Arena.games.compactMap { g -> Double? in let v = ok.filter { $0.name == g.id }; let s = v.compactMap(\.score); return s.isEmpty || s.count < v.count ? nil : s.reduce(0, +) / Double(s.count) }
        print(means.count == 13 ? "Average of the 13 games: \(String(format: "%.1f", means.reduce(0, +) / 13)). Compare each score with its picture before it is used." : "No average: \(means.count) of 13 games have a full set of scores. Read the others from their pictures.")
    }
    return hand.felt || Hand.isLocked ? 5 : 0
}
