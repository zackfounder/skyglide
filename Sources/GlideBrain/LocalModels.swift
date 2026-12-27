import Foundation
import GlideKit

/// An open model that runs on this Mac with Ollama, for people who want nothing sent to Claude. Off unless the user picks one.
/// Every request for Claude goes through ClaudeProvider, and that asks here first, so one choice covers all of them.
public final class LocalModels: @unchecked Sendable {
    public static let shared = LocalModels()
    /// Only this Mac. Never an address from outside.
    static let home = URL(string: "http://127.0.0.1:11434")!
    public struct Found: Sendable, Equatable, Identifiable { public let name: String, bytes: Int; public var id: String { name } }
    struct Skills: Sendable { var sees = false, thinks = false }

    private let lock = NSLock(); private var chosen: String?, known: [String: Skills] = [:]
    let net: URLSession
    init(net: URLSession? = nil, model: String? = ProcessInfo.processInfo.environment["GLIDE_OPEN_MODEL"]) {
        let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 180; c.connectionProxyDictionary = [:]
        self.net = net ?? URLSession(configuration: c); chosen = Self.clean(model)
    }
    private static func clean(_ m: String?) -> String? { let t = (m ?? "").trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? nil : t }
    /// Nil means Claude.
    public var model: String? { get { lock.withLock { chosen } } set { lock.withLock { chosen = Self.clean(newValue) } } }

    /// The models on this Mac. Those that Ollama only passes on to a server elsewhere are left out. Nil when Ollama is not running.
    public func list() async -> [Found]? {
        var r = URLRequest(url: Self.home.appendingPathComponent("api/tags")); r.timeoutInterval = 3
        guard let (d, a) = try? await net.data(for: r), (a as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return Self.read(d)
    }
    static func read(_ d: Data) -> [Found]? {
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let m = o["models"] as? [[String: Any]] else { return nil }
        return m.compactMap { x in
            guard let n = x["name"] as? String, (x["remote_host"] as? String ?? "").isEmpty, (x["remote_model"] as? String ?? "").isEmpty else { return nil }
            return Found(name: n, bytes: x["size"] as? Int ?? 0)
        }.sorted { $0.name < $1.name }
    }
    func skills(_ m: String) async throws -> Skills {
        if let k = lock.withLock({ known[m] }) { return k }
        var r = URLRequest(url: Self.home.appendingPathComponent("api/show")); r.httpMethod = "POST"; r.timeoutInterval = 10
        r.httpBody = try JSONSerialization.data(withJSONObject: ["model": m])
        let (d, a) = try await net.data(for: r), o = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
        guard (a as? HTTPURLResponse)?.statusCode == 200, let o else { throw GlideError.unsupported("The open model \(m) is not on this Mac. Get it in Ollama, or choose Claude in Settings.") }
        // One that lives on somebody's server is refused here too, not only left out of the list.
        guard (o["remote_host"] as? String ?? "").isEmpty, (o["remote_model"] as? String ?? "").isEmpty else { throw GlideError.unsupported("\(m) runs on a server and not on this Mac. Choose another model in Settings.") }
        let c = Set(o["capabilities"] as? [String] ?? []), k = Skills(sees: c.contains("vision"), thinks: c.contains("thinking"))
        lock.withLock { known[m] = k }; return k
    }
}

/// The talk with one open model. It remembers what was said until it is told to forget or has grown too long.
final class LocalTalk: @unchecked Sendable {
    static let room = 16_384, answer = 2_048
    private let lock = NSLock(), models: LocalModels
    private var said: [[String: Any]] = [], with = "", number = 1, task: Task<Void, Never>?, turnID = 0, showed = false
    init(_ m: LocalModels = .shared) { models = m }
    var session: Int { lock.withLock { 1_000_000 + number } }

    func interrupt() { let t = lock.withLock { () -> Task<Void, Never>? in defer { task = nil }; turnID += 1; return task }; t?.cancel() }
    func forget() { lock.withLock { said = []; showed = false; number += 1 } }
    func forgetPictures() { if lock.withLock({ showed }) { forget() } }

    func turn(_ m: String, _ rules: String, _ text: String, _ picture: Sight?) -> AsyncStream<ModelEvent> {
        AsyncStream { out in
            interrupt()
            let id = lock.withLock { () -> Int in if with != m { with = m; said = []; number += 1 }; return turnID }
            let t = Task { [self] in
                let t0 = nowMs()
                do {
                    let k = try await models.skills(m)
                    guard picture == nil || k.sees else { throw GlideError.unsupported("\(m) cannot look at pictures. Choose an open model with vision, or Claude, in Settings.") }
                    var mine: [String: Any] = ["role": "user", "content": text]; if let p = picture { mine["images"] = [p.jpeg.base64EncodedString()] }
                    let before = lock.withLock { said }
                    let (bytes, a) = try await models.net.bytes(for: try Self.request(m, rules, before + [mine], k))
                    guard (a as? HTTPURLResponse)?.statusCode == 200 else {
                        var d = Data(); for try await b in bytes.prefix(2_000) { d.append(b) }
                        throw GlideError.unsupported(Self.part(d).error ?? "Ollama did not accept the request.")
                    }
                    var answer = "", ended = false, tokens = 0
                    for try await line in bytes.lines {
                        let p = Self.part(Data(line.utf8)); if let e = p.error { throw GlideError.unsupported(e) }
                        if !p.text.isEmpty { answer += p.text; out.yield(.text(p.text)) }
                        if p.done { ended = true; tokens = p.tokens; break }
                    }
                    try Task.checkCancellation()
                    guard ended else { throw GlideError.unsupported("The open model stopped in the middle of its answer.") }
                    lock.withLock {
                        guard turnID == id else { return }
                        said = before + [mine, ["role": "assistant", "content": answer]]; if picture != nil { showed = true }
                        if tokens > Self.room / 2 { said = []; showed = false; number += 1 }      // before it is full, so the rules never fall out of its view
                    }
                    out.yield(.finished(costUSD: 0, milliseconds: nowMs() - t0)); out.finish()
                } catch {
                    let why: String
                    if Task.isCancelled { why = "interrupted" } else if case GlideError.unsupported(let w) = error { why = w } else { why = "Ollama is not running. Open it, or choose Claude in Settings." }
                    out.yield(.failed(why)); out.finish()
                }
            }
            lock.withLock { if turnID == id { task = t } else { t.cancel() } }
            out.onTermination = { r in if case .cancelled = r { t.cancel() } }
        }
    }
    static func request(_ m: String, _ rules: String, _ said: [[String: Any]], _ k: LocalModels.Skills) throws -> URLRequest {
        var o: [String: Any] = ["model": m, "stream": true, "keep_alive": "10m", "messages": [["role": "system", "content": rules]] + said,
                                "options": ["num_ctx": room, "num_predict": answer, "temperature": 0.1] as [String: Any]]
        if k.thinks { o["think"] = false }      // a model this size would think longer than a person waits
        var r = URLRequest(url: LocalModels.home.appendingPathComponent("api/chat")); r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: o); return r
    }
    static func part(_ d: Data) -> (text: String, done: Bool, tokens: Int, error: String?) {
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return ("", false, 0, nil) }
        return ((o["message"] as? [String: Any])?["content"] as? String ?? "", o["done"] as? Bool ?? false, (o["prompt_eval_count"] as? Int ?? 0) + (o["eval_count"] as? Int ?? 0), o["error"] as? String)
    }
}
