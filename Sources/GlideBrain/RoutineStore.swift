import Foundation
import GlideKit

/// A saved task. Elements are remembered by what they are, never by their number on one screen.
public struct Routine: Codable, Sendable, Equatable {
    public struct Target: Codable, Sendable, Equatable { public let role: String, label: String, occurrence: Int }
    public struct Step: Codable, Sendable, Equatable { public let app: String?, action: Action, target: Target? }
    public var name: String, request: String
    /// What was done the first time. Empty: written down in Settings, and worked out anew each time from its words.
    public var steps: [Step]
    public let savedAt: Date
    public let id: UUID
    /// Minutes after midnight, every day. Nil means only when asked.
    public var dailyAt: Int?, isOn: Bool
    public init(id: UUID = UUID(), name: String, request: String, steps: [Step] = [], savedAt: Date = Date(), dailyAt: Int? = nil, isOn: Bool = true) {
        self.id = id; self.name = name; self.request = request; self.steps = steps; self.savedAt = savedAt; self.dailyAt = dailyAt; self.isOn = isOn
    }
    enum CodingKeys: String, CodingKey { case id, name, request, steps, savedAt, dailyAt, isOn }
    /// Up to version 9.1 the file had no id and no time.
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(), name: try c.decode(String.self, forKey: .name), request: try c.decode(String.self, forKey: .request), steps: try c.decode([Step].self, forKey: .steps),
                  savedAt: try c.decode(Date.self, forKey: .savedAt), dailyAt: try c.decodeIfPresent(Int.self, forKey: .dailyAt), isOn: try c.decodeIfPresent(Bool.self, forKey: .isOn) ?? true)
    }
}

extension Routine.Step {
    init(_ a: Action, app: AppRef?, snapshot: Snapshot?) {
        var t: Routine.Target?
        if let id = a.element, let s = snapshot, let e = s.elements.first(where: { $0.id == id }) {
            let same = s.elements.filter { $0.role == e.role && $0.label == e.label }
            t = .init(role: e.role, label: e.label, occurrence: same.firstIndex { $0.id == id } ?? 0)
        }
        self.init(app: app?.name, action: t == nil ? a : a.with(element: 0), target: t)
    }
    /// The same action on today's screen, or nil when the item is not there or cannot be told apart.
    func resolve(in s: Snapshot?) -> Action? {
        guard let t = target else { return action.element == nil ? action : nil }
        guard let s else { return nil }
        func norm(_ x: String) -> String { x.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespaces) }
        var same = s.elements.filter { $0.role == t.role && $0.label == t.label }
        if same.isEmpty { same = s.elements.filter { $0.role == t.role && norm($0.label) == norm(t.label) } }
        guard t.occurrence < same.count else { return nil }
        return action.with(element: same[t.occurrence].id)
    }
}

/// The one list of routines: those kept by voice and those written in Settings.
public final class RoutineStore: @unchecked Sendable {
    private let file: URL, lock = NSLock()
    private var all: [Routine] = [], isOld = false
    /// After every change, with the lock free.
    public var onChange: (@Sendable () -> Void)?
    public static var defaultFile: URL {
        Edition.current.data.appendingPathComponent("routines.json")
    }
    /// The file as the last version with two lists left it. Made once, never changed.
    public static func copy(of file: URL) -> URL { file.appendingPathExtension("before-one-list") }
    public static func keepCopy(of file: URL) throws {
        let fm = FileManager.default, to = copy(of: file)
        guard fm.fileExists(atPath: file.path), !fm.fileExists(atPath: to.path) else { return }
        try fm.copyItem(at: file, to: to); try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: to.path)
    }
    private struct One: Decodable { let r: Routine?, hasID: Bool; init(from d: Decoder) { r = try? Routine(from: d); hasID = (try? d.container(keyedBy: Routine.CodingKeys.self).contains(.id)) ?? false } }
    public init(file: URL = RoutineStore.defaultFile) {
        self.file = file
        if let d = try? Data(contentsOf: file) {
            let aside = file.appendingPathExtension("damaged-\(Int(Date().timeIntervalSince1970))")
            if let r = try? JSONDecoder().decode([One].self, from: d) {
                all = r.compactMap(\.r); isOld = r.contains { !$0.hasID }
                if all.count < r.count { try? FileManager.default.copyItem(at: file, to: aside) }      // the ones that can be read are still there
            } else { try? FileManager.default.moveItem(at: file, to: aside) } // never overwrite what we cannot read
        }
    }
    public var routines: [Routine] { lock.withLock { all } }
    static func key(_ n: String) -> String {
        n.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: CharacterSet(charactersIn: " .!?\"'\u{201C}\u{201D}«»\n\t"))
    }
    /// "Run the report" also means a routine called "The report".
    private static func bare(_ n: String) -> String { key(n).replacingOccurrences(of: "^(the|my|le|la|les|mon|ma|mes) (?=.)", with: "", options: .regularExpression) }
    public func named(_ n: String) -> Routine? { let k = Self.key(n), b = Self.bare(n), r = routines; return r.first { Self.key($0.name) == k } ?? r.first { Self.bare($0.name) == b } }
    /// Replaces a routine that was kept from a task under the same name, and leaves its time as it was. One whose words were written in Settings stays, and this one gets a number.
    @discardableResult public func save(_ r: Routine) throws -> Routine {
        var out = r
        try change { l in
            if let i = l.firstIndex(where: { Self.key($0.name) == Self.key(r.name) }), !l[i].steps.isEmpty { out = Routine(id: l[i].id, name: r.name, request: r.request, steps: r.steps, savedAt: r.savedAt, dailyAt: l[i].dailyAt, isOn: l[i].isOn); l[i] = out }
            else { out.name = Self.free(r.name, l); l.append(out) }
        }
        return out
    }
    public func delete(_ n: String) throws { try change { $0.removeAll { Self.key($0.name) == Self.key(n) } } }
    /// Those of the old list in Settings. Every one is kept, also when its name is taken. Safe to repeat.
    public func moveIn(_ others: [Routine]) throws {
        guard others.contains(where: { o in !routines.contains { $0.id == o.id } }) else { return }
        try change { l in for var o in others where !l.contains(where: { $0.id == o.id }) { o.name = Self.free(o.name, l); l.append(o) } }
    }
    /// Any other change. A name that is new and taken gets a number, so "run NAME" always means one routine.
    public func edit(_ f: (inout [Routine]) -> Void) throws {
        try change { l in
            let was = l; f(&l)
            for i in l.indices where was.first(where: { $0.id == l[i].id })?.name != l[i].name { let n = l[i].name; l[i].name = Self.free(n, l.enumerated().filter { $0.offset != i }.map(\.element)) }
        }
    }
    private static func free(_ n: String, _ l: [Routine]) -> String {
        let taken = Set(l.map { key($0.name) }); if !taken.contains(key(n)) { return n }
        return (2...).lazy.map { "\(n) \($0)" }.first { !taken.contains(key($0)) }!
    }

    private func change(_ f: (inout [Routine]) -> Void) throws {
        let changed = try lock.withLock { () -> Bool in
            var next = all; f(&next); guard next != all else { return false }
            let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if isOld { try Self.keepCopy(of: file); isOld = false }
            try e.encode(next).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)   // steps can hold typed text
            all = next; return true
        }
        if changed { onChange?() }
    }
}

/// "Save this as Monday report", "run Monday report", in English and French. Exact names only.
enum RoutineCommand: Equatable {
    case save(String), run(String)
    private static let saveRx = try! NSRegularExpression(pattern: "^(?:save|remember|enregistre|sauvegarde|retiens) (?:this|that|it|ça|cela|ceci)(?: task| routine)? (?:as|sous le nom de|sous le nom|sous|comme)\\s+(.{1,60})$", options: .caseInsensitive)
    private static let runRx = try! NSRegularExpression(pattern: "^(?:run|play|replay|do|start|lance|rejoue|joue)\\s+(?:the |my |la |ma )?(?:routine )?(.{1,60})$", options: .caseInsensitive)
    static func parse(_ s: String) -> RoutineCommand? {
        let t = s.trimmingCharacters(in: CharacterSet(charactersIn: " .!\n"))
        func group(_ r: NSRegularExpression) -> String? {
            r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)).flatMap { Range($0.range(at: 1), in: t) }.map { t[$0].trimmingCharacters(in: CharacterSet(charactersIn: " \"\u{201C}\u{201D}«»")) }
        }
        if let n = group(saveRx) { return .save(n) }
        return group(runRx).map { .run($0) }
    }
}
