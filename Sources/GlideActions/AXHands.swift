import AppKit
import ApplicationServices
import Carbon.HIToolbox
import GlideKit

/// Acts in the background through public API. Only `switchTo` brings an app forward. Drags, clicks at a place and hovers are the exception: they use the real pointer and give it back.
/// Summaries describe what was observed. When an app gives no way to confirm, the summary says "sent", not "done".
public final class AXHands: Hands, @unchecked Sendable {
    private enum Undo { case text(ElementStore.Handle, app: AppRef, old: String, wrote: String), files(FileUndo), cannot(String) }
    private let eyes: AXEyes, stop: StopSignal, files: FileHands
    private let queue = DispatchQueue(label: "glide.hands", qos: .userInitiated)     // one action at a time
    private var steps: [Undo] = []                                                  // queue only, newest last
    private var picked: (task: UUID, options: [AXUIElement])?                       // queue only: options of a page's list that one task has clicked
    private var away: (home: CGPoint, left: CGPoint)?                               // queue only: where the user had the pointer, and where a hover left it
    private let taps = TapLine()                                                    // queue only

    /// - Parameters:
    ///   - eyes: the same instance that made the snapshots. It holds the live elements and the blocked app rule.
    ///   - extraFileRoots: folders outside the home folder where file actions are allowed. Meant for tests.
    public init(eyes: AXEyes, stop: StopSignal, extraFileRoots: [URL] = []) {
        self.eyes = eyes; self.stop = stop; files = FileHands(paths: PathGuard(extraRoots: extraFileRoots))
    }

    public func perform(_ action: AuthorizedAction) async throws -> ActionResult {
        try await onQueue {
            do { return try self.performNow(action) } catch let e as GlideError { throw e } catch { return self.fail(error.localizedDescription) }   // disk errors
        }
    }
    public func undoLast() async throws -> ActionResult { try await onQueue { try self.undoNow() } }
    public func target(of action: Action, in snapshot: Snapshot?) async -> CGRect? { try? await onQueue { self.targetNow(action, snapshot) } }

    private func onQueue<T>(_ f: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { c in queue.async { c.resume(with: Result { try f() }) } }
    }
    private func checkStop() throws { if stop.isStopped { throw GlideError.stopped } }

    // MARK: Behind the user's back
    static let needsScreen = "This step needs the mouse, so it cannot be done in the background. Ask again without “in the background”"
    /// A background task and the user in one app at the same time: a key would land in what the user is typing. It waits for a pause of theirs, half a minute at most.
    private func share(_ a: AuthorizedAction) throws {
        switch a.action {
        case .press, .setText, .appendText, .replaceText, .key, .menu, .scroll, .point, .drag: break
        default: return
        }
        guard let app = a.app ?? a.snapshot?.app else { return }
        func busy() -> Bool {
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.pid else { return false }
            return [CGEventType.keyDown, .leftMouseDown, .mouseMoved, .scrollWheel].contains { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) < 1.5 }
        }
        let end = Date().addingTimeInterval(30)
        while busy() { try checkStop(); guard Date() < end else { throw GlideError.unsupported("You are working in \(app.name), and this task needs it too") }; usleep(100_000) }
    }
    /// Some apps come forward by themselves when they open. The one the user was in goes back in front.
    private func stayBehind(_ was: NSRunningApplication?, _ pid: pid_t) {
        guard let was, was.processIdentifier != pid else { return }
        let home = was.processIdentifier
        // Watched from the side, so the task does not wait for it.
        Task.detached {
            for _ in 0..<30 {
                if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid {
                    // A click of the user on that app is their own wish.
                    if CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .leftMouseDown) > 0.5 { NSRunningApplication(processIdentifier: home)?.activate(); _ = AX.set(AX.app(home), kAXFrontmostAttribute, kCFBooleanTrue) }
                    return
                }
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
        }
    }
    private func moved(to pid: pid_t) { if let r = NSRunningApplication(processIdentifier: pid).flatMap(AXEyes.ref) { Backstage.shared.move(to: r) } }

    // MARK: Dispatch
    private func performNow(_ a: AuthorizedAction) throws -> ActionResult {
        try checkStop()
        if Backstage.shared.isOn { try share(a) }
        switch a.action {
        case .press(let id): return try press(id, a)
        case .setText(let id, let s): return try write(id, a) { _ in s }
        case .appendText(let id, let s): return try write(id, a) { $0 + s }
        case .replaceText(let id, let old, let new):
            guard !old.isEmpty else { throw GlideError.unsupported("Nothing to replace") }
            return try write(id, a) { now in
                guard now.contains(old) else { throw GlideError.notFound("“\(old.prefix(60))”") }
                return now.replacingOccurrences(of: old, with: new)
            }
        case .scroll(let id, let lines): return try scroll(id, lines, a)
        case .key(let k): return try key(k, a)
        case .drag(let from, let to, let what): return try drag(from, to, what, a)
        case .point: throw GlideError.unsupported("A place in a window has to be looked at again first")       // PictureHands does that, then calls `point`
        case .menu(let path): return try menu(path, a)
        case .openApp(let n): return try open(n, forward: false)
        case .switchTo(let n): return try open(n, forward: true)
        case .openURL(let u): return try BrowserPage.of(u).map { try own($0, nil) } ?? openURL(u)
        case .openLink(let u, let app): return try BrowserPage.of(u).map { try own($0, app) } ?? openURL(u, in: app)
        case .openSettings(let n): return try openSettings(n)
        case .moveFiles(let pattern, let from, let to): return remember(try files.move(pattern: pattern, from: from, to: to) { stop.isStopped })
        case .newFolder(let p): return remember(try files.newFolder(p))
        case .trash(let p): return remember(try files.trash(p))
        }
    }
    /// An action that changed nothing leaves the earlier undo in place.
    private func remember(_ r: (ActionResult, FileUndo?)) -> ActionResult {
        if let u = r.1 { push(.files(u)) }
        return r.0
    }
    /// Every action that did something leaves one entry, also the ones that cannot be undone, so undo never skips a step.
    private func push(_ u: Undo) { steps.append(u); if steps.count > 50 { steps.removeFirst() } }

    // MARK: Elements
    private func app(_ a: AuthorizedAction) throws -> AppRef {
        guard let app = a.app ?? a.snapshot?.app else { throw GlideError.notFound("App") }
        try eyes.verify(app)
        return app
    }

    /// The element the user saw, or nothing. Same app, same role, same label, same row, read again right now.
    private func live(_ id: Int, _ snapshot: Snapshot?, app: AppRef) throws -> (ElementStore.Handle, RawElement) {
        let gone = GlideError.notFound("e\(id)")
        guard let snapshot, snapshot.app.pid == app.pid, let seen = snapshot.elements.first(where: { $0.id == id }),
              let h = eyes.store.handle(id), h.pid == app.pid, h.name == seen.role, h.label == seen.label else { throw gone }
        guard let raw = RawElement(h.element), raw.role == h.axRole else { throw gone }
        let rowNow = { (e: AXUIElement) -> String? in var w = Walker(maxNodes: 200, budget: 0.3); return w.walk(e).map(Walker.rowLabel) }
        let label = h.name == "row" ? rowNow(h.element) : h.name == "option" ? raw.optionLabel : raw.label()
        guard label == h.label else { throw gone }
        guard !raw.isSecure(label: h.label) else { throw GlideError.unsupported("Skyglide does not touch password fields") }
        if let row = h.row, rowNow(row.element) != row.label { throw gone }              // lists reuse their cells
        // Two elements that look the same: accept only the one that has not moved.
        if let f = seen.frame, snapshot.elements.contains(where: { $0.id != id && $0.role == seen.role && $0.label == seen.label }),
           let now = raw.frame, abs(now.midX - f.midX) > 4 || abs(now.midY - f.midY) > 4 { throw gone }
        return (h, raw)
    }

    private func wait(_ seconds: Double, until done: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while true { if done() { return true }; if Date() > end { return false }; usleep(8_000) }
    }
    private func fail(_ s: String) -> ActionResult { ActionResult(ok: false, summary: s, canUndo: false) }

    /// `cannotComplete` right after a good read means the app took the press and is busy with it: an open menu or a dialog.
    private func send(_ e: AXUIElement, _ action: String, _ what: String) throws -> ActionResult? {
        try checkStop()
        let r = AXUIElementPerformAction(e, action as CFString)
        if r != .invalidUIElement, r != .actionUnsupported { push(.cannot(what)) }
        switch r {
        case .success: return nil
        case .cannotComplete: return ActionResult(ok: true, summary: "\(what), the app has not answered yet", canUndo: false)
        case .invalidUIElement: throw GlideError.notFound(what)
        case .actionUnsupported: throw GlideError.unsupported(what)
        case let e: return fail("\(what) failed (\(e.rawValue))")
        }
    }

    // MARK: Press
    private func press(_ id: Int, _ a: AuthorizedAction) throws -> ActionResult {
        var (h, raw) = try live(id, a.snapshot, app: app(a))
        let name = h.label.isEmpty ? h.name : h.label
        if !raw.enabled {
            // Pages often wake a button a moment later. It is then checked again from the start: it must still be the same button.
            // One that is gone ends the wait too, and is then reported as gone.
            let news = wait(1.5) {
                var v: CFTypeRef?
                let r = AXUIElementCopyAttributeValue(h.element, kAXEnabledAttribute as CFString, &v)
                return stop.isStopped || r == .invalidUIElement || (v as? NSNumber)?.boolValue == true
            }
            try checkStop()
            if news { (h, raw) = try live(id, a.snapshot, app: app(a)) }
            guard raw.enabled else { return fail("\(name) is disabled") }
        }
        if h.name == "row" {
            try checkStop(); push(.cannot("Selected \(name)"))
            _ = AX.set(h.element, kAXSelectedAttribute, kCFBooleanTrue)
            let ok = wait(0.25) { AX.bool(h.element, kAXSelectedAttribute) == true }
            if ok { return ActionResult(ok: true, summary: "Selected \(name)", canUndo: false) }
            // A row of a page is seldom something to select. It opens on a click, so PictureHands makes one.
            guard h.web else { return fail("\(name) could not be selected") }
            _ = steps.popLast()
            if AX.actions(h.element).contains(kAXPressAction) { return try send(h.element, kAXPressAction, "Pressed \(name)") ?? ActionResult(ok: true, summary: "Pressed \(name)", canUndo: false) }
            return fail("\(name) \(Self.noPress)")
        }
        // An option of a list on a page says itself whether it is chosen. A list that is only drawn as one takes a press.
        if h.name == "option", AX.settable(h.element, kAXSelectedAttribute) {
            if raw.selected { return ActionResult(ok: true, summary: "\(name) is already selected", canUndo: false) }
            try checkStop(); push(.cannot("Selected \(name)"))
            _ = AX.set(h.element, kAXSelectedAttribute, kCFBooleanTrue)
            return wait(0.5) { AX.bool(h.element, kAXSelectedAttribute) == true } ? ActionResult(ok: true, summary: "Selected \(name)", canUndo: false) : fail("\(name) could not be selected")
        }
        if raw.isTextInput {
            try checkStop(); push(.cannot("Put the cursor in \(name)"))
            _ = AX.set(h.element, kAXFocusedAttribute, kCFBooleanTrue)
            let ok = wait(0.25) { AX.bool(h.element, kAXFocusedAttribute) == true }
            return ok ? ActionResult(ok: true, summary: "Put the cursor in \(name)", canUndo: false) : fail("\(name) did not take the cursor")
        }
        let can = AX.actions(h.element), open = h.web && h.name == "disclosure" ? AX.bool(h.element, "AXExpanded") : nil
        // Chrome does not offer "press" on what is inside a page, and says yes to it without doing anything.
        if !can.contains(kAXPressAction), a.snapshot?.elements.first(where: { $0.id == id })?.isWeb == true { return try pressInPage(h, raw, name, open: open, app: app(a)) }
        guard let act = [kAXPressAction, kAXPickAction, kAXShowMenuAction].first(where: { can.contains($0) && ($0 != kAXShowMenuAction || h.name == "menubutton") }) else {
            throw GlideError.unsupported("\(name) \(Self.noPress)")
        }
        // Some engines report such a press at the corner of the window, and a box that closes on a press outside it is then gone. A key says no place.
        // Choosing the same button twice does no harm, so the press still follows when the key did nothing.
        if h.web, ["radio", "checkbox", "switch", "tab", "button", "menubutton", "link"].contains(h.name) {
            let tiny = h.name == "radio" && raw.frame.map({ $0.width <= 2 || $0.height <= 2 }) == true
            if tiny || Self.inBox(h.element) {
                let one = h.name == "radio" || h.name == "tab"
                if one, AX.text(raw.value) == "1" || raw.selected { push(.cannot("\(name) did not need a change")); return ActionResult(ok: true, summary: "\(name) is already selected", canUndo: false) }
                // For everything else a second press would undo the first, so it follows only when no key was sent.
                let r = try pressInPage(h, raw, name, open: nil, app: app(a))
                if h.name == "radio" ? r.summary.hasPrefix("Selected") : !r.summary.hasSuffix(Self.noPress) { return r }
            }
        }
        if h.name == "popup" || h.name == "menubutton" { AXUIElementSetMessagingTimeout(h.element, 0.4) }
        defer { AXUIElementSetMessagingTimeout(h.element, 0) }
        if let r = try send(h.element, act, "Pressed \(name)") { return r }
        if h.web { return outcome(h, raw, name, open: open) }
        if Self.toggles(h, raw) {
            let before = AX.text(raw.value)
            var now = before
            // Some answer late, and some ask first, in a sheet. Then the window with the keyboard is another one.
            func front() -> AXUIElement? { AX.element(AX.app(h.pid), kAXFocusedWindowAttribute) }
            let one = h.name == "tab" || h.name == "radio", was = front()
            let changed = wait(one ? 0.3 : 1.2) { now = AX.string(h.element, kAXValueAttribute); return now != before || stop.isStopped || !one && front().map { f in was.map { !CFEqual($0, f) } ?? false } == true } && now != before
            if h.name == "tab" || h.name == "radio" { return now == "1" ? ActionResult(ok: true, summary: "Selected \(name)", canUndo: false) : fail("\(name) was not selected") }
            guard changed else { return ActionResult(ok: true, summary: "Pressed \(name), no change seen yet", canUndo: false) }      // a second press could take back the first
            return ActionResult(ok: true, summary: "\(name) is now \(now == "1" ? "on" : now == "0" ? "off" : "changed")", canUndo: false)
        }
        return ActionResult(ok: true, summary: "Pressed \(name)", canUndo: false)
    }

    /// Inside a dialog drawn by the page. The window itself can be a dialog too, and that is not one of these.
    private static func inBox(_ e: AXUIElement) -> Bool {
        var at = AX.element(e, kAXParentAttribute)
        for _ in 0..<14 { guard let p = at, AX.string(p, kAXRoleAttribute) != kAXWindowRole else { return false }; if ["AXApplicationDialog", "AXDialog", "AXApplicationAlertDialog"].contains(AX.string(p, kAXSubroleAttribute) ?? "") { return true }
            if AX.string(p, kAXRoleAttribute) == "AXWebArea" { return false }; at = AX.element(p, kAXParentAttribute) }
        return false
    }
    private static func toggles(_ h: ElementStore.Handle, _ raw: RawElement) -> Bool { Role.toggles.contains(raw.role) || h.name == "switch" || h.name == "tab" }

    /// What a web control did after its press. Pages answer late, and a second press would take back the first,
    /// so silence is reported as a press without a visible change, never as a miss.
    /// - Parameter open: whether a part that folds was open before, for pages that say so apart from its value.
    private func outcome(_ h: ElementStore.Handle, _ raw: RawElement, _ name: String, open: Bool?) -> ActionResult {
        func ok(_ s: String) -> ActionResult { ActionResult(ok: true, summary: s, canUndo: false) }
        guard Self.toggles(h, raw) else { return ok("Pressed \(name)") }
        let one = h.name == "tab" || h.name == "radio", before = open.map { $0 ? "1" : "0" } ?? AX.text(raw.value) ?? (raw.selected ? "1" : "0")
        var now = before, gone = false
        _ = wait(1.2) {
            var v: CFTypeRef?
            switch AXUIElementCopyAttributeValue(h.element, (open == nil ? kAXValueAttribute : "AXExpanded") as CFString, &v) {
            case .success: now = AX.text(v) ?? now
            case .invalidUIElement: gone = true
            case .noValue where open == nil, .attributeUnsupported where open == nil: now = AX.bool(h.element, kAXSelectedAttribute).map { $0 ? "1" : "0" } ?? now
            default: break                                     // busy, ask again
            }
            return now != before || (one && now == "1") || gone || stop.isStopped
        }
        if one, now == "1" { return ok("Selected \(name)") }
        let (on, off) = h.name == "disclosure" ? ("open", "closed") : ("on", "off")
        if now != before { return ok("\(name) is now \(now == "1" ? on : now == "0" ? off : "changed")") }
        return ok(gone ? "Pressed \(name), the page has redrawn it" : "Pressed \(name), no change seen yet")
    }

    /// What a keyboard user does: move to the item, then Return for a link or Space for a control. Works behind other windows and leaves the pointer alone.
    /// The key is sent only when the page confirms that this very item holds the focus.
    private func pressInPage(_ h: ElementStore.Handle, _ raw: RawElement, _ name: String, open: Bool?, app: AppRef) throws -> ActionResult {
        let e = h.element, role = h.name
        try checkStop()
        // Safari folds a part from the box around its title, never from the title itself.
        if role == "disclosure", let open, let box = AX.element(e, kAXParentAttribute), AX.string(box, kAXSubroleAttribute) == "AXDetails", AX.settable(box, "AXExpanded") {
            push(.cannot("Pressed \(name)"))
            _ = AX.set(box, "AXExpanded", open ? kCFBooleanFalse : kCFBooleanTrue)
            return outcome(h, raw, name, open: open)
        }
        // The key goes to the app's active window, so that has to be the one with this page in it.
        if let w = AX.element(e, kAXWindowAttribute), AX.element(AX.app(app.pid), kAXFocusedWindowAttribute).map({ CFEqual($0, w) }) != true {
            _ = AXUIElementPerformAction(w, kAXRaiseAction as CFString); _ = AX.set(w, kAXMainAttribute, kCFBooleanTrue)
            _ = wait(0.4) { AX.element(AX.app(app.pid), kAXFocusedWindowAttribute).map { CFEqual($0, w) } == true }
        }
        _ = AXUIElementPerformAction(e, "AXScrollToVisible" as CFString)
        _ = AX.set(e, kAXFocusedAttribute, kCFBooleanTrue)
        let focused = wait(0.4) { AX.bool(e, kAXFocusedAttribute) == true }
        let holds = focused && wait(0.4) { AX.element(AX.app(app.pid), kAXFocusedUIElementAttribute).map { CFEqual($0, e) } == true }
        if holds {
            let source = CGEventSource(stateID: .privateState), code: CGKeyCode = role == "link" ? 36 : 49
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true), let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false) else { return fail("Could not press \(name)") }
            down.flags = []; up.flags = []
            try checkStop(); push(.cannot("Pressed \(name)"))
            down.postToPid(app.pid); up.postToPid(app.pid)
            return outcome(h, raw, name, open: open)
        }
        return fail("\(name) \(Self.noPress)")
    }
    /// The last way for a link that takes neither a key nor a click: it still knows where it leads. A link to the page it is on is a button, and opening that page again would lose what is in it.
    func openAddress(_ a: AuthorizedAction) async throws -> ActionResult? {
        guard case .press(let id) = a.action else { return nil }
        return try await onQueue {
            let app = try self.app(a), (h, _) = try self.live(id, a.snapshot, app: app)
            guard h.web, h.name == "link", let s = AX.url(h.element), let u = Self.webURL(s), u.scheme != "mailto", !Self.isSamePage(s, Self.page(of: h.element)),
                  let home = NSRunningApplication(processIdentifier: app.pid)?.bundleURL else { return nil }
            return try self.openLink(u, "Opened \(h.label.isEmpty ? h.name : h.label)", with: home)
        }
    }
    private static func page(of e: AXUIElement) -> String? {
        var at: AXUIElement? = e, out: String?
        for _ in 0..<60 { guard let x = at else { break }; if AX.string(x, kAXRoleAttribute) == "AXWebArea" { out = AX.url(x); break }; at = AX.element(x, kAXParentAttribute) }
        return out
    }
    /// The same address but for what follows the #.
    static func isSamePage(_ a: String, _ b: String?) -> Bool {
        func bare(_ s: String) -> Substring { s.prefix { $0 != "#" } }
        guard let b, !b.isEmpty else { return a.hasSuffix("#") }
        return bare(a) == bare(b)
    }

    // MARK: Text
    private func write(_ id: Int, _ a: AuthorizedAction, _ make: (String) throws -> String) throws -> ActionResult {
        let app = try app(a), (h, raw) = try live(id, a.snapshot, app: app), name = h.label.isEmpty ? "the text" : h.label
        if Role.dials.contains(h.name) { return try turn(h, raw, name, app, a.action) }
        if h.name == "date" { return try typeDate(h, raw, name, app, a.action) }
        guard raw.isTextInput else { throw GlideError.unsupported("\(name) is not a text field") }
        guard raw.enabled else { return fail("\(name) is disabled") }
        if LongText.isShell(app.bundleID) { return try typeLine(try make(""), into: h, app) }
        let old = AX.text(raw.value) ?? "", new = try make(old)
        if new == old { push(.cannot("\(name) did not need a change")); return ActionResult(ok: true, summary: "\(name) already says that", canUndo: false) }
        try checkStop()
        let now = put(new, over: old, in: h)
        guard now == new else {
            if now == old { return fail("\(name) did not change") }
            // Something landed, but not what was asked: formatting, a length limit, autocorrect. Say so, and let undo restore it.
            push(now.map { .text(h, app: app, old: old, wrote: $0) } ?? .cannot("Changed \(name)"))
            return ActionResult(ok: false, summary: "\(name) now holds something else than asked", canUndo: now != nil)
        }
        push(.text(h, app: app, old: old, wrote: new))
        return ActionResult(ok: true, summary: "Changed \(name)", canUndo: true)
    }

    /// One line at the prompt of a terminal, with the keyboard, to that app only. Never the Return that runs it.
    private func typeLine(_ text: String, into h: ElementStore.Handle, _ app: AppRef) throws -> ActionResult {
        guard let line = Self.shellLine(text) else { return fail("Only one short line can be typed in a terminal at a time") }
        // The keys go where that app's own cursor is, which must be this text and nothing that hides what is typed.
        guard !IsSecureEventInputEnabled() else { throw GlideError.unsupported("Skyglide does not type while a password is asked for") }
        func here() -> Bool { AX.element(AX.app(app.pid), kAXFocusedUIElementAttribute).map { CFEqual($0, h.element) } ?? false }
        if !here() { _ = AX.set(h.element, kAXFocusedAttribute, kCFBooleanTrue); guard wait(0.3, until: here) else { return fail("Another window or tab of \(app.name) has the cursor") } }
        let before = AX.string(h.element, kAXValueAttribute) ?? "", source = CGEventSource(stateID: .privateState)
        push(.cannot("Typed in \(app.name)"))
        for piece in Self.shellPieces(line) {
            try checkStop()
            guard here(), let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true), let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else { return fail("The cursor left the line before it was typed to the end") }
            for e in [down, up] { e.flags = []; e.keyboardSetUnicodeString(stringLength: piece.count, unicodeString: piece); e.postToPid(app.pid) }
            usleep(4_000)
        }
        // Only what can be read back counts as typed.
        let arrived = wait(1) { let v = AX.string(h.element, kAXValueAttribute) ?? ""; return v != before && Self.shellEnd(v).hasSuffix(Self.shellEnd(line)) }
        return arrived ? ActionResult(ok: true, summary: "Typed at the prompt", canUndo: false) : fail("The line did not arrive at the prompt as written")
    }

    /// Writes and reads back. Returns what the field holds at the end.
    /// Text areas get only the changed part, typed over a selection, so the rest keeps its formatting.
    /// Web fields take a value only once focused, and apply it a moment later. That focus stays inside the app.
    private func put(_ new: String, over old: String, in h: ElementStore.Handle) -> String? {
        let e = h.element, patience = h.web ? 0.8 : 0.3
        func read() -> String? { AX.string(e, kAXValueAttribute) }
        func settle() -> String? { var v: String?; _ = wait(patience) { v = read(); return v == new }; return v }
        func byValue() -> Bool { AX.set(e, kAXValueAttribute, new as CFString) == .success }
        func bySelection() -> Bool {
            guard read() == old else { return false }
            let (range, insert) = Self.change(from: old, to: new)
            var r = CFRange(location: range.location, length: range.length)
            guard let v = AXValueCreate(.cfRange, &r), AX.set(e, kAXSelectedTextRangeAttribute, v) == .success else { return false }
            // Without this check a refused selection would insert the text at the user's cursor.
            var got = CFRange()
            guard let back = AX.value(e, kAXSelectedTextRangeAttribute), CFGetTypeID(back) == AXValueGetTypeID(), AXValueGetValue(back as! AXValue, .cfRange, &got),
                  got.location == r.location, got.length == r.length else { return false }
            return AX.set(e, kAXSelectedTextAttribute, insert as CFString) == .success
        }
        if h.web { _ = AX.set(e, kAXFocusedAttribute, kCFBooleanTrue); _ = wait(0.2) { AX.bool(e, kAXFocusedAttribute) == true } }
        let ways = h.axRole == "AXTextArea" && !h.web ? [bySelection, byValue] : [byValue, bySelection]
        var now: String? = old
        for way in ways where way() { now = settle(); if now != old { return now } }
        return now
    }

    /// A key goes to whatever has the app's cursor. An app that is not in front may not say what that is, but the element itself does.
    private func holds(_ e: AXUIElement, _ pid: pid_t) -> Bool { AX.element(AX.app(pid), kAXFocusedUIElementAttribute).map { CFEqual($0, e) } ?? (AX.bool(e, kAXFocusedAttribute) == true) }
    private func focus(_ e: AXUIElement, _ pid: pid_t) -> Bool { holds(e, pid) || AX.set(e, kAXFocusedAttribute, kCFBooleanTrue) == .success && wait(0.6, until: { holds(e, pid) }) }
    /// A date field of a page is made of parts, one for each number, and the cursor is always in one of them and never in the field itself.
    /// So the field has the cursor when a part of it has: one that says it belongs to it, or one that lies inside it. A password field never counts.
    private func holdsInside(_ e: AXUIElement, _ pid: pid_t) -> Bool {
        if holds(e, pid) { return true }
        guard let f = AX.element(AX.app(pid), kAXFocusedUIElementAttribute), let raw = RawElement(f), !raw.isSecure(label: raw.label()) else { return false }
        var at = AX.element(f, kAXParentAttribute)
        for _ in 0..<6 { guard let p = at else { break }; if CFEqual(p, e) { return true }; if AX.string(p, kAXRoleAttribute) == "AXWebArea" { break }; at = AX.element(p, kAXParentAttribute) }
        return Self.isPart(raw.role, raw.frame, of: RawElement(e)?.frame)
    }
    static func isPart(_ role: String, _ part: CGRect?, of whole: CGRect?) -> Bool {
        guard ["AXIncrementor", "AXStaticText", "AXGroup", "AXDateTimeArea"].contains(role), let part, let whole, part.width > 0, part.height > 0 else { return false }
        return whole.insetBy(dx: -2, dy: -2).contains(part)
    }
    private func focusInside(_ e: AXUIElement, _ pid: pid_t) -> Bool {
        holdsInside(e, pid) || AX.set(e, kAXFocusedAttribute, kCFBooleanTrue) == .success && wait(0.6, until: { holdsInside(e, pid) })
    }
    private static func tap(_ k: KeyStroke, _ pid: pid_t) {
        let source = CGEventSource(stateID: .privateState)
        for on in [true, false] { let ev = CGEvent(keyboardEventSource: source, virtualKey: k.code, keyDown: on); ev?.flags = k.flags; ev?.postToPid(pid) }
    }

    /// Typed part by part, as a person does, and read back. Only what the field then says counts as typed.
    private func typeDate(_ h: ElementStore.Handle, _ raw: RawElement, _ name: String, _ app: AppRef, _ a: Action) throws -> ActionResult {
        // Adding a date to a date is the same as setting it.
        let given: String? = switch a { case .setText(_, let s), .appendText(_, let s), .replaceText(_, _, let s): s; default: nil }
        guard let s = given, let m = DateKeys.moment(s), let (keys, order) = DateKeys.of(s) else { throw GlideError.unsupported("\(name) takes a date as 2027-01-31 or a time as 14:05") }
        guard raw.enabled else { return fail("\(name) is disabled") }
        try checkStop()
        if let f = DateField(h.element) { return try fill(f, m, name, h.pid) }
        guard focusInside(h.element, h.pid) else { return fail("\(name) did not take the cursor") }
        let old = AX.text(raw.value), strokes = try (["left", "left", "left"] + keys).map { try KeyStroke.parse($0) }
        push(.cannot("Typed into \(name)"))
        // The page may take the cursor away on the way. What is left then goes nowhere, and never into another field.
        for (i, k) in strokes.enumerated() { try checkStop(); if i > 0, !wait(0.2, until: { holdsInside(h.element, h.pid) }) { return fail("\(name) lost the cursor while \(s) was typed") }; Self.tap(k, h.pid); usleep(14_000) }
        var now: String?; let right = wait(0.6) { let v = AX.value(h.element, kAXValueAttribute); now = AX.text(v); return m.isSaid(by: v) ?? (now != nil && now != old) }
        guard right else { return fail("\(m.words) was typed into \(name) in the order \(order), but it does not say so. Its value is not known, so do not send or submit it") }
        return ActionResult(ok: true, summary: "Typed \(m.words) into \(name)" + (now.map { $0.contains(where: \.isNumber) ? ". It now says \(Clean.label($0))" : "" } ?? ""), canUndo: false)
    }
    private func fill(_ f: DateField, _ m: Moment, _ name: String, _ pid: pid_t) throws -> ActionResult {
        guard let all = f.wanted(m) else { return fail("\(name) has these parts: \(f.order). \(m.words) does not fit into it") }
        push(.cannot("Typed into \(name)"))
        // A page may draw its parts anew after each change, so they are found again every time.
        func part(_ k: DatePart) -> DateField.Part? { DateField(f.whole)?.parts.first { $0.kind == k } }
        func holds(_ k: DatePart, _ n: Int) -> Bool { part(k).map { DateField.holds($0) == n } ?? false }
        func right() -> Bool { let now = DateField(f.whole)?.parts ?? []; return all.allSatisfy { w in now.contains { $0.kind == w.part.kind && DateField.holds($0) == w.number } } }
        // Once more for what did not arrive, and no third time.
        for round in 0..<2 where round == 0 || !right() {
            for (old, number, keys) in all {
                let k = old.kind; if (round > 0 || number > 0 || k == .half) && holds(k, number) { continue }
                guard part(k) != nil else { return fail("The \(k.word) of \(name) is gone. Do not send or submit it like this") }
                func here() -> Bool { part(k).map { AX.bool($0.element, kAXFocusedAttribute) == true } ?? false && holdsInside(f.whole, pid) }
                // The part may be another object by now, and a page that is still busy may let go of the cursor once.
                func aim() -> Bool { (0..<2).contains { _ in here() || part(k).map { AX.set($0.element, kAXFocusedAttribute, kCFBooleanTrue) == .success } ?? false && wait(0.6, until: here) } }
                try checkStop()
                guard aim() else { return fail("The \(k.word) of \(name) did not take the cursor. Do not send or submit it like this") }
                // Letters typed within a second of each other are read as one word, so a half of the day that is still wrong is turned with the arrow instead.
                let turned = round > 0 && k == .half, strokes = try (turned ? ["up", "up"] : (round == 0 ? [] : ["delete"]) + keys.map(String.init)).map { try KeyStroke.parse($0) }
                let held = holds(k, number)
                // After the last digit some browsers go on to the next part. Before that the cursor must still be here, or the rest would land elsewhere.
                for (i, x) in strokes.enumerated() { try checkStop(); if i > 0, !here() { break }; Self.tap(x, pid); if turned, wait(0.2, until: { holds(k, number) }) { break }; usleep(14_000) }
                // A 0 typed over a 0 changes nothing that can be seen, so the digits may still be on their way. The next part waits until the cursor went on, or long enough.
                _ = held ? wait(0.3) { !here() } : wait(0.4) { holds(k, number) }
            }
        }
        guard wait(0.3, until: right) else { return fail("\(m.words) did not arrive in \(name): it says \(DateField(f.whole).map(\.text).flatMap { $0.isEmpty ? nil : $0 } ?? "nothing whole"). Do not send or submit it like this") }
        // An empty number says 0 as well. Where a 0 was wanted, the whole field must say the same, once nothing in it is empty.
        let whole = f.parts.allSatisfy { p in all.contains { $0.part.kind == p.kind } }
        if whole, all.contains(where: { $0.number == 0 && $0.part.kind != .half }), !wait(0.4, until: { m.isSaid(by: AX.value(f.whole, kAXValueAttribute)) ?? true }) { return fail("\(m.words) was typed into \(name), but it does not say so. Do not send or submit it like this") }
        return ActionResult(ok: true, summary: "Typed \(m.words) into \(name) and read it back" + (whole ? "" : ". Still open in it: \(f.parts.map(\.kind).filter { k in !all.contains { $0.part.kind == k } }.map(\.word).joined(separator: ", "))"), canUndo: false)
    }

    // MARK: Sliders and spinners
    private static func number(_ s: String) -> Double? { Double(s.trimmingCharacters(in: CharacterSet(charactersIn: " %\u{A0}\u{202F}")).replacingOccurrences(of: ",", with: ".")).flatMap { $0.isFinite ? $0 : nil } }
    /// Many controls keep a rounded number: 0.73 comes back as 0.7300000190734863.
    private static func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) <= 1e-6 * max(0.01, abs(b)) } ?? false }
    private func turn(_ h: ElementStore.Handle, _ raw: RawElement, _ name: String, _ app: AppRef, _ a: Action) throws -> ActionResult {
        guard case .setText(_, let s) = a, var goal = Self.number(s) else { throw GlideError.unsupported("\(name) takes one number, with set") }
        guard raw.enabled else { return fail("\(name) is disabled") }
        guard let old = AX.text(raw.value), let was = Self.number(old) else { return fail("\(name) does not say where it stands") }
        // Its ends first: "50" on a slider from 0 to 1 would otherwise put it at full.
        if let lo = AX.string(h.element, kAXMinValueAttribute).flatMap(Self.number), let hi = AX.string(h.element, kAXMaxValueAttribute).flatMap(Self.number), hi > lo {
            if s.contains("%") { goal = lo + (hi - lo) * goal / 100 }
            guard goal >= lo, goal <= hi else { return fail("\(name) goes from \(Self.plain(lo)) to \(Self.plain(hi)), so it was left at \(old)") }
        }
        if Self.near(was, goal) { push(.cannot("\(name) did not need a change")); return ActionResult(ok: true, summary: "\(name) is already at \(old)", canUndo: false) }
        try checkStop()
        let now = dial(goal, h), said = now ?? "an unknown place"
        if now == old { return fail("\(name) did not move from \(old)") }
        push(now.map { .text(h, app: app, old: old, wrote: $0) } ?? .cannot("Moved \(name)"))
        let there = Self.near(now.flatMap(Self.number), goal)
        return ActionResult(ok: there, summary: there ? "\(name) is now at \(Self.plain(goal))" : "\(name) went to \(said), not \(s)", canUndo: now != nil)
    }
    private static func plain(_ d: Double) -> String { d == d.rounded() && abs(d) < 1e15 ? String(Int(d)) : String((d * 1e6).rounded() / 1e6) }
    /// Sets the number at once where the app allows it, else goes there step by step as the arrow keys would. Returns where it stands at the end.
    private func dial(_ goal: Double, _ h: ElementStore.Handle) -> String? {
        let e = h.element, text = Self.plain(goal), end = Date().addingTimeInterval(6)
        func now() -> Double? { AX.string(e, kAXValueAttribute).flatMap(Self.number) }
        if AX.settable(e, kAXValueAttribute) {       // a page takes the number as text, an app as a number
            let ways: [CFTypeRef] = h.web ? [text as CFString] : [goal as CFNumber]
            for v in ways where AX.set(e, kAXValueAttribute, v) == .success { if wait(h.web ? 0.4 : 0.2, until: { Self.near(now(), goal) }) { return AX.string(e, kAXValueAttribute) } }
        }
        // Chrome takes no number for a slider and moves it by a twentieth at a time, but its arrow keys move it by one real step. A page out of sight answers late.
        if h.web, focus(e, h.pid) { for way in [("up", "down"), ("right", "left")] {
            guard let k = try? (KeyStroke.parse(way.0), KeyStroke.parse(way.1)) else { break }
            func go(_ up: Bool, _ n: Int) -> Double? {
                let at = now(); var last = at, same = 0
                for _ in 0..<n where !stop.isStopped { Self.tap(up ? k.0 : k.1, h.pid) }
                guard wait(1, until: { now() != at }) else { return nil }
                _ = wait(1) { let v = now(); same = v == last ? same + 1 : 0; last = v; usleep(12_000); return same > (n > 1 ? 4 : 0) }
                return now()
            }
            var step = 0.0
            while let at = now(), !Self.near(at, goal), Date() < end, !stop.isStopped, holds(e, h.pid) {
                let n = step > 0 ? min(200, max(1, Int((abs(goal - at) / step).rounded(.down)))) : 1
                guard let new = go(goal > at, n), new != at else { break }
                step = abs(new - at) / Double(n)
                if n == 1, abs(goal - new) >= abs(goal - at) { _ = go(goal < at, 1); return AX.string(e, kAXValueAttribute) }      // the steps are too wide to land on it
            }
            if Self.near(now(), goal) { return AX.string(e, kAXValueAttribute) }
        } }
        while let at = now(), !Self.near(at, goal), Date() < end, !stop.isStopped {
            let up = goal > at, late = h.web ? 1 : 0.4
            guard AXUIElementPerformAction(e, (up ? kAXIncrementAction : kAXDecrementAction) as CFString) == .success, wait(late, until: { now() != at }), let new = now() else { break }
            if abs(goal - new) >= abs(goal - at) { _ = AXUIElementPerformAction(e, (up ? kAXDecrementAction : kAXIncrementAction) as CFString); _ = wait(late) { now() != new }; break }
        }
        return AX.string(e, kAXValueAttribute)
    }

    /// The smallest single replacement that turns one text into the other, in UTF-16 units, never cutting a character in half.
    static func change(from a: String, to b: String) -> (NSRange, String) {
        var i = a.startIndex, j = b.startIndex
        while i < a.endIndex, j < b.endIndex, a[i] == b[j], a[i].utf16.count == b[j].utf16.count { i = a.index(after: i); j = b.index(after: j) }
        var m = a.endIndex, n = b.endIndex
        while m > i, n > j {
            let p = a.index(before: m), q = b.index(before: n)
            guard a[p] == b[q], a[p].utf16.count == b[q].utf16.count else { break }
            m = p; n = q
        }
        return (NSRange(i..<m, in: a), String(b[j..<n]))
    }

    // MARK: Scroll
    /// Positive lines go down. 1000 or more means the very end, -1000 or less the very start.
    private func scroll(_ id: Int?, _ lines: Int, _ a: AuthorizedAction) throws -> ActionResult {
        let app = try app(a), toEdge = abs(lines) >= 1000
        guard lines != 0 else { return fail("Nothing to scroll") }
        var area: AXUIElement?, spot: CGRect?
        if let id {
            let (h, raw) = try live(id, a.snapshot, app: app)
            spot = raw.frame
            if h.web, let r = try scrollInside(h, raw, lines, toEdge, app) { return r }
            var e: AXUIElement? = h.element, hops = 0
            while let x = e, hops < 40 { if AX.string(x, kAXRoleAttribute) == "AXScrollArea" { area = x; break }; e = AX.element(x, kAXParentAttribute); hops += 1 }
        } else {
            guard let w = AX.window(of: AX.app(app.pid)) else { throw GlideError.notFound("\(app.name) window") }
            (area, spot) = Self.mainArea(w)
        }
        try checkStop()
        let way = toEdge ? (lines > 0 ? "to the end" : "to the start") : lines > 0 ? "down" : "up"
        push(.cannot("Scrolled \(way)"))
        if let area, let bar = AX.element(area, kAXVerticalScrollBarAttribute), let v = (AX.value(bar, kAXValueAttribute) as? NSNumber)?.doubleValue,
           let view = AX.frame(area), AX.settable(bar, kAXValueAttribute) {
            let content = AX.elements(area, kAXChildrenAttribute).filter { AX.string($0, kAXRoleAttribute) != "AXScrollBar" }.compactMap { AX.frame($0)?.height }.max() ?? 0
            let hidden = content - view.height
            if hidden > 1 {
                if (lines > 0 && v >= 0.999) || (lines < 0 && v <= 0.001) { return ActionResult(ok: true, summary: "Already at the \(lines > 0 ? "end" : "start")", canUndo: false) }
                let goal = toEdge ? (lines > 0 ? 1 : 0) : max(0, min(1, v + Double(lines) * 16 / hidden))
                if AX.set(bar, kAXValueAttribute, goal as CFNumber) == .success, wait(0.25, until: { (AX.value(bar, kAXValueAttribute) as? NSNumber)?.doubleValue != v }) {
                    return ActionResult(ok: true, summary: "Scrolled \(way)", canUndo: false)
                }
            }
        }
        // Web views often have no usable bar. The event goes to the app alone, so the real pointer stays where it is.
        guard let ev = CGEvent(scrollWheelEvent2Source: CGEventSource(stateID: .privateState), units: .line, wheelCount: 1, wheel1: toEdge ? (lines > 0 ? -30_000 : 30_000) : Int32(-lines), wheel2: 0, wheel3: 0) else { return fail("Could not scroll") }
        if let f = spot { ev.location = CGPoint(x: f.midX, y: f.midY) }
        ev.postToPid(app.pid)
        return ActionResult(ok: true, summary: "Sent scroll \(way) to \(app.name)", canUndo: false)
    }

    /// A text or a list that scrolls by itself inside a page. It has no scroll bar of its own to move, and a wheel event does not reach it behind other windows.
    /// Nil when it did not move, so the page around it is scrolled instead.
    private func scrollInside(_ h: ElementStore.Handle, _ raw: RawElement, _ lines: Int, _ toEdge: Bool, _ app: AppRef) throws -> ActionResult? {
        let e = h.element, down = lines > 0, way = toEdge ? (down ? "to the end" : "to the start") : down ? "down" : "up", done = ActionResult(ok: true, summary: "Scrolled \(way) in \(h.label.isEmpty ? h.name : h.label)", canUndo: false)
        if h.name == "textarea" {
            guard focus(e, app.pid) else { return nil }
            let k = try KeyStroke.parse(toEdge ? (down ? "cmd+down" : "cmd+up") : down ? "pagedown" : "pageup")
            try checkStop(); push(.cannot("Scrolled \(way)"))
            func top() -> CGFloat? {      // where the first letter stands, which moves with the text
                var r = CFRange(location: 0, length: 1), v: CFTypeRef?, f = CGRect.zero
                guard let x = AXValueCreate(.cfRange, &r), AXUIElementCopyParameterizedAttributeValue(e, kAXBoundsForRangeParameterizedAttribute as CFString, x, &v) == .success, let v, CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetValue(v as! AXValue, .cgRect, &f) else { return nil }
                return f.minY
            }
            let was = top(), times = toEdge ? 1 : min(20, max(1, Int((Double(abs(lines)) * 16 / Double(max(40, raw.frame?.height ?? 160))).rounded())))
            for _ in 0..<2 {      // a page that has only just got the focus can miss the first key
                try checkStop()
                for _ in 0..<times { Self.tap(k, app.pid) }
                if was == nil { return ActionResult(ok: true, summary: "Sent scroll \(way) to \(h.label.isEmpty ? h.name : h.label)", canUndo: false) }
                if wait(0.7, until: { top() != was }) { return done }
                guard holds(e, app.pid) else { break }
            }
            return ActionResult(ok: true, summary: "\(h.label.isEmpty ? h.name : h.label) did not scroll, it may be at the \(down ? "end" : "start") already", canUndo: false)
        }
        guard h.name == "list", let box = raw.frame, !raw.children.isEmpty else { return nil }
        // Chrome cuts what is out of view down to a line at the edge, so rows are counted and their places not trusted.
        let kids = raw.children, places = kids.prefix(600).map { AX.frame($0) }, row = places.compactMap { $0?.height }.max() ?? 0
        let seen = places.indices.filter { i in places[i].map { $0.height > max(2, row / 3) && box.insetBy(dx: 0, dy: -1).contains(CGPoint(x: box.midX, y: $0.midY)) } ?? false }
        guard let edge = down ? seen.last : seen.first, edge != (down ? kids.count - 1 : 0) else { return nil }        // all in view, or at its end already
        let n = max(1, Int((Double(abs(lines)) * 16 / Double(max(8, row))).rounded())), to = kids[toEdge ? (down ? kids.count - 1 : 0) : min(kids.count - 1, max(0, edge + (down ? n : -n)))], was = AX.frame(to)
        try checkStop(); push(.cannot("Scrolled \(way)"))
        guard AXUIElementPerformAction(to, "AXScrollToVisible" as CFString) == .success, wait(0.4, until: { AX.frame(to) != was }) else { _ = steps.popLast(); return nil }
        return done
    }

    /// The largest scroll area of a window.
    private static func mainArea(_ w: AXUIElement) -> (AXUIElement?, CGRect?) {
        var best: (AXUIElement, CGRect)?, line = [w], seen = 0
        while !line.isEmpty, seen < 300 {
            let e = line.removeFirst(); seen += 1
            guard let r = RawElement(e) else { continue }
            if r.role == "AXScrollArea", let f = r.frame, f.width * f.height > (best.map { $0.1.width * $0.1.height } ?? 0) { best = (e, f) }
            if !["AXWebArea", "AXTable", "AXOutline"].contains(r.role) { line += r.children }
        }
        return (best?.0, best?.1 ?? AX.frame(w))
    }

    // MARK: Keys and menus
    private func key(_ text: String, _ a: AuthorizedAction, hold: Double = 0) throws -> ActionResult {
        let app = try app(a), stroke = try KeyStroke.parse(text)
        // A key goes wherever the app's cursor is, and that may be a password field.
        if !["escape", "esc", "tab"].contains(text.lowercased()), let f = AX.element(AX.app(app.pid), kAXFocusedUIElementAttribute), let raw = RawElement(f), raw.isSecure(label: raw.label()) {
            throw GlideError.unsupported("Skyglide does not type while a password field is selected")
        }
        // These act on whatever is in front. If the user has gone to another tab or document meanwhile, look again first.
        let t = text.lowercased().replacingOccurrences(of: " ", with: "")
        if t.hasSuffix("+w") || t.contains("delete") || t.contains("backspace") || t == "return" || t == "enter" || t == "cmd+return" || t == "cmd+enter", let was = a.snapshot?.window, !was.isEmpty,
           let w = AX.window(of: AX.app(app.pid)), let now = RawElement(w).map({ Clean.label($0.title) }), Self.document(now) != Self.document(was) { throw GlideError.notFound("the window \"\(was)\", another one is in front") }
        let source = CGEventSource(stateID: .privateState)                // ignores keys the user is holding
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: stroke.code, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: stroke.code, keyDown: false) else { return fail("Could not make the key \(text)") }
        down.flags = stroke.flags; up.flags = stroke.flags
        try checkStop()
        push(.cannot("Sent \(text)"))
        down.postToPid(app.pid)
        let until = Date().timeIntervalSinceReferenceDate + hold; while hold > 0, !stop.isStopped, Date().timeIntervalSinceReferenceDate < until { usleep(5_000) }
        up.postToPid(app.pid)
        return ActionResult(ok: true, summary: "Sent \(text) to \(app.name)", canUndo: false)
    }

    /// A key that stays down for a moment, at most a quarter of a second, in a game. It always comes up again, also after Stop.
    func hold(_ a: AuthorizedAction, seconds: Double) async throws -> ActionResult {
        guard case .key(let k) = a.action, ReflexPlan.keys.contains(k) else { return try await perform(a) }
        return try await onQueue { try self.key(k, a, hold: min(0.25, max(0, seconds))) }
    }

    /// Takes hold of what is at one point and puts it down at another, with the real mouse, then gives the mouse back.
    /// If the user moves the mouse meanwhile, everything is let go at once and nothing is dropped.
    private func drag(_ from: CGPoint, _ to: CGPoint, _ what: String, _ a: AuthorizedAction, covered: String = "Something covers the board", adding: Bool = false) throws -> ActionResult {
        let app = try app(a)
        if let failed = toFront(app) { return failed }
        // Something else may lie on top: another window, or Skyglide's own pill.
        for p in [from, to] {
            var e: AXUIElement?, pid: pid_t = 0
            guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &e) == .success, let e, AXUIElementGetPid(e, &pid) == .success, pid == app.pid else { return fail(covered) }
        }
        func here() -> CGPoint { CGEvent(source: nil)?.location ?? .zero }
        let home = here(), source = CGEventSource(stateID: .hidSystemState)
        func post(_ t: CGEventType, _ p: CGPoint) { Self.mouse(t, p, source, adding: adding)?.post(tap: .cghidEventTap) }
        guard !CGEventSource.buttonState(.hidSystemState, button: .left) else { return fail("The mouse is in use") }
        try checkStop(); push(.cannot(what))
        post(.mouseMoved, from); usleep(12_000)
        post(.leftMouseDown, from); usleep(16_000)
        if hypot(to.x - from.x, to.y - from.y) > 2 {
            let n = 8; var last = from
            for i in 1...n {
                let now = here()
                if stop.isStopped || hypot(now.x - last.x, now.y - last.y) > 24 {      // back where it was, so no move is made
                    post(.leftMouseDragged, from); post(.leftMouseUp, from)
                    if stop.isStopped { usleep(12_000); if hypot(here().x - from.x, here().y - from.y) < 24 { post(.mouseMoved, home) }; throw GlideError.stopped }
                    return fail("You moved the mouse")
                }
                let t = CGFloat(i) / CGFloat(n), k = t * t * (3 - 2 * t); last = CGPoint(x: from.x + (to.x - from.x) * k, y: from.y + (to.y - from.y) * k)
                post(.leftMouseDragged, last); usleep(9_000)
            }
        }
        usleep(10_000); post(.leftMouseUp, to); usleep(12_000)
        if hypot(here().x - to.x, here().y - to.y) < 24 { post(.mouseMoved, home) }
        return ActionResult(ok: true, summary: "Played \(what)", canUndo: false)
    }

    // MARK: The real mouse, for places without a control
    /// How these two endings read, so that PictureHands can tell them from every other.
    static let userMoved = "You moved the mouse", noPress = "cannot be pressed"
    private static let controls: Set<String> = ["AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXMenuItem", "AXPopUpButton", "AXMenuButton", "AXDisclosureTriangle"]
    private static func here() -> CGPoint { CGEvent(source: nil)?.location ?? .zero }
    /// One move of the real mouse, with no key held: the user may be holding the talk key, and an Option click downloads a link.
    static func mouse(_ k: CGEventType, _ p: CGPoint, _ source: CGEventSource?, clicks: Int64 = 0, adding: Bool = false) -> CGEvent? {
        let e = CGEvent(mouseEventSource: source, mouseType: k, mouseCursorPosition: p, mouseButton: .left); e?.flags = adding && k != .mouseMoved ? .maskCommand : []
        if clicks > 0 { e?.setIntegerValueField(.mouseEventClickState, value: clicks) }
        return e
    }

    /// A tap, a drag or a hover at places that were checked a moment ago. The pointer goes back afterwards, after a hover only once `giveBack` is called.
    /// The user's own hand always wins: everything is let go where it was taken.
    func point(_ t: Pointing, _ path: [CGPoint], _ a: AuthorizedAction) async throws -> ActionResult {
        if Backstage.shared.isOn { guard t.kind == .tap, path.count == 1 else { return fail(Self.needsScreen) }; return try await click(path[0], t.what, a) }
        return try await onQueue { try self.pointNow(t, path, a) }
    }
    private func pointNow(_ t: Pointing, _ path: [CGPoint], _ a: AuthorizedAction) throws -> ActionResult {
        let app = try app(a), name = t.what.isEmpty ? "that place" : "“\(t.what)”"
        guard let from = path.first, let to = path.last, path.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { throw GlideError.unsupported("A place to click is missing") }
        if let failed = toFront(app) { return failed }
        var hit: AXUIElement?
        for p in path {
            var e: AXUIElement?, pid: pid_t = 0
            guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &e) == .success, let e, AXUIElementGetPid(e, &pid) == .success, pid == app.pid else { return fail("Something covers \(name)") }
            if hit == nil { hit = e }
        }
        guard !CGEventSource.buttonState(.hidSystemState, button: .left) else { return fail("The mouse is in use") }
        try checkStop()
        // A real control is pressed without the mouse.
        if t.kind == .tap, let hit, let r = try pressUnder(hit, from, name) { return r }

        let home = away.flatMap { hypot(Self.here().x - $0.left.x, Self.here().y - $0.left.y) < 4 ? $0.home : nil } ?? Self.here(); away = nil
        let source = CGEventSource(stateID: .hidSystemState); var grip = Grip(from)
        // The user's own mouse and keys keep working all the time, or neither their hand nor Escape would be noticed.
        source?.localEventsSuppressionInterval = 0
        for s in [CGEventSuppressionState.eventSuppressionStateSuppressionInterval, .eventSuppressionStateRemoteMouseDrag] { source?.setLocalEventsFilterDuringSuppressionState([.permitLocalMouseEvents, .permitLocalKeyboardEvents, .permitSystemDefinedEvents], state: s) }
        func post(_ k: CGEventType, _ p: CGPoint, clicks: Int64 = 0) { Self.mouse(k, p, source, clicks: clicks)?.post(tap: .cghidEventTap) }
        func taken(_ p: CGPoint) -> Bool { let n = Self.here(); return hypot(n.x - p.x, n.y - p.y) > 24 }
        func back(_ p: CGPoint) { if !taken(p) { post(.mouseMoved, home) } }
        push(.cannot(Self.did(t.kind, name)))
        post(.mouseMoved, from); usleep(16_000)
        switch t.kind {
        case .hover:
            // A page notices a pointer that moves, not one that is simply there.
            post(.mouseMoved, CGPoint(x: from.x + 1, y: from.y + 1)); usleep(30_000); post(.mouseMoved, from)
            away = (home, from); usleep(120_000)
        case .tap, .tap2, .tap3:
            let times = t.kind == .tap3 ? 3 : t.kind == .tap2 ? 2 : 1
            for n in 1...times {
                if taken(from) { return fail(Self.userMoved) }; if stop.isStopped { back(from); throw GlideError.stopped }
                post(.leftMouseDown, from, clicks: Int64(n)); usleep(28_000); post(.leftMouseUp, from, clicks: Int64(n)); usleep(n < times ? 60_000 : 12_000)
            }
            back(from)
        case .drag:
            if taken(from) { return fail(Self.userMoved) }
            post(.leftMouseDown, from, clicks: 1); usleep(60_000)
            for p in Self.way(path) {
                if stop.isStopped || grip.isLost(Self.here()) {      // back where it was, so nothing is dropped somewhere
                    post(.leftMouseDragged, from); post(.leftMouseUp, from)
                    if stop.isStopped { usleep(12_000); back(from); throw GlideError.stopped }
                    return fail(Self.userMoved)
                }
                grip.went(p); post(.leftMouseDragged, p); usleep(8_000)
            }
            usleep(40_000); post(.leftMouseUp, to, clicks: 1); usleep(12_000); back(to)
        }
        return ActionResult(ok: true, summary: Self.did(t.kind, name), canUndo: false)
    }
    /// Tells the user's hand from our own moves. Each of our moves puts the pointer back on its way, so a hand shows only as many small steps beside it. A pointer that merely lags is still on the way.
    struct Grip {
        private var way: [CGPoint], drift: CGFloat = 0
        init(_ p: CGPoint) { way = [p] }
        mutating func went(_ p: CGPoint) { way.append(p) }
        mutating func isLost(_ n: CGPoint) -> Bool {
            var off = hypot(n.x - way[0].x, n.y - way[0].y)
            for (a, b) in zip(way, way.dropFirst()) {
                let v = CGPoint(x: b.x - a.x, y: b.y - a.y), l = v.x * v.x + v.y * v.y, t = l > 0 ? max(0, min(1, ((n.x - a.x) * v.x + (n.y - a.y) * v.y) / l)) : 0
                off = min(off, hypot(n.x - a.x - v.x * t, n.y - a.y - v.y * t))
            }
            if off > 1.5 { drift += off }       // less is only rounding
            return off > 24 || drift > 24
        }
    }
    private static func did(_ k: Pointing.Kind, _ name: String) -> String { switch k { case .tap: return "Clicked \(name)"; case .tap2: return "Double clicked \(name)"; case .tap3: return "Selected \(name)"; case .drag: return "Dragged \(name)"; case .hover: return "Moved the pointer onto \(name)" } }
    /// Where the mouse goes, one place every 8 ms: slow at both ends, 150 to 300 ms in all, a little longer with many places on the way.
    static func way(_ path: [CGPoint]) -> [CGPoint] {
        var sums = [CGFloat(0)]; for (a, b) in zip(path, path.dropFirst()) { sums.append(sums.last! + hypot(b.x - a.x, b.y - a.y)) }
        guard let long = sums.last, long > 0 else { return path.suffix(1) }
        let ms = min(300, 150 + long / 4) + CGFloat(max(0, path.count - 2)) * 40, n = Int(ms / 8)
        var out: [CGPoint] = [], corner = 1
        for i in 1...n {
            let t = CGFloat(i) / CGFloat(n), d = long * t * t * (3 - 2 * t), k = max(1, sums.firstIndex { $0 >= d } ?? sums.count - 1), part = sums[k] - sums[k - 1], u = part > 0 ? (d - sums[k - 1]) / part : 1
            while corner < k { out.append(path[corner]); corner += 1 }        // every named place is really visited, or a line would cut its corners
            out.append(CGPoint(x: path[k - 1].x + (path[k].x - path[k - 1].x) * u, y: path[k - 1].y + (path[k].y - path[k - 1].y) * u))
        }
        return out
    }
    /// Presses the control under a point, when there is one that takes a press. Nil means the mouse is needed.
    private func pressUnder(_ hit: AXUIElement, _ p: CGPoint, _ name: String) throws -> ActionResult? {
        var e: AXUIElement? = hit
        for _ in 0..<3 {
            guard let x = e, let raw = RawElement(x) else { return nil }
            if raw.isSecure(label: raw.label()) { throw GlideError.unsupported("Skyglide does not touch password fields") }
            if Self.controls.contains(raw.role), let f = raw.frame, f.contains(p), f.width <= 420, f.height <= 160 {
                guard raw.enabled else { return fail("\(name) is disabled") }
                guard AX.actions(x).contains(kAXPressAction), !Self.inBox(x) else { return nil }      // in a box of the page a press may count as one outside it
                return try send(x, kAXPressAction, "Pressed \(name)") ?? ActionResult(ok: true, summary: "Pressed \(name)", canUndo: false)
            }
            e = AX.element(x, kAXParentAttribute)
        }
        return nil
    }
    /// After a hover: back to where the user had the pointer, unless they have moved it since.
    public func giveBack() async {
        _ = try? await onQueue {
            guard let a = self.away else { return }
            self.away = nil; let n = Self.here()
            if hypot(n.x - a.left.x, n.y - a.left.y) < 4 { Self.mouse(.mouseMoved, a.home, CGEventSource(stateID: .hidSystemState))?.post(tap: .cghidEventTap) }
        }
    }
    /// The pointer goes along with something that moves. It goes home with `giveBack`. The user's own hand ends it.
    func lead(to p: CGPoint, last: CGPoint?, _ a: AuthorizedAction) async throws -> ActionResult {
        try await onQueue {
            let app = try self.app(a), n = Self.here()
            if let last, hypot(n.x - last.x, n.y - last.y) > 24 { return self.fail(Self.userMoved) }
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.pid else { return self.fail("\(app.name) is not in front any more") }
            try self.checkStop()
            let source = CGEventSource(stateID: .hidSystemState); source?.localEventsSuppressionInterval = 0
            if last == nil { self.push(.cannot("Followed something with the pointer")) }
            self.away = (self.away?.home ?? n, p)
            CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
            return ActionResult(ok: true, summary: "Followed it", canUndo: false)
        }
    }
    /// One of many clicks in the fast loop. It comes back as soon as the button is down, so that the next frame is looked at while the button is still on its way up. No fixed waits: see TapLine.
    func tap(_ a: AuthorizedAction) async throws -> ActionResult {
        guard case .drag(let p, let q, _) = a.action, p == q else { return try await perform(a) }
        return try await onQueue {
            let app = try self.app(a); var e: AXUIElement?, pid: pid_t = 0
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.pid else { return self.fail("\(app.name) is not in front any more") }
            guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &e) == .success, let e, AXUIElementGetPid(e, &pid) == .success, pid == app.pid else { return self.fail("Something covers the target") }
            try self.checkStop()
            if self.taps.isFirst { self.push(.cannot("the clicks")) }
            return self.taps.tap(p, on: self.queue) ? ActionResult(ok: true, summary: "Clicked the target", canUndo: false) : self.fail("The mouse is in use")
        }
    }
    /// Waits while the user is moving the mouse, at most so many seconds. False when they never stopped, or pressed Stop.
    func still(_ most: Double) async -> Bool {
        if Backstage.shared.isOn { return !stop.isStopped }        // the mouse is not used
        func held() -> Bool { CGEventSource.buttonState(.hidSystemState, button: .left) }
        guard held() || CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .mouseMoved) < 0.25 else { return !stop.isStopped }
        var last = Self.here(), quiet = 0.0; let end = Date().addingTimeInterval(most)
        while Date() < end, !stop.isStopped {
            try? await Task.sleep(nanoseconds: 50_000_000)
            let n = Self.here(); quiet = !held() && hypot(n.x - last.x, n.y - last.y) < 1 ? quiet + 0.05 : 0; last = n
            if quiet >= 0.3 { return true }
        }
        return false
    }

    private func toFront(_ app: AppRef) -> ActionResult? {
        if Backstage.shared.isOn { return fail(Self.needsScreen) }
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == app.pid { return nil }
        NSRunningApplication(processIdentifier: app.pid)?.activate()
        return wait(1, until: { NSWorkspace.shared.frontmostApplication?.processIdentifier == app.pid }) ? nil : fail("\(app.name) did not come to the front")
    }
    /// Before the last look at a window that is to be clicked. Gives it a moment to draw itself. Nil when all is well.
    func bringForward(_ a: AuthorizedAction) async throws -> ActionResult? {
        try await onQueue {
            try self.checkStop()
            if Backstage.shared.isOn { return nil }
            let app = try self.app(a); if NSWorkspace.shared.frontmostApplication?.processIdentifier == app.pid { return nil }
            if let failed = self.toFront(app) { return failed }
            usleep(150_000); return nil
        }
    }
    /// One click at a point, the way a piece is taken: only on that app, never while the mouse is in use, and the pointer goes back where it was.
    func click(_ p: CGPoint, _ name: String, _ a: AuthorizedAction) async throws -> ActionResult {
        if Backstage.shared.isOn {
            guard let pid = (a.app ?? a.snapshot?.app)?.pid, let w = WindowCamera.windows(of: pid, all: true).first(where: { $0.bounds.contains(p) })?.id else { return fail(Self.needsScreen) }
            return try await clickBehind(p, window: w, a)
        }
        let r = try await onQueue { () throws -> ActionResult in
            let option = self.option(a), adding = option.map { o in o.many && self.picked?.task == a.requestID && self.picked!.options.contains { !CFEqual($0, o.element) } } ?? false
            if adding, let o = option, AX.bool(o.element, kAXSelectedAttribute) == true { return ActionResult(ok: true, summary: "\(name) is already selected", canUndo: false) }
            let r = try self.drag(p, p, "a click on \(name)", a, covered: "Something covers \(name)", adding: adding)
            if r.ok, let o = option, o.many { self.picked = (a.requestID, (self.picked?.task == a.requestID ? self.picked!.options : []) + [o.element]) }
            return r
        }
        if r.ok, r.summary.hasSuffix("is already selected") { return r }
        return r.ok ? ActionResult(ok: true, summary: "Clicked \(name)", canUndo: false) : r
    }

    /// The option of a page's list that this step presses, and whether that list takes several at once. There a plain click drops what was chosen before,
    /// so from the second option of a task on, Command is held, as a person does. Both Safari and Chrome say it on the list.
    private func option(_ a: AuthorizedAction) -> (element: AXUIElement, many: Bool)? {
        guard case .press(let id) = a.action, let h = eyes.store.handle(id), h.web, h.name == "option" else { return nil }
        var at = AX.element(h.element, kAXParentAttribute)
        for _ in 0..<3 { guard let p = at else { break }; if AX.string(p, kAXRoleAttribute) == "AXList" { return (h.element, AX.bool(p, "AXIsMultiSelectable") == true) }; at = AX.element(p, kAXParentAttribute) }
        return (h.element, false)
    }

    /// One click sent to one window of the app, wherever that window lies. The pointer stays where it is and nothing comes to the front.
    /// Not every app listens to it, so whoever calls this looks at what happened.
    func clickBehind(_ p: CGPoint, window: CGWindowID, _ a: AuthorizedAction) async throws -> ActionResult {
        try await onQueue {
            let app = try self.app(a), source = CGEventSource(stateID: .privateState)
            let events = [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp].compactMap { CGEvent(mouseEventSource: source, mouseType: $0, mouseCursorPosition: p, mouseButton: .left) }
            guard events.count == 3 else { return self.fail("Could not make a click") }
            for e in events {
                for f in [CGEventField.mouseEventWindowUnderMousePointer, .mouseEventWindowUnderMousePointerThatCanHandleThisEvent] { e.setIntegerValueField(f, value: Int64(window)) }
                e.setIntegerValueField(.mouseEventClickState, value: e.type == .mouseMoved ? 0 : 1); e.flags = []
            }
            try self.checkStop(); self.push(.cannot("a click"))
            events.forEach { $0.postToPid(app.pid) }
            return ActionResult(ok: true, summary: "Sent a click to \(app.name)", canUndo: false)
        }
    }

    /// A window title without unread counts and "Edited".
    static func document(_ s: String) -> String {
        s.replacingOccurrences(of: "^\\(\\d+\\+?\\) ", with: "", options: .regularExpression).replacingOccurrences(of: " [—–-] (Edited|Modifié)\\.?$", with: "", options: .regularExpression)
    }
    private static func menuKey(_ s: String) -> String { AXEyes.fold(s.replacingOccurrences(of: "...", with: "").replacingOccurrences(of: "…", with: "")) }

    /// Titles are the ones the app shows, in its own language.
    private func menu(_ path: [String], _ a: AuthorizedAction) throws -> ActionResult {
        let app = try app(a)
        guard path.count >= 2 else { throw GlideError.unsupported("A menu path needs at least two names") }
        guard let bar = AX.element(AX.app(app.pid), kAXMenuBarAttribute) else { throw GlideError.notFound("\(app.name) menu bar") }
        var level = AX.elements(bar, kAXChildrenAttribute), item: AXUIElement?
        for (depth, name) in path.enumerated() {
            let titles = level.map { AX.string($0, kAXTitleAttribute) ?? "" }
            guard let i = titles.firstIndex(where: { Self.menuKey($0) == Self.menuKey(name) }), !Self.menuKey(name).isEmpty else {
                throw GlideError.notFound("Menu \(name). There is: \(titles.filter { !$0.isEmpty }.prefix(30).map(Clean.label).joined(separator: ", "))")
            }
            item = level[i]
            let sub = AX.elements(level[i], kAXChildrenAttribute).first { AX.string($0, kAXRoleAttribute) == "AXMenu" }
            level = sub.map { AX.elements($0, kAXChildrenAttribute) } ?? []
            if depth < path.count - 1, level.isEmpty { throw GlideError.notFound("Menu under \(name)") }
        }
        guard let item, level.isEmpty else { throw GlideError.unsupported("\(path.last!) opens a submenu") }
        guard AX.bool(item, kAXEnabledAttribute) != false else { return fail("\(path.last!) is disabled") }
        let shown = path.joined(separator: " > ")
        return try send(item, kAXPressAction, "Chose \(shown)") ?? ActionResult(ok: true, summary: "Chose \(shown)", canUndo: false)
    }

    // MARK: Apps and links
    static func appURL(_ name: String) -> URL? {
        let want = AXEyes.fold(name)
        guard !want.isEmpty, !name.contains("/") else { return nil }
        if name.contains("."), let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) { return u }
        let fm = FileManager.default, home = fm.homeDirectoryForCurrentUser.path
        let dirs = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities", "\(home)/Applications", "/System/Library/CoreServices"]
        let apps = dirs.flatMap { d in ((try? fm.contentsOfDirectory(atPath: d)) ?? []).filter { $0.hasSuffix(".app") }.map { URL(fileURLWithPath: "\(d)/\($0)") } }
        // The file name wins over the names inside, which can be shared by two apps.
        if let u = apps.first(where: { AXEyes.fold($0.deletingPathExtension().lastPathComponent) == want }) ?? apps.first(where: { AppNames.all($0).contains(want) }) { return u }
        return AXEyes.running(name)?.bundleURL
    }

    private static func appIsClosed(_ name: String) -> Bool { AXEyes.running(name) == nil }
    private func open(_ name: String, forward wanted: Bool) throws -> ActionResult {
        let behind = Backstage.shared.isOn, forward = wanted && !behind, was = behind ? NSWorkspace.shared.frontmostApplication : nil
        guard let url = Self.appURL(name) else { throw GlideError.notFound(name) }
        if eyes.isBlocked(Bundle(url: url)?.bundleIdentifier ?? "") { throw GlideError.blockedApp(name) }
        let c = NSWorkspace.OpenConfiguration()
        c.activates = forward; c.addsToRecentItems = false
        try checkStop()
        if let up = AXEyes.running(name), AX.isFrozen(up.processIdentifier) { throw GlideError.frozen(name) }
        if !forward || Self.appIsClosed(name) { push(.cannot("Opened \(name)")) }     // coming forward changes nothing to undo
        let (pid, error) = waitFor { done in NSWorkspace.shared.openApplication(at: url, configuration: c) { done($0, $1) } }
        guard let pid else { return fail("Could not open \(name)\(error.map { ": \($0.localizedDescription)" } ?? "")") }
        if behind { stayBehind(was, pid); moved(to: pid) }
        guard forward else { return ActionResult(ok: true, summary: "Opened \(name)", canUndo: false) }
        func isFront() -> Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == pid }
        if !wait(0.8, until: isFront) { _ = AX.set(AX.app(pid), kAXFrontmostAttribute, kCFBooleanTrue) }
        return wait(0.5, until: isFront) ? ActionResult(ok: true, summary: "Switched to \(name)", canUndo: false) : fail("\(name) did not come forward")
    }

    private func waitFor(_ start: (@escaping @Sendable (NSRunningApplication?, Error?) -> Void) -> Void) -> (pid_t?, Error?) {
        final class Box: @unchecked Sendable { let lock = NSLock(); var pid: pid_t?, error: Error? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        start { app, error in box.lock.withLock { box.pid = app?.processIdentifier; box.error = error }; done.signal() }
        _ = done.wait(timeout: .now() + 15)
        return box.lock.withLock { (box.pid, box.error) }
    }

    /// Only web and mail links. Other schemes can start any app with any input.
    static func webURL(_ text: String) -> URL? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.range(of: "^[A-Za-z][A-Za-z0-9+.-]*:", options: .regularExpression) == nil || s.range(of: "^(localhost|[^/:]+\\.[^/:]+):[0-9]+(/|$)", options: .regularExpression) != nil { s = "https://" + s }
        guard let u = URL(string: s), let scheme = u.scheme?.lowercased() else { return nil }
        if scheme == "mailto" { return u }
        guard scheme == "http" || scheme == "https", let host = u.host, !host.isEmpty, u.user == nil, u.password == nil else { return nil }
        return u
    }
    private func openURL(_ text: String) throws -> ActionResult {
        guard let u = Self.webURL(text) else { throw GlideError.unsupported("Skyglide only opens web and mail links") }
        if let handler = NSWorkspace.shared.urlForApplication(toOpen: u), eyes.isBlocked(Bundle(url: handler)?.bundleIdentifier ?? "") { throw GlideError.blockedApp(handler.lastPathComponent) }
        return try openLink(u, "Opened \(u.host ?? u.absoluteString)")
    }
    /// The browser's own history, downloads, bookmarks, extensions or settings, by its own menu. Without a name it is the browser in front, else one that is open, else the usual one.
    private func own(_ page: BrowserPage, _ name: String?) throws -> ActionResult {
        let web = URL(string: "https://example.com").flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) }, usual = web.flatMap { Bundle(url: $0)?.bundleIdentifier }
        let up = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && BrowserPage.isBrowser($0.bundleIdentifier ?? "") }, front = NSWorkspace.shared.frontmostApplication
        let chosen = name.map { AXEyes.running($0) } ?? up.first { $0 == front } ?? up.first { $0.bundleIdentifier == usual } ?? up.first
        if chosen == nil {
            guard let what = name ?? web?.path, let url = name == nil ? web : Self.appURL(what) else { throw GlideError.notFound(name ?? "a browser") }
            guard BrowserPage.isBrowser(Bundle(url: url)?.bundleIdentifier ?? "") else { throw GlideError.unsupported("\(name ?? "The usual app") is not a browser") }
            _ = try open(url.deletingPathExtension().lastPathComponent, forward: true)
        }
        guard let app = chosen ?? NSWorkspace.shared.frontmostApplication, let bundle = app.bundleIdentifier, BrowserPage.isBrowser(bundle) else { throw GlideError.unsupported("\(name ?? "That app") is not a browser") }
        if eyes.isBlocked(bundle) { throw GlideError.blockedApp(app.localizedName ?? bundle) }
        let shown = app.localizedName ?? name ?? "the browser", ref = AppRef(name: shown, bundleID: bundle, pid: app.processIdentifier)
        if AX.isFrozen(ref.pid) { throw GlideError.frozen(shown) }
        try checkStop()
        if Backstage.shared.isOn { moved(to: ref.pid) } else if let failed = toFront(ref) { return failed }
        // A browser that just opened needs a moment for its menus.
        var item: AXUIElement?; _ = wait(chosen == nil ? 6 : 1) { item = OwnPages.find(ref.pid, bundle, page); return item != nil }
        guard let item else { throw GlideError.notFound("\(page.name(french: false)) in the menus of \(shown)") }
        guard AX.bool(item, kAXEnabledAttribute) != false else { return fail("\(page.name(french: false)) cannot be opened in \(shown) right now") }
        func look() -> [String] { let a = AX.app(ref.pid), w = AX.window(of: a); return [w.flatMap { AX.string($0, kAXTitleAttribute) } ?? "", "\(AX.elements(a, kAXWindowsAttribute).count)"] }
        let before = look(), what = "Opened \(page.name(french: false)) in \(shown)"
        try checkStop()
        if let r = try send(item, kAXPressAction, what), !r.ok { return r }
        // Its window or its title changes. A page that was open already, or a panel inside the window, changes neither, so then it is only said what was sent.
        return wait(2) { look() != before } ? ActionResult(ok: true, summary: what, canUndo: false) : ActionResult(ok: true, summary: "Chose \(page.name(french: false)) in the menu of \(shown)", canUndo: false)
    }
    private func openSettings(_ name: String) throws -> ActionResult {
        guard let id = Panes.id(name), let u = URL(string: "x-apple.systempreferences:\(id)") else { throw GlideError.notFound("Settings page \(name)") }
        if eyes.isBlocked("com.apple.systempreferences") { throw GlideError.blockedApp("System Settings") }
        return try openLink(u, "Opened \(name) settings")
    }
    private func openURL(_ text: String, in name: String) throws -> ActionResult {
        guard let u = Self.webURL(text), u.scheme != "mailto" else { throw GlideError.unsupported("Skyglide only opens web links in a browser") }
        guard let app = Self.appURL(name) else { throw GlideError.notFound(name) }
        if eyes.isBlocked(Bundle(url: app)?.bundleIdentifier ?? "") { throw GlideError.blockedApp(name) }
        return try openLink(u, "Opened \(u.host ?? u.absoluteString) in \(name)", with: app)
    }
    private func openLink(_ u: URL, _ what: String, with app: URL? = nil) throws -> ActionResult {
        let c = NSWorkspace.OpenConfiguration(); let behind = Backstage.shared.isOn, was = behind ? NSWorkspace.shared.frontmostApplication : nil
        c.activates = !behind && u.scheme?.hasPrefix("http") == true     // a page the user asked for should be in front
        try checkStop()
        push(.cannot(what))
        let (pid, error) = waitFor { done in
            if let app { NSWorkspace.shared.open([u], withApplicationAt: app, configuration: c) { done($0, $1) } } else { NSWorkspace.shared.open(u, configuration: c) { done($0, $1) } }
        }
        if behind, let pid { stayBehind(was, pid); moved(to: pid) }
        return pid != nil ? ActionResult(ok: true, summary: what, canUndo: false) : fail("Could not open it\(error.map { ": \($0.localizedDescription)" } ?? "")")
    }

    // MARK: Undo
    /// One step back per call, newest first. A step that cannot be undone stays on top and blocks the ones below it.
    /// Works after Stop too: taking something back is always the user's own wish.
    private func undoNow() throws -> ActionResult {
        guard let top = steps.last else { return fail("There is nothing to undo") }
        switch top {
        case .cannot(let what): return fail("This cannot be undone: \(what)")
        case .files(let f):
            let (r, left) = files.undo(f)
            steps.removeLast()
            if let left { steps.append(.files(left)) }
            return more(r)
        case .text(let h, let app, let old, let wrote):
            try eyes.verify(app)
            guard let raw = RawElement(h.element), raw.role == h.axRole, raw.label() == h.label, !raw.isSecure(label: h.label) else { return fail("That text field is gone") }
            guard (AX.text(raw.value) ?? "") == wrote else { return fail("The text changed since, so it stays as it is") }
            guard (Role.dials.contains(h.name) ? Self.number(old).flatMap { dial($0, h) } : put(old, over: wrote, in: h)) == old else { return fail("Could not put the text back") }
            steps.removeLast()
            return more(ActionResult(ok: true, summary: "Put the text back", canUndo: false))
        }
    }
    /// `canUndo` on an undo result tells whether the step before it can be undone as well.
    private func more(_ r: ActionResult) -> ActionResult {
        var next = false
        if let u = steps.last { if case .cannot = u { } else { next = true } }
        return ActionResult(ok: r.ok, summary: r.summary, canUndo: next)
    }

    // MARK: Pointer
    private func targetNow(_ action: Action, _ snapshot: Snapshot?) -> CGRect? {
        switch action {
        case .press(let id), .setText(let id, _), .appendText(let id, _), .replaceText(let id, _, _), .scroll(.some(let id), _):
            guard let snapshot, (try? eyes.verify(snapshot.app)) != nil, let (h, raw) = try? live(id, snapshot, app: snapshot.app),
                  let f = raw.frame, f.width > 0, f.height > 0, Self.onScreen(f, pid: h.pid) else { return nil }
            return f
        case .menu(let path):
            // Only the front app's menu bar is on screen.
            guard let app = snapshot?.app, NSWorkspace.shared.frontmostApplication?.processIdentifier == app.pid, (try? eyes.verify(app)) != nil,
                  let first = path.first, let bar = AX.element(AX.app(app.pid), kAXMenuBarAttribute) else { return nil }
            func named(_ s: String, in e: AXUIElement) -> AXUIElement? { AX.elements(e, kAXChildrenAttribute).first { Self.menuKey(AX.string($0, kAXTitleAttribute) ?? "") == Self.menuKey(s) } }
            guard var at = named(first, in: bar), var best = AX.frame(at) else { return nil }
            // A menu that is open shows its items, so the pointer goes as deep as the user has opened.
            for name in path.dropFirst() {
                guard AX.bool(at, kAXSelectedAttribute) == true, let sub = AX.elements(at, kAXChildrenAttribute).first(where: { AX.string($0, kAXRoleAttribute) == "AXMenu" }),
                      let item = named(name, in: sub), let f = AX.frame(item), f.width > 1, f.height > 1 else { break }
                at = item; best = f
            }
            return best
        case .point(let t): return t.path.first.map { CGRect(x: $0.at.x - 14, y: $0.at.y - 14, width: 28, height: 28) }
        case .drag(let p, _, _): return CGRect(x: p.x - 14, y: p.y - 14, width: 28, height: 28)
        default: return nil
        }
    }
    /// True when a window of that app on the current Space holds the middle of the rect. Reads only owner and bounds.
    static func onScreen(_ f: CGRect, pid: pid_t) -> Bool {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return all.contains { w in
            guard (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid, let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return false }
            return r.contains(CGPoint(x: f.midX, y: f.midY))
        }
    }
}
