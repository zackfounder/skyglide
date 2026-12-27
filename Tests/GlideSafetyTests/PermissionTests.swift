import XCTest
import GlideKit
@testable import GlideActions
@testable import GlideSafety

final class PermissionTests: XCTestCase {
    private func gate(_ p: FakePresenter, _ e: FakeEyes) -> Gate {
        let g = Gate(presenter: p, eyes: e, stop: StopSignal(), policy: AppPolicy()); g.policy.otherApps = .ask; return g
    }
    func testAppIsAskedOnceBeforeReadingAndAYesIsRemembered() async throws {
        let notes = app("com.apple.Notes", "Notes"), p = FakePresenter(), e = FakeEyes(); e.snap = Snapshot(app: notes, window: "Notes", elements: [], text: "", takenAt: Date())
        p.answer = { _ in true }
        let g = gate(p, e), eyes = GuardedEyes(e, gate: g)
        _ = try await eyes.look(at: notes); _ = try await eyes.look(at: notes)
        XCTAssertEqual(p.cards.count, 1); XCTAssertEqual(g.policy.override(for: "com.apple.Notes"), .allow)
    }
    func testANoMeansNothingIsReadAndOneTaskDoesNotNag() async {
        let notes = app("com.apple.Notes", "Notes"), p = FakePresenter(), e = FakeEyes(); e.snap = Snapshot(app: notes, window: "Notes", elements: [], text: "", takenAt: Date())
        p.answer = { _ in false }
        let g = gate(p, e), eyes = GuardedEyes(e, gate: g)
        for _ in 0..<3 { do { _ = try await eyes.look(at: notes); XCTFail("read without permission") } catch {} }
        XCTAssertEqual(p.cards.count, 1); XCTAssertEqual(e.looks, 0); XCTAssertNil(g.policy.override(for: "com.apple.Notes"))
    }
    func testPasswordManagersStayBlockedAndAreNeverOffered() async {
        let v = app("com.1password.1password", "1Password"), p = FakePresenter(), e = FakeEyes(); p.answer = { _ in true }
        do { _ = try await GuardedEyes(e, gate: gate(p, e)).look(at: v); XCTFail("read a vault") } catch {}
        XCTAssertEqual(p.cards.count, 0)
    }
}

final class RoleTests: XCTestCase {
    /// Every word the real eyes can report must mean the same thing to the gate.
    func testGateUnderstandsEveryRoleTheEyesReport() {
        for (ax, short) in Role.short where ax != "AXComboBox" { XCTAssertEqual(ScreenElement(id: 1, role: short, label: "").axRole, ax) }
        XCTAssertEqual(ScreenElement(id: 1, role: "tab", label: "").axRole, "AXTab")
    }
}
