import Foundation
import GlideBrain
import GlideUI

/// Keeps the list in Settings and the one on disk the same. The one on disk is the real one.
@MainActor final class RoutineList {
    private let store: RoutineStore, settings: GlideSettings, file: URL
    /// The settings file no longer has to hold any. False while they could not be moved, so they stay where they were.
    private var isMoved = false
    /// What Settings was last given or gave, so that a change there is told apart from one that voice made meanwhile.
    private var shown: [GlideUI.Routine] = []
    /// The last change could not be written. It stays in Settings and goes into the settings file until it can.
    private var isUnsaved = false, tried: [GlideUI.Routine] = []
    var onTrouble: () -> Void = {}
    init(_ store: RoutineStore, settings: GlideSettings, file: URL) { self.store = store; self.settings = settings; self.file = file }

    /// Up to version 9.1 those written in Settings were kept in its own file. They move over once, with the ids their days are kept under.
    func start() {
        let old = settings.values.routines
        do {
            if !old.isEmpty { try RoutineStore.keepCopy(of: file); try store.moveIn(old.map { .init(id: $0.id, name: $0.name, request: $0.request, dailyAt: $0.dailyAt, isOn: $0.isOn) }) }
            // Those it has already may have been changed when the list could not be written.
            if !old.isEmpty { try store.edit { l in for o in old { if let i = l.firstIndex(where: { $0.id == o.id }) { Self.take(o, &l[i]) } } } }
            isMoved = true
        } catch { shown = old; return }
        store.onChange = { [weak self] in Task { @MainActor in self?.show() } }
        show()
        if !old.isEmpty { try? saved(settings.values).write(to: file, options: .atomic) }      // or one deleted later would come back from there
    }
    func show() {
        guard isMoved else { return }
        if isUnsaved { changed(settings.values.routines); guard !isUnsaved else { return } }
        shown = store.routines.map { .init(id: $0.id, name: $0.name, request: $0.request, dailyAt: $0.dailyAt, isOn: $0.isOn, steps: $0.steps.count) }
        if settings.values.routines != shown { settings.values.routines = shown }
    }
    /// The user changed the list in Settings.
    func changed(_ new: [GlideUI.Routine]) {
        guard isMoved, new != shown || isUnsaved else { return }
        let old = shown
        do { try store.edit { l in
            l.removeAll { r in old.contains { $0.id == r.id } && !new.contains { $0.id == r.id } }
            for n in new where old.first(where: { $0.id == n.id }) != n {
                if let i = l.firstIndex(where: { $0.id == n.id }) { Self.take(n, &l[i]) } else { l.append(.init(id: n.id, name: n.name, request: n.request, dailyAt: n.dailyAt, isOn: n.isOn)) }
            }
        } } catch { let isNews = !isUnsaved || new != tried; isUnsaved = true; tried = new; if isNews { onTrouble() }; return }
        shown = new; isUnsaved = false
        if store.routines.map(\.id) != new.map(\.id) || store.routines.map(\.name) != new.map(\.name) { Task { self.show() } }      // a name was taken, or voice added one
    }
    private static func take(_ n: GlideUI.Routine, _ r: inout GlideBrain.Routine) {
        if r.request != n.request { r.steps = [] }      // the kept steps belong to the old words
        r.name = n.name; r.request = n.request; r.dailyAt = n.dailyAt; r.isOn = n.isOn
    }
    /// What goes into the settings file.
    func saved(_ v: GlideSettings.Values) throws -> Data { var v = v; if isMoved, !isUnsaved { v.routines = [] }; return try JSONEncoder().encode(v) }
}
