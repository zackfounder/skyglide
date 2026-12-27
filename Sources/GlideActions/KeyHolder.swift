import CoreGraphics
import Foundation
import GlideKit

/// For the test of the keeper only: holds W and the left button in one app, says so, and waits to be killed.
public enum KeyHolder {
    public static func run() -> Never {
        pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0)
        let a = CommandLine.arguments; guard a.count == 4, let pid = Int32(a[2]), pid > 1 else { exit(2) }
        let at = CGPoint(x: 10, y: 10); guard let k = KeyKeeper(pid: pid, window: 0, middle: at, onGone: { exit(3) }) else { print("no keeper"); exit(4) }
        let h = HeldKeys(MacWorldSink(pid: pid, window: 0, middle: at), keeper: k)
        _ = h.press(.key(.forward)); _ = h.press(.key(WorldKey("shift")!)); print("held"); fflush(stdout)
        // "hang" stops talking, like a program that is stuck. Anything else beats until it is killed.
        while true { if a[3] != "hang" { k.beat() }; usleep(20_000) }
    }
}
