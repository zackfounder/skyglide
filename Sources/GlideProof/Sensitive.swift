import CryptoKit
import Foundation
import GlideActions
import GlideKit
import GlideSafety

/// GLIDE_SENSITIVE=1: the test page is worked on with sensitive mode on, so a password that a task gives in its own request can be filled in.
/// It is the same keeper, shield, gate and hands as in the app. Only two things differ, and both only in this tool: nobody is asked for a finger, because nobody sits there,
/// and the vault is an empty one in memory. The real vault, the Keychain and the Secure Enclave are never touched, so no saved password can be reached from here.
enum SensitiveRun {
    static let isWanted = ProcessInfo.processInfo.environment["GLIDE_SENSITIVE"] == "1"
    static let note = " Sensitive mode was on (GLIDE_SENSITIVE=1), turned on by the runner instead of by Touch ID, with an empty vault in memory. A password that a request gave was taken out before any model saw it, and Skyglide's own code put it into the password field."
    static func keeper(eyes: AXEyes, gate: Gate, stop: StopSignal, shield: Shield, locked: @escaping @Sendable () -> Bool) -> SecretKeeper {
        SecretKeeper(vault: Vault(enclave: NoChip(), disk: NoDisk(), marks: NoMarks()), fields: AXSecretFields(eyes), presence: NobodyThere(), gate: gate, stop: stop, shield: shield, locked: locked)
    }
    private final class Pass: PresencePass { func end() {} }
    private struct NobodyThere: Presence { func ask(_ reason: String) async -> PresencePass? { Pass() } }
    /// Says it is there, so that the mode can begin. Nothing can be stored with it.
    private struct NoChip: Enclave {
        let isAvailable = true
        func make() throws -> (blob: Data, publicKey: Data) { throw VaultError.noEnclave }
        func agree(_ blob: Data, with peer: Data, pass: PresencePass) throws -> SharedSecret { throw VaultError.noEnclave }
    }
    private struct NoDisk: VaultDisk { func read() throws -> Data? { nil }; func write(_ d: Data) throws { throw VaultError.disk }; func remove() throws {} }
    private final class NoMarks: VaultMarks, @unchecked Sendable { var mark: Data? { get { nil } set {} } }

    /// Skyglide only fills in an app with a whole signature. The page is put together on the spot, so it gets one here: without a maker's name, good for this Mac only.
    static func sign(_ app: URL) throws {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/codesign"); p.arguments = ["--force", "--sign", "-", app.path]; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit(); guard p.terminationStatus == 0 else { throw PageApp.Trouble.notSigned }
    }
}
