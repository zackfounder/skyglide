import CoreGraphics
import GlideKit
import GlideUI

/// A step that came from a Claude session in front of the user, not from a chat that calls Skyglide by itself.
func isHandedStep(_ o: Origin?) -> Bool { guard Handed.now != nil, let o else { return false }; if case .chat = o { return false }; return true }

/// Sits between the agent and the pill. While the user is talking, progress waits and their own words stay visible.
@MainActor final class Relay: StatePresenter, Sketching {
    let pill: PillPresenter
    var onState: (GlideState) -> Void = { _ in }
    /// Everything that is shown, whoever shows it.
    var onShow: (GlideState) -> Void = { _ in }
    /// Called right after an ending was handed to the pill, for the clock.
    var onEnding: () -> Void = {}
    private var waiting: GlideState?, marked: [ScreenMark]?, drawn: [ScreenStroke]?
    var talking = false { didSet {
        guard oldValue, !talking else { return }
        if let w = waiting { waiting = nil; pill.show(w) }
        if let m = marked { marked = nil; pill.mark(m) }
        if let d = drawn { drawn = nil; pill.draw(d) }
    } }
    init(pill: PillPresenter) { self.pill = pill }
    /// After the first step of a task, waiting and reading are shown by the cursor too. A page being written shows its own.
    private var acted = false, wait = 0
    var writing = false { didSet { if writing { wait += 1; pill.point(at: nil) } } }
    private func watch(_ s: GlideState) {
        wait += 1; let n = wait
        switch s {
        case .acting: acted = true
        case .thinking: break
        default: acted = false; writing = false; return
        }
        guard acted, !writing else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(650))
            guard let self, self.wait == n, !self.writing, !self.talking else { return }
            self.pill.wander()
        }
    }
    func show(_ s: GlideState) {
        // One step of what Claude asked for is not the end. The handoff shows its own ending.
        if isHandedStep(WorkingFor.origin) { switch s { case .done, .needsHelp: return; default: break } }
        onShow(s); onState(s); watch(s); latest = s
        if talking || asides > 0 { waiting = s; return }
        switch s {
        case .thinking, .acting: later(s)
        default: soon = nil; pill.show(s); if case .done = s { onEnding() }
        }
    }
    /// An answer that has nothing to do with the task that is running. It stays long enough to be read, then the task shows again.
    private var asides = 0
    func aside(_ s: GlideState, seconds: Double, working: @escaping () -> Bool) {
        asides += 1; pill.show(s)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds)); guard let self else { return }
            self.asides -= 1; guard self.asides == 0, !self.talking else { return }
            if let w = self.waiting { self.waiting = nil; self.pill.show(w); if case .done = w { self.onEnding() } } else if working(), let l = self.latest { self.pill.show(l) }
        }
    }
    /// Something happened while the user talked, and shows as soon as they stop.
    var isHolding: Bool { waiting != nil }
    func forget() { waiting = nil; soon = nil; marked = nil; drawn = nil }
    private var latest: GlideState?
    /// The user said nothing after all. What happened meanwhile shows, or the work that is still going on.
    /// An open question stays: showing anything else would answer it with no.
    func carryOn(working: Bool, asking: Bool) {
        let kept = waiting != nil
        talking = false
        if !kept, !asking { pill.show(working ? latest ?? .hidden : .hidden) }
    }

    /// Drawing the pill keeps the main thread busy, and the agent passes through it several times before an action.
    /// So progress is drawn a moment later, only the newest, and the action goes first.
    private var soon: GlideState?, drawing = false
    private func later(_ s: GlideState) {
        soon = s
        guard !drawing else { return }
        drawing = true
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(40))
            guard let self else { return }
            self.drawing = false
            guard let s = self.soon else { return }
            self.soon = nil
            if self.talking || self.asides > 0 { self.waiting = self.waiting ?? s } else { self.pill.show(s) }
        }
    }
    /// In the middle of a task a step without a place on screen only lets the circle wait. It goes at the end.
    func point(at rect: CGRect?) { if rect != nil || !acted { pill.point(at: rect) } else { pill.rest() } }
    /// Marks wait while the user talks. A signature does not: by then they are on to something else.
    func mark(_ marks: [ScreenMark]) { if talking { marked = marks } else { pill.mark(marks) } }
    func draw(_ strokes: [ScreenStroke]) { if talking { drawn = strokes } else { pill.draw(strokes) } }
    func clearMarks() { marked = nil; drawn = nil; pill.clearMarks() }
    func celebrate(steps: Int, seconds: Double) { if !talking { pill.celebrate(steps: steps, seconds: seconds) } }
}
