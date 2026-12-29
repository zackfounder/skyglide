import AppKit
import CoreGraphics
import Foundation
import GlideKit

/// Presses the texts that PictureEyes found, with a click in their middle, and uses the real mouse at places the model named in a picture.
/// Everything else goes to the ordinary hands unchanged.
/// It gets only actions that the safety gate approved, like the hands it wraps.
public final class PictureHands: Hands, @unchecked Sendable {
    typealias Poke = @Sendable (Pointing, [CGPoint], AuthorizedAction) async throws -> ActionResult
    typealias Click = @Sendable (CGPoint, String, AuthorizedAction) async throws -> ActionResult
    private let lock = NSLock(); private var hovers = false      // the last thing done was to rest the pointer on something, or to select a text
    private let hands: any Hands, eyes: PictureEyes, stop: StopSignal, click: Click, front: @Sendable (pid_t, CGPoint) -> CGWindowID?
    private let raise: @Sendable (AuthorizedAction) async throws -> ActionResult?, poke: Poke, still: @Sendable (Double) async -> Bool
    private let isFront: @Sendable (pid_t) -> Bool, address: @Sendable (AuthorizedAction) async throws -> ActionResult?

    public convenience init(_ hands: AXHands, eyes: PictureEyes, stop: StopSignal) {
        self.init(hands, eyes: eyes, stop: stop, click: { try await hands.click($0, $1, $2) }, front: { pid, p in WindowCamera.windows(of: pid, all: true).first { $0.bounds.contains(p) }?.id }, raise: { try await hands.bringForward($0) }, poke: { try await hands.point($0, $1, $2) }, still: { await hands.still($0) },
                  isFront: { NSWorkspace.shared.frontmostApplication?.processIdentifier == $0 }, address: { try await hands.openAddress($0) })
    }
    /// - Parameters:
    ///   - front: the window of that app which lies on top at a point.
    ///   - raise: brings the app to the front. Its answer is what went wrong, or nil.
    ///   - poke: does a tap, a drag or a hover at these places of the screen.
    ///   - still: waits until the user's own hand has left the mouse alone, at most so many seconds.
    ///   - isFront: whether that app is the one the user is in.
    ///   - address: opens where a link leads, when the link itself cannot be pressed.
    init(_ hands: any Hands, eyes: PictureEyes, stop: StopSignal, click: @escaping Click, front: @escaping @Sendable (pid_t, CGPoint) -> CGWindowID?,
         raise: @escaping @Sendable (AuthorizedAction) async throws -> ActionResult? = { _ in nil }, poke: @escaping Poke = { _, _, _ in throw GlideError.unsupported("mouse") }, still: @escaping @Sendable (Double) async -> Bool = { _ in true },
         isFront: @escaping @Sendable (pid_t) -> Bool = { _ in true }, address: @escaping @Sendable (AuthorizedAction) async throws -> ActionResult? = { _ in nil }) {
        self.isFront = isFront; self.address = address; self.poke = poke; self.still = still; self.raise = raise; self.hands = hands; self.eyes = eyes; self.stop = stop; self.click = click; self.front = front
    }

    private static func picture(_ a: Action, _ s: Snapshot?) -> ScreenElement? {
        let id: Int
        switch a {
        case .press(let i), .setText(let i, _), .appendText(let i, _), .replaceText(let i, _, _), .scroll(.some(let i), _): id = i
        default: return nil
        }
        return s?.elements.first { $0.id == id && $0.isFromPicture }
    }
    public func target(of action: Action, in snapshot: Snapshot?) async -> CGRect? {
        guard let s = snapshot, let e = Self.picture(action, s) else { return await hands.target(of: action, in: snapshot) }
        guard let f = e.frame, AXHands.onScreen(f, pid: s.app.pid) else { return nil }
        return f
    }
    public func undoLast() async throws -> ActionResult { try await hands.undoLast() }
    public func giveBack() async { lock.withLock { hovers = false }; await hands.giveBack() }

    public func perform(_ a: AuthorizedAction) async throws -> ActionResult {
        if case .point(let t) = a.action { let r = try await point(t, a); lock.withLock { hovers = r.ok && (t.kind == .hover || t.kind == .tap3) }; return r }
        // What a hover opened belongs to the pointer: a press that comes from elsewhere can close it, or choose what the pointer still rests on.
        // A selected text can be lost the same way.
        let open = lock.withLock { let h = hovers; hovers = false; return h }
        if open, case .press(let id) = a.action, let s = a.snapshot, let e = s.elements.first(where: { $0.id == id }), e.isWeb, !e.isFromPicture {
            // Selecting or resting there may have moved the page or opened a bar, so the place it has now, and only while nothing else lies there.
            try going(); guard let now = try await place(e, a, s) else { throw GlideError.notFound("“\(e.said)”, the window has changed there") }
            return try await click(now, "“\(e.said)”", a)
        }
        // A field on a page often opens its calendar or its suggestions on a click, and not when it only gets the cursor.
        // Taking the cursor may have scrolled the page, so the click goes to where the field is now. While the user is in another app or uses the mouse, the cursor has to do.
        if case .press(let id) = a.action, let s = a.snapshot, let e = s.elements.first(where: { $0.id == id }), e.isWeb, ["field", "textarea"].contains(e.role) {
            let r = try await press(a); try going()
            if r.ok, !Backstage.shared.isOn, isFront(s.app.pid), await still(1), isFront(s.app.pid), let now = try? await place(e, a, s) { try going(); _ = try? await click(now, "“\(e.label)”", a) }
            return r
        }
        guard let s = a.snapshot, let e = Self.picture(a.action, s) else { return try await press(a) }
        try going()
        guard case .press = a.action else { throw GlideError.unsupported("“\(e.label)” is only a text in a picture. It can be pressed, nothing else. To scroll, leave the ID out") }
        if let app = a.app, app != s.app { throw GlideError.notFound("“\(e.label)”") }
        // First the app, then the look: a game may show something else once it is in front.
        if let failed = try await raise(a) { return failed }
        let (spot, p) = try await eyes.find(e, in: s), middle = CGPoint(x: spot.midX, y: spot.midY)
        try going()
        guard front(s.app.pid, middle) == p.window else { return ActionResult(ok: false, summary: "Another window covers “\(e.label)”", canUndo: false) }
        let r = try await click(middle, "“\(e.label)”", a)
        guard r.ok else { return r }
        return await answered(r) { await self.eyes.hasChanged(since: p, s.app) }
    }
    private func going() throws { if stop.isStopped { throw GlideError.stopped } }
    /// What is drawn answers a moment later. Says what was seen, never more.
    private func answered(_ r: ActionResult, _ changed: () async -> Bool?) async -> ActionResult {
        let end = Date().addingTimeInterval(0.6)
        while Date() < end, !stop.isStopped {
            try? await Task.sleep(nanoseconds: 50_000_000)
            // What lit up only because the pointer passed over it is dark again a moment later, and is no answer.
            if await changed() != false { try? await Task.sleep(nanoseconds: 80_000_000); if await changed() != false { return r } }
        }
        return ActionResult(ok: true, summary: r.summary + ", no change seen yet", canUndo: false)
    }

    /// The app to the front, every place looked at once more, then the mouse. While the user's hand is on it, this waits.
    private func point(_ t: Pointing, _ a: AuthorizedAction) async throws -> ActionResult {
        guard let s = a.snapshot, a.app == nil || a.app == s.app else { throw GlideError.notFound("“\(t.what)”") }
        var r = ActionResult(ok: false, summary: AXHands.userMoved, canUndo: false)
        for _ in 0..<3 {
            try going()
            guard await still(10) else { try going(); return r }
            if let failed = try await raise(a) { return failed }
            let (path, window, p) = try await eyes.confirm(t, in: s)
            try going()
            guard path.allSatisfy({ front(s.app.pid, $0) == window }) else { return ActionResult(ok: false, summary: "Another window covers “\(t.what)”", canUndo: false) }
            r = try await poke(t, path, a)
            if r.ok { return p == nil ? r : await answered(r) { await self.eyes.hasChanged(since: p!, anywhere: s.app) } }
            guard r.summary == AXHands.userMoved else { return r }
        }
        return r
    }
    /// The middle of an element where it is at this moment, or nil when it is gone, covered, or something else lies there.
    private func place(_ e: ScreenElement, _ a: AuthorizedAction, _ s: Snapshot) async throws -> CGPoint? {
        guard let f = await hands.target(of: a.action, in: s), let window = try await eyes.window(of: s.app) else { return nil }
        let middle = CGPoint(x: f.midX, y: f.midY)
        return front(s.app.pid, middle) == window && eyes.isOnly(e, at: middle, s.app) ? middle : nil
    }
    /// A web page often makes plain text or a box clickable without saying so. What cannot be pressed there is clicked, at the place it has now.
    private func press(_ a: AuthorizedAction) async throws -> ActionResult {
        guard case .press(let id) = a.action, let s = a.snapshot, let e = s.elements.first(where: { $0.id == id }), e.isWeb else { return try await hands.perform(a) }
        var first: ActionResult?, why: Error?
        do { let r = try await hands.perform(a); if r.ok || !r.summary.hasSuffix(AXHands.noPress) { return r }; first = r }
        catch GlideError.unsupported(let w) where w.hasSuffix(AXHands.noPress) { why = GlideError.unsupported(w) }
        func give() async throws -> ActionResult {
            try going(); if e.role == "link", let r = try await address(a) { return r }
            if let first { return first }; throw why!
        }
        try going()
        guard await still(10), try await raise(a) == nil, let middle = try await place(e, a, s) else { return try await give() }
        return try await click(middle, e.label.isEmpty ? e.role : "“\(e.label)”", a)
    }
}
