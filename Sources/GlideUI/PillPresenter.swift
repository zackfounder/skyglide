import AppKit
import Carbon.HIToolbox
import GlideKit
import SwiftUI

/// Holds the one open question. Anything other than an armed, deliberate yes is a no.
@MainActor final class ApprovalDesk {
    struct Pending { let id: UUID, card: ApprovalCard, shownAt: TimeInterval, answer: (Bool) -> Void }
    static let armingDelay: TimeInterval = 0.6
    private(set) var pending: Pending?
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var armed: Bool { pending.map { clock() - $0.shownAt >= Self.armingDelay } ?? false }

    func open(_ card: ApprovalCard, id: UUID, answer: @escaping (Bool) -> Void) {
        refuse(); pending = Pending(id: id, card: card, shownAt: clock(), answer: answer)
    }
    @discardableResult func confirm() -> Bool {
        guard armed, let p = pending else { return false }
        pending = nil; p.answer(true); return true
    }
    /// With an id, only refuses that question, so a late cancel cannot answer a newer one.
    func refuse(_ id: UUID? = nil) {
        guard let p = pending, id == nil || id == p.id else { return }
        pending = nil; p.answer(false)
    }
}

/// The pill. Give it to the agent as StatePresenter and to the safety gate as ApprovalPresenter.
@MainActor public final class PillPresenter: StatePresenter, ApprovalPresenter, Sketching {
    public var onStop: () -> Void = {}
    public var onUndo: () -> Void = {}
    public var onOption: (String) -> Void = { _ in }
    public var onSubmit: (String) -> Void = { _ in }
    /// The user closed a question without choosing an option.
    public var onClose: () -> Void = {}
    /// Called when a card opens or closes, for the menu bar.
    public var onApprovalChange: (Bool) -> Void = { _ in }

    let model = PillModel(), desk = ApprovalDesk(), settings: GlideSettings, panel: PillPanel?, pointer: PointerOverlay?
    /// Seconds a finished message stays: without undo, with undo, and with VoiceOver on.
    var linger: (plain: TimeInterval, undo: TimeInterval, voiceOver: TimeInterval) = (3, 6, 12)
    private var state = GlideState.hidden
    public private(set) var typing = false
    /// False from the moment the talk key goes down until the microphone gives sound. The pill does not say it is listening before.
    public var isHearing = true { didSet { if isHearing != oldValue, case .listening = state { refresh() } } }
    /// The question or message that is open now, if any. A card that asks for a yes is not one of these.
    public var question: GlideState? { if live, desk.pending == nil, case .needsHelp = state { state } else { nil } }
    /// The question that stood here when the user pressed one of its buttons or began to type. What they press or send next belongs to that one and to no other.
    public private(set) var answering: GlideState?
    private var hovering = false, fade: Task<Void, Never>?, escReset: Task<Void, Never>?, shownAt: TimeInterval = 0
    private let escape = EscapeKey()
    private var spoken = "", live = false, card: UUID?
    private let marksBoard: MarksOverlay?, signature: SignatureOverlay?
    /// Marks are on the user's screen now.
    private(set) var marking = false
    /// A checked success that waits for its Done message, and whether this task was stopped by hand.
    private var owed: (steps: Int, seconds: Double, at: TimeInterval)?, halted = false
    /// The only two ways to draw them, so tests can see what would have been drawn.
    lazy var drawMarks: ([ScreenMark]) -> Void = { [weak self] m in guard let self else { return }; self.marksBoard?.show(m, avoid: self.busy, look: self.settings.values.appearance.ns, stays: self.sheet?.isBeside ?? false) }
    lazy var drawStrokes: ([ScreenStroke]) -> Void = { [weak self] s in
        guard let self else { return }
        self.marksBoard?.sketch(s, avoid: self.busy, look: self.settings.values.appearance.ns, stays: self.sheet?.isBeside ?? false)
    }
    private var busy: [CGRect] { [pillFrame, sheet?.beside.reach].compactMap { $0 } }
    /// The page that can lie beside the marks as a small sheet. Its steps carry the numbers of the marks, and both go away together.
    public weak var sheet: PageWindow? { didSet {
        guard let b = sheet?.beside else { return }
        b.items = { [weak self] in self?.marksBoard?.plan?.items ?? [] }; b.redraw = { [weak self] in self?.marksBoard?.again($0, avoid: self?.busy ?? []) }
        sheet?.onAway = { [weak self] in self?.watchEscape() }
        sheet?.onBeside = { [weak self] up in if !up { self?.clearMarks() }; self?.watchEscape() }
    } }
    private func endLesson() { clearMarks(); sheet?.close() }
    lazy var sign: (Int, Double) -> Void = { [weak self] n, s in
        guard let self, let pill = self.pillFrame else { return }
        self.signature?.sign(steps: n, seconds: s, over: pill, from: self.pointer?.hand.last, self.settings.values.language, look: self.settings.values.appearance.ns)
    }

    public convenience init(settings: GlideSettings) { self.init(settings: settings, windows: true) }
    init(settings: GlideSettings, windows: Bool) {
        self.settings = settings; panel = windows ? PillPanel() : nil; pointer = PointerOverlay(draws: windows)
        marksBoard = windows ? MarksOverlay() : nil; signature = windows ? SignatureOverlay() : nil
        model.press = { [weak self] in self?.press($0) }
        model.submit = { [weak self] in self?.submit($0) }
        model.hover = { [weak self] in self?.hovering = $0; self?.scheduleFade() }
        marksBoard?.gone = { [weak self] in self?.marking = false; self?.sheet?.unmarked(); self?.watchEscape() }
        panel?.install(Pill(model: model)); panel?.keys = { [weak self] in self?.key($0) ?? false }
        panel?.keyboardChanged = { [weak self] on in self?.model.hasKeyboard = on; if !on { DispatchQueue.main.async { self?.lostKeyboard() } } }
        panel?.dismissed = { [weak self] in self?.dismiss() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.desk.refuse() }
        }
    }

    // MARK: StatePresenter
    public func show(_ new: GlideState) {
        if case .approval = new { return } // only ask() can open a question, so there is always someone waiting for the answer
        if desk.pending != nil {
            switch new {
            case .thinking, .acting: state = new; return // progress waits behind the question
            default: state = new; desk.refuse(); return  // refuse() refreshes
            }
        }
        if case .listening = new { typing = false; begin() }
        switch state { case .thinking, .acting: break; default: if case .thinking = new { begin() } }        // the first sign of a new request
        state = new
        switch new {
        case .done: refresh(); signNow()
        case .thinking, .acting: signature?.end(); refresh()
        default: unsign(); refresh()
        }
    }
    /// A new request: what the last one left on screen goes.
    private func begin() { halted = false; unsign(); endLesson(); pointer?.forget() }
    private func unsign() { owed = nil; signature?.end() }

    // MARK: Teaching marks. They are the answer itself, so they show even when the pointer is switched off.
    public func mark(_ marks: [ScreenMark]) {
        guard !marks.isEmpty, desk.pending == nil, !halted else { return clearMarks() }
        unsign(); marking = true; pointer?.clear(); drawMarks(marks); sheet?.marked(marks); watchEscape()
        if marking, panel != nil, NSWorkspace.shared.isVoiceOverEnabled { say(marks.prefix(MarkPlan.most).map { "\($0.number). \(MarkPlan.short($0.label))" }.joined(separator: ". "), high: false) }
    }
    public func clearMarks() { guard marking else { return }; marking = false; sheet?.unmarked(); marksBoard?.clear(); watchEscape() }
    /// Free strokes, under the same rules as marks.
    public func draw(_ strokes: [ScreenStroke]) {
        guard !strokes.isEmpty, desk.pending == nil, !halted else { return }
        unsign(); marking = true; pointer?.clear(); drawStrokes(strokes); watchEscape()
    }

    // MARK: Signature
    /// May come just before or just after the Done message. It is drawn only while that message shows.
    public func celebrate(steps: Int, seconds: Double) {
        guard steps >= 3, (0..<1e6).contains(seconds), settings.values.showPointer, !halted, desk.pending == nil, !typing else { return }
        owed = (steps, seconds, desk.clock()); signNow()
    }
    private func signNow() {
        guard case .done = state, model.content.kind == .done, let o = owed else { return }
        owed = nil; if !halted, desk.clock() - o.at < 2 { sign(o.steps, o.seconds) }
    }
    /// The pill itself, without the room for its shadow. Cocoa coordinates.
    private var pillFrame: CGRect? { panel.flatMap { $0.isVisible ? $0.frame.insetBy(dx: PillPanel.rim, dy: PillPanel.rim) : nil } }
    public func point(at rect: CGRect?) {
        guard settings.values.showPointer, let rect else { pointer?.clear(); return }
        pointer?.look = settings.values.appearance.ns; pointer?.point(atAX: rect, from: panel?.lineStart)
    }

    /// A step without a place on screen: the circle waits where it is.
    public func rest() { pointer?.rest() }
    /// The user stopped the work, by the button, the menu or Escape twice. Nothing of it is pointed out or signed any more.
    public func stopped() { halted = true; unsign(); endLesson() }

    /// While Skyglide reads or waits for a page, the circle moves over the window in front. Nothing is pressed.
    public func wander() {
        guard settings.values.showPointer, desk.pending == nil, let pointer, !pointer.isWandering else { return }
        pointer.look = settings.values.appearance.ns
        let me = ProcessInfo.processInfo.processIdentifier
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for w in list where w[kCGWindowLayer as String] as? Int == 0 && w[kCGWindowOwnerPID as String] as? Int32 != me {
            guard let b = w[kCGWindowBounds as String] as? [String: CGFloat], let r = CGRect(dictionaryRepresentation: b as CFDictionary), r.width > 240, r.height > 200 else { continue }
            return pointer.wander(overAX: r)
        }
    }

    // MARK: ApprovalPresenter
    public func ask(_ card: ApprovalCard) async -> Bool {
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
                guard !Task.isCancelled, panel == nil || !NSScreen.screens.isEmpty else { return c.resume(returning: false) }
                switch state { case .thinking, .acting: break; default: state = .hidden }
                desk.open(card, id: id) { [weak self] yes in c.resume(returning: yes); self?.refresh() }
                typing = false; unsign(); endLesson(); pointer?.clear(); refresh()
            }
        } onCancel: { Task { @MainActor in self.desk.refuse(id) } }
    }

    // MARK: Actions the app can call
    /// Hides everything. An open question is answered with no.
    public func dismiss() { typing = false; state = .hidden; unsign(); endLesson(); if desk.pending != nil { desk.refuse() } else { refresh() } }
    /// One line to type a request. This is the only call that takes the keyboard by itself.
    public func startTyping() {
        guard desk.pending == nil else { return takeKeyboard() }
        if !typing { answering = question }; unsign(); typing = true; model.typingToken += 1; refresh(); panel?.takeKeyboard()
    }
    /// A keyboard path to an open question, for the menu bar or a shortcut.
    public func takeKeyboard() { if model.content.kind.open || typing { panel?.takeKeyboard() } }
    /// Call on the first Escape while working. The Stop button then says that one more stops.
    public func showEscapeHint() {
        guard model.content.kind.running else { return }
        model.escapeOnce = true; escReset?.cancel()
        escReset = Task { [weak self] in try? await Task.sleep(for: .milliseconds(800)); if !Task.isCancelled { self?.model.escapeOnce = false } }
    }

    // MARK: Inside
    func press(_ b: PillButton) {
        guard live else { return } // the pill may still be fading out
        // Skyglide can click for the user. It must never be able to click its own answer.
        if let e = NSApp?.currentEvent?.cgEvent, e.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid()), b != .refuse, b != .stop { return }
        let ready = desk.clock() - shownAt >= ApprovalDesk.armingDelay
        switch b {
        case .confirm: desk.confirm()
        case .refuse: desk.refuse()
        case .option(let i): guard ready, model.content.options.indices.contains(i) else { return }
            let o = model.content.options[i]; answering = question; state = .hidden; refresh(); onOption(o)
        case .close: state = .hidden; refresh(); onClose()
        case .stop: stopped(); onStop()
        case .undo: unsign(); onUndo()       // nothing is signed that is being taken back
        }
    }
    private func submit(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines); guard typing, !t.isEmpty else { return }
        typing = false; model.draft = ""; begin(); state = .thinking(t); refresh(); onSubmit(t)      // what was there before does not flash up again
    }
    /// The user clicked into another app. The line goes, and what was typed is there again when it is opened the next time.
    func lostKeyboard() { guard typing, panel?.isKeyWindow != true else { return }; typing = false; refresh() }
    /// Returns true when the key was used.
    func key(_ e: PillKey) -> Bool {
        if e == .escape {
            let had = holdsEscape; endLesson()
            if desk.pending != nil { desk.refuse() } else if typing { typing = false; refresh() }
            else if model.content.kind == .help { press(.close) } else { return had }
            return true
        }
        guard model.content.kind.open else { return false }
        switch e {
        case .next: model.moveFocus(1)
        case .previous: model.moveFocus(-1)
        case .scroll(let d): panel?.scrollRows(d)
        case .space: if desk.clock() - shownAt >= ApprovalDesk.armingDelay, let f = model.focus { press(f) }
        // Return is easy to hit by habit, so it never says yes to an approval.
        case .enter: if desk.clock() - shownAt >= ApprovalDesk.armingDelay, let f = model.focus, f != .confirm { press(f) }
        case .escape: break
        }
        return true
    }

    func refresh() {
        let l = settings.values.language
        let new = desk.pending.map { PillContent(.approval($0.card), l) } ?? (typing ? .typing : PillContent(state, l, hearing: isHearing))
        if new.kind == .thinking { pointer?.park() } else if new.kind != .acting { pointer?.clear() }
        guard new.kind != .hidden else {
            guard live else { return }
            live = false; card = nil; spoken = ""; watchEscape(); fade?.cancel(); model.focus = nil; onApprovalChange(false)
            if let panel { panel.hide { [weak self] in if self?.live == false { self?.model.content = PillContent() } } } else { model.content = PillContent() }
            return
        }
        let old = live ? model.content : PillContent(), appeared = !live
        live = true; model.language = l
        if model.content != new { model.content = new }
        if new.kind != old.kind || new.line != old.line || new.options != old.options || card != desk.pending?.id {
            shownAt = desk.pending?.shownAt ?? desk.clock(); model.focus = new.firstFocus
        }
        card = desk.pending?.id
        if !new.kind.running { model.escapeOnce = false }
        watchEscape()
        if appeared || old.kind != new.kind || new.kind.open || new.kind == .done {
            panel?.appearance = settings.values.appearance.ns
            panel?.present(height: new.kind.open || new.kind == .done ? nil : Pill.compact, mayTakeKeys: new.kind.open || new.kind == .typing, newPlace: appeared || new.kind == .listening)
        }
        onApprovalChange(desk.pending != nil)
        announce(new, l); scheduleFade()
    }
    /// Escape is only taken from the user's app while it has something to close here.
    var holdsEscape: Bool { sheet?.isBeside == true ? sheet?.takesEscape == true : marking }
    private func watchEscape() { if holdsEscape || (live && model.content.kind.open) { escape.start { [weak self] in _ = self?.key(.escape) } } else { escape.stop() } }
    private func scheduleFade() {
        fade?.cancel(); guard model.content.kind == .done, desk.pending == nil, !typing, !hovering else { return }
        let s = NSWorkspace.shared.isVoiceOverEnabled ? linger.voiceOver : model.content.canUndo ? linger.undo : linger.plain + min(6, max(0, Double(model.content.line.count - 40)) / 20)     // longer answers stay longer
        fade = Task { [weak self] in
            try? await Task.sleep(for: .seconds(s)); guard !Task.isCancelled, let self, case .done = self.state else { return }
            self.state = .hidden; self.refresh()
        }
    }
    /// The words are never read back while the user is speaking them.
    private func announce(_ c: PillContent, _ l: Language) {
        guard c.kind != .typing else { return }
        let rows = c.rows.map { "\($0.label): \($0.value)" }
        let text = ([c.word?(l)].compactMap { $0 } + (c.kind == .listening ? [] : [c.line] + rows + [c.detail].compactMap { $0 })).joined(separator: ". ")
        guard text != spoken else { return }; spoken = text
        guard panel != nil, NSWorkspace.shared.isVoiceOverEnabled else { return }
        say(text, high: c.kind.open)
    }
    private func say(_ text: String, high: Bool) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: (high ? NSAccessibilityPriorityLevel.high : .medium).rawValue])
    }
}

enum PillKey: Equatable {
    case next, previous, scroll(CGFloat), space, enter, escape
    init?(_ e: NSEvent) {
        switch Int(e.keyCode) {
        case kVK_Tab: self = e.modifierFlags.contains(.shift) ? .previous : .next
        case kVK_RightArrow: self = .next
        case kVK_LeftArrow: self = .previous
        case kVK_DownArrow: self = .scroll(48)
        case kVK_UpArrow: self = .scroll(-48)
        case kVK_PageDown: self = .scroll(200)
        case kVK_PageUp: self = .scroll(-200)
        case kVK_Space: self = .space
        case kVK_Return, kVK_ANSI_KeypadEnter: self = .enter
        case kVK_Escape: self = .escape
        default: return nil
        }
    }
}

/// Escape for an open question, even though the pill does not hold the keyboard. Registered only while a card is up.
@MainActor final class EscapeKey {
    private var hot: EventHotKeyRef?, handler: EventHandlerRef?, action: () -> Void = {}
    private static let sign: OSType = 0x474C4544 // GLED
    func start(_ f: @escaping () -> Void) {
        action = f; guard hot == nil else { return }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetEventDispatcherTarget(), { _, e, me in
                var id = EventHotKeyID()
                GetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                guard id.signature == 0x474C4544, let me else { return OSStatus(eventNotHandledErr) }
                MainActor.assumeIsolated { Unmanaged<EscapeKey>.fromOpaque(me).takeUnretainedValue().action() }
                return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        RegisterEventHotKey(UInt32(kVK_Escape), 0, EventHotKeyID(signature: Self.sign, id: 1), GetEventDispatcherTarget(), 0, &hot)
    }
    func stop() { if let hot { UnregisterEventHotKey(hot) }; hot = nil }
    deinit { if let hot { UnregisterEventHotKey(hot) }; if let handler { RemoveEventHandler(handler) } }
}
