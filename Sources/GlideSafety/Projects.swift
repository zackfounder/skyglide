import Darwin
import Foundation
import GlideKit

/// Looking at a project with git can start a program that the project itself names in its settings, or fetch what is missing from the network.
/// So the settings of the project the terminal stands in are read first, and only one that holds nothing but the usual lines counts as plain.
enum Projects {
    /// The folders in which the shells of this terminal stand. Nil when that is not sure: no shell was found, or one is somewhere else, as with ssh or tmux.
    static func folders(of app: Int32) -> [URL]? {
        var out: [URL] = [], left = children(app), seen = 0
        while let p = left.popLast() {
            seen += 1; guard seen <= 200 else { return nil }
            let n = name(p)
            if ["ssh", "mosh", "mosh-client", "tmux", "screen", "zellij", "docker", "podman", "kubectl", "sudo", "su", "et", "telnet"].contains(where: { n == $0 || n.hasPrefix($0 + ":") }) { return nil }
            if ["zsh", "bash", "sh", "fish", "dash", "ksh", "tcsh", "nu"].contains(n) { guard let f = folder(p) else { return nil }; out.append(f) }
            left += children(p)
        }
        return out.isEmpty ? nil : out
    }
    private static func children(_ p: Int32) -> [Int32] {
        var ids = [Int32](repeating: 0, count: 256); let n = proc_listchildpids(p, &ids, Int32(ids.count * MemoryLayout<Int32>.size)); return n > 0 ? ids.prefix(Int(n)).filter { $0 > 0 } : []
    }
    private static func name(_ p: Int32) -> String { var b = [CChar](repeating: 0, count: 256); return proc_name(p, &b, 256) > 0 ? String(cString: b).lowercased() : "" }
    private static func folder(_ p: Int32) -> URL? {
        var i = proc_vnodepathinfo(); let size = Int32(MemoryLayout<proc_vnodepathinfo>.size); guard proc_pidinfo(p, PROC_PIDVNODEPATHINFO, 0, &i, size) == size else { return nil }
        let path = withUnsafePointer(to: &i.pvi_cdir.vip_path) { $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) } }
        return path.hasPrefix("/") ? URL(fileURLWithPath: path) : nil
    }

    static func arePlain(_ folders: [URL]?) -> Bool { folders.map { $0.allSatisfy(isPlain) } ?? false }
    /// True for a folder without git too: there git only says that nothing is there.
    static func isPlain(_ folder: URL) -> Bool {
        let fm = FileManager.default; var at = folder.resolvingSymlinksInPath().standardizedFileURL
        for _ in 0..<60 {
            let git = at.appendingPathComponent(".git"); var isFolder: ObjCBool = false
            if fm.fileExists(atPath: git.path, isDirectory: &isFolder) {
                if isFolder.boolValue { return isPlain(git: git, own: git) }
                // A second working folder of a project, or a part kept elsewhere: the file says where.
                guard let t = read(git), t.hasPrefix("gitdir: ") else { return false }
                let own = URL(fileURLWithPath: t.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines), relativeTo: at.appendingPathComponent("x").deletingLastPathComponent()).standardizedFileURL
                guard let c = read(own.appendingPathComponent("commondir")) else { return false }
                return isPlain(git: URL(fileURLWithPath: c.trimmingCharacters(in: .whitespacesAndNewlines), relativeTo: own.appendingPathComponent("x").deletingLastPathComponent()).standardizedFileURL, own: own)
            }
            // The inside of a repository without a working folder has its settings right there.
            if fm.fileExists(atPath: at.appendingPathComponent("HEAD").path), fm.fileExists(atPath: at.appendingPathComponent("objects").path) { return false }
            if at.path == "/" { return true }
            at.deleteLastPathComponent()
        }
        return false
    }
    private static func read(_ f: URL) -> String? { guard let d = try? Data(contentsOf: f), d.count < 200_000 else { return nil }; return String(data: d, encoding: .utf8) }
    private static func isPlain(git: URL, own: URL) -> Bool {
        let fm = FileManager.default
        guard let t = read(git.appendingPathComponent("config")), usual(t) else { return false }
        // Parts of other projects bring settings of their own, and this hook runs when the list of files is brought up to date.
        if fm.fileExists(atPath: git.appendingPathComponent("modules").path) || fm.fileExists(atPath: git.appendingPathComponent("hooks/post-index-change").path) { return false }
        for f in Set([git, own]) { let w = f.appendingPathComponent("config.worktree"); if fm.fileExists(atPath: w.path), !(read(w).map(usual) ?? false) { return false } }
        return true
    }
    private static let kept: [String: Set<String>] = [
        "core": ["repositoryformatversion", "filemode", "bare", "logallrefupdates", "ignorecase", "precomposeunicode", "symlinks", "autocrlf", "eol", "quotepath"], "remote": ["url", "fetch", "pushurl", "tagopt", "prune", "gh-resolved"],
        "extensions": ["worktreeconfig"], "lfs": ["repositoryformatversion"], "init": ["defaultbranch"], "user": ["name", "email"], "pull": ["rebase", "ff"], "push": ["default", "autosetupremote"], "fetch": ["prune"], "color": ["ui"],
    ]
    /// Every line is one of those git writes itself. An `include`, a filter, a pager, a partial clone and anything else is not.
    static func usual(_ config: String) -> Bool {
        var section = ""
        for raw in config.components(separatedBy: .newlines) {
            let l = raw.trimmingCharacters(in: .whitespaces); if l.isEmpty || l.hasPrefix("#") || l.hasPrefix(";") { continue }
            if l.hasSuffix("\\") { return false }
            if l.hasPrefix("[") {
                guard l.hasSuffix("]"), l.filter({ $0 == "]" }).count == 1 else { return false }
                section = l.dropFirst().prefix { $0.isLetter }.lowercased(); let next = l.dropFirst(1 + section.count).first
                guard kept[section] != nil || section == "branch", next == "]" || next == " " else { return false }; continue
            }
            let key = l.prefix { $0.isLetter || $0.isNumber || $0 == "-" }.lowercased()
            guard section == "branch" || kept[section]?.contains(key) == true else { return false }
        }
        return true
    }
}
