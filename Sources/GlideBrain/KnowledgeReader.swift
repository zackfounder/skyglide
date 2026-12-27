import AppKit
import Compression
import Foundation
import GlideKit
import PDFKit

/// One readable thing: a note, a page of a table, a chat. `key` is its place inside the source.
struct KnowledgeDoc: Equatable { var key: String, title: String, text: String, at: Date?, isTable = false }

/// Turns files into plain text. It only ever reads, follows no links and writes nothing to the disk, an archive included.
enum KnowledgeReader {
    static let texts: Set<String> = ["md", "markdown", "mdown", "txt", "text", "org", "rst"], tables: Set<String> = ["csv", "tsv"], pages: Set<String> = ["html", "htm"], words: Set<String> = ["docx", "doc", "rtf", "odt"]
    static let exports: Set<String> = ["conversations.json", "memories.json", "projects.json"]
    static func isReadable(_ name: String) -> Bool {
        let n = name.lowercased(), e = (n as NSString).pathExtension
        return texts.contains(e) || tables.contains(e) || pages.contains(e) || words.contains(e) || e == "pdf" || exports.contains(n)
    }
    static let largestText = 5_000_000, largestFile = 60_000_000, largestExport = 1_000_000_000

    /// The bytes of a plain file. Never through a link, never a file that would first have to come from a cloud.
    static func bytes(_ path: String, most: Int) -> Data? {
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK); guard fd >= 0 else { return nil }
        let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true); var st = stat()
        guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_flags & 0x4000_0000 == 0, st.st_size <= most else { return nil }
        guard st.st_size > 20_000_000 else { return try? h.readToEnd() ?? Data() }
        // Large exports are mapped, not copied.
        guard let p = mmap(nil, Int(st.st_size), PROT_READ, MAP_PRIVATE, fd, 0), p != MAP_FAILED else { return nil }
        return Data(bytesNoCopy: p, count: Int(st.st_size), deallocator: .unmap)
    }

    /// Nil: it cannot be read here. Empty: it holds nothing.
    static func read(_ data: Data, name: String, key: String, at: Date?) -> [KnowledgeDoc]? {
        let e = (name as NSString).pathExtension.lowercased(), title = tidyName((name as NSString).deletingPathExtension)
        func one(_ t: String, table: Bool = false) -> [KnowledgeDoc] { t.contains { !$0.isWhitespace } ? [KnowledgeDoc(key: key, title: title, text: t, at: at, isTable: table)] : [] }
        if exports.contains(name.lowercased()) { return ClaudeExport.docs(data, key: key) }
        if texts.contains(e) { guard data.count <= largestText, let t = decode(data) else { return nil }; return one(e.hasPrefix("m") ? markdown(t) : t) }
        if tables.contains(e) { guard data.count <= largestText, let t = decode(data) else { return nil }; return one(table(t, tab: e == "tsv"), table: true) }
        if pages.contains(e) { guard data.count <= largestText, let t = decode(data) else { return nil }; return one(html(t)) }
        if e == "pdf" {
            guard let d = PDFDocument(data: data), !d.isLocked else { return nil }
            var out = ""; for i in 0..<min(d.pageCount, 400) { autoreleasepool { if let s = d.page(at: i)?.string, !s.isEmpty { out += (d.pageCount > 1 ? "# Page \(i + 1)\n" : "") + s + "\n" } } }
            return out.contains { $0.isLetter } ? one(out) : nil            // a scan has no text in it
        }
        if words.contains(e) {
            let type: NSAttributedString.DocumentType = e == "docx" ? .officeOpenXML : e == "doc" ? .docFormat : e == "odt" ? .openDocument : .rtf
            guard let s = try? NSAttributedString(data: data, options: [.documentType: type], documentAttributes: nil) else { return nil }
            return one(s.string.replacingOccurrences(of: "\u{2028}", with: "\n").replacingOccurrences(of: "\u{FFFC}", with: ""))
        }
        return nil
    }

    static func decode(_ d: Data) -> String? {
        if d.starts(with: [0xFF, 0xFE]) || d.starts(with: [0xFE, 0xFF]) { return String(data: d, encoding: .utf16) }
        guard !d.prefix(4_000).contains(0) else { return nil }
        let s = String(data: d, encoding: .utf8) ?? String(data: d, encoding: .windowsCP1252)
        return s.map { $0.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").replacingOccurrences(of: "\u{FEFF}", with: "") }
    }
    private static func rx(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: o) }
    private static func swap(_ s: String, _ r: NSRegularExpression, _ t: String) -> String { r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: t) }

    /// Notion adds a long number to the name of every file.
    private static let notion = rx("[ _-]?[0-9a-f]{32}(?=$|/)|\\s[0-9a-f]{8}-[0-9a-f-]{27}$")
    static func tidyName(_ s: String) -> String { let t = swap(s, notion, "").replacingOccurrences(of: "_all", with: "").trimmingCharacters(in: .whitespaces); return t.isEmpty ? s : String(t.prefix(120)) }

    private static let wikiNamed = rx("!?\\[\\[[^\\]|\\n]*\\|([^\\]\\n]*)\\]\\]"), wiki = rx("!?\\[\\[([^\\]\\n]*)\\]\\]"), picture = rx("!\\[([^\\]\\n]*)\\]\\([^)\\n]*\\)"), link = rx("\\[([^\\]\\n]*)\\]\\(([^)\\n]*)\\)"), marks = rx("(?<!\\w)(\\*\\*|__|~~|==)(?=\\S)|(?<=\\S)(\\*\\*|__|~~|==)(?!\\w)"), comment = rx("%%.*?%%|<!--.*?-->", .dotMatchesLineSeparators)
    static func markdown(_ s: String) -> String {
        var t = s
        // The head of a note is kept as lines of its own, such as "birthday: 3 May". Only the fences go.
        if t.hasPrefix("---\n"), let end = t.dropFirst(4).range(of: "\n---") { t = t[t.index(t.startIndex, offsetBy: 4)..<end.lowerBound] + "\n" + t[end.upperBound...] }
        if t.contains("%%") || t.contains("<!--") { t = swap(t, comment, "") }
        if t.contains("[") {
            t = swap(swap(swap(t, wikiNamed, "$1"), wiki, "$1"), picture, "$1")
            t = swap(t, link, "$1")
        }
        return swap(t, marks, "")
    }
    private static let gone = rx("<(script|style|head|svg|noscript|template)\\b.*?</\\1\\s*>|<!--.*?-->", [.caseInsensitive, .dotMatchesLineSeparators]), breaks = rx("</?(?:p|div|br|li|tr|h[1-6]|section|article|table|ul|ol|blockquote|pre)\\b[^>]*>", .caseInsensitive), cells = rx("</t[dh]>", .caseInsensitive), headings = rx("<h[1-3]\\b[^>]*>", .caseInsensitive), tags = rx("<[^>]{1,2000}>"), blank = rx("[ \\t\u{A0}]+"), lines = rx("\\n\\s*\\n\\s*\\n+")
    static func html(_ s: String) -> String {
        var t = swap(s, gone, " "); t = t.replacingOccurrences(of: "\n", with: " ")
        t = swap(swap(swap(swap(t, headings, "\n\n# "), cells, "  "), breaks, "\n"), tags, "")
        for (a, b) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&#x27;", "'"), ("&rsquo;", "\u{2019}"), ("&eacute;", "é"), ("&egrave;", "è"), ("&agrave;", "à"), ("&euro;", "€"), ("&amp;", "&")] { t = t.replacingOccurrences(of: a, with: b) }
        return swap(swap(t, blank, " "), lines, "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Tables
    static func rows(_ s: String, tab: Bool) -> [[String]] {
        let head = s.prefix { $0 != "\n" }, sep: Character = tab ? "\t" : head.filter { $0 == ";" }.count > head.filter { $0 == "," }.count ? ";" : ","
        var out: [[String]] = [], row: [String] = [], cell = "", quoted = false, it = s.makeIterator(), next = it.next()
        while let c = next {
            next = it.next()
            if quoted { if c == "\"" { if next == "\"" { cell.append(c); next = it.next() } else { quoted = false } } else { cell.append(c == "\n" ? " " : c) } }
            else if c == "\"", cell.isEmpty { quoted = true }
            else if c == sep { row.append(cell); cell = "" }
            else if c == "\n" { row.append(cell); out.append(row); row = []; cell = ""; if out.count > 50_000 { return out } }
            else { cell.append(c) }
        }
        if !cell.isEmpty || !row.isEmpty { row.append(cell); out.append(row) }
        return out.filter { $0.contains { !$0.allSatisfy(\.isWhitespace) } }
    }
    static let passwordTable = "\u{1}password table "
    /// Every row as a line that can be read by itself: "Name: Ada, Phone: ...". A list of passwords is left out as a whole.
    static func table(_ s: String, tab: Bool) -> String {
        let all = rows(s, tab: tab); guard let head = all.first, all.count > 1 else { return all.first?.joined(separator: ", ") ?? "" }
        if head.contains(where: LineFilter.isLabel) { return passwordTable + String(all.count - 1) }
        return all.dropFirst().map { r in r.enumerated().compactMap { i, v in let v = v.trimmingCharacters(in: .whitespaces); guard !v.isEmpty else { return nil }; return i < head.count && !head[i].isEmpty ? "\(head[i].trimmingCharacters(in: .whitespaces)): \(v)" : v }.joined(separator: ", ") }.joined(separator: "\n")
    }
}

/// The export a person can ask for on claude.ai, and the memory that can be exported next to it. The format is not documented, so things are known by their shape, and what is not known is passed over.
enum ClaudeExport {
    static func docs(_ data: Data, key: String) -> [KnowledgeDoc]? {
        var out: [KnowledgeDoc] = [], any = false
        elements(data) { part in autoreleasepool {
            guard let o = try? JSONSerialization.jsonObject(with: part) as? [String: Any] else { return }
            any = true; out += docs(o, key: key, n: out.count)
        } }
        return any ? out : nil
    }
    /// The parts of the outer list one after another, so that years of chats never stand in memory at once.
    static func elements(_ data: Data, _ each: (Data) -> Void) {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let b = raw.bindMemory(to: UInt8.self); var i = 0, depth = 0, start = -1, text = false
            while i < b.count, b[i] != 0x5B, b[i] != 0x7B { i += 1 }
            guard i < b.count else { return }
            let list = b[i] == 0x5B; if list { i += 1 }
            while i < b.count {
                let c = b[i]
                if text { if c == 0x5C { i += 1 } else if c == 0x22 { text = false } }
                else if c == 0x22 { text = true }
                else if c == 0x7B || c == 0x5B { if depth == 0 { start = i }; depth += 1 }
                else if c == 0x7D || c == 0x5D {
                    depth -= 1; if depth < 0 { return }
                    if depth == 0, start >= 0 { each(Data(bytes: b.baseAddress! + start, count: i - start + 1)); start = -1; if !list { return } }
                }
                i += 1
            }
        }
    }
    private static func date(_ v: Any?) -> Date? {
        guard let s = v as? String else { return nil }
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]; return f.date(from: s)
    }
    private static func id(_ o: [String: Any], _ n: Int) -> String { (o["uuid"] as? String) ?? (o["id"] as? String) ?? String(n) }
    static func docs(_ o: [String: Any], key: String, n: Int) -> [KnowledgeDoc] {
        if let messages = o["chat_messages"] as? [[String: Any]] {
            let name = (o["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Chat"
            var text = ""
            for m in messages {
                var t = m["text"] as? String ?? ""
                // What was thought or done with tools is not what was said.
                if t.isEmpty { t = (m["content"] as? [[String: Any]] ?? []).filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined(separator: "\n") }
                let mine = (m["sender"] as? String ?? m["role"] as? String) != "assistant"
                if !t.isEmpty { text += (mine ? "Me: " : "Claude: ") + t.prefix(6_000) + "\n\n" }
                for a in m["attachments"] as? [[String: Any]] ?? [] { if let x = a["extracted_content"] as? String, !x.isEmpty { text += "Attached \(a["file_name"] as? String ?? "file"): " + x.prefix(8_000) + "\n\n" } }
            }
            return text.isEmpty ? [] : [KnowledgeDoc(key: "\(key)#\(id(o, n))", title: String(name.prefix(120)), text: text, at: date(o["updated_at"]) ?? date(o["created_at"]))]
        }
        var out: [KnowledgeDoc] = []
        if let t = o["conversations_memory"] as? String, !t.isEmpty { out.append(KnowledgeDoc(key: "\(key)#memory", title: "Claude memory", text: KnowledgeReader.markdown(t), at: date(o["updated_at"]))) }
        if let p = o["project_memories"] as? [String: Any] { for (k, v) in p.sorted(by: { $0.key < $1.key }) { if let t = v as? String, !t.isEmpty { out.append(KnowledgeDoc(key: "\(key)#memory-\(k)", title: "Claude memory of a project", text: KnowledgeReader.markdown(t), at: nil)) } } }
        if o["prompt_template"] != nil || o["docs"] is [Any], let name = o["name"] as? String {
            let about = [o["description"] as? String, o["prompt_template"] as? String].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n\n")
            if !about.isEmpty { out.append(KnowledgeDoc(key: "\(key)#\(id(o, n))", title: String(name.prefix(120)), text: about, at: date(o["updated_at"]))) }
            for (i, d) in (o["docs"] as? [[String: Any]] ?? []).enumerated() { if let c = d["content"] as? String, !c.isEmpty { out.append(KnowledgeDoc(key: "\(key)#\(id(o, n))-\(i)", title: KnowledgeReader.tidyName(d["filename"] as? String ?? name), text: c, at: date(d["created_at"]))) } }
        }
        return out
    }
}

/// Just enough of the zip format to read an export in memory. Nothing is unpacked to the disk, so a name in it cannot lead anywhere.
struct ZipFile {
    struct Entry { let name: String, method: Int, packed: Int, size: Int, offset: Int, at: Date? }
    let data: Data, entries: [Entry]
    static let most = 200_000

    init?(_ d: Data) {
        let d = d.startIndex == 0 ? d : Data(d); data = d
        func u16(_ i: Int) -> Int { Int(d[i]) | Int(d[i + 1]) << 8 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
        func u64(_ i: Int) -> Int { let v = UInt64(u32(i)) | UInt64(u32(i + 4)) << 32; return v > UInt64(Int.max) ? -1 : Int(v) }
        guard d.count > 21 else { return nil }
        var e = d.count - 22; let stop = max(0, e - 65_600)
        while e >= stop, !(d[e] == 0x50 && u32(e) == 0x0605_4B50) { e -= 1 }
        guard e >= stop else { return nil }
        var count = u16(e + 10), at = u32(e + 16)
        if count == 0xFFFF || at == 0xFFFF_FFFF, e >= 20, u32(e - 20) == 0x0706_4B50 {
            let z = u64(e - 12); guard z >= 0, z <= d.count - 56, u32(z) == 0x0606_4B50 else { return nil }
            count = u64(z + 32); at = u64(z + 48)
        }
        guard count >= 0, count <= Self.most, at >= 0 else { return nil }
        var out: [Entry] = []
        for _ in 0..<count {
            guard at <= d.count - 46, u32(at) == 0x0201_4B50 else { return nil }
            let n = u16(at + 28), x = u16(at + 30), c = u16(at + 32), flags = u16(at + 8); guard at + 46 + n + x + c <= d.count else { return nil }
            var packed = u32(at + 20), size = u32(at + 24), offset = u32(at + 42), i = at + 46 + n; let end = i + x
            while i + 4 <= end {
                let id = u16(i), len = u16(i + 2); var j = i + 4; guard j + len <= end else { break }
                if id == 1 { for k in 0..<3 where [size, packed, offset][k] == 0xFFFF_FFFF && j + 8 <= i + 4 + len { let v = u64(j); if k == 0 { size = v } else if k == 1 { packed = v } else { offset = v }; j += 8 } }
                i += 4 + len
            }
            let raw = d[(at + 46)..<(at + 46 + n)], name = String(data: raw, encoding: .utf8) ?? String(data: raw, encoding: .isoLatin1) ?? ""
            let day = u16(at + 14), time = u16(at + 12)
            let when = DateComponents(calendar: Calendar(identifier: .gregorian), year: 1980 + day >> 9, month: day >> 5 & 15, day: day & 31, hour: time >> 11, minute: time >> 5 & 63).date
            // Locked entries, folders and hidden files are passed over.
            if flags & 1 == 0, !name.hasSuffix("/"), packed >= 0, size >= 0, offset >= 0, !name.split(separator: "/").contains(where: { $0.hasPrefix(".") || $0 == "__MACOSX" }) { out.append(Entry(name: name, method: u16(at + 10), packed: packed, size: size, offset: offset, at: when)) }
            at += 46 + n + x + c
        }
        entries = out
    }
    func read(_ e: Entry, most: Int = KnowledgeReader.largestFile) -> Data? {
        let i = e.offset; guard i >= 0, i <= data.count - 30, e.size <= most, data[i] == 0x50, data[i + 1] == 0x4B, data[i + 2] == 3 else { return nil }
        let from = i + 30 + (Int(data[i + 26]) | Int(data[i + 27]) << 8) + (Int(data[i + 28]) | Int(data[i + 29]) << 8)
        guard e.packed <= data.count - from else { return nil }
        if e.size == 0 { return Data() }
        if e.method == 0 { return e.packed == e.size ? data.subdata(in: from..<(from + e.size)) : nil }
        guard e.method == 8, e.size / 1_100 <= e.packed else { return nil }            // no honest file is packed tighter than that
        let to = UnsafeMutablePointer<UInt8>.allocate(capacity: e.size)
        let n = data.withUnsafeBytes { compression_decode_buffer(to, e.size, $0.bindMemory(to: UInt8.self).baseAddress! + from, e.packed, nil, COMPRESSION_ZLIB) }
        guard n == e.size else { to.deallocate(); return nil }
        return Data(bytesNoCopy: to, count: n, deallocator: .custom { p, _ in p.assumingMemoryBound(to: UInt8.self).deallocate() })
    }
}

/// Cuts a note into passages short enough to send one or two of them.
enum Passages {
    struct Piece: Equatable { var heading: String, text: String }
    static let long = 560
    static func cut(_ lines: [String], table: Bool = false) -> [Piece] {
        var out: [Piece] = [], path: [(Int, String)] = [], cur = "", head = ""
        func close() { let t = cur.trimmingCharacters(in: .whitespacesAndNewlines); if t.contains(where: { $0.isLetter || $0.isNumber }) { out.append(Piece(heading: head, text: t)) }; cur = ""; head = path.map(\.1).joined(separator: ", ") }
        for raw in lines {
            let l = raw.trimmingCharacters(in: .whitespaces)
            if !table, l.hasPrefix("#"), let gap = l.firstIndex(where: { $0 != "#" }), l[gap] == " " {
                let level = l.distance(from: l.startIndex, to: gap), t = String(l[gap...].trimmingCharacters(in: CharacterSet(charactersIn: " #")).prefix(100))
                if !cur.isEmpty { close() }
                path.removeAll { $0.0 >= level }; path.append((level, t)); head = path.map(\.1).joined(separator: ", "); continue
            }
            for part in l.count > long ? sentences(l) : [l] {
                if cur.count + part.count + 1 > long, !cur.isEmpty { close() }
                if !part.isEmpty || !cur.isEmpty { cur += (cur.isEmpty ? "" : "\n") + part }
            }
        }
        close()
        // A heading with nothing under it still says something.
        if out.isEmpty, let h = path.last { out = [Piece(heading: "", text: h.1)] }
        return out
    }
    static func sentences(_ s: String) -> [String] {
        var out: [String] = [], cur = ""
        for w in s.split(separator: " ", omittingEmptySubsequences: true) {
            if cur.count + w.count > long { out.append(cur); cur = "" }
            cur += (cur.isEmpty ? "" : " ") + w.prefix(long)
            if let e = w.last, ".!?".contains(e), cur.count > 160 { out.append(cur); cur = "" }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }
}
