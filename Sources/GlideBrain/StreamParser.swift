import Foundation

/// Reads Claude Code's stream-json output. Pure, so it can be tested without a process.
struct StreamParser {
    enum Event: Equatable {
        case text(String), searching(String)
        case result(totalCost: Double?, contextTokens: Int, error: String?)
        case control(id: String, ok: Bool)
    }
    private var buf = Data()
    mutating func feed(_ d: Data) -> [Event] {
        buf.append(d)
        var out: [Event] = [], start = buf.startIndex
        while let i = buf[start...].firstIndex(of: 10) {
            if let e = Self.event(buf[start..<i]) { out.append(e) }
            start = i + 1
        }
        if start != buf.startIndex { buf = Data(buf[start...]) }
        return out
    }
    static func event(_ line: Data) -> Event? {
        guard let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let type = o["type"] as? String else { return nil }
        switch type {
        case "stream_event":
            guard let d = (o["event"] as? [String: Any])?["delta"] as? [String: Any], let t = d["text"] as? String else { return nil } // thinking has no "text"
            return .text(t)
        case "assistant":
            for c in (o["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? [] where c["type"] as? String == "tool_use" && c["name"] as? String == "WebSearch" {
                if let q = (c["input"] as? [String: Any])?["query"] as? String { return .searching(String(q.prefix(120))) }
            }
            return nil
        case "result":
            let u = o["usage"] as? [String: Any] ?? [:]
            let n = ["input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens", "output_tokens"].reduce(0) { $0 + ((u[$1] as? NSNumber)?.intValue ?? 0) }
            let failed = o["is_error"] as? Bool ?? false
            return .result(totalCost: (o["total_cost_usd"] as? NSNumber)?.doubleValue, contextTokens: n,
                           error: failed ? String((o["result"] as? String ?? o["subtype"] as? String ?? "error").prefix(300)) : nil)
        case "control_response":
            guard let r = o["response"] as? [String: Any], let id = r["request_id"] as? String else { return nil }
            return .control(id: id, ok: r["subtype"] as? String == "success")
        default: return nil
        }
    }
}

/// total_cost_usd grows over the whole session. This gives the cost of each turn.
struct CostMeter {
    private var last = 0.0
    mutating func turn(total: Double?) -> Double {
        guard let total else { return 0 }
        defer { last = total }
        return total >= last ? total - last : total   // a lower total means the session restarted its count
    }
}
