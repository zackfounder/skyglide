import Foundation
import GlideBrain
import GlideKit
import GlideUI

/// Joins the timers to the pill, the menu bar and the countdown. The controller only starts it, asks it and tells it to be quiet.
@MainActor final class TimerDesk {
    let center: TimerCenter, skill: TimerSkill, board: TimerBoard
    /// Shows a card. Its two answers go to `took` before anything else.
    var show: (GlideState) -> Void = { _ in }, busy: () -> Bool = { false }, menuBar: (String?) -> Void = { _ in }, speak: (String, Language) -> Void = { _, _ in }
    private var waiting: [TimerFired] = [], offered: [String] = [], beat: Timer?, shown: String?

    init(center: TimerCenter = TimerCenter(), language: Language) {
        self.center = center; skill = TimerSkill(center: center); board = TimerBoard(language: language)
        board.onPause = { [center] in center.pause([$0]) }; board.onResume = { [center] in center.resume([$0]) }; board.onCancel = { [center] in center.cancel([$0]) }; board.onHush = { [center] in center.hush() }
        center.onFire = { [weak self] f in Task { @MainActor in self?.fired(f) } }
        center.onChange = { [weak self] in Task { @MainActor in self?.refresh() } }
    }
    func start() { center.start(); refresh() }
    /// Safe from any thread, and never waits.
    nonisolated func hush() { center.hush() }

    private func fired(_ f: TimerFired) { speak(f.title, f.language); waiting.append(f); tick() }
    /// Call every two seconds. A card never replaces an open question or work in progress. The sound has already told the user.
    func tick() {
        guard !waiting.isEmpty, !busy() else { return }
        let f = waiting, l = f[0].language; waiting = []
        offered = l == .en ? ["Snooze 5 minutes", "Got it"] : ["Repousser de 5 minutes", "C’est bon"]
        show(.needsHelp(title: f.map(\.title).joined(separator: ", "), detail: f.first { !$0.detail.isEmpty }?.detail ?? "", options: offered))
    }
    /// The card was closed without an answer: that is an answer too.
    func closed() { guard !offered.isEmpty else { return }; offered = []; center.hush() }
    /// True when a button of the card was meant, so nothing else has to look at it.
    func took(_ option: String) -> Bool {
        guard let n = offered.firstIndex(of: option) else { return false }; offered = []
        if n == 0, let a = skill.snooze(language: board.language) { show(.done(a.text, canUndo: false, costUSD: 0)) } else { center.hush(); show(.hidden) }
        return true
    }
    private func refresh() {
        let now = Date(), l = board.language, f = DateFormatter()
        f.locale = Locale(identifier: l == .en ? "en_US" : "fr_FR"); f.doesRelativeDateFormatting = true; f.timeStyle = .short; f.dateStyle = .short
        func row(_ i: TimerItem, ringing: Bool) -> TimerRow {
            let word = switch i.kind { case .timer: l == .en ? "Timer" : "Minuteur"; case .alarm: l == .en ? "Alarm" : "Alarme"; case .reminder: l == .en ? "Reminder" : "Rappel" }
            return TimerRow(id: i.id, title: i.name.isEmpty ? word : i.name.prefix(1).uppercased() + i.name.dropFirst(), ends: i.due, total: i.seconds, left: i.left, ringing: ringing, at: i.kind == .timer ? nil : f.string(from: i.due))
        }
        board.rows = center.ringingItems.map { row($0, ringing: true) } + center.items.map { row($0, ringing: false) }
        count(now)
        let runs = shown != nil
        if runs, beat == nil {
            let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.count(Date()) } }
            t.tolerance = 0.1; RunLoop.main.add(t, forMode: .common); beat = t
        } else if !runs { beat?.invalidate(); beat = nil }
    }
    private func count(_ now: Date) { let s = TimerRow.menuBar(board.rows, now: now); if s != shown { shown = s; menuBar(s) } }
}
