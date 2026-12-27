import Foundation
import GlideKit
import Security

/// Where the person's API key is kept. The app writes it nowhere else.
public protocol KeyStore: Sendable {
    func read() -> String?
    func save(_ key: String) throws
    func remove() throws
}
/// One entry in the login keychain of this Mac. It never syncs, and macOS asks before another app may read it.
public struct KeychainKeyStore: KeyStore {
    public struct Problem: Error { public let status: OSStatus }
    let service: String
    public init(service: String = Edition.current.bundleID + ".anthropic-api-key") { self.service = service }
    var place: [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "api-key", kSecAttrSynchronizable: false] }
    public func read() -> String? {
        var out: CFTypeRef?
        guard SecItemCopyMatching(place.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    public func save(_ key: String) throws {
        let data: [CFString: Any] = [kSecValueData: Data(key.utf8)]
        var s = SecItemUpdate(place as CFDictionary, data as CFDictionary)
        if s == errSecItemNotFound { s = SecItemAdd(place.merging(data) { $1 }.merging([kSecAttrLabel: "Skyglide, Anthropic API key"]) { $1 } as CFDictionary, nil) }
        guard s == errSecSuccess else { throw Problem(status: s) }
    }
    public func remove() throws { let s = SecItemDelete(place as CFDictionary); guard s == errSecSuccess || s == errSecItemNotFound else { throw Problem(status: s) } }
}
