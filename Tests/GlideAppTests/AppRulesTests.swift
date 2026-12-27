import GlideKit
import XCTest
@testable import Glide
@testable import GlideSafety
@testable import GlideUI

/// With the settings of a fresh install, Skyglide begins while the user talks and takes the short way for System Settings.
@MainActor final class AppRulesTests: XCTestCase {
    private func policy(_ change: (inout GlideSettings.Values) -> Void = { _ in }) -> AppPolicy { var v = GlideSettings.Values(); change(&v); let p = AppPolicy(); AppRules.apply(v, to: p); return p }
    private let slack = AppSetting(bundleID: "com.tinyspeck.slackmacgap", name: "Slack", rule: .ask), system = AppSetting(bundleID: "com.apple.systempreferences", name: "System Settings", rule: .ask)

    func testAFreshInstallStartsWhileTheUserTalks() {
        XCTAssertEqual(GlideSettings.Values().otherApps, .ask, "the case this is about")
        let p = policy(); XCTAssertTrue(AppRules.mayStartEarly(p)); XCTAssertTrue(AppRules.mayAnswerEarly("open Notes", p)); XCTAssertTrue(AppRules.maySettings(p))
    }
    func testOneAppWithARuleStopsOnlyWhatIsAboutIt() {
        let p = policy { $0.apps = [slack] }
        XCTAssertTrue(AppRules.mayStartEarly(p)); XCTAssertTrue(AppRules.maySettings(p)); XCTAssertTrue(AppRules.mayAnswerEarly("open Notes", p)); XCTAssertTrue(AppRules.mayAnswerEarly("ouvre les notes", p))
        XCTAssertFalse(AppRules.mayAnswerEarly("open Slack", p)); XCTAssertFalse(AppRules.mayAnswerEarly("Ouvre slack.", p))
        XCTAssertFalse(AppRules.maySettings(policy { $0.apps = [system] })); XCTAssertFalse(AppRules.maySettings(policy { $0.otherApps = .block })); XCTAssertTrue(AppRules.maySettings(policy { $0.otherApps = .block; var s = system; s.rule = .allow; $0.apps = [s] }))
    }
    /// The early step itself, through the gate as the app sets it up.
    func testWhatNeedsACardStillWaitsForTheEnd() async {
        final class No: ApprovalPresenter, @unchecked Sendable { var asked = 0; func ask(_ c: ApprovalCard) async -> Bool { asked += 1; return false } }
        let no = No(), gate = Gate(presenter: no, eyes: nil, stop: StopSignal(), policy: policy { $0.apps = [slack] }), r = Request(text: "open Slack and then Notes", origin: .voice)
        func early(_ a: Action) async -> Bool { if case .allowed = await Gate.$quiet.withValue(true, operation: { await gate.review(a, app: nil, snapshot: nil, request: r) }) { return true }; return false }
        let notes = await early(.openApp("Notes")), s = await early(.openApp("Slack")); XCTAssertTrue(notes); XCTAssertFalse(s); XCTAssertEqual(no.asked, 0)
        if case .refused = await gate.review(.openApp("Slack"), app: nil, snapshot: nil, request: r) {} else { XCTFail() }; XCTAssertEqual(no.asked, 1)
    }
    func testRulesFollowTheSettings() {
        var a = GlideSettings.Values(), b = a; a.apps = [slack]; let p = AppPolicy(); AppRules.apply(a, to: p); XCTAssertEqual(p.override(for: slack.bundleID), .ask)
        b.otherApps = .allow; AppRules.apply(b, before: a, to: p); XCTAssertNil(p.override(for: slack.bundleID)); XCTAssertEqual(p.otherApps, .allow); XCTAssertEqual(p.names, [:])
    }
}
