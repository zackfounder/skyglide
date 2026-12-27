import Foundation

/// The bytes of one password or key. Kept out of swap, wiped when nobody needs them any more, and never printed.
/// What cannot be promised: Swift strings and messages to other apps make copies that nobody can wipe.
public final class SecretBytes: @unchecked Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    private let base: UnsafeMutableRawBufferPointer
    public let count: Int
    public init(count: Int, _ fill: (UnsafeMutableRawBufferPointer) -> Void) {
        self.count = count; base = .allocate(byteCount: max(1, count), alignment: 16)
        _ = memset_s(base.baseAddress, base.count, 0, base.count); _ = mlock(base.baseAddress, base.count)
        if count > 0 { fill(UnsafeMutableRawBufferPointer(rebasing: base[0..<count])) }
    }
    public convenience init(_ text: String) { let u = text.utf8; self.init(count: u.count) { $0.copyBytes(from: u) } }
    /// Takes the bytes over and wipes where they came from.
    public convenience init(taking d: inout Data) { self.init(count: d.count) { _ = d.copyBytes(to: $0) }; d.resetBytes(in: d.startIndex..<d.endIndex); d = Data() }
    deinit { _ = memset_s(base.baseAddress, base.count, 0, base.count); _ = munlock(base.baseAddress, base.count); base.deallocate() }
    public func with<T>(_ f: (UnsafeRawBufferPointer) throws -> T) rethrows -> T { try f(UnsafeRawBufferPointer(rebasing: base[0..<count])) }
    /// A string for the one place that needs one. Keep it as short as possible.
    public func text() -> String? { with { String(bytes: $0, encoding: .utf8) } }
    /// Compared without stopping early, so time tells nothing.
    public func isSame(as o: SecretBytes) -> Bool {
        guard count == o.count else { return false }
        return with { a in o.with { b in var d: UInt8 = 0; for i in 0..<count { d |= a[i] ^ b[i] }; return d == 0 } }
    }
    public var description: String { Shield.gone }
    public var debugDescription: String { Shield.gone }
    public var customMirror: Mirror { Mirror(self, children: []) }
}

/// Where a value may be used: one exact web host over https, or one exact app, known by its signature and not by its name alone.
public enum SecretPlace: Codable, Hashable, Sendable {
    case host(String)
    case app(bundleID: String, name: String, signature: String)

    /// "vercel.com" or a whole https address. Nil for anything else: http, a number address, a port, letters outside a to z that could be a look alike.
    public init?(address: String) {
        var t = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.contains("://") { t = "https://" + t }
        guard let h = Self.host(of: t) else { return nil }
        self = .host(h)
    }
    /// A page that comes from this very Mac, with its port, since another port is another program. Only for a password given for one request, never for a stored one.
    public static func local(_ url: String) -> String? {
        guard url.utf8.allSatisfy({ $0 > 32 && $0 < 127 }), !url.contains("\\"), let c = URLComponents(string: url), c.user == nil, c.password == nil else { return nil }
        if c.scheme?.lowercased() == "file" { return (c.host ?? "").isEmpty || c.host == "localhost" ? "file://" + c.path : nil }
        guard ["http", "https"].contains(c.scheme?.lowercased() ?? ""), let h = c.host?.lowercased(), ["localhost", "127.0.0.1", "[::1]", "::1"].contains(h) || h.range(of: "^([a-z0-9-]+\\.)+localhost$", options: .regularExpression) != nil else { return nil }
        return h + (c.port.map { ":\($0)" } ?? "")
    }
    /// The host of a real address, only over https and only when it is plain.
    public static func host(of url: String) -> String? {
        guard url.utf8.allSatisfy({ $0 > 32 && $0 < 127 }), !url.contains("\\"), let c = URLComponents(string: url), c.scheme?.lowercased() == "https", c.user == nil, c.password == nil, c.port == nil || c.port == 443,
              let h = c.host?.lowercased(), h.count <= 253, h.range(of: "^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z][a-z0-9-]*[a-z0-9]$", options: .regularExpression) != nil,
              !h.split(separator: ".").contains(where: { $0.hasPrefix("xn--") }) else { return nil }
        return h
    }
    /// For a card. An app chooses its own name, so its identifier stands beside it.
    public var detail: String { switch self { case .host(let h): h; case .app(let b, let n, _): "\(n) (\(b))" } }
    public var name: String { switch self { case .host(let h): h; case .app(_, let n, _): n } }
}

public enum SecretKind: String, Codable, Sendable { case password, key }

/// What the user sees of a stored value: everything but the value.
public struct SecretItem: Sendable, Identifiable, Equatable {
    public let id: UUID, name: String, kind: SecretKind, places: [SecretPlace], added: Date
    public init(id: UUID, name: String, kind: SecretKind, places: [SecretPlace], added: Date) { self.id = id; self.name = name; self.kind = kind; self.places = places; self.added = added }
}

/// How the model names the field: an item of the latest screen, or the one password field of the page, which is never on any list.
public enum SecretTarget: Sendable, Equatable { case element(Int), password }

/// One field that was found, with what the browser or the app itself says about it.
public struct SecretSpot: Sendable, Equatable {
    /// The field belongs to a page. Every page around it, from the field to the window, in that order, as full addresses.
    public let pages: [String], isWeb: Bool
    public let app: AppRef, window: String, label: String, role: String
    /// Shows dots.
    public let isSecure: Bool
    /// Under this number the hands remember the field.
    public let id: Int
    public init(id: Int, app: AppRef, window: String, label: String, role: String, isSecure: Bool, isWeb: Bool, pages: [String]) {
        self.id = id; self.app = app; self.window = window; self.label = label; self.role = role; self.isSecure = isSecure; self.isWeb = isWeb; self.pages = pages
    }
}
public enum SecretPut: Sendable, Equatable {
    case done
    /// Nothing was written.
    case untouched
    /// Something else than the value was in the field at the end. It was emptied, or could not be.
    case wrong(emptied: Bool)
    /// The page or the app changed since the field was found. Nothing was written.
    case moved
}
/// Hands for one thing only: a value into or out of one field, straight to that field. No keys, no clipboard, no mouse.
public protocol SecretFields: Sendable {
    /// Throws a GlideError, or `SecretTrouble` when there is no such field or more than one.
    func find(_ target: SecretTarget, in app: AppRef) async throws -> SecretSpot
    /// `holds` is asked right before the value goes in. When it says no, nothing is written and the answer is `moved`.
    func put(_ value: SecretBytes, in spot: SecretSpot, while holds: @escaping @Sendable () -> Bool) async -> SecretPut
    /// The words the item itself holds, each by itself.
    func read(_ spot: SecretSpot) async -> [SecretBytes]
    /// Every password field of the window in front, three at most. Throws like `find`, and never leaves one out silently.
    func passwords(in app: AppRef) async throws -> [SecretSpot]
    /// The address of the page in the window in front, or empty when it shows none.
    func page(of app: AppRef) async -> String
    /// Whether the window in front has a field for a password, also one that shows its letters but is called so by the page.
    func asks(in app: AppRef) async -> PageAsk
}
public extension SecretFields { func asks(in app: AppRef) async -> PageAsk { ((try? await passwords(in: app)) ?? []).isEmpty ? .none : .field }; func passwords(in app: AppRef) async throws -> [SecretSpot] { [try await find(.password, in: app)] }; func page(of app: AppRef) async -> String { "" } }
public enum SecretTrouble: Error, Sendable, Equatable {
    case noField, manyFields, notAField
    /// The search was cut short, so there may be more fields than were found.
    case unsure
}

/// How a step with a stored value ended, in words that never hold it.
public enum SecretStep: Sendable, Equatable {
    /// For the list of steps, "Filled Vercel password on vercel.com".
    case did(String)
    /// For the user. The task ends.
    case refused(String)
    /// For the model. It may look and try again.
    case again(String)
}
/// Whether the page or window in front asks for a password.
public enum PageAsk: Sendable, Equatable {
    case none
    /// There is a field for one, but in another form than others on the same page, and the cursor is in neither.
    case elsewhere
    /// There is a field for one, in the only form or in the one with the cursor.
    case field
    /// And the cursor is in it.
    case cursor
    /// Nobody could look to the end. Counts like a field for a password.
    case unknown
}
/// What became of a password that stood in the request itself.
public enum GivenSecret: Sendable, Equatable {
    /// There was none.
    case none
    /// Taken out and kept for this one request.
    case ready
    /// Taken out and thrown away, with the reason for the user.
    case refused(String)
}
/// Stored passwords and keys, for the agent. It gives names and takes names, never values.
public protocol SecretKeeping: AnyObject, Sendable {
    /// What the model has to know for this request, or empty: only while sensitive mode is on, and only for the user's own words.
    func hint(for request: Request) -> String
    func fill(_ name: String, _ target: SecretTarget, app: AppRef?, request: Request) async -> SecretStep
    /// Moves a key that a page shows into the vault.
    func take(_ name: String, _ element: Int, app: AppRef?, request: Request) async -> SecretStep
    /// These words are for sensitive mode itself and may hold a password said by mistake, so no model gets them, not even while the user is still talking.
    func keepsBack(_ said: String) -> Bool
    /// The task with these requests has ended, however it ended: a new key is no longer awaited.
    func over(_ requests: Set<UUID>)
    /// The saved names the user's own words speak of. Names only, and only while sensitive mode is on. `fill` checks everything again.
    func names(in words: String, for request: Request) -> [String]
    /// A model wrote these words, on a button.
    func distrusts(_ request: Request) -> Bool
    /// The same request without the password the user gave in it, or in answer to `question`. Everything after this only sees `Shield.gone` in its place. Asking twice changes nothing.
    func receive(_ request: Request, question: String) -> Request
    func given(_ request: Request) -> GivenSecret
    /// Looks once whether the page in front asks for a password, when only that tells if the request holds one. Call it before `receive`.
    func look(_ request: Request, in front: @Sendable () async -> AppRef?) async
    /// While the user still talks: looks at the page if these words depend on it, and answers whether `keepsBack` may now say something else.
    func glance(_ said: String, in front: @Sendable () async -> AppRef?) async -> Bool
    /// The request is over, whatever it held.
    func ended(_ request: UUID)
    /// Where the user was when the request began. Only the first answer counts. The password may go there, or to a site the request names.
    func began(_ request: Request, in front: AppRef?) async
    /// Like `keepsBack`, for words that may answer a question or are not finished yet. Everything that leaves while the user still talks asks this one.
    func keepsBack(_ said: String, question: String) -> Bool
}
public extension SecretKeeping { func glance(_ said: String, in front: @Sendable () async -> AppRef?) async -> Bool { false }; func ended(_ request: UUID) {}; func names(in words: String, for request: Request) -> [String] { [] }; func keepsBack(_ said: String) -> Bool { false }; func distrusts(_ request: Request) -> Bool { false }; func over(_ requests: Set<UUID>) {}
    func receive(_ request: Request, question: String) -> Request { request }; func given(_ request: Request) -> GivenSecret { .none }; func began(_ request: Request, in front: AppRef?) async {}; func look(_ request: Request, in front: @Sendable () async -> AppRef?) async {}
    func keepsBack(_ said: String, question: String) -> Bool { keepsBack(said) }
}
