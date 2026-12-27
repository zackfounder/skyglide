import CoreGraphics
import Foundation
import GlideKit

/// Keys that stay down while the rules go on. Whatever ends the run lets them go, and a second process does it if Skyglide itself is gone.
final class ReflexGrip: @unchecked Sendable {
    private let held: HeldKeys, keeper: (any KeyKeeping)?, timer: DispatchSourceTimer
    init?(_ body: any ReflexBody, pid: pid_t, window: CGWindowID, frame: CGRect, stop: StopSignal) {
        let gone = Gone(); guard let (sink, k) = body.holder(pid: pid, window: window, frame: frame, onGone: { gone.h?.close(.stopped) }) else { return nil }
        let h = HeldKeys(sink, keeper: k); held = h; gone.h = h; keeper = k
        timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "glide.reflex.grip", qos: .userInteractive)); timer.schedule(deadline: .now(), repeating: .milliseconds(80))
        timer.setEventHandler { if stop.isStopped { h.close(.stopped) }; k.beat() }; timer.resume()
    }
    private final class Gone: @unchecked Sendable { weak var h: HeldKeys? }
    func isDown(_ k: String) -> Bool { WorldKey(k).map { held.down.contains(.key($0)) } ?? false }
    func press(_ k: String) -> Bool { WorldKey(k).map { held.press(.key($0)) } ?? false }
    func release(_ k: String) { WorldKey(k).map { held.release(.key($0)) } }
    /// Everything up, and it may go down again later.
    func rest() { held.releaseAll() }
    func close() { held.close(.done); timer.cancel(); keeper?.finish() }
    deinit { held.close(.done); timer.cancel() }
}
