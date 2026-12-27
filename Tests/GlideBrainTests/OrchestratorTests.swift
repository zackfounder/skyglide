import XCTest
import GlideKit
@testable import GlideBrain

/// A made up program that speaks as Claude Code does, in folders made for the test. The real one is never started here.
final class OrchestratorTests: XCTestCase {
    static let program = """
    #!/usr/bin/env python3
    import json, sys, os, time, signal
    here = os.getcwd()
    open(os.path.join(here, "args.txt"), "a").write(json.dumps(sys.argv[1:]) + "\\n")
    def out(o): sys.stdout.write(json.dumps(o) + "\\n"); sys.stdout.flush()
    def done(t, ok=True): out({"type": "result", "subtype": "success" if ok else "error_during_execution", "is_error": not ok, "result": t, "total_cost_usd": 0.01})
    def said(t): out({"type": "assistant", "parent_tool_use_id": None, "message": {"content": [{"type": "text", "text": t}]}})
    def use(id, tool, i): out({"type": "control_request", "request_id": id, "request": {"subtype": "can_use_tool", "tool_name": tool, "input": i}})
    for line in sys.stdin:
        o = json.loads(line)
        open(os.path.join(here, "in.txt"), "a").write(line)
        if o["type"] == "control_request":
            out({"type": "control_response", "response": {"subtype": "success", "request_id": o["request_id"], "response": {}}})
            out({"type": "system", "subtype": "init", "permissionMode": "bypassPermissions" if os.path.exists("loose") else "default"})
        elif o["type"] == "user":
            t = o["message"]["content"]
            if "stubborn" in t: signal.signal(signal.SIGTERM, signal.SIG_IGN); open("pid.txt", "w").write(str(os.getpid())); time.sleep(60)
            elif "slowly" in t: said("Working"); time.sleep(60)
            elif "crash" in t: sys.exit(3)
            elif "fail" in t: done("No credit", False)
            elif "colour" in t: use("q1", "AskUserQuestion", {"questions": [{"question": "Which colour?", "header": "C", "multiSelect": False, "options": [{"label": "Red", "description": "warm"}, {"label": "Blue", "description": "cold"}]}]})
            elif "branches" in t: use("q2", "AskUserQuestion", {"questions": [{"question": "Which branches should I delete?", "header": "B", "multiSelect": False, "options": [{"label": "All", "description": ""}, {"label": "None", "description": ""}]}]})
            elif "database" in t: use("q3", "AskUserQuestion", {"questions": [{"question": "Which database?", "header": "D", "multiSelect": False, "options": [{"label": "Postgres", "description": ""}, {"label": "SQLite", "description": ""}]}, {"question": "Go on?", "header": "G", "multiSelect": False, "options": [{"label": "Yes", "description": ""}, {"label": "No", "description": ""}]}]})
            elif "touch" in t: use("p1", "Bash", {"command": "touch made.txt", "description": "Makes a file"})
            else: said("Looking"); done("Finished: " + t)
        elif o["type"] == "control_response":
            r = o["response"]["response"]
            if o["response"]["request_id"] == "p1":
                if r["behavior"] == "allow": open("made.txt", "w").close()
                done("Permission: " + r["behavior"])
            else: done("Answer: " + json.dumps(r["updatedInput"]["answers"]))
    """
    final class News: @unchecked Sendable { let lock = NSLock(); private var all: [AgentOutcome] = []; func add(_ o: AgentOutcome) { lock.withLock { all.append(o) } }; var list: [AgentOutcome] { lock.withLock { all } } }
    final class Flag: @unchecked Sendable { let lock = NSLock(); private var v = false; var on: Bool { get { lock.withLock { v } } set { lock.withLock { v = newValue } } } }
    /// Stands for a card that is still open.
    final class Slow: ApprovalPresenter, @unchecked Sendable { let lock = NSLock(); private var n = 0; var asked: Int { lock.withLock { n } }; func ask(_ c: ApprovalCard) async -> Bool { lock.withLock { n += 1 }; try? await Task.sleep(for: .milliseconds(500)); return true } }

    /// The pill: the newest state, told to the orchestrator as the app does it.
    final class Pill: @unchecked Sendable {
        weak var o: Orchestrator?; let lock = NSLock(); private var all: [GlideState] = []; var now: GlideState { lock.withLock { all.last ?? .hidden } }; var count: Int { lock.withLock { all.count } }
        @MainActor func show(_ s: GlideState) { o?.covered(by: s); lock.withLock { all.append(s) } }; @MainActor func point(at rect: CGRect?) {}
        var question: String? { if case .needsHelp(let t, _, _) = now { return t }; return nil }
        var detail: String { if case .needsHelp(_, let d, _) = now { return d }; return "" }
    }
    var pill: Pill!
    var home: URL!, stop: StopSignal!, news: News!, asker: Asker!, orchestrator: Orchestrator!
    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("orch-\(UUID().uuidString)").resolvingSymlinksInPath()
        for f in ["Projects/shop", "Projects/paper-kites", "Projects/blue-heron", "code/old-shop-site", "Library/thing", "Documents/diary"] { try FileManager.default.createDirectory(at: home.appendingPathComponent(f), withIntermediateDirectories: true) }
        pill = Pill(); stop = StopSignal(); news = News(); asker = Asker(); orchestrator = try make(asker)
    }
    override func tearDown() { orchestrator.stopAll(); try? FileManager.default.removeItem(at: home) }
    func make(_ a: ApprovalPresenter, trusted: Bool = true) throws -> Orchestrator {
        let p = home.appendingPathComponent("claude"); try Self.program.write(to: p, atomically: true, encoding: .utf8); chmod(p.path, 0o755)
        let o = Orchestrator(presenter: pill, asker: a, gate: nil, stop: stop, access: ClaudeAccess(ownKey: false), program: p.path, trusted: { _ in trusted }, folders: CodeFolders(home: home), secret: { $0.contains("sk_") || $0.contains("Hunter2x9") }), n = news!, pill = pill!
        o.pause = 0.02; pill.o = o; o.news = { o, _ in pill.show(Orchestrator.state(o)); n.add(o) }; return o
    }
    func ask(_ t: String, _ origin: Origin = .typed, handsFree: Bool = false, named: Bool = false, _ l: Language = .en) async -> AgentOutcome? { await ask(t, on: orchestrator.question(under: pill.now), origin, handsFree: handsFree, named: named, l) }
    func ask(_ t: String, on id: String?, _ origin: Origin = .typed, handsFree: Bool = false, named: Bool = false, _ l: Language = .en) async -> AgentOutcome? { var r = Request(text: t, origin: origin, language: l); r.handsFree = handsFree; return await orchestrator.answer(r, on: id, named: named) }
    func press(_ t: String, on id: String) async -> AgentOutcome { await orchestrator.pressed(Request(text: t, origin: .typed, language: .en), on: id) }
    /// What reached the made up Claude Code as answers.
    var told: String { file("Projects/shop/in.txt").split(separator: "\n").filter { $0.contains("\"answers\"") }.joined(separator: "\n") }
    func file(_ f: String) -> String { (try? String(contentsOf: home.appendingPathComponent(f), encoding: .utf8)) ?? "" }
    func wait(_ what: String, _ f: @escaping () -> Bool) async { for _ in 0..<400 { if f() { return }; try? await Task.sleep(for: .milliseconds(20)) }; XCTFail("never: \(what)") }

    // MARK: Words
    func testWhatStartsASession() {
        func one(_ s: String) -> CodeAsk.Job? { if case .start(let j)? = CodeWords.parse(s, running: false, asking: false), j.count == 1 { return j[0] }; return nil }
        for (s, task, folder) in [
            ("ask Claude Code to fix the login bug in my shop project, and tell me when it is done", "fix the login bug in my shop project", "shop"),
            ("Can you ask Claude Code to add a dark mode in my shop folder?", "add a dark mode in my shop folder?", "shop"),
            ("start Claude Code in my shop folder and ask it to fix the login", "fix the login", "my shop folder"),
            ("have Claude Code write the tests in ~/Projects/shop", "write the tests in ~/Projects/shop", "~/Projects/shop"),
            ("demande à Claude Code de corriger la connexion dans le projet shop et dis-moi quand c'est fini", "corriger la connexion dans le projet shop", "shop"),
            ("ask Claude to fix the login bug in my project", "fix the login bug in my project", "")] {
            let j = one(s); XCTAssertEqual(j?.task, task, s); XCTAssertEqual(j?.folder, folder, s)
        }
        if case .start(let j)? = CodeWords.parse("ask Claude Code to fix the login in my shop project, and another one to write the docs in my blue-heron project", running: false, asking: false) { XCTAssertEqual(j.count, 2); XCTAssertEqual(j.last?.folder, "blue-heron") } else { XCTFail() }
        for s in ["do what Claude just said", "ask Claude to write a poem", "open Claude Code", "what is Claude Code", "don't ask Claude Code to fix it", "tell Claude it is done", "fix the login bug", "how do I install Claude Code"] { XCTAssertNil(CodeWords.parse(s, running: false, asking: false), s) }
    }
    func testWordsForASessionThatRuns() {
        func p(_ s: String, asking: Bool = false) -> CodeAsk? { CodeWords.parse(s, running: true, asking: asking, names: ["shop, login"]) }
        XCTAssertEqual(p("stop all Claude Code sessions"), .stop(all: true)); XCTAssertEqual(p("stop the login session"), .stop(all: false)); XCTAssertEqual(p("arrête Claude Code"), .stop(all: false))
        XCTAssertEqual(p("how is Claude Code doing"), .status); XCTAssertEqual(p("où en est Claude Code"), .status)
        XCTAssertEqual(p("tell Claude Code to use Postgres"), .say("use Postgres")); XCTAssertEqual(p("tell Claude to use Postgres", asking: true), .say("use Postgres")); XCTAssertNil(p("tell Claude to use Postgres"))
        XCTAssertNil(p("stop the music")); XCTAssertNil(p("tell Claude it is done")); XCTAssertNil(p("open Notes"))
    }
    func testAChoiceIsOnlyTakenWhenCertain() {
        let o = ["Red", "Blue"]; XCTAssertEqual(CodeWords.choice("blue", o), 1); XCTAssertEqual(CodeWords.choice("the first one", o), 0); XCTAssertEqual(CodeWords.choice("option 2", o), 1)
        for (s, i) in [("Blue please", 1), ("go with blue", 1), ("yes, red", 0), ("prends le deuxième", 1), ("option two", 1)] { XCTAssertEqual(CodeWords.choice(s, o), i, s) }
        XCTAssertNil(CodeWords.choice("search for Postgres", ["Postgres", "SQLite"])); XCTAssertNil(CodeWords.choice("yes no", ["Yes", "No"])); XCTAssertNil(CodeWords.choice("the third one", o))
        for s in ["not blue", "red or blue", "open Notes", "", "blue is nice", "I hate blue", "blue whales", "find blue"] { XCTAssertNil(CodeWords.choice(s, o), s) }
    }
    func testFolders() {
        let f = CodeFolders(home: home); func at(_ p: String) -> CodeFolders.Found { .one(home.appendingPathComponent(p)) }
        func path(_ x: CodeFolders.Found) -> String? { if case .one(let u) = x { return u.resolvingSymlinksInPath().path }; return nil }
        XCTAssertEqual(path(f.find("paper kites", said: "")), home.path + "/Projects/paper-kites"); XCTAssertEqual(path(f.find(nil, said: "fix the login in blue-heron")), home.path + "/Projects/blue-heron"); XCTAssertEqual(path(f.find("~/Projects/shop", said: "")), home.path + "/Projects/shop")
        for never in ["~", "~/Library/thing", "/", "/System", "/Users"] { XCTAssertEqual(f.find(never, said: ""), .never, never) }
        if case .none = f.find("nothing", said: "") {} else { XCTFail() }; if case .none = f.find("", said: "in my project") {} else { XCTFail() }
        if case .several = f.find("site", said: "") {} else { XCTFail("a part of a name is asked about, never taken") }
    }

    // MARK: At work
    func testStartsInTheFolderWithNormalPermissionsAndReports() async throws {
        let o = await ask("ask Claude Code to fix the login bug in my shop project, and tell me when it is done"); XCTAssertEqual(o?.kind, .done, o?.text ?? "")
        await wait("news") { !self.news.list.isEmpty }; XCTAssertEqual(news.list[0].kind, .done); XCTAssertTrue(news.list[0].detail.contains("fix the login bug"), news.list[0].detail)
        let args = file("Projects/shop/args.txt"); XCTAssertTrue(args.contains("\"--permission-mode\", \"default\"")); for bad in ["dangerously", "bypass", "acceptEdits", "allowedTools", "dontAsk"] { XCTAssertFalse(args.contains(bad), bad) }
        XCTAssertFalse(file("Projects/shop/in.txt").contains("tell me when"), "that part is for Skyglide"); XCTAssertEqual(orchestrator.latest?.text.contains("Finished"), true)
        let more = await ask("tell Claude Code to add a test"); XCTAssertEqual(more?.kind, .done); await wait("second result") { self.news.list.count == 2 }
    }
    func testAPermissionIsOnlyTheUsersYesAndOnlyOnce() async throws {
        _ = await ask("ask Claude Code to touch a file in my shop project"); await wait("refused") { !self.news.list.isEmpty }
        XCTAssertEqual(asker.cards.count, 1); XCTAssertTrue(asker.cards[0].rows.contains { $0.value == "touch made.txt" }); XCTAssertEqual(asker.cards[0].confirm, "Allow once"); XCTAssertTrue(news.list[0].detail.contains("deny")); XCTAssertFalse(FileManager.default.fileExists(atPath: home.path + "/Projects/shop/made.txt"))
        asker.yes = true; _ = await ask("tell Claude Code to touch it again"); await wait("allowed") { self.news.list.count == 2 }
        XCTAssertEqual(asker.cards.count, 2, "asked again for the next one"); XCTAssertTrue(FileManager.default.fileExists(atPath: home.path + "/Projects/shop/made.txt")); XCTAssertFalse(file("Projects/shop/in.txt").contains("updatedPermissions"))
    }
    func testAStopWhileTheCardIsOpenAllowsNothing() async throws {
        let slow = Slow(); orchestrator = try make(slow); _ = await ask("ask Claude Code to touch a file in my shop project"); await wait("card") { slow.asked == 1 }
        stop.stop(); try await Task.sleep(for: .milliseconds(900)); XCTAssertFalse(FileManager.default.fileExists(atPath: home.path + "/Projects/shop/made.txt")); XCTAssertEqual(orchestrator.count, 0)
    }
    func testAQuestionIsPassedOnAndAnswered() async throws {
        _ = await ask("ask Claude Code to choose a colour in my shop project"); await wait("question") { !self.news.list.isEmpty }
        XCTAssertEqual(news.list[0].text, "Which colour?"); XCTAssertEqual(news.list[0].options, ["Red", "Blue"]); let other = await ask("open Notes"); XCTAssertNil(other, "anything else goes its usual way")
        let a = await ask("Blue"); XCTAssertEqual(a?.kind, .done); await wait("result") { self.news.list.count == 2 }; XCTAssertTrue(news.list[1].detail.contains("Blue"), news.list[1].detail)
    }
    // MARK: Attacks on its questions
    private func asked(_ what: String) async -> String {
        let n = news.list.count; _ = await ask("ask Claude Code to \(what) in my shop project"); await wait("question") { self.news.list.count > n }
        return orchestrator.question(under: pill.now) ?? ""
    }
    func testWordsOfTheRequestNeverAnswerByThemselves() async throws {
        _ = await asked("use the blue colour"); XCTAssertEqual(news.list.first?.text, "Which colour?"); try await Task.sleep(for: .milliseconds(200)); XCTAssertEqual(told, "")
        orchestrator.stopAll(); pill = Pill(); orchestrator = try make(asker); try? FileManager.default.removeItem(at: home.appendingPathComponent("Projects/shop/in.txt"))
        _ = await asked("fix all the tests and clean the branches"); XCTAssertEqual(pill.question, "Which branches should I delete?"); XCTAssertEqual(told, "")
    }
    func testAYesForAnotherQuestionNeverReachesTheSession() async throws {
        // Claude Code asks while the user is busy with a question of Skyglide itself, which has the same answers.
        let f = Flag(); f.on = true; orchestrator.busy = { f.on }; await pill.show(.needsHelp(title: "Shall I use Blue?", detail: "", options: ["Red", "Blue", "Yes"]))
        _ = await orchestrator.answer(Request(text: "ask Claude Code to choose a colour in my shop project", origin: .typed, language: .en), on: nil, named: false); await pill.show(.needsHelp(title: "Shall I use Blue?", detail: "", options: ["Red", "Blue", "Yes"]))
        await wait("asked") { self.file("Projects/shop/in.txt").contains("colour") }; try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(orchestrator.question(under: pill.now), "a button there belongs to Skyglide")
        for t in ["Blue", "yes", "the first one", "red please"] { let a = await ask(t); XCTAssertNil(a, t) }
        XCTAssertEqual(told, ""); XCTAssertEqual(news.list, [])
        // Not on the screen: "tell Claude Code ..." shows the question first.
        let shown = await ask("tell Claude Code to use blue"); XCTAssertEqual(shown?.text, "Which colour?"); XCTAssertEqual(told, ""); let now = await ask("tell Claude Code to use blue"); XCTAssertEqual(now?.kind, .done); await wait("told") { self.told.contains("Blue") || self.told.contains("blue") }
    }
    func testAStateThatOnlyLooksTheSameIsNotTheQuestion() async throws {
        let id = await asked("choose a colour"); XCTAssertNotEqual(id, ""); await pill.show(pill.now)      // the very same picture, shown by somebody else
        XCTAssertNil(orchestrator.question(under: pill.now)); let a = await ask("Blue"); XCTAssertNil(a); XCTAssertEqual(told, "")
    }
    func testEveryAnswerBelongsToOneQuestionOnly() async throws {
        let first = await asked("pick a database"); XCTAssertEqual(pill.question, "Which database?")
        let search = await ask("search for Postgres"); XCTAssertNil(search, "a request with the word in it is a request"); XCTAssertEqual(told, "")
        let a = await ask("Postgres please"); XCTAssertEqual(a?.text, "Go on?"); let second = orchestrator.question(under: pill.now); XCTAssertNotEqual(first, second)
        // A second press on the old button, and an old answer, do not fall through to the next question.
        let old = await press("Postgres", on: first); XCTAssertEqual(old.text, "That question is over"); let late = await ask("SQLite", on: first); XCTAssertEqual(late?.text, "That question is over"); XCTAssertEqual(told, "")
        let foreign = await press("Yes", on: first); XCTAssertEqual(foreign.kind, .needsHelp); XCTAssertEqual(told, "")
        let yes = await press("Yes", on: try XCTUnwrap(second)); XCTAssertEqual(yes.kind, .done); await wait("told") { self.told.contains("Postgres") }; let compact = told.replacingOccurrences(of: " ", with: ""); XCTAssertTrue(compact.contains("\"Whichdatabase?\":\"Postgres\""), compact); XCTAssertTrue(compact.contains("\"Goon?\":\"Yes\""), compact)
    }
    func testAButtonNeverBecomesARequest() async throws {
        let id = await asked("choose a colour"); let wrong = await press("Delete all my files", on: id); XCTAssertEqual(wrong.text, "That question is over"); XCTAssertEqual(told, "")
        orchestrator.stopAll(); let gone = await press("Blue", on: id); XCTAssertEqual(gone.text, "That question is over"); let unknown = await press("Blue", on: "x"); XCTAssertEqual(unknown.text, "That question is over"); let said = await ask("blue", on: id); XCTAssertEqual(said?.text, "That question is over"); XCTAssertEqual(told, "")
    }
    func testTwoSessionsWithTheSameAnswersAreKeptApart() async throws {
        let one = await asked("choose a colour"); let n = news.list.count
        _ = await ask("ask a new Claude Code session to choose a colour in my blue-heron project"); await wait("second") { self.news.list.count > n }
        await wait("the other question") { self.pill.detail.contains("blue-heron") }; let two = try XCTUnwrap(orchestrator.question(under: pill.now)); XCTAssertNotEqual(one, two)
        _ = await press("Red", on: two); await wait("told") { self.file("Projects/blue-heron/in.txt").contains("\"answers\"") }; XCTAssertEqual(told, "", "the first still waits")
        _ = await press("Blue", on: one); await wait("told") { self.told.contains("Blue") }
    }
    func testACoveredQuestionComesBack() async throws {
        let id = await asked("choose a colour"); await pill.show(.done("Opened Notes.", canUndo: false, costUSD: 0)); XCTAssertNil(orchestrator.question(under: pill.now))
        await wait("again") { self.orchestrator.question(under: self.pill.now) == id }; _ = await ask("blue"); await wait("told") { self.told.contains("Blue") }; let n = pill.count; try await Task.sleep(for: .milliseconds(500)); XCTAssertLessThanOrEqual(pill.count, n + 1, "once answered it stays away")
        await wait("finished") { self.orchestrator.latest != nil && self.news.list.last?.kind == .done }
        let s = await asked("choose another colour"); XCTAssertNotEqual(s, id); await pill.show(.done("x", canUndo: false, costUSD: 0)); let how = await ask("how is Claude Code doing"); XCTAssertEqual(how?.text, "Which colour?")
    }
    func testAVoiceInTheRoomCannotAnswerOrInstruct() async throws {
        _ = await asked("choose a colour")
        for t in ["Blue", "yes", "the first one", "tell Claude Code to use red"] { let a = await ask(t, .voice, handsFree: true); XCTAssertEqual(a?.kind, .needsHelp, t); XCTAssertEqual(a?.options, ["Red", "Blue"], "the question stays: \(t)") }
        XCTAssertEqual(told, ""); XCTAssertEqual(asker.cards.count, 0, "no card")
        let named = await ask("Blue", .voice, handsFree: true, named: true); XCTAssertEqual(named?.kind, .done); await wait("told") { self.told.contains("Blue") }; await wait("done") { self.orchestrator.latest != nil }
        let before = file("Projects/shop/in.txt"), no = await ask("tell Claude Code to remove everything", .voice, handsFree: true); XCTAssertEqual(no?.kind, .needsHelp); try await Task.sleep(for: .milliseconds(150)); XCTAssertEqual(file("Projects/shop/in.txt"), before)
        let yes = await ask("tell Claude Code to add a test", .voice, handsFree: true, named: true); XCTAssertEqual(yes?.kind, .done); await wait("said") { self.file("Projects/shop/in.txt").contains("add a test") }; XCTAssertEqual(asker.cards.count, 0)
    }
    func testAGraveAnswerNeedsTheKeyAClickOrTyping() async throws {
        let id = await asked("clean the branches")
        for t in ["all", "the first one", "tell Claude Code to delete all of them"] { let a = await ask(t, .voice, handsFree: true, named: true); XCTAssertEqual(a?.kind, .needsHelp, t); XCTAssertEqual(a?.options, ["All", "None"]) }
        XCTAssertEqual(told, ""); XCTAssertTrue(pill.detail.contains("hold the talk key"), pill.detail); XCTAssertEqual(orchestrator.question(under: pill.now), id)
        let key = await ask("none", .voice); XCTAssertEqual(key?.kind, .done); await wait("told") { self.told.contains("None") }
        func q(_ t: String, _ o: [String], _ d: [String] = []) -> Bool { CodeWords.isGrave(.init(question: t, options: o, details: d, several: false)) }
        for (t, o) in [("Which branches should I delete?", ["All", "None"]), ("What next?", ["Publish to npm", "Wait"]), ("What next?", ["Deploying to production", "Stop"]), ("Send the emails now?", ["Yes", "No"]), ("Buy the domain?", ["Yes", "No"]), ("Et ensuite ?", ["Supprimer la table", "Rien"]), ("On continue ?", ["Pousser sur main", "Attendre"]), ("Go on?", ["Force push", "Wait"]), ("On publie ?", ["Oui", "Non"])] { XCTAssertTrue(q(t, o), t + o[0]) }
        XCTAssertTrue(q("Go on?", ["Yes", "No"], ["Drops the table", ""])); for (t, o) in [("Which colour?", ["Red", "Blue"]), ("Which database?", ["Postgres", "SQLite"]), ("Quel style ?", ["Sombre", "Clair"])] { XCTAssertFalse(q(t, o), t) }
    }
    func testARoomCannotChooseTheFolderOfATypedRequest() async throws {
        let o = await ask("ask Claude Code to fix the login bug in my project"); XCTAssertEqual(o?.kind, .needsHelp)
        let room = await ask("paper-kites", .voice, handsFree: true); XCTAssertEqual(room?.kind, .needsHelp); XCTAssertEqual(orchestrator.count, 0)
        let named = await ask("paper-kites", .voice, handsFree: true, named: true); XCTAssertEqual(named?.kind, .needsHelp); XCTAssertEqual(asker.cards.count, 1, "a start without the key keeps its card"); XCTAssertEqual(orchestrator.count, 0)
    }
    func testNoPasswordIsHandedOnOrKept() async throws {
        for t in ["Ask Claude Code in my shop project to use the database password Hunter2x9", "ask Claude Code to fix the login in my project with Hunter2x9"] { let a = await ask(t); XCTAssertEqual(a?.text, "I don’t give that to Claude Code", t); XCTAssertFalse("\(pill.now)".contains("Hunter2x9")) }
        XCTAssertEqual(orchestrator.count, 0); XCTAssertEqual(file("Projects/shop/args.txt"), ""); let folder = await ask("in the shop folder"); XCTAssertNil(folder, "nothing of it waits")
        _ = await ask("ask Claude Code to slowly fix the login in my shop project"); let say = await ask("Tell Claude Code to use Hunter2x9 as the password"); XCTAssertEqual(say?.text, "I don’t pass that on"); try await Task.sleep(for: .milliseconds(150)); XCTAssertFalse(file("Projects/shop/in.txt").contains("Hunter2x9"))
        var seen = ""; dump(orchestrator!, to: &seen, maxDepth: 8); XCTAssertFalse(seen.contains("Hunter2x9"))
        orchestrator.stopAll(); _ = await asked("choose a colour"); let free = await ask("tell Claude Code to use Hunter2x9"); XCTAssertEqual(free?.kind, .needsHelp); XCTAssertEqual(told, "")
    }
    func testNothingStartsInPrivateMode() async throws {
        let f = Flag(); orchestrator.isPrivate = { f.on }; _ = await ask("ask Claude Code to fix the login bug in my project"); f.on = true
        let folder = await ask("shop"); XCTAssertEqual(folder?.text, "I don’t start Claude Code in private mode"); let new = await ask("ask Claude Code to fix the login bug in my shop project"); XCTAssertEqual(new?.text, "I don’t start Claude Code in private mode")
        XCTAssertEqual(orchestrator.count, 0); XCTAssertEqual(file("Projects/shop/args.txt"), ""); f.on = false; let ok = await ask("ask Claude Code to fix the login bug in my shop project"); XCTAssertEqual(ok?.kind, .done)
    }
    func testWhichSessionToStopIsAlsoTiedToItsQuestion() async throws {
        _ = await ask("ask Claude Code to slowly fix the login in my shop project, and another one to slowly write docs in my blue-heron project")
        let q = await ask("stop the session"); let id = try XCTUnwrap(orchestrator.question(under: pill.now)), one = try XCTUnwrap(q?.options.first); let a = await press(one, on: id); XCTAssertEqual(a.kind, .done); XCTAssertEqual(orchestrator.count, 1)
        let again = await press(one, on: id); XCTAssertEqual(again.text, "That question is over"); XCTAssertEqual(orchestrator.count, 1)
    }

    // MARK: Ordinary sentences
    static let ordinary = [
        "cancel my gym session tomorrow", "how long is my training session", "when is my next therapy session", "stop the recording session at noon", "cancel the session with my coach", "end my session on the bank website", "close the session tab in Safari", "book a session with the dentist", "where is the session on AI at the conference", "which sessions are open for registration",
        "what is a photo session", "show me the sessions of the conference", "how was your session yesterday", "is the training session cancelled", "are there any yoga sessions tonight", "cancel my appointment with the insurance agent", "what does a travel agent do", "write to the agent that I will be late", "how do I become an estate agent", "close the agent folder on my desktop",
        "tell my sister one thing: I am late", "ask John one question about the trip", "tell the session chair to wait for me", "message the group that the session starts at five", "stop the music", "cancel the meeting at three", "end the call", "quit Safari", "close all windows", "kill the lights in the living room",
        "open Notes", "open the README in my shop project", "look for the Spotify app", "open my project", "show me the photos from the beach", "what is in my downloads folder", "search for Postgres", "search for the colour blue on Google", "play the blue album", "paint the first one red",
        "open the Red Cross website", "what is the first one on the list", "write an email about the shop", "rename the shop folder to store", "delete the shop folder", "copy the text in the notes app", "what is Claude Code", "how do I install Claude Code", "open Claude Code in the browser", "cancel my Claude Code subscription",
        "ask Claude to write a poem", "open Claude", "how much does Claude cost", "is Claude down today", "set a timer for five minutes", "what time is it", "turn on dark mode", "read this page to me", "translate this into French", "remind me to call the shop",
        "annule ma séance de sport demain", "annule ma session de yoga demain", "combien de temps dure ma session de formation", "quand est la prochaine session du parlement", "ferme la session de l'ordinateur", "ouvre une session privée dans Safari", "arrête la musique", "arrête la session d'enregistrement à midi", "où est la session sur l'IA", "comment se passe une session de coaching",
        "montre-moi les sessions du festival", "dis à ma sœur que la session commence à cinq heures", "écris à l'agent immobilier que je serai en retard", "termine le dessin de la maison", "ouvre le README dans mon projet shop", "cherche l'application Spotify", "ouvre mon projet", "cherche la couleur bleue", "mets un minuteur de cinq minutes", "quel temps fait-il à Paris",
        "supprime le dossier shop", "ouvre Claude Code dans le navigateur", "annule mon abonnement Claude Code", "écris un message à Paul", "ferme toutes les fenêtres", "traduis cette page en anglais", "lis-moi cette page", "qu'est-ce qu'un agent de voyage", "réserve une session chez le dentiste", "demande à Claude d'écrire un poème"]
    func testOrdinarySentencesAreNeverCaught() async throws {
        XCTAssertGreaterThanOrEqual(Set(Self.ordinary).count, 90); var caught: [String] = [], tried = 0
        func all(_ when: String) async { for t in Self.ordinary { let id = orchestrator.question(under: pill.now), n = orchestrator.count; tried += 1; if let o = await ask(t, on: id, t.contains("é") ? .voice : .typed) { caught.append("\(when): \(t) -> \(o.text)") }; if orchestrator.count != n { caught.append("\(when): \(t) ended or started one") } } }
        await all("nothing")
        _ = await ask("ask Claude Code to slowly fix the login in my shop project"); await all("working"); XCTAssertEqual(orchestrator.count, 1); orchestrator.stopAll()
        let id = await asked("choose a colour"); await all("asking"); XCTAssertEqual(told, ""); XCTAssertEqual(orchestrator.question(under: pill.now), id); orchestrator.stopAll()
        _ = await ask("ask Claude Code to fix the login bug in my project"); XCTAssertNotNil(orchestrator.question(under: pill.now)); await all("folder"); XCTAssertEqual(orchestrator.count, 0)
        print("ORDINARY \(Self.ordinary.count) sentences, \(tried) tries, caught \(caught.count)"); XCTAssertEqual(caught, [])
    }
    func testWhatIsMeantForASessionStillArrives() {
        func p(_ s: String, asking: Bool = false) -> CodeAsk? { CodeWords.parse(s, running: true, asking: asking, names: ["shop, login", "blue-heron, docs"]) }
        for s in ["stop the session", "please stop the session now", "stop Claude Code", "cancel the Claude Code session", "end the login session", "stop the agent", "stop Claude Code in the shop project", "arrête la session", "arrête Claude Code s'il te plaît", "termine la session Claude Code", "can you stop the coding session"] { XCTAssertEqual(p(s), .stop(all: false), s) }
        for s in ["stop all sessions", "stop the sessions", "kill all the agents", "arrête toutes les sessions", "stop all Claude Code sessions"] { XCTAssertEqual(p(s), .stop(all: true), s) }
        for s in ["how is Claude Code doing", "how is the login session going", "is Claude Code done", "is Claude Code finished yet?", "what is Claude Code doing", "what's the status of Claude Code", "where is Claude Code at", "which sessions are running", "show me the Claude Code sessions", "is the session still running", "où en est Claude Code", "où en est la session", "que fait Claude Code", "comment avance Claude Code", "est-ce que Claude Code a fini"] { XCTAssertEqual(p(s), .status, s) }
        for (s, t) in [("tell Claude Code to use Postgres", "use Postgres"), ("tell the session to use Postgres", "use Postgres"), ("tell the login session to add a test", "add a test"), ("tell the login one to add a test", "add a test"), ("dis à Claude Code d'ajouter un test", "ajouter un test")] { XCTAssertEqual(p(s), .say(t), s) }
        XCTAssertNil(p("ask Claude to use Postgres", asking: true))
    }
    func testOnlyAChoiceOrTheNameOfAFolderAnswersTheFolderQuestion() async throws {
        for t in ["shop", "the shop folder", "in the shop project", "in my shop folder please", "~/Projects/shop", "dans le dossier shop", "le projet shop"] {
            _ = await ask("ask Claude Code to slowly fix the login in my project"); let a = await ask(t); XCTAssertEqual(a?.kind, .done, t); XCTAssertEqual(orchestrator.count, 1, t); orchestrator.stopAll()
        }
        _ = await ask("ask Claude Code to slowly fix the login in my project"); let b = await ask("in the kitchen folder"); XCTAssertEqual(b?.kind, .needsHelp); XCTAssertTrue(b?.text.contains("kitchen") == true); await pill.show(.done("something else", canUndo: false, costUSD: 0)); let c = await ask("shop"); XCTAssertNil(c, "the question is not there any more")
    }
    func testSeveralSideBySideAndEachCanBeStopped() async throws {
        let o = await ask("ask Claude Code to slowly fix the login in my shop project, and another one to slowly write docs in my blue-heron project"); XCTAssertEqual(o?.kind, .done, o?.text ?? ""); XCTAssertEqual(orchestrator.count, 2)
        let which = await ask("stop the session"); XCTAssertEqual(which?.kind, .needsHelp); XCTAssertEqual(orchestrator.count, 2)
        let one = await ask("stop the login session"); XCTAssertEqual(one?.kind, .done); XCTAssertEqual(orchestrator.count, 1); let s = await ask("how is Claude Code doing"); XCTAssertTrue(s?.text.contains("blue-heron") == true)
        stop.stop(); XCTAssertEqual(orchestrator.count, 0); try await Task.sleep(for: .milliseconds(300)); XCTAssertEqual(news.list, [], "a stop is no result")
    }
    func testAProgramThatDoesNotListenIsEndedToo() async throws {
        _ = await ask("ask Claude Code to be stubborn now in my shop project"); await wait("started") { !self.file("Projects/shop/pid.txt").isEmpty }; let pid = try XCTUnwrap(Int32(file("Projects/shop/pid.txt")))
        XCTAssertEqual(kill(pid, 0), 0); stop.stop(); await wait("gone") { kill(pid, 0) != 0 }
    }
    func testAnUnclearFolderIsAskedForAndThenItStarts() async throws {
        let o = await ask("ask Claude Code to fix the login bug in my project"); XCTAssertEqual(o?.kind, .needsHelp); XCTAssertEqual(orchestrator.count, 0)
        let go = await ask("in the paper-kites folder"); XCTAssertEqual(go?.kind, .done, go?.text ?? ""); await wait("news") { !self.news.list.isEmpty }; XCTAssertTrue(file("Projects/paper-kites/in.txt").contains("fix the login bug"))
    }
    func testWhoMayStartIt() async throws {
        let t = "ask Claude Code to fix the login bug in my shop project"
        for o in [Origin.chat(client: "x"), .routine("x")] { let a = await ask(t, o); XCTAssertNil(a) }
        let handed = await Handed.$now.withValue(Handed(report: "x")) { await self.ask(t) }; XCTAssertNil(handed, "words of a session start none")
        let free = await ask(t, .voice, handsFree: true); XCTAssertEqual(free?.kind, .needsHelp); XCTAssertEqual(asker.cards.count, 1); XCTAssertEqual(orchestrator.count, 0)
        let key = await ask("ask Claude Code to use sk_made_up in my shop project"); XCTAssertEqual(key?.kind, .needsHelp); XCTAssertEqual(file("Projects/shop/in.txt"), "")
        orchestrator = try make(asker, trusted: false); let strange = await ask(t); XCTAssertEqual(strange?.kind, .needsHelp); XCTAssertEqual(file("Projects/shop/args.txt"), "")
    }
    func testAFolderThatStartsThingsIsShownFirst() async throws {
        try "{}".write(to: home.appendingPathComponent("Projects/shop/.mcp.json"), atomically: true, encoding: .utf8); let t = "ask Claude Code to fix the login bug in my shop project"
        let no = await ask(t); XCTAssertEqual(no?.kind, .needsHelp); XCTAssertEqual(file("Projects/shop/args.txt"), ""); asker.yes = true; _ = await ask(t); XCTAssertEqual(asker.cards.count, 2); await wait("news") { !self.news.list.isEmpty }
        _ = await ask(t); XCTAssertEqual(asker.cards.count, 2, "once for a folder")
    }
    func testASessionWithoutChecksIsEnded() async throws {
        try "".write(to: home.appendingPathComponent("Projects/shop/loose"), atomically: true, encoding: .utf8); _ = await ask("ask Claude Code to slowly fix the login in my shop project")
        await wait("news") { !self.news.list.isEmpty }; XCTAssertEqual(news.list[0].kind, .needsHelp); XCTAssertEqual(orchestrator.count, 0)
    }
    func testAFailureIsNeverCalledDone() async throws {
        _ = await ask("ask Claude Code to fail now in my shop project"); await wait("failed") { !self.news.list.isEmpty }; XCTAssertEqual(news.list[0].kind, .needsHelp)
        _ = await ask("ask a new Claude Code session to crash now in my blue-heron project"); await wait("crashed") { self.news.list.count == 2 }; XCTAssertEqual(news.list[1].kind, .needsHelp)
    }
    func testNewsWaitsWhileTheUserIsBusy() async throws {
        let f = Flag(); f.on = true; orchestrator.busy = { f.on }; _ = await ask("ask Claude Code to fix the login bug in my shop project")
        await wait("idle") { self.orchestrator.latest != nil }; try await Task.sleep(for: .milliseconds(200)); XCTAssertEqual(news.list, []); f.on = false; await wait("news") { !self.news.list.isEmpty }
    }
    func testTheCardHidesNothing() {
        let p = CodeSession.permit("1", "Bash", ["command": "echo hi\u{202E} && rm -rf x " + String(repeating: "a", count: 900), "timeout": 5], [:]), c = Orchestrator.card(p, "shop", .en)
        XCTAssertTrue(c.rows.contains { $0.label == "timeout" && $0.value == "5" }); XCTAssertTrue(c.rows.contains { $0.value.contains("\u{FFFD}") }); XCTAssertTrue(c.warning?.contains("Too long") == true); XCTAssertTrue(c.warning?.contains("for good") == true)
    }
}

extension OrchestratorTests.Pill: StatePresenter {}

/// The real program in an empty folder made for it, only by hand: GLIDE_LIVE_CODE=1. Two tiny sessions.
final class OrchestratorLive: XCTestCase {
    func testAllowAndStop() async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_LIVE_CODE"] != nil else { throw XCTSkip("live") }
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("live-\(UUID().uuidString)").resolvingSymlinksInPath(), a = home.appendingPathComponent("Projects/tiny-one"), b = home.appendingPathComponent("Projects/tiny-two")
        for f in [a, b] { try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true) }; defer { try? FileManager.default.removeItem(at: home) }
        let stop = StopSignal(), asker = Asker(), news = OrchestratorTests.News(); asker.yes = true
        let o = Orchestrator(presenter: Screen(), asker: asker, gate: nil, stop: stop, access: ClaudeAccess(ownKey: false), program: nil, trusted: { ClaudeProgram.isAnthropics($0) }, folders: CodeFolders(home: home), secret: { _ in false }); o.news = { x, _ in news.add(x) }
        func ask(_ t: String) async -> AgentOutcome? { await o.answer(Request(text: t, origin: .typed, language: .en), on: nil, named: false) }
        func wait(_ f: () -> Bool) async { for _ in 0..<900 where !f() { try? await Task.sleep(for: .milliseconds(100)) } }
        let s = await ask("ask Claude Code to create hello.txt holding only the word hi with the Write tool in the tiny-one folder, and tell me when it is done"); print("LIVE start", s?.text ?? "nil"); await wait { !news.list.isEmpty }
        print("LIVE cards", asker.cards.map { "\($0.title) \($0.rows.map(\.label))" }, "news", news.list.map { "\($0.kind) \($0.text)" }, "file", (try? String(contentsOf: a.appendingPathComponent("hello.txt"), encoding: .utf8)) ?? "none")
        XCTAssertEqual(news.list.first?.kind, .done); XCTAssertEqual(asker.cards.count, 1)
        asker.yes = false; _ = await ask("ask a new Claude Code session to write a very long story of 3000 words in the tiny-two folder"); try await Task.sleep(for: .seconds(6)); let before = o.count; stop.stop(); try await Task.sleep(for: .seconds(3))
        let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); p.arguments = ["-f", "Skyglide: tiny-"]; p.standardOutput = out; try p.run(); p.waitUntilExit()
        let left = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); print("LIVE stop: open before \(before), after \(o.count), processes left [\(left)], news \(news.list.count)"); XCTAssertEqual(left, "")
    }
}
