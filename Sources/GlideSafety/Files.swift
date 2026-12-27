import Foundation
import GlideKit

/// Where file actions may happen. Every path is resolved first, so a link or ".." cannot lead elsewhere.
public struct FilePolicy: Sendable {
    let home: String, normal: [String]
    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, folders: [String] = ["Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music"]) {
        self.home = FilePolicy.real(home.path) ?? home.path
        normal = folders.map { (FilePolicy.real(home.path) ?? home.path) + "/" + $0 }
    }
    enum Zone { case normal, root, outside, forbidden }

    static func real(_ p: String) -> String? { guard let r = realpath(p, nil) else { return nil }; defer { free(r) }; return String(cString: r) }

    /// `item` keeps the last part as it is: trashing a link removes the link, not what it points to.
    func resolve(_ raw: String, item: Bool = false) -> (path: String, zone: Zone)? {
        guard !raw.isEmpty, raw.count < 1000, !raw.unicodeScalars.contains(where: { Fold.isInvisible($0) || $0.value == 10 || $0.value == 13 || $0.value == 9 }) else { return nil }
        var p = raw
        if p == "~" { p = home } else if p.hasPrefix("~/") { p = home + p.dropFirst(1) }
        guard p.hasPrefix("/"), !p.split(separator: "/").contains("..") else { return nil }
        p = "/" + p.split(separator: "/").filter { $0 != "." }.joined(separator: "/")
        var tail: [String] = [], head = p
        if item, head != "/" { tail = [(head as NSString).lastPathComponent]; head = (head as NSString).deletingLastPathComponent }
        while true {
            if let r = FilePolicy.real(head) { head = r; break }
            var st = stat(); if lstat(head, &st) == 0 { return nil }          // a broken link
            tail.insert((head as NSString).lastPathComponent, at: 0); head = (head as NSString).deletingLastPathComponent
        }
        let full = tail.isEmpty ? head : (head == "/" ? "/" : head + "/") + tail.filter { $0 != "." }.joined(separator: "/")
        return (full, zone(full))
    }
    private func zone(_ path: String) -> Zone {
        // The disk ignores case and accents forms, so the check does too.
        func norm(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased() }
        let p = norm(path), h = norm(home)
        guard p == h || p.hasPrefix(h + "/") else { return p.hasPrefix("/volumes/") ? .outside : .forbidden }
        let parts = p.dropFirst(h.count).split(separator: "/")
        if parts.contains(where: { $0.hasPrefix(".") }) || parts.first == "library" || parts.contains(where: { $0.hasSuffix(".photoslibrary") || $0.hasSuffix(".keychain-db") }) { return .forbidden }
        if normal.contains(where: { norm($0) == p }) || p == h { return .root }
        return normal.contains { p.hasPrefix(norm($0) + "/") } ? .normal : .outside
    }

    static let no = Assessment.refuse(Refusal.both("I do not touch hidden, system or library folders. Do this one yourself in the Finder.", "Je ne touche pas aux dossiers cachés, système ou Bibliothèque. Faites-le vous-même dans le Finder."))
    static let bad = Assessment.refuse(Refusal.both("I could not find that folder. Say where it is, for example \u{201C}Invoices in Documents\u{201D}.", "Je n’ai pas trouvé ce dossier. Dites où il est, par exemple «\u{202F}Factures dans Documents\u{202F}»."))

    func matches(_ pattern: String, in dir: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { fnmatch(pattern, $0, 0) == 0 && !$0.hasPrefix(".") }.sorted()
    }
    func move(_ pattern: String, _ from: String, _ to: String, careful: Bool) -> Assessment {
        guard !pattern.isEmpty, !pattern.contains("/"), !pattern.contains(".."), !pattern.hasPrefix("."), !pattern.unicodeScalars.contains(where: { $0.value < 32 }) else { return .refuse(Refusal.both("I can’t use that file name. Say the name alone, or a kind of file such as \u{201C}all PDFs\u{201D}.", "Je ne peux pas utiliser ce nom de fichier. Dites le nom seul, ou un type comme «\u{202F}tous les PDF\u{202F}».")) }
        guard let a = resolve(from), let b = resolve(to) else { return FilePolicy.bad }
        if a.zone == .forbidden || b.zone == .forbidden { return FilePolicy.no }
        let names = matches(pattern, in: a.path)
        var why: [String] = []
        if a.zone == .outside || b.zone == .outside { why.append("This is outside your usual folders.") }
        if names.count > 50 { why.append("This moves \(names.count) files.") }
        if names.contains(where: { Fold($0).deceptive }) { why.append("A file name contains hidden characters.") }
        var dir: ObjCBool = false
        let isDir = FileManager.default.fileExists(atPath: b.path, isDirectory: &dir) && dir.boolValue
        if isDir ? names.contains(where: { FileManager.default.fileExists(atPath: b.path + "/" + $0) }) : FileManager.default.fileExists(atPath: b.path) { why.append("A file with the same name is already there.") }
        return why.isEmpty && !careful ? .safe : .ask(.files, why)
    }
    func newFolder(_ p: String) -> Assessment {
        guard let a = resolve(p) else { return FilePolicy.bad }
        switch a.zone { case .forbidden: return FilePolicy.no; case .outside: return .ask(.files, ["This is outside your usual folders."]); default: return .safe }
    }
    func trash(_ p: String) -> Assessment {
        guard let a = resolve(p, item: true) else { return FilePolicy.bad }
        switch a.zone {
        case .forbidden: return FilePolicy.no
        case .root: return .refuse(Refusal.both("I do not delete a main folder such as Documents. Name what should go inside it.", "Je ne supprime pas un dossier principal comme Documents. Nommez ce qui doit partir à l’intérieur."))
        case .outside: return .ask(.delete, ["This is outside your usual folders."])
        case .normal: return .ask(.delete, Fold((a.path as NSString).lastPathComponent).deceptive ? ["This file name contains hidden characters."] : [])
        }
    }
    /// What the disk says now, so a swap between the question and the answer is noticed.
    func facts(_ path: String, item: Bool = false) -> String {
        guard let r = resolve(path, item: item) else { return "none" }
        var st = stat(); guard lstat(r.path, &st) == 0 else { return r.path + "|missing" }
        return "\(r.path)|\(st.st_ino)|\(st.st_size)|\(st.st_mtimespec.tv_sec)"
    }
}
