import XCTest
@testable import Glide
import GlideBrain
import GlideSafety

/// What the app really hands to a long task, from a made-up home folder.
final class FolderReaderTests: XCTestCase {
    func testMoneyPapersSecretsAndABlockedFinder() async throws {
        let home = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().appendingPathComponent("gl-home-\(UUID().uuidString)"), d = home.appendingPathComponent("Documents"); defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        for (n, t) in ["a.txt": "Bill A 41.20", "Bank.txt": "Paid to GB82 WEST 1234 5698 7654 32, 41.20", "b.txt": "password: hunter2xyz"] { try Data(t.utf8).write(to: d.appendingPathComponent(n)) }
        func reader(_ blocked: Bool) -> FolderReader { FolderReader(policy: ReadPolicy(files: FilePolicy(home: home)), secret: { SafeParts.holdsSecret($0) }, blocked: { blocked }) }
        let all = await reader(false).read("~/Documents/*.txt", limit: 60, asked: "Check the bills against the bank list"); XCTAssertEqual(all.filter { $0.kind == .text }.map(\.words), ["Bill A 41.20"])
        XCTAssertTrue(all.contains { $0.path.hasSuffix("Bank.txt") && $0.kind == .unread && $0.words.contains("left out") })
        let one = await reader(false).read("~/Documents/Bank.txt", limit: 60, asked: "Check the bills against the bank list"); XCTAssertEqual(one.first?.kind, .text); XCTAssertFalse(one.first?.words.contains("WEST") ?? true)
        let not = await reader(false).read("~/Documents/Bank.txt", limit: 60, asked: "Sort my papers"); XCTAssertEqual(not.first?.kind, .unread)
        let shut = await reader(true).read("~/Documents/a.txt", limit: 60, asked: "Sort my papers"); XCTAssertEqual(shut.map(\.kind), [.unread])
    }
}
