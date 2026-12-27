import CryptoKit
import Foundation
import GlideKit
import IOKit
import LocalAuthentication
import Security

// MARK: What the vault stands on, behind small protocols so that no test ever asks for a finger
/// Proof that the user is here. Holds only until `end`.
public protocol PresencePass: AnyObject, Sendable { func end() }
public protocol Presence: Sendable {
    /// Shows the system's own question for Touch ID or the Mac password. Nil when the user says no.
    func ask(_ reason: String) async -> PresencePass?
}
/// The part of the chip that keeps a key nobody can take out, not even Skyglide.
public protocol Enclave: Sendable {
    var isAvailable: Bool { get }
    /// A new key. `blob` only works in this very chip.
    func make() throws -> (blob: Data, publicKey: Data)
    /// `blob` has to be byte for byte what `make` gave on this Mac. A chip that is handed a damaged one can take the whole Mac down, so the caller checks first.
    func agree(_ blob: Data, with peer: Data, pass: PresencePass) throws -> SharedSecret
}
public protocol VaultDisk: Sendable {
    /// Nil when there is no file.
    func read() throws -> Data?
    func write(_ d: Data) throws
    func remove() throws
}
/// Remembers, outside the vault file, which file was the newest.
public protocol VaultMarks: AnyObject, Sendable { var mark: Data? { get set } }

public enum VaultError: Error, Sendable, Equatable {
    case noEnclave
    /// Someone or something changed the file, or it belongs to another Mac.
    case damaged
    /// The file is whole, but it is not the newest one Skyglide wrote.
    case older
    /// Skyglide's settings know nothing of this vault: they were restored or lost, or the file came from somewhere else. Its key never goes to the chip.
    case unknown
    /// The user's presence no longer holds, or was not given.
    case locked
    case unsafeFile, notFound, nameTaken, wrongPlace, full, disk
}

/// Passwords and keys, each sealed by itself with AES-GCM. The key for that comes out of the Secure Enclave of this Mac and needs the user's presence every time it is worked out.
/// Nothing in the file can be read without it: not the values, not the names, not the places. Only how many there are and about how long.
public final class Vault: @unchecked Sendable {
    struct Entry: Codable, Equatable { var id: UUID, name: String, kind: SecretKind, places: [SecretPlace], version: Int, added: Date
        var item: SecretItem { SecretItem(id: id, name: name, kind: kind, places: places, added: added) } }
    struct Index: Codable { var generation: Int, entries: [Entry], sums: [String: Data] }
    /// `mac`: which Mac wrote it. `sum`: over everything else in the file, so damage is seen without the chip.
    struct File: Codable { var format = 2; var id: UUID, key: Data, peer: Data, mac: Data, index: Data, values: [String: Data], sum = Data() }
    /// `key`, `size`: the blob exactly as the chip gave it out. Only that one may ever go back to the chip.
    struct Mark: Codable { var vault: UUID, key: Data, size: Int, mac: Data, sums: [Data], proof = Data() }
    static let limit = 200

    private let enclave: Enclave, disk: VaultDisk, marks: VaultMarks, now: @Sendable () -> Date, machine: @Sendable () -> Data?, lock = NSLock()
    public init(enclave: Enclave = ChipEnclave(), disk: VaultDisk, marks: VaultMarks, machine: @escaping @Sendable () -> Data? = { Machine.tag }, now: @escaping @Sendable () -> Date = { Date() }) { self.enclave = enclave; self.disk = disk; self.marks = marks; self.machine = machine; self.now = now }
    public static var standard: Vault { Vault(disk: FileDisk(Edition.current.data.appendingPathComponent("Vault/vault.json")), marks: DefaultsMarks()) }

    public var canStore: Bool { enclave.isAvailable }
    /// Without opening it. A file that cannot be read still counts as one.
    public var exists: Bool { lock.withLock { do { return try disk.read() != nil } catch { return true } } }

    /// Skyglide knows of a vault, but its file is not there any more.
    public var isMissing: Bool { !exists && marks.mark != nil }

    // MARK: Before the chip
    /// Whether the vault may be opened at all. Never touches the chip, so it can be asked before the user is.
    public func check(acceptOlder: Bool = false) throws { try lock.withLock { if let d = try disk.read() { _ = try checked(d, age: !acceptOlder) } } }
    /// The file, only when it is whole, was written on this Mac, and holds the very blob the chip gave out, by what Skyglide's settings remember.
    /// A changed key blob handed to a real Secure Enclave can bring down the whole Mac, so nothing below here runs for a file that fails.
    private func checked(_ d: Data, age: Bool) throws -> File {
        guard let f = try? JSONDecoder().decode(File.self, from: d), f.format == 2, !f.key.isEmpty, f.peer.count == 65, f.sum == Self.sum(f), let here = Self.mac(machine(), f.id), f.mac == here else { throw VaultError.damaged }
        guard let m = marks.mark.flatMap({ try? JSONDecoder().decode(Mark.self, from: $0) }), m.vault == f.id, m.mac == f.mac, m.size == f.key.count, m.key == Self.hash(f.key) else { throw VaultError.unknown }
        if age, !m.sums.contains(Self.hash(d)) { throw VaultError.older }
        return f
    }
    static func hash(_ d: Data) -> Data { Data(SHA256.hash(data: d)) }
    /// Over the parts, not over the JSON, so another way of writing JSON changes nothing.
    static func sum(_ f: File) -> Data { hash(bind([text("skyglide file 1"), text(String(f.format)), text(f.id.uuidString), f.key, f.peer, f.mac, f.index] + f.values.sorted { $0.key < $1.key }.flatMap { [text($0.key), $0.value] })) }
    private static func mac(_ machine: Data?, _ vault: UUID) -> Data? { machine.map { hash(bind([text("skyglide mac 1"), text(vault.uuidString), $0])) } }

    // MARK: Reading
    public func items(_ pass: PresencePass) throws -> [SecretItem] { try lock.withLock { try open(pass)?.index.entries.map(\.item) ?? [] } }
    /// The value, only for a place it is bound to.
    public func value(_ id: UUID, for place: SecretPlace, _ pass: PresencePass) throws -> SecretBytes {
        try lock.withLock {
            guard let o = try open(pass), let e = o.index.entries.first(where: { $0.id == id }) else { throw VaultError.notFound }
            guard e.places.contains(place) else { throw VaultError.wrongPlace }
            return try unseal(e, o)
        }
    }
    /// For the user's own eyes, in Skyglide's own window.
    public func reveal(_ id: UUID, _ pass: PresencePass) throws -> SecretBytes {
        try lock.withLock { guard let o = try open(pass), let e = o.index.entries.first(where: { $0.id == id }) else { throw VaultError.notFound }; return try unseal(e, o) }
    }
    /// Every value once, for the shield. Each is wiped before the next one is opened.
    public func each(_ pass: PresencePass, _ f: (SecretBytes) -> Void) throws {
        try lock.withLock { guard let o = try open(pass) else { return }; for e in o.index.entries { f(try unseal(e, o)) } }
    }

    // MARK: Changing
    @discardableResult public func add(_ name: String, kind: SecretKind, places: [SecretPlace], value: SecretBytes, _ pass: PresencePass) throws -> SecretItem {
        try lock.withLock {
            guard enclave.isAvailable else { throw VaultError.noEnclave }
            var o = try open(pass) ?? start(pass)
            guard !o.index.entries.contains(where: { Fold($0.name).text == Fold(name).text }) else { throw VaultError.nameTaken }
            guard o.index.entries.count < Self.limit else { throw VaultError.full }
            let e = Entry(id: UUID(), name: name, kind: kind, places: places, version: 1, added: now())
            try seal(value, e, &o); o.index.entries.append(e); try save(&o); return e.item
        }
    }
    /// One more place. The value is sealed again, because its places are part of the seal.
    public func allow(_ place: SecretPlace, for id: UUID, _ pass: PresencePass) throws {
        try lock.withLock {
            guard var o = try open(pass), let i = o.index.entries.firstIndex(where: { $0.id == id }) else { throw VaultError.notFound }
            var e = o.index.entries[i]; if e.places.contains(place) { return }
            let v = try unseal(e, o)
            e.places.append(place); e.version += 1
            try seal(v, e, &o); o.index.entries[i] = e; try save(&o)
        }
    }
    public func remove(_ id: UUID, _ pass: PresencePass) throws {
        try lock.withLock {
            guard var o = try open(pass), o.index.entries.contains(where: { $0.id == id }) else { throw VaultError.notFound }
            o.index.entries.removeAll { $0.id == id }; o.index.sums[id.uuidString] = nil; o.file.values[id.uuidString] = nil; try save(&o)
        }
    }
    /// Works without a pass, so a damaged vault can always be thrown away. Without its file the key in the chip opens nothing.
    public func removeAll() throws { try lock.withLock { do { try disk.remove() } catch { throw VaultError.disk }; marks.mark = nil } }
    /// The user was told that this is an older copy and wants to go on with it. Only for a vault the settings know: its key is still the one the chip gave out.
    public func acceptOlder(_ pass: PresencePass) throws { try lock.withLock { guard var o = try open(pass, checkingAge: false) else { throw VaultError.notFound }; try save(&o) } }

    // MARK: Sealing
    /// `at`: the file as it was read, nil for a new vault.
    private struct Opened { var file: File, index: Index, root: SymmetricKey, at: Data? }
    static func bind(_ parts: [Data]) -> Data { parts.reduce(into: Data()) { d, p in withUnsafeBytes(of: UInt64(p.count).bigEndian) { d.append(contentsOf: $0) }; d.append(p) } }
    private static func text(_ s: String) -> Data { Data(s.utf8) }
    static func sorted<T: Encodable>(_ v: T) throws -> Data { let e = JSONEncoder(); e.outputFormatting = .sortedKeys; return try e.encode(v) }
    /// Name, kind, places and version belong to the seal of a value, so none of them can be changed or swapped by itself.
    private static func bound(_ e: Entry, _ f: File) throws -> Data { bind([text("skyglide value 1"), text(f.id.uuidString), text(e.id.uuidString), text(e.name), text(e.kind.rawValue), try sorted(e.places), text(String(e.version))]) }
    private static func bound(_ f: File) -> Data { bind([text("skyglide index 1"), text(String(f.format)), text(f.id.uuidString), f.key, f.peer, f.mac]) }
    private static func said(_ m: Mark) -> Data { bind([text(m.vault.uuidString), m.key, text(String(m.size)), m.mac] + m.sums) }
    private static func part(_ root: SymmetricKey, _ what: String) -> SymmetricKey { HKDF<SHA256>.expand(pseudoRandomKey: root, info: text(what), outputByteCount: 32) }
    private static func valueKey(_ root: SymmetricKey, _ e: Entry) -> SymmetricKey { part(root, "value \(e.id.uuidString) \(e.version)") }

    /// Only for a file that `checked` let through, or for a key the chip made a moment ago.
    private func root(_ f: File, _ pass: PresencePass) throws -> SymmetricKey {
        let s = try enclave.agree(f.key, with: f.peer, pass: pass)
        return s.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(f.id.uuidString.utf8), sharedInfo: Self.bind([Self.text("skyglide vault 1"), f.key, f.peer]), outputByteCount: 32)
    }
    private func start(_ pass: PresencePass) throws -> Opened {
        let id = UUID(); guard let mac = Self.mac(machine(), id) else { throw VaultError.disk }
        let k = try enclave.make(), once = P256.KeyAgreement.PrivateKey()      // its private half is gone when this function ends
        let f = File(id: id, key: k.blob, peer: once.publicKey.x963Representation, mac: mac, index: Data(), values: [:])
        return Opened(file: f, index: Index(generation: 0, entries: [], sums: [:]), root: try root(f, pass), at: nil)
    }
    private func open(_ pass: PresencePass, checkingAge: Bool = true) throws -> Opened? {
        guard let d = try disk.read() else { return nil }
        let f = try checked(d, age: checkingAge), r = try root(f, pass)
        guard let box = try? AES.GCM.SealedBox(combined: f.index), let clear = try? AES.GCM.open(box, using: Self.part(r, "index"), authenticating: Self.bound(f)), let index = try? JSONDecoder().decode(Index.self, from: clear) else { throw VaultError.damaged }
        // Exactly the values the index knows, each byte for byte.
        guard Set(f.values.keys) == Set(index.entries.map(\.id.uuidString)), index.sums.count == f.values.count, f.values.allSatisfy({ index.sums[$0.key] == Data(SHA256.hash(data: $0.value)) }) else { throw VaultError.damaged }
        if checkingAge {
            // Now that there is a key: the mark itself was written by Skyglide.
            guard let m = marks.mark.flatMap({ try? JSONDecoder().decode(Mark.self, from: $0) }), m.sums.contains(Self.hash(d)), HMAC<SHA256>.isValidAuthenticationCode(m.proof, authenticating: Self.said(m), using: Self.part(r, "mark")) else { throw VaultError.older }
        }
        return Opened(file: f, index: index, root: r, at: Self.hash(d))
    }
    private func seal(_ v: SecretBytes, _ e: Entry, _ o: inout Opened) throws {
        guard let box = try? v.with({ try AES.GCM.seal($0, using: Self.valueKey(o.root, e), authenticating: Self.bound(e, o.file)) }), let c = box.combined else { throw VaultError.damaged }
        o.file.values[e.id.uuidString] = c; o.index.sums[e.id.uuidString] = Data(SHA256.hash(data: c))
    }
    private func unseal(_ e: Entry, _ o: Opened) throws -> SecretBytes {
        guard let c = o.file.values[e.id.uuidString], let box = try? AES.GCM.SealedBox(combined: c), var clear = try? AES.GCM.open(box, using: Self.valueKey(o.root, e), authenticating: Self.bound(e, o.file)) else { throw VaultError.damaged }
        return SecretBytes(taking: &clear)
    }
    private func save(_ o: inout Opened) throws {
        o.index.generation += 1
        guard let c = try AES.GCM.seal(Self.sorted(o.index), using: Self.part(o.root, "index"), authenticating: Self.bound(o.file)).combined else { throw VaultError.damaged }
        o.file.index = c; o.file.sum = Self.sum(o.file)
        let d = try Self.sorted(o.file), new = Self.hash(d)
        // Both count while the file is being replaced, so a crash in between loses nothing.
        let before = marks.mark
        try mark([o.at, new].compactMap { $0 }, o)
        do { try disk.write(d) } catch { marks.mark = before; throw VaultError.disk }
        try mark([new], o); o.at = new
    }
    private func mark(_ sums: [Data], _ o: Opened) throws {
        var m = Mark(vault: o.file.id, key: Self.hash(o.file.key), size: o.file.key.count, mac: o.file.mac, sums: sums)
        m.proof = Data(HMAC<SHA256>.authenticationCode(for: Self.said(m), using: Self.part(o.root, "mark"))); marks.mark = try Self.sorted(m)
    }
}

// MARK: The real ones
/// A finger, the watch or the Mac password, asked for by macOS itself. Skyglide never sees which.
final class ContextPass: PresencePass, @unchecked Sendable { let context: LAContext; init(_ c: LAContext) { context = c }; func end() { context.invalidate() } }
public struct SystemPresence: Presence {
    public init() {}
    public func ask(_ reason: String) async -> PresencePass? {
        guard let a = try? ChipEnclave.access(presence: true) else { return nil }
        let c = LAContext(); c.localizedReason = reason
        do { return try await c.evaluateAccessControl(a, operation: .useKeyKeyExchange, localizedReason: reason) ? ContextPass(c) : nil } catch { c.invalidate(); return nil }
    }
}
/// Which Mac this is, as one hash: its hardware and the disk of the user's folder. After a Mac was erased or its files moved to another one, the chip no longer knows the old keys, and this no longer matches.
public enum Machine {
    public static let tag: Data? = {
        let s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice")); guard s != 0 else { return nil }
        defer { IOObjectRelease(s) }
        guard let id = IORegistryEntryCreateCFProperty(s, kIOPlatformUUIDKey as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String, !id.isEmpty,
              let disk = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString else { return nil }
        return Data(SHA256.hash(data: Data("skyglide machine 1 \(id) \(disk)".utf8)))
    }()
}
/// The chip itself, and nothing else. Behind a protocol so that every rule in front of it can be tested without it.
protocol RawChip: Sendable {
    var isAvailable: Bool { get }
    func make() throws -> (blob: Data, publicKey: Data)
    func agree(_ blob: Data, with peer: P256.KeyAgreement.PublicKey, pass: PresencePass) throws -> SharedSecret
}
/// CryptoKit's keys in the Secure Enclave. They need no entitlement and no keychain: the chip hands out a sealed blob that only this same chip can use.
/// Only `ChipEnclave` may call this, never with anything but an unchanged blob of this chip. See "The lesson about damaged keys" in docs/SENSITIVE.md.
private struct SecureChip: RawChip {
    /// Only a test turns this off, so that it never makes a question appear.
    let presence: Bool
    var isAvailable: Bool { SecureEnclave.isAvailable }
    func make() throws -> (blob: Data, publicKey: Data) {
        let k = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: ChipEnclave.access(presence: presence))
        return (k.dataRepresentation, k.publicKey.x963Representation)
    }
    func agree(_ blob: Data, with peer: P256.KeyAgreement.PublicKey, pass: PresencePass) throws -> SharedSecret {
        guard let k = try? SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: blob, authenticationContext: (pass as? ContextPass)?.context) else { throw VaultError.damaged }
        do { return try k.sharedSecretFromKeyAgreement(with: peer) } catch { throw VaultError.locked }
    }
}
/// The chip with its last line of defence. Whatever the caller has checked, the chip's own blob travels in a cover with its length and a hash that also names this Mac.
/// A cover that is not whole, or not from here, is refused before the chip hears of it.
public struct ChipEnclave: Enclave {
    private let chip: any RawChip, machine: @Sendable () -> Data?
    public init() { self.init(presence: true) }
    init(presence: Bool) { self.init(SecureChip(presence: presence)) }
    init(_ c: any RawChip, machine: @escaping @Sendable () -> Data? = { Machine.tag }) { chip = c; self.machine = machine }
    public var isAvailable: Bool { chip.isAvailable }
    static func access(presence: Bool) throws -> SecAccessControl {
        guard let a = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, presence ? [.privateKeyUsage, .userPresence] : .privateKeyUsage, nil) else { throw VaultError.noEnclave }
        return a
    }

    private static let sign = Data("skyglide chip key 1\n".utf8), sizes = 32...16_384
    private static func seal(_ raw: Data, _ machine: Data) -> Data { Vault.hash(Vault.bind([sign, machine, raw])) }
    private static func length(_ n: Int) -> Data { withUnsafeBytes(of: UInt32(n).bigEndian) { Data($0) } }
    static func cover(_ raw: Data, _ machine: Data?) -> Data? { machine.flatMap { sizes.contains(raw.count) ? sign + length(raw.count) + seal(raw, $0) + raw : nil } }
    /// The chip's own blob, or nil when so much as one bit is not as it was.
    static func uncover(_ blob: Data, _ machine: Data?) -> Data? {
        let b = Data(blob), head = sign.count + 4 + 32
        guard let machine, sizes.contains(b.count - head), b.prefix(sign.count) == sign, b[sign.count..<(sign.count + 4)] == length(b.count - head) else { return nil }
        let raw = Data(b[head...]); return Data(b[(sign.count + 4)..<head]) == seal(raw, machine) ? raw : nil
    }
    public func make() throws -> (blob: Data, publicKey: Data) {
        guard isAvailable, let here = machine() else { throw VaultError.noEnclave }
        let k = try chip.make(); guard let c = Self.cover(k.blob, here) else { throw VaultError.noEnclave }
        return (c, k.publicKey)
    }
    public func agree(_ blob: Data, with peer: Data, pass: PresencePass) throws -> SharedSecret {
        guard let raw = Self.uncover(blob, machine()), let p = try? P256.KeyAgreement.PublicKey(x963Representation: peer) else { throw VaultError.damaged }
        guard isAvailable else { throw VaultError.noEnclave }
        return try chip.agree(raw, with: p, pass: pass)
    }
}
/// One file for its owner only, left out of backups. A link, a file of someone else or one that others may read is refused.
public struct FileDisk: VaultDisk {
    let url: URL
    public init(_ u: URL) { url = u }
    public func read() throws -> Data? {
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { if errno == ENOENT { return nil }; throw VaultError.unsafeFile }
        let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true); var s = stat()
        guard fstat(fd, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_uid == getuid(), s.st_mode & 0o077 == 0, s.st_nlink == 1, s.st_size < 4_000_000 else { throw VaultError.unsafeFile }
        guard let d = try? h.readToEnd() else { throw VaultError.disk }
        return d
    }
    public func write(_ d: Data) throws {
        try Private.write(d, to: url)
        var folder = url.deletingLastPathComponent(), v = URLResourceValues(); v.isExcludedFromBackup = true
        guard chmod(folder.path, 0o700) == 0 else { throw VaultError.disk }
        var file = url; try? file.setResourceValues(v); try? folder.setResourceValues(v)
    }
    public func remove() throws { if unlink(url.path) != 0, errno != ENOENT { throw VaultError.disk } }
}
/// In the app's own settings, so putting back an old vault file alone does not go unnoticed.
public final class DefaultsMarks: VaultMarks, @unchecked Sendable {
    private let store: UserDefaults, key: String
    public init(_ d: UserDefaults = .standard, key: String = "vaultMark") { store = d; self.key = key }
    public var mark: Data? { get { store.data(forKey: key) } set { if let newValue { store.set(newValue, forKey: key) } else { store.removeObject(forKey: key) } } }
}
