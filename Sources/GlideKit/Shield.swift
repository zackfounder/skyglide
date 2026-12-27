import CoreGraphics
import Foundation

/// Takes every stored password and key out of whatever leaves this Mac or is written down: text for a model, logs, the history, a page, a chat.
/// It keeps no value. It keeps keyed fingerprints of every eight characters in a row, with a key that is made new at each start,
/// so a value is also found cut in pieces, spread over lines, url encoded, in base64, in hex, or with only its ends shown.
public final class Shield: @unchecked Sendable {
    public static let shared = Shield()
    public static let gone = "[hidden]"
    static let piece = 8

    private let lock = NSLock(), key = Rolling()
    private var plain: [UInt64: UInt8] = [:], signs: [UInt64: UInt8] = [:], tails: Set<UInt64> = [], heads: Set<UInt64> = []
    /// A password for one request only, as fingerprints. Short ones are allowed here, so those count only as whole words, exactly as they were written.
    private struct Once { var plain: [UInt64: UInt8] = [:], signs: [UInt64: UInt8] = [:], exact: [Int: Set<UInt64>] = [:], starts: Set<UInt64> = [] }
    private var on = Shapes.off, tainted: Set<String> = [], expects = false, shows = false
    /// Where a new key was awaited and none was saved, with the addresses at which something was hidden. And the places looked at while one is awaited.
    private var wary: [String: Set<Int>] = [:], waiting: [String: Set<Int>] = [:], last: String?
    private var once: Once?
    /// What was about to be typed into a password field. Only the field told what it was, so the request itself, the history and the log still hold it.
    private var late: [(it: Once, id: UUID)] = []
    public init() {}

    /// Which kinds of text count as a secret by their look alone, for keys Skyglide has not stored or not opened yet.
    public enum Shapes: Int, Sendable, Comparable {
        /// Nothing. The user has no vault.
        case off
        /// Well known kinds of keys, such as sk_live_ or ghp_. While there is a vault.
        case known
        /// Also any long mixed code. While sensitive mode is on, so a key a page shows for the first time is never read by a model.
        case any
        public static func < (a: Shapes, b: Shapes) -> Bool { a.rawValue < b.rawValue }
    }
    public var shapes: Shapes { get { lock.withLock { on } } set { lock.withLock { on = newValue } } }

    // MARK: Learning
    /// Every form of the value that could turn up somewhere. The value itself is not kept.
    public func learn(_ value: SecretBytes) {
        guard var text = value.text() else { return }
        var forms = Self.forms(text)
        lock.withLock {
            for f in forms {
                let a = Self.letters(f)
                add(a, big: Self.capitals(f, Self.letters), to: &plain)
                // Too few letters and digits to go by: every sign counts.
                if a.count < Self.piece * 2 { add(Self.solid(f), big: Self.capitals(f, Self.solid), to: &signs) }
            }
            let a = Self.letters(text)
            for n in 3...7 where a.count >= n + 4 { tails.insert(key.whole(a.suffix(n))); if n > 3 { heads.insert(key.whole(a.prefix(n))) } }
        }
        text = ""; forms = []
    }
    /// `big`: where a capital stands among the letters.
    private func add(_ s: [UInt32], big: Set<Int>, to set: inout [UInt64: UInt8]) {
        guard s.count >= Self.piece else { return }
        let soft = UInt8(min(12, s.count))
        for (i, h) in key.windows(s) {
            // "password" inside "mypassword12" is a word like any other. Words alone count only when more of the value stands beside them.
            let word = (i..<(i + Self.piece)).allSatisfy { !(48...57).contains(s[$0]) && Self.isLetter(s[$0]) && ($0 == i || !big.contains($0)) }
            set[h] = min(set[h] ?? .max, word ? soft : UInt8(Self.piece))
        }
    }
    /// Hides the password of one request until `dropOnce`, and no picture is taken meanwhile. `hidden` is false when the same word is also the user name: that stays readable.
    public func holdOnce(_ value: SecretBytes, hidden: Bool = true) { let o = make(value, hidden); lock.withLock { once = o } }
    /// Hides these words, as whole words, until the request is over. Not longer: they can be ordinary ones that were only meant for the wrong field.
    public func hideLate(_ value: SecretBytes, for id: UUID) {
        guard let t = value.text(), !t.isEmpty, t != Self.gone else { return }
        let o = make(value, true); lock.withLock { if late.count >= 8 { late.removeFirst() }; late.append((o, id)) }
    }
    public func dropLate(_ id: UUID) { lock.withLock { late.removeAll { $0.id == id } } }
    private func make(_ value: SecretBytes, _ hidden: Bool) -> Once {
        var o = Once()
        if hidden, var text = value.text() {
            var forms = Self.forms(text)
            for f in forms {
                let a = Self.letters(f), s = Array(f.unicodeScalars.map(\.value))
                if a.count >= Self.piece { add(a, big: Self.capitals(f, Self.letters), to: &o.plain); if a.count < Self.piece * 2 { add(Self.solid(f), big: Self.capitals(f, Self.solid), to: &o.signs) } }
                // In hex or base64 a very short one is a number or a word like any other.
                guard f == text || s.count >= 6 || f.contains("%") || f.contains("&") || f.contains("\\") else { continue }
                o.exact[s.count, default: []].insert(key.whole(s[...])); if s.count >= Self.piece { o.starts.insert(key.windows(Array(s.prefix(Self.piece)))[0].1) }
            }
            text = ""; forms = []
        }
        return o
    }
    public func dropOnce() { lock.withLock { once = nil } }
    public var holdsOnce: Bool { lock.withLock { once != nil } }
    private func exact(_ s: [Unicode.Scalar], _ o: Once) -> [Range<Int>] {
        guard !o.exact.isEmpty else { return [] }
        let v = s.map(\.value), starts = o.starts.isEmpty ? [] : key.windows(v).filter { o.starts.contains($0.1) }.map(\.0); var out: [Range<Int>] = []
        func isPart(_ i: Int) -> Bool { i >= 0 && i < s.count && (s[i].properties.isAlphabetic || s[i].properties.numericType != nil) }
        for (n, set) in o.exact where n <= v.count {
            func check(_ i: Int) {
                guard i + n <= v.count, n >= 6 || !(isPart(i) && isPart(i - 1)) && !(isPart(i + n - 1) && isPart(i + n)), set.contains(key.whole(v[i..<(i + n)])) else { return }
                out.append(i..<(i + n))
            }
            if n >= Self.piece { starts.forEach(check) } else { for i in 0...(v.count - n) { check(i) } }
        }
        return out
    }
    public var isEmpty: Bool { lock.withLock { plain.isEmpty && signs.isEmpty && once == nil && late.isEmpty } }
    public func forgetAll() { lock.withLock { plain = [:]; signs = [:]; tails = []; heads = []; late = [] } }

    static func forms(_ v: String) -> [String] {
        let bytes = Array(v.utf8)
        func percent(_ s: String, all: Bool = false) -> String { s.utf8.map { b in (48...57).contains(b) || (65...90).contains(b) || (97...122).contains(b) || !all && [45, 46, 95, 126].contains(b) ? String(UnicodeScalar(b)) : String(format: "%%%02X", b) }.joined() }
        func each(_ f: (Unicode.Scalar) -> String?) -> String { v.unicodeScalars.map { f($0) ?? String($0) }.joined() }
        var out = [v, percent(v), percent(v, all: true), percent(percent(v)), bytes.map { String(format: "%02x", $0) }.joined()]
        out.append(each { ["&": "&amp;", "<": "&lt;", ">": "&gt;", "\"": "&quot;", "'": "&#39;"][String($0)] })
        out.append(each { ["&", "<", ">", "'", "\""].contains(String($0)) || $0.value > 126 && $0.value < 0x10000 ? String(format: "\\u%04x", $0.value) : nil })
        for shift in 0..<3 {
            // Of a longer text in base64, only the characters that hold nothing but this value.
            let code = Array(Data([UInt8](repeating: 0, count: shift) + bytes).base64EncodedString()), first = [0, 2, 3][shift], last = (shift + bytes.count) * 8 / 6
            if last > first { out.append(String(code[first..<last])) }
        }
        var seen = Set<String>(); return out.filter { seen.insert($0).inserted }
    }

    // MARK: Cleaning
    public func holds(_ text: String) -> Bool { holds(text, any: false) }
    private func holds(_ text: String, any: Bool) -> Bool { !hits(text, any: any).isEmpty }
    /// The text without any stored value, and without what only looks like a key.
    public func clean(_ text: String) -> String { clean(text, any: false) }
    private func clean(_ text: String, any: Bool) -> String {
        let h = hits(text, any: any); return h.isEmpty ? text : Self.cut(text, h)
    }
    private static func cut(_ text: String, _ hits: [Range<Int>]) -> String {
        let s = Array(text.unicodeScalars); var out = String.UnicodeScalarView(), at = 0
        for r in hits { out.append(contentsOf: s[at..<r.lowerBound]); out.append(contentsOf: gone.unicodeScalars); at = r.upperBound }
        out.append(contentsOf: s[at...]); return String(out)
    }
    /// Places in the unicode scalars of the text, in order, never touching each other.
    private func hits(_ text: String, looks judged: Bool = true, any: Bool = false) -> [Range<Int>] {
        let (plain, signs, tails, heads, on, all) = lock.withLock { () -> ([UInt64: UInt8], [UInt64: UInt8], Set<UInt64>, Set<UInt64>, Shapes, [Once]) in return (self.plain, self.signs, self.tails, self.heads, any ? .any : judged ? self.on : .off, (self.once.map { [$0] } ?? []) + late.map(\.it)) }
        if plain.isEmpty, signs.isEmpty, all.isEmpty, on == .off || text.utf8.count < 5 { return [] }
        let s = Array(text.unicodeScalars); var found: [Range<Int>] = []
        if !plain.isEmpty { found += runs(s, plain, Self.letters) }
        if !signs.isEmpty { found += runs(s, signs, Self.solid) }
        for once in all { found += runs(s, once.plain, Self.letters) + runs(s, once.signs, Self.solid) + exact(s, once) }
        let looks = on == .off ? [] : on == .any ? Self.known + Self.unknown : Self.known
        if !looks.isEmpty || !tails.isEmpty {
            let ns = text as NSString, all = NSRange(location: 0, length: ns.length); var places: [Int]?
            /// Where a UTF-16 place lies among the scalars. Only worked out when something was found.
            func scalars(_ r: NSRange) -> Range<Int> {
                if text.utf16.count == s.count { return r.location..<(r.location + r.length) }
                if places == nil { var p = [0]; p.reserveCapacity(s.count + 1); for u in s { p.append(p.last! + (u.value > 0xFFFF ? 2 : 1)) }; places = p }
                func find(_ x: Int) -> Int { var a = 0, b = places!.count - 1; while a < b { let m = (a + b) / 2; if places![m] < x { a = m + 1 } else { b = m } }; return a }
                return find(r.location)..<find(r.location + r.length)
            }
            if on != .off { for m in Self.login.matches(in: text, range: all) { let r = m.range(at: 1).location == NSNotFound ? m.range(at: 2) : m.range(at: 1); found.append(scalars(r)) } }
            for l in looks { for m in l.matches(in: text, range: all) where l !== Self.unknown[0] || !Self.isName(ns.substring(with: m.range)) { found.append(scalars(m.range)) } }
            if on == .any { for w in Self.words(s) where w.count >= 20 { let t = Self.text(s[w]); if Self.looksLikeKey(t) { found.append(w) } else { found += Self.inAddress(t).map { w.lowerBound + $0.lowerBound..<w.lowerBound + $0.upperBound } } } }
            if !tails.isEmpty {
                for m in Self.tail.matches(in: text, range: all) { let r = m.range(at: 1); if tails.contains(key.whole(Self.letters(ns.substring(with: r))[...])) { found.append(scalars(r)) } }
                for m in Self.head.matches(in: text, range: all) { let r = m.range(at: 1); if heads.contains(key.whole(Self.letters(ns.substring(with: r))[...])) { found.append(scalars(r)) } }
            }
        }
        guard !found.isEmpty else { return [] }
        // The rest of the same word goes too, so no end of a value is left standing.
        var out: [Range<Int>] = []
        for r in found.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            var a = r.lowerBound, b = r.upperBound
            while a > 0, Self.inWord(s[a - 1]) { a -= 1 }
            while b < s.count, Self.inWord(s[b]) { b += 1 }
            for _ in 0..<2 where b < s.count && b > a && s[b] == "=" && (b + 1 == s.count || !Self.inWord(s[b + 1])) { b += 1 }      // the end of base64
            if let l = out.last, l.upperBound >= a { out[out.count - 1] = l.lowerBound..<max(l.upperBound, b) } else { out.append(a..<b) }
        }
        return out
    }
    private func runs(_ s: [Unicode.Scalar], _ set: [UInt64: UInt8], _ keep: (Unicode.Scalar, inout [UInt32]) -> Void) -> [Range<Int>] {
        var chars: [UInt32] = [], at: [Int] = []; chars.reserveCapacity(s.count); at.reserveCapacity(s.count)
        for (i, u) in s.enumerated() { let n = chars.count; keep(u, &chars); for _ in n..<chars.count { at.append(i) } }
        guard chars.count >= Self.piece else { return [] }
        var out: [Range<Int>] = [], start = -1, end = -1, need = UInt8.max
        // The spaces inside go with it, so nobody can count the words of a passphrase.
        func close() { if start >= 0, end - start >= Int(need) { out.append(at[start]..<(at[end - 1] + 1)) }; start = -1; need = .max }
        for (i, h) in key.windows(chars) {
            guard let n = set[h] else { continue }
            if start < 0 || i > end { close(); start = i }
            end = i + Self.piece; need = min(need, n)
        }
        close(); return out
    }

    /// The same look at a window with the values taken out of every place a word can stand.
    public func clean(_ s: Snapshot) -> Snapshot {
        let any = isWary(s)
        if isEmpty, shapes == .off, !any { return s }
        func clean(_ t: String) -> String { self.clean(t, any: any) }
        // A value drawn as several small texts, each too short to be known by itself.
        var joined = "", spans: [Range<Int>] = [], n = 0
        for e in s.elements { let t = e.label == e.value ? e.label : e.label + "\n" + (e.value ?? ""); let c = t.unicodeScalars.count; joined += t + "\n"; spans.append(n..<(n + c)); n += c + 1 }
        var bad = Set<Int>(), i = 0
        for h in hits(joined, any: any) { while i < spans.count, spans[i].upperBound <= h.lowerBound { i += 1 }; var j = i; while j < spans.count, spans[j].lowerBound < h.upperBound { if spans[j].overlaps(h) { bad.insert(j) }; j += 1 } }
        var ids = Set<Int>()
        let elements = s.elements.enumerated().map { j, e -> ScreenElement in
            guard bad.contains(j) else { return e }
            ids.insert(e.id)
            func part(_ t: String) -> String { let c = clean(t); return c != t || t.isEmpty ? c : e.value == nil || t == e.value || e.value!.isEmpty ? Self.gone : t }
            return ScreenElement(id: e.id, role: e.role, label: e.value.map { !$0.isEmpty && $0 != e.label } == true ? clean(e.label) : part(e.label), value: e.value.map(part), isOn: e.isOn, isWeb: e.isWeb, frame: e.frame)
        }
        var text = s.text
        if !ids.isEmpty {
            let new = Dictionary(elements.map { ($0.id, $0) }) { a, _ in a }
            text = text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
                let t = line.drop { $0 == " " }
                guard t.first == "e", let id = Int(t.dropFirst().prefix { $0.isNumber }), ids.contains(id), let e = new[id] else { return String(line) }
                return String(line.prefix(line.count - t.count)) + "e\(id) \(e.role)" + (e.label.isEmpty ? "" : " \"\(e.label)\"") + (e.value.map { $0.isEmpty || $0 == e.label ? "" : " = \"\($0)\"" } ?? "")
            }.joined(separator: "\n")
        }
        var out = Snapshot(app: s.app, window: clean(s.window), elements: elements, text: clean(text), takenAt: s.takenAt)
        out.page = clean(s.page); out.address = clean(s.address); out.links = s.links.filter { clean($0) == $0 }; out.unnamed = s.unnamed; out.isDrawing = s.isDrawing
        return out
    }

    // MARK: Pictures
    /// A value was put into this place or shown there. No picture of it until Skyglide is started again.
    public func taint(app: String, host: String?) { lock.withLock { _ = tainted.insert(app.lowercased() + "|" + (host?.lowercased() ?? "*")) } }
    /// A key is about to be shown somewhere. No pictures at all meanwhile.
    public var expecting: Bool { get { lock.withLock { expects } } set { lock.withLock { if newValue, !expects { waiting = last.map { [$0: []] } ?? [:] }; expects = newValue } } }
    /// Skyglide's own window shows a value right now. It hides it from readers of the screen's words, so only this keeps it out of a picture.
    public var showing: Bool { get { lock.withLock { shows } } set { lock.withLock { shows = newValue } } }
    /// Every look passes here before anything is taken out of it. A place where a key was awaited in vain is trusted again once a look there finds nothing to hide.
    public func noticed(_ s: Snapshot) {
        let a = s.app.bundleID.lowercased(), h = Self.host(s), here = a + "|" + (h ?? ""), at = (s.address.isEmpty ? s.window : s.address).hashValue
        guard lock.withLock({ last = here; return expects || !wary.isEmpty }) else { return }
        let bad = ([s.window, s.text, s.page] + s.elements.flatMap { [$0.label, $0.value ?? ""] }).contains { holds($0, any: true) } || holds(s.elements.map { $0.label + ($0.value ?? "") }.joined(separator: "\n"), any: true)
        let blank = s.text.isEmpty && s.page.isEmpty && s.elements.isEmpty
        lock.withLock {
            if expects { waiting[here, default: []].formUnion(bad ? [at] : []) }
            if bad { wary[here]?.insert(at) } else if !blank {
                if var w = wary[here] { w.remove(at); wary[here] = w.isEmpty ? nil : w }
                if h != nil, wary[a + "|"]?.isEmpty == true { wary[a + "|"] = nil }
            }
        }
    }
    /// The wait for a new key is over and none was saved. It can still stand on the page, so there everything stays hidden and no picture is taken, until a look finds nothing or Skyglide quits.
    public func stayWary() { lock.withLock { wary.merge(waiting) { $0.union($1) }; waiting = [:] } }
    private func isWary(_ s: Snapshot) -> Bool {
        let a = s.app.bundleID.lowercased(), h = Self.host(s)
        return lock.withLock { guard !wary.isEmpty else { return false }; return wary[a + "|"] != nil || (h.map { wary[a + "|" + $0] != nil } ?? wary.keys.contains { $0.hasPrefix(a + "|") }) }
    }
    private static func host(_ s: Snapshot) -> String? { s.address.split(separator: "/").first.map { $0.lowercased() } }
    /// Something in this window is hidden from the model, so nothing may be copied out of it.
    public func hides(_ s: Snapshot) -> Bool {
        let any = isWary(s)
        if isEmpty, shapes == .off, !any { return false }
        return ([s.window, s.text, s.page] + s.elements.flatMap { [$0.label, $0.value ?? ""] }).contains { $0.contains(Self.gone) || holds($0, any: any) }
    }
    /// Whether a picture of the window may be taken, from what its ordinary look says. Something already taken out of that look counts too.
    public func mayPicture(_ s: Snapshot) -> Bool {
        let a = s.app.bundleID.lowercased(), host = Self.host(s)
        if isWary(s) { return false }
        let no: Bool = lock.withLock {
            if expects || shows || once != nil || tainted.contains(a + "|*") { return true }
            // A browser that does not say where it is could be showing that very page.
            guard let host else { return tainted.contains { $0.hasPrefix(a + "|") } }
            return tainted.contains(a + "|" + host)
        }
        if no || hides(s) { return false }
        return !([s.window, s.text, s.page] + s.elements.map { $0.label + "\n" + ($0.value ?? "") }).contains(where: holds) && !holds(s.elements.map { $0.label + ($0.value ?? "") }.joined(separator: "\n"))
    }

    // MARK: Characters
    static func isLetter(_ v: UInt32) -> Bool { v < 128 ? (48...57).contains(v) || (97...122).contains(v) : UnicodeScalar(v).map { $0.properties.isAlphabetic || $0.properties.numericType != nil } ?? false }
    /// Letters and digits only, small, without accents. Spaces, dashes, line ends and invisible signs do not count, so they cannot hide a value either.
    static func letters(_ u: Unicode.Scalar, _ out: inout [UInt32]) {
        let v = u.value
        if v < 128 { if (48...57).contains(v) || (97...122).contains(v) { out.append(v) } else if (65...90).contains(v) { out.append(v + 32) }; return }
        for w in String(u).decomposedStringWithCompatibilityMapping.lowercased().unicodeScalars where w.properties.isAlphabetic || w.properties.numericType != nil { out.append(w.value) }
    }
    static func letters(_ s: String) -> [UInt32] { var o: [UInt32] = []; for u in s.unicodeScalars { letters(u, &o) }; return o }
    private static func capitals(_ s: String, _ keep: (Unicode.Scalar, inout [UInt32]) -> Void) -> Set<Int> { var o: [UInt32] = [], big = Set<Int>(); for u in s.unicodeScalars { if u.properties.isUppercase { big.insert(o.count) }; keep(u, &o) }; return big }
    /// Every sign that can be seen.
    static func solid(_ u: Unicode.Scalar, _ out: inout [UInt32]) {
        let v = u.value
        if v < 128 { if v > 32, v < 127 { out.append((65...90).contains(v) ? v + 32 : v) }; return }
        for w in String(u).decomposedStringWithCompatibilityMapping.lowercased().unicodeScalars where !w.properties.isWhitespace && ![.format, .control, .nonspacingMark].contains(w.properties.generalCategory) { out.append(w.value) }
    }
    static func solid(_ s: String) -> [UInt32] { var o: [UInt32] = []; for u in s.unicodeScalars { solid(u, &o) }; return o }
    private static func inWord(_ u: Unicode.Scalar) -> Bool { let v = u.value; return v < 128 ? isLetter(v) || (65...90).contains(v) || v == 95 || v == 45 || v == 43 || v == 37 || v == 126 : u.properties.isAlphabetic }

    private static func regex(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: o) }
    private static let mask = "(?:[•●∙⋅·*]{2,}|…|\\.{3,}|x{4,})"
    private static let tail = regex("(?:\(mask)|\\b(?:ending (?:in|with)|ends (?:in|with)|last (?:\\w+ )?(?:characters|digits|letters)(?: are| is)?:?|se termin(?:e|ant) par|finissant par|derniers (?:caract[eè]res|chiffres)\\s?:?))[\\s\"“«-]{0,4}([\\p{L}\\p{N}]{3,7})(?![\\p{L}\\p{N}])", .caseInsensitive)
    private static let head = regex("(?<![\\p{L}\\p{N}])([\\p{L}\\p{N}][\\p{L}\\p{N}_-]{3,11})\\s?\(mask)", .caseInsensitive)
    /// Kinds of keys whose first letters say what they are.
    static let known = [
        "\\b(?:sk|pk|rk)[-_](?:live|test|prod|ant|proj|or|svcacct|lf)[-_][A-Za-z0-9_-]{8,}", "\\bsk-[A-Za-z0-9]{20,}", "\\b(?:gh[pousr]_|github_pat_|glpat-|gldt-|npm_|pypi-|shp(?:at|ca|pa|ss)_|sbp_|sb_secret_|whsec_|rnd_|dop_v1_|hf_|r8_|re_|vcp_|vck_|nfp_|lin_api_|ntn_|secret_|phx_|phc_|figd_|dckr_pat_|xkeysib-|tskey-)[A-Za-z0-9_-]{12,}",
        "\\b(?:AKIA|ASIA)[0-9A-Z]{16}\\b", "\\bAIza[0-9A-Za-z_-]{30,}", "\\bya29\\.[0-9A-Za-z_-]{20,}", "\\bxox[abeoprs]-[0-9A-Za-z-]{10,}", "\\bSG\\.[A-Za-z0-9_-]{16,}\\.[A-Za-z0-9_-]{16,}", "\\bkey-[0-9a-f]{32}\\b",
        "-----BEGIN [A-Z ]*PRIVATE KEY-----[\\s\\S]*?(?:-----END [A-Z ]*PRIVATE KEY-----|\\z)", "\\beyJ[A-Za-z0-9_-]{8,}\\.eyJ[A-Za-z0-9_-]{8,}\\.[A-Za-z0-9_-]{8,}",
    ].map { regex($0) }
    /// The password in postgres://name:password@host. A number behind the host is a port, not a password.
    private static let login = regex("://[^\\s:/]{0,200}:(?![0-9]{1,5}(?:[/?#\"'\\s]|$))(?:([^\\s\"'<>`/]+)@|([^\\s]+?)@)")
    /// Long codes with letters and digits mixed, long hex, and UUIDs, which some services use as keys.
    static let unknown = ["(?<![A-Za-z0-9_-])(?=[A-Za-z_-]*[0-9])(?=[0-9_-]*[A-Za-z])[A-Za-z0-9_-]{20,}(?![A-Za-z0-9_-])", "\\b[0-9a-fA-F]{32,}\\b", "\\b[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\\b"].map { regex($0) }

    /// "my-project-git-main-2", "/Users/ana/Projects/site2/index.html" and "app.example.com" are names made of words, not codes. One short odd part, such as a build number, may be among them.
    static func isName(_ t: String) -> Bool { let p = t.split { !$0.isLetter && !$0.isNumber }; return p.count > 2 && worded(p) }
    private static func worded(_ parts: [Substring]) -> Bool {
        var odd = 0
        // Capitals and figures in groups are how a licence key looks. Joined by _ they are the name of a setting.
        let groups = parts.count > 1 && !(parts[0].base.contains("_"))
        for p in parts where part.firstMatch(in: String(p), range: NSRange(location: 0, length: p.utf16.count)) == nil || groups && p.count > 2 && p.allSatisfy(\.isUppercase) { odd += 1; if odd > 1 || p.count > 9 { return false } }
        return true
    }
    private static let part = regex("^(?:[a-z]{1,14}|[A-Z][a-z]{0,13}|[A-Z]{1,8}|(?:[A-Z]?[a-z]{2,8}){2,4}|[A-Za-z]?[a-z]{3,13}[0-9]{1,4}|[0-9]{1,4})$")
    /// The host at the start of a web address that is written without https, as the bar of a browser shows it.
    private static let site = regex("^(?:[A-Za-z0-9-]{1,63}\\.)+[a-z]{2,12}(?::[0-9]{1,5})?(?=[/?#])")
    /// Where the path of a web address begins, or nil when it is none. A code with dots and a slash in it does not pass for one: its host would have to be made of words.
    private static func path(_ t: String) -> String.Index? {
        if let r = t.range(of: "://") { return t[r.upperBound...].firstIndex { "/?#".contains($0) } ?? t.endIndex }
        guard let m = site.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let r = Range(m.range, in: t), worded(t[r].split { !$0.isLetter && !$0.isNumber }) else { return nil }
        return r.upperBound
    }
    /// Keys inside an address, as places among its scalars. The site and the plain parts of the path stay, or nobody could tell which page it is.
    private static func inAddress(_ t: String) -> [Range<Int>] {
        guard let from = path(t) else { return [] }
        var out: [Range<Int>] = [], asks = false, at = from
        func close(_ to: String.Index) { let p = String(t[at..<to]); if p.utf8.count >= 20, isCode(p) { let a = t.unicodeScalars.distance(from: t.startIndex, to: at); out.append(a..<a + p.unicodeScalars.count) } }
        var i = from
        while i < t.endIndex { let c = t[i]; if "?#&=".contains(c) || c == "/" && !asks { close(i); at = t.index(after: i); if c == "?" || c == "#" { asks = true } }; i = t.index(after: i) }
        close(t.endIndex); return out
    }
    /// The words of a text, as places among its scalars: cut at spaces, quotes, brackets and commas, without the full stop of a sentence.
    static func words(_ s: [Unicode.Scalar]) -> [Range<Int>] {
        var out: [Range<Int>] = [], a = 0
        func close(_ b: Int) { var a = a, b = b; while a < b, edge(s[a]) { a += 1 }; while b > a, edge(s[b - 1]) { b -= 1 }; if b > a { out.append(a..<b) } }
        for (i, u) in s.enumerated() where splits(u) { close(i); a = i + 1 }
        close(s.count); return out
    }
    private static func splits(_ u: Unicode.Scalar) -> Bool { u.value < 128 ? u.value <= 32 || "\"'`,;()|".unicodeScalars.contains(u) : u.properties.isWhitespace || "“”«»‘’".unicodeScalars.contains(u) }
    private static func edge(_ u: Unicode.Scalar) -> Bool { u.value < 128 && ".:!?[]{}<>".unicodeScalars.contains(u) }
    private static func text(_ s: ArraySlice<Unicode.Scalar>) -> String { var v = String.UnicodeScalarView(); v.append(contentsOf: s); return String(v) }
    /// Whole keys among the words of a text. While the shapes are `any`, `clean` hides every one of them.
    public static func keys(in text: String) -> [String] { let s = Array(text.unicodeScalars); return words(s).map { Self.text(s[$0]) }.filter(looksLikeKey) }
    /// The text looks like a key by itself: one word, long and mixed, or of a well known kind. Names, paths and addresses made of words do not.
    public static func looksLikeKey(_ t: String) -> Bool {
        guard !t.contains(where: \.isWhitespace) else { return false }
        let all = NSRange(t.startIndex..., in: t)
        return known.contains { $0.firstMatch(in: t, range: all)?.range == all } || !t.contains("://") && path(t) == nil && isCode(t)
    }
    private static func isCode(_ t: String) -> Bool {
        let all = NSRange(t.startIndex..., in: t)
        if unknown.dropFirst().contains(where: { $0.firstMatch(in: t, range: all)?.range == all }) { return true }
        return t.utf8.count >= 20 && t.contains(where: \.isNumber) && t.contains(where: \.isLetter) && !t.contains("@") && !isName(t)
    }
    /// This very value was learned, whatever else looks like one.
    public func knows(_ text: String) -> Bool { !hits(text, looks: false).isEmpty }
    /// There is something to hide, or could be.
    public var isUp: Bool { !isEmpty || shapes != .off || lock.withLock { !wary.isEmpty } }
}

/// Sums over eight characters in a row, moved along by one, with a secret factor that is new at every start.
struct Rolling: Sendable {
    private static let p: UInt64 = (1 << 61) - 1
    private let base = UInt64.random(in: 1 << 32..<Self.p - 1), salt = UInt64.random(in: 1..<Self.p)
    private static func mul(_ a: UInt64, _ b: UInt64) -> UInt64 {
        let (h, l) = a.multipliedFullWidth(by: b), r = (l & p) &+ (l >> 61 | h << 3); return r >= p ? r - p : r
    }
    private func step(_ h: UInt64, _ c: UInt32) -> UInt64 { let r = Self.mul(h, base) + UInt64(c) + 1; return r >= Self.p ? r - Self.p : r }
    func windows(_ s: [UInt32]) -> [(Int, UInt64)] {
        let n = Shield.piece; guard s.count >= n else { return [] }
        var out: [(Int, UInt64)] = [], h: UInt64 = 0, top: UInt64 = 1; out.reserveCapacity(s.count)
        for _ in 0..<n { top = Self.mul(top, base) }
        for i in s.indices {
            h = step(h, s[i])
            if i >= n { let old = Self.mul(top, UInt64(s[i - n]) + 1); h = h >= old ? h - old : h + Self.p - old }
            if i >= n - 1 { out.append((i - n + 1, h)) }
        }
        return out
    }
    func whole(_ s: ArraySlice<UInt32>) -> UInt64 { var h = Self.mul(salt, UInt64(s.count) + 7); for c in s { h = step(h, c) }; return h }
}

/// Eyes that never see a stored value. Everything after them, the safety gate and every model, looks through these.
public final class ShieldedEyes: SeeingEyes, WakingEyes, @unchecked Sendable {
    private let eyes: Eyes, shield: Shield
    public init(_ eyes: Eyes, shield: Shield = .shared) { self.eyes = eyes; self.shield = shield }
    public func frontApp() async -> AppRef? { await eyes.frontApp() }
    public func app(named: String) async -> AppRef? { await eyes.app(named: named) }
    public func look(at app: AppRef) async throws -> Snapshot { let s = try await eyes.look(at: app); shield.noticed(s); return shield.clean(s) }
    /// Says only that something changed, so there is nothing to clean. Eyes that cannot tell let the time pass.
    public func change(in app: AppRef, within ms: Double, naming: String?) async {
        guard let eyes = eyes as? WakingEyes else { try? await Task.sleep(nanoseconds: UInt64(max(0, ms) * 1e6)); return }
        await eyes.change(in: app, within: ms, naming: naming)
    }
    /// Looks before and after, because a key can appear while the picture is taken.
    public func see(_ app: AppRef) async throws -> Sight {
        guard let e = eyes as? SeeingEyes else { throw GlideError.unsupported("pictures") }
        if !shield.isUp { return try await e.see(app) }
        guard shield.mayPicture(try await e.look(at: app)) else { throw GlideError.unsupported("A saved password or key could be in the picture, so none was taken") }
        let s = try await e.see(app)
        guard shield.mayPicture(try await e.look(at: app)) else { e.forget(); throw GlideError.unsupported("A saved password or key could be in the picture, so it was thrown away") }
        return s
    }
    public func aim(_ kind: Pointing.Kind, _ path: [Aim], what: String, sight: Int?, in snapshot: Snapshot) async throws -> Pointing {
        guard let e = eyes as? SeeingEyes else { throw GlideError.unsupported("the mouse") }
        let p = try await e.aim(kind, path, what: what, sight: sight, in: snapshot)
        return Pointing(id: p.id, p.kind, p.path.map { .init(at: $0.at, element: $0.element, words: $0.words.map(shield.clean), near: $0.near.map(shield.clean), secret: $0.secret) }, what: p.what, remembered: p.remembered)
    }
    public func forget() { (eyes as? SeeingEyes)?.forget() }
}
