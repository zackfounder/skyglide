import GlideKit
import XCTest
@testable import GlideSafety

private final class Listener: WakingEyes, @unchecked Sendable {
    var asked: [String] = []
    func frontApp() async -> AppRef? { nil }
    func app(named: String) async -> AppRef? { nil }
    func look(at app: AppRef) async throws -> Snapshot { throw GlideError.notFound("window") }
    func change(in app: AppRef, within ms: Double, naming: String?) async { asked.append(app.name) }
}
/// Waiting for a change is a way of looking too: never at a blocked app.
final class WakingGuardTests: XCTestCase {
    func testABlockedAppIsNotListenedTo() async {
        let r = Rig(), e = Listener(), g = GuardedEyes(e, gate: r.gate)
        await g.change(in: app("com.1password.1password", "1Password"), within: 5, naming: nil); XCTAssertEqual(e.asked, [])
        await g.change(in: app("com.apple.Notes", "Notes"), within: 5, naming: nil); XCTAssertEqual(e.asked, ["Notes"])
    }
    /// In the app a shield lies between the rules and the real eyes. Without this, every wait there would fall back to looking again and again.
    func testTheShieldPassesTheWaitOn() async {
        let r = Rig(), e = Listener(), g = GuardedEyes(ShieldedEyes(e, shield: Shield()), gate: r.gate)
        await g.change(in: app("com.apple.Notes", "Notes"), within: 5, naming: nil); XCTAssertEqual(e.asked, ["Notes"])
        await g.change(in: app("com.1password.1password", "1Password"), within: 5, naming: nil); XCTAssertEqual(e.asked, ["Notes"])
    }
}
