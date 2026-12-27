import ApplicationServices
import Foundation
import GlideKit

/// Hears what apps announce about their windows. It counts and nothing else: no words, no elements.
final class AXNews: @unchecked Sendable {
    static let shared = AXNews()
    /// Sent for a dialog, a list, a menu, a page that has loaded. A plain new button is announced by nobody, which is what `Glance` is for.
    static let names = [kAXCreatedNotification, kAXWindowCreatedNotification, kAXSheetCreatedNotification, kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification, kAXFocusedUIElementChangedNotification,
                        kAXRowCountChangedNotification, kAXValueChangedNotification, kAXTitleChangedNotification, kAXLayoutChangedNotification, kAXSelectedChildrenChangedNotification, kAXMenuOpenedNotification,
                        kAXMenuClosedNotification, kAXElementBusyChangedNotification, "AXLoadComplete", "AXLiveRegionCreated", "AXLiveRegionChanged", "AXExpandedChanged"]
    private let lock = NSLock()
    private var loop: CFRunLoop?, open: [pid_t: AXObserver] = [:], heard: [pid_t: Int] = [:]

    func count(_ pid: pid_t) -> Int { lock.withLock { heard[pid] ?? 0 } }
    var listening: Set<pid_t> { lock.withLock { Set(open.keys) } }
    private func hear(_ pid: pid_t) { lock.withLock { if open[pid] != nil { heard[pid, default: 0] += 1 } } }

    /// Blocks on the app: call it off the main thread.
    func listen(to pid: pid_t) {
        guard lock.withLock({ open[pid] == nil }) else { return }
        var made: AXObserver?
        guard AXObserverCreate(pid, { _, _, _, who in AXNews.shared.hear(pid_t(Int(bitPattern: who))) }, &made) == .success, let o = made else { return }
        let app = AX.app(pid), who = UnsafeMutableRawPointer(bitPattern: Int(pid)), run = thread()
        guard lock.withLock({ open[pid] == nil ? { open[pid] = o; return true }() : false }) else { return }
        CFRunLoopAddSource(run, AXObserverGetRunLoopSource(o), .commonModes); CFRunLoopWakeUp(run)
        for n in Self.names { if AXObserverAddNotification(o, app, n as CFString, who) == .cannotComplete { break } }      // it hangs, and the pulse will notice more later
    }
    func stop(_ pid: pid_t) {
        guard let o = lock.withLock({ () -> AXObserver? in heard[pid] = nil; return open.removeValue(forKey: pid) }) else { return }
        CFRunLoopRemoveSource(thread(), AXObserverGetRunLoopSource(o), .commonModes)
    }
    /// One thread for all apps, started with the first of them. It sleeps until something is announced.
    private func thread() -> CFRunLoop {
        lock.withLock {
            if let loop { return loop }
            let ready = DispatchSemaphore(value: 0); nonisolated(unsafe) var made: CFRunLoop!
            let t = Thread { made = CFRunLoopGetCurrent(); RunLoop.current.add(NSMachPort(), forMode: .common); ready.signal(); while true { CFRunLoopRun() } }
            t.name = "glide.news"; t.qualityOfService = .userInitiated; t.start(); ready.wait(); loop = made; return made
        }
    }
}

/// What a look leaves behind, so that a few short questions can tell whether another look is worth its time.
struct Glance: @unchecked Sendable {
    let pid: pid_t, heard: Int, window: AXUIElement, title: String?
    /// Parts of the window that hold others, with how many, and controls that were switched off.
    let boxes: [(AXUIElement, CFIndex)], off: [AXUIElement]
    /// The web page and all its words. Kept in memory while the task runs, like the screen itself.
    let area: AXUIElement?, text: String
    let ended: Double, took: Double

    static let mostBoxes = 64, mostOff = 16
    init(pid: pid_t, heard: Int, window: AXUIElement, root: Node, area: AXUIElement?, text: String, began: Double, ended: Double = reflexNow()) {
        self.pid = pid; self.heard = heard; self.window = window; self.area = area; self.text = text; self.ended = ended; took = ended - began; title = root.raw.title
        var boxes: [(AXUIElement, CFIndex)] = [], off: [AXUIElement] = [], line = [root], i = 0
        while i < line.count {      // the outermost first
            let n = line[i]; i += 1; line += n.children
            // The words of a page say more about it, and in one message.
            if !n.web, boxes.count < Self.mostBoxes, n.name == nil || n.name == "dialog" || n.name == "list" { boxes.append((n.element, n.raw.children.count)) }
            if !n.raw.enabled, n.name != nil, off.count < Self.mostOff { off.append(n.element) }
        }
        self.boxes = boxes; self.off = off
    }

    enum News { case same, new, silent }
    static func says(_ text: String, _ name: String) -> Bool { text.range(of: name, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    /// A handful of messages instead of one for every element.
    func ask(naming name: String?) -> News {
        var v: CFTypeRef?; let app = AX.app(pid)
        if AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &v) == .cannotComplete { return .silent }
        guard let now = AX.asElement(v) ?? AX.window(of: app), CFEqual(now, window), AX.string(window, kAXTitleAttribute) ?? "" == title ?? "" else { return .new }
        for (e, was) in boxes { var n: CFIndex = 0; let r = AXUIElementGetAttributeValueCount(e, kAXChildrenAttribute as CFString, &n); if r == .invalidUIElement || r == .success && n != was { return .new } }
        for e in off where AX.bool(e, kAXEnabledAttribute) == true { return .new }
        guard let area else { return .same }
        let words = AX.wholeText(area)
        guard words != text else { return .same }
        // A page with a ticker or a clock changes all the time. Reading all of it is worth it once the name is there.
        if let name, !Self.says(text, name), !words.isEmpty, !Self.says(words, name) { return .same }
        return .new
    }
}

/// The last look at each app. Empty until something waits for a change, so ordinary looks cost nothing more.
final class Wake: @unchecked Sendable {
    let queue = DispatchQueue(label: "glide.wake", qos: .userInitiated)
    private let lock = NSLock(); private var on: [pid_t: Double] = [:], last: [pid_t: Glance] = [:]
    func isOn(_ pid: pid_t) -> Bool { lock.withLock { on[pid] != nil } }
    func glance(_ pid: pid_t) -> Glance? { lock.withLock { last[pid] } }
    /// True the first time.
    func begin(_ pid: pid_t) -> Bool { lock.withLock { on[pid] == nil ? { on[pid] = reflexNow(); return true }() : false } }
    /// Since when nothing has happened.
    func quiet(_ pid: pid_t) -> Double { lock.withLock { reflexNow() - (on[pid] ?? reflexNow()) } }
    func news(_ pid: pid_t) { lock.withLock { if on[pid] != nil { on[pid] = reflexNow() } } }
    func saw(_ g: Glance) { lock.withLock { if on[g.pid] != nil { last[g.pid] = g } } }
    func drop(_ pid: pid_t) { lock.withLock { last[pid] = nil } }
    static func words(filled: Bool, waits: Bool, before: String?, read: () -> String) -> String { waits ? before ?? read() : filled ? read() : "" }
    /// The words of the page right before a look, so that what comes up while it reads counts as new.
    func before(_ pid: pid_t) -> (area: AXUIElement, text: String)? { glance(pid)?.area.map { ($0, AX.wholeText($0)) } }
    func end() { let all = lock.withLock { () -> [pid_t] in defer { on = [:]; last = [:] }; return Array(on.keys) }; for p in all { AXNews.shared.stop(p) } }
}

extension AXEyes: WakingEyes {
    static func nap(_ ms: Double) async { if ms > 0 { try? await Task.sleep(nanoseconds: UInt64(ms * 1e6)) } }

    public func change(in app: AppRef, within ms: Double, naming name: String?) async {
        let began = reflexNow()
        guard (try? verify(app)) != nil else { return await Self.nap(ms) }
        if wake.begin(app.pid) { let w = wake; w.queue.async { AXNews.shared.listen(to: app.pid); if !w.isOn(app.pid) { AXNews.shared.stop(app.pid) } } }
        guard let g = wake.glance(app.pid) else { return await Self.nap(min(ms, 50)) }      // the next look is the first to compare with, if there is a window
        // An app that changes all the time is not read more than half of the time.
        await Self.nap(min(ms, g.ended + g.took - began))
        // A new name on an old button is announced by nobody. A small window is quickly read, so it is simply read more often, and less so the longer nothing happens.
        let quiet = wake.quiet(app.pid)
        var end = began + ms; if g.area == nil || g.text.isEmpty { end = min(end, max(reflexNow() + 8, g.ended + max(30, 3 * g.took, min(250, quiet / 20)))) }
        var ask = 0.0
        while !Task.isCancelled, case let now = reflexNow(), now < end {
            if AXNews.shared.count(app.pid) != g.heard { return wake.news(app.pid) }
            if now >= ask {
                let news = await withCheckedContinuation { c in wake.queue.async { c.resume(returning: g.ask(naming: name)) } }, after = reflexNow()
                switch news { case .new: return wake.news(app.pid); case .silent: return await Self.nap(end - after); case .same: break }
                ask = after + max(12, 3 * (after - now), min(50, quiet / 100))
            }
            await Self.nap(min(6, end - reflexNow()))
        }
    }
    /// The task is over: nothing is listened to and nothing is kept.
    func letGo() { wake.end() }
}
