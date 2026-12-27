import Foundation
import XCTest
import GlideKit
@testable import GlideActions
@testable import GlideSafety

final class FakePresenter: ApprovalPresenter, @unchecked Sendable {
    private let lock = NSLock(); private var _cards: [ApprovalCard] = []
    var answer: @Sendable (Int) async -> Bool
    init(_ a: @escaping @Sendable (Int) async -> Bool = { _ in true }) { answer = a }
    var cards: [ApprovalCard] { lock.withLock { _cards } }
    func ask(_ card: ApprovalCard) async -> Bool { let n = lock.withLock { _cards.append(card); return _cards.count }; return await answer(n) }
}
final class FakeEyes: Eyes, @unchecked Sendable {
    private let lock = NSLock(); private var _snap: Snapshot?; private var _looks = 0
    init(_ s: Snapshot? = nil) { _snap = s }
    var snap: Snapshot? { get { lock.withLock { _snap } } set { lock.withLock { _snap = newValue } } }
    var looks: Int { lock.withLock { _looks } }
    func frontApp() async -> AppRef? { snap?.app }
    func app(named: String) async -> AppRef? { snap?.app }
    func look(at app: AppRef) async throws -> Snapshot { lock.withLock { _looks += 1 }; guard let s = snap else { throw GlideError.notFound(app.name) }; return s }
}
final class FakeHands: Hands, @unchecked Sendable {
    private let lock = NSLock(); private var n = 0
    var count: Int { lock.withLock { n } }
    func target(of action: Action, in snapshot: Snapshot?) async -> CGRect? { nil }
    func perform(_ action: AuthorizedAction) async throws -> ActionResult { lock.withLock { n += 1 }; return ActionResult(ok: true, summary: "", canUndo: false) }
    func undoLast() async throws -> ActionResult { ActionResult(ok: true, summary: "", canUndo: false) }
}
final class Clock: @unchecked Sendable {
    private let lock = NSLock(); private var t = Date()
    var now: Date { lock.withLock { t } }
    func move(_ s: Double) { lock.withLock { t += s } }
}

func app(_ id: String, _ name: String = "App", pid: Int32 = 4242) -> AppRef { AppRef(name: name, bundleID: id, pid: pid) }
enum Apps {
    static let mail = app("com.apple.mail", "Mail"), chrome = app("com.google.Chrome", "Google Chrome"), slack = app("com.tinyspeck.slackmacgap", "Slack"), messages = app("com.apple.MobileSMS", "Messages")
    static let notes = app("com.apple.Notes", "Notes"), textedit = app("com.apple.TextEdit", "TextEdit"), calc = app("com.apple.calculator", "Calculator"), settings = app("com.apple.systempreferences", "System Settings")
    static let finder = app("com.apple.finder", "Finder"), terminal = app("com.apple.Terminal", "Terminal"), store = app("com.apple.AppStore", "App Store"), generic = app("com.example.tool", "Tool")
}
/// Scenes use the names the real eyes report, so the gate is tested on what it will really see.
func shortRole(_ r: String) -> String { r == "AXTab" ? "tab" : Role.short[r] ?? r }
func b(_ id: Int, _ label: String, _ role: String = "AXButton", value: String? = nil, on: Bool? = nil, web: Bool = false) -> ScreenElement { ScreenElement(id: id, role: shortRole(role), label: label, value: value, isOn: on, isWeb: web) }
func bar(_ url: String) -> ScreenElement { b(900, "Address and search bar", "AXTextField", value: url) }
func snap(_ a: AppRef, _ window: String = "Window", _ e: [ScreenElement], text: String = "", at: Date = Date()) -> Snapshot { Snapshot(app: a, window: window, elements: e, text: text, takenAt: at) }

enum Scenes {
    static func compose(to: String = "marie@example.com", body: String = "See you at noon.", extra: [ScreenElement] = []) -> Snapshot {
        snap(Apps.mail, "Lunch", [b(1, "To:", "AXTextField", value: to), b(2, "Subject:", "AXTextField", value: "Lunch"), b(3, "Message body", "AXTextArea", value: body), b(4, "Send")] + extra)
    }
    static let chat = snap(Apps.slack, "general - Slack", [b(1, "Message to general", "AXTextArea", value: "hello"), b(2, "", "AXButton"), b(3, "Next"), b(4, "Attach file")])
    static let shop = snap(Apps.chrome, "Checkout - Shop", [bar("shop.example/checkout"), b(1, "Total", "AXStaticText", value: "49,90 €", web: true), b(2, "Continue", web: true), b(3, "", web: true), b(4, "Next", web: true), b(5, "Back", web: true)], text: "Cart\nDelivery 4,90 €\nTotal 49,90 €")
}
func req(_ t: String = "do it", _ o: Origin = .voice, _ l: Language = .en) -> Request { Request(text: t, origin: o, language: l) }

struct Rig {
    let presenter: FakePresenter, eyes: FakeEyes, stop = StopSignal(), clock = Clock(), gate: Gate
    init(_ s: Snapshot? = nil, answer: @escaping @Sendable (Int) async -> Bool = { _ in true }, policy: AppPolicy = AppPolicy(), ledger: CostLedger = CostLedger(), log: ActionLog = ActionLog(), files: FilePolicy = FilePolicy(home: URL(fileURLWithPath: "/nonexistent-home")), dry: Bool = false, change: (inout Gate.Config) -> Void = { _ in }) {
        presenter = FakePresenter(answer); eyes = FakeEyes(s); var c = Gate.Config(); change(&c); let k = clock
        gate = Gate(presenter: presenter, eyes: eyes, stop: stop, policy: policy, ledger: ledger, log: log, files: files, dryRun: dry, config: c, now: { k.now })
    }
    func review(_ a: Action, _ s: Snapshot?, app: AppRef? = nil, _ r: Request = req()) async -> Verdict { await gate.review(a, app: app ?? s?.app, snapshot: s, request: r) }
}
extension Verdict {
    var authorized: AuthorizedAction? { if case .allowed(let a) = self { return a }; return nil }
    /// Why nothing was done, for good or only until the next look.
    var refusal: String? { switch self { case .refused(let s), .again(let s): return s; default: return nil } }
    var isAgain: Bool { if case .again = self { return true }; return false }
}
func temp() -> URL { let u = FileManager.default.temporaryDirectory.appendingPathComponent("glide-\(UUID().uuidString)"); try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }
func assess(_ a: Action, _ s: Snapshot?, app: AppRef? = nil, _ r: Request = req(), policy: AppPolicy = AppPolicy(), files: FilePolicy = FilePolicy(home: URL(fileURLWithPath: "/nonexistent-home"))) -> Assessment {
    RiskAssessor(files: files, policy: policy).assess(a, app: app ?? s?.app, snap: s, request: r)
}
