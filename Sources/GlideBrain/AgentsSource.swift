import Foundation
import GlideKit
import SQLite3

/// What the user's own AI agents did, and what waits for the user. Everything in here is counted or already filtered.
struct AgentsReport: Sendable, Equatable {
    struct Member: Sendable, Equatable { var name: String, worked = 0, failed = 0, partial = 0, did: String? = nil, broke: [String] = [] }
    struct Due: Sendable, Equatable { let title: String?, day: Date }
    enum Kind: Int, Sendable, CaseIterable { case email, post, deploy, other }
    var members: [Member] = [], waiting: [Kind: Int] = [:], titles: [String] = [], moves: [String] = [], people = 0, due: [Due] = []
    var approvals: Int { waiting.values.reduce(0, +) }
    var worked: Int { members.reduce(0) { $0 + $1.worked } }
    var failed: Int { members.reduce(0) { $0 + $1.failed } }
}

/// Reads the Agents OS database on this Mac. Strictly read only: the file is opened so, and SQLite itself refuses anything but a SELECT.
final class AgentsSource: Sendable {
    static var home: URL { URL(fileURLWithPath: NSHomeDirectory() + "/agentic_os/data/os.db") }
    private let file: URL
    init(file: URL = home) { self.file = file }
    /// Only the maker's own copy, and only when the file is there.
    static func ifPresent(file: URL = home, edition: Edition = .current) -> AgentsSource? {
        !edition.isPublic && FileManager.default.fileExists(atPath: file.path) ? AgentsSource(file: file) : nil
    }

    /// Nil when it cannot be read just now.
    func report(now: Date = Date(), calendar: Calendar = .current) -> AgentsReport? {
        guard let db = ReadOnlyDatabase(file) else { return nil }
        let utc = ISO8601DateFormatter(); utc.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let day = DateFormatter(); day.calendar = Calendar(identifier: .gregorian); day.locale = Locale(identifier: "en_US_POSIX"); day.timeZone = calendar.timeZone; day.dateFormat = "yyyy-MM-dd"
        let today = calendar.startOfDay(for: now), evening = Self.evening(before: now, calendar)
        // The last 6,000 runs are far more than a night, and the table has no index on the time. Everything is asked first. A part that did not come back must not look like "nothing waits", nor let a name through, so then there is no report.
        guard let runs = db.rows("SELECT member, job, status, summary FROM runs WHERE id > (SELECT max(id) FROM runs) - 6000 AND started_at >= ? AND started_at <= ? AND status IN ('ok','partial','failed') ORDER BY started_at, id", [utc.string(from: evening), utc.string(from: now)]),
              let approvals = db.rows("SELECT kind, title FROM approvals WHERE status = 'pending' ORDER BY id DESC"),
              let due = db.rows("SELECT title, due FROM deadlines WHERE done = 0 AND due >= ? AND due <= ? ORDER BY due", [day.string(from: today), day.string(from: calendar.date(byAdding: .day, value: 14, to: today)!) + "~"]),
              let moves = db.rows("SELECT action_kind, title FROM your_move WHERE day = ? AND done = 0 ORDER BY rank", [day.string(from: now)]),
              let names = Self.people(db) else { return nil }
        var r = AgentsReport(); r.members = Self.members(runs, names)
        for a in approvals {
            let k = Self.kind(a[0] ?? ""); r.waiting[k, default: 0] += 1
            // An email or a message is about somebody, so only its number is told.
            if k == .post || k == .deploy, r.titles.isEmpty, let t = Discreet.line(a[1] ?? "", max: 70, names: names) { r.titles.append(t) }
        }
        r.due = due.compactMap { d in day.date(from: String((d[1] ?? "").prefix(10))).map { .init(title: Discreet.line(d[0] ?? "", max: 60, names: names), day: $0) } }
        for m in moves {
            switch m[0] ?? "" {
            case "approvals", "deadline": break                       // told from their own tables
            case "gate", "todo", "health": if let t = Discreet.line(m[1] ?? "", max: 70, names: names) { r.moves.append(t) }
            default: r.people += 1                                    // a lead or a meeting: somebody's name
            }
        }
        return r
    }

    /// Six in the evening of the day before.
    static func evening(before now: Date, _ c: Calendar) -> Date { c.date(bySettingHour: 18, minute: 0, second: 0, of: c.date(byAdding: .day, value: -1, to: c.startOfDay(for: now))!)! }
    static func kind(_ s: String) -> AgentsReport.Kind {
        func has(_ w: String...) -> Bool { w.contains(where: s.lowercased().contains) }
        return has("mail", "dm", "message", "reply", "invite") ? .email : has("post", "comment", "article") ? .post : has("deploy", "release") ? .deploy : .other
    }
    /// Handles and names of other people the database knows, folded. Kept in memory only to leave out every line that has one.
    static func people(_ db: ReadOnlyDatabase) -> Discreet.People? {
        var out = Discreet.People()
        for q in ["SELECT handle FROM leads", "SELECT name FROM warm_contacts", "SELECT name FROM targets", "SELECT counterpart FROM slush_meetings", "SELECT company FROM slush_meetings"] {
            guard let found = db.rows(q) else { return nil }
            for r in found {
                var n = Substring(Discreet.fold(r[0] ?? "")); for p in ["@", "/u/", "u/"] where n.hasPrefix(p) { n = n.dropFirst(p.count) }
                let name = n.trimmingCharacters(in: .whitespacesAndNewlines)
                if name.count > 3, !Discreet.plain.contains(name) { if name.contains(" ") { out.phrases.insert(name) } else { out.words.insert(name) } }
            }
        }
        return out
    }
    static func members(_ rows: [[String?]], _ names: Discreet.People) -> [AgentsReport.Member] {
        var by: [String: [(job: String, status: String, said: String)]] = [:]
        for r in rows { if let m = r[0], !m.isEmpty, m.count < 20, m.allSatisfy(\.isLetter) { by[m, default: []].append((r[1] ?? "", r[2] ?? "", r[3] ?? "")) } }
        return by.map { id, runs -> (Int, AgentsReport.Member) in
            var m = AgentsReport.Member(name: id.prefix(1).uppercased() + id.dropFirst())
            m.failed = runs.filter { $0.status == "failed" }.count; m.worked = runs.count - m.failed; m.partial = runs.filter { $0.status == "partial" }.count
            for r in runs where r.status == "failed" && !m.broke.contains(r.job) && r.job.allSatisfy({ $0.isLetter || $0 == "_" }) { m.broke.append(r.job.replacingOccurrences(of: "_", with: " ")) }
            // What came out half done says most, then the work that is not done every few minutes, then the latest.
            let often = Dictionary(grouping: runs, by: \.job).mapValues(\.count)
            let told = runs.enumerated().filter { $0.element.status != "failed" && !$0.element.said.isEmpty }
                .map { i, r in (rank: (empty(r.said) ? 1 : 0, r.status == "partial" ? 0 : 1, often[r.job] ?? 0, -i), said: r.said) }.sorted { $0.rank < $1.rank }
            var dull = true
            for r in told { if let t = Discreet.line(r.said, max: 90, names: names) { m.did = t; dull = empty(r.said); break } }
            return (m.failed > 0 ? 0 : m.did == nil ? 4 : dull ? 3 : m.partial > 0 ? 1 : 2, m)
        }.sorted { ($0.0, $0.1.name) < ($1.0, $1.1.name) }.map(\.1)
    }
    /// "0 new replies": it worked, and there is nothing to tell.
    private static func empty(_ s: String) -> Bool { let t = s.prefix(8).lowercased(); return ["0 ", "no ", "none ", "nothing "].contains(where: t.hasPrefix) }
}

/// A database that can only be looked at.
final class ReadOnlyDatabase {
    private var db: OpaquePointer?, until = Date()
    /// `limit`: seconds for everything asked of it. Then every question comes back as nil.
    init?(_ file: URL, limit: Double = 0.6) {
        guard let path = file.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        // The shared memory beside it is read only too. With no writer's log there is nothing beside it, and then nothing may be made there either.
        let live = FileManager.default.fileExists(atPath: file.path + "-wal")
        let ok = sqlite3_open_v2("file:\(path)?mode=ro&" + (live ? "readonly_shm=1" : "immutable=1"), &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK
        guard ok, let db else { return nil }       // deinit closes it
        until = Date().addingTimeInterval(limit)
        sqlite3_busy_timeout(db, 60)
        sqlite3_set_authorizer(db, { _, what, _, _, _, _ in [SQLITE_SELECT, SQLITE_READ, SQLITE_FUNCTION].contains(what) ? SQLITE_OK : SQLITE_DENY }, nil)
        sqlite3_progress_handler(db, 2_000, { me in Unmanaged<ReadOnlyDatabase>.fromOpaque(me!).takeUnretainedValue().until < Date() ? 1 : 0 }, Unmanaged.passUnretained(self).toOpaque())
    }
    deinit { sqlite3_close(db) }
    /// All rows as text, or nil when it could not be asked or did not finish.
    func rows(_ sql: String, _ values: [String] = []) -> [[String?]]? {
        var s: OpaquePointer?; defer { sqlite3_finalize(s) }
        guard until > Date(), sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK else { return nil }
        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)      // SQLITE_TRANSIENT
        for (i, v) in values.enumerated() { guard sqlite3_bind_text(s, Int32(i + 1), v, -1, copy) == SQLITE_OK else { return nil } }
        var out: [[String?]] = []
        while true {
            switch sqlite3_step(s) {
            case SQLITE_ROW: out.append((0..<sqlite3_column_count(s)).map { sqlite3_column_text(s, $0).map { String(cString: $0) } })
            case SQLITE_DONE: return out
            default: return nil
            }
        }
    }
}
