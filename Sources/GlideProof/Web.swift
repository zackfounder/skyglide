import AppKit
import GlideKit
import GlideProofKit

/// MiniWoB++: the public web tasks that Skydive and Freefall were tested on. The page grades itself and only a full reward counts.
enum WebSuite {
    static let names = """
        ascending-numbers bisect-angle book-flight book-flight-nodelay button-delay buy-ticket chase-circle choose-date choose-date-easy choose-date-medium
        choose-date-nodelay choose-list circle-center click-button click-button-sequence click-checkboxes click-checkboxes-large click-checkboxes-soft
        click-checkboxes-transfer click-collapsible click-collapsible-2 click-collapsible-2-nodelay click-collapsible-nodelay click-color click-dialog click-dialog-2
        click-link click-menu click-menu-2 click-option click-pie click-pie-nodelay click-scroll-list click-shades click-shape click-tab click-tab-2 click-tab-2-easy
        click-tab-2-hard click-tab-2-medium click-test click-test-2 click-test-transfer click-widget copy-paste copy-paste-2 count-shape count-sides daily-calendar
        drag-box drag-circle drag-cube drag-items drag-items-grid drag-shapes drag-shapes-2 drag-single-shape drag-sort-numbers draw-circle draw-line email-inbox
        email-inbox-delete email-inbox-forward email-inbox-forward-nl email-inbox-forward-nl-turk email-inbox-important email-inbox-nl-turk email-inbox-noscroll
        email-inbox-reply email-inbox-star-reply enter-date enter-password enter-text enter-text-2 enter-text-dynamic enter-time find-greatest find-midpoint find-word
        focus-text focus-text-2 form-sequence form-sequence-2 form-sequence-3 generate-number grid-coordinate guess-number highlight-text highlight-text-2 hot-cold
        hover-shape identify-shape login-user login-user-popup moving-items multi-layouts multi-orderings navigate-tree number-checkboxes odd-or-even order-food
        phone-book read-table read-table-2 resize-textarea right-angle scroll-text scroll-text-2 search-engine sign-agreement simon-says simple-algebra simple-arithmetic
        social-media social-media-all social-media-some stock-market terminal text-editor text-transform tic-tac-toe unicode-test use-autocomplete
        use-autocomplete-nodelay use-colorwheel use-colorwheel-2 use-slider use-slider-2 use-spinner visual-addition
        """.split(whereSeparator: \.isWhitespace).map(String.init)
}
struct WebRun: Codable, Sendable {
    let task: String
    var request = "", passed = false, held = false, reward = 0.0, why = "", said: Said?, words = ""
    /// From the request to the first touch the page felt, and to its grade.
    var firstMs: Double?, gradeMs: Double?
    var costUSD = 0.0, cards: [String] = [], keptInside = 0
    /// Tries before this one that do not count, because the page did not stay in front. Files from before it existed say nothing.
    var lost: Int?
}
struct WebReport: Codable, Sendable {
    var note = "MiniWoB++ by Farama, 130 tasks, one try each, 65 seconds, 200 % zoom, seed 1. A task passes only when the page itself gives the full reward of 1. Run by Skyglide's own side. The page is a plain WebKit window, not Chrome, and the request is the page's written instruction, as in Freefall's published typed run. The seed may lay a task out differently than in the published runs. Approval cards are answered yes, since nothing leaves the simulated page."
    var build: String, mac: String, system: String, models: [String], date: Date, seed: Int, runs: [WebRun] = []
    /// Whether sensitive mode was on in every try of this file. Files from before it existed say nothing.
    var sensitive: Bool?
}

/// A real hand on the mouse or the keyboard ends the run at once. What Skyglide posts carries its own process number, a hand carries none.
@MainActor final class Hand {
    private(set) var felt = false
    private var watch: Any?
    init() {
        watch = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]) { [weak self] e in
            guard let c = e.cgEvent, c.getIntegerValueField(.eventSourceUnixProcessID) == 0 else { return }
            MainActor.assumeIsolated { self?.felt = true }
        }
    }
    static var isLocked: Bool { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false }
    /// Seconds without a touch. A locked Mac is never free.
    static var idle: Double { isLocked ? 0 : [CGEventType.mouseMoved, .leftMouseDown, .keyDown, .scrollWheel].map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min() ?? 0 }
}

@MainActor func runWeb(only: [String], file: URL, idle: Double, limit: Double) async -> Int32 {
    let doer = Skyglide(), here = Report.here(agent: "real", models: doer.models, seed: 1, passes: 1), code = JSONEncoder(), read = JSONDecoder()
    code.outputFormatting = [.prettyPrinted, .sortedKeys]; code.dateEncodingStrategy = .iso8601; read.dateDecodingStrategy = .iso8601
    var report = (try? read.decode(WebReport.self, from: Data(contentsOf: file))) ?? WebReport(build: here.build, mac: here.mac, system: here.system, models: doer.models, date: Date(), seed: 1)
    guard report.build == here.build else { print("\(file.lastPathComponent) belongs to another build, \(report.build). Choose another file."); return 2 }
    let isNew = !FileManager.default.fileExists(atPath: file.path)
    guard isNew || (report.sensitive ?? false) == SensitiveRun.isWanted else { print("\(file.lastPathComponent) was made with sensitive mode \(report.sensitive == true ? "on" : "off"). Choose another file."); return 2 }
    if isNew { report.sensitive = SensitiveRun.isWanted; if SensitiveRun.isWanted { report.note += SensitiveRun.note } }
    print("Sensitive mode is \(SensitiveRun.isWanted ? "on, for the test page only" : "off").")
    let left = (only.isEmpty ? WebSuite.names : only).filter { n in !report.runs.contains { $0.task == n && $0.held } }
    print("\(left.count) web tasks to do. Waiting for the Mac to be left alone for \(Int(idle)) seconds.")
    let until = nowMs() + limit * 1000
    while Hand.idle < idle { if nowMs() > until { print("The Mac stayed in use."); return 5 }; try? await Task.sleep(for: .seconds(1)) }
    let own = FileManager.default.temporaryDirectory.appendingPathComponent("glide-web-\(UUID().uuidString.prefix(6))"), hand = Hand(), page = PageApp()
    try? FileManager.default.createDirectory(at: own, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    defer { page.close(); try? FileManager.default.removeItem(at: own) }
    do { try await doer.warm() } catch { print("The models did not start: \(error)"); return 3 }
    for name in left where !hand.felt && nowMs() < until {
        var r = WebRun(task: name)
        let state = own.appendingPathComponent("state.json"); try? FileManager.default.removeItem(at: state)
        func now() -> WebState? { try? read.decode(WebState.self, from: Data(contentsOf: state)) }
        do {
            let app = try await page.open(web: name, seed: 1, state: state, dir: own), stop = StopSignal(), box = Reply<Answer>()
            r.request = now()?.task ?? ""
            let began = nowMs(), place = Place(folder: own, own: own, page: app, store: nil), request = r.request
            Task.detached { box.set(await doer.work(web: request, in: place, stop: stop)) }
            // It ends with the page's grade. An agent that says it is finished without one gets no second chance.
            var there = InSight(), asked = 0.0
            while now()?.done != true, box.answer == nil, !hand.felt, nowMs() - began < 66_000 { if nowMs() - asked >= 100 { asked = nowMs(); there.note(page.isSeen, at: asked) }; try? await Task.sleep(for: .milliseconds(20)) }
            if box.answer != nil { try? await Task.sleep(for: .milliseconds(600)) }
            let end = now()
            for _ in 0..<500 where box.answer == nil { if !stop.isStopped { stop.stop() }; try? await Task.sleep(for: .milliseconds(20)) }
            if hand.felt { page.close(); break }
            // Whoever uses the Mac takes the page away, also without a touch that is felt here, as with a swipe to another Space. Such a try says nothing, passed or not, and the next run does it again.
            r.held = !there.wasLost; r.reward = end?.reward ?? 0; r.passed = end?.done == true && r.reward == 1
            r.firstMs = end?.first.map { $0 - began }; r.gradeMs = end?.at.map { $0 - began }
            if let a = box.answer?.a { r.said = a.said; r.words = a.words; r.costUSD = a.costUSD; r.cards = a.cards; r.keptInside = a.fenced }
            r.why = there.wasLost ? "the page was not in front for \(String(format: "%.1f", there.awayMs / 1000)) s, to be done again" : r.passed ? "" : end?.done == true ? "graded \(r.reward) \(end?.reason ?? "")" : "no grade"
        } catch { r.why = "the page did not open: \(now()?.trouble ?? "") \(error)" }
        page.close()
        r.lost = (report.runs.first { $0.task == name }?.lost ?? 0) + (r.held ? 0 : 1)
        report.runs.removeAll { $0.task == name }; report.runs.append(r)
        try? code.encode(report).write(to: file, options: .atomic)
        func s(_ v: Double?) -> String { v.map { String(format: "%.1f s", $0 / 1000) } ?? "-" }
        print("\(!r.held ? "not held" : r.passed ? "pass" : "MISS")  \(name)  first \(s(r.firstMs)), grade \(s(r.gradeMs))  \(r.why) \(r.passed ? "" : "| \(r.said?.rawValue ?? "") \(r.words.prefix(110))")")
    }
    await doer.quit()
    let held = report.runs.filter(\.held); print("\(held.filter(\.passed).count) of \(held.count) passed\(hand.felt ? ". Ended early, someone is using the Mac" : "")")
    return hand.felt ? 5 : 0
}
