import Foundation

/// Local speed numbers only: a name, milliseconds and a date. Never any words.
final class Timings: @unchecked Sendable {
    private let file: URL, q = DispatchQueue(label: "glide.timings"), lock = NSLock()
    private var marks: [String: Double] = [:]
    init(folder: URL, time: @escaping @Sendable () -> Double = { Timings.now() }) { file = folder.appendingPathComponent("timings.csv"); self.time = time }
    static func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }
    func mark(_ n: String) { lock.withLock { marks[n] = time() } }
    /// Milliseconds since the mark, once.
    func close(_ from: String, as name: String) {
        guard let t = lock.withLock({ marks.removeValue(forKey: from) }) else { return }
        write(name, Int((time() - t).rounded()))
    }
    func drop(_ n: String) { _ = lock.withLock { marks.removeValue(forKey: n) } }
    /// Something that happened, without a duration.
    func note(_ name: String) { write(name, 0) }

    // MARK: One request, from the user's last word, or from the moment it was sent, to the end
    private struct Run {
        let id: UUID, start: Double, voice: Bool
        var instant = false, acted: Double?, sent = false, worded = false, paused = 0.0, pausedAt: Double?, end: End?
    }
    struct End { let done: Bool, model: Bool }
    private var run: Run?, stopAt: Double?
    private let time: @Sendable () -> Double
    /// A new request. Its clock starts when the talk key went up, or now when nothing was held. Whatever the one before left open is dropped, never mixed in.
    func begin(_ id: UUID, voice: Bool) {
        let now = time()
        lock.withLock { let up = marks.removeValue(forKey: "release"); run = Run(id: id, start: voice ? up ?? now : now, voice: voice && up != nil); stopAt = nil }
    }
    private func change(_ id: UUID? = nil, _ f: (inout Run) -> [(String, Double)]) {
        let out: [(String, Double)] = lock.withLock { guard var r = run, id == nil || r.id == id else { return [] }; defer { run = r }; return f(&r) }
        for (n, v) in out { write(n, Int(v.rounded())) }
    }
    /// Time the app itself took: waiting for the user's yes or no is not counted.
    private static func took(_ r: Run, _ now: Double) -> Double { max(0, (r.pausedAt ?? now) - r.start - r.paused) }
    /// The way without AI took this request.
    func instant() { change { if $0.end == nil { $0.instant = true }; return [] } }
    func sending(_ id: UUID) { let now = time(); change(id) { r in guard !r.sent else { return [] }; r.sent = true; return r.voice ? [("speech_end_to_action_sent", Self.took(r, now))] : [] } }
    func acted(_ id: UUID) { let now = time(); change(id) { r in if r.acted == nil { r.acted = Self.took(r, now) }; return [] } }
    /// A local skill has done it or has the answer ready.
    func local(_ id: UUID, ok: Bool) { instant(); if ok { acted(id) }; ended(id, done: ok, model: false) }
    /// A question to the user is on screen, or has been answered.
    func asking(_ on: Bool) { let now = time(); change { r in if on { r.pausedAt = r.pausedAt ?? now } else if let p = r.pausedAt { r.paused += now - p; r.pausedAt = nil }; return [] } }
    /// Nothing of this request runs any more. Only now is it known who did it, so only now the first action gets its name.
    func ended(_ id: UUID, done: Bool, model: Bool) {
        let now = time(), stopped: Double? = lock.withLock { guard run?.id == id, run?.end == nil, let s = stopAt else { return nil }; stopAt = nil; return s }
        if let s = stopped { write("stop", Int((now - s).rounded())) }
        change(id) { r in
            guard r.end == nil else { return [] }
            r.end = End(done: done, model: model)
            guard let a = r.acted else { return [] }
            // Neither a known simple command nor a turn of a model, such as a routine or a sum in Calculator: kept apart, so it cannot make either look better.
            if r.instant { return [(r.voice ? "instant_first_action" : "typed_instant_action", a)] }
            return [(!model ? "other_first_action" : r.voice ? "speech_end_to_first_action" : "request_to_first_action", a)]
        }
    }
    /// Words of an answer are on screen, before or at the end.
    func worded() { let now = time(); change { r in guard !r.worded, !r.instant, r.acted == nil else { return [] }; r.worded = true; return [("answer_first_word", Self.took(r, now))] } }
    /// The ending is on screen. Only work that was really done counts as a whole request.
    func shown() {
        let now = time()
        change { r in
            guard let e = r.end, e.done else { return [] }
            r.end = End(done: false, model: e.model)
            var out: [(String, Double)] = []
            if e.model, r.acted == nil, !r.worded { r.worded = true; out.append(("answer_first_word", Self.took(r, now))) }
            return out + [(r.instant ? "instant_total" : e.model ? "request_total" : "other_total", Self.took(r, now))]
        }
    }
    /// Escape twice. Counted only when something was running, until its last part has ended.
    func stopping() { let now = time(); lock.withLock { if let r = run, r.end == nil, stopAt == nil { stopAt = now } } }

    /// Waits until everything so far is in the file, for tests.
    func flush() { q.sync {} }
    private func write(_ name: String, _ ms: Int) {
        let line = "\(ISO8601DateFormatter().string(from: Date())),\(name),\(ms)\n"
        q.async { [file] in
            if !FileManager.default.fileExists(atPath: file.path) { FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) }
            if let h = try? FileHandle(forWritingTo: file) { _ = try? h.seekToEnd(); try? h.write(contentsOf: Data(line.utf8)); try? h.close() }
        }
    }
}

/// Tells the clock when a real action is handed to the Mac, and when it lands.
import GlideKit
final class TimedHands: Hands, @unchecked Sendable {
    private let hands: Hands, clock: Timings
    init(_ h: Hands, clock: Timings) { hands = h; self.clock = clock }
    func target(of a: Action, in s: Snapshot?) async -> CGRect? { await hands.target(of: a, in: s) }
    func perform(_ a: AuthorizedAction) async throws -> ActionResult {
        clock.sending(a.requestID)
        let r = try await hands.perform(a)
        if r.ok { clock.acted(a.requestID) }
        return r
    }
    func undoLast() async throws -> ActionResult { try await hands.undoLast() }
    func giveBack() async { await hands.giveBack() }
}

/// Tells the clock when a request is taken without AI. The agent asks last of all, so a match here is what it does.
struct TimedLane: InstantLane {
    let lane: InstantLane, clock: Timings
    func match(_ text: String, language: Language, snapshot: Snapshot?) -> Action? {
        guard let a = lane.match(text, language: language, snapshot: snapshot) else { return nil }
        switch WorkingFor.origin {      // set only while the agent works on a real request, not while it thinks ahead. A chat has no clock
        case nil, .chat?: break
        default: clock.instant()
        }
        return a
    }
}
