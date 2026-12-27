import Foundation
import GlideBrain
import GlideKit
import GlideUI

/// The Knowledge page, the words about it and the index behind them, joined. Reading happens off the main thread and waits while a task runs.
@MainActor final class Knowing {
    nonisolated let knowledge: Knowledge
    private let settings: GlideSettings, window: SettingsWindow
    /// Set when private mode changes, so that reading takes up again what it left.
    private var wasPrivate = false

    init(settings: GlideSettings, window: SettingsWindow, folder: URL = Knowledge.defaultFolder, home: String = NSHomeDirectory(), isPrivate: @escaping @Sendable () -> Bool, isBusy: @escaping @Sendable () -> Bool) {
        self.settings = settings; self.window = window
        knowledge = Knowledge(folder: folder, home: home, looksSecret: { SafeParts.holdsSecret($0) }, isPrivate: isPrivate, isBusy: isBusy)
        let k = knowledge, d = settings.knowledge
        d.onAdd = { [weak self] urls in self?.add(urls) }
        d.onText = { [weak self] text, name in
            switch k.add(text: text, name: name) { case .success: self?.settings.knowledge.note = ""; return true; case .failure(let e): self?.say(e); return false }
        }
        d.onStop = { id in k.stop(id) }; d.onGoOn = { id in k.goOn(id) }
        d.onRemove = { [weak self] id in k.remove(id); self?.onForgotten() }
        d.onAbout = { [weak self] kind, text, id in
            let r = text.isEmpty && id != nil ? k.about.remove(id!) : k.about.set(kind, text, id: id); self?.refresh()
            if case .failure(let e) = r { return e }; return nil
        }
        k.onChange = { [weak self] in Task { @MainActor in self?.refresh() } }
        refresh()
    }
    /// Open model sessions may still hold what was taken away.
    var onForgotten: () -> Void = {}

    /// What the user says about it. It stands where the memory stood and hands on to it.
    func skill(memory: MemorySkill, facts: MemoryStore, isPrivate: @escaping @Sendable () -> Bool, isExpecting: @escaping @Sendable () -> Bool, ask: @escaping @Sendable (ApprovalCard) async -> Bool) -> KnowledgeSkill {
        let s = KnowledgeSkill(memory: memory, facts: facts, knowledge: knowledge, isPrivate: isPrivate, isBusy: isExpecting, ask: ask)
        s.openPage = { [weak self] picking in Task { @MainActor in self?.window.showKnowledge(picking: picking) } }
        s.onForgotten = { [weak self] in Task { @MainActor in self?.refresh(); self?.onForgotten() } }
        return s
    }
    func start() { let k = knowledge; Task.detached(priority: .utility) { k.start() } }
    func privacy(_ on: Bool) { settings.knowledge.isPrivate = on; if wasPrivate, !on { let k = knowledge; Task.detached(priority: .utility) { k.privacyChanged() } }; wasPrivate = on }

    private func add(_ urls: [URL]) {
        settings.knowledge.note = ""; let k = knowledge
        // A large export is opened to see what it is, which is nothing for the main thread.
        Task { for u in urls { if case .failure(let e) = await Task.detached(priority: .userInitiated, operation: { k.add(u) }).value { say(e) } } }
    }
    private func say(_ e: KnowledgeRefusal) { settings.knowledge.note = KnowledgeSkill.why(e, settings.values.language) }
    private func refresh() { let d = settings.knowledge, s = knowledge.sources, a = knowledge.about.items; if d.sources != s { d.sources = s }; if d.about != a { d.about = a } }
}
