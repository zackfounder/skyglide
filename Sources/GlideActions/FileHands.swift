import Foundation
import GlideKit

/// Decides which paths Skyglide may touch. Allow list: the home folder, other volumes and /Users/Shared, minus the private parts.
struct PathGuard: Sendable {
    let home: URL, extraRoots: [URL]
    init(home: URL = FileManager.default.homeDirectoryForCurrentUser, extraRoots: [URL] = []) {
        self.home = URL(fileURLWithPath: Self.real(home.path) ?? home.path)
        self.extraRoots = extraRoots.map { URL(fileURLWithPath: Self.real($0.path) ?? $0.path) }
    }

    static func real(_ path: String) -> String? {
        guard let p = realpath(path, nil) else { return nil }
        defer { free(p) }
        return String(cString: p)
    }

    /// - Parameter followLast: false when we move or trash the item itself, so a link is handled as a link and its target is left alone.
    func resolve(_ raw: String, followLast: Bool) throws -> URL {
        var path = raw.trimmingCharacters(in: .whitespaces)
        if path == "~" { path = home.path } else if path.hasPrefix("~/") { path = home.path + path.dropFirst(1) }
        guard path.hasPrefix("/"), !path.contains("\0") else { throw GlideError.unsupported("Use a full path: \(raw)") }
        let parts = path.split(separator: "/").map(String.init).filter { $0 != "." }
        guard !parts.contains("..") else { throw GlideError.unsupported("Path not allowed: \(raw)") }
        let clean = "/" + parts.joined(separator: "/")
        let url: URL
        if followLast, let r = Self.real(clean) { url = URL(fileURLWithPath: r) } else {
            guard let last = parts.last, let parent = Self.real((clean as NSString).deletingLastPathComponent) else { throw GlideError.notFound("Folder for \(raw)") }
            // A dangling link must not pass for a free name.
            if followLast, (try? FileManager.default.destinationOfSymbolicLink(atPath: clean)) != nil { throw GlideError.unsupported("Broken link: \(raw)") }
            url = URL(fileURLWithPath: parent).appendingPathComponent(last)
        }
        try check(url, raw)
        return url
    }

    /// `url` has its links resolved already. Names are compared without case because the disk usually ignores case.
    private func check(_ url: URL, _ raw: String) throws {
        let no = GlideError.unsupported("Skyglide does not touch this place: \(raw)")
        let parts = url.path.split(separator: "/").map(String.init)
        func inside(_ root: URL) -> [String]? {
            let r = root.path.split(separator: "/").map { $0.lowercased() }
            return parts.count >= r.count && Array(parts.prefix(r.count)).map({ $0.lowercased() }) == r ? Array(parts.dropFirst(r.count)) : nil
        }
        let rest: [String]
        if let r = extraRoots.lazy.compactMap(inside).first { rest = r }
        else if let r = inside(home) {
            if r.first?.lowercased() == "library" { throw no }
            rest = r
        } else if let r = inside(URL(fileURLWithPath: "/Users/Shared")) { rest = r }
        else if let r = inside(URL(fileURLWithPath: "/Volumes")), let volume = r.first, !volume.hasPrefix(".") {
            rest = Array(r.dropFirst())
            if let top = rest.first?.lowercased(), ["system", "library", "private", "usr", "bin", "sbin", "applications", "users"].contains(top) { throw no }
        } else { throw no }
        if rest.contains(where: { $0.hasPrefix(".") }) { throw no }
        let packages: Set = ["app", "photoslibrary", "musiclibrary", "tvlibrary", "imovielibrary", "bundle", "framework"]
        if rest.dropLast().contains(where: { packages.contains(($0 as NSString).pathExtension.lowercased()) }) { throw no }
    }

    /// Home, volume roots and the standard folders can hold things but can never be moved or trashed themselves.
    func isFixed(_ url: URL) -> Bool {
        let p = url.path.lowercased(), h = home.path.lowercased()
        if p == h || p == "/users/shared" || extraRoots.contains(where: { $0.path.lowercased() == p }) { return true }
        let parent = (p as NSString).deletingLastPathComponent
        if parent == "/volumes" { return true }
        return parent == h && ["desktop", "documents", "downloads", "movies", "music", "pictures", "public", "sites", "applications"].contains((p as NSString).lastPathComponent)
    }
}

/// The inode, so undo only ever touches the very item we moved or made.
struct FileID: Equatable, Sendable {
    let device: dev_t, inode: ino_t
    init?(_ url: URL) {
        var s = stat()
        guard lstat(url.path, &s) == 0 else { return nil }
        device = s.st_dev; inode = s.st_ino
    }
}

enum FileUndo: Sendable {
    struct Move: Sendable { let from: URL, to: URL, id: FileID? }
    case moves([Move], verb: String), folder(URL, FileID?)
}

struct FileHands: @unchecked Sendable {
    let paths: PathGuard
    private let fm = FileManager.default
    init(paths: PathGuard) { self.paths = paths }

    private func exists(_ u: URL) -> Bool { FileID(u) != nil }          // lstat: a broken link still occupies its name
    private func isFolder(_ u: URL) -> Bool { var d: ObjCBool = false; return fm.fileExists(atPath: u.path, isDirectory: &d) && d.boolValue }

    /// Moves everything or nothing. `stopped` is asked between files.
    func move(pattern: String, from: String, to: String, stopped: () -> Bool) throws -> (ActionResult, FileUndo?) {
        guard !pattern.isEmpty, !pattern.contains("/"), pattern != "..", !pattern.hasPrefix(".") else { throw GlideError.unsupported("File name or pattern not allowed: \(pattern)") }
        let source = try paths.resolve(from, followLast: true)
        guard isFolder(source) else { throw GlideError.notFound("Folder \(from)") }
        let wanted = pattern.precomposedStringWithCanonicalMapping
        let names = try fm.contentsOfDirectory(atPath: source.path).filter { name in
            !name.hasPrefix(".") && (name.precomposedStringWithCanonicalMapping == wanted
                || fnmatch(wanted, name.precomposedStringWithCanonicalMapping, FNM_PERIOD | FNM_CASEFOLD) == 0)
        }.sorted()

        let target = try paths.resolve(to, followLast: true)
        var rename = false
        if !isFolder(target) {
            // One exact file to a new name with the same extension is a rename. Anything else needs a real folder, so a typo cannot rename a file.
            let exact = names.count == 1 && names[0].precomposedStringWithCanonicalMapping.lowercased() == wanted.lowercased()
            let ext = (pattern as NSString).pathExtension.lowercased()
            if exists(target) { return (ActionResult(ok: false, summary: "Nothing moved. \(target.lastPathComponent) already exists", canUndo: false), nil) }
            guard exact, !ext.isEmpty, target.pathExtension.lowercased() == ext else { throw GlideError.notFound("Folder \(to)") }
            rename = true
        }

        var plan: [(URL, URL)] = []
        for n in names {
            let a = source.appendingPathComponent(n), b = rename ? target : target.appendingPathComponent(n)
            if a.path == target.path { continue }                         // "*" must not try to move the destination into itself
            if a.path == b.path { return (ActionResult(ok: false, summary: "Already in \(target.lastPathComponent)", canUndo: false), nil) }
            guard !paths.isFixed(a) else { throw GlideError.unsupported("Skyglide does not move \(n)") }
            guard !(target.path + "/").hasPrefix(a.path + "/") else { throw GlideError.unsupported("A folder cannot move into itself") }
            _ = try paths.resolve(a.path, followLast: false)              // the source may sit in ~, where Library also matches "*"
            if exists(b) { return (ActionResult(ok: false, summary: "Nothing moved. \(b.lastPathComponent) already exists in \(b.deletingLastPathComponent().lastPathComponent)", canUndo: false), nil) }
            plan.append((a, b))
        }
        guard !plan.isEmpty else { throw GlideError.notFound("\(pattern) in \(from)") }

        var done: [FileUndo.Move] = []
        for (a, b) in plan {
            if stopped() { return (ActionResult(ok: false, summary: "Stopped after \(done.count) of \(plan.count) files", canUndo: !done.isEmpty), done.isEmpty ? nil : .moves(done, verb: "move")) }
            do {
                // Asked again right before each move: a folder could have been swapped for a link meanwhile.
                guard try paths.resolve(a.path, followLast: false) == a, try paths.resolve(b.path, followLast: false) == b else { throw GlideError.unsupported("The folder changed") }
                try fm.moveItem(at: a, to: b); done.append(.init(from: a, to: b, id: FileID(b)))
            } catch {
                let back = done.reversed().filter { !exists($0.from) && (try? fm.moveItem(at: $0.to, to: $0.from)) != nil }.count
                let left = back < done.count ? " \(done.count - back) files stayed in the new place." : ""
                return (ActionResult(ok: false, summary: "Could not move \(a.lastPathComponent). Nothing else was moved.\(left)", canUndo: false), nil)
            }
        }
        let what = done.count == 1 ? done[0].from.lastPathComponent : "\(done.count) files"
        let ok = done.allSatisfy { exists($0.to) && !exists($0.from) }
        return (ActionResult(ok: ok, summary: rename ? "Renamed \(what) to \(target.lastPathComponent)" : "Moved \(what) to \(target.lastPathComponent)", canUndo: true), .moves(done, verb: "move"))
    }

    func newFolder(_ path: String) throws -> (ActionResult, FileUndo?) {
        let u = try paths.resolve(path, followLast: false)
        if exists(u) { return (ActionResult(ok: false, summary: "\(u.lastPathComponent) already exists", canUndo: false), nil) }
        try fm.createDirectory(at: u, withIntermediateDirectories: false)
        return (ActionResult(ok: isFolder(u), summary: "Made the folder \(u.lastPathComponent)", canUndo: true), .folder(u, FileID(u)))
    }

    func trash(_ path: String) throws -> (ActionResult, FileUndo?) {
        let u = try paths.resolve(path, followLast: false)
        guard let id = FileID(u) else { throw GlideError.notFound(path) }
        guard !paths.isFixed(u) else { throw GlideError.unsupported("Skyglide does not move \(u.lastPathComponent) to the Trash") }
        var out: NSURL?
        do { try fm.trashItem(at: u, resultingItemURL: &out) } catch {
            // Some disks have no Trash. Deleting for good is never the answer.
            return (ActionResult(ok: false, summary: "Could not move \(u.lastPathComponent) to the Trash. Nothing was deleted.", canUndo: false), nil)
        }
        let where_ = out as URL?
        return (ActionResult(ok: !exists(u), summary: "Moved \(u.lastPathComponent) to the Trash", canUndo: where_ != nil), where_.map { .moves([.init(from: u, to: $0, id: id)], verb: "trash") })
    }

    /// Also returns what is still left to undo, so a half finished undo can be tried again.
    func undo(_ u: FileUndo) -> (ActionResult, FileUndo?) {
        switch u {
        case .folder(let url, let id):
            guard let id, FileID(url) == id else { return (ActionResult(ok: false, summary: "The folder \(url.lastPathComponent) is not there any more", canUndo: false), u) }
            // rmdir only removes an empty folder, in one step.
            let ok = rmdir(url.path) == 0
            return (ActionResult(ok: ok, summary: ok ? "Removed the folder \(url.lastPathComponent)" : "\(url.lastPathComponent) is not empty, so it stays", canUndo: false), ok ? nil : u)
        case .moves(let moves, let verb):
            let left = moves.reversed().filter { m in
                guard let id = m.id, FileID(m.to) == id, !exists(m.from) else { return true }
                return (try? fm.moveItem(at: m.to, to: m.from)) == nil
            }
            let what = moves.count == 1 ? moves[0].from.lastPathComponent : "\(moves.count - left.count) of \(moves.count) files"
            if left.isEmpty { return (ActionResult(ok: true, summary: verb == "trash" ? "Took \(what) out of the Trash" : "Moved \(what) back", canUndo: false), nil) }
            return (ActionResult(ok: false, summary: moves.count == 1 ? "Could not put \(what) back. It is at \(moves[0].to.path)" : "Put back \(what). The others changed or their place is taken.", canUndo: false),
                    .moves(left.reversed(), verb: verb))
        }
    }
}
