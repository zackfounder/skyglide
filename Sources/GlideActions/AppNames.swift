import Foundation

/// Every name people use for an app: on disk, in its Info.plist, and its English and French names whatever the system language is.
enum AppNames {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: Set<String>] = [:]

    static func all(_ app: URL) -> Set<String> {
        if let hit = lock.withLock({ cache[app.path] }) { return hit }
        func plist(_ path: String) -> [String: Any] { (NSDictionary(contentsOfFile: app.path + "/Contents/" + path) as? [String: Any]) ?? [:] }
        func names(_ d: [String: Any]) -> [String] { ["CFBundleDisplayName", "CFBundleName"].compactMap { d[$0] as? String } }
        var out = [app.deletingPathExtension().lastPathComponent, FileManager.default.displayName(atPath: app.path)] + names(plist("Info.plist"))
        let table = plist("Resources/InfoPlist.loctable")
        for l in ["en", "fr"] { out += names(table[l] as? [String: Any] ?? [:]) + names(plist("Resources/\(l).lproj/InfoPlist.strings")) }
        let set = Set(out.map { AXEyes.fold($0.hasSuffix(".app") ? String($0.dropLast(4)) : $0) }.filter { !$0.isEmpty })
        lock.withLock { cache[app.path] = set }
        return set
    }
}
