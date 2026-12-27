import Foundation

/// The way Skyglide writes a git command that only shows something: no pager to stand still in, and nothing that git would start by itself.
/// `git status` becomes `git --no-pager -c core.fsmonitor=false status`. The gate lets only this form through without a question.
public enum QuietGit {
    public static let start = ["git", "--no-pager", "-c", "core.fsmonitor=false"], plain = ["--no-ext-diff", "--no-textconv"]
    private static let looks: Set<String> = ["status", "log", "diff", "show", "branch", "remote", "tag", "reflog", "shortlog", "rev-parse", "ls-files", "blame", "describe"]
    /// These can start a program of the project to show a file.
    public static let shows: Set<String> = ["diff", "show", "log"]
    /// Nil when the line is something else, or more than one command: then it stays as it was written.
    public static func written(_ line: String) -> String? {
        let l = line.trimmingCharacters(in: .whitespaces); guard l.hasPrefix("git "), !l.contains(where: { ";&|<>`$(){}\\\n\r#".contains($0) }) else { return nil }
        var rest = Substring(l.dropFirst(4)); if rest.hasPrefix("--no-pager ") { rest = rest.dropFirst(11) }
        rest = rest.drop { $0 == " " }; let sub = String(rest.prefix { $0 != " " }), args = rest.dropFirst(sub.count).trimmingCharacters(in: .whitespaces)
        guard looks.contains(sub) || ["stash list", "worktree list"].contains(String(rest)) else { return nil }
        return (start + [sub] + (shows.contains(sub) ? plain.filter { !args.split(separator: " ").contains(Substring($0)) } : []) + (args.isEmpty ? [] : [args])).joined(separator: " ")
    }
    /// The command as a person would have written it.
    public static func short(_ line: String) -> String {
        guard line.hasPrefix(start.joined(separator: " ") + " ") else { return line }
        return "git" + line.dropFirst(start.joined(separator: " ").count).replacingOccurrences(of: " " + plain.joined(separator: " "), with: "")
    }
}
