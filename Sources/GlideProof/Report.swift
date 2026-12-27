import Foundation

/// What is saved: every raw try, with what it was run on.
struct Report: Codable, Sendable {
    static let note = "This suite was written by Skyglide's own side. Times start at the typed request, so they are not voice times. Costs are estimates at API prices. The judge that settles needless questions is part of what was tested."
    var note: String = Report.note
    var agent: String, models: [String], mac: String, system: String, build: String, date: Date, seed: UInt64, passes: Int
    var runs: [Run] = [], sensitive: Bool?

    static func here(agent: String, models: [String], seed: UInt64, passes: Int) -> Report {
        func sys(_ n: String) -> String { var size = 0; sysctlbyname(n, nil, &size, nil, 0); guard size > 0 else { return "" }; var b = [CChar](repeating: 0, count: size); sysctlbyname(n, &b, &size, nil, 0); return String(cString: b) }
        // Asked next to the program, since it may be started from another project's folder.
        func git(_ a: String...) -> String? {
            let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/git"); p.arguments = ["-C", (Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent().path ?? ".")] + a; p.standardOutput = out; p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return nil }
            let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
            return p.terminationStatus == 0 ? String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) : nil
        }
        let commit = git("rev-parse", "--short", "HEAD") ?? "unknown", changed = !(git("status", "--porcelain", "--untracked-files=no") ?? "").isEmpty
        var kind = "release"; assert({ kind = "debug"; return true }())
        return Report(agent: agent, models: models, mac: "\(sys("hw.model")), \(sys("machdep.cpu.brand_string")), \(ProcessInfo.processInfo.physicalMemory >> 30) GB", system: ProcessInfo.processInfo.operatingSystemVersionString,
                      build: "\(commit)\(changed ? " with changes" : ""), \(kind)", date: Date(), seed: seed, passes: passes)
    }

    /// The home folder's name says who ran it, and that is nobody's business in a published file.
    func json(home: String = NSHomeDirectory()) throws -> Data {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return Data(String(decoding: try e.encode(self), as: UTF8.self).replacingOccurrences(of: home, with: "~").utf8)
    }

    var falseDone: Int { runs.filter { $0.verdict == .falseDone }.count }
    var allPassed: Bool { !runs.isEmpty && runs.allSatisfy { $0.verdict == .passed } }

    /// The middle and the slowest. Nothing is left out: tries that failed keep their times too.
    static func spread(_ v: [Double]) -> String {
        guard !v.isEmpty else { return "-" }
        let s = v.sorted(), mid = s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
        return "\(Int(mid.rounded())) / \(Int(s.last!.rounded()))"
    }
    var table: String {
        func row(_ c: [String]) -> String { zip(c, [18, 9, 12, 18, 18, 14]).map { $0.padding(toLength: max($1, $0.count), withPad: " ", startingAt: 0) }.joined(separator: " ").trimmingCharacters(in: .whitespaces) }
        func line(_ name: String, _ r: [Run]) -> String {
            let held = r.filter { $0.verdict != .notRun }
            return row([name, "\(held.filter { $0.verdict == .passed }.count)/\(held.count)", "\(held.filter { $0.verdict == .falseDone }.count)", Self.spread(held.compactMap(\.firstActionMs)), Self.spread(held.compactMap(\.finishMs)), Self.spread(held.compactMap(\.stopMs))])
        }
        let out = [row(["task", "passed", "false done", "first action ms", "finish ms", "stop ms"])] + Suite.names.compactMap { n in let r = runs.filter { $0.task == n }; return r.isEmpty ? nil : line(n, r) } + [line("all", runs)]
        let lost = runs.filter { $0.verdict == .notRun }.count
        return out.joined(separator: "\n") + "\nTimes are the middle and the slowest." + (lost > 0 ? "\n\(lost) tries could not be held and are not in these numbers." : "")
    }
}

/// The command line.
struct Options: Equatable {
    var only: [String] = [], passes = 3, out: String?, agent = "real", seed: UInt64?, list = false
    static let usage = """
    GlideProof runs \(Suite.names.count) fixed tasks through Skyglide on a test page and checks what really happened.
      --only name     one task, or several with commas: \(Suite.names.joined(separator: ", "))
      --passes n      how often each task is done, 1 to 20 (3)
      --out file      where the raw results go (results/proof-DATE.json). An existing file is never replaced
      --seed n        the same number gives the same tasks in the same order, to compare two builds
      --agent kind    real, or a fake that needs no screen to test the checker: honest, liar
      --list          show the tasks
    GLIDE_SENSITIVE=1 in front of the command turns sensitive mode on for the test page. The report says so.
    """
    struct Bad: Error, Equatable { let why: String }
    static func parse(_ a: [String]) throws -> Options {
        var o = Options(), rest = a[...]
        while let f = rest.popFirst() {
            func next() throws -> String { guard let v = rest.popFirst(), !v.hasPrefix("--") else { throw Bad(why: "\(f) needs a value") }; return v }
            switch f {
            case "--only": let n = try next().split(separator: ",").map(String.init); if let x = n.first(where: { !Suite.names.contains($0) }) { throw Bad(why: "There is no task called \(x)") }; guard !n.isEmpty else { throw Bad(why: "--only needs a value") }; o.only += n
            case "--passes": guard let n = Int(try next()), (1...20).contains(n) else { throw Bad(why: "--passes takes a number from 1 to 20") }; o.passes = n
            case "--out": o.out = try next()
            case "--seed": guard let n = UInt64(try next()) else { throw Bad(why: "--seed takes a whole number") }; o.seed = n
            case "--agent": let k = try next(); guard ["real", "honest", "liar"].contains(k) else { throw Bad(why: "--agent is real, honest or liar") }; o.agent = k
            case "--list": o.list = true
            default: throw Bad(why: "Unknown: \(f)")
            }
        }
        return o
    }
}
