import AppKit
@_spi(GlideSafety) import GlideKit
import XCTest
@testable import GlideActions

/// Opens an Apple app in the background, only if it is not running, and quits only what it opened.
final class AppleAppTests: XCTestCase {
    private let eyes = AXEyes(isBlocked: { _ in false })
    private lazy var hands = AXHands(eyes: eyes, stop: StopSignal())

    private func with(_ bundle: String, _ name: String, open: Action, names: [String], _ f: (AppRef) async throws -> Void) async throws {
        try XCTSkipUnless(AXIsProcessTrusted(), "No Accessibility permission")
        try XCTSkipUnless(NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty, "\(name) is already open, so it is left alone")
        let r = try await hands.perform(allow(open)); XCTAssert(r.ok, r.summary)
        let running = try XCTUnwrap(NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first)
        defer { running.terminate() }
        let app = try XCTUnwrap(AXEyes.ref(running))
        for _ in 0..<60 { if try await eyes.look(at: app).elements.count > 5 { break }; try await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertNotEqual(NSWorkspace.shared.frontmostApplication?.processIdentifier, app.pid, "\(name) took the focus")
        for n in names { let found = await eyes.app(named: n); XCTAssertEqual(found?.pid, app.pid, n) }
        try await f(app)
        var t: [Double] = []
        for _ in 0..<15 { let a = Date(); _ = try await eyes.look(at: app); t.append(Date().timeIntervalSince(a) * 1000) }
        t.sort(); print(String(format: "LATENCY look at %@: median %.1f ms, worst %.1f ms, %d elements", name, t[7], t[14], try await eyes.look(at: app).elements.count))
    }
    func testCalculator() async throws {
        try await with("com.apple.calculator", "Calculator", open: .openApp("Calculatrice"), names: ["Calculator", "calculatrice"]) { app in
            var s = try await eyes.look(at: app)
            print(s.text)
            XCTAssertNotNil(s.elements.first { $0.role == "button" })
            for keys in [["7"], ["Multiply", "Multiplier"], ["6"], ["Equals", "Égal", "Égal à"]] {
                let e = try XCTUnwrap(s.elements.first { $0.role == "button" && keys.contains($0.label) }, "\(keys)")
                let r = try await hands.perform(allow(.press(element: e.id), s)); XCTAssert(r.ok, r.summary)
                s = try await eyes.look(at: app)
            }
            XCTAssert(s.text.contains("42"), s.text)
        }
    }
    func testSettingsPage() async throws {
        try await with("com.apple.systempreferences", "System Settings", open: .openSettings("sound"), names: ["System Settings", "Réglages Système", "reglages systeme"]) { app in
            let s = try await eyes.look(at: app); print(s.elements.count, s.window, Dictionary(grouping: s.elements, by: \.role).mapValues(\.count))
            XCTAssert(s.elements.contains { $0.role == "slider" }, s.window)
        }
    }
}
