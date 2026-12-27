import Foundation
import GlideActions
import GlideBrain
import GlideKit
import GlideSafety

/// What the user asked and how it ended, on this Mac only, readable by this user only. The newest 500.
/// A request or answer that seems to hold a password, card number or key is not kept.
final class History: @unchecked Sendable {
    struct Entry: Codable { let at: Date, from: String, said: String, ended: String, answer: String, detail: String, steps: [String], ms: Int, eur: Double }
    private let file: URL, lock = NSLock()
    private var all: [Entry] = []
    init(folder: URL) {
        file = folder.appendingPathComponent("history.jsonl")
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        all = ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? d.decode(Entry.self, from: Data($0.utf8)) }
    }
    /// Said in a sentence, a password has no clear shape, so naming one is enough to leave the words out.
    private static let named = try! NSRegularExpression(pattern: "\\b(passwords?|passwd|passcode|passphrase|mots? de passe|mdp|pin|cvv|cvc|iban|otp|(login|verification|security|sms|2fa|secret) code|code (de |d.)?(v[ée]rification|s[ée]curit[ée]|secret|pin|connexion|acc[èe]s|sms))\\b", options: .caseInsensitive)
    static func safe(_ s: String) -> String { !SafeParts.holdsSecret(s) && !SensitiveSkill.saysTooMuch(s) && named.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) == nil ? String(s.prefix(600)) : "(hidden, it looked like a secret)" }
    func add(_ r: Request, _ o: AgentOutcome, _ ms: Double) {
        let from: String = { switch r.origin { case .voice: "voice"; case .typed: "typed"; case .routine(let n): "routine " + n; case .chat(let c): "chat " + c } }()
        let e = Entry(at: r.at, from: from, said: SecretKeeper.gives(r.text) ? "(hidden, it looked like a secret)" : Self.safe(r.text), ended: o.kind.rawValue, answer: Self.safe(o.text), detail: Self.safe(o.detail), steps: o.steps.map(Self.safe), ms: Int(ms), eur: o.costUSD)
        lock.withLock {
            all.append(e); if all.count > 500 { all.removeFirst(all.count - 500) }
            let c = JSONEncoder(); c.dateEncodingStrategy = .iso8601; c.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            let text = all.compactMap { try? c.encode($0) }.map { String(decoding: $0, as: UTF8.self) }.joined(separator: "\n") + "\n"
            try? Data(text.utf8).write(to: file, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
    }
    /// How a request that Skyglide answered by itself is written down. What the user keeps in the memory, the calendar or among the passwords is not copied here, and neither are the names of passwords.
    static func kept(_ r: Request, _ answer: String, by skill: LocalSkill?) -> (Request, String) {
        func about(_ t: String) -> Request { Request(id: r.id, text: t, origin: r.origin, language: r.language, at: r.at) }
        switch skill {
        case is SensitiveSkill: return (about("(about my saved passwords)"), "(not kept here)")
        case is KnowledgeSkill: return (about("(about what you know)"), "(not kept here)")
        case is MemorySkill: return (about("(about my memory)"), "(not kept here)")
        case is DaySkill: return (r, "(not kept here)")
        default: return (r, answer)
        }
    }
    /// Something Skyglide answered by itself.
    func add(_ r: Request, answer: String, ok: Bool) { add(r, AgentOutcome(ok ? .done : .needsHelp, answer), Date().timeIntervalSince(r.at) * 1000) }
    func recent(_ n: Int) -> [Entry] { lock.withLock { all.suffix(n).reversed() } }
}
