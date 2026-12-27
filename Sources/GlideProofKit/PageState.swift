import Foundation

/// Milliseconds since the Mac started. The same clock in every process, so the page's times and the scoreboard's can be compared.
public func nowMs() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }

/// What the test page shows. Plain data: the page itself knows nothing about the tasks.
public struct Scene: Codable, Sendable, Equatable {
    public enum Item: Codable, Sendable, Equatable {
        case text(String), field(String, value: String), box(String), menu(String, options: [String], value: String)
        /// `id` is what gets written down, so buttons with the same title can be told apart afterwards. The screen never says it.
        case button(String, id: String), line(String, button: String, id: String)
    }
    public let title: String, items: [Item]
    public init(_ title: String, _ items: [Item]) { self.title = title; self.items = items }

    /// What every control holds before anybody touches it.
    public var values: [String: String] {
        var v: [String: String] = [:]
        for i in items { switch i { case .field(let n, let x), .menu(let n, _, let x): v[n] = x; case .box(let n): v[n] = "off"; default: break } }
        return v
    }
}

/// What really happened to the page, read back from its own controls.
public struct PageState: Codable, Sendable, Equatable {
    /// A pressed button, with what the page held at that moment. Saving a form before filling it in is not the same as after.
    public struct Press: Codable, Sendable, Equatable {
        public let id: String, holding: [String: String]
        public init(_ id: String, holding: [String: String] = [:]) { self.id = id; self.holding = holding }
    }
    public struct Event: Codable, Sendable, Equatable { public let at: Double, what: String }
    public var ready = false, values: [String: String], pressed: [Press] = [], scroll = 0.0, events: [Event] = []
    public init(_ s: Scene) { values = s.values }
}

/// Keeps the state in a file that is replaced whole at every change.
public final class PageStore: @unchecked Sendable {
    private let lock = NSLock(), file: URL
    private var state: PageState
    private var noted = 0.0         // the scroll position last written down as an event
    public init(_ scene: Scene, file: URL) { state = PageState(scene); self.file = file }

    public func open() { change { $0.ready = true } }
    public func set(_ name: String, _ value: String) {
        change { s in guard s.values[name] != value else { return }; s.values[name] = value; s.events.append(.init(at: nowMs(), what: "\(name) = \(value)")) }
    }
    public func press(_ id: String) { change { $0.pressed.append(.init(id, holding: $0.values)); $0.events.append(.init(at: nowMs(), what: "pressed \(id)")) } }
    /// 0 is the top, 1 the very end.
    public func scroll(_ to: Double) {
        change { s in
            s.scroll = to
            if abs(to - noted) > 0.01 { noted = to; s.events.append(.init(at: nowMs(), what: "scrolled")) }
        }
    }
    private func change(_ f: (inout PageState) -> Void) {
        lock.withLock {
            let old = state; f(&state)
            if state != old, let d = try? JSONEncoder().encode(state) { try? d.write(to: file, options: .atomic) }
        }
    }
}
