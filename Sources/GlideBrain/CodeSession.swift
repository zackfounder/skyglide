import Foundation
import GlideKit

/// A question of Claude Code with its choices.
struct CodeQuestion: Sendable, Equatable {
    struct Item: Sendable, Equatable { let question: String, options: [String], details: [String], several: Bool }
    let id: String, items: [Item]
}
/// Something Claude Code may only do when the user allows it.
struct CodePermit: Sendable, Equatable { let id: String, tool: String, rows: [Row], reason: String; struct Row: Sendable, Equatable { let name: String, value: String } }

/// One Claude Code program in one folder, with its normal permissions. It signs in by itself: no login is read, copied or kept here.
/// Flags and messages: code.claude.com/docs/en/cli-reference and /headless, and the control messages of Anthropic's open Agent SDK. Checked with version 2.1.358.
final class CodeSession: @unchecked Sendable {
    enum Event: Sendable, Equatable { case said(String), using(String), asks(CodeQuestion), permit(CodePermit), withdrawn(String), finished(text: String, ok: Bool, cost: Double), ended(String) }
    let id = UUID(), folder: URL
    private let q = DispatchQueue(label: "glide.code"), process = Process(), input = Pipe(), output = Pipe(), hear: @Sendable (Event) -> Void
    // Only touched on q.
    private var rest = Data(), over = false, open: [String: [String: Any]] = [:], ready = false, sum = CostMeter()

    /// No flag here ever leaves a permission check out. The mode is named so that a default in somebody's settings cannot switch them off either.
    static func arguments(_ id: UUID, name: String) -> [String] {
        ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--permission-mode", "default", "--permission-prompt-tool", "stdio", "--session-id", id.uuidString.lowercased(), "--name", name]
    }
    init(folder: URL, hear: @escaping @Sendable (Event) -> Void) { self.folder = folder; self.hear = hear }

    func start(_ program: (bin: String, environment: [String: String]), name: String, task: String) -> Bool {
        process.executableURL = URL(fileURLWithPath: program.bin); process.arguments = Self.arguments(id, name: name); process.environment = program.environment; process.currentDirectoryURL = folder
        process.standardInput = input; process.standardOutput = output; process.standardError = FileHandle.nullDevice
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        output.fileHandleForReading.readabilityHandler = { [weak self] h in let d = h.availableData; if d.isEmpty { h.readabilityHandler = nil }; self?.q.async { self?.take(d) } }
        process.terminationHandler = { [weak self] p in self?.q.asyncAfter(deadline: .now() + 0.2) { self?.end(p.terminationStatus) } }
        do { try process.run() } catch { return false }
        q.async { self.write(["type": "control_request", "request_id": "init", "request": ["subtype": "initialize"]]); self.write(Self.message(task)) }
        return true
    }
    private static func message(_ t: String) -> [String: Any] { ["type": "user", "message": ["role": "user", "content": t], "parent_tool_use_id": NSNull()] }
    func say(_ t: String) { q.async { self.write(Self.message(t)) } }

    /// Once, for this very call. Nothing is ever allowed for later ones.
    func allow(_ id: String) { q.async { if let input = self.open.removeValue(forKey: id) { self.reply(id, ["behavior": "allow", "updatedInput": input]) } } }
    func deny(_ id: String, _ why: String) { q.async { if self.open.removeValue(forKey: id) != nil { self.reply(id, ["behavior": "deny", "message": why]) } } }
    func answer(_ id: String, _ answers: [String: String]) { q.async { if var input = self.open.removeValue(forKey: id) { input["answers"] = answers; self.reply(id, ["behavior": "allow", "updatedInput": input]) } } }
    /// Claude Code ends its own commands on this signal. One that does not listen is ended a little later.
    func stop() {
        guard process.isRunning else { return }
        // The turn is interrupted and the input closed as well: a real one took more than three seconds to wind down after the signal alone.
        q.async { self.write(["type": "control_request", "request_id": "stop", "request": ["subtype": "interrupt"]]); try? self.input.fileHandleForWriting.close() }
        process.terminate(); let p = process
        DispatchQueue.global().asyncAfter(deadline: .now() + 4) { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
    }
    /// Nothing more will be asked. The program ends by itself.
    func close() { q.async { try? self.input.fileHandleForWriting.close() } }
    var isRunning: Bool { process.isRunning }

    // MARK: On q
    private func reply(_ id: String, _ r: [String: Any]) { write(["type": "control_response", "response": ["subtype": "success", "request_id": id, "response": r]]) }
    private func write(_ o: [String: Any]) {
        guard !over, var d = try? JSONSerialization.data(withJSONObject: o) else { return }
        d.append(10); try? input.fileHandleForWriting.write(contentsOf: d)
    }
    private func end(_ status: Int32) { guard !over else { return }; over = true; output.fileHandleForReading.readabilityHandler = nil; open = [:]; hear(.ended(status == 0 ? "" : "\(status)")) }
    private func take(_ d: Data) {
        rest.append(d)
        while let n = rest.firstIndex(of: 10) { let line = rest[rest.startIndex..<n]; rest = Data(rest[(n + 1)...]); if let o = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] { read(o) } }
        if rest.count > 30_000_000 { rest = Data() }
    }
    private func read(_ o: [String: Any]) {
        guard !over else { return }
        // What a helper of the session says is not what the session says.
        let inner = o["parent_tool_use_id"] is String
        switch o["type"] as? String {
        case "system" where o["subtype"] as? String == "init":
            // Whatever the reason, a session that checks nothing is not one Skyglide runs.
            if let m = o["permissionMode"] as? String, !["default", "manual", "plan"].contains(m) { over = true; process.terminate(); hear(.ended("mode")); return }
            ready = true
        case "assistant" where !inner:
            for c in (o["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? [] {
                if let t = c["text"] as? String, c["type"] as? String == "text", !t.isEmpty { hear(.said(t)) }
                if c["type"] as? String == "tool_use", let n = c["name"] as? String { hear(.using(n)) }
            }
        case "result": hear(.finished(text: o["result"] as? String ?? (o["errors"] as? [String])?.joined(separator: " ") ?? "", ok: o["is_error"] as? Bool != true && o["subtype"] as? String == "success", cost: sum.turn(total: (o["total_cost_usd"] as? NSNumber)?.doubleValue)))
        case "control_cancel_request": if let id = o["request_id"] as? String, open.removeValue(forKey: id) != nil { hear(.withdrawn(id)) }
        case "control_request":
            guard let id = o["request_id"] as? String, let r = o["request"] as? [String: Any] else { return }
            guard r["subtype"] as? String == "can_use_tool", let tool = r["tool_name"] as? String, let input = r["input"] as? [String: Any] else {
                return write(["type": "control_response", "response": ["subtype": "error", "request_id": id, "error": "Not supported here"]])
            }
            open[id] = input
            if tool == "AskUserQuestion", let q = Self.question(id, input) { hear(.asks(q)) } else { hear(.permit(Self.permit(id, tool, input, r))) }
        default: break
        }
    }
    static func question(_ id: String, _ input: [String: Any]) -> CodeQuestion? {
        let items = (input["questions"] as? [[String: Any]] ?? []).compactMap { q -> CodeQuestion.Item? in
            guard let t = q["question"] as? String else { return nil }
            let o = q["options"] as? [[String: Any]] ?? []; return .init(question: t, options: o.compactMap { $0["label"] as? String }, details: o.map { $0["description"] as? String ?? "" }, several: q["multiSelect"] as? Bool == true)
        }
        return items.isEmpty ? nil : CodeQuestion(id: id, items: items)
    }
    /// Every part of the call as it is, so that nothing is allowed unseen.
    static func permit(_ id: String, _ tool: String, _ input: [String: Any], _ r: [String: Any]) -> CodePermit {
        let first = ["command", "file_path", "notebook_path", "url", "path", "pattern"], keys = first.filter { input[$0] != nil } + input.keys.filter { !first.contains($0) }.sorted()
        let rows = keys.map { k -> CodePermit.Row in
            let v = input[k]!; return .init(name: k, value: v as? String ?? (try? JSONSerialization.data(withJSONObject: v, options: [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } ?? "\(v)")
        }
        return CodePermit(id: id, tool: tool, rows: rows, reason: r["decision_reason"] as? String ?? "")
    }
}
