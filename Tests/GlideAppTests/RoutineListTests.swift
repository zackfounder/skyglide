import XCTest
@testable import Glide
@testable import GlideBrain
import GlideKit
@testable import GlideUI

/// The list in Settings and the one that voice uses are the same one.
@MainActor final class RoutineListTests: XCTestCase {
    private var dir: URL!
    override func setUp() async throws { dir = FileManager.default.temporaryDirectory.appendingPathComponent("glide-lists-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: dir) }

    func testWhatWasInSettingsMovesOverOnce() throws {
        var v = GlideSettings.Values(); v.routines = [.init(name: "Tidy", request: "Tidy my downloads", dailyAt: 540, isOn: false)]; v.setupDone = true
        let file = dir.appendingPathComponent("settings.json"), before = try JSONEncoder().encode(v); try before.write(to: file)
        let store = RoutineStore(file: dir.appendingPathComponent("routines.json")), s = GlideSettings(v), list = RoutineList(store, settings: s, file: file); list.start()
        let r = try XCTUnwrap(store.named("Tidy")); XCTAssertEqual(r.id, v.routines[0].id, "the day it last ran is kept under this"); XCTAssertEqual(r.dailyAt, 540); XCTAssertFalse(r.isOn)
        XCTAssertEqual(try Data(contentsOf: RoutineStore.copy(of: file)), before)
        // The settings file holds none from now on, so one deleted later does not come back.
        let kept = try JSONDecoder().decode(GlideSettings.Values.self, from: list.saved(s.values)); XCTAssertTrue(kept.routines.isEmpty); XCTAssertTrue(kept.setupDone)
        XCTAssertEqual(s.values.routines.map(\.name), ["Tidy"])
    }
    func testNothingLeavesTheSettingsFileWhenTheMoveFails() throws {
        var v = GlideSettings.Values(); v.routines = [.init(name: "Tidy", request: "x")]
        let blocked = dir.appendingPathComponent("a file"); try Data("x".utf8).write(to: blocked)
        let s = GlideSettings(v), list = RoutineList(RoutineStore(file: blocked.appendingPathComponent("routines.json")), settings: s, file: dir.appendingPathComponent("settings.json")); list.start()
        XCTAssertEqual(try JSONDecoder().decode(GlideSettings.Values.self, from: list.saved(s.values)).routines.map(\.name), ["Tidy"]); XCTAssertEqual(s.values.routines.map(\.name), ["Tidy"])
    }
    func testBothWays() async throws {
        let store = RoutineStore(file: dir.appendingPathComponent("routines.json")), s = GlideSettings(), list = RoutineList(store, settings: s, file: dir.appendingPathComponent("settings.json")); list.start()
        s.onChange = { list.changed($0.routines) }
        try store.save(GlideBrain.Routine(name: "Notes", request: "Open my notes", steps: [GlideBrain.Routine.Step(app: nil, action: .openApp("Notes"), target: nil)])); try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(s.values.routines.map(\.name), ["Notes"]); XCTAssertEqual(s.values.routines[0].steps, 1)
        // A time and a new name leave its steps alone. Other words do not fit the old steps any more.
        s.values.routines[0].dailyAt = 480; s.values.routines[0].name = "My notes"; XCTAssertEqual(store.named("My notes")?.dailyAt, 480); XCTAssertEqual(store.named("My notes")?.steps.count, 1)
        s.values.routines[0].request = "Open Safari"; XCTAssertEqual(store.named("My notes")?.steps.count, 0); try await Task.sleep(for: .milliseconds(100)); XCTAssertEqual(s.values.routines[0].steps, 0)
        // One that voice has just added is not lost when Settings still shows the list from before.
        try store.save(GlideBrain.Routine(name: "Late", request: "x", steps: [])); s.values.routines.append(.init(name: "Mine", request: "y")); XCTAssertEqual(Set(store.routines.map(\.name)), ["My notes", "Late", "Mine"])
        try await Task.sleep(for: .milliseconds(100)); s.values.routines.removeAll { $0.name == "Mine" }; XCTAssertNil(store.named("Mine")); XCTAssertNotNil(store.named("Late"))
        // The same name twice: the new one gets a number, so "run NAME" always means one.
        s.values.routines.append(.init(name: "late", request: "z")); try await Task.sleep(for: .milliseconds(100)); XCTAssertEqual(s.values.routines.map(\.name), ["My notes", "Late", "late 2"])
    }
    /// The disk is full or the file is locked: the change stays in Settings, goes along in the settings file, and moves over later.
    func testAChangeThatCannotBeWrittenIsNotLost() async throws {
        let sub = dir.appendingPathComponent("data"), store = RoutineStore(file: sub.appendingPathComponent("routines.json")), s = GlideSettings(), file = dir.appendingPathComponent("settings.json"), list = RoutineList(store, settings: s, file: file); list.start()
        var told = 0; list.onTrouble = { told += 1 }
        s.onChange = { list.changed($0.routines) }; s.values.routines.append(.init(name: "Tidy", request: "x")); XCTAssertNotNil(store.named("Tidy"))
        let fm = FileManager.default; try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: sub.path); defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: sub.path) }
        s.values.routines.append(.init(name: "Mine", request: "y", dailyAt: 540)); try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(store.named("Mine")); XCTAssertEqual(s.values.routines.map(\.name), ["Tidy", "Mine"])
        let d = try list.saved(s.values); XCTAssertEqual(try JSONDecoder().decode(GlideSettings.Values.self, from: d).routines.map(\.name), ["Tidy", "Mine"]); XCTAssertEqual(told, 1)
        s.values.routines[0].dailyAt = 600; XCTAssertEqual(told, 2, "each change that is not written is told"); let late = try list.saved(s.values)
        // The Mac restarts, and the file can be written again.
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: sub.path); try late.write(to: file)
        let s2 = GlideSettings(try JSONDecoder().decode(GlideSettings.Values.self, from: late)), store2 = RoutineStore(file: sub.appendingPathComponent("routines.json")), again = RoutineList(store2, settings: s2, file: file); again.start()
        XCTAssertEqual(store2.routines.map(\.name), ["Tidy", "Mine"]); XCTAssertEqual(store2.named("Tidy")?.dailyAt, 600); XCTAssertEqual(store2.named("Mine")?.dailyAt, 540)
        // Or it can be again while Skyglide runs: the next change takes along what waited.
        s.values.routines[1].isOn = false; XCTAssertEqual(store.named("Mine")?.isOn, false); XCTAssertEqual(store.named("Tidy")?.dailyAt, 600); XCTAssertTrue(try JSONDecoder().decode(GlideSettings.Values.self, from: list.saved(s.values)).routines.isEmpty)
    }
}
