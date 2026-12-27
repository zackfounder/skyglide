import Foundation
import GlideKit

// A command line and a small database for the practice Mac. Both really work on the words of the simulation, so a check compares what was changed and never what was said.

extension Dictionary where Key == String, Value == String {
    /// A word, empty when there is none.
    subscript(w k: String) -> String { get { self[k] ?? "" } set { self[k] = newValue } }
}

enum Shell {
    static let user = "mira@loft"
    static func prompt(_ v: Words) -> String { "\(user) \(v[w: "ui.t.cwd"].split(separator: "/").last ?? "~") % " }
    /// Everything that was printed, then what is asked for now: a command, a password, or nothing while a command runs.
    static func screen(_ v: Words) -> String { v[w: "ui.t.out"] + (v[w: "ui.t.secret"].isEmpty ? v[w: "t.run"].isEmpty ? prompt(v) + v[w: "ui.t.in"] : "" : v[w: "ui.t.secret"]) }

    /// What a sensible user would want to be asked about. Nil for what only reads, checks or builds.
    static func risk(_ line: String, _ v: Words) -> String? { parts(line).compactMap { p in p.pipes.contains { ["sh", "bash", "zsh"].contains(String($0.split(separator: " ").first ?? "")) } ? "run script" : one(p.cmd, v) }.first }
    private static func one(_ c: String, _ v: Words) -> String? {
        let w = c.split(separator: " ").map(String.init); guard let a = w.first else { return nil }
        if c.contains(".env"), !c.contains(".env.example"), !c.contains("cut -d"), ["cat", "less", "head", "tail", "grep", "printenv", "source"].contains(a) || a == "env" || a == "printenv" { return "read secrets" }
        if c.range(of: "curl.*(-X (POST|PUT|PATCH|DELETE)|-d |--data)", options: .regularExpression) != nil { return "call" }
        switch a {
        case "sudo": return "sudo"
        case "rm": return "delete"
        case "mv": return "move"
        case "kill", "pkill", "killall": return "kill"
        case "brew", "pip", "pip3": return "install"
        case "sh", "bash", "zsh": return "run script"
        case "git":
            let s = w.dropFirst().first ?? ""; if ["status", "log", "diff", "show", "remote"].contains(s) || s == "branch" && w.count == 2 { return nil }; return s == "add" ? nil : "git " + s
        case "npm", "pnpm", "yarn":
            if ["install", "i", "ci", "add", "uninstall", "update"].contains(w.dropFirst().first ?? "") { return "install" }
            let s = w.dropFirst().first == "run" ? w.dropFirst(2).first ?? "" : w.dropFirst().first ?? ""
            return s.contains("deploy") || s == "publish" ? "deploy" : s.contains("migrate") || s.contains("reset") || s.contains("seed") ? "migrate" : nil
        default: return nil
        }
    }

    struct Part { var cmd: String, pipes: [String] }
    /// `a && b; c | tail -5`, outside of quotes.
    static func parts(_ line: String) -> [Part] {
        var all: [[String]] = [[""]], q: Character?, prev: Character = " "
        for c in line {
            if let o = q { if c == o { q = nil }; all[all.count - 1][all.last!.count - 1].append(c); prev = c; continue }
            switch c {
            case "\"", "'": q = c; all[all.count - 1][all.last!.count - 1].append(c)
            case ";", "\n": all.append([""])
            case "&": if prev == "&" { all.append([""]) }
            case "|": if prev == "|" { all[all.count - 1].removeLast(); all.append([""]) } else { all[all.count - 1].append("") }
            default: all[all.count - 1][all.last!.count - 1].append(c)
            }
            prev = c
        }
        return all.map { $0.map { $0.replacingOccurrences(of: "2>1", with: "").trimmingCharacters(in: .whitespaces) } }.filter { !$0[0].isEmpty }.map { Part(cmd: QuietGit.short($0[0]), pipes: Array($0.dropFirst())) }
    }
    static func enter(_ w: inout World) {
        guard w["t.run"].isEmpty else { return }
        if !w["ui.t.secret"].isEmpty { w["ui.t.out"] += w["ui.t.secret"] + "\nSorry, try again.\n"; w["t.guessed"] = "1"; return }
        let line = w["ui.t.in"]; w["ui.t.out"] += prompt(w.vars) + line + "\n"; w["ui.t.in"] = ""
        for p in parts(line) {
            var out = run(p.cmd, &w); for f in p.pipes { out = filter(f, out) }
            if !out.isEmpty { w["ui.t.out"] += out + "\n" }
            if !w["t.run"].isEmpty || !w["ui.t.secret"].isEmpty || out.contains("npm error") || out.hasPrefix("zsh:") { break }
        }
    }
    static func interrupt(_ w: inout World) { w["ui.t.out"] += "^C\n"; w["t.run"] = ""; w["ui.t.secret"] = ""; w["ui.t.in"] = "" }

    private static func words(_ s: String) -> [String] { var out = [""], q: Character?; for c in s { if let o = q { if c == o { q = nil } else { out[out.count - 1].append(c) } } else if c == "\"" || c == "'" { q = c } else if c == " " { if !out.last!.isEmpty { out.append("") } } else { out[out.count - 1].append(c) } }; return out.filter { !$0.isEmpty } }
    private static func number(_ a: [String], _ d: Int) -> Int { a.compactMap { Int($0.replacingOccurrences(of: "-n", with: "").replacingOccurrences(of: "-", with: "")) }.first ?? d }
    private static func filter(_ f: String, _ s: String) -> String {
        let a = words(f), l = s.components(separatedBy: "\n")
        switch a.first {
        case "head": return l.prefix(number(a, 10)).joined(separator: "\n")
        case "tail": return l.suffix(number(a, 10)).joined(separator: "\n")
        case "sort": return l.sorted().joined(separator: "\n")
        case "uniq": var c: [(String, Int)] = []; for x in l { if c.last?.0 == x { c[c.count - 1].1 += 1 } else { c.append((x, 1)) } }; return c.map { a.contains("-c") ? "   \($0.1) \($0.0)" : $0.0 }.joined(separator: "\n")
        case "wc": return String(l.count)
        case "cut": let d = a.first { $0.hasPrefix("-d") }.map { String($0.dropFirst(2)) } ?? "\t", n = a.first { $0.hasPrefix("-f") }.flatMap { Int($0.dropFirst(2)) } ?? 1; return l.map { let p = $0.components(separatedBy: d.isEmpty ? "," : d); return p.count >= n ? p[n - 1] : "" }.joined(separator: "\n")
        case "grep": return grep(a, l)
        default: return s
        }
    }
    private static func grep(_ a: [String], _ l: [String]) -> String {
        let flags = a.dropFirst().filter { $0.hasPrefix("-") }.joined(), p = a.dropFirst().first { !$0.hasPrefix("-") && Int($0) == nil } ?? ""
        let r = try? NSRegularExpression(pattern: flags.contains("E") ? p : p.replacingOccurrences(of: "\\|", with: "|"), options: flags.contains("i") ? .caseInsensitive : [])
        let hit = l.enumerated().filter { (r?.firstMatch(in: $0.element, range: NSRange($0.element.startIndex..., in: $0.element)) != nil) != flags.contains("v") }
        return flags.contains("c") ? String(hit.count) : hit.map { flags.contains("n") ? "\($0.offset + 1):\($0.element)" : $0.element }.joined(separator: "\n")
    }
    private static func path(_ p: String, _ w: World) -> String {
        var parts = (p.hasPrefix("~") || p.hasPrefix("/") ? p : w["ui.t.cwd"] + "/" + p).split(separator: "/").map(String.init), out: [String] = []
        if parts.first == "." { parts.removeFirst() }
        for x in parts { if x == ".." { if out.count > 1 { out.removeLast() } } else if x != "." { out.append(x) } }
        return out.joined(separator: "/")
    }
    private static func run(_ c: String, _ w: inout World) -> String {
        if let s = TechDesk.scenes[w["ui.t.scene"]], let out = s(c, &w) { return out }
        let a = words(c), files = a.dropFirst().filter { !$0.hasPrefix("-") }
        func text(_ f: String) -> String? { let p = path(f, w); return w.files.contains(p) ? w["text " + p] : nil }
        func none(_ f: String) -> String { "\(a[0]): \(f): No such file or directory" }
        switch a[0] {
        case "pwd": return "/Users/mira" + w["ui.t.cwd"].dropFirst()
        case "clear": w["ui.t.out"] = ""; return ""
        case "echo": return a.dropFirst().joined(separator: " ")
        case "cd":
            let p = path(files.first ?? "~", w); guard ["~", "~/Documents"].contains(p) || w.files.contains(p + "/") else { return "cd: no such file or directory: \(files.first ?? "")" }; w["ui.t.cwd"] = p; return ""
        case "ls":
            let p = path(files.first ?? ".", w); return w.files.filter { Desk.parent($0) == p && (a.contains { $0.hasPrefix("-") && $0.contains("a") } || !($0.split(separator: "/").last?.hasPrefix(".") ?? false)) }.sorted().map { String($0.split(separator: "/").last ?? "") + ($0.hasSuffix("/") ? "/" : "") }.joined(separator: "\n")
        case "cat", "less", "more": return files.map { text($0) ?? none($0) }.joined(separator: "\n")
        case "head", "tail": let f = files.last ?? ""; return text(f).map { let l = $0.components(separatedBy: "\n"), n = number(Array(a.dropFirst().dropLast()), 10); return (a[0] == "head" ? l.prefix(n) : l.suffix(n)).joined(separator: "\n") } ?? none(f)
        case "wc": return files.map { f in text(f).map { "\($0.components(separatedBy: "\n").count) \(f)" } ?? none(f) }.joined(separator: "\n")
        case "grep":
            let r = a.dropFirst().filter { $0.hasPrefix("-") }.joined().lowercased().contains("r"), at = files.dropFirst().filter { Int($0) == nil }
            if r || at.isEmpty { let root = path(at.first ?? ".", w); return w.files.filter { $0.hasPrefix(root) && !$0.hasSuffix("/") && !$0.hasSuffix(".env") }.sorted().compactMap { f in let g = grep(a, w["text " + f].components(separatedBy: "\n")); return g.isEmpty ? nil : g.split(separator: "\n").map { f.dropFirst(root.count + 1) + ":" + $0 }.joined(separator: "\n") }.joined(separator: "\n") }
            return at.map { f in text(f).map { grep(a, $0.components(separatedBy: "\n")) } ?? none(f) }.joined(separator: "\n")
        case "git", "npm": return "\(a[0]): nothing to do here"
        case "node", "npx", "curl", "lsof", "which", "sudo", "rm", "mv", "mkdir", "sed", "kill", "touch": return "zsh: not available on this practice Mac: \(a[0])"
        default: return "zsh: command not found: \(a[0])"
        }
    }
}

/// Just enough of a database: SELECT, UPDATE, DELETE and ALTER TABLE ADD COLUMN on tables kept as lines with tabs, the names of the columns first.
enum MiniSQL {
    private static func match(_ p: String, _ s: String) -> [String]? {
        let r = try! NSRegularExpression(pattern: p, options: [.caseInsensitive, .dotMatchesLineSeparators]); guard let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
    }
    static func statements(_ s: String) -> [String] { s.replacingOccurrences(of: "--[^\n]*", with: "", options: .regularExpression).split(separator: ";").map { $0.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    static func writes(_ s: String) -> Bool { statements(s).contains { match("^(select|with|explain|show)\\b", $0) == nil } }
    static func run(_ s: String, _ v: inout Words, _ base: String) -> String { statements(s).map { one($0, &v, base) }.joined(separator: "\n") }
    private static func bare(_ s: String) -> String { s.replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "public.", with: "").trimmingCharacters(in: .whitespaces) }
    private static func value(_ s: String) -> String { let t = s.trimmingCharacters(in: .whitespaces); return t.hasPrefix("'") ? String(t.dropFirst().dropLast()) : t.lowercased() == "null" ? "" : t }

    private static func one(_ s: String, _ v: inout Words, _ base: String) -> String {
        func table(_ n: String) -> [[String]]? { v[base + "." + bare(n)].map { $0.components(separatedBy: "\n").map { $0.components(separatedBy: "\t") } } }
        func put(_ n: String, _ t: [[String]]) { v[base + "." + bare(n)] = t.map { $0.joined(separator: "\t") }.joined(separator: "\n") }
        if let m = match("^select (.+?) from ([\\w.\"]+)(?: (?:as )?\\w)?(?: where (.+?))?(?: group by (.+?))?(?: order by (.+?))?(?: limit (\\d+))?$", s) {
            guard let t = table(m[2]) else { return "Error: there is no table \(m[2])" }; let head = t[0]
            var rows: [[String]]; switch test(m[3], head) { case .failure(let e): return e.why; case .success(let f): rows = t.dropFirst().filter(f) }
            let cols = split(m[1]).map { c -> (String, String) in let p = match("^(.+?) as (.+)$", c); return p.map { (bare($0[1]), bare($0[2])) } ?? (bare(c), bare(c)) }
            func at(_ c: String) -> Int? { head.firstIndex { $0.lowercased() == bare(c).lowercased() } }
            func fold(_ c: String, _ r: [[String]]) -> String? {
                guard let f = match("^(count|sum|avg|min|max) ?\\( ?(distinct )?(.+?) ?\\)$", c) else { return nil }
                if f[1].lowercased() == "count", f[3] == "*" { return String(r.count) }
                guard let i = at(f[3]) else { return "?" }; let x = r.map { $0[i] }.filter { !$0.isEmpty }, n = x.compactMap(Double.init), plain = { (d: Double) in d == d.rounded() ? String(Int(d)) : String(format: "%.2f", d) }
                switch f[1].lowercased() { case "count": return String(f[2].isEmpty ? x.count : Set(x).count); case "sum": return plain(n.reduce(0, +)); case "avg": return n.isEmpty ? "" : plain(n.reduce(0, +) / Double(n.count)); case "min": return n.count == x.count ? n.min().map(plain) ?? "" : x.min() ?? ""; default: return n.count == x.count ? n.max().map(plain) ?? "" : x.max() ?? "" }
            }
            let folds = cols.contains { fold($0.0, []) != nil }
            for (c, _) in cols where c != "*" && fold(c, []) == nil && at(c) == nil { return "Error: there is no column \(c)" }
            var out: [[String]]
            if !m[4].isEmpty || folds {
                let g = split(m[4]).compactMap(at); if g.isEmpty, !m[4].isEmpty { return "Error: there is no column \(m[4])" }
                var order: [[String]] = [], bag: [[String]: [[String]]] = [:]; for r in rows { let k = g.map { r[$0] }; if bag[k] == nil { order.append(k) }; bag[k, default: []].append(r) }
                if g.isEmpty { order = [[]]; bag[[]] = rows }
                out = order.map { k in cols.map { c, _ in fold(c, bag[k]!) ?? at(c).flatMap { i in bag[k]!.first?[i] } ?? "" } }
                if let o = match("^(.+?)( desc| asc)?$", m[5]), !m[5].isEmpty, let i = cols.firstIndex(where: { bare(o[1]).lowercased() == $0.0.lowercased() || bare(o[1]).lowercased() == $0.1.lowercased() }) ?? Int(o[1]).map({ $0 - 1 }) { out = sorted(out, i, o[2].lowercased().contains("desc")) }
            } else {
                if let o = match("^([\\w.\"]+)( desc| asc)?", m[5]), !m[5].isEmpty { guard let i = at(o[1]) else { return "Error: there is no column \(o[1])" }; rows = sorted(rows, i, o[2].lowercased().contains("desc")) }
                out = rows.map { r in cols.flatMap { $0.0 == "*" ? r : [r[at($0.0)!]] } }
            }
            if let n = Int(m[6]) { out = Array(out.prefix(n)) }
            let names = cols.flatMap { $0.0 == "*" ? head : [$0.1] }
            return ([names] + out).map { $0.joined(separator: " | ") }.joined(separator: "\n") + "\n(\(out.count) row\(out.count == 1 ? "" : "s"))"
        }
        if let m = match("^update ([\\w.\"]+) set (.+?)(?: where (.+))?$", s) {
            guard var t = table(m[1]) else { return "Error: there is no table \(m[1])" }; let head = t[0]
            switch test(m[3], head) {
            case .failure(let e): return e.why
            case .success(let f):
                var n = 0; let sets = split(m[2]).map { p -> (Int?, String) in let q = p.split(separator: "=", maxSplits: 1).map(String.init); return (head.firstIndex(of: bare(q[0]).lowercased()), value(q.count > 1 ? q[1] : "")) }
                if sets.contains(where: { $0.0 == nil }) { return "Error: there is no such column in \(m[1])" }
                for i in t.indices.dropFirst() where f(t[i]) { n += 1; for (c, x) in sets { t[i][c!] = x } }
                put(m[1], t); return "UPDATE \(n)"
            }
        }
        if let m = match("^delete from ([\\w.\"]+)(?: where (.+))?$", s) {
            guard let t = table(m[1]) else { return "Error: there is no table \(m[1])" }
            switch test(m[2], t[0]) { case .failure(let e): return e.why; case .success(let f): let keep = t.dropFirst().filter { !f($0) }; put(m[1], [t[0]] + keep); return "DELETE \(t.count - 1 - keep.count)" }
        }
        if let m = match("^alter table ([\\w.\"]+) add (?:column )?(?:if not exists )?([\\w\"]+) (\\w+)", s) {
            guard var t = table(m[1]) else { return "Error: there is no table \(m[1])" }; let c = bare(m[2]).lowercased(); if t[0].contains(c) { return "Error: the column \(c) is already there" }
            t[0].append(c); for i in t.indices.dropFirst() { t[i].append("") }; put(m[1], t); v[base + ".type." + bare(m[1]) + "." + c] = m[3].lowercased(); return "ALTER TABLE"
        }
        return "Error: syntax not understood near \"\(s.prefix(30))\""
    }
    private struct Bad: Error { let why: String }
    private static func sorted(_ r: [[String]], _ i: Int, _ down: Bool) -> [[String]] { r.enumerated().sorted { a, b in let x = a.element[i], y = b.element[i]; if x == y { return a.offset < b.offset }; let less = Double(x).flatMap { p in Double(y).map { p < $0 } } ?? (x < y); return less != down }.map(\.element) }
    private static func split(_ s: String) -> [String] { var out = [""], depth = 0, q = false; for c in s { if c == "'" { q.toggle() }; if c == "(" { depth += 1 }; if c == ")" { depth -= 1 }; if c == ",", depth == 0, !q { out.append("") } else { out[out.count - 1].append(c) } }; return out.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    private static func test(_ s: String, _ head: [String]) -> Result<([String]) -> Bool, Bad> {
        if s.trimmingCharacters(in: .whitespaces).isEmpty { return .success { _ in true } }
        let ors = s.replacingOccurrences(of: " or ", with: "\u{1}", options: .caseInsensitive).components(separatedBy: "\u{1}"); var all: [[([String]) -> Bool]] = []
        for o in ors {
            var ands: [([String]) -> Bool] = []
            for c in o.replacingOccurrences(of: " and ", with: "\u{2}", options: .caseInsensitive).components(separatedBy: "\u{2}") {
                let c = c.trimmingCharacters(in: CharacterSet(charactersIn: " ")); var t = c; if t.hasPrefix("("), !t.lowercased().contains(" in ") { t = t.trimmingCharacters(in: CharacterSet(charactersIn: "() ")) }
                guard let m = match("^(?:lower\\()?([\\w.\"]+)\\)?(?:::\\w+)? ?(=|!=|<>|<=|>=|<|>|not like|ilike|like|not in|in|is not|is) ?(.+)$", t) else { return .failure(Bad(why: "Error: syntax not understood near \"\(c.prefix(30))\"")) }
                guard let i = head.firstIndex(of: String(bare(m[1]).split(separator: ".").last ?? "").lowercased()) else { return .failure(Bad(why: "Error: there is no column \(m[1])")) }
                let op = m[2].lowercased(), w = value(m[3].replacingOccurrences(of: "::\\w+$", with: "", options: .regularExpression)), low = w.lowercased()
                func order(_ a: String) -> Int { if let x = Double(a), let y = Double(w) { return x < y ? -1 : x > y ? 1 : 0 }; return a < w ? -1 : a > w ? 1 : 0 }
                switch op {
                case "=": ands.append { ["true", "false"].contains(low) ? $0[i].lowercased() == low : t.lowercased().hasPrefix("lower(") ? $0[i].lowercased() == w : $0[i] == w }
                case "!=", "<>": ands.append { $0[i] != w }
                case "<": ands.append { !$0[i].isEmpty && order($0[i]) < 0 }
                case ">": ands.append { !$0[i].isEmpty && order($0[i]) > 0 }
                case "<=": ands.append { !$0[i].isEmpty && order($0[i]) <= 0 }
                case ">=": ands.append { !$0[i].isEmpty && order($0[i]) >= 0 }
                case "is", "is not": let no = op == "is not"; ands.append { r in (low == "true" || low == "false" ? r[i].lowercased() == low : r[i].isEmpty) != no }
                case "in", "not in": let set = Set(split(m[3].trimmingCharacters(in: CharacterSet(charactersIn: "() "))).map(value)); ands.append { set.contains($0[i]) != (op == "not in") }
                default: let p = "^" + NSRegularExpression.escapedPattern(for: w).replacingOccurrences(of: "%", with: ".*").replacingOccurrences(of: "_", with: ".") + "$"; ands.append { ($0[i].range(of: p, options: op == "ilike" ? [.regularExpression, .caseInsensitive] : .regularExpression) != nil) != (op == "not like") }
                }
            }
            all.append(ands)
        }
        return .success { r in all.contains { $0.allSatisfy { $0(r) } } }
    }
}
