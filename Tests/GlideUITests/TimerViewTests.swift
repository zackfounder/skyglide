import AppKit
import GlideKit
import SwiftUI
import XCTest
@testable import GlideUI

@MainActor final class TimerViewTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    override func setUp() async throws { NSApplication.shared.setActivationPolicy(.prohibited) }
    func row(_ s: Double, left: Double? = nil, ringing: Bool = false, at: String? = nil, _ title: String = "Pasta") -> TimerRow { .init(id: UUID(), title: title, ends: now.addingTimeInterval(s), total: 600, left: left, ringing: ringing, at: at) }

    func testDigits() {
        for (s, want) in [(581.0, "9:41"), (580.2, "9:41"), (59, "0:59"), (0.1, "0:01"), (0, "0:00"), (-3, "0:00"), (3600, "1:00:00"), (5025, "1:23:45")] { XCTAssertEqual(TimerRow.digits(s), want) }
    }
    func testMenuBarShowsTheFirstRunningTimerOnly() {
        XCTAssertEqual(TimerRow.menuBar([row(900), row(581), row(30, left: 30), row(5, at: "7:00"), row(-1, ringing: true)], now: now), "9:41"); XCTAssertNil(TimerRow.menuBar([], now: now)); XCTAssertNil(TimerRow.menuBar([row(5, at: "7:00")], now: now)); XCTAssertNil(TimerRow.menuBar([row(30, left: 30)], now: now))
    }
    func testWhatVoiceOverSays() {
        XCTAssertEqual(row(581).label(now, .en), "Pasta, 9 minutes 41 seconds left"); XCTAssertEqual(row(61).label(now, .fr), "Pasta, il reste 1 minute 1 seconde"); XCTAssertEqual(row(0, left: 60).label(now, .en), "Pasta, 1 minute left, paused")
        XCTAssertEqual(row(0, ringing: true).label(now, .fr), "Pasta, sonne"); XCTAssertEqual(row(0, at: "7:00 AM tomorrow").label(now, .en), "Pasta, 7:00 AM tomorrow")
    }
    func testTheLineGetsShorter() {
        let r = CGRect(x: 0, y: 0, width: 268, height: 8), w = [1.0, 0.5, 0.1, 0].map { TimerInk(share: $0).path(in: r).boundingRect.width }
        XCTAssertEqual(w, w.sorted(by: >)); XCTAssertEqual(w[0], 268, accuracy: 1); XCTAssertEqual(w[3], 5.2, accuracy: 0.1); XCTAssertEqual(row(300).share(now), 0.5); XCTAssertEqual(row(9000).share(now), 1)
        XCTAssertTrue(r.insetBy(dx: -0.1, dy: -0.1).contains(TimerInk(share: 1).path(in: r).boundingRect))
    }
    func testTheMenuHasThemOnlyWhileThereAreAny() {
        let m = MenuBarItem(settings: GlideSettings()), b = TimerBoard(); m.timers = b; m.rebuild(); let plain = m.menu.items.count; XCTAssertNil(m.menu.items[0].view)
        b.rows = [row(581)]; m.rebuild(); XCTAssertEqual(m.menu.items.count, plain + 2); XCTAssertGreaterThan(m.menu.items[0].view!.frame.height, 40); XCTAssertEqual(m.menu.items[0].view!.frame.width, TimerView.width, accuracy: 1); m.countdown = "9:41"      // not installed: nothing happens
    }
    /// TIMER_SHOTS=<folder> draws it into windows that are never shown.
    func testPictures() async throws {
        guard let to = ProcessInfo.processInfo.environment["TIMER_SHOTS"] else { throw XCTSkip("only on request") }
        for l in Language.allCases { for dark in [false, true] {
            let b = TimerBoard(language: l), fr = l == .fr, now = self.now
            b.rows = [row(0, ringing: true, fr ? "Œufs" : "Eggs"), row(431, fr ? "Pâtes" : "Pasta"), row(0, left: 95, fr ? "Thé vert" : "Green tea"), row(9000, at: fr ? "17:00 aujourd’hui" : "5:00 PM today", fr ? "Envoyer la facture de décembre" : "Send the December invoice")]
            let host = NSHostingView(rootView: Page(settings: GlideSettings()) { TimerView(board: b, frozen: now) }.environment(\.colorScheme, dark ? .dark : .light)), w = NSWindow(contentRect: .init(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); w.contentView = host; w.setContentSize(host.fittingSize); host.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(100))
            let z = host.bounds.size, rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(z.width * 2), pixelsHigh: Int(z.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = z; host.cacheDisplay(in: host.bounds, to: rep); try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: to).appendingPathComponent("timers-\(l.rawValue)-\(dark ? "dark" : "light").png"))
        } }
    }
}
