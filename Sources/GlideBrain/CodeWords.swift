import Foundation
import GlideKit

/// What the user wants from Claude Code, read from their own words with plain patterns.
enum CodeAsk: Equatable { case start([Job]), say(String), stop(all: Bool), status; struct Job: Equatable { var task: String, folder: String? } }

enum CodeWords {
    private static func groups(_ p: String, _ s: String) -> [String]? {
        guard let r = try? NSRegularExpression(pattern: p, options: [.caseInsensitive, .dotMatchesLineSeparators]), let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
    }
    private static let polite = "^\\s*(?:(?:ok|okay|hey|please|now|then|so|skyglide|can|could|would|you|go ahead and|and|alors|maintenant|peux-tu|tu peux|pouvez-vous|pourrais-tu|stp|s['’]il te pla[iî]t|s['’]il vous pla[iî]t)[,\\s]+)*"
    private static let who = "(?:(?:a|an|another|a new|new|the|my|un|une|un autre|une autre|une nouvelle|le|mon|session|session de|instance de|of)\\s+)*claude(?:\\s+code|(?=\\s+(?:session|agent|instance)))(?:\\s+(?:session|agent|instance|terminal))?"
    private static let verbs = "(ask|tell|have|get|let|use|start|open|launch|run|make|spin up|demandez?|dis|dites|fais|faites|lance|lancez|d[ée]marre|ouvre|utilise|laisse)"

    /// `running`: a session is there. `asking`: its question is on the screen now. `names`: what the sessions are called.
    /// "Session" alone is also a lesson, a meeting or a login. It counts with Claude, code or agent beside it, with the name of a session, or as all there is: "stop the session".
    static func parse(_ said: String, running: Bool, asking: Bool, names: [String] = []) -> CodeAsk? {
        guard said.count < 4000 else { return nil }
        let t = " " + HandWords.fold(said) + " "
        func has(_ p: String) -> Bool { t.range(of: p, options: .regularExpression) != nil }
        let titles = Set(names.flatMap { HandWords.fold($0).split(separator: " ").map(String.init) }.filter { $0.count > 2 }).sorted(), title = titles.isEmpty ? "(?!)" : "(?:" + titles.joined(separator: "|") + ")"
        if running {
            let some = "(?:(?:the|this|that|these|those|all|both|every|la|les|l|cette|ces|toutes|tous) )", any = "(?:(?:the|this|that|these|those|all|both|every|my|our|of|other|last|first|second|running|current|background|le|la|les|l|mon|ma|mes|cette|ces|toutes|tous|autre|autres) )"
            let unit = "(?:sessions?|agents?)", place = "(?:project|folder|repo|projet|dossier|depot)"
            let it = "(?:\(any)*\(unit) (?:de )?claude code |\(any)*(?:\(title) )*(?:claude code|(?:claude|code|coding)(?= \(unit) )) (?:\(unit) )?|\(some)+(?:\(title) )*\(unit) )(?:(?:in|on|for|about|of|dans|sur|pour|du|de) (?:\\w+ ){0,3}?(?:\(place)|\(title)) (?:(?:\(place)|\(title)) )*)?"
            let lead = "^ (?:(?:please|ok|okay|so|now|hey|and|then|skyglide|glide|stp|et|alors|can you|could you|tu peux|peux tu) )*", tail = "(?:(?:now|please|right now|right away|at once|immediately|for me|so far|yet|already|stp|svp|maintenant|tout de suite|deja|s il te plait|s il vous plait) )*$"
            if has(lead + "(?:stop|cancel|end|kill|quit|close|abort|arrete|arretez|arreter|stoppe|annule|termine|coupe) " + it + tail) { return .stop(all: has(" (?:all|every|both|toutes|tous) ") || has(" (?:sessions|agents) ")) }
            for p in ["how (?:is|are|s) \(it)(?:(?:doing|going|coming along|getting on|progressing|along) )?", "how far (?:along )?(?:is|are|has) \(it)(?:(?:along|got|gotten|come) )?", "(?:what|where) (?:is|are|s) \(it)(?:doing|working on|up to|at|waiting for|busy with) ",
                      "(?:what (?:is|s) |show me |tell me |give me )?the (?:status|state|progress) of \(it)", "(?:is|are|has|have|did) \(it)(?:(?:still|already) )?(?:done|finished|finish|ready|working|running|stuck|waiting|busy|going) (?:with it )?", "check on \(it)", "(?:any |what )?(?:news|update) (?:from|on|of) \(it)",
                      "(?:show|list|show me) \(any)*(?:claude code|claude|code) (?:sessions|agents) ", "(?:which|what|how many) (?:(?:claude code|claude|code) )?(?:sessions|agents) are (?:still )?(?:running|working) ", "(?:which|what|how many) (?:claude code|claude) (?:sessions|agents) (?:are (?:open|there)|do i have) ",
                      "ou en (?:est|sont) \(it)", "(?:que|qu est ce que) (?:fait|font) \(it)", "comment (?:va|vont|avance|avancent|se passe|s en sort|s en sortent) \(it)", "est ce que \(it)(?:(?:a|ont) (?:fini|termine)|(?:est|sont) (?:pret|prete|fini|finie|bloque|bloquee)|travaille|travaillent|tourne|tournent|avance|avancent) (?:encore |toujours )?",
                      "quel est l (?:etat|avancement) de \(it)", "quelles sessions (?:claude code )?(?:tournent|travaillent|sont en cours) ", "montre (?:moi )?\(any)*sessions claude(?: code)? "] where has(lead + p + tail) { return .status }
        }
        let fresh = has(" (?:new|another|second|nouvelle|nouveau|autre|deuxieme) (?:claude|session|one) ")
        if running, !fresh, !ClaudeWords.onlyReports(said), folder(in: said) == nil {
            let to = "(?:to\\s+|à\\s+|a\\s+)?", the = "(?:(?:the|my|la|le|ma|l['’])\\s*)?", then = "[\\s,:]+(?:(?:to|that|with the|with|de|que)\\s+|d['’]|qu['’])?(.+)$", all = "(?:tell|ask|answer|reply|message|write|dis|dites|r[ée]ponds|demande|[ée]cris)\\s+"
            var kinds = [polite + all + to + the + "(?:\(title)\\s+)*claude\\s+code(?:\\s+(?:session|agent|instance|one))?(?!\\s+(?:support|team|users?|people|docs?|community|developers?|fans?)\\b)" + then,
                         polite + all + to + "(?:the|la|le)\\s+(?:\(title)\\s+)+(?:session|agent|one)" + then,
                         polite + all + to + "(?:the|this|that|la|cette)\\s+(?:code\\s+|coding\\s+)?session(?=\\s*[,:]|\\s+(?:to|that|with|que|de)\\s|\\s+(?:d|qu)['’])" + then]
            // "Claude" alone means the session only while its question is there, and only for an answer.
            if asking { kinds.append(polite + "(?:tell|answer|reply|dis|dites|r[ée]ponds)\\s+" + to + "claude" + then) }
            for k in kinds { if let g = groups(k, said) { return .say(g[1]) } }
        }
        var rest: String?, hint: String?
        if let g = groups(polite + verbs + "\\s+(?:[àa]\\s+|avec\\s+|par\\s+)?" + who + "([\\s,:]*)(.*)$", said) {
            // "Open Claude Code in the browser" only opens it. A verb of starting needs the work behind it.
            let opens = groups("^(?:open|ouvre)$", g[1]) != nil, starts = opens || groups("^(?:get|use|start|launch|run|make|spin up|lancez?|d[ée]marre|utilise)$", g[1]) != nil
            let give = "(?:and|et)\\s+(?:ask|tell|have|get|let|demande|dis)\\b", work = "^(?:to|pour|\(give)" + (opens ? "" : "|for|and|et") + ")\\b", there = "^(?:in|inside|on|within|dans|sur)\\s.{2,80}?[\\s,:]+(?:to|pour|\(give)" + (opens ? "" : "|and|et") + ")\\s"
            if starts, !g[2].contains(":"), groups(work, g[3]) == nil, groups(there, g[3]) == nil { return nil }
            rest = g[3]
        }
        else if has(" (?:project|folder|repo|repository|codebase|projet|dossier|depot) "), !has(" claude (?:app|desktop|chat|ai) "), let g = groups(polite + "(?:ask|tell|have|get|let|demandez?|dis)\\s+(?:[àa]\\s+)?claude\\s+(?=to\\s|de\\s|d['’]|fix|build|add|write|run|update|refactor|clean|make|change|find|review|test)(.*)$", said) { rest = g[1] }
        guard var task = rest else { return nil }
        // "in my shop folder and ask it to fix the login"
        if let g = groups("^(?:in|inside|on|for|within|dans|sur)\\s+(.{2,80}?)[\\s,:]+(?:to|and\\s+(?:ask|tell|have|get|let)\\s+it(?:\\s+to)?|and|et\\s+(?:demande|dis)[\\s-]lui\\s+(?:de|d['’])|pour|et|:)\\s*(.+)$", task) { hint = g[1]; task = g[2] }
        task = task.replacingOccurrences(of: "^(?:to\\s+|and\\s+(?:ask|tell|have|let)\\s+it\\s+(?:to\\s+)?|and\\s+|et\\s+(?:demande|dis)[\\s-]lui\\s+(?:de\\s+|d['’])|de\\s+|d['’]|pour\\s+|qu['’]il\\s+|:\\s*)", with: "", options: [.regularExpression, .caseInsensitive])
        task = withoutReport(task)
        guard task.split(whereSeparator: \.isWhitespace).count >= 2 else { return nil }
        let cut = "(?:\\s*[,;]\\s*|\\s+)(?:and|et|puis)\\s+(?:another(?:\\s+one|\\s+session)?|a\\s+second(?:\\s+one|\\s+session)?|un\\s+autre|une\\s+autre|une\\s+deuxi[èe]me)\\s+(?:to\\s+|for\\s+|de\\s+|d['’]|pour\\s+)"
        var parts: [String] = [], left = task
        while let r = left.range(of: cut, options: [.regularExpression, .caseInsensitive]) { parts.append(String(left[..<r.lowerBound])); left = String(left[r.upperBound...]) }
        parts.append(left)
        return .start(parts.prefix(4).map { .init(task: withoutReport($0), folder: folder(in: $0) ?? hint) })
    }
    /// "and tell me when it is done" is for Skyglide.
    static func withoutReport(_ s: String) -> String {
        let r = s.replacingOccurrences(of: "[\\s,;.]*(?:(?:and|then|et|puis)\\s+)*(?:(?:tell|notify|ping|warn|inform|let)\\s+me\\s+(?:know\\s+)?(?:when|once|as\\s+soon|if|how)|(?:dis|pr[ée]viens|avertis)[\\s-]moi\\s+(?:quand|d[èe]s|lorsque|si)|fais[\\s-]moi\\s+signe).*$", with: "", options: [.regularExpression, .caseInsensitive]).trimmingCharacters(in: .whitespacesAndNewlines)
        return r.isEmpty ? s : r
    }
    /// The words that name a folder: "in my shop project", "in ~/code/shop", "dans le dossier boutique". Nil when none are said, "" for "my project".
    static func folder(in s: String) -> String? {
        if let g = groups("(?:^|[\\s\"“«])((?:~|/)[^\\s\"”»,;]*[^\\s\"”»,;.])", s) { return g[1] }
        let of = "(?:project|folder|repo|repository|codebase|app|directory)", de = "(?:projet|dossier|d[ée]p[ôo]t|app|r[ée]pertoire)", pre = "(?:in|inside|on|for|of|from|dans|sur|pour|du|de)"
        for p in ["\\b\(pre)\\s+(?:the|my|our|this)?\\s*((?:[\\w.’'-]+\\s+){1,4}?)\(of)\\b", "\\b\(pre)\\s+(?:the|my|our)\\s+\(of)\\s+(?:called\\s+|named\\s+)?((?!to\\b|and\\b|so\\b|that\\b)[\\w.-]+)", "\\b(?:dans|sur|pour|du|de)\\s+(?:le|mon|ma|la|l['’]|notre)?\\s*\(de)\\s+(?:qui\\s+s['’]appelle\\s+)?((?!et\\b|pour\\b|de\\b)[\\w.-]+)"] {
            if let g = groups(p, s) { let n = g[1].trimmingCharacters(in: .whitespaces); if !["the", "my", "our", "this", "a", "mon", "le", "la"].contains(n.lowercased()) { return n } }
        }
        if groups("\\b(?:in|inside|on|dans|sur)\\s+(?:my|the|this|our|mon|ma|le|la|ce)\\s+(?:\(of)|\(de))\\b", s) != nil { return "" }
        return nil
    }
    /// One of the choices: its own words, its number or its place, with nothing around it but words of answering. Nil: none, or not certain.
    static func choice(_ said: String, _ options: [String]) -> Int? {
        let t = HandWords.fold(said), all = options.map(HandWords.fold); guard !t.isEmpty else { return nil }
        let same = all.indices.filter { all[$0] == t }; if !same.isEmpty { return same.count == 1 ? same[0] : nil }
        let before = "(?:(?:use|take|pick|choose|select|go with|go for|let s go with|i want|i d like|i would like|i ll take|i pick|i choose|make it|the|option|answer|yes|yeah|ok|okay|prends|prenez|choisis|choisissez|utilise|je veux|je choisis|je prends|va pour|oui|le|la|les|l) )*"
        let after = "(?: (?:please|one|option|then|thanks|thank you|stp|svp|s il te plait|s il vous plait|merci|alors))*"
        func fits(_ o: String) -> Bool { !o.isEmpty && t.range(of: "^\(before)\(NSRegularExpression.escapedPattern(for: o))\(after)$", options: .regularExpression) != nil }
        let hits = all.indices.filter { i in fits(all[i]) && !(all[i].range(of: "^(?:no|non|not|don t|never|jamais|ne)\\b", options: .regularExpression) != nil && t.range(of: "^(?:yes|yeah|ok|okay|oui)\\b", options: .regularExpression) != nil) }
        if !hits.isEmpty { return hits.count == 1 ? hits[0] : nil }
        let order = ["first|option 1|number 1|number one|option one|one|1|premier|premiere|numero 1|un", "second|option 2|number 2|number two|option two|two|2|deuxieme|numero 2|deux", "third|option 3|number 3|number three|option three|three|3|troisieme|numero 3|trois", "fourth|option 4|number 4|number four|option four|four|4|quatrieme|numero 4|quatre"]
        return order.indices.first { i in i < options.count && order[i].split(separator: "|").contains { fits(String($0)) } }
    }
    /// A bare yes or no, which is meant for whatever question stands there.
    static func isYesOrNo(_ s: String) -> Bool { HandWords.fold(s).range(of: "^(?:(?:yes|yeah|yep|yup|sure|ok|okay|no|nope|oui|ouais|non|d accord|go ahead|do it|vas y)(?: |$))+(?:please|thanks|merci)?$", options: .regularExpression) != nil }
    /// The question or one of its answers speaks of deleting, publishing, paying or sending.
    static func isGrave(_ q: CodeQuestion.Item) -> Bool {
        let all = HandWords.fold(([q.question] + q.options + q.details).joined(separator: " . "))
        return HandWords.has(all, HandWords.pays + HandWords.deletes) != nil || " \(all) ".range(of: " (?:delet|remov|eras|wip(?:e|ing)|drop|reset|revok|purg|destroy|uninstall|truncat|overwr|overrid|discard|prun|rm |clean up|clear|cancel|replac|publi|deploy|push|merg|releas|ship|go(?:ing)? live|live |production|prod |send|sent |e ?mail|mail|post(?:s|ed|ing)? |shar(?:e|ing)|submit|tweet|invit|upload|pay|paid|buy|bought|purchas|checkout|subscri|donat|upgrad|bill|charg|refund|transfer|supprim|effac|enlev|retir|reinit|revoq|desinstall|vid(?:er|e|ez) |annul|remplac|ecras|jet(?:er|te) |deploi|pouss|fusionn|envoi|envoy|partag|mettre en ligne|mise en ligne|achet|achat|paie|paye|abonn|factur|rembours|vir(?:er|ement))", options: .regularExpression) != nil
    }
    /// What answers "in which folder?": a path or the name of a folder, and nothing else. `sure`: it was said to be a folder.
    static func bareFolder(_ s: String) -> (name: String, sure: Bool)? {
        let t = s.trimmingCharacters(in: CharacterSet(charactersIn: " \t\n.!?,\"“”«»")), pre = "(?:(in|inside|on|for|dans|sur|pour)\\s+)?(?:(?:the|my|our|this|le|la|mon|ma|notre|l['’])\\s*)?", of = "(?:project|folder|repo|repository|directory|projet|dossier|d[ée]p[ôo]t|r[ée]pertoire)"
        if let g = groups("^(?:(?:in|inside|on|for|dans|sur|pour)\\s+)?((?:~|/)\\S*)$", t) { return (g[1], true) }
        if let g = groups("^\(pre)(?:\(of)\\s+)([\\w.-]+(?:\\s+[\\w.-]+){0,2})$", t) { return (g[2], !g[1].isEmpty) }
        if let g = groups("^\(pre)([\\w.-]+(?:\\s+[\\w.-]+){0,3}?)(\\s+\(of))?(?:\\s+please|\\s+stp)?$", t) { return (g[2], !g[1].isEmpty && !g[3].isEmpty) }
        return nil
    }
    /// Two or three words of the task, so that the user can speak of the session.
    static func name(_ task: String) -> String {
        let plain: Set<String> = ["the", "and", "with", "that", "this", "from", "into", "for", "fix", "add", "make", "please", "bug", "in", "my", "to", "a", "of", "on", "it", "so", "is", "les", "des", "une", "dans", "mon", "avec", "pour", "corrige", "corriger", "ajoute", "ajouter", "le", "la", "de", "du", "un", "et", "project", "folder", "projet", "dossier", "write", "update", "change", "all"]
        let w = HandWords.fold(CodeWords.folder(in: task).map { $0.isEmpty ? task : task.replacingOccurrences(of: $0, with: " ") } ?? task).split(separator: " ").map(String.init).filter { $0.count > 2 && !plain.contains($0) }
        return w.prefix(2).joined(separator: " ")
    }
}

/// Finds the folder the user named. Only names of folders are read, and only in the usual places for code.
struct CodeFolders: Sendable {
    let home: URL
    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }
    enum Found: Equatable { case one(URL), several([URL]), none([URL]), never }
    private static let own: Set<String> = ["library", "desktop", "documents", "downloads", "movies", "music", "pictures", "public", "applications"]

    /// A whole home, a disk or the system is no project.
    func isAllowed(_ u: URL) -> Bool {
        let p = u.resolvingSymlinksInPath().standardizedFileURL.path, h = home.resolvingSymlinksInPath().standardizedFileURL.path
        guard p != h, p.hasPrefix(h + "/") || p.hasPrefix("/Volumes/") && p.split(separator: "/").count > 2 else { return false }
        let first = p.hasPrefix(h + "/") ? p.dropFirst(h.count + 1).split(separator: "/").map(String.init) : ["x"]
        guard let f = first.first, !f.hasPrefix(".") else { return false }
        return f.lowercased() != "library" && !(first.count == 1 && Self.own.contains(f.lowercased()))
    }
    private func isFolder(_ u: URL) -> Bool { var d: ObjCBool = false; return FileManager.default.fileExists(atPath: u.path, isDirectory: &d) && d.boolValue }
    private func inside(_ u: URL) -> [URL] { ((try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey], options: [.skipsHiddenFiles, .skipsPackageDescendants])) ?? []).filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true && isAllowed($0) } }
    /// Documents and the desktop only when the user names them: macOS asks the user before an app may look there.
    private func all(_ said: String) -> [URL] {
        var roots = ["Projects", "Developer", "Code", "code", "dev", "src", "repos", "git", "GitHub", "Sites", "workspace"].map { home.appendingPathComponent($0) }
        if HandWords.has(said, ["desktop", "bureau"]) != nil { roots.append(home.appendingPathComponent("Desktop")) }
        if HandWords.has(said, ["documents"]) != nil { roots.append(home.appendingPathComponent("Documents")) }
        var seen = Set<String>(); return ([home] + roots.filter(isFolder)).flatMap(inside).filter { seen.insert($0.resolvingSymlinksInPath().path.lowercased()).inserted }
    }
    private static func bare(_ s: String) -> String { HandWords.fold(s).replacingOccurrences(of: " ", with: "") }

    func find(_ named: String?, said: String) -> Found {
        if let n = named, n.hasPrefix("/") || n.hasPrefix("~") {
            let u = n.hasPrefix("~") ? home.appendingPathComponent(String(n.dropFirst()).trimmingCharacters(in: CharacterSet(charactersIn: "/"))) : URL(fileURLWithPath: n)
            return !isFolder(u) ? .none([]) : isAllowed(u) ? .one(u.standardizedFileURL) : .never
        }
        let list = all(said)
        func when(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        let recent = list.filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent(".git").path) }.sorted { when($0) > when($1) }.prefix(4).map { $0 }
        if let n = named, !n.isEmpty {
            let key = Self.bare(n), same = list.filter { Self.bare($0.lastPathComponent) == key }
            if same.count == 1 { return .one(same[0]) }; if same.count > 1 { return .several(Array(same.prefix(4))) }
            let near = list.filter { let b = Self.bare($0.lastPathComponent); return key.count >= 4 && (b.hasPrefix(key) || b.hasSuffix(key)) }
            return near.isEmpty ? .none(recent) : .several(Array(near.prefix(4)))       // never taken for certain
        }
        // "Fix the login in paper-kites": the name of a real folder after such a word.
        let t = " " + HandWords.fold(said) + " "
        let told = list.filter { u in let f = HandWords.fold(u.lastPathComponent); return f.count >= 3 && ["in", "inside", "on", "for", "dans", "sur", "pour"].contains { p in ["", "the ", "my ", "le ", "la ", "mon ", "ma "].contains { t.contains(" \(p) \($0)\(f) ") } } }
        guard named == nil, let long = told.map({ HandWords.fold($0.lastPathComponent).count }).max() else { return .none(recent) }
        let best = told.filter { HandWords.fold($0.lastPathComponent).count == long }
        return best.count == 1 ? .one(best[0]) : .several(Array(best.prefix(4)))
    }
    /// Things in a folder that Claude Code starts by itself, without asking.
    func startsThings(_ u: URL) -> [String] { [".claude/settings.json", ".claude/settings.local.json", ".mcp.json"].filter { FileManager.default.fileExists(atPath: u.appendingPathComponent($0).path) } }
}
