import CoreGraphics
import Foundation
import GlideKit

/// Wrap the real Hands in this. It spends each approval once and refuses copies, old ones and anything after Stop.
public final class GuardedHands: Hands, @unchecked Sendable {
    private let hands: Hands, gate: Gate
    private let lock = NSLock(); private var watching: (task: Task<Void, Never>, was: (count: Int, hides: Bool))?
    public init(_ hands: Hands, gate: Gate) { self.hands = hands; self.gate = gate }
    public func target(of action: Action, in snapshot: Snapshot?) async -> CGRect? { await hands.target(of: action, in: snapshot) }
    public func perform(_ action: AuthorizedAction) async throws -> ActionResult {
        try gate.redeem(action); endWatch()
        // The clipboard can have changed since the check, while a card was open.
        if SecretRules.pastes(action.action, action.snapshot), gate.clipIsSecret() { gate.finished(action, "refused"); throw GlideError.unsupported(Gate.noPaste(gate.language)) }
        let clip = gate.clipBefore(action)
        defer { if let clip { watch(clip) } }
        do { let r = try await hands.perform(action); gate.finished(action, r.ok ? "done" : "failed"); return r } catch { gate.finished(action, "failed"); throw error }
    }
    /// A page may copy at once, or only after it asked its server.
    private func watch(_ was: (count: Int, hides: Bool)) {
        if gate.tidyClip(was) { return }
        let t = Task.detached { [gate] in for ms in [100, 250, 500, 900] { do { try await Task.sleep(for: .milliseconds(ms)) } catch { return }; if gate.tidyClip(was) { return } } }
        lock.withLock { watching?.task.cancel(); watching = (t, was) }
    }
    /// The next step begins. What came until now is judged once more, and what comes from now on belongs to that step.
    private func endWatch() {
        guard let w = lock.withLock({ defer { watching = nil }; return watching }) else { return }
        w.task.cancel(); gate.tidyClip(w.was)
    }
    public func undoLast() async throws -> ActionResult { try await hands.undoLast() }
    public func giveBack() async { await hands.giveBack() }
}

/// Wrap the real Eyes in this. Blocked apps and bank or password pages never reach the model.
public final class GuardedEyes: SeeingEyes, WakingEyes, @unchecked Sendable {
    private let eyes: Eyes, gate: Gate
    public init(_ eyes: Eyes, gate: Gate) { self.eyes = eyes; self.gate = gate }
    public func frontApp() async -> AppRef? { await eyes.frontApp() }
    public func app(named: String) async -> AppRef? { await eyes.app(named: named) }
    public func look(at app: AppRef) async throws -> Snapshot {
        if gate.isBlocked(app) { throw GlideError.blockedApp(app.name) }
        guard await gate.permit(app) else { throw GlideError.blockedApp(app.name) }
        let s = try await eyes.look(at: app)
        if gate.isBlocked(s.app) || gate.policy.blockedSite(in: s) != nil { throw GlideError.blockedApp(app.name) }
        gate.observe(s); return Self.masked(s)
    }
    /// Keys that a program printed are not for a model.
    static func masked(_ s: Snapshot) -> Snapshot {
        guard Surface(app: s.app, snap: s).terminal else { return s }
        let shell = Commands.isShell(s.app), text = Secrets.masked(s.text, named: shell), page = Secrets.masked(s.page, named: shell)
        guard text != s.text || page != s.page else { return s }
        // In a file the words of the user stay what they are, so that a change next to a key still finds its place.
        let elements = !shell ? s.elements : s.elements.map { e in ScreenElement(id: e.id, role: e.role, label: e.label, value: e.value.map { Secrets.masked($0, named: true) }, isOn: e.isOn, isWeb: e.isWeb, frame: e.frame) }
        var out = Snapshot(app: s.app, window: s.window, elements: elements, text: text, takenAt: s.takenAt)
        out.page = page; out.address = s.address; out.links = s.links; out.unnamed = s.unnamed; out.isDrawing = s.isDrawing
        return out
    }
    /// The same rules as for a look, asked again right before the picture is handed over.
    public func see(_ app: AppRef) async throws -> Sight {
        guard let eyes = eyes as? SeeingEyes else { throw GlideError.unsupported("No picture can be taken here") }
        if gate.isBlocked(app) { throw GlideError.blockedApp(app.name) }
        guard await gate.permit(app) else { throw GlideError.blockedApp(app.name) }
        let p = try await eyes.see(app)
        if gate.isBlocked(app) { eyes.forget(); throw GlideError.blockedApp(app.name) }
        return p
    }
    public func aim(_ kind: Pointing.Kind, _ path: [Aim], what: String, sight: Int?, in snapshot: Snapshot) async throws -> Pointing {
        guard let eyes = eyes as? SeeingEyes else { throw GlideError.unsupported("The mouse cannot be used here") }
        if gate.isBlocked(snapshot.app) { throw GlideError.blockedApp(snapshot.app.name) }
        return try await eyes.aim(kind, path, what: what, sight: sight, in: snapshot)
    }
    public func forget() { (eyes as? SeeingEyes)?.forget() }
    /// Nothing is asked of a blocked app, and nothing is learned here: the look that follows goes through the rules above.
    public func change(in app: AppRef, within ms: Double, naming: String?) async {
        guard let eyes = eyes as? WakingEyes, !gate.isBlocked(app) else { try? await Task.sleep(nanoseconds: UInt64(max(0, ms) * 1e6)); return }
        await eyes.change(in: app, within: ms, naming: naming)
    }
}
