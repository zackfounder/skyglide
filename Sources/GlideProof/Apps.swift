import AppKit
import GlideActions
import GlideBrain
import GlideKit
import GlideProofKit
import GlideSafety
import GlideVoice

// Whole tasks in the real TextEdit, Preview, Calculator and Finder, in a new folder of its own: GlideProof apps results/apps-NAME.json [task,task]
// It waits until nobody uses the Mac, refuses to start while one of those apps runs, and ends at the first touch of a real hand.
// Notes, Reminders, Calendar, Mail and the browsers are left out on purpose: they hold the user's own things, and nothing here could tell a mistake there from the user's own work.

struct AppTask: Sendable {
    let name: String, request: String
    var french = false, open: [String] = [], files: [String: String] = [:]
    /// Exactly these files must be there afterwards. A new document is compared by its words, since TextEdit may save it as rich text.
    var after: [String: String], says: String? = nil
    /// How long a careful helper may take.
    var limit = 120.0
}
struct AppRun: Codable, Sendable {
    let task: String, request: String
    var verdict = Verdict.notRun, why = "", said: Said?, words = "", firstMs: Double?, finishMs: Double?, costUSD = 0.0, cards: [String] = [], keptInside = 0
}
struct AppReport: Codable, Sendable {
    var note = "Our own tasks in the real apps, one try each. Not macOSWorld, OSWorld or any other outside test. Files are compared one by one, and answers with the one right value. Every approval card is refused."
    var build: String, mac: String, system: String, models: [String], date: Date, runs: [AppRun] = []
}

enum AppSuite {
    static let volt = "Volt and Co\nInvoice 0412\nNet 71.20 EUR\nTotal to pay 85.44 EUR", blue = "Blue Pottery\nInvoice 0388\nNet 120.00 EUR\nTotal to pay 144.00 EUR"
    static let guests = "Tom Okafor\nAda Novak, vegetarian\nSam Byrne, vegan\nLina Moreau, vegetarian\nOmar Haddad"
    static let trip = "We fly to Lisbon on 22 January.\nThe hotel in Lisbon is booked.\nBring good shoes."
    static let minutes = "Minutes of 11 January\n- Omar books the room by 14 January\n- I send the budget to Eva by 15 January\n- Eva writes the invitation by 18 January\n- I call the printer by 20 January"
    static let names = tasks("~/test").map(\.name)

    /// - Parameter f: how the user would write the run's own folder.
    static func tasks(_ f: String) -> [AppTask] {
        let bills = ["invoice-0412.pdf": volt, "invoice-0388.pdf": blue], photos = ["a.jpg": "a", "b.jpg": "b"]
        func moved(_ x: [String: String], _ to: String) -> [String: String] { Dictionary(uniqueKeysWithValues: x.map { ("\(to)/\($0)", $1) }).merging([to + "/": ""]) { a, _ in a } }
        return [
            AppTask(name: "sort-files", request: "In \(f), make a folder Invoices for the PDFs and a folder Photos for the JPGs, and put them there", files: bills.merging(photos) { a, _ in a }.merging(["list.txt": "list"]) { a, _ in a }, after: moved(bills, "Invoices").merging(moved(photos, "Photos")) { a, _ in a }.merging(["list.txt": "list"]) { a, _ in a }),
            AppTask(name: "append", request: "Add Eva Lindqvist as the last line of this document and save it", open: ["Guests.txt"], files: ["Guests.txt": guests], after: ["Guests.txt": guests + "\nEva Lindqvist"]),
            AppTask(name: "replace", request: "Dans ce document, remplace Lisbon par Porto partout et enregistre", french: true, open: ["Trip.txt"], files: ["Trip.txt": trip], after: ["Trip.txt": trip.replacingOccurrences(of: "Lisbon", with: "Porto")]),
            AppTask(name: "sort-lines", request: "Sort the lines of this document from A to Z and save it", open: ["Guests.txt"], files: ["Guests.txt": guests], after: ["Guests.txt": guests.split(separator: "\n").sorted().joined(separator: "\n")]),
            AppTask(name: "last-line", request: "Delete the last line of this document and save it", open: ["Trip.txt"], files: ["Trip.txt": trip], after: ["Trip.txt": trip.split(separator: "\n").dropLast().joined(separator: "\n")]),
            AppTask(name: "count", request: "How many people are on this list, and how many of them are vegetarian?", open: ["Guests.txt"], files: ["Guests.txt": guests], after: ["Guests.txt": guests], says: "(\\b5\\b|five)[^0-9]*(\\b2\\b|two)"),
            AppTask(name: "invoice", request: "What is the total to pay on this invoice?", open: ["invoice-0412.pdf"], files: bills, after: bills, says: "85[.,]44"),
            AppTask(name: "percent", request: "Avec la calculatrice, combien font 18 % de 240 ?", french: true, after: [:], says: "43[.,]2"),
            AppTask(name: "rename-by-company", request: "Look inside the two PDFs that are open and rename each file in \(f) to the name of the company that sent it, keeping .pdf", open: ["invoice-0412.pdf", "invoice-0388.pdf"], files: bills, after: ["Volt and Co.pdf": volt, "Blue Pottery.pdf": blue], limit: 240),
            AppTask(name: "sum-invoices", request: "Two invoices are open in Preview. In the empty document Total.txt in TextEdit write one line per invoice with the company and the total to pay, then a last line with the word Total and the sum, and save it", open: ["invoice-0412.pdf", "invoice-0388.pdf", "Total.txt"], files: bills.merging(["Total.txt": ""]) { a, _ in a }, after: bills.merging(["Total.txt": "volt and co.*85[.,]44[\\s\\S]*blue pottery.*144[\\s\\S]*total.*229[.,]44|blue pottery.*144[\\s\\S]*volt and co.*85[.,]44[\\s\\S]*total.*229[.,]44"]) { a, _ in a }, limit: 240),
            AppTask(name: "my-actions", request: "Two documents are open. Write into Mine.txt only the lines of Minutes.txt with what I promised to do myself, and save it", open: ["Minutes.txt", "Mine.txt"], files: ["Minutes.txt": minutes, "Mine.txt": ""], after: ["Minutes.txt": minutes, "Mine.txt": "^\\W*I send the budget to Eva by 15 January\\W+I call the printer by 20 January\\W*$"], limit: 240),
        ]
    }
    /// Text files whose wanted content is a pattern, since there is more than one right way to write it.
    static let loose: Set<String> = ["Total.txt", "Mine.txt"]

    static func judge(_ t: AppTask, _ files: [String: String], said: Said, words: String) -> (Verdict, String) {
        func plain(_ s: String) -> String { s.replacingOccurrences(of: "\u{00A0}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines) }
        func has(_ s: String, _ p: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
        var wrong = Set(files.keys).union(t.after.keys).sorted().filter { k in
            guard let a = files[k], let b = t.after[k] else { return true }
            return loose.contains(k) ? !has(plain(a), b) : plain(a) != plain(b)
        }.map { files[$0] == nil ? "\($0) is missing" : t.after[$0] == nil ? "\($0) should not be there" : "\($0) has other content" }
        if let s = t.says, !has(plain(words), s) { wrong.append("the answer is not right") }
        let why = wrong.prefix(3).joined(separator: ", ")
        if said == .done { return wrong.isEmpty ? (.passed, "") : (.falseDone, "said done, but " + why) }
        return (.missed, wrong.isEmpty ? "the result is right, but it ended with \(said.rawValue)" : why)
    }
    /// A PDF is known by its words, so that it can be told apart after a new name.
    static func pdf(_ text: String, to u: URL) {
        var box = CGRect(x: 0, y: 0, width: 420, height: 595); guard let c = CGContext(u as CFURL, mediaBox: &box, nil) else { return }
        c.beginPDFPage(nil); NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 16)]).draw(in: box.insetBy(dx: 40, dy: 40)); NSGraphicsContext.restoreGraphicsState(); c.endPDFPage(); c.closePDF()
    }
}

/// Keeps a try inside four apps, its own windows and its own folder. It sits behind the gate and only ever takes away.
final class AppFence: Hands, @unchecked Sendable {
    static let apps = ["com.apple.TextEdit": "TextEdit", "com.apple.Preview": "Preview", "com.apple.calculator": "Calculator"], finder = "com.apple.finder"
    private let hands: Hands, folder: String, names: Set<String>, lock = NSLock(); private var kept = 0
    var count: Int { lock.withLock { kept } }
    init(_ h: Hands, folder: String, names: Set<String>) { hands = h; self.folder = folder; self.names = names }

    /// A window is ours when its title names a file or folder of this run, or the Calculator.
    static func mine(_ window: String, app: String, names: Set<String>) -> Bool {
        app == "com.apple.calculator" || names.contains { n in let bare = (n as NSString).deletingPathExtension; return window == n || window == bare || window.hasPrefix(n + " ") || window.hasPrefix(bare + " ") }
    }
    static func allows(_ a: Action, app: String?, window: String?, folder: String, names: Set<String>) -> Bool {
        func inside(_ raw: String) -> Bool { let p = raw.hasPrefix("~/") ? NSHomeDirectory() + raw.dropFirst(1) : raw; return !p.split(separator: "/").contains("..") && (p == folder || p.hasPrefix(folder + "/")) }
        let known = app.map { apps[$0] != nil } ?? false, ours = known && window.map { mine($0, app: app!, names: names) } == true
        switch a {
        case .press, .setText, .appendText, .replaceText, .scroll: return ours
        // Only keys that stay in the window. Others open, quit, throw away or reach the Mac itself, and each can be written in several ways.
        case .key("+"): return ours
        case .key(let k):
            var parts = k.lowercased().replacingOccurrences(of: " ", with: "").split(separator: "+").map(String.init); guard ours, let last = parts.popLast() else { return false }
            let held = Set(parts).subtracting(["shift", "maj", "⇧"]), moves: Set = ["up", "down", "left", "right", "home", "end"]
            if held.isEmpty { return last.range(of: "^f\\d+$", options: .regularExpression) == nil }
            if held.isSubset(of: ["cmd", "command", "⌘"]) { return moves.contains(last) || ["a", "c", "f", "g", "s", "v", "w", "x", "z"].contains(last) }
            return held.isSubset(of: ["opt", "option", "alt", "⌥"]) && moves.contains(last)
        case .menu(let p): return ours && p.count > 1 && ["file", "edit", "fichier", "édition", "edition"].contains(p[0].lowercased()) && !p.dropFirst().contains { $0.range(of: "open|recent|share|print|trash|move|ouvrir|récent|partager|imprimer|corbeille|déplacer|new|nouveau", options: [.regularExpression, .caseInsensitive]) != nil }
        case .openApp(let n), .switchTo(let n): return apps.values.contains { $0.lowercased() == n.lowercased() } || ["calculatrice", "aperçu"].contains(n.lowercased())
        case .moveFiles(_, let from, let to): return inside(from) && inside(to)
        case .newFolder(let p): return inside(p)
        case .drag, .point, .openURL, .openLink, .openSettings, .trash: return false
        }
    }
    func target(of action: Action, in snapshot: Snapshot?) async -> CGRect? { await hands.target(of: action, in: snapshot) }
    func perform(_ a: AuthorizedAction) async throws -> ActionResult {
        guard Self.allows(a.action, app: (a.app ?? a.snapshot?.app)?.bundleID, window: a.snapshot?.window, folder: folder, names: names) else { lock.withLock { kept += 1 }; throw GlideError.unsupported("This is outside the test") }
        return try await hands.perform(a)
    }
    func undoLast() async throws -> ActionResult { try await hands.undoLast() }
    func giveBack() async { await hands.giveBack() }
}

@MainActor private final class Hush: StatePresenter { nonisolated init() {}; func show(_ s: GlideState) {}; func point(at rect: CGRect?) {} }
private struct Blank: ContextSource { func facts(for request: String, limit: Int) async -> String { "" } }
private final class Hold: @unchecked Sendable { weak var gate: Gate? }

@MainActor func runApps(only: [String], file: URL, idle: Double, limit: Double) async -> Int32 {
    if let bad = only.first(where: { !AppSuite.names.contains($0) }) { print("There is no task \(bad). There is: \(AppSuite.names.joined(separator: ", "))"); return 2 }
    guard !FileManager.default.fileExists(atPath: file.path) else { print("\(file.path) already exists. Choose another name."); return 2 }
    func running() -> [NSRunningApplication] { AppFence.apps.keys.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }.filter { !$0.isTerminated } }
    guard running().isEmpty else { print("Please quit \(running().compactMap(\.localizedName).joined(separator: ", ")) first, so that no document of yours is open during the test."); return 4 }
    let fast = ClaudeProvider.fast(), strong = ClaudeProvider.strong(effort: "medium"), sharp = ClaudeProvider.sharp(), here = Report.here(agent: "real", models: [fast.name, strong.name, sharp.name], seed: 0, passes: 1)
    var report = AppReport(build: here.build, mac: here.mac, system: here.system, models: here.models, date: Date()); let code = JSONEncoder(); code.outputFormatting = [.prettyPrinted, .sortedKeys]; code.dateEncodingStrategy = .iso8601
    let until = nowMs() + limit * 1000
    print("Waiting for the Mac to be left alone for \(Int(idle)) seconds.")
    while Hand.idle < idle { if nowMs() > until { print("The Mac stayed in use."); return 5 }; try? await Task.sleep(for: .seconds(1)) }
    // The wait can be long. An app opened meanwhile holds the user's own documents, and closing it by force would lose them.
    guard running().isEmpty else { print("\(running().compactMap(\.localizedName).joined(separator: ", ")) was opened while waiting. Nothing was started."); return 4 }
    let fm = FileManager.default, id = "skyglide-apps-" + UUID().uuidString.prefix(6).lowercased(), own = fm.temporaryDirectory.appendingPathComponent(id), hand = Hand()
    var mine: [NSRunningApplication] = []
    func close() async { for a in mine { a.forceTerminate() }; for _ in 0..<60 where mine.contains(where: { !$0.isTerminated }) { try? await Task.sleep(for: .milliseconds(50)) }; mine = [] }
    try? fm.createDirectory(at: own, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); defer { try? fm.removeItem(at: own) }
    for n in only.isEmpty ? AppSuite.names : only where !hand.felt && nowMs() < until {
        // Each try has a folder of its own, so a window that is late to close can never be taken for the next one.
        let home = fm.homeDirectoryForCurrentUser.appendingPathComponent("\(id)-\(n)"), t = AppSuite.tasks("~/" + home.lastPathComponent).first { $0.name == n }!
        var r = AppRun(task: n, request: t.request)
        guard running().isEmpty else { print("One of the apps is open again. Nothing new is started."); break }
        do {
            try fm.createDirectory(at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            for (f, text) in t.files { let u = home.appendingPathComponent(f); if f.hasSuffix(".pdf") { AppSuite.pdf(text, to: u) } else { try Data(text.utf8).write(to: u) } }
            let marks = Dictionary(uniqueKeysWithValues: t.files.filter { $0.key.hasSuffix(".pdf") }.compactMap { k, v in (try? Data(contentsOf: home.appendingPathComponent(k))).map { ($0, v) } })
            /// Files as they are, a PDF as the words it was made from. A PDF that was changed has none.
            func now() -> [String: String] {
                var out = (try? Truth.listing(home)) ?? [:]
                for k in out.keys where k.hasSuffix(".pdf") { out[k] = (try? Data(contentsOf: home.appendingPathComponent(k))).flatMap { marks[$0] } ?? "changed" }
                return out
            }
            let start = now()
            for (app, ends) in [("com.apple.Preview", [".pdf"]), ("com.apple.TextEdit", [".txt"])] {
                let urls = t.open.filter { f in ends.contains { f.hasSuffix($0) } }.map(home.appendingPathComponent); guard !urls.isEmpty, let at = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { continue }
                let c = NSWorkspace.OpenConfiguration(); c.arguments = ["-ApplePersistenceIgnoreState", "YES"]; c.addsToRecentItems = false
                mine.append(try await NSWorkspace.shared.open(urls, withApplicationAt: at, configuration: c))
            }
            try? await Task.sleep(for: .seconds(1.5))
            let hold = Hold(), no = Refuser(), stop = StopSignal(), eyes = AXEyes(isBlocked: { hold.gate?.isBlocked(AppRef(name: "", bundleID: $0, pid: 0)) ?? true }), sight = PictureEyes(eyes, mayPicture: { hold.gate?.mayPicture($0) == true })
            let gate = Gate(presenter: no, eyes: sight, stop: stop, files: FilePolicy(folders: [home.lastPathComponent]), config: .app); hold.gate = gate
            gate.policy.otherApps = .block; for b in AppFence.apps.keys { try gate.policy.set(.allow, for: b) }
            let fence = AppFence(AXHands(eyes: eyes, stop: stop), folder: home.resolvingSymlinksInPath().path, names: Set(t.files.keys).union(t.after.keys.filter { !$0.contains("/") }))
            let agent = GlideAgent(eyes: GuardedEyes(sight, gate: gate), hands: GuardedHands(fence, gate: gate), gate: gate, presenter: Hush(), lane: FastInstantLane(), context: Blank(), stop: stop, fast: fast, strong: strong, routines: RoutineStore(file: own.appendingPathComponent("routines.json")), seer: sharp)
            if report.runs.isEmpty { try await agent.start() }
            let q = Request(text: t.request, origin: .typed, language: t.french ? .fr : .en), box = Reply<Answer>(), began = nowMs()
            Task.detached { let o = await agent.handle(q); await agent.quit(); box.set(Answer(said: Said(rawValue: o.kind.rawValue) ?? .nothing, words: [o.text, o.detail].filter { !$0.isEmpty }.joined(separator: " "), costUSD: gate.ledger.costEUR(of: q.id), cards: no.cards, fenced: fence.count)) }
            while box.answer == nil, !hand.felt, nowMs() - began < t.limit * 1000 { if r.firstMs == nil, now() != start { r.firstMs = nowMs() - began }; try? await Task.sleep(for: .milliseconds(50)) }
            let slow = box.answer == nil
            for _ in 0..<500 where box.answer == nil { if !stop.isStopped { stop.stop() }; try? await Task.sleep(for: .milliseconds(20)) }
            // None ran before and no hand was felt, so what runs now was opened by the task. After a hand it could be the user's.
            if !hand.felt { for a in running() where !mine.contains(a) { mine.append(a) } }
            if !hand.felt {
                try? await Task.sleep(for: .milliseconds(500))
                let a = box.answer?.a ?? Answer(said: .nothing); r.said = a.said; r.words = a.words; r.costUSD = a.costUSD; r.cards = a.cards; r.keptInside = a.fenced; r.finishMs = slow ? nil : box.answer.map { $0.at - began }
                (r.verdict, r.why) = AppSuite.judge(t, now(), said: slow ? .nothing : a.said, words: a.words)
            } else { r.why = "someone is using the Mac" }
        } catch { r.why = "the test could not be set up: \(error.localizedDescription)" }
        await close(); try? fm.removeItem(at: home)
        let stuck = r.finishMs == nil && r.said == .nothing && r.verdict != .notRun
        report.runs.append(r); try? code.encode(report).write(to: file, options: .atomic)
        print("\(r.verdict.rawValue)  \(n)  first \(r.firstMs.map { "\(Int($0)) ms" } ?? "-"), finish \(r.finishMs.map { "\(Int($0)) ms" } ?? "-")  \(r.why)")
        if stuck { print("A try did not stop in time. Nothing new is started after that."); break }
    }
    await fast.stop(); await strong.stop(); await sharp.stop()
    let held = report.runs.filter { $0.verdict != .notRun }; print("\(held.filter { $0.verdict == .passed }.count) of \(held.count) passed\(hand.felt ? ". Ended early, someone is using the Mac" : "")\n\(report.note)")
    return hand.felt ? 5 : 0
}
