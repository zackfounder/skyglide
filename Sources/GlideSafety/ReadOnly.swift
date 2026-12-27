import Foundation
import GlideKit

/// Command lines that can only show something, so nobody needs to be asked: "git status", "ls -la", "SELECT count(*) FROM orders;".
/// A line is taken apart and every single part must be on a list. Whatever is not understood completely is not read only, and the usual question comes.
/// Never on the lists: pipes, redirects, substitutions, two commands in one line, variables, settings in front of a command, the network, options that write or start something, and names that sound like a secret.
enum ReadOnly {
    enum Place { case shell, sql }

    // MARK: Where the line stands
    private static let shells = whole("(?:\\([A-Za-z0-9_.-]{1,40}\\) )?(?:[A-Za-z0-9_.-]{1,60}@[A-Za-z0-9_.-]{1,80}(?: |:)?)?[A-Za-z0-9_.~/-]{0,200} ?[%$❯➜]")
    private static let bases = whole("(?:[A-Za-z0-9_-]{1,60}=[>#]|mysql>|MariaDB \\[[A-Za-z0-9_()]{1,60}\\]>|sqlite>)")
    /// A prompt with nothing behind it. A question of a program, a second line of a command (`quote>`, `->`) and the prompt of a script language are none.
    static func place(_ prompt: String) -> Place? {
        if hit(bases, prompt) { return .sql }
        return hit(shells, prompt) ? .shell : nil
    }
    /// The command that stands on the prompt now.
    static func standing(_ last: String) -> (line: String, place: Place)? {
        guard let end = last.firstIndex(where: { "%$❯➜>#".contains($0) }) else { return nil }
        let line = last[last.index(after: end)...]
        guard line.first == " ", let p = place(String(last[...end])) else { return nil }
        return (line.trimmingCharacters(in: CharacterSet(charactersIn: " ")), p)
    }
    /// What stands on the prompt, and nothing else, may run with Return.
    static func runs(_ last: String) -> Bool { standing(last).map { allows($0.line, $0.place) } ?? false }
    /// Git also reads the settings of the project, so for it the project counts as well.
    static func isGit(_ line: String) -> Bool { line == "git" || line.hasPrefix("git ") }
    static func allows(_ line: String, _ p: Place) -> Bool {
        guard !line.isEmpty, line.utf8.count <= 400, line.unicodeScalars.allSatisfy({ (0x20...0x7E).contains($0.value) }) else { return false }
        return p == .shell ? command(line) : query(line)
    }

    // MARK: A shell command
    /// The words of a line, or nil when the shell would do more with it than split it. `quoted` holds the numbers of the words that stood in quotes.
    static func words(_ line: String) -> (all: [String], quoted: Set<Int>)? {
        var out: [String] = [], quoted: Set<Int> = [], now = "", open: Character?, any = false
        func plain(_ c: Character) -> Bool { c.isASCII && (c.isLetter || c.isNumber) || "_./,:=@+^~-".contains(c) }
        for c in line {
            if let q = open {
                if c == q { open = nil } else if plain(c) || " ?*()".contains(c) { now.append(c) } else { return nil }
            } else if c == "'" || c == "\"" {
                guard !any else { return nil }                  // a quote in the middle of a word
                open = c; any = true; quoted.insert(out.count)
            } else if c == " " { if any { out.append(now); now = ""; any = false } }
            else if plain(c), !(any && quoted.contains(out.count)) { now.append(c); any = true } else { return nil }
        }
        guard open == nil else { return nil }
        if any { out.append(now) }
        // "=ls" is replaced by a path, "~name" by the home of somebody, "~+" by a folder.
        for (i, w) in out.enumerated() where !quoted.contains(i) { if w.hasPrefix("=") || w.hasPrefix("^") || w.hasPrefix("~") && w != "~" && !w.hasPrefix("~/") { return nil } }
        return out.isEmpty ? nil : (out, quoted)
    }
    /// What is allowed behind a command: options as they are written, options that take the next word, and what the other words may be.
    private struct Rule {
        var flags: Set<String> = [], short = "", values: [String: NSRegularExpression] = [:], glued: [NSRegularExpression] = [], rest: ((String) -> Bool)?, most = 0, least = 0
        func fits(_ args: [String]) -> Bool {
            var i = 0, others = 0, ended = false
            while i < args.count {
                let a = args[i]; i += 1
                if !ended, a == "--" { guard rest != nil else { return false }; ended = true; continue }
                if !ended, a.hasPrefix("-") {
                    if flags.contains(a) || glued.contains(where: { hit($0, a) }) { continue }
                    if let v = values[a] { guard i < args.count, hit(v, args[i]) else { return false }; i += 1; continue }
                    if a.count > 1, !short.isEmpty, a.dropFirst().allSatisfy(short.contains) { continue }
                    return false
                }
                guard let rest, !a.isEmpty, !a.hasPrefix("-"), rest(a) else { return false }
                others += 1
            }
            return (least...max(least, most)).contains(others)
        }
    }
    private static let number = whole("[0-9]{1,6}"), day = whole("[A-Za-z0-9 :.,/-]{1,40}"), text = whole("[A-Za-z0-9 _./,:=@+^~?*()-]{1,80}")
    private static let revision = whole("[A-Za-z0-9_@.][A-Za-z0-9_./@^~-]{0,120}")
    /// Something in the project: a branch, a commit or a file below the current folder.
    private static func inside(_ w: String) -> Bool { hit(revision, w) && !w.contains("//") && !w.split(separator: "/", omittingEmptySubsequences: false).contains("..") }
    /// A folder to list. What macOS connects to when it is looked at is on the network.
    private static func folder(_ w: String) -> Bool {
        let l = w.lowercased()
        return hit(whole("[A-Za-z0-9_.~/][A-Za-z0-9_./@+~ -]{0,200}"), w) && !w.contains("//") && !["/net", "/network", "/volumes", "/home", "/dev", "/."].contains { l.hasPrefix($0) } && !(l.hasPrefix("/") && l.split(separator: "/").contains(".."))
    }
    private static let texts: Set<String> = ["md", "txt", "swift", "js", "jsx", "mjs", "ts", "tsx", "py", "rb", "go", "rs", "c", "h", "cpp", "java", "kt", "html", "css", "scss", "vue", "svelte", "log"]
    private static let named: Set<String> = ["README", "LICENSE", "LICENCE", "CHANGELOG", "Makefile", "Dockerfile", "package.json", "tsconfig.json", "Package.swift", "go.mod", "Cargo.toml"]
    /// A file of code or plain words below the current folder. Settings files are left out: they are where keys are kept.
    private static func file(_ w: String) -> Bool {
        guard inside(w), !w.contains("@"), !w.contains("~"), !w.contains("^") else { return false }
        let parts = w.split(separator: "/", omittingEmptySubsequences: false).map(String.init), n = parts.last ?? ""
        guard !parts.dropFirst(parts.first == "." ? 1 : 0).contains(where: { $0.hasPrefix(".") || $0.isEmpty }) else { return false }
        return named.contains(n) || n.split(separator: ".").count > 1 && texts.contains(n.split(separator: ".").last!.lowercased())
    }
    private static let looks: Set<String> = ["--stat", "--shortstat", "--numstat", "--name-only", "--name-status", "--summary", "--no-color", "--color", "-p", "--patch", "-w", "--ignore-all-space", "--word-diff"]
    private static let logs: Set<String> = looks.union(["--oneline", "--graph", "--all", "--decorate", "--no-decorate", "--merges", "--no-merges", "--reverse", "--first-parent", "--abbrev-commit", "--follow", "-i"])
    private static let counted = whole("-n?[0-9]{1,6}|--max-count=[0-9]{1,6}"), dated = whole("--(?:since|until|after|before|author|grep)=[A-Za-z0-9 :.,/@-]{1,60}"), styled = whole("--(?:pretty|format)=(?:oneline|short|medium|full|fuller)|--date=(?:short|iso|relative|local)")
    private static let git: [String: Rule] = [
        "status": Rule(flags: ["-s", "--short", "-b", "--branch", "-sb", "--long", "--porcelain", "-u", "-uno", "-uall", "--untracked-files", "--untracked-files=no", "--untracked-files=all", "--untracked-files=normal", "--ignored", "--show-stash"], rest: inside, most: 8),
        "log": Rule(flags: logs.union(QuietGit.plain), values: ["-n": number, "--since": day, "--until": day, "--after": day, "--before": day, "--author": day, "--grep": day], glued: [counted, dated, styled], rest: inside, most: 8),
        "diff": Rule(flags: looks.union(QuietGit.plain).union(["--cached", "--staged"]), rest: inside, most: 8),
        "show": Rule(flags: looks.union(QuietGit.plain).union(["--oneline", "-s", "--no-patch"]), rest: inside, most: 4),
        "branch": Rule(flags: ["-a", "--all", "-r", "--remotes", "-v", "-vv", "-l", "--list", "--show-current", "--merged", "--no-merged", "--no-color"]),
        "remote": Rule(), "tag": Rule(flags: ["-l", "--list"]), "reflog": Rule(),
        "shortlog": Rule(flags: ["-s", "-n", "-sn", "-ns", "--summary", "--numbered"], rest: inside, most: 1, least: 1),
        "rev-parse": Rule(flags: ["--abbrev-ref", "--short", "--show-toplevel", "--is-inside-work-tree", "--git-dir"], rest: inside, most: 1),
        "ls-files": Rule(flags: ["-m", "--modified", "-o", "--others", "-d", "--deleted", "--exclude-standard", "-c", "--cached"], rest: inside, most: 4),
        "blame": Rule(flags: ["-w"], glued: [whole("-L[0-9]{1,6},\\+?[0-9]{1,6}")], rest: inside, most: 2, least: 1),
        "describe": Rule(flags: ["--tags", "--always", "--all", "--long"], rest: inside, most: 1),
    ]
    private static let version = Rule(flags: ["--version"])
    private static let commands: [String: Rule] = [
        "pwd": Rule(flags: ["-P", "-L"]), "whoami": Rule(), "uptime": Rule(), "hostname": Rule(), "jobs": Rule(), "date": Rule(flags: ["-u"]),
        "sw_vers": Rule(flags: ["-productName", "-productVersion", "-buildVersion", "--productName", "--productVersion", "--buildVersion"]), "uname": Rule(short: "asnrvmp"),
        "id": Rule(short: "unGg"), "which": Rule(flags: ["-a"], rest: { hit(whole("[A-Za-z0-9_.+-]{1,60}"), $0) }, most: 6, least: 1),
        "echo": Rule(rest: { hit(text, $0) }, most: 20),
        "ls": Rule(short: "alhtrSRFGdApi1", rest: folder, most: 6),
        "df": Rule(short: "hHkm"), "du": Rule(short: "shHkmcx", values: ["-d": number], rest: folder, most: 6),
        "wc": Rule(short: "lwcm", rest: file, most: 8, least: 1), "tree": Rule(short: "ad", values: ["-L": number], rest: folder, most: 2),
        "cat": Rule(flags: ["-n"], rest: file, most: 4, least: 1),
        "head": Rule(values: ["-n": number, "-c": number], glued: [whole("-n?[0-9]{1,6}")], rest: file, most: 4, least: 1),
        "tail": Rule(values: ["-n": number, "-c": number], glued: [whole("-n?[0-9]{1,6}")], rest: file, most: 4, least: 1),
        "node": Rule(flags: ["--version", "-v"]), "npm": Rule(flags: ["--version", "-v"]), "python3": Rule(flags: ["--version", "-V"]), "swift": version, "ruby": Rule(flags: ["--version", "-v"]), "cargo": version, "rustc": version,
    ]
    /// These start something else when nothing but their name is written.
    private static let needsOption: Set<String> = ["node", "npm", "python3", "swift", "ruby", "cargo", "rustc"]
    private static let names = whole("[A-Za-z0-9_.*?-]{1,60}")
    private static func command(_ line: String) -> Bool {
        guard let (all, quoted) = words(line), !quoted.contains(0), !all.contains(where: secret), Commands.dangers(line).isEmpty, !Commands.showsSecrets(line) else { return false }
        let first = all[0], args = Array(all.dropFirst())
        switch first {
        case "git":
            if args == ["--version"] { return true }
            // Only as `QuietGit` writes it: no pager, and no program that a project names in its settings.
            guard Array(all.prefix(QuietGit.start.count)) == QuietGit.start else { return false }
            let a = Array(all.dropFirst(QuietGit.start.count)); if a == ["stash", "list"] || a == ["worktree", "list"] { return true }
            guard let s = a.first, let r = git[s] else { return false }
            let rest = Array(a.dropFirst()); return r.fits(rest) && showsNoLines(s, rest)
        case "grep":
            // The first word that is no option is what is looked for.
            let o = Array(args.prefix { $0.hasPrefix("-") }), r = args.dropFirst(o.count)
            return o.allSatisfy { $0.count > 1 && $0.dropFirst().allSatisfy("nilcwEFvo".contains) } && r.count >= 2 && hit(text, r.first!) && r.dropFirst().allSatisfy(file)
        case "find":
            guard let at = args.first, at == "." || inside(at) else { return false }
            var i = 1
            while i < args.count {
                guard i + 1 < args.count else { return false }
                let v = args[i + 1]
                switch args[i] {
                case "-name", "-iname": guard hit(names, v) else { return false }
                case "-type": guard v == "f" || v == "d" else { return false }
                case "-maxdepth": guard hit(number, v) else { return false }
                default: return false
                }
                i += 2
            }
            return true
        default:
            guard let r = commands[first], !(needsOption.contains(first) && args.count != 1) else { return false }
            return r.fits(args)
        }
    }
    private static let sums: Set<String> = ["--stat", "--shortstat", "--numstat", "--name-only", "--name-status", "--summary", "-s", "--no-patch"], patches: Set<String> = ["-p", "--patch", "--word-diff"]
    /// The changed lines of a settings file can hold a key. So lines are shown only of files that may be read, each named behind "--". Otherwise only names, numbers and the words of the commits.
    private static func showsNoLines(_ sub: String, _ a: [String]) -> Bool {
        if sub == "blame" { return a.last.map(file) ?? false }
        guard QuietGit.shows.contains(sub) else { return true }
        let end = a.firstIndex(of: "--") ?? a.count, options = Set(a[..<end]), paths = a[end...].dropFirst()
        guard options.isSuperset(of: QuietGit.plain) else { return false }
        if options.isDisjoint(with: patches), sub == "log" || !options.isDisjoint(with: sums) { return true }
        return !paths.isEmpty && paths.allSatisfy(file)
    }
    /// Anything whose name sounds like something private. Showing it on the screen would be enough to give it away.
    private static let secrets = Secrets.regex("env|secret|credential|passw|passwd|passe|token|api.?key|private|\\.pem|\\.key|\\.p12|\\.p8|\\.ssh|\\.aws|\\.gnupg|id_rsa|id_ed|netrc|npmrc|pgpass|keychain|wallet|history|cookie|shadow", .caseInsensitive)
    private static func secret(_ w: String) -> Bool { !Secrets.hits(secrets, w).isEmpty }

    // MARK: A question to a data base
    private static let calls: Set<String> = ["count", "sum", "avg", "min", "max", "coalesce", "round", "abs", "lower", "upper", "length", "date", "date_trunc", "now"]
    /// Words of the language that may stand before a bracket.
    private static let before: Set<String> = ["in", "and", "or", "not", "exists", "from", "where", "on", "select", "as", "having", "by", "when", "then", "else", "any", "all", "distinct", "over"]
    /// What changes, locks, writes to a file or runs something, wherever it stands.
    private static let never: Set<String> = ["into", "for", "insert", "update", "delete", "merge", "replace", "drop", "alter", "create", "truncate", "grant", "revoke", "set", "call", "do", "execute", "exec", "prepare", "copy", "load", "lock", "vacuum", "analyze", "explain", "attach", "detach", "pragma", "handler", "procedure", "returning", "outfile", "dumpfile", "begin", "commit", "rollback", "with", "recursive", "share", "notify", "listen", "reset", "refresh", "reindex", "cluster", "comment", "declare", "fetch", "table", "values", "nowait", "sleep", "benchmark"]
    private static let guarded = Secrets.regex("^(?:pg_|mysql|sqlite_|information_schema|performance_schema|vault|auth$)|pass|secret|token|credential|hash|salt|otp|key|private|ssn|iban|card|cvv|session|cookie|2fa|mfa|recovery", .caseInsensitive)
    /// What belongs to a person. A star shows every column there is, so it always asks.
    private static let personal = Secrets.regex("mail|phone|mobile|(?:^|_)tel(?:$|_)|address|adresse|street|name|nom$|birth|(?:^|_)dob$|(?:^|_)ip$|login|message|(?:^|_)body$", .caseInsensitive)
    /// One SELECT that only reads. The letters of a text in quotes are never looked at as words.
    static func query(_ raw: String) -> Bool {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines); if s.hasSuffix(";") { s.removeLast() }
        guard !s.isEmpty, s.utf8.count <= 1000, s.unicodeScalars.allSatisfy({ (0x20...0x7E).contains($0.value) || $0 == "\n" || $0 == "\t" }), !s.contains("--"), !s.contains("/*"), !s.contains("*/") else { return false }
        enum Part: Equatable { case word(String), text, number, sign(Character) }
        var parts: [Part] = [], i = s.startIndex
        while i < s.endIndex {
            let c = s[i]
            if c.isWhitespace { i = s.index(after: i); continue }
            if c == "'" {
                var j = s.index(after: i), closed = false
                while j < s.endIndex {
                    if s[j] == "\\" { return false }
                    if s[j] == "'" { let n = s.index(after: j); if n < s.endIndex, s[n] == "'" { j = s.index(after: n); continue }; closed = true; break }
                    j = s.index(after: j)
                }
                guard closed else { return false }
                if case .word? = parts.last, i > s.startIndex, !s[s.index(before: i)].isWhitespace { return false }      // E'..', x'..'
                parts.append(.text); i = s.index(after: j); continue
            }
            if c.isLetter || c == "_" {
                let j = s[i...].firstIndex { !($0.isLetter || $0.isNumber || $0 == "_") } ?? s.endIndex
                parts.append(.word(s[i..<j].lowercased())); i = j; continue
            }
            if c.isNumber {
                let j = s[i...].firstIndex { !($0.isNumber || $0 == ".") } ?? s.endIndex
                if j < s.endIndex, s[j].isLetter || s[j] == "_" { return false }
                parts.append(.number); i = j; continue
            }
            guard ",.*()=<>!+-/%".contains(c) else { return false }
            parts.append(.sign(c)); i = s.index(after: i)
        }
        guard parts.first == .word("select"), parts.count >= 2 else { return false }
        if describes(parts.map { if case .word(let w) = $0 { return w }; if case .sign(let c) = $0 { return String(c) }; return "'" }) { return true }
        var depth = 0
        for (n, p) in parts.enumerated() {
            let last = n > 0 ? parts[n - 1] : nil, next = n + 1 < parts.count ? parts[n + 1] : nil
            switch p {
            case .word(let w):
                guard !never.contains(w), Secrets.hits(guarded, w).isEmpty else { return false }
                // A table may be called so, and how many there are says nothing about anybody. What stands in the column does.
                let counted = last == .sign("(") && n > 1 && parts[n - 2] == .word("count") || last == .word("distinct") && n > 2 && parts[n - 2] == .sign("(") && parts[n - 3] == .word("count")
                if !Secrets.hits(personal, w).isEmpty, !counted, last != .word("from"), last != .word("join") { return false }
                if next == .sign("("), !before.contains(w) { guard calls.contains(w), last != .sign(".") else { return false } }
            case .sign("("): depth += 1
            case .sign(")"): depth -= 1; if depth < 0 { return false }
            // count(*) shows a number, 2 * price is a sum, and * alone shows every column there is.
            case .sign("*"): if last == .word("select") || last == .sign(".") || last == .sign(",") || last == .word("distinct") || last == .word("all") { return false }
            default: break
            }
        }
        return depth == 0
    }
    /// Which tables and columns there are, without a word of what is in them.
    private static func describes(_ w: [String]) -> Bool {
        let columns: Set<String> = ["table_name", "table_schema", "table_type", "column_name", "data_type", "is_nullable", "ordinal_position", "column_default", ","]
        guard let f = w.firstIndex(of: "from"), f > 1, w[1..<f].allSatisfy(columns.contains), w.count >= f + 4, w[f + 1] == "information_schema", w[f + 2] == ".", ["tables", "columns"].contains(w[f + 3]) else { return false }
        return w[(f + 4)...].allSatisfy { columns.contains($0) || ["where", "and", "or", "order", "by", "asc", "desc", "=", "'"].contains($0) }
    }

    private static func whole(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: "\\A(?:" + p + ")\\z") }
    private static func hit(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
}
