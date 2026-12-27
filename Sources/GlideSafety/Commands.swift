import Foundation
import GlideKit

/// What the gate knows about a command line. One yes covers one command: the card shows the whole line, and the Return after it runs exactly that line or asks again.
enum Commands {
    /// A line that was allowed to be typed, and what stood on the last line before it.
    struct Line { let text: String, before: String, app: AppRef, window: String, at: Date }

    static func isShell(_ a: AppRef) -> Bool { LongText.isShell(a.bundleID) }
    /// The text that has the cursor, since a window can hold more than one command line. The last one when none says so.
    private static func lines(_ s: Snapshot) -> ScreenElement? {
        if let f = RiskAssessor.focused(s), Surface.editable.contains(f.axRole), !Surface.isSearch(f) { return f }
        return s.elements.last { Surface.editable.contains($0.axRole) && !Surface.isSearch($0) }
    }
    /// The last line that holds anything: the prompt, a command on it, or the question of a program.
    static func last(_ s: Snapshot?) -> String {
        guard let v = s.flatMap(lines)?.value else { return "" }
        return lastWritten(v).trimmingCharacters(in: .whitespaces)
    }
    /// The same with every character that stands there, also those nobody can see.
    static func lastWritten(_ v: String) -> String { v.split(whereSeparator: \.isNewline).last { !$0.allSatisfy(\.isWhitespace) }.map(String.init) ?? "" }
    static func written(_ s: Snapshot) -> String { lastWritten(lines(s)?.value ?? "").trimmingCharacters(in: CharacterSet(charactersIn: " ")) }
    static func isLine(_ id: Int, _ s: Snapshot) -> Bool { lines(s)?.id == id }
    /// One line without the Return some write behind it. Nil when it holds more than one, or something that is no plain character.
    static func plain(_ t: String) -> String? {
        let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty || s.unicodeScalars.contains { [.control, .format, .lineSeparator, .paragraphSeparator].contains($0.properties.generalCategory) } ? nil : s
    }
    static func isPrompt(_ l: String) -> Bool { l.last.map { "%$❯➜>".contains($0) } ?? false }
    private static let asks = Secrets.regex("(password|passphrase|passcode|passwort|mot de passe|phrase secr[eè]te|verification code|one.time (code|password)|otp|api key|token|secret|\\bpin)\\b[^:?>]{0,80}[:?>]\\s*$", .caseInsensitive)
    /// A program waits for a password. What is typed now would be one.
    static func wantsSecret(_ s: Snapshot?) -> Bool { !Secrets.hits(asks, last(s)).isEmpty }

    // MARK: What a line can do
    static let deletes = "This can delete or overwrite files for good.", rights = "This runs with full rights or changes how the Mac is set up.", web = "This runs a program straight from the web.",
               outside = "This reaches outside this Mac or changes something live.", installs = "This installs software.", ends = "This ends running programs."
    private static let table: [(String, String)] = [
        ("(curl|wget|fetch)\\b.*\\|\\s*(sudo\\s+)?(\\S*/)?(sh|bash|zsh|fish|python3?|node|ruby|perl|osascript)\\b|(sh|bash|zsh|eval|source)\\b.*(\\$\\(|`|<\\()\\s*(curl|wget)", web),
        ("(rm|rmdir|unlink|shred|dd|srm|truncate|mkfs\\S*|trash)|-delete|--delete|git\\s+(clean|reset|restore|rebase|filter\\S*|stash\\s+(drop|clear)|checkout\\s+(\\S+\\s+)?(--|\\.))|branch\\s+(-d|--delete)|diskutil|tee|sed\\s+(-\\S+\\s+)*-i\\S*|drop|delete|destroy|purge|prune|wipe|reset|mv|xargs", deletes),
        ("(sudo|su|doas|chmod|chown|launchctl|csrutil|spctl|security|systemsetup|dscl|defaults|crontab|scutil|networksetup|osascript|visudo|nvram|pmset|tccutil|passwd|chflags|xattr|softwareupdate|eval)", rights),
        ("(kill|pkill|killall|shutdown|reboot|halt)", ends),
        ("(ssh|scp|sftp|rsync|curl|wget|nc|push|publish|deploy\\S*|release|promote|rollback|migrate\\S*|terraform|kubectl|helm|aws|gcloud|az|gh|glab|vercel|netlify|wrangler|heroku|fly|flyctl|supabase|stripe|psql|mysql|mongosh?|redis-cli)|\\S*(prod|production|live)", outside),
        ("install|(npm|pnpm|yarn|bun|pip3?|cargo|gem|poetry|uv|go)\\s+(add|i|ci|get|update|upgrade|sync)|npx|bunx|dlx|brew|apt|apt-get|pipx|uvx", installs),
    ]
    private static let rules = table.map { (Secrets.regex("(?<![A-Za-z0-9_])(?:" + $0.0 + ")(?![A-Za-z0-9_])", .caseInsensitive), $0.1) }
    /// What speaks against a line, strongest first. Empty means no list knows it, not that it is harmless.
    static func dangers(_ line: String) -> [String] {
        // "npm run db:migrate" holds the word as well.
        let l = line.replacingOccurrences(of: ":", with: " "); var out = rules.filter { !Secrets.hits($0.0, l).isEmpty }.map(\.1)
        if !Secrets.hits(overwrites, line).isEmpty, !out.contains(deletes) { out.append(deletes) }
        return out
    }
    private static let overwrites = Secrets.regex("(?<![>&0-9])[0-9]?>(?![>&])(?!\\s*/dev/null)")
    private static let shows = [
        Secrets.regex("(?<![A-Za-z0-9_])(cat|bat|less|more|head|tail|grep|rg|awk|sed|cut|sort|strings|xxd|base64|nl|tac|pbcopy|open|code|vim?|nano)(?![A-Za-z0-9_]).*(\\.env(?!\\.(example|sample|template))|id_(rsa|ed25519|ecdsa|dsa)(?!\\.pub)|\\.pem\\b|\\.p12\\b|\\.p8\\b|\\.key\\b|\\.netrc|\\.npmrc|\\.pgpass|credentials|\\.aws/|_history\\b)", .caseInsensitive),
        Secrets.regex("(^|[;&|(`]\\s*|[%$#❯➜>]\\s+|sudo\\s+)(printenv|env|set|export(\\s+-p)?|history|declare|typeset)\\s*($|[;&|>])", .caseInsensitive), Secrets.regex("printenv\\s+\\S|\\becho\\b.*\\$\\{?\\w*(key|token|secret|pass|pwd)", .caseInsensitive),
        Secrets.regex("security\\s+(find|dump|export)|env\\s+(pull|get)|secrets?\\s+(view|get|read|reveal)|get\\s+secrets?\\b|print-access-token|\\benviron\\b|process\\.env|config\\s+--?l(ist)?\\b|heroku\\s+config|config\\s+get\\s+\\S*(token|key)|auth\\s+token|ps\\s+\\S*e\\S*ww", .caseInsensitive),
    ]
    /// What it prints would stand on the screen, and Skyglide reads the screen.
    static func showsSecrets(_ line: String) -> Bool { shows.contains { !Secrets.hits($0, line).isEmpty } }

    // MARK: The user's own words
    private static let runs: Set<String> = ["run", "execute", "launch", "type", "start", "with", "using", "via", "lance", "lancer", "lancez", "execute", "executer", "executez", "tape", "taper", "tapez", "avec", "demarre", "demarrer"]
    private static let after: Set<String> = ["in", "and", "then", "please", "again", "once", "now", "dans", "et", "puis", "encore", "maintenant", "stp"]
    private static let doubts = Intent.no.union(["how", "why", "what", "should", "would", "if", "when", "before", "until", "ask", "unless", "comment", "pourquoi", "quoi", "que", "si", "quand", "avant", "demande", "demander", "sauf", "dont", "n"])
    /// "Run npm test in the Terminal": the very command stands in what the user said or typed now, whole and as an order, and nothing speaks against it.
    static func spoken(_ line: String, _ r: Request) -> Bool {
        guard line.count >= 3, !line.contains(where: { ";&|<>`$(){}\\*!\n".contains($0) }), dangers(line).isEmpty, !showsSecrets(line) else { return false }
        for s in r.text.components(separatedBy: CharacterSet(charactersIn: "\n!?")).flatMap({ $0.components(separatedBy: ". ") }) {
            guard let at = s.range(of: line, options: .caseInsensitive), at.lowerBound > s.startIndex, " \"“«`'\u{00A0}\u{202F}".contains(s[s.index(before: at.lowerBound)]) else { continue }
            let head = Fold(String(s[..<at.lowerBound])).tokens, rest = String(s[at.upperBound...]), next = Fold(rest).tokens.first
            guard let verb = head.last, runs.contains(verb), Set(head).isDisjoint(with: doubts), Set(Fold(rest).tokens).isDisjoint(with: Intent.no) else { continue }
            let first = rest.first
            if first == nil || ".,\"”»`'".contains(first!) && (rest.count == 1 || !rest.dropFirst().first!.isLetter && !rest.dropFirst().first!.isNumber) || first!.isWhitespace && next.map(after.contains) ?? true { return true }
        }
        return false
    }
    /// "Stop the dev server": the words are about what runs in the terminal.
    static func stops(_ r: Request) -> Bool {
        let verbs: Set<String> = ["stop", "kill", "interrupt", "quit", "end", "restart", "cancel", "arrete", "arreter", "arretez", "interromps", "interrompre", "coupe", "couper", "relance", "relancer", "redemarre", "redemarrer"],
            things: Set<String> = ["server", "serveur", "command", "commande", "process", "processus", "script", "build", "terminal", "watcher", "test", "tests"]
        return Intent.said(r, about: verbs, no: Intent.no.union(["how", "should", "if", "when", "comment", "si", "quand"])) { !$0.isDisjoint(with: verbs) && !$0.isDisjoint(with: things) }
    }

    // MARK: Files in a code editor
    private static let file = Secrets.regex("^(\\.?[\\w@+-]+(\\.[\\w@+-]+)*\\.\\w{1,10}|\\.\\w+|Dockerfile|Makefile)(?=$|[,;]| [•-])")
    private static let starts = [".zsh", ".bash", ".profile", ".zprofile", ".zlogin", ".gitconfig", ".git-", ".npmrc", ".netrc", ".ssh", "authorized_keys", "sudoers", "crontab", ".envrc", ".command"]
    /// A file that is open in a code editor is a text like any other. The command line at the bottom of the same window is not, and neither is a file nobody can name.
    static func isFile(_ e: ScreenElement?, _ s: Surface) -> Bool {
        guard s.terminal, !isShell(s.app), Surface.starts(s.app, ["com.microsoft.vscode", "com.todesktop", "dev.zed", "com.apple.dt.xcode", "com.jetbrains"]), let e, Surface.editable.contains(e.axRole), !e.isWeb || !s.browser else { return false }
        // What a shell, git or ssh reads at every start can run something later, so a change there is asked about.
        guard !Fold.visible(e.label).lowercased().split(whereSeparator: { ", ".contains($0) }).prefix(1).contains(where: { n in starts.contains { n.hasPrefix($0) } }) else { return false }
        return !Secrets.hits(file, e.label).isEmpty && !Fold(e.label).hasAny(["terminal", "console", "shell", "zsh", "bash", "output", "chat", "search", "find"])
    }

    // MARK: Verdicts
    static func typed(_ new: String, into e: ScreenElement, _ s: Surface, _ r: Request, trusted: Bool) -> Assessment {
        if trusted, isFile(e, s), !Fold(new).deceptive { return .safe }
        guard isShell(s.app) else { return .ask(.command, []) }
        if wantsSecret(s.snap) { return .refuse(Refusal.both("The Terminal is waiting for a password, and I never type one. Type it yourself, then say \u{201C}continue\u{201D}.", "Le Terminal attend un mot de passe, et je n’en écris jamais. Tapez-le vous-même, puis dites «\u{202F}continue\u{202F}».")) }
        if showsSecrets(new) { return .refuse(Refusal.both("That command would show passwords or keys on the screen, and I read the screen. Run it yourself.", "Cette commande afficherait des mots de passe ou des clés à l’écran, et je lis l’écran. Lancez-la vous-même.")) }
        if Fold(new).deceptive { return .ask(.command, ["This text contains hidden or look-alike characters."]) }
        if trusted, let line = plain(new), isPrompt(last(s.snap)), spoken(line, r) { return .safe }
        // Something may already stand there, half a command or a question. What runs is both together.
        let there = last(s.snap); return .ask(.command, dangers(isPrompt(there) || there.isEmpty ? new : there + " " + new))
    }
    /// Nil leaves the key to the usual rule, which asks.
    static func key(_ mods: Set<String>, _ key: String, _ s: Surface, _ r: Request, trusted: Bool) -> Assessment? {
        guard isShell(s.app) else { return trusted && mods == ["cmd"] && key == "s" && isFile(RiskAssessor.focused(s.snap), s) ? .safe : nil }
        if mods == ["ctrl"], key == "c" { return trusted && stops(r) ? .safe : nil }
        if wantsSecret(s.snap) { return typed("", into: ScreenElement(id: 0, role: "textarea", label: ""), s, r, trusted: false) }
        guard key == "return" else { return nil }
        let l = last(s.snap); if showsSecrets(l) { return typed(l, into: ScreenElement(id: 0, role: "textarea", label: ""), s, r, trusted: false) }
        return .ask(.command, dangers(l))
    }
    /// The Return that belongs to a line with a yes. Only on a fresh look, in the same window, with that line and nothing else on the prompt.
    static func runs(_ l: Line, _ now: Snapshot) -> Bool {
        guard now.app == l.app, now.window == l.window else { return false }
        func tight(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        return tight(last(now)) == tight(l.before + " " + l.text)
    }
    static let words: [String: String] = [
        deletes: "Cette commande peut supprimer ou écraser des fichiers pour de bon.", rights: "Cette commande a tous les droits ou change des réglages du Mac.", web: "Cette commande lance un programme venu du web.",
        outside: "Cette commande agit hors de ce Mac ou sur quelque chose en ligne.", installs: "Cette commande installe un logiciel.", ends: "Cette commande arrête des programmes.",
    ]
    static func title(_ a: Action, fr: Bool) -> (String, String)? {
        switch a {
        case .setText, .appendText, .key("return"), .key("enter"): return fr ? ("Lancer cette commande ?", "Lancer") : ("Run this command?", "Run")
        default: return nil
        }
    }
}
