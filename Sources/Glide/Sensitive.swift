import Foundation
import GlideActions
import GlideKit
import GlideSafety
import GlideUI

/// Everything that sees, copies or fills goes through one shield and one gate. The app and its tests build it here, in the same order.
struct SafeParts {
    /// What the gate and everything after it look through. Never the bare eyes.
    let eyes: ShieldedEyes, gate: Gate, seen: GuardedEyes, keeper: SecretKeeper
    init(sight: Eyes, shield: Shield = .shared, clips: any Clipboard, gate make: (Eyes) -> Gate, keeper build: (Gate) -> SecretKeeper) {
        eyes = ShieldedEyes(sight, shield: shield); gate = make(eyes); gate.shield = shield; gate.clips = clips
        seen = GuardedEyes(eyes, gate: gate); keeper = build(gate)
    }
    func hands(_ h: Hands) -> GuardedHands { GuardedHands(h, gate: gate) }
    /// Right before anything is done with a request. Words of a button that a model wrote never ask for a password.
    /// The answer is what may be remembered of it, for the sorter that tells a request from talk in the room: nothing, when a password may have been said along.
    func asked(_ r: Request, offered: Bool) -> String { if offered { keeper.distrust(r) }; return Self.holdsSecret(r.text) || keeper.keepsBack(r.text) || keeper.needsLook(r) || r.text.contains(Shield.gone) ? "" : r.text }
    /// The request as everything after this may see it: without a password the user gave in it. Call it first, and use nothing of the old one.
    func received(_ r: Request, offered: Bool, question: String) -> (request: Request, remembered: String) { let words = asked(r, offered: offered), clean = keeper.receive(r, question: question); return (clean, clean.text == r.text ? words : "") }
    /// Words that hold a password, or held one until it was taken out, are never given to another program such as Claude Code.
    func keepsFromOthers(_ t: String) -> Bool { t.contains(Shield.gone) || Self.holdsSecret(t) || keeper.keepsBack(t) }
    /// Sensitive mode answers first: "remember my password is ..." must never reach the memory.
    static func locals(_ first: SensitiveSkill, _ others: [LocalSkill]) -> Locals { Locals([first] + others) }
    /// A well known kind of secret, or a stored one. While sensitive mode is on, or a new key is awaited, also anything that looks like a key: the shield then says so itself.
    /// At any other time a long code is a commit, a file or an invoice, and it stays readable.
    static func holdsSecret(_ t: String, shield: Shield = .shared) -> Bool { Secrets.find(in: t) != nil || shield.holds(t) }
}

/// Puts sensitive mode together: the vault, the window, the menu item, its sign and what the agent may ask for.
@MainActor final class Sensitive {
    let keeper: SecretKeeper, window: SecretWindow, skill: SensitiveSkill
    private let settings: GlideSettings, menu: MenuBarItem
    /// Says a line in the pill.
    var onSay: (LocalAnswer) -> Void = { _ in }
    /// The mode may have gone on or off.
    var onMode: () -> Void = {}

    init(keeper: SecretKeeper, settings: GlideSettings, menu: MenuBarItem) {
        self.keeper = keeper; self.settings = settings; self.menu = menu
        let w = SecretWindow(settings: settings); window = w
        let box = Box(); skill = SensitiveSkill(keeper) { name in Task { @MainActor in box.me?.show(adding: name) } }
        box.me = self; connect()
    }
    private final class Box: @unchecked Sendable { @MainActor weak var me: Sensitive? }

    func show(adding name: String? = nil) { refresh(); window.show(adding: name) }
    private func refresh() {
        let d = window.desk; d.isOn = keeper.isOn; d.items = keeper.items; menu.isSensitive = d.isOn; if d.isOn { onMode() }
        if !d.isOn { d.lock() }
        if !keeper.canStore { d.trouble = .noEnclave } else if keeper.isMissing { d.trouble = .missing } else if d.trouble == .missing || d.trouble == .noEnclave { d.trouble = nil }
    }
    private func connect() {
        let k = keeper, s = settings, d = window.desk
        k.onChange = { [weak self] in Task { @MainActor in self?.refresh(); self?.onMode() } }
        d.onUnlock = { older in
            switch await k.turnOn(language: s.values.language, acceptOlder: older) { case .on: .yes; case .older: .trouble(.older); case .damaged: .trouble(.damaged); case .unknown: .trouble(.unknown); case .noEnclave: .trouble(.noEnclave); case .refused, .notYou: .no }
        }
        d.onLock = { k.end() }
        d.onShown = { k.showing($0) }
        d.onSave = { name, kind, places, value in
            if case .no(let why) = await k.store(name: name, kind: kind, places: places, value: value, language: s.values.language) { why } else { nil }
        }
        d.onReveal = { await k.reveal($0, language: s.values.language) }
        d.onDelete = { await k.remove($0, language: s.values.language) }
        d.onDeleteAll = { await k.removeAll(language: s.values.language) }
        menu.onSensitive = { [weak self] in
            if k.isOn { return k.end() }
            Task { let l = s.values.language; self?.onSay(SensitiveSkill.said(await k.turnOn(language: l), l) { self?.show() }) }
        }
        k.watch()      // a locked screen, sleep, another user
        refresh()
    }
}
