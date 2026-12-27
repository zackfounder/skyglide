import CoreGraphics
import XCTest
import GlideKit
@testable import GlideSafety

/// A refusal says what happened and what to do instead, in the language of the request.
final class RefusalTests: XCTestCase {
    func testFirstWhatHappenedThenWhatToDo() {
        for (s, title, next) in [("I can’t find that menu. Say it again. Slowly.", "I can’t find that menu", "Say it again. Slowly."), ("Stopped.", "Stopped", ""), ("you said no", "you said no", ""), ("", "", ""),
                                 ("bank.example is blocked. Open it yourself.", "bank.example is blocked", "Open it yourself."), ("Version 2.5 is old. Update it.", "Version 2.5 is old", "Update it."), ("Wait...", "Wait...", ""), ("Yahoo! Mail is blocked. Open it yourself.", "Yahoo! Mail is blocked", "Open it yourself."), ("C’est fini. «\u{202F}Ok\u{202F}» suffit.", "C’est fini", "«\u{202F}Ok\u{202F}» suffit.")] {
            let r = Refusal(s); XCTAssertEqual(r.title, title); XCTAssertEqual(r.next, next)
        }
        let both = Refusal.both("Yes", "Oui"); XCTAssertEqual(Refusal.pick(both, .en), "Yes"); XCTAssertEqual(Refusal.pick(both, .fr), "Oui"); XCTAssertEqual(Refusal.pick("plain", .fr), "plain")
    }

    /// Everything a person can run into, seen through the real gate.
    func testEveryRefusalHelpsInBothLanguages() async {
        let page = snap(Apps.chrome, "Page", [bar("a.example"), b(1, "Password", "AXSecureTextField", web: true), b(2, "Name", "AXTextField", web: true)], text: "x")
        let place = Action.drag(from: CGPoint(x: 1, y: 1), to: CGPoint(x: 9, y: 9), what: "x")
        let all: [(String, Action, Snapshot?, String)] = [
            ("chess", place, page, "play chess"), ("drag", place, page, "move this file"), ("secure press", .press(element: 1), page, "x"), ("secure type", .setText(element: 1, "hello"), page, "x"), ("missing", .press(element: 77), page, "x"),
            ("card", .setText(element: 2, "4242 4242 4242 4242"), page, "x"), ("shortcut", .key("a+b"), page, "x"), ("menu", .menu([]), page, "x"), ("path", .openApp("/bin/sh"), nil, "x"), ("vault", .openApp("1Password"), nil, "x"), ("pane", .openSettings("../x"), nil, "x"),
            ("scheme", .openURL("file:///etc/passwd"), nil, "x"), ("bank", .openURL("https://www.paypal.com/"), nil, "x"), ("bad link", .openURL("https://"), nil, "x"), ("coded link", .openURL("https://a.example/?k=4242424242424242"), nil, "x"),
            ("library", .trash(path: "~/Library"), nil, "x"), ("folder", .newFolder(path: "nowhere"), nil, "x"), ("pattern", .moveFiles(pattern: "../*", from: "~/Desktop", to: "~/Documents"), nil, "x"), ("whole", .trash(path: "~/Documents"), nil, "x")]
        for (n, a, s, t) in all {
            var seen: [String] = []
            for l in Language.allCases {
                let v = await Rig(s).review(a, s, req(t, .typed, l)); guard case .refused(let why) = v else { XCTFail("\(n) \(l): \(v)"); continue }
                let r = Refusal(why); seen.append(why)
                XCTAssertFalse(r.title.isEmpty || r.next.isEmpty, "\(n) \(l): \(why)"); XCTAssertLessThan(r.title.count, 100, "\(n) \(l): \(r.title)"); XCTAssertLessThan(why.count, 220, n)
                XCTAssertFalse(why.contains("\u{1E}") || why.contains("—") || why.contains("Skyglide"), why)
                if l == .fr { XCTAssertNil(why.range(of: "\\b(tu|ton|ta|tes|toi|Dis|Écris)\\b", options: .regularExpression), why) }
            }
            XCTAssertEqual(Set(seen).count, 2, "\(n): each language has its own words")
        }
    }
    func testTheWordsFitTheCase() async {
        let page = snap(Apps.chrome, "Page", [bar("a.example")], text: "x"), place = Action.drag(from: CGPoint(x: 1, y: 1), to: CGPoint(x: 9, y: 9), what: "x")
        let chess = await Rig(page).review(place, page, req("play chess")).refusal ?? "", other = await Rig(page).review(place, page, req("put the file in Invoices")).refusal ?? ""
        XCTAssertTrue(chess.contains("against the computer")); XCTAssertFalse(other.lowercased().contains("chess"), "nobody spoke of chess: \(other)")
        let no = await Rig(Scenes.compose(), answer: { _ in false }).review(.press(element: 4), Scenes.compose()).refusal ?? ""; XCTAssertTrue(no.hasPrefix("You did not say yes"), no)
        let link = "https://a.example/?k=4242424242424242"
        for l in Language.allCases { let w = await Rig().review(.openURL(link), nil, req("x", .typed, l)).refusal ?? ""; XCTAssertTrue(Refusal.isCodedLink(w), w) }
        let bank = await Rig().review(.openURL("https://www.paypal.com/"), nil).refusal ?? ""; XCTAssertFalse(Refusal.isCodedLink(bank))
    }
}
