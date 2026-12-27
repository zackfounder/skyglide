import Foundation
import GlideKit
import SQLite3

/// One passage that fits a request, with where it comes from.
struct KnowledgeHit: Equatable { var doc: Int64, source: Int64, title: String, heading: String, text: String, at: Date?, score: Double }

/// The full text index: one SQLite file on this Mac, for this user only and in no backup. One connection writes in the background, another reads, so a lookup never waits.
final class KnowledgeIndex: @unchecked Sendable {
    /// A connection that is only used under its lock.
    private final class Base {
        let db: OpaquePointer, lock = NSRecursiveLock(); private var kept: [String: OpaquePointer] = [:]
        init?(_ path: String, write: Bool) {
            var d: OpaquePointer?
            guard sqlite3_open_v2(path, &d, (write ? SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE : SQLITE_OPEN_READONLY) | SQLITE_OPEN_NOMUTEX | SQLITE_OPEN_NOFOLLOW, nil) == SQLITE_OK, let d else { sqlite3_close(d); return nil }
            db = d; sqlite3_busy_timeout(d, write ? 5_000 : 50)
        }
        deinit { kept.values.forEach { sqlite3_finalize($0) }; sqlite3_close(db) }
        @discardableResult func run(_ sql: String, _ values: [Any?] = [], row: ((OpaquePointer) -> Void)? = nil) -> Bool {
            lock.lock(); defer { lock.unlock() }
            var s = kept[sql]; if s == nil { guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK else { return false }; kept[sql] = s }
            guard let s else { return false }
            defer { sqlite3_reset(s); sqlite3_clear_bindings(s) }
            for (i, v) in values.enumerated() {
                let n = Int32(i + 1)
                switch v {
                case let v as Int64: sqlite3_bind_int64(s, n, v)
                case let v as Int: sqlite3_bind_int64(s, n, Int64(v))
                case let v as Double: sqlite3_bind_double(s, n, v)
                case let v as String: sqlite3_bind_text(s, n, v, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                default: sqlite3_bind_null(s, n)
                }
            }
            while true { switch sqlite3_step(s) { case SQLITE_ROW: row?(s); case SQLITE_DONE: return true; default: return false } }
        }
        func one(_ sql: String, _ values: [Any?] = []) -> Int { var n = 0; run(sql, values) { n = Int(sqlite3_column_int64($0, 0)) }; return n }
    }
    private static func text(_ s: OpaquePointer, _ i: Int32) -> String { sqlite3_column_text(s, i).map { String(cString: $0) } ?? "" }
    private static func date(_ s: OpaquePointer, _ i: Int32) -> Date? { sqlite3_column_type(s, i) == SQLITE_NULL ? nil : Date(timeIntervalSince1970: sqlite3_column_double(s, i)) }

    let folder: URL
    /// Without links on the way, which SQLite would refuse.
    private var file: URL { var d = folder; if let r = realpath(folder.path, nil) { d = URL(fileURLWithPath: String(cString: r)); free(r) }; return d.appendingPathComponent("index.sqlite") }
    private var writer: Base?, reader: Base?
    private let door = NSLock()
    init(folder: URL) { self.folder = folder; if FileManager.default.fileExists(atPath: file.path) { _ = open() } }

    /// Nothing is made on the disk before there is something to keep.
    @discardableResult func open() -> Bool {
        door.lock(); defer { door.unlock() }
        if writer != nil { return true }
        guard Self.privateFolder(folder) else { return false }
        let fm = FileManager.default
        if !fm.fileExists(atPath: file.path) { guard fm.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { return false } }
        for again in [false, true] {
            if let w = Base(file.path, write: true), prepare(w), let r = Base(file.path, write: false), r.run("PRAGMA query_only=ON") { writer = w; reader = r; return true }
            // Only an index: what cannot be read is made again from the notes. The list of sources goes with it.
            if !again { wipeFiles(); fm.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) }
        }
        return false
    }
    static func privateFolder(_ folder: URL) -> Bool {
        let fm = FileManager.default
        guard (try? fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])) != nil, (try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)) != nil else { return false }
        var f = folder, v = URLResourceValues(); v.isExcludedFromBackup = true; try? f.setResourceValues(v); return true
    }
    private func prepare(_ w: Base) -> Bool {
        for q in ["PRAGMA journal_mode=WAL", "PRAGMA synchronous=NORMAL", "PRAGMA secure_delete=ON", "PRAGMA temp_store=MEMORY",
                  "CREATE TABLE IF NOT EXISTS source(id INTEGER PRIMARY KEY, kind TEXT, name TEXT, path TEXT, added REAL, read REAL, skipped INT DEFAULT 0, body TEXT, state TEXT DEFAULT '')",
                  "CREATE TABLE IF NOT EXISTS doc(id INTEGER PRIMARY KEY, source INT, file TEXT, key TEXT, title TEXT, at REAL, mark TEXT, leftout INT, off INT DEFAULT 0)",
                  "CREATE INDEX IF NOT EXISTS docs ON doc(source, file)",
                  "CREATE TABLE IF NOT EXISTS passage(id INTEGER PRIMARY KEY, doc INT, heading TEXT, text TEXT)", "CREATE INDEX IF NOT EXISTS passages ON passage(doc)",
                  "CREATE VIRTUAL TABLE IF NOT EXISTS fts USING fts5(title, body, tokenize='unicode61')", "CREATE VIRTUAL TABLE IF NOT EXISTS words USING fts5vocab(fts, 'row')"] { guard w.run(q) else { return false } }
        w.run("INSERT INTO fts(fts, rank) VALUES('secure-delete', 1)")       // from SQLite 3.42 on. Older ones clean up when a source goes
        return true
    }
    private func wipeFiles() { writer = nil; reader = nil; for e in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: file.path + e) } }
    /// Everything goes, the files too.
    func wipe() { door.lock(); let w = writer, r = reader; w?.lock.lock(); r?.lock.lock(); writer = nil; reader = nil; r?.lock.unlock(); w?.lock.unlock(); wipeFiles(); door.unlock() }
    private var w: Base? { door.withLock { writer } }
    private var r: Base? { door.withLock { reader } }

    // MARK: Sources
    func sources() -> [KnowledgeSource] {
        var out: [KnowledgeSource] = []
        r?.run("SELECT s.id, s.kind, s.name, s.path, s.read, s.skipped, s.state, (SELECT COUNT(*) FROM doc d WHERE d.source=s.id AND d.off=0 AND d.title<>''), (SELECT COALESCE(SUM(leftout),0) FROM doc d WHERE d.source=s.id) FROM source s ORDER BY s.id") { s in
            guard let k = KnowledgeSource.Kind(rawValue: Self.text(s, 1)) else { return }
            var x = KnowledgeSource(id: sqlite3_column_int64(s, 0), kind: k, name: Self.text(s, 2), path: Self.text(s, 3))
            x.readAt = Self.date(s, 4); x.skipped = Int(sqlite3_column_int64(s, 5)); x.notes = Int(sqlite3_column_int64(s, 7)); x.leftOut = Int(sqlite3_column_int64(s, 8))
            x.state = !Self.text(s, 6).isEmpty || x.readAt == nil ? .stopped(done: x.notes, total: 0) : .ready
            out.append(x)
        }
        return out
    }
    func stoppedByUser() -> Set<Int64> { var out = Set<Int64>(); r?.run("SELECT id FROM source WHERE state='stopped'") { out.insert(sqlite3_column_int64($0, 0)) }; return out }
    func addSource(_ kind: KnowledgeSource.Kind, name: String, path: String, body: String? = nil) -> Int64? {
        guard open(), let w else { return nil }
        w.lock.lock(); defer { w.lock.unlock() }
        // A number that never comes back, also after everything was wiped: what was said about an old source is not about a new one.
        let id = max(Int64(Date().timeIntervalSince1970 * 1_000), Int64(w.one("SELECT COALESCE(MAX(id),0) FROM source")) + 1)
        guard w.run("INSERT INTO source(id, kind, name, path, added, body) VALUES(?,?,?,?,?,?)", [id, kind.rawValue, name, path, Date().timeIntervalSince1970, body]) else { return nil }
        return id
    }
    func finish(_ id: Int64, skipped: Int, state: String) { w?.run("UPDATE source SET read=?, skipped=?, state=? WHERE id=?", [Date().timeIntervalSince1970, skipped, state, id]) }
    func body(_ id: Int64) -> String? { var t: String?; r?.run("SELECT body FROM source WHERE id=?", [id]) { t = Self.text($0, 0) }; return t }
    /// The source, its notes, its passages and every word of them.
    func remove(_ id: Int64) {
        guard let w else { return }
        if w.one("SELECT COUNT(*) FROM source WHERE id<>?", [id]) == 0 { return wipe() }
        w.lock.lock(); defer { w.lock.unlock() }
        w.run("BEGIN IMMEDIATE")
        w.run("DELETE FROM fts WHERE rowid IN (SELECT p.id FROM passage p JOIN doc d ON d.id=p.doc WHERE d.source=?)", [id])
        w.run("DELETE FROM passage WHERE doc IN (SELECT id FROM doc WHERE source=?)", [id]); w.run("DELETE FROM doc WHERE source=?", [id]); w.run("DELETE FROM source WHERE id=?", [id]); w.run("COMMIT")
        clean()
    }
    /// Takes deleted words out of the file itself.
    func clean() { guard let w else { return }; w.lock.lock(); defer { w.lock.unlock() }; w.run("INSERT INTO fts(fts) VALUES('optimize')"); w.run("VACUUM"); w.run("PRAGMA wal_checkpoint(TRUNCATE)") }

    // MARK: Notes
    /// File by file: the mark of its time and size. A file that gave several notes, such as an export, has one mark.
    func marks(_ source: Int64) -> [String: String] { var out: [String: String] = [:]; w?.run("SELECT file, mark FROM doc WHERE source=?", [source]) { out[Self.text($0, 0)] = Self.text($0, 1) }; return out }
    func begin() { w?.run("BEGIN IMMEDIATE") }
    func commit() { w?.run("COMMIT") }
    struct Note { var doc: KnowledgeDoc, pieces: [Passages.Piece], leftOut: Int }
    /// Takes the place of what this file held before. A note the user had left out stays out.
    func put(_ source: Int64, file: String, mark: String, notes: [Note]) {
        guard let w else { return }
        w.lock.lock(); defer { w.lock.unlock() }
        var off = Set<String>(); w.run("SELECT key FROM doc WHERE source=? AND file=? AND off=1", [source, file]) { off.insert(Self.text($0, 0)) }
        drop(source, file: file)
        // Also when there is nothing in it, so that it is not read again and again.
        if notes.isEmpty { w.run("INSERT INTO doc(source, file, key, title, mark, leftout) VALUES(?,?,?,'',?,0)", [source, file, file, mark]) }
        for n in notes {
            let out = off.contains(n.doc.key)
            w.run("INSERT INTO doc(source, file, key, title, at, mark, leftout, off) VALUES(?,?,?,?,?,?,?,?)", [source, file, n.doc.key, n.doc.title, n.doc.at?.timeIntervalSince1970, mark, n.leftOut, out ? 1 : 0])
            if out { continue }
            let id = sqlite3_last_insert_rowid(w.db), title = KnowledgeWords.tokens(n.doc.title).joined(separator: " ")
            for p in n.pieces {
                w.run("INSERT INTO passage(doc, heading, text) VALUES(?,?,?)", [id, p.heading, p.text])
                w.run("INSERT INTO fts(rowid, title, body) VALUES(?,?,?)", [sqlite3_last_insert_rowid(w.db), title + " " + KnowledgeWords.tokens(p.heading).joined(separator: " "), KnowledgeWords.tokens(p.text).joined(separator: " ")])
            }
        }
    }
    func drop(_ source: Int64, file: String) {
        w?.run("DELETE FROM fts WHERE rowid IN (SELECT p.id FROM passage p JOIN doc d ON d.id=p.doc WHERE d.source=? AND d.file=?)", [source, file])
        w?.run("DELETE FROM passage WHERE doc IN (SELECT id FROM doc WHERE source=? AND file=?)", [source, file]); w?.run("DELETE FROM doc WHERE source=? AND file=?", [source, file])
    }
    /// The user said to forget this one note. Its file is not touched.
    func leaveOut(_ doc: Int64) {
        guard let w else { return }; w.lock.lock(); defer { w.lock.unlock() }
        w.run("DELETE FROM fts WHERE rowid IN (SELECT id FROM passage WHERE doc=?)", [doc]); w.run("DELETE FROM passage WHERE doc=?", [doc]); w.run("UPDATE doc SET off=1 WHERE id=?", [doc])
    }

    // MARK: Looking up
    private static let quote: (String) -> String = { "\"" + $0 + "\"" }
    /// The passages that hold enough of what was asked. A word that is in every note counts for little, a rare one for much, and a word that is in no note counts against.
    func find(_ request: String, most: Int = 4, without gone: Set<Int64> = []) -> [KnowledgeHit] {
        guard let r else { return [] }
        r.lock.lock(); defer { r.lock.unlock() }
        let want = Array(KnowledgeWords.wanted(request).prefix(24)); guard !want.isEmpty else { return [] }
        let all = Double(r.one("SELECT COUNT(*) FROM passage")); guard all > 0 else { return [] }
        var weight: [String: Double] = [:], count: [String: Int] = [:]
        for t in want { let n = r.one("SELECT doc FROM words WHERE term=?", [t]); count[t] = n; weight[t] = log(1 + (all + 1) / (Double(max(n, 1)) + 0.5)) * (KnowledgeWords.vague.contains(t) ? 0.3 : n == 0 ? 0.6 : 1) }
        // Words of half the notes make the search slow and tell nothing, unless there is nothing else.
        let known = want.filter { count[$0]! > 0 }; guard !known.isEmpty else { return [] }
        let telling = known.filter { Double(count[$0]!) < max(all * 0.1, 50) }, search = (telling.isEmpty ? known : telling).map(Self.quote).joined(separator: " OR ")
        var found: [(KnowledgeHit, Set<String>)] = []
        // The best by the index alone, then judged by how much of the question they cover.
        var rows: [(Int64, Double)] = []
        r.run("SELECT rowid, bm25(fts, 3.0, 1.0) FROM fts WHERE fts MATCH ? ORDER BY bm25(fts, 3.0, 1.0) LIMIT 40", [search]) { rows.append((sqlite3_column_int64($0, 0), -sqlite3_column_double($0, 1))) }
        let total = want.reduce(0) { $0 + weight[$1]! }, top = rows.first?.1 ?? 1, personal = KnowledgeWords.isPersonal(request)
        for (id, rank) in rows {
            r.run("SELECT p.doc, d.source, d.title, p.heading, p.text, d.at, f.title, f.body FROM passage p JOIN doc d ON d.id=p.doc JOIN fts f ON f.rowid=p.id WHERE p.id=?", [id]) { s in
                let source = sqlite3_column_int64(s, 1); if gone.contains(source) { return }
                let title = Set(Self.text(s, 6).split(separator: " ").map(String.init)), words = title.union(Self.text(s, 7).split(separator: " ").map(String.init))
                let hit = Set(want.filter(words.contains)), part = hit.reduce(0) { $0 + weight[$1]! } / max(total, 0.001), named = hit.intersection(title)
                let rare = hit.contains { Double(count[$0]!) <= max(3, all * 0.01) }
                // One shared word is chance, unless the question is about oneself and the word is rare or the name of the note.
                let about = named.contains { Double(count[$0]!) <= max(4, all * 0.02) && !KnowledgeWords.vague.contains($0) }
                // A number alone says nothing: "17 percent of 240" is not about the note with 240 in its name.
                guard hit.contains(where: { $0.contains(where: \.isLetter) }) else { return }
                let good = personal ? part >= 0.3 && (hit.count > 1 || rare || !named.isEmpty) : part >= 0.5 && (hit.count > 1 || want.count == 1 && rare) || part >= 0.4 && about
                guard good else { return }
                found.append((KnowledgeHit(doc: sqlite3_column_int64(s, 0), source: source, title: Self.text(s, 2), heading: Self.text(s, 3), text: Self.text(s, 4), at: Self.date(s, 5), score: part + 0.35 * rank / max(top, 0.001) + (named.isEmpty ? 0 : 0.1)), hit))
            }
        }
        found.sort { $0.0.score != $1.0.score ? $0.0.score > $1.0.score : ($0.0.at ?? .distantPast) > ($1.0.at ?? .distantPast) }
        var out: [KnowledgeHit] = [], seen = Set<String>(), per: [Int64: Int] = [:]; let best = found.first?.0.score ?? 0
        for (h, _) in found where out.count < most && h.score >= best * 0.6 && per[h.doc, default: 0] < 2 && seen.insert(h.text).inserted { out.append(h); per[h.doc, default: 0] += 1 }
        return out
    }
    /// How many passages and notes there are, for tests and for the page.
    var size: (notes: Int, passages: Int) { (r?.one("SELECT COUNT(*) FROM doc WHERE off=0 AND title<>''") ?? 0, r?.one("SELECT COUNT(*) FROM passage") ?? 0) }
}
