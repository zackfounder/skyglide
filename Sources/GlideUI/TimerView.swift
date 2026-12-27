import GlideKit
import SwiftUI

/// One line of the countdown. The lead fills it from GlideBrain's timers, so this part knows nothing of them.
public struct TimerRow: Identifiable, Equatable, Sendable {
    public let id: UUID, title: String
    /// When it rings. For a paused one, `left` says how much there was.
    public let ends: Date, total: Double, left: Double?, ringing: Bool
    /// "7:00 AM tomorrow" for an alarm or a reminder. Nil: a countdown.
    public let at: String?
    public init(id: UUID, title: String, ends: Date, total: Double, left: Double? = nil, ringing: Bool = false, at: String? = nil) {
        self.id = id; self.title = title; self.ends = ends; self.total = total; self.left = left; self.ringing = ringing; self.at = at
    }
    func remaining(_ now: Date) -> Double { ringing ? 0 : max(0, left ?? ends.timeIntervalSince(now)) }
    /// How much of the line is still there.
    func share(_ now: Date) -> Double { total > 0 ? min(1, remaining(now) / total) : 0 }

    /// 581 seconds: "9:41". Never shows zero while something is left.
    public static func digits(_ s: Double) -> String {
        let n = Int(max(0, s).rounded(.up)); return n >= 3600 ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) : String(format: "%d:%02d", n / 60, n % 60)
    }
    /// For the menu bar: the running timer that ends first. Nil when none runs, so the menu bar stays as it was.
    public static func menuBar(_ rows: [TimerRow], now: Date = Date()) -> String? {
        rows.filter { $0.at == nil && $0.left == nil && !$0.ringing && $0.ends > now }.min { $0.ends < $1.ends }.map { digits($0.remaining(now)) }
    }
    /// 581 seconds: "9 minutes 41 seconds left", for VoiceOver.
    static func spoken(_ s: Double, _ l: Language) -> String {
        let n = Int(max(0, s).rounded(.up)), parts = [(n / 3600, "hour", "heure"), (n / 60 % 60, "minute", "minute"), (n % 60, "second", "seconde")].filter { $0.0 > 0 }
        let t = parts.isEmpty ? "0 \(l == .en ? "seconds" : "seconde")" : parts.map { "\($0.0) \(l == .en ? $0.1 : $0.2)\($0.0 > 1 ? "s" : "")" }.joined(separator: " ")
        return l == .en ? t + " left" : "il reste " + t
    }
    func label(_ now: Date, _ l: Language) -> String {
        let end = ringing ? l == .en ? "ringing" : "sonne" : at ?? Self.spoken(remaining(now), l) + (left == nil ? "" : l == .en ? ", paused" : ", en pause")
        return title + ", " + end
    }
}

@MainActor @Observable public final class TimerBoard {
    public var rows: [TimerRow] = []
    public var language: Language
    @ObservationIgnored public var onPause: (UUID) -> Void = { _ in }
    @ObservationIgnored public var onResume: (UUID) -> Void = { _ in }
    @ObservationIgnored public var onCancel: (UUID) -> Void = { _ in }
    @ObservationIgnored public var onHush: () -> Void = {}
    public init(language: Language = .en) { self.language = language }
}

/// A quiet list of what will ring. The ink line of a timer gets shorter until it is a dot.
public struct TimerView: View {
    let board: TimerBoard, frozen: Date?
    /// `frozen` shows one moment, for pictures and tests.
    public init(board: TimerBoard, frozen: Date? = nil) { self.board = board; self.frozen = frozen }
    @Environment(\.ink) private var ink
    static let width: CGFloat = 300

    public var body: some View {
        // Counted from the moment the first one ends, so the digits change on the second and not somewhere in it.
        let beat = board.rows.first { $0.at == nil && $0.left == nil }?.ends ?? .distantFuture
        VStack(alignment: .leading, spacing: Space.one) {
            ForEach(board.rows) { r in
                if r.id != board.rows.first?.id { Rule() }
                if r.at == nil, r.left == nil, !r.ringing, frozen == nil {
                    TimelineView(.periodic(from: beat.addingTimeInterval(-86_400 * 400), by: 1)) { c in TimerLine(row: r, board: board, now: c.date) }
                } else { TimerLine(row: r, board: board, now: frozen ?? Date()) }
            }
            if board.rows.isEmpty { Text(board.language == .en ? "No timers." : "Aucun minuteur.").font(.body13).foregroundStyle(ink.muted) }
        }
        .padding(Space.two).frame(width: Self.width, alignment: .leading).foregroundStyle(ink.text)
    }
}

private struct TimerLine: View {
    let row: TimerRow, board: TimerBoard, now: Date
    @Environment(\.ink) private var ink
    @Environment(\.accessibilityReduceMotion) private var still
    private var l: Language { board.language }
    private func t(_ en: String, _ fr: String) -> String { l == .en ? en : fr }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.half) {
            HStack(alignment: .firstTextBaseline, spacing: Space.one) {
                Text(row.title).font(.strong13).lineLimit(2)
                Spacer(minLength: Space.one)
                Text(row.ringing ? t("Now", "Maintenant") : row.at ?? TimerRow.digits(row.remaining(now)))
                    .font(row.at == nil && !row.ringing ? .title.monospacedDigit() : .body13).foregroundStyle(row.ringing ? ink.accent : row.left == nil ? ink.text : ink.muted).fixedSize()
            }
            .accessibilityElement(children: .ignore).accessibilityLabel(row.label(now, l)).accessibilityAddTraits(.updatesFrequently)
            if row.at == nil, !row.ringing {
                TimerInk(share: row.share(now)).fill(row.left == nil ? ink.accent : ink.muted).frame(height: 8)
                    .background(alignment: .center) { Rectangle().fill(ink.line).frame(height: 1) }
                    .animation(still ? nil : .linear(duration: 1), value: row.share(now)).accessibilityHidden(true)
            }
            HStack(spacing: Space.half) {
                if row.ringing { button(t("Stop", "Arrêter")) { board.onHush() } }
                else {
                    if row.at == nil { row.left == nil ? button(t("Pause", "Pause")) { board.onPause(row.id) } : button(t("Resume", "Reprendre")) { board.onResume(row.id) } }
                    button(t("Cancel", "Annuler")) { board.onCancel(row.id) }
                }
            }.padding(.leading, -Space.one)
        }
    }
    private func button(_ word: String, _ f: @escaping () -> Void) -> some View {
        Button(word, action: f).buttonStyle(QuietButton(small: true)).accessibilityLabel("\(word), \(row.title)")
    }
}

/// What is left of the time as one stroke with a dot at its tip, a little uneven like one from a hand.
struct TimerInk: Shape {
    var share: Double
    var animatableData: Double { get { share } set { share = newValue } }
    func path(in r: CGRect) -> Path {
        let dot: CGFloat = 2.6, w = max(0, r.width - 2 * dot) * CGFloat(min(1, max(0, share)))
        func y(_ x: CGFloat) -> CGFloat { r.midY + sin(x * 0.045) * 0.7 + sin(x * 0.11 + 1) * 0.35 }
        var p = Path(), under: [CGPoint] = []
        if w > 1 {
            for x in Array(stride(from: 0, to: w, by: 3)) + [w + 1] {      // just into the dot
                let half = 0.7 + 0.45 * x / max(1, r.width), at = CGPoint(x: r.minX + x, y: y(x) - half)
                if x == 0 { p.move(to: at) } else { p.addLine(to: at) }; under.append(CGPoint(x: at.x, y: at.y + 2 * half))
            }
            under.reversed().forEach { p.addLine(to: $0) }; p.closeSubpath()
        }
        p.addEllipse(in: CGRect(x: r.minX + w, y: y(w) - dot, width: 2 * dot, height: 2 * dot)); return p
    }
}
