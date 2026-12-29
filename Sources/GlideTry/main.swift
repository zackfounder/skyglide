import AppKit
import GlideActions
import GlideBrain
import GlideKit
import GlideSafety
import GlideVoice

// Developer tool. Runs requests through the real brain, eyes, hands and gate, with a temporary rules folder.
// Every approval card is printed and refused, so nothing sensitive can happen here.
// A request that starts with "say:" is treated as speech: prepare gets its first half, then all of it, before the clock starts.
// Usage: GlideTry "bundle.id,bundle.id" "request" ["request" ...]
final class Printer: StatePresenter, ApprovalPresenter, @unchecked Sendable {
    nonisolated(unsafe) var t0 = 0.0
    nonisolated init() {}
    nonisolated func ms() -> Int { Int(Double(DispatchTime.now().uptimeNanoseconds) / 1e6 - t0) }
    nonisolated func start() { t0 = Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }
    @MainActor func show(_ s: GlideState) { print("  \(ms()) ms  \(s)") }
    @MainActor func point(at rect: CGRect?) {}
    func mark(_ marks: [ScreenMark]) { print("MARKS", marks.map { "\($0.number) \($0.label) \($0.rect)" }) }
    nonisolated func ask(_ c: ApprovalCard) async -> Bool { print("  \(ms()) ms  CARD REFUSED: \(c.title) \(c.rows.map { $0.label + "=" + $0.value }) \(c.warning ?? "")"); return false }
}
/// Keeps the page's blocks in a file, one per line, so the window can be checked apart.
final class PageFile: PageShowing, @unchecked Sendable {
    let out: Printer; var blocks: [String] = [], steps = 0; init(_ o: Printer) { out = o }
    func begin(title: String, language: Language) async { blocks = []; print("  \(out.ms()) ms  PAGE \(title)") }
    func step(_ s: String) async { steps += 1; print("  \(out.ms()) ms  step \(s.prefix(110))") }
    func quick(_ t: String) async { print("  \(out.ms()) ms  quick: \(t)") }
    func add(_ b: String) async -> Bool {
        guard let d = (try? JSONSerialization.jsonObject(with: Data(b.utf8))) as? [String: Any], let k = d["t"] as? String else { print("  BAD BLOCK \(b.prefix(200))"); return false }
        blocks.append(b.replacingOccurrences(of: "\n", with: " ")); print("  \(out.ms()) ms  block \(k) \(d["title"] ?? d["text"] ?? "")".prefix(150)); return true
    }
    func finish(note: String?) async {
        let f = ProcessInfo.processInfo.environment["GLIDE_PAGE_OUT"] ?? NSTemporaryDirectory() + "glide-page.jsonl"
        try? blocks.joined(separator: "\n").write(toFile: f, atomically: true, encoding: .utf8); print("  \(out.ms()) ms  page \(blocks.count) blocks \(note ?? "") -> \(f)")
    }
}
final class Box: @unchecked Sendable { weak var gate: Gate? }
setbuf(stdout, nil)
if KeyKeeper.serve() { exit(0) }
if CommandLine.arguments.dropFirst().first == "--hold-for-test" { KeyHolder.run() }      // a small Skyglide that crashes on purpose, for the test of the keeper
let args = Array(CommandLine.arguments.dropFirst())
guard args.count >= 2 else { print("Usage: GlideTry bundle.ids request..."); exit(2) }
NSApplication.shared.setActivationPolicy(.accessory)
Task {
    let out = Printer(), stop = StopSignal(), box = Box()
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("glide-try-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let eyes = AXEyes(isBlocked: { box.gate?.isBlocked(AppRef(name: "", bundleID: $0, pid: 0)) ?? true })
    let sight = PictureEyes(eyes, mayPicture: { box.gate?.mayPicture($0) == true })
    let gate = Gate(presenter: out, eyes: sight, stop: stop, folder: folder); box.gate = gate
    gate.policy.otherApps = .block
    for id in args[0].split(separator: ",") { try gate.policy.set(.allow, for: String(id)) }
    let fast = ClaudeProvider.fast(), strong = ClaudeProvider.strong(effort: "medium"), sharp = ClaudeProvider.sharp()
    let judge = SafetyJudge(); gate.judge = { await judge.allows($0) }
    let own = AXHands(eyes: eyes, stop: stop)
    let agent = GlideAgent(eyes: GuardedEyes(sight, gate: gate), hands: GuardedHands(PictureHands(own, eyes: sight, stop: stop), gate: gate), gate: gate, presenter: out, lane: FastInstantLane(),
                           context: ContextOSSource.ifPresent(), stop: stop, fast: fast, strong: strong, routines: RoutineStore(file: folder.appendingPathComponent("r.json")), seer: sharp)
    agent.reflex = ReflexRunner(eyes: eyes, hands: own, gate: gate, stop: stop, mayPicture: { box.gate?.mayPicture($0) == true })
    agent.onTrace = { print("    \(out.ms()) ms  | \($0)") }
    let pages = PageFile(out); agent.pages = pages
    agent.deep = { ClaudeProvider.strong(effort: "medium") }
    try await agent.start(); await judge.warm()
    for var r in args.dropFirst() {
        print("> \(r)")
        if r.hasPrefix("say:") {
            r = String(r.dropFirst(4)); let half = String(r.prefix(r.count / 2)), all = r
            for part in ["", half, all] { let t = DispatchTime.now().uptimeNanoseconds; agent.prepare(part, language: .en); print("  prepare returned after \((DispatchTime.now().uptimeNanoseconds - t) / 1000) µs"); try await Task.sleep(for: .milliseconds(600)) }
        }
        if r.hasPrefix("dump:") {      // what Skyglide reads from the front window of an allowed app, into two files
            let f = String(r.dropFirst(5)); if let a = await eyes.app(named: ProcessInfo.processInfo.environment["GLIDE_APP"] ?? "Google Chrome"), let s = try? await eyes.look(at: a) { try? s.text.write(toFile: f + ".text", atomically: true, encoding: .utf8); try? s.page.write(toFile: f + ".page", atomically: true, encoding: .utf8); try? s.elements.map { "\($0.id)\t\($0.role)\t\($0.label)\t\($0.value ?? "")\t\($0.frame.map { "\($0)" } ?? "-")" }.joined(separator: "\n").write(toFile: f + ".all", atomically: true, encoding: .utf8) }
            continue
        }
        out.start()
        let req = r.hasPrefix("fr:") ? Request(text: String(r.dropFirst(3)), origin: .voice, language: .fr) : Request(text: r, origin: .voice, language: .en)
        // GLIDE_BRAIN=quick|balanced|best: as from the window for big tasks.
        if let b = ProcessInfo.processInfo.environment["GLIDE_BRAIN"].flatMap(BigTask.Brain.init(rawValue:)) { BigTask.shelf.put(BigTask(brain: b), for: req.id) }
        if r == "undo" { await agent.undo() } else { print("  \(await agent.handle(req))") }
        print("  total \(out.ms()) ms, estimate €\(gate.ledger.costEUR(of: req.id))")
    }
    await fast.stop(); await strong.stop(); await sharp.stop(); await judge.stop(); await agent.quit(); exit(0)
}
NSApplication.shared.run()
