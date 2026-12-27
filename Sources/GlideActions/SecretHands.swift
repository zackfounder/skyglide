import AppKit
import ApplicationServices
import GlideKit

/// Puts a stored value straight into one field through Accessibility, and nowhere else. No key is pressed and the clipboard is never used,
/// so a window that comes to the front meanwhile gets nothing.
public final class AXSecretFields: SecretFields, @unchecked Sendable {
    private struct Held { let element: AXUIElement, web: Bool }
    private let eyes: AXEyes, queue = DispatchQueue(label: "glide.secret", qos: .userInitiated)
    private var held: [Int: Held] = [:], next = 1      // queue only
    private var seen: (window: AXUIElement, title: String, at: Double, map: FieldMap, boxes: [AXUIElement])?      // queue only
    public init(_ eyes: AXEyes) { self.eyes = eyes }
    private func run<T>(_ f: @escaping () -> T) async -> T { await withCheckedContinuation { c in queue.async { c.resume(returning: f()) } } }

    // MARK: Finding
    public func find(_ target: SecretTarget, in app: AppRef) async throws -> SecretSpot {
        try await run { Result { try self.findNow(target, app) } }.get()
    }
    private func findNow(_ target: SecretTarget, _ app: AppRef) throws -> SecretSpot {
        try eyes.verify(app)
        guard let window = AX.window(of: AX.app(app.pid)) else { throw SecretTrouble.noField }
        let e: AXUIElement
        switch target {
        case .element(let id):
            guard let h = eyes.store.handle(id), h.pid == app.pid else { throw SecretTrouble.noField }
            e = h.element
        case .password:
            let (all, whole) = Self.passwords(in: window, most: 2)
            if let no = Self.trouble(all.count, whole: whole) { throw no }
            guard let one = all.first else { throw SecretTrouble.noField }
            e = one
        }
        return try spot(e, window, app)
    }
    public func passwords(in app: AppRef) async throws -> [SecretSpot] {
        try await run { Result {
            try self.eyes.verify(app)
            guard let window = AX.window(of: AX.app(app.pid)) else { throw SecretTrouble.noField }
            let (all, whole) = Self.passwords(in: window, most: 3)
            if !whole, all.count < 3 { throw SecretTrouble.unsure }
            if all.isEmpty { throw SecretTrouble.noField }
            return try all.map { try self.spot($0, window, app) }
        } }.get()
    }
    /// Short on purpose: a request waits for it. The cursor is asked for every time, the rest of the window once in a while.
    /// Cut short in a browser, or anywhere a page was met, the answer is `unknown`, never `none`.
    public func asks(in app: AppRef) async -> PageAsk {
        await run {
            guard (try? self.eyes.verify(app)) != nil else { return .unknown }
            let root = AX.app(app.pid), cursor = AX.element(root, kAXFocusedUIElementAttribute)
            if let cursor, let raw = RawElement(cursor), raw.isSecure(label: raw.label()) { return .cursor }
            guard let window = AX.window(of: root) else { return .unknown }
            let now = ProcessInfo.processInfo.systemUptime, title = AX.string(window, kAXTitleAttribute) ?? ""
            if let s = self.seen, CFEqual(s.window, window), s.title == title, now - s.at < (s.map.web || !s.map.whole ? 3 : 30) { return s.map.asks(at: cursor.flatMap { c in s.boxes.firstIndex { CFEqual($0, c) } }) }
            let (map, boxes) = Self.map(window); self.seen = (window, title, now, map, boxes)
            return map.asks(at: cursor.flatMap { c in boxes.firstIndex { CFEqual($0, c) } })
        }
    }
    private static func map(_ window: AXUIElement) -> (FieldMap, [AXUIElement]) {
        var queue: [(e: AXUIElement, path: [Int], web: Bool)] = [(window, [], false)], i = 0, map = FieldMap(), boxes: [AXUIElement] = []
        let end = Date().addingTimeInterval(0.8), whole = AX.frame(window) ?? .infinite
        while i < queue.count, i < 6_000, Date() < end {
            defer { i += 1 }
            let q = queue[i]; guard let r = RawElement(q.e) else { continue }
            let web = q.web || r.role == "AXWebArea" && !AX.isBrowserUI(q.e); map.web = map.web || web
            let label = r.isTextInput || r.role == "AXSecureTextField" ? r.label() : "", secret = r.isSecure(label: label)
            if secret || r.isTextInput {
                if r.enabled, let f = r.frame, f.width > 20, f.height > 8, f.intersects(whole) { map.fields.append(.init(path: q.path, secret: secret, web: web, search: r.subrole == "AXSearchField" || label.lowercased().contains("search") || label.lowercased().contains("recherche"))); boxes.append(q.e) }
            } else { for (n, c) in r.children.enumerated() { queue.append((c, q.path + [n], web)) } }
        }
        map.whole = i >= queue.count; return (map, boxes)
    }
    public func page(of app: AppRef) async -> String {
        await run {
            guard (try? self.eyes.verify(app)) != nil, let window = AX.window(of: AX.app(app.pid)) else { return "" }
            var queue = [window], i = 0; let end = Date().addingTimeInterval(1)
            while i < queue.count, i < 4_000, Date() < end {
                defer { i += 1 }
                if AX.string(queue[i], kAXRoleAttribute) == "AXWebArea", !AX.isBrowserUI(queue[i]) { return AX.url(queue[i]) ?? "" }
                queue += AX.elements(queue[i], kAXChildrenAttribute)
            }
            return ""
        }
    }
    private func spot(_ e: AXUIElement, _ window: AXUIElement, _ app: AppRef) throws -> SecretSpot {
        guard let raw = RawElement(e), let way = Self.way(from: e, to: window) else { throw SecretTrouble.noField }      // not in the window in front
        let id = next; next += 1; if held.count > 40 { held = [:] }
        held[id] = Held(element: e, web: way.isWeb)
        return SecretSpot(id: id, app: app, window: AX.string(window, kAXTitleAttribute) ?? "", label: Self.name(raw), role: raw.role,
                          isSecure: raw.role == "AXSecureTextField" || raw.subrole == (kAXSecureTextFieldSubrole as String), isWeb: way.isWeb, pages: way.pages)
    }
    private static func name(_ r: RawElement) -> String { [r.label(), r.placeholder].filter { !$0.isEmpty }.joined(separator: " ") }
    /// Every page around the element, up to its window. Nil when the window is another one.
    private static func way(from e: AXUIElement, to window: AXUIElement) -> (pages: [String], isWeb: Bool)? {
        var at = e, pages: [String] = [], isWeb = false
        for _ in 0..<200 {
            if CFEqual(at, window) { return (pages, isWeb) }
            if AX.string(at, kAXRoleAttribute) == "AXWebArea", !AX.isBrowserUI(at) { isWeb = true; pages.append(AX.url(at) ?? "") }      // a page without an address stays in the list, as one nobody can trust
            guard let up = AX.element(at, kAXParentAttribute) else { return nil }
            at = up
        }
        return nil
    }
    /// One field is only the one that is meant when the whole window was searched.
    static func trouble(_ found: Int, whole: Bool) -> SecretTrouble? { found > 1 ? .manyFields : !whole ? .unsure : found == 0 ? .noField : nil }
    /// The password fields that can really be seen, and whether nothing was left out.
    private static func passwords(in window: AXUIElement, most: Int) -> ([AXUIElement], whole: Bool) {
        var out: [AXUIElement] = [], queue = [window], i = 0
        let end = Date().addingTimeInterval(3), whole = AX.frame(window) ?? .infinite
        while i < queue.count, i < 12_000, out.count < most, Date() < end {
            defer { i += 1 }
            guard let r = RawElement(queue[i]) else { continue }
            if r.role == "AXSecureTextField" || r.subrole == (kAXSecureTextFieldSubrole as String) {
                if r.enabled, let f = r.frame, f.width > 20, f.height > 8, f.intersects(whole) { out.append(r.element) }
            } else { queue += r.children }
        }
        return (out, i >= queue.count)
    }

    // MARK: Writing
    public func put(_ value: SecretBytes, in spot: SecretSpot, while holds: @escaping @Sendable () -> Bool) async -> SecretPut { await run { self.putNow(value, spot, holds) } }
    private func putNow(_ value: SecretBytes, _ spot: SecretSpot, _ holds: () -> Bool) -> SecretPut {
        guard let h = held[spot.id], let app = try? AX.app(eyesVerified(spot.app)), let window = AX.window(of: app) else { return .moved }
        let e = h.element
        func same() -> Bool { Self.way(from: e, to: window).map { $0.isWeb == spot.isWeb && Self.sites($0.pages) == Self.sites(spot.pages) } ?? false && AX.window(of: app).map { CFEqual($0, window) } == true }
        guard same(), let raw = RawElement(e), raw.role == spot.role, raw.isTextInput || raw.role == "AXSecureTextField" else { return .moved }
        let secure = raw.role == "AXSecureTextField" || raw.subrole == (kAXSecureTextFieldSubrole as String)
        // A field that shows what is in it was judged by its name, so the name has to be the same still.
        guard secure == spot.isSecure, secure || Self.name(raw) == spot.label else { return .moved }
        guard raw.enabled, AX.settable(e, kAXValueAttribute) else { return .untouched }
        // A web field takes a value only once it has the cursor. That stays inside the app and brings nothing to the front.
        if h.web { _ = AX.set(e, kAXFocusedAttribute, kCFBooleanTrue); _ = Self.wait(0.2) { AX.bool(e, kAXFocusedAttribute) == true } }
        guard same(), holds() else { return .moved }
        // The text and the message to the other app are the two copies that cannot be wiped.
        guard let t = value.text() else { return .untouched }
        switch Self.wrote(AX.set(e, kAXValueAttribute, t as CFString)) {
        case .no: return .untouched
        case .unsure: return empty(e)      // it may have arrived all the same, or still arrive before the emptying does
        case .yes: break
        }
        var ok = false
        _ = Self.wait(0.8) { ok = Self.holds(value, AX.string(e, kAXValueAttribute) ?? "", secure: secure); return ok }
        return ok ? .done : empty(e)
    }
    enum Wrote: Equatable { case yes, no, unsure }
    /// Only an answer that says so means nothing was written. No answer in time, or a failure without a reason, means nobody knows.
    static func wrote(_ e: AXError) -> Wrote { switch e { case .success: .yes; case .attributeUnsupported, .notImplemented, .apiDisabled, .illegalArgument, .invalidUIElement: .no; default: .unsure } }
    private func eyesVerified(_ a: AppRef) throws -> pid_t { try eyes.verify(a); return a.pid }
    private func empty(_ e: AXUIElement) -> SecretPut {
        _ = AX.set(e, kAXValueAttribute, "" as CFString); _ = Self.wait(0.4) { AX.string(e, kAXValueAttribute)?.isEmpty == true }
        return .wrong(emptied: AX.string(e, kAXValueAttribute)?.isEmpty == true)
    }
    private static func wait(_ s: Double, _ f: () -> Bool) -> Bool { let end = Date().addingTimeInterval(s); repeat { if f() { return true }; usleep(20_000) } while Date() < end; return f() }

    /// A password field answers in dots, so only their number is compared. Any other field is compared whole, and only the answer leaves here.
    static func holds(_ v: SecretBytes, _ shown: String, secure: Bool) -> Bool {
        guard secure else { return v.isSame(as: SecretBytes(shown)) }
        guard let t = v.text(), !shown.isEmpty else { return false }
        return [t.count, t.unicodeScalars.count, t.utf16.count].contains(shown.count) && (Set(shown).count == 1 || v.isSame(as: SecretBytes(shown)))
    }
    /// Scheme, host and port of each page. The path may change while a page is filled in, the site may not.
    static func sites(_ pages: [String]) -> [String] { pages.map { p in URLComponents(string: p).map { "\($0.scheme?.lowercased() ?? "")://\($0.host?.lowercased() ?? ""):\($0.port ?? 0)" } ?? "?" } }

    // MARK: Reading a new key
    public func read(_ spot: SecretSpot) async -> [SecretBytes] {
        await run {
            guard let h = self.held[spot.id], (try? self.eyes.verify(spot.app)) != nil, let raw = RawElement(h.element) else { return [] }
            var out = [AX.text(raw.value), raw.title, raw.desc].compactMap { $0 }, below = "", queue = raw.children, i = 0
            while i < queue.count, i < 80 { if let r = RawElement(queue[i]) { if r.role == "AXStaticText" { below += AX.text(r.value) ?? "" } else { queue += r.children } }; i += 1 }
            out.append(below)
            var seen = Set<String>(); return out.filter { !$0.isEmpty && $0.utf8.count <= 8192 && seen.insert($0).inserted }.map { SecretBytes($0) }
        }
    }
}
