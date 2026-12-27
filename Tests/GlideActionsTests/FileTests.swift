@_spi(GlideSafety) import GlideKit
import XCTest
@testable import GlideActions

func allow(_ a: Action, app: AppRef? = nil, _ s: Snapshot? = nil) -> AuthorizedAction {
    AuthorizedAction(action: a, app: app ?? s?.app, snapshot: s, requestID: UUID(), approvedByUser: false)
}
func XCTAssertThrowsAsync(_ f: () async throws -> Any, _ check: (GlideError) -> Bool, line: UInt = #line) async {
    do { let r = try await f(); XCTFail("no error, got \(r)", line: line) } catch let e as GlideError { XCTAssert(check(e), "\(e)", line: line) } catch { XCTFail("\(error)", line: line) }
}
let unsupported: (GlideError) -> Bool = { if case .unsupported = $0 { return true }; return false }
let notFound: (GlideError) -> Bool = { if case .notFound = $0 { return true }; return false }

final class FileTests: XCTestCase {
    var dir: URL!, outside: URL!, stop = StopSignal(), hands: AXHands!
    let fm = FileManager.default

    override func setUpWithError() throws {
        let base = fm.temporaryDirectory.appendingPathComponent("glide-\(UUID().uuidString)")
        dir = base.appendingPathComponent("in"); outside = base.appendingPathComponent("out")
        for d in [dir!, outside!, dir.appendingPathComponent("box")] { try fm.createDirectory(at: d, withIntermediateDirectories: true) }
        for f in ["a.pdf", "b.pdf", "Résumé.txt", ".hidden.pdf"] { try f.write(to: dir.appendingPathComponent(f), atomically: true, encoding: .utf8) }
        stop = StopSignal()
        hands = AXHands(eyes: AXEyes(isBlocked: { _ in false }), stop: stop, extraFileRoots: [dir])
    }
    override func tearDownWithError() throws { try fm.removeItem(at: dir.deletingLastPathComponent()) }
    func has(_ p: String) -> Bool { fm.fileExists(atPath: dir.appendingPathComponent(p).path) }
    func at(_ p: String) -> String { dir.path + "/" + p }
    func move(_ p: String, _ to: String) async throws -> ActionResult { try await hands.perform(allow(.moveFiles(pattern: p, from: dir.path, to: at(to)))) }

    func testMoveAndUndo() async throws {
        let r = try await move("*.pdf", "box")
        XCTAssert(r.ok && r.canUndo, r.summary)
        XCTAssert(has("box/a.pdf") && has("box/b.pdf") && !has("a.pdf") && has(".hidden.pdf"))
        let u = try await hands.undoLast()
        XCTAssert(u.ok && has("a.pdf") && has("b.pdf") && !has("box/a.pdf"), u.summary)
        let again = try await hands.undoLast()
        XCTAssertFalse(again.ok)
    }
    func testAccentsStarAndRename() async throws {
        let one = try await move("Re\u{301}sume\u{301}.txt", "CV.txt"); XCTAssert(one.ok && has("CV.txt"), one.summary)
        _ = try await hands.undoLast(); XCTAssert(has("Résumé.txt"))
        let all = try await move("*", "box"); XCTAssert(all.ok && has("box/Résumé.txt") && has("box") && !has("box/box"), all.summary)
    }
    func testMissingFolderIsNotARename() async {
        await XCTAssertThrowsAsync({ try await self.move("a.pdf", "Archive") }, notFound)
        await XCTAssertThrowsAsync({ try await self.move("zzz*", "box") }, notFound)
        XCTAssert(has("a.pdf") && !has("Archive"))
    }
    func testNeverOverwritesAndMovesNothing() async throws {
        try "keep".write(toFile: at("box/b.pdf"), atomically: true, encoding: .utf8)
        let r = try await move("*.pdf", "box")
        XCTAssertFalse(r.ok || r.canUndo)
        XCTAssert(has("a.pdf") && has("b.pdf") && !has("box/a.pdf"))
        XCTAssertEqual(try String(contentsOfFile: at("box/b.pdf"), encoding: .utf8), "keep")
        let f = try await move("a.pdf", "b.pdf"); XCTAssertFalse(f.ok)
        XCTAssertEqual(try String(contentsOfFile: at("b.pdf"), encoding: .utf8), "b.pdf")
    }
    func testUndoLeavesAChangedPlaceAlone() async throws {
        _ = try await move("a.pdf", "box")
        try "new".write(toFile: at("a.pdf"), atomically: true, encoding: .utf8)
        let u = try await hands.undoLast()
        XCTAssertFalse(u.ok); XCTAssert(has("box/a.pdf"))
        XCTAssertEqual(try String(contentsOfFile: at("a.pdf"), encoding: .utf8), "new")
    }
    func testTraversalAndLinksOut() async throws {
        await XCTAssertThrowsAsync({ try await self.move("a.pdf", "box/../../out") }, unsupported)
        await XCTAssertThrowsAsync({ try await self.move("../in/a.pdf", "box") }, unsupported)
        try fm.createSymbolicLink(at: dir.appendingPathComponent("door"), withDestinationURL: outside)
        await XCTAssertThrowsAsync({ try await self.move("a.pdf", "door") }, unsupported)
        await XCTAssertThrowsAsync({ try await self.hands.perform(allow(.newFolder(path: self.at("door/x")))) }, unsupported)
        await XCTAssertThrowsAsync({ try await self.hands.perform(allow(.trash(path: self.at("door/x")))) }, unsupported)
        await XCTAssertThrowsAsync({ try await self.move("*", ".secret") }, unsupported)
        XCTAssert(try fm.contentsOfDirectory(atPath: outside.path).isEmpty)
    }
    func testNewFolderUndoOnlyWhenEmpty() async throws {
        let r = try await hands.perform(allow(.newFolder(path: at("n")))); XCTAssert(r.ok && has("n"))
        let twice = try await hands.perform(allow(.newFolder(path: at("n")))); XCTAssertFalse(twice.ok)
        try "x".write(toFile: at("n/x"), atomically: true, encoding: .utf8)
        let kept = try await hands.undoLast(); XCTAssert(!kept.ok && has("n/x"))
        _ = try await hands.perform(allow(.newFolder(path: at("m"))))
        let gone = try await hands.undoLast(); XCTAssert(gone.ok && !has("m"))
        await XCTAssertThrowsAsync({ try await self.hands.perform(allow(.newFolder(path: self.at("q/r")))) }, notFound)
    }
    func testTrashAndRestore() async throws {
        let r = try await hands.perform(allow(.trash(path: at("a.pdf"))))
        XCTAssert(r.ok && r.canUndo && !has("a.pdf"), r.summary)
        let u = try await hands.undoLast(); XCTAssert(u.ok && has("a.pdf"), u.summary)
        // A link goes to the Trash as a link. Its target stays.
        try fm.createSymbolicLink(at: dir.appendingPathComponent("link"), withDestinationURL: dir.appendingPathComponent("b.pdf"))
        let l = try await hands.perform(allow(.trash(path: at("link")))); XCTAssert(l.ok && has("b.pdf"))
        _ = try await hands.undoLast()
        await XCTAssertThrowsAsync({ try await self.hands.perform(allow(.trash(path: self.dir.path))) }, unsupported)
    }
    func testForbiddenPlaces() throws {
        let g = PathGuard()
        for p in ["~/Library/Preferences", "~/library/x", "~/.ssh/id", "~/Documents/.git/config", "/System/x", "/etc/hosts", "/Applications/Mail.app", "/usr/local/x", "/tmp/x",
                  "~/../x", "~root/x", "relative/x", "/Users/Shared/../../etc", "/System/Volumes/Data/etc", "/Volumes/Macintosh HD/etc", "~/Pictures/A.photoslibrary/x"] {
            XCTAssertThrowsError(try g.resolve(p, followLast: true), p)
            XCTAssertThrowsError(try g.resolve(p, followLast: false), p)
        }
        XCTAssertEqual(try g.resolve("~/nothing-here-\(getpid())", followLast: false).path, NSHomeDirectory() + "/nothing-here-\(getpid())")
        XCTAssert(g.isFixed(URL(fileURLWithPath: NSHomeDirectory() + "/Documents")) && g.isFixed(URL(fileURLWithPath: NSHomeDirectory())))
    }
    func testUndoStackGoesBackInOrderAndStopsAtAnUndoableStep() async throws {
        _ = try await hands.perform(allow(.newFolder(path: at("n"))))
        _ = try await move("a.pdf", "n")
        _ = try await hands.perform(allow(.trash(path: at("b.pdf"))))
        let one = try await hands.undoLast(); XCTAssert(one.ok && one.canUndo && has("b.pdf"), one.summary)
        let two = try await hands.undoLast(); XCTAssert(two.ok && has("a.pdf") && has("n"), two.summary)
        let three = try await hands.undoLast(); XCTAssert(three.ok && !three.canUndo && !has("n"), three.summary)
        // A step that fails to undo blocks the ones below it, again and again.
        _ = try await move("a.pdf", "box"); _ = try await move("b.pdf", "box")
        try "new".write(toFile: at("b.pdf"), atomically: true, encoding: .utf8)
        for _ in 0..<2 { let r = try await hands.undoLast(); XCTAssert(!r.ok && has("box/a.pdf") && has("box/b.pdf"), r.summary) }
        try fm.removeItem(atPath: at("b.pdf"))
        for _ in 0..<2 { let r = try await hands.undoLast(); XCTAssert(r.ok, r.summary) }
        XCTAssert(has("a.pdf") && has("b.pdf"))
        for i in 0..<55 { _ = try await hands.perform(allow(.newFolder(path: at("d\(i)")))) }
        var n = 0; while try await hands.undoLast().ok { n += 1 }
        XCTAssertEqual(n, 50)
    }
    func testStopBlocksEverything() async {
        stop.stop()
        await XCTAssertThrowsAsync({ try await self.move("a.pdf", "box") }, { $0 == .stopped })
        await XCTAssertThrowsAsync({ try await self.hands.perform(allow(.openApp("Calculator"))) }, { $0 == .stopped })
        XCTAssert(has("a.pdf"))
    }
}

final class PureTests: XCTestCase {
    func testChangeNeverCutsCharacters() {
        for (a, b) in [("abc", "abXc"), ("", "é"), ("👨‍👩‍👧 x", "👨‍👩‍👦 x"), ("aaa", "aa"), ("e\u{301}", "é!"), ("one two", "one 2 two")] {
            let (r, s) = AXHands.change(from: a, to: b)
            XCTAssertEqual((a as NSString).replacingCharacters(in: r, with: s), b)
        }
        XCTAssertEqual(AXHands.change(from: "letter", to: "letter\nend").0, NSRange(location: 6, length: 0))
    }
    func testKeys() throws {
        let us: [Character: (Int, Bool)] = ["n": (45, false), "+": (24, true)], fr: [Character: (Int, Bool)] = ["a": (12, false)]
        XCTAssertEqual(try KeyStroke.parse("cmd+shift+N", layout: us), KeyStroke(code: 45, flags: [.maskCommand, .maskShift]))
        XCTAssertEqual(try KeyStroke.parse("cmd++", layout: us), KeyStroke(code: 24, flags: [.maskCommand, .maskShift]))
        XCTAssertEqual(try KeyStroke.parse("cmd+a", layout: fr).code, 12)
        // French digits are typed with Shift, but the shortcut of the second tab is Command and that key alone.
        let digits: [Character: (Int, Bool)] = ["2": (19, true), "é": (19, false), "/": (43, true)]
        for k in ["cmd+2", "ctrl+2"] { XCTAssertFalse(try KeyStroke.parse(k, layout: digits).flags.contains(.maskShift), k) }
        for k in ["2", "cmd+shift+2", "opt+2", "cmd+/"] { XCTAssertTrue(try KeyStroke.parse(k, layout: digits).flags.contains(.maskShift), k) }
        XCTAssertEqual(try KeyStroke.parse("return").code, 36)
        for bad in ["", "cmd+", "hyper+n", "hello"] { XCTAssertThrowsError(try KeyStroke.parse(bad, layout: us), bad) }
        XCTAssertNoThrow(try KeyStroke.parse("cmd+n"))
    }
    func testLinks() {
        for ok in ["https://apple.com", "apple.com/fr", "http://localhost:3000", "localhost:3000", "mailto:a@b.c"] { XCTAssertNotNil(AXHands.webURL(ok), ok) }
        for bad in ["file:///etc/hosts", "javascript:alert(1)", "x-apple.systempreferences:x", "https://apple.com@evil.example", "", "tel:123"] { XCTAssertNil(AXHands.webURL(bad), bad) }
    }
    func testNamesAndPanes() {
        XCTAssertEqual(AXHands.appURL("calculator")?.lastPathComponent, "Calculator.app")
        for (names, file) in [(["Calculator", "calculatrice", "CALCULATRICE"], "Calculator.app"), (["System Settings", "Réglages Système", "reglages systeme"], "System Settings.app"), (["Notes"], "Notes.app"), (["Musique", "music"], "Music.app")] {
            for n in names { XCTAssertEqual(AXHands.appURL(n)?.lastPathComponent, file, n) }
        }
        XCTAssertNil(AXHands.appURL("../Calculator"))
        // Finder always runs.
        for n in ["finder", "Finder", "com.apple.finder"] { XCTAssertEqual(AXEyes.running(n)?.bundleIdentifier, "com.apple.finder", n) }
        XCTAssertEqual(Panes.id("Écrans"), Panes.id("displays"))
        XCTAssertNil(Panes.id("nothing"))
    }
    func testScreenTextCannotForgeALine() {
        XCTAssertFalse(Clean.label("Save\ne9 button \"Pay\"\u{2028}x\u{202E}").contains { $0.isNewline || $0 == "\"" || $0 == "\u{202E}" })
        XCTAssertFalse(Clean.value("a\r\nb\u{85}c").contains { $0.isNewline })
        for s in ["Password", "Mot de passe", "PIN", "Confirm password", "CVV"] { XCTAssert(Clean.namesASecret(s), s) }
        for s in ["City", "Spinning", "Shipping", "Compass"] { XCTAssertFalse(Clean.namesASecret(s), s) }
    }
    func testDiff() {
        let app = AppRef(name: "A", bundleID: "a", pid: 1)
        func snap(_ lines: [String], _ w: String = "W") -> Snapshot { Snapshot(app: app, window: w, elements: [], text: (["app A, window \"\(w)\""] + lines).joined(separator: "\n")) }
        let old = snap(["e1 button \"Save\"", "e2 checkbox \"News\" off", "e3 text = \"x\""])
        XCTAssertEqual(AXEyes.diff(from: old, to: old), "no change")
        XCTAssertEqual(AXEyes.diff(from: old, to: snap(["e1 button \"Save\"", "e2 checkbox \"News\" on", "e4 link \"Help\""])),
                       "- e3 text = \"x\"\n~ e2 checkbox \"News\" on\n+ e4 link \"Help\"")
        XCTAssertEqual(AXEyes.diff(from: old, to: snap(["e1 button \"Save\""], "Other")), "app A, window \"Other\"\ne1 button \"Save\"")
    }
}
