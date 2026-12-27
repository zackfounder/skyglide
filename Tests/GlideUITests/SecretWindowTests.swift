import AppKit
import GlideKit
import SwiftUI
import XCTest
@testable import GlideUI

@MainActor final class SecretWindowTests: XCTestCase {
    final class FakeClips: Clips { var text: String?, count = 1, cleared = 0; init(_ t: String?) { text = t }; func clear() { text = nil; count += 1; cleared += 1 } }
    override func setUp() async throws { NSApplication.shared.setActivationPolicy(.prohibited) }
    func desk(_ clip: String?, typed: String) -> (SecretDesk, FakeClips) { let d = SecretDesk(), c = FakeClips(clip); d.field.clips = c; d.field.typed = typed; return (d, c) }

    func testAPastedValueLeavesTheClipboard() {
        let (d, c) = desk("Zq7Rk2Xw9Lm4\n", typed: "Zq7Rk2Xw9Lm4"); d.field.tidy(); XCTAssertEqual(c.cleared, 1)
        let (e, k) = desk("something else", typed: "Zq7Rk2Xw9Lm4"); XCTAssertEqual(e.field.take()?.text(), "Zq7Rk2Xw9Lm4"); XCTAssertEqual(k.cleared, 0, "only if it is still the same"); XCTAssertNil(e.field.take(), "read once")
    }
    func testSavingAndRefusing() async {
        let (d, _) = desk(nil, typed: "Zq7Rk2Xw9Lm4"); d.begin("Vercel API key"); XCTAssertEqual(d.kind, .key); d.field.typed = "Zq7Rk2Xw9Lm4"; d.places = "vercel.com, app.vercel.com"
        var got: (String, SecretKind, [String], Int)?; d.onSave = { n, k, p, v in got = (n, k, p, v.count); return "No." }
        await d.save(); XCTAssertEqual(got?.0, "Vercel API key"); XCTAssertEqual(got?.2, ["vercel.com", "app.vercel.com"]); XCTAssertEqual(got?.3, 12); XCTAssertEqual(d.note, "No."); XCTAssertTrue(d.adding); XCTAssertEqual(d.field.typed, "")
        d.field.typed = "Zq7Rk2Xw9Lm4"; d.onSave = { _, _, _, _ in nil }; await d.save(); XCTAssertFalse(d.adding); XCTAssertEqual(d.name, "")
    }
    func testAShownValueGoesAwayWithTheWindow() async {
        let d = SecretDesk(), i = SecretItem(id: UUID(), name: "Vercel password", kind: .password, places: [], added: Date()); d.onReveal = { _ in SecretBytes("Zq7Rk2Xw9Lm4") }
        await d.reveal(i); XCTAssertNotNil(d.shown); d.leave(); XCTAssertNil(d.shown); await d.reveal(i); await d.reveal(i); XCTAssertNil(d.shown, "a second press hides it")
        // Closed, or the mode ended, while the question was open: the value that comes back is shown nowhere.
        for end in [{ d.leave(closing: true) }, { d.lock() }] { d.onReveal = { _ in end(); return SecretBytes("Zq7Rk2Xw9Lm4") }; await d.reveal(i); XCTAssertNil(d.shown) }
        var on: [Bool] = []; d.onShown = { on.append($0) }; d.onReveal = { _ in SecretBytes("Zq7Rk2Xw9Lm4") }; await d.reveal(i); d.hide(); XCTAssertEqual(on, [true, false])
        var deleted = 0; d.onDelete = { _ in deleted += 1; return true }; await d.confirm(); XCTAssertEqual(deleted, 0, "never without the question"); d.sure = .one(i); await d.confirm(); XCTAssertEqual(deleted, 1)
    }
    func testAValueIsOnlyDrawnInTheWindowInUse() async {
        let d = SecretDesk(), i = SecretItem(id: UUID(), name: "Vercel password", kind: .password, places: [], added: Date()); var front = false, on: [Bool] = []; d.isActive = { front }; d.onShown = { on.append($0) }; d.onReveal = { _ in SecretBytes("Zq7Rk2Xw9Lm4") }
        await d.reveal(i); XCTAssertNil(d.shown); d.returned(); XCTAssertNil(d.shown); front = true; d.returned(); XCTAssertEqual(d.shown?.id, i.id); d.leave(); XCTAssertNil(d.shown)
        // Closed or locked while it waited: it is gone.
        for end in [{ d.leave(closing: true) }, { d.lock() }] { front = false; await d.reveal(i); end(); front = true; d.returned(); XCTAssertNil(d.shown) }
        front = false; await d.reveal(i); try? await Task.sleep(for: .seconds(3.5)); front = true; d.returned(); XCTAssertNil(d.shown, "it does not wait for long")
    }
    func testMenuAndSign() {
        let s = GlideSettings(), m = MenuBarItem(settings: s); m.rebuild(); XCTAssertFalse(m.menu.items.contains { $0.title == SensitiveCopy.menuOn(.en) }, "not offered without a vault")
        m.onSensitive = {}; m.rebuild(); let l = s.values.language; XCTAssertTrue(m.menu.items.contains { $0.title == SensitiveCopy.menuOn(l) && $0.state == .off })
        m.isSensitive = true; m.rebuild(); XCTAssertTrue(m.menu.items.contains { $0.title == SensitiveCopy.menuOff(l) && $0.state == .on })
        func bits(_ on: Bool) -> Data? { GlideIcon.menuBar(sensitive: on).tiffRepresentation }; XCTAssertNotEqual(bits(true), bits(false), "the sign can be seen")
    }
    func testCopy() {
        for c in SensitiveCopy.allCases { for t in [c.pair.en, c.pair.fr] { XCTAssertFalse(t.isEmpty); XCTAssertFalse(t.contains("\u{2014}") || t.contains("\u{2013}"), t) }; XCTAssertEqual(c.pair.en.contains("%@"), c.pair.fr.contains("%@")) }
    }
    /// Drawn off screen, in both languages and every state. Pictures only when a folder is given.
    func testEveryStateFits() throws {
        let i = [SecretItem(id: UUID(), name: "Vercel password", kind: .password, places: [.host("vercel.com"), .host("app.vercel.com")], added: Date()), SecretItem(id: UUID(), name: "Stripe test key", kind: .key, places: [], added: Date())]
        for l in [Language.en, .fr] {
            let s = GlideSettings(); s.values.language = l
            let states: [(String, (SecretDesk) -> Void)] = [("off", { _ in }), ("empty", { $0.isOn = true }), ("list", { $0.isOn = true; $0.items = i }), ("form", { $0.begin("Vercel password"); $0.note = "Give the exact address of the site, such as vercel.com. It has to use https." }), ("sure", { $0.sure = .all }), ("older", { $0.trouble = .older }), ("unknown", { $0.trouble = .unknown }), ("chip", { $0.trouble = .noEnclave })]
            for (n, f) in states {
                let d = SecretDesk(); f(d); let h = NSHostingView(rootView: SecretView(d: d, settings: s)); XCTAssertEqual(h.fittingSize, CGSize(width: 560, height: 480), n); h.frame = CGRect(x: 0, y: 0, width: 560, height: 480); h.layoutSubtreeIfNeeded()
                guard let dir = ProcessInfo.processInfo.environment["GLIDE_SECRET_SHOTS"] else { continue }
                let r = try XCTUnwrap(h.bitmapImageRepForCachingDisplay(in: h.bounds)); h.cacheDisplay(in: h.bounds, to: r); try r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(n)-\(l.rawValue).png"))
            }
        }
    }
}
