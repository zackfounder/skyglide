import Foundation
import GlideKit

/// Counts what tasks would cost at API prices, in euros. It only stops anything when a daily limit is given; the user asked for none.
public final class CostLedger: @unchecked Sendable {
    struct Day: Codable { var day: String, eur: Double }
    private let lock = NSLock(), file: URL?, now: @Sendable () -> Date, rate: Double
    private var today: Day, tasks: [UUID: Double] = [:]
    public let limitEUR: Double?

    /// `eurPerUSD`: euros for one dollar. The default of 1 overstates the cost while the euro is worth more than the dollar, so the estimate is high, never low.
    public init(file: URL? = nil, limitEUR: Double? = nil, eurPerUSD: Double = 1, now: @escaping @Sendable () -> Date = { Date() }) {
        self.file = file; self.now = now; self.limitEUR = limitEUR
        rate = eurPerUSD.isFinite && (0.5...2).contains(eurPerUSD) ? eurPerUSD : 1
        today = Day(day: CostLedger.key(now()), eur: 0)
        guard let file, FileManager.default.fileExists(atPath: file.path) else { return }
        // A damaged counter counts as a full one, when there is a limit.
        guard let d = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Day.self, from: d), saved.eur.isFinite, saved.eur >= 0 else { today.eur = limitEUR ?? 0; return }
        // A saved day in the future means the clock went back. Keep its total.
        if saved.day >= today.day { today = saved }
    }
    static func key(_ d: Date) -> String {
        var c = Calendar(identifier: .gregorian); c.timeZone = .current
        let p = c.dateComponents([.year, .month, .day], from: d); return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!)
    }
    private func roll() { let k = CostLedger.key(now()); if k > today.day { today = Day(day: k, eur: 0); tasks = [:] } }

    public func record(costUSD: Double, for request: UUID) throws {
        guard costUSD.isFinite, costUSD >= 0 else { throw GlideError.unsupported("cost") }
        let (day, over) = lock.withLock { () -> (Day, Bool) in
            roll(); today.eur += costUSD * rate; tasks[request, default: 0] += costUSD * rate
            return (today, limitEUR.map { today.eur >= $0 } ?? false)
        }
        if let file { try Private.write(JSONEncoder().encode(day), to: file) }
        if over { throw GlideError.dailyLimit }
    }
    public var spentTodayEUR: Double { lock.withLock { roll(); return today.eur } }
    public var isOverLimit: Bool { limitEUR.map { spentTodayEUR >= $0 } ?? false }
    public func costEUR(of request: UUID) -> Double { lock.withLock { tasks[request] ?? 0 } }
    /// Only for a button the user presses in Settings.
    public func resetToday() throws { let d = lock.withLock { today = Day(day: CostLedger.key(now()), eur: 0); return today }; if let file { try Private.write(JSONEncoder().encode(d), to: file) } }

    public static func note(_ l: Language) -> String {
        l == .fr ? "Estimation au tarif de l'API. Avec votre abonnement Claude, vous n'êtes pas facturé par tâche." : "An estimate at API prices. On your Claude subscription you are not billed per task."
    }
}
