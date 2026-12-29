import Foundation

/// Which copy of the app this is. Written into Info.plist when it is built. A copy that says nothing is the maker's own, with everything as it always was.
/// The public copy works with the person's own API key, keeps its files in a folder of its own, and reads nobody's personal context.
public struct Edition: Sendable, Equatable {
    public let isPublic: Bool, canSignIn: Bool, folder: String, bundleID: String, version: String
    /// The first letters of the commit it was built from, with a + when something was not committed. Empty when nobody wrote it down.
    public let commit: String
    public static let current = Edition(Bundle.main.infoDictionary ?? [:])
    public init(_ info: [String: Any] = [:]) {
        isPublic = info["SkyglideEdition"] as? String == "public"
        canSignIn = info["SkyglideSignIn"] as? String == "yes"      // see docs/CONNECT.md
        let f = info["SkyglideFolder"] as? String ?? "", plain = !f.isEmpty && f.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        folder = plain ? f : isPublic ? "Skyglide" : "Glide"
        bundleID = info["CFBundleIdentifier"] as? String ?? "local.glide.mac"; version = info["CFBundleShortVersionString"] as? String ?? "0"
        let c = info["SkyglideCommit"] as? String ?? ""; commit = c.range(of: "^[0-9a-f]{7,12}\\+?$", options: .regularExpression) != nil ? c : ""
    }
    /// Settings, logs and the private socket.
    public var data: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(folder) }
}
