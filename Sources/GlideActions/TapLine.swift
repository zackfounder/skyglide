import CoreGraphics
import Foundation

/// Clicks one after the other with the real mouse and no fixed wait before the button goes down: move and press are handed over in one go and arrive in that order.
/// A plain click holds still for 50 ms around the press, which in a game is most of the time between two targets.
/// Used on one serial queue only, so a button is always up again before the next one goes down.
final class TapLine: @unchecked Sendable {
    /// The part that touches the Mac.
    struct Mouse {
        var post: (CGEventType, CGPoint) -> Void, here: () -> CGPoint, isDown: () -> Bool
        static func real() -> Mouse {
            let source = CGEventSource(stateID: .hidSystemState)
            // The user's own mouse and keys keep working all the time.
            source?.localEventsSuppressionInterval = 0
            for s in [CGEventSuppressionState.eventSuppressionStateSuppressionInterval, .eventSuppressionStateRemoteMouseDrag] { source?.setLocalEventsFilterDuringSuppressionState([.permitLocalMouseEvents, .permitLocalKeyboardEvents, .permitSystemDefinedEvents], state: s) }
            return Mouse(post: { AXHands.mouse($0, $1, source, clicks: $0 == .mouseMoved ? 0 : 1)?.post(tap: .cghidEventTap) }, here: { CGEvent(source: nil)?.location ?? .zero }, isDown: { CGEventSource.buttonState(.hidSystemState, button: .left) })
        }
    }
    /// Seconds the button stays down, and how long after the last click the pointer goes back to where the user had it.
    static let held = 0.008, rest = 0.15
    private lazy var mouse = make()
    private let make: () -> Mouse; private var n = 0, away: (home: CGPoint, left: CGPoint)?
    init(_ m: @escaping () -> Mouse = Mouse.real) { make = m }
    /// No click is still waiting for the pointer to go home.
    var isFirst: Bool { away == nil }

    /// False when somebody holds the button. The way up is already in the line when this comes back, whatever happens next.
    func tap(_ p: CGPoint, on q: DispatchQueue) -> Bool {
        // Our own last release may need a moment to be known.
        for _ in 0..<5 where mouse.isDown() { usleep(1_000) }
        guard !mouse.isDown() else { return false }
        let now = mouse.here(); n += 1; let mine = n
        away = (away.flatMap { Self.near(now, $0.left) ? $0.home : nil } ?? now, p)
        mouse.post(.mouseMoved, p); mouse.post(.leftMouseDown, p); let down = DispatchTime.now()
        q.async { [self] in
            let left = Self.held - Double(DispatchTime.now().uptimeNanoseconds - down.uptimeNanoseconds) / 1e9
            if left > 0 { usleep(UInt32(left * 1e6)) }
            mouse.post(.leftMouseUp, p)
        }
        q.asyncAfter(deadline: .now() + Self.rest) { [self] in
            guard n == mine, let a = away else { return }
            away = nil; if Self.near(mouse.here(), a.left) { mouse.post(.mouseMoved, a.home) }      // else the user has it
        }
        return true
    }
    private static func near(_ a: CGPoint, _ b: CGPoint) -> Bool { hypot(a.x - b.x, a.y - b.y) < 4 }
}
