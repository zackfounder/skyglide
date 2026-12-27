import GlideBrain
import GlideKit
import GlideUI
import XCTest
@testable import Glide

/// The page, the index and the words, joined as in the app. Made-up notes in a folder for temporary files.
@MainActor final class KnowingTests: XCTestCase {
    func testPageAddsUsesAndRemoves() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("knowing-\(UUID().uuidString)"), notes = dir.appendingPathComponent("Documents/Notebook"); defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true); try Data("The picnic is at Vellum lake.\nwifi password: Reindeer-4471-Blue".utf8).write(to: notes.appendingPathComponent("Picnic.md"))
        final class On: @unchecked Sendable { var on = false }; let hidden = On()
        let s = GlideSettings(), d = s.knowledge, k = Knowing(settings: s, window: SettingsWindow(settings: s), folder: dir.appendingPathComponent("store"), home: dir.path, isPrivate: { hidden.on }, isBusy: { false })
        var forgot = 0; k.onForgotten = { forgot += 1 }
        d.onAdd([notes]); for _ in 0..<100 where d.sources.first?.state != .ready { try await Task.sleep(for: .milliseconds(50)) }
        guard d.sources.count == 1 else { return XCTFail("not added: \(d.note)") }
        XCTAssertEqual(d.sources.first?.notes, 1); XCTAssertEqual(d.sources.first?.leftOut, 1); XCTAssertTrue(k.knowledge.facts(for: "where is my picnic").contains("Vellum"))
        d.onAdd([dir]); for _ in 0..<40 where d.note.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(d.note.isEmpty, "the whole home folder is refused, with a reason"); XCTAssertEqual(d.sources.count, 1)
        XCTAssertNil(d.onAbout(.email, "nora@example.com", nil)); guard d.about.count == 1 else { return XCTFail("not kept") }; XCTAssertEqual(d.about[0].text, "nora@example.com"); XCTAssertEqual(d.onAbout(.other, "my password is hunter2abc", nil), .secret)
        hidden.on = true; k.privacy(true); XCTAssertTrue(d.isPrivate); XCTAssertEqual(k.knowledge.facts(for: "where is my picnic"), ""); XCTAssertFalse(d.onText("The key is under the mat", "x")); hidden.on = false; k.privacy(false)
        XCTAssertNil(d.onAbout(.email, "", d.about[0].id)); XCTAssertTrue(d.about.isEmpty)
        d.onRemove(d.sources[0].id); k.knowledge.settle(); XCTAssertEqual(k.knowledge.facts(for: "where is my picnic"), ""); XCTAssertEqual(forgot, 1); XCTAssertTrue(FileManager.default.fileExists(atPath: notes.appendingPathComponent("Picnic.md").path))
    }
}
