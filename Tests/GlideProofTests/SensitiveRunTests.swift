import XCTest
import GlideKit
import GlideActions
@testable import GlideBrain
@testable import GlideProof
@testable import GlideSafety

/// GLIDE_SENSITIVE=1. Nothing here opens a window or asks a model.
final class SensitiveRunTests: XCTestCase {
    private var place: GlideProof.Place { let d = FileManager.default.temporaryDirectory; return GlideProof.Place(folder: d, own: d, page: nil, store: nil) }
    func testOffByDefault() throws { XCTAssertFalse(SensitiveRun.isWanted); let s = try Skyglide(sensitive: false).build(place, StopSignal(), web: true); XCTAssertNil(s.keeper); XCTAssertNil(s.agent.secrets); XCTAssertNil(s.gate.clips) }
    /// The same parts as in the app, turned on the same way, with nothing saved in them.
    func testTheModeIsTheRealOne() async throws {
        let stop = StopSignal(), s = try Skyglide(sensitive: true, locked: { false }).build(place, stop, web: true), k = try XCTUnwrap(s.keeper); XCTAssertTrue(s.agent.secrets === k); XCTAssertNotNil(s.gate.clips)
        let ask = Request(text: "Enter the username \"keli\" and the password \"3hI\" into the text fields and press login.", origin: .typed, language: .en)
        // Off, the value is dropped like anywhere else.
        let off = k.receive(ask, question: ""); XCTAssertEqual(k.given(off), .refused(SecretKeeper.off(.en))); k.over([ask.id])
        let on = await k.turnOn(language: .en); XCTAssertEqual(on, .on)
        let r = k.receive(ask, question: ""); XCTAssertEqual(k.given(r), .ready); XCTAssertEqual(r.text, "Enter the username \"keli\" and the password \"[hidden]\" into the text fields and press login."); XCTAssertTrue(s.gate.shield.holds("3hI"))
        stop.stop(); XCTAssertEqual(k.given(r), .none); XCTAssertFalse(s.gate.shield.holds("3hI"))
    }
    /// The page app gets a whole signature, which is what Skyglide asks of every app.
    func testThePageIsSigned() throws {
        let app = FileManager.default.temporaryDirectory.appendingPathComponent("glide-\(UUID().uuidString)/Page.app"), bin = app.appendingPathComponent("Contents/MacOS/Page"); defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: bin.deletingLastPathComponent(), withIntermediateDirectories: true); try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: bin)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": Skyglide.page, "CFBundleExecutable": "Page"], format: .xml, options: 0).write(to: app.appendingPathComponent("Contents/Info.plist"))
        try SensitiveRun.sign(app); let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/codesign"); p.arguments = ["--verify", "--strict", app.path]; p.standardError = FileHandle.nullDevice; try p.run(); p.waitUntilExit(); XCTAssertEqual(p.terminationStatus, 0)
    }
    func testTheReportSaysSo() throws {
        XCTAssertTrue(SensitiveRun.note.contains("Sensitive mode was on")); XCTAssertTrue(SensitiveRun.note.contains("instead of by Touch ID"))
        var w = WebReport(build: "b", mac: "m", system: "s", models: [], date: Date(), seed: 1); w.sensitive = true; w.note += SensitiveRun.note
        let e = JSONEncoder(), d = JSONDecoder(), back = try d.decode(WebReport.self, from: e.encode(w)); XCTAssertEqual(back.sensitive, true); XCTAssertTrue(back.note.contains("GLIDE_SENSITIVE=1"))
        // A file from before still opens, and says nothing.
        var o = try JSONSerialization.jsonObject(with: e.encode(w)) as! [String: Any]; o["sensitive"] = nil; XCTAssertNil(try d.decode(WebReport.self, from: JSONSerialization.data(withJSONObject: o)).sensitive)
    }
}
