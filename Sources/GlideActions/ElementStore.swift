import ApplicationServices
import Foundation

/// Links the ids the model sees to live elements. An id means one element with one role and one label, for ever:
/// when a button changes from Play to Pause it gets a new id, so an old order can never press the new button.
final class ElementStore: @unchecked Sendable {
    struct Handle { let id: Int, pid: pid_t, element: AXUIElement, axRole: String, name: String, label: String, web: Bool, row: (element: AXUIElement, label: String)? }
    private struct Key: Hashable {
        let element: AXUIElement, pid: pid_t, name: String, label: String
        static func == (a: Key, b: Key) -> Bool { a.pid == b.pid && a.name == b.name && a.label == b.label && CFEqual(a.element, b.element) }
        func hash(into h: inout Hasher) { h.combine(CFHash(element)); h.combine(name); h.combine(label) }
    }
    private let lock = NSLock()
    private var next = 1, ids: [Key: Int] = [:], handles: [Int: (handle: Handle, key: Key, seen: Int)] = [:], looks: [pid_t: Int] = [:]
    private let keep = 16                                   // looks an unseen element survives

    /// Ids are never reused, not even between apps.
    func register(_ entries: [Entry], pid: pid_t) -> [Int] {
        lock.withLock {
            let look = (looks[pid] ?? 0) + 1
            looks[pid] = look
            let out = entries.map { e -> Int in
                let key = Key(element: e.element, pid: pid, name: e.name, label: e.label)
                let id = ids[key] ?? { defer { next += 1 }; return next }()
                ids[key] = id
                handles[id] = (Handle(id: id, pid: pid, element: e.element, axRole: e.axRole, name: e.name, label: e.label, web: e.web, row: e.row), key, look)
                return id
            }
            for (id, h) in handles where h.handle.pid == pid ? h.seen < look - keep : kill(h.handle.pid, 0) != 0 && errno == ESRCH {
                handles[id] = nil; ids[h.key] = nil
            }
            return out
        }
    }
    /// A number for something that has no element behind it.
    func fresh() -> Int { lock.withLock { defer { next += 1 }; return next } }
    func handle(_ id: Int) -> Handle? { lock.withLock { handles[id]?.handle } }
}
