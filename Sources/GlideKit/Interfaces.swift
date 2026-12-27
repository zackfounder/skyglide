import Foundation
import CoreGraphics

// Shared contract. Only the lead edits this file.

// MARK: Requests
public enum Language: String, Codable, Sendable, CaseIterable { case en, fr }

/// Orders only ever come from one of these. Screen text can never create a Request.
public enum Origin: Codable, Sendable, Equatable { case voice, typed, routine(String), chat(client: String) }

/// Who the running task works for. Set by the agent, read by the safety gate. Nil counts as nobody the user asked.
public enum WorkingFor {
    @TaskLocal public static var origin: Origin?
    /// Words the task is looking for, folded to lower case. Eyes list matching controls first when a window has too many. Never used for safety.
    @TaskLocal public static var focus: Set<String> = []
}

public struct Request: Sendable, Identifiable {
    public let id: UUID, text: String, origin: Origin, language: Language, at: Date
    /// What the same user asked just before, when this carries on from it.
    public var before: [String] = []
    /// Those of `before` that a routine said and not the user just now. They tell what the task is about, but no saved password or key is used because of them.
    public var borrowed: [String] = []
    /// Started by a spoken name with no key held, so a video or somebody else in the room could have said it. Steps that send, post or submit then always ask.
    public var handsFree = false
    /// Only with `handsFree`: the user has switched on "only my voice", and this very request was spoken by the voice Skyglide learned. Set by Skyglide's own ear and by nothing else.
    public var ownVoice = false
    public init(id: UUID = UUID(), text: String, origin: Origin, language: Language = .en, at: Date = Date()) {
        self.id = id; self.text = text; self.origin = origin; self.language = language; self.at = at
    }
}

/// One step the rules would ask about, put next to the user's own words.
public struct JudgeQuestion: Sendable, Equatable {
    public let request: [String], step: String, app: String, window: String, fields: [String]
    public init(request: [String], step: String, app: String = "", window: String = "", fields: [String] = []) { self.request = request; self.step = step; self.app = app; self.window = window; self.fields = fields }
}

// MARK: Eyes
public struct AppRef: Codable, Sendable, Hashable {
    public let name: String, bundleID: String, pid: Int32
    public init(name: String, bundleID: String, pid: Int32) { self.name = name; self.bundleID = bundleID; self.pid = pid }
}
public struct ScreenElement: Sendable, Identifiable {
    public let id: Int, role: String, label: String, value: String?, isOn: Bool?, isWeb: Bool, frame: CGRect?
    public init(id: Int, role: String, label: String, value: String? = nil, isOn: Bool? = nil, isWeb: Bool = false, frame: CGRect? = nil) {
        self.id = id; self.role = role; self.label = label; self.value = value; self.isOn = isOn; self.isWeb = isWeb; self.frame = frame
    }
}
extension ScreenElement {
    /// Eyes report short words ("button", "field"). This is the same thing in macOS terms, whichever form came in.
    public var axRole: String { Self.axRoles[role] ?? role }
    public static let axRoles: [String: String] = [
        "button": "AXButton", "checkbox": "AXCheckBox", "switch": "AXSwitch", "radio": "AXRadioButton", "tab": "AXTab", "field": "AXTextField", "textarea": "AXTextArea",
        "link": "AXLink", "popup": "AXPopUpButton", "menubutton": "AXMenuButton", "text": "AXStaticText", "heading": "AXHeading", "slider": "AXSlider", "stepper": "AXIncrementor",
        "disclosure": "AXDisclosureTriangle", "row": "AXRow", "image": "AXImage", "menuitem": "AXMenuItem", "progress": "AXProgressIndicator", "date": "AXDateTimeArea",
        "color": "AXColorWell", "table": "AXTable", "outline": "AXOutline", "list": "AXList", "dialog": "AXSheet",
    ]
}
extension ScreenElement {
    /// What it says to a reader: a plain text carries its words as its value.
    public var said: String { label.isEmpty && axRole == "AXStaticText" ? value ?? "" : label }
    /// The same with those words as its name, to judge it by.
    public var spoken: ScreenElement { said == label ? self : ScreenElement(id: id, role: role, label: said, value: value, isOn: isOn, isWeb: isWeb, frame: frame) }
}
/// Password fields are never present, not even as an empty element.
public struct Snapshot: Sendable {
    public let app: AppRef, window: String, elements: [ScreenElement], text: String, takenAt: Date
    /// All the words of a web page, also those out of sight. The model gets only the passages that fit the request.
    public var page = ""
    /// Host and path of the web page, never the query. Empty when unknown.
    public var address = ""
    /// On a page of search results: where its links really go, host and path, read from the links and not from their words. Only the safety rules use it, the model never sees it.
    public var links: Set<String> = []
    /// Shapes, icons and other parts that can be seen but have no name, so the text does not tell them.
    public var unnamed = 0
    /// The window is a drawing that says next to nothing about itself.
    public var isDrawing = false
    public init(app: AppRef, window: String, elements: [ScreenElement], text: String, takenAt: Date = Date()) {
        self.app = app; self.window = window; self.elements = elements; self.text = text; self.takenAt = takenAt
    }
}
public protocol Eyes: AnyObject, Sendable {
    func frontApp() async -> AppRef?
    func app(named: String) async -> AppRef?
    /// Throws GlideError.blockedApp for blocked apps, before any read happens.
    func look(at app: AppRef) async throws -> Snapshot
}

// MARK: Actions
public enum Action: Codable, Sendable, Equatable {
    case press(element: Int)
    case setText(element: Int, String), appendText(element: Int, String), replaceText(element: Int, old: String, new: String)
    case scroll(element: Int?, lines: Int)
    case drag(from: CGPoint, to: CGPoint, what: String)     // moves the real mouse. Only Skyglide's own code makes one, never the model
    case point(Pointing)                                   // the real mouse again: a tap, a drag or a hover the task needs, with what lies there
    case key(String)                                  // "cmd+n", "return", "escape"
    case menu([String])                               // ["File", "New"]
    case openApp(String), switchTo(String), openURL(String), openSettings(String)
    case openLink(String, app: String)                // a web address in the browser the user named
    case moveFiles(pattern: String, from: String, to: String), newFolder(path: String), trash(path: String)
}

/// Proof that the safety gate approved this exact action. Only GlideSafety may create one.
public struct AuthorizedAction: Sendable {
    public let action: Action, app: AppRef?, snapshot: Snapshot?, requestID: UUID, approvedByUser: Bool
    @_spi(GlideSafety) public init(action: Action, app: AppRef?, snapshot: Snapshot?, requestID: UUID, approvedByUser: Bool) {
        self.action = action; self.app = app; self.snapshot = snapshot; self.requestID = requestID; self.approvedByUser = approvedByUser
    }
}
public struct ActionResult: Sendable {
    public let ok: Bool, summary: String, canUndo: Bool
    public init(ok: Bool, summary: String, canUndo: Bool) { self.ok = ok; self.summary = summary; self.canUndo = canUndo }
}
public protocol Hands: AnyObject, Sendable {
    /// Where the visible pointer should go before acting. Nil when there is no on-screen target.
    func target(of action: Action, in snapshot: Snapshot?) async -> CGRect?
    func perform(_ action: AuthorizedAction) async throws -> ActionResult
    func undoLast() async throws -> ActionResult
    /// Puts the pointer back where the user had it, after a hover left it on something.
    func giveBack() async
}
public extension Hands { func giveBack() async {} }

// MARK: Safety
public struct ApprovalCard: Sendable, Equatable {
    /// `rows` must be read from the real target, never from the model's words.
    public let title: String, rows: [Row], warning: String?, confirm: String, refuse: String
    public struct Row: Sendable, Equatable { public let label: String, value: String; public init(_ label: String, _ value: String) { self.label = label; self.value = value } }
    public init(title: String, rows: [Row], warning: String?, confirm: String, refuse: String) { self.title = title; self.rows = rows; self.warning = warning; self.confirm = confirm; self.refuse = refuse }
}
public enum Verdict: Sendable { case allowed(AuthorizedAction), refused(String), dryRun(String)
    /// Nothing was done because the screen moved on, or the pace is too high for a moment. A fresh look and a full new review may follow. Never used for a user's No.
    case again(String)
    /// Nothing was done: this control does not seem to belong to what the user asked. Another way is tried first, and only a second try asks the user.
    case elsewhere(String)
}
public protocol ApprovalPresenter: AnyObject, Sendable { func ask(_ card: ApprovalCard) async -> Bool }
public protocol SafetyGate: AnyObject, Sendable {
    /// The only door to Hands. Asks the user when needed.
    func review(_ action: Action, app: AppRef?, snapshot: Snapshot?, request: Request) async -> Verdict
    func isBlocked(_ app: AppRef) -> Bool
    func record(costUSD: Double, for request: UUID) throws   // throws GlideError.dailyLimit when a limit is set
    func log(_ line: String, request: UUID)
}
/// Escape twice, the Stop button and the mouse all trip this. Every loop checks it before each action.
public final class StopSignal: @unchecked Sendable {
    private let lock = NSLock(); private var stopped = false; private var handlers: [@Sendable () -> Void] = []
    public init() {}
    public var isStopped: Bool { lock.withLock { stopped } }
    public func stop() { let h = lock.withLock { stopped = true; return handlers }; h.forEach { $0() } }
    public func reset() { lock.withLock { stopped = false } }
    public func onStop(_ f: @escaping @Sendable () -> Void) { lock.withLock { handlers.append(f) } }
}

// MARK: Models
public enum ModelEvent: Sendable { case text(String), searching(String), finished(costUSD: Double, milliseconds: Double), failed(String) }
public protocol ModelProvider: AnyObject, Sendable {
    var name: String { get }
    func start(instructions: String) async throws
    func turn(_ text: String) -> AsyncStream<ModelEvent>
    /// The same with one picture of the window the text is about.
    func turn(_ text: String, picture: Sight?) -> AsyncStream<ModelEvent>
    func interrupt() async
    func stop() async
    /// Called when a task ends: pictures shown in it must not be part of the next one.
    func forgetPictures() async
    /// Changes whenever the model begins with an empty memory. What it was told in another session is unknown to it.
    var session: Int { get }
}
public extension ModelProvider { func forgetPictures() async {}
    var session: Int { 0 }
    func turn(_ text: String, picture: Sight?) -> AsyncStream<ModelEvent> { turn(text) } }

/// Shows an illustrated page. Blocks are data the page draws, never code or markup.
public protocol PageShowing: AnyObject, Sendable {
    func begin(title: String, language: Language) async
    /// A short first answer to read while the page is made. The page replaces it.
    func quick(_ text: String) async
    /// False when the block cannot be drawn.
    func add(_ blockJSON: String) async -> Bool
    func finish(note: String?) async
    /// What is being made right now, as JSON. Only things that really happen are reported.
    func step(_ json: String) async
    /// What is wrong with the design on the page, measured on what was really drawn. Each in one plain sentence, none when all is well.
    func faults() async -> [String]
    func beside(_ window: CGRect?) async
    /// Brings the last page back as it was, and says its title. Nil when there is none any more.
    func again() async -> String?
    /// The title of that page, without bringing it back.
    func lastTitleOnly() async -> String?
    /// Draws a page that was kept, the same way and under the same limits as a new one. False while another is being written.
    func bring(_ page: KeptPage) async -> Bool
}
public extension PageShowing {
    func bring(_ page: KeptPage) async -> Bool { false }
    func step(_ json: String) async {}
    func faults() async -> [String] { [] }
    func again() async -> String? { nil }
    func lastTitleOnly() async -> String? { nil }
    /// Called before `begin`. The page then opens as a small sheet next to the window in front, so marks drawn on that window stay in view.
    func beside(_ window: CGRect?) async {}
}

// MARK: Voice
public enum SpeechEvent: Sendable { case level(Double), partial(String), final(String), failed(String) }
public protocol SpeechInput: AnyObject, Sendable {
    func start(language: Language, privateMode: Bool) -> AsyncStream<SpeechEvent>
    func finish() async      // key released
    func cancel() async
}
/// Zero AI. Returns nil unless it is certain.
public protocol InstantLane: Sendable { func match(_ text: String, language: Language, snapshot: Snapshot?) -> Action? }

// MARK: Agent and UI
public enum GlideState: Sendable, Equatable {
    case hidden
    case listening(transcript: String, level: Double)
    case thinking(String)
    case acting(String, step: Int, of: Int?)
    case approval(ApprovalCard)
    case done(String, canUndo: Bool, costUSD: Double)
    case needsHelp(title: String, detail: String, options: [String])
}
/// Something pointed out on the user's own screen. Drawn, never pressed.
public struct ScreenMark: Sendable, Equatable {
    public let number: Int, label: String, rect: CGRect
    public init(number: Int, label: String, rect: CGRect) { self.number = number; self.label = label; self.rect = rect }
}
@MainActor public protocol StatePresenter: AnyObject {
    func show(_ state: GlideState); func point(at rect: CGRect?)
    func mark(_ marks: [ScreenMark])
    func clearMarks()
    /// A real, checked success of several steps. Never for stopped, refused, practice or unfinished work.
    func celebrate(steps: Int, seconds: Double)
}
public extension StatePresenter { func mark(_ marks: [ScreenMark]) {}; func clearMarks() {}; func celebrate(steps: Int, seconds: Double) {} }
public protocol Agent: AnyObject, Sendable {
    func run(_ request: Request) async           // a new request redirects the current one
    func undo() async
}
/// Read only facts about the user, only the parts a task needs.
public protocol ContextSource: Sendable { func facts(for request: String, limit: Int) async -> String }

public enum GlideError: Error, Sendable, Equatable { case blockedApp(String), frozen(String), noPermission(String), dailyLimit, stopped, notFound(String), unsupported(String) }
