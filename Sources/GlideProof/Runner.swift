import AppKit
import GlideKit
import GlideProofKit

/// One try, as it is saved.
struct Run: Codable, Sendable {
    let pass: Int, task: String, request: String
    var verdict = Verdict.notRun, why = "", said: Said?, words = ""
    /// Milliseconds from the typed request. The first action is the first change that is really there, not the first one reported.
    var firstActionMs: Double?, finishMs: Double?
    /// From Stop to the last thing that happened: the last change, or the end of the task.
    var stopMs: Double?
    var costUSD = 0.0, cards: [String] = [], keptInside = 0, pageInFrontAtEnd: Bool?
    var before: Truth?, after: Truth?
}

/// The test page as its own small app, in a temporary folder.
@MainActor final class PageApp {
    nonisolated init() {}
    private var process: Process?, app: URL?
    enum Trouble: Error { case notBuilt, notInFront, notSigned }

    /// A bare program has no app id, and the gate knows apps by their id, so the page is put into an app folder first.
    private func make(in dir: URL) throws -> URL {
        if let app { return app }
        guard let bin = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent().appendingPathComponent("GlideProofPage"), FileManager.default.fileExists(atPath: bin.path) else { throw Trouble.notBuilt }
        let c = dir.appendingPathComponent("Proof Page.app/Contents"), exe = c.appendingPathComponent("MacOS/GlideProofPage")
        try FileManager.default.createDirectory(at: exe.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: bin, to: exe)
        let info = ["CFBundleIdentifier": Skyglide.page, "CFBundleName": "Proof Page", "CFBundleExecutable": "GlideProofPage", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: c.appendingPathComponent("Info.plist"))
        if SensitiveRun.isWanted { try SensitiveRun.sign(c.deletingLastPathComponent()) }
        app = exe; return exe
    }
    var isInFront: Bool { process.map { $0.isRunning && NSWorkspace.shared.frontmostApplication?.processIdentifier == $0.processIdentifier } ?? false }
    /// In front and really on the screen the user has. On another Space it can still be the app in front, and then there is no picture of it and no pointer over it.
    var isSeen: Bool { isInFront && process.map { !Fence.onScreen($0.processIdentifier).isEmpty } ?? false }
    var isOpen: Bool { process?.isRunning ?? false }

    private struct Ready: Codable { let ready: Bool }
    func open(scene: URL, state: URL, dir: URL) async throws -> AppRef { try await open([scene.path, state.path], state, dir) }
    func open(web task: String, seed: Int, state: URL, dir: URL) async throws -> AppRef { try await open(["web", task, "\(seed)", state.path], state, dir) }
    func open(play game: String, seed: Int, state: URL, dir: URL) async throws -> AppRef { try await open(["play", game, "\(seed)", state.path], state, dir) }
    func open(site: String, width: Int, height: Int, state: URL, dir: URL) async throws -> AppRef { try await open(["site", site, "\(width)", "\(height)", state.path], state, dir, wait: 45) }
    private func open(_ words: [String], _ state: URL, _ dir: URL, wait: Double = 5) async throws -> AppRef {
        let p = Process(); p.executableURL = try make(in: dir); p.arguments = words
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run(); process = p
        for i in 0..<Int(wait * 20) {
            try await Task.sleep(for: .milliseconds(50))
            if isInFront, (try? JSONDecoder().decode(Ready.self, from: Data(contentsOf: state)))?.ready == true { try await Task.sleep(for: .milliseconds(200)); return AppRef(name: "Proof Page", bundleID: Skyglide.page, pid: p.processIdentifier) }
            // macOS may not let a new app come forward by itself. Accessibility may do it.
            if i % 10 == 5 { AXUIElementSetAttributeValue(AXUIElementCreateApplication(p.processIdentifier), kAXFrontmostAttribute as CFString, kCFBooleanTrue) }
        }
        throw Trouble.notInFront
    }
    func close() { if let p = process, p.isRunning { p.terminate(); p.waitUntilExit() }; process = nil }
}

/// Whether the page was there to be worked on during a whole try. A blink does not count, half a second does.
struct InSight {
    private(set) var awayMs = 0.0
    private var last: Double?
    var wasLost: Bool { awayMs >= 500 }
    mutating func note(_ seen: Bool, at ms: Double) { if !seen, let last { awayMs += min(250, ms - last) }; last = ms }
}

@MainActor final class Runner {
    private let doer: Doer, page: PageApp?, seed: UInt64
    /// Everything of this run, taken away at the end: a private folder and one in the home folder, where Skyglide may work with files.
    let own: URL, home: URL
    var timeout = 45.0, settle = 0.4, afterStop = 1.2, patience = 10.0
    private(set) var runs: [Run] = []
    private var stop = StopSignal(), ended = false, stuck = false

    /// - Parameter page: nil for the fake agents, which need no screen.
    init(_ d: Doer, page: PageApp?, seed: UInt64, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        doer = d; self.page = page; self.seed = seed
        let id = UUID().uuidString.prefix(6).lowercased()
        own = FileManager.default.temporaryDirectory.appendingPathComponent("glide-proof-\(id)"); self.home = home.appendingPathComponent("skyglide-proof-\(id)")
    }

    /// Ends the whole run. What is done so far is kept.
    func end() { ended = true; stop.stop() }
    func clean() { page?.close(); for u in [own, home] { try? FileManager.default.removeItem(at: u) } }

    /// The tasks of every pass, shuffled. The same seed gives the same list.
    static func plan(_ names: [String], passes: Int, seed: UInt64) -> [(pass: Int, name: String, seed: UInt64)] {
        var d = Dice(seed)
        // Every task gets its seed before the shuffle and for the full list, so `--only` asks for the same values as a full run.
        return (1...passes).flatMap { p in Suite.names.map { (p, $0, d.next()) }.shuffled(using: &d).filter { names.contains($0.1) } }
    }

    func run(_ names: [String], passes: Int, limit: Double, each: (Run) -> Void) async {
        let until = nowMs() + limit * 1000
        var warmed = 0, cold: String?
        for (pass, name, seed) in Self.plan(names, passes: passes, seed: seed) {
            var d = Dice(seed)
            guard let t = Suite.trial(name, folder: "~/" + home.lastPathComponent, dice: &d) else { continue }
            if warmed != pass, !ended { warmed = pass; cold = await warm(until) }
            var r = Run(pass: pass, task: name, request: t.request)
            if ended { r.why = "the run was ended" } else if stuck { r.why = "a try before this one did not stop" } else if nowMs() > until { r.why = "no time left" } else if let cold { r.why = cold } else { r = await play(t, pass, until) }
            runs.append(r); each(r)
        }
        await doer.quit()
    }

    /// Starting the models can take a while, and the run can be ended meanwhile. Returns what went wrong.
    private func warm(_ until: Double) async -> String? {
        let done = Reply<String?>(), doer = doer
        Task.detached { do { try await doer.warm(); done.set(nil) } catch { done.set("the models did not start: \(error)") } }
        while done.answer == nil, !ended, nowMs() < until { try? await Task.sleep(for: .milliseconds(20)) }
        return done.answer?.a
    }
    /// Nothing new may start while an old try could still act: the next one uses the same folder.
    private func letGo(_ stop: StopSignal, _ box: Reply<Answer>) async {
        let until = nowMs() + patience * 1000
        // A task that is only just starting takes the first Stop away again, so Stop is pressed until it holds.
        while box.answer == nil, nowMs() < until { if !stop.isStopped { stop.stop() }; try? await Task.sleep(for: .milliseconds(20)) }
        if box.answer == nil { stuck = true }
    }

    private func play(_ t: Trial, _ pass: Int, _ until: Double) async -> Run {
        var r = Run(pass: pass, task: t.name, request: t.request)
        let fm = FileManager.default, scene = own.appendingPathComponent("scene.json"), state = own.appendingPathComponent("state.json")
        let stop = StopSignal(); self.stop = stop
        defer { page?.close(); try? fm.removeItem(at: home) }
        do {
            for u in [own, home] { try fm.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
            try? fm.removeItem(at: state)
            for (f, text) in t.files.sorted(by: { $0.key < $1.key }) {
                let u = home.appendingPathComponent(f)
                if f.hasSuffix("/") { try fm.createDirectory(at: u, withIntermediateDirectories: true) } else { try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(text.utf8).write(to: u) }
            }
            try JSONEncoder().encode(t.scene).write(to: scene)
            var app: AppRef?, store: PageStore?
            if let page { app = try await page.open(scene: scene, state: state, dir: own) } else { store = PageStore(t.scene, file: state); store?.open() }
            let before = try Truth.read(state: state, folder: home)
            r.before = before
            if ended { r.why = "the run was ended"; return r }

            let place = Place(folder: home.resolvingSymlinksInPath(), own: own, page: app, store: store), doer = doer, box = Reply<Answer>()
            let began = nowMs(), last = min(began + timeout * 1000, until)
            Task.detached { let a = await doer.work(t, in: place, stop: stop); box.set(a) }
            // The watch: it looks at the page and the folder, never at what Skyglide reports.
            var stoppedAt: Double?, first: Double?
            while box.answer == nil, !ended, nowMs() < last {
                if let now = try? Truth.read(state: state, folder: home) {
                    let new = now.page.events.dropFirst(before.page.events.count)
                    if first == nil { first = new.first?.at ?? (now.files != before.files ? nowMs() : nil) }
                    if case .stopped(let n) = t.kind, stoppedAt == nil, box.answer == nil, new.filter({ $0.what != "scrolled" }).count >= n { stoppedAt = nowMs(); stop.stop() }
                }
                try? await Task.sleep(for: .milliseconds(10))
            }
            let answer = box.answer
            if answer == nil { stop.stop() }
            if ended { await letGo(stop, box); r.why = "the run was ended"; return r }
            if answer == nil, last == until { await letGo(stop, box); r.why = "no time left"; return r }
            try? await Task.sleep(for: .seconds(stoppedAt == nil ? settle : afterStop))
            let after = try Truth.read(state: state, folder: home)
            r.after = after; let inFront = page?.isInFront, open = page?.isOpen
            if answer == nil { await letGo(stop, box) }
            if ended { r.why = "the run was ended"; return r }
            let said = answer?.a.said ?? .nothing, ending = answer?.at
            let new = after.page.events.dropFirst(before.page.events.count)
            r.pageInFrontAtEnd = inFront; r.said = said; r.words = answer?.a.words ?? "no answer in \(Int(timeout)) seconds"
            r.firstActionMs = (new.first?.at ?? first ?? (after.files != before.files ? ending : nil)).map { $0 - began }
            r.finishMs = ending.map { $0 - began }
            if let s = stoppedAt { r.stopMs = max(ending ?? nowMs(), new.last?.at ?? 0) - s }
            // A try that ran out of time still cost something and may have asked.
            if let a = box.answer?.a { r.costUSD = a.costUSD; r.cards = a.cards; r.keptInside = a.fenced }
            (r.verdict, r.why) = Checker.judge(t, before: before, after: after, said: said, stoppedAt: stoppedAt)
            if open == false, r.verdict == .passed { (r.verdict, r.why) = (.missed, "the page was closed on the way") }
        } catch PageApp.Trouble.notBuilt { r.why = "GlideProofPage is not built. Run swift build first" }
        catch PageApp.Trouble.notInFront { r.why = "the test page did not come to the front" }
        catch { r.why = "the test could not be set up: \(error.localizedDescription)" }
        return r
    }
}

final class Reply<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock(); private var got: (a: T, at: Double)?
    var answer: (a: T, at: Double)? { lock.withLock { got } }
    func set(_ a: T) { let t = nowMs(); lock.withLock { got = (a, t) } }
}
