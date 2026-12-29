import GlideKit
import SwiftUI
import XCTest
@testable import GlideUI

@MainActor final class BigTaskWindowTests: XCTestCase {
    override func tearDown() { UserDefaults.standard.removeObject(forKey: "bigTaskBrain") }
    func testStart() {
        let d = BigTaskDesk(); var got: [(String, BigTask)] = []; d.onStart = { got.append(($0, $1)) }
        d.text = " \n 1. "; XCTAssertFalse(d.start())
        d.brain = .best; d.behind = true; d.text = "1. open Notes\n2. write hello\n"; XCTAssertTrue(d.start())
        XCTAssertEqual(got.count, 1); XCTAssertEqual(got[0].0, "1. open Notes\n2. write hello"); XCTAssertEqual(got[0].1, BigTask(brain: .best, behind: true)); XCTAssertEqual(d.text, "")
        XCTAssertEqual(BigTaskDesk().brain, .best)      // kept for the next time
        d.canChoose = false; d.text = "go"; _ = d.start(); XCTAssertEqual(got[1].1.brain, .auto)
    }
    func testReturnNumbersTheNextStep() { let d = BigTaskDesk(); d.text = "1. open Notes"; d.text += "\n"; XCTAssertEqual(d.text, "1. open Notes\n2. ") }
    /// Drawn off screen. Pictures only when a folder is given.
    func testItFits() throws {
        for l in [Language.en, .fr] { for dark in [false, true] { for full in [false, true] {
            let s = GlideSettings(); s.values.language = l; let d = BigTaskDesk(); d.brain = full ? .best : .auto; d.behind = full
            if full { d.text = "Plan a weekend in Lisbon for two, under 600 euros.\n1. Find a flight from Paris on Friday evening\n2. Compare three hotels near Alfama, with price and score\n3. Put everything in a new Numbers table\n4. Save it as Lisbon on the desktop" }
            let h = NSHostingView(rootView: BigTaskView(d: d, settings: s)); h.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            h.frame = CGRect(x: 0, y: 0, width: 560, height: 460); h.layoutSubtreeIfNeeded(); XCTAssertLessThanOrEqual(h.fittingSize.height, 460, "\(l) \(h.fittingSize)")
            guard let dir = ProcessInfo.processInfo.environment["GLIDE_SECRET_SHOTS"] else { continue }
            let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 640, height: 560), styleMask: [.titled], backing: .buffered, defer: false); w.appearance = h.appearance; w.contentView = h; h.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date() + 0.3)
            let r = try XCTUnwrap(h.bitmapImageRepForCachingDisplay(in: h.bounds)); h.cacheDisplay(in: h.bounds, to: r); try r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/big-\(l.rawValue)-\(dark ? "dark" : "light")-\(full ? "full" : "empty").png"))
        } } }
    }
}
