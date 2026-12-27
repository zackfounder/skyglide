import AppKit
import XCTest
import GlideProofKit
@testable import GlideProof
@testable import GlideProofPage

/// The page is built but never shown. Its controls are used the way accessibility does it.
@MainActor final class PageTests: XCTestCase {
    private var file: URL!
    override func setUp() { file = FileManager.default.temporaryDirectory.appendingPathComponent("page-\(UUID().uuidString).json") }
    override func tearDown() { try? FileManager.default.removeItem(at: file) }
    private func page(_ task: String) -> (PageWindow, Trial) {
        var d = Dice(3); let t = Suite.trial(task, folder: "~/x", dice: &d)!, store = PageStore(t.scene, file: file)
        let p = PageWindow(t.scene, store: store); store.open(); p.sample(); return (p, t)
    }
    private var state: PageState { try! JSONDecoder().decode(PageState.self, from: Data(contentsOf: file)) }
    private func all<T: NSView>(_ v: NSView?, _ k: T.Type) -> [T] { guard let v else { return [] }; return (v as? T).map { [$0] } ?? v.subviews.flatMap { all($0, k) } }

    func testAFreshPageHoldsExactlyWhatTheSceneSays() {
        for n in Suite.names { let (_, t) = page(n); XCTAssertTrue(state.ready); XCTAssertEqual(state.values, t.scene.values, n); XCTAssertTrue(state.events.isEmpty, n) }
    }
    func testTheFormThroughItsControls() throws {
        let (p, t) = page("form"), root = p.window.contentView
        for f in all(root, NSTextField.self) where f.isEditable {
            // The very element other apps are offered. A value written there tells no delegate.
            let e = NSAccessibility.unignoredDescendant(of: f) as! NSObject & NSAccessibilityProtocol
            let name = try XCTUnwrap(e.accessibilityLabel()); e.setAccessibilityValue(t.end.values[name]!)
        }
        let buttons = all(root, NSButton.self)
        _ = buttons.first { $0.title == "Quiet table" }!.cell?.accessibilityPerformPress()
        _ = buttons.first { $0.title == "Save" }!.cell?.accessibilityPerformPress()
        XCTAssertEqual(state.pressed, t.end.pressed); XCTAssertEqual(Checker.problems(t.end, Truth(page: state, files: [:])), [])
    }
    func testMenuAndEqualButtons() {
        let (p, t) = page("menu"), m = all(p.window.contentView, NSPopUpButton.self).first { (NSAccessibility.unignoredDescendant(of: $0) as? NSAccessibilityProtocol)?.accessibilityLabel() == "Size" }!
        m.selectItem(withTitle: t.end.values["Size"]!); p.sample(); XCTAssertEqual(state.values, t.end.values)
        let (q, u) = page("same-buttons"), b = all(q.window.contentView, NSButton.self); XCTAssertEqual(b.map(\.title), Array(repeating: "Open", count: 4))
        b.forEach { $0.performClick(nil) }; XCTAssertEqual(Set(state.pressed.map(\.id)).count, 4); XCTAssertTrue(state.pressed.contains(u.end.pressed[0]))
    }
    func testScroll() {
        let (p, _) = page("scroll"), s = all(p.window.contentView, NSScrollView.self)[0]
        XCTAssertEqual(state.scroll, 0)
        s.contentView.scroll(to: NSPoint(x: 0, y: s.documentView!.frame.height - s.contentView.bounds.height)); p.sample(); XCTAssertGreaterThan(state.scroll, 0.99)
    }
    /// Pictures to look at, only when a folder is given.
    func testPictures() throws {
        guard let dir = ProcessInfo.processInfo.environment["PROOF_PICTURES"] else { throw XCTSkip("no folder given") }
        for n in Suite.names {
            let (p, _) = page(n), v = p.window.contentView!.superview!, r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
            v.cacheDisplay(in: v.bounds, to: r); try r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: dir + "/\(n).png"))
        }
    }
}
