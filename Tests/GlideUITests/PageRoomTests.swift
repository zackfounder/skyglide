import AppKit
import GlideKit
import XCTest
@testable import GlideUI

/// The window of a full page, its version line and the sentences of Settings. Nothing is put on the screen.
@MainActor final class PageRoomTests: XCTestCase {
    private let area = CGRect(x: 0, y: 0, width: 1440, height: 870)
    func testAsTallAsThePage() {
        let was = CGRect(x: 280, y: 400, width: 880, height: 400)
        XCTAssertNil(PageRoom.frame(was, content: 180, area: area, shrink: true), "never lower than the least")
        XCTAssertEqual(PageRoom.frame(was, content: 552.3, area: area, shrink: false), CGRect(x: 280, y: 247, width: 880, height: 553), "the top edge stays")
        XCTAssertEqual(PageRoom.frame(was, content: 9000, area: area, shrink: false)?.height, 800, "a long page is as before")
        XCTAssertEqual(PageRoom.frame(was, content: 9000, area: CGRect(x: 0, y: 0, width: 1280, height: 700), shrink: false)?.height, 660)
        let tall = CGRect(x: 280, y: 20, width: 880, height: 800)
        XCTAssertNil(PageRoom.frame(tall, content: 500, area: area, shrink: false), "it does not jump while it is written"); XCTAssertEqual(PageRoom.frame(tall, content: 500, area: area, shrink: true)?.maxY, 820)
        let low = PageRoom.frame(CGRect(x: 0, y: 30, width: 880, height: 400), content: 780, area: area, shrink: false)!; XCTAssertGreaterThanOrEqual(low.minY, 0); XCTAssertLessThanOrEqual(low.maxY, area.maxY)
    }
    func testWhoeverPullsItKeepsTheirSize() {
        let d = UserDefaults(suiteName: "glide-room-\(UUID().uuidString)")!, room = PageRoom(store: d), w = NSWindow(contentRect: CGRect(x: 200, y: 200, width: 880, height: 700), styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false; room.opened(w); XCTAssertEqual(w.frame.height, 400); room.fit(w, content: 600, shrink: false); XCTAssertEqual(w.frame.height, 600)
        NotificationCenter.default.post(name: NSWindow.didEndLiveResizeNotification, object: w); XCTAssertTrue(room.isUsers)
        room.fit(w, content: 450, shrink: true); XCTAssertEqual(w.frame.height, 600); PageRoom(store: d).opened(w); XCTAssertEqual(w.frame.height, 600)
    }
    /// The real page, measured in a web view that is on no screen.
    func testAShortPageIsMeasuredShort() async throws {
        let p = PageWindow(); await p.load(); func call(_ s: String) async throws -> Any? { try await p.web!.callAsyncJavaScript(s, arguments: [:], in: nil, contentWorld: .page) }
        _ = try await call("glide.begin('Writing', false)"); _ = await p.add(#"{"t":"title","text":"Paris"}"#); _ = await p.add(#"{"t":"text","text":"The capital of France."}"#)
        let short = try await call("return glide.height()") as? Double ?? 0; XCTAssertGreaterThan(short, 40); XCTAssertLessThan(short, 600)
        for i in 0..<30 { _ = await p.add(#"{"t":"text","text":"Paragraph \#(i), with some words in it."}"#) }
        let long = try await call("return glide.height()") as? Double ?? 0; XCTAssertGreaterThan(long, 800)
    }
    func testTheVersion() {
        let e = Edition(["CFBundleShortVersionString": "9.2", "SkyglideCommit": "1dce600+"]); XCTAssertEqual(VersionLine.name(e), "Skyglide 9.2"); XCTAssertEqual(VersionLine.menu(e)?.string, "Skyglide 9.2  1dce600+")
        XCTAssertEqual(Edition(["SkyglideCommit": "<b>x"]).commit, ""); XCTAssertNil(VersionLine.menu(Edition()), "a copy that is no app has no version")
        let m = MenuBarItem(settings: GlideSettings()); m.edition = e; m.rebuild(); let last = m.menu.items.last; XCTAssertEqual(last?.attributedTitle?.string, "Skyglide 9.2  1dce600+"); XCTAssertEqual(last?.isEnabled, false)
    }
    func testTrueSentences() {
        for l in [Language.en, .fr] {
            XCTAssertNil(Copy.privateWhy(l).range(of: "local model|modèle local", options: .regularExpression)); XCTAssertNil(Copy.pointerWhy(l).range(of: "never moves|bouge jamais", options: .regularExpression))
            XCTAssertTrue(Copy.callNameWhy(l).contains("Glide"))
            for t in [Copy.privateWhy(l), Copy.pointerWhy(l), Copy.callNameWhy(l), Copy.myVoiceWhy(l)] { XCTAssertNil(t.range(of: "[\u{2013}\u{2014}]", options: .regularExpression)) }
        }
    }
}
