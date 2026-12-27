import Foundation
import GlideKit

/// Zero AI commands. The whole utterance must be one known phrase with exactly one possible meaning, or the answer is nil
/// and the agent takes over. A nil costs a second, a wrong action costs trust, so every doubt is a nil.
///
/// `.scroll(element: nil, lines:)`: positive lines move down the page, negative lines move up.
/// `.press` needs a fresh snapshot of the front window.
public struct FastInstantLane: InstantLane {
    private let apps: @Sendable () -> [String]

    /// `apps` returns installed app names, without ".app". The default reads the standard Applications folders and caches them.
    public init(apps: (@Sendable () -> [String])? = nil) {
        if let apps { self.apps = apps } else { let c = InstalledApps(); c.refresh(); self.apps = { c.names } }
    }

    public func match(_ text: String, language: Language, snapshot: Snapshot?) -> Action? {
        guard let said = Phrase.clean(text) else { return nil }
        let words = said.split(separator: " ").map(String.init)
        if let k = BrowserPhrases.key(said, bundle: snapshot?.app.bundleID) { return .key(k) }      // before the word list, for "close this tab" and nothing else
        if let c = BrowserPage.command(text), let a = own(c, front: snapshot?.app) { return a }
        guard !words.isEmpty, words.count <= 12, Set(words).isDisjoint(with: Self.sensitive),
              !Self.sensitivePhrases.contains(where: { (" " + said + " ").contains(" " + $0 + " ") }) else { return nil }
        // Both languages: people mix them, typed text has no language, and a whole phrase match is just as certain.
        return Self.scroll(said) ?? app(said) ?? site(said) ?? Sites.search(said, text).map { .openURL($0) } ?? player(said, snapshot) ?? pressOrClick(said, snapshot)
    }
    var appNames: [String] { apps() }

    /// True for commands that change nothing and can be answered a moment early: open or switch to an app, open the front page of a site, and scroll.
    /// Not keys (Return can send a form) and not buttons. Apps that install things ask first, so they wait too.
    public func isHarmless(_ text: String, language: Language) -> Bool {
        switch match(text, language: language, snapshot: nil) {
        case .openApp(let n)?, .switchTo(let n)?: return Set(Phrase.normal(n).split(separator: " ")).isDisjoint(with: ["installer", "installation", "migration"])
        case .scroll?: return true
        case .openURL(let u)?: return !u.contains("?") && BrowserPage.of(u) == nil
        default: return false
        }
    }

    // MARK: Sensitive words. These always go through the agent, which sees the context.
    static let sensitive: Set<String> = [
        // English
        "send", "sends", "resend", "delete", "remove", "erase", "trash", "clear", "discard", "reset", "wipe", "destroy", "format",
        "buy", "pay", "purchase", "order", "checkout", "subscribe", "unsubscribe", "donate", "transfer", "withdraw", "deposit", "sell", "trade", "bid", "book",
        "submit", "post", "publish", "share", "tweet", "confirm", "approve", "accept", "agree", "allow", "authorize", "authorise", "grant", "sign", "yes", "ok", "okay", "continue", "proceed",
        "install", "uninstall", "quit", "close", "restart", "shutdown", "logout", "disable", "deactivate", "cancel", "block", "leave",
        "call", "dial", "invite", "merge", "deploy", "empty", "replace", "overwrite", "move", "rename", "password", "then",
        // French
        "envoyer", "envoie", "envoyez", "envoi", "renvoyer", "supprimer", "supprime", "supprimez", "suppression", "effacer", "efface", "effacez", "retirer", "vider", "vide", "corbeille", "reinitialiser", "jeter", "formater",
        "acheter", "achete", "achetez", "achat", "payer", "paye", "payez", "paie", "paiement", "commander", "commandez", "abonner", "desabonner", "virement", "transferer", "retrait", "vendre", "reserver", "donner",
        "soumettre", "poster", "publier", "publie", "publiez", "partager", "partage", "partagez", "confirmer", "confirme", "confirmez", "valider", "valide", "validez", "approuver", "accepter", "accepte", "acceptez", "autoriser", "autorise", "signer", "oui", "continuer", "poursuivre",
        "installer", "installe", "desinstaller", "quitter", "quitte", "quittez", "fermer", "ferme", "fermez", "redemarrer", "redemarre", "eteindre", "eteins", "deconnecter", "deconnexion", "desactiver", "annuler", "annule", "bloquer",
        "appeler", "appelle", "appelez", "inviter", "fusionner", "deployer", "remplacer", "remplace", "deplacer", "deplace", "renommer", "puis", "ensuite",
    ]
    static let sensitivePhrases = ["log out", "shut down", "don t save", "ne pas enregistrer", "check out", "and then", "et puis", "et apres", "mot de passe", "mettre a la poubelle"]

    // MARK: Scroll
    private static let numbers: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "twenty": 20,
        "un": 1, "une": 1, "deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "sept": 7, "huit": 8, "neuf": 9, "dix": 10, "vingt": 20,
    ]
    static let normalLines = 10, smallLines = 4, pageLines = 25, toEndLines = 1000

    private static let down: Set<String> = ["scroll down", "scroll downwards", "scroll the page down", "page down", "scroll down the page",
        "defile vers le bas", "defile en bas", "defiler vers le bas", "defilez vers le bas", "fais defiler vers le bas", "faire defiler vers le bas",
        "fais defiler la page vers le bas", "scrolle vers le bas", "scrolle en bas", "scroll vers le bas", "scroller vers le bas", "descends", "descend", "descends la page", "descendre", "descendez"]
    private static let up: Set<String> = ["scroll up", "scroll upwards", "scroll the page up", "page up", "scroll up the page", "scroll back up",
        "defile vers le haut", "defile en haut", "defiler vers le haut", "defilez vers le haut", "fais defiler vers le haut", "faire defiler vers le haut",
        "fais defiler la page vers le haut", "scrolle vers le haut", "scrolle en haut", "scroll vers le haut", "scroller vers le haut", "remonte", "remonte la page", "remonter", "remontez"]
    private static let bottom: Set<String> = ["scroll to the bottom", "scroll to bottom", "scroll all the way down", "scroll to the end", "scroll to the bottom of the page",
        "descends tout en bas", "defile tout en bas", "scrolle tout en bas", "va tout en bas", "descends en bas de la page", "va en bas de la page", "defile jusqu en bas"]
    private static let top: Set<String> = ["scroll to the top", "scroll to top", "scroll all the way up", "scroll to the top of the page", "scroll back to the top",
        "remonte tout en haut", "defile tout en haut", "scrolle tout en haut", "va tout en haut", "remonte en haut de la page", "va en haut de la page", "defile jusqu en haut"]
    private static let less: Set<String> = ["a bit", "a little", "a little bit", "slightly", "un peu", "un petit peu", "legerement"]
    private static let more: Set<String> = ["a lot", "beaucoup", "a page", "one page", "d une page", "une page"]
    private static let same: Set<String> = ["", "again", "more", "encore", "some more", "plus"]

    static func scroll(_ s: String) -> Action? {
        if bottom.contains(s) { return .scroll(element: nil, lines: toEndLines) }
        if top.contains(s) { return .scroll(element: nil, lines: -toEndLines) }
        for (set, sign) in [(down, 1), (up, -1)] {
            for phrase in set where s == phrase || s.hasPrefix(phrase + " ") {
                let rest = String(s.dropFirst(phrase.count)).trimmingCharacters(in: .whitespaces)
                if same.contains(rest) { return .scroll(element: nil, lines: sign * normalLines) }
                if less.contains(rest) { return .scroll(element: nil, lines: sign * smallLines) }
                if more.contains(rest) { return .scroll(element: nil, lines: sign * pageLines) }
                if let n = amount(rest) { return .scroll(element: nil, lines: sign * n) }
            }
        }
        return nil
    }
    /// "20 lines", "de deux pages".
    private static func amount(_ s: String) -> Int? {
        var w = s.split(separator: " ").map(String.init)
        if w.first == "by" || w.first == "de" { w.removeFirst() }
        guard w.count == 2, let n = Int(w[0]) ?? numbers[w[0]], (1...200).contains(n) else { return nil }
        switch w[1] {
        case "line", "lines", "ligne", "lignes": return n
        case "page", "pages": return n <= 20 ? n * pageLines : nil
        default: return nil
        }
    }

    // MARK: Apps
    static let openVerbs = ["open up", "open", "launch", "ouvre moi", "ouvre", "ouvrez", "ouvrir", "lance", "lancez", "lancer"]
    private static let switchVerbs = ["switch over to", "switch to", "switch back to", "passe a", "passe sur", "passez a", "passez sur", "passer a", "passer sur",
                                      "bascule sur", "bascule vers", "basculez sur", "basculer sur", "reviens sur", "retourne sur"]
    /// What people say -> what the app is called. Only used when that app is installed.
    private static let aliases: [String: String] = [
        "chrome": "Google Chrome", "vs code": "Visual Studio Code", "vscode": "Visual Studio Code", "visual studio": "Visual Studio Code",
        "word": "Microsoft Word", "excel": "Microsoft Excel", "powerpoint": "Microsoft PowerPoint", "outlook": "Microsoft Outlook", "teams": "Microsoft Teams",
        "edge": "Microsoft Edge", "brave": "Brave Browser", "zoom": "zoom.us", "iterm": "iTerm", "imessage": "Messages",
        "system settings": "System Settings", "system preferences": "System Settings", "reglages systeme": "System Settings", "reglages du systeme": "System Settings", "preferences systeme": "System Settings",
        "calendrier": "Calendar", "calculatrice": "Calculator", "calculette": "Calculator", "musique": "Music", "plans": "Maps", "rappels": "Reminders",
        "photo": "Photos", "apercu": "Preview", "dictaphone": "Voice Memos", "meteo": "Weather", "horloge": "Clock", "livres": "Books", "raccourcis": "Shortcuts",
        "moniteur d activite": "Activity Monitor", "terminal": "Terminal", "le finder": "Finder",
    ]

    private func app(_ s: String) -> Action? {
        if let name = Self.after(Self.openVerbs, s).flatMap(resolve) { return .openApp(name) }
        if let name = Self.after(Self.switchVerbs, s).flatMap(resolve) { return .switchTo(name) }
        return nil
    }
    private static let siteVerbs = openVerbs + ["go on to", "go onto", "go to", "go on", "take me to", "va sur", "vas sur", "allez sur", "aller sur", "emmene moi sur"]
    /// An installed app of that name wins, so "open Spotify" is never a page, and "go to" with such a name is left to the agent.
    private func site(_ s: String) -> Action? {
        guard let name = Self.after(Self.siteVerbs, s), resolve(name) == nil else { return nil }
        return Sites.address(name).map { .openURL($0) }
    }
    /// "Show my browsing history": the browser's own page. Bookmarks without a browser could be those of another app.
    private func own(_ c: BrowserPage.Command, front: AppRef?) -> Action? {
        if let n = c.app { return resolve(n).map { .openLink(c.page.address, app: $0) } }
        return c.page != .bookmarks || front.map { BrowserPage.isBrowser($0.bundleID) } == true ? .openURL(c.page.address) : nil
    }
    private func player(_ s: String, _ snapshot: Snapshot?) -> Action? {
        BrowserPhrases.player(s, (snapshot?.elements ?? []).filter { ["button", "menubutton", "checkbox"].contains($0.role.lowercased().replacingOccurrences(of: "ax", with: "", options: .anchored)) }.map { ($0.id, $0.label) }).map { .press(element: $0) }
    }
    private func resolve(_ said: String) -> String? {
        var wanted: Set<String> = [said]
        for lead in ["the ", "my ", "le ", "la ", "les ", "l application ", "l appli ", "l app ", "application ", "app "] where said.hasPrefix(lead) { wanted.insert(String(said.dropFirst(lead.count))) }
        for w in wanted { for end in [" app", " application"] where w.hasSuffix(end) { wanted.insert(String(w.dropLast(end.count))) } }
        for w in wanted { if let a = Self.aliases[w] { wanted.insert(Phrase.normal(a)) } }
        let keys = Set(wanted.map(Phrase.compact).filter { !$0.isEmpty })
        let found = Set(apps().filter { keys.contains(Phrase.compact(Phrase.normal($0))) })
        return found.count == 1 ? found.first : nil                          // two apps answer to that name: ask the agent
    }

    // MARK: Keys and buttons
    private static let pressVerbs = ["press on", "press", "hit", "tap on", "tap", "push", "appuie sur", "appuyez sur", "appuyer sur", "tape sur", "tapez sur"]
    private static let clickVerbs = ["click on", "click", "clique sur", "cliquez sur", "cliquer sur", "clic sur", "clique", "cliquez"]
    private static let keys: [String: String] = [
        "escape": "escape", "esc": "escape", "echap": "escape", "echappement": "escape", "tab": "tab", "tabulation": "tab",
        "return": "return", "enter": "return", "entree": "return", "retour": "return", "space": "space", "space bar": "space", "spacebar": "space", "espace": "space", "barre d espace": "space",
        "up arrow": "up", "arrow up": "up", "down arrow": "down", "arrow down": "down", "left arrow": "left", "arrow left": "left", "right arrow": "right", "arrow right": "right",
        "fleche du haut": "up", "fleche haut": "up", "fleche vers le haut": "up", "fleche du bas": "down", "fleche bas": "down", "fleche vers le bas": "down",
        "fleche gauche": "left", "fleche de gauche": "left", "fleche droite": "right", "fleche de droite": "right",
    ]
    /// Only shortcuts that are harmless or can be undone. Command Q, W, Return and Delete are left to the agent.
    private static let commandLetters: Set<String> = ["a", "b", "c", "f", "g", "i", "l", "n", "r", "s", "t", "u", "v", "x", "z"]
    private static let shiftCommandLetters: Set<String> = ["g", "t", "z"]

    private static func key(_ s: String) -> String? {
        var t = s
        for lead in ["the ", "la touche ", "touche ", "la "] where t.hasPrefix(lead) { t = String(t.dropFirst(lead.count)) }
        if t.hasSuffix(" key") { t = String(t.dropLast(4)) }
        if let k = keys[t] { return k }
        let w = t.replacingOccurrences(of: "⌘", with: "command ").replacingOccurrences(of: "+", with: " ").split(separator: " ").map(String.init)
        guard let letter = w.last, let first = w.first, ["command", "cmd", "commande"].contains(first) else { return nil }
        if w.count == 2, commandLetters.contains(letter) { return "cmd+" + letter }
        if w.count == 3, ["shift", "maj", "majuscule"].contains(w[1]), shiftCommandLetters.contains(letter) { return "cmd+shift+" + letter }
        return nil
    }

    private func pressOrClick(_ s: String, _ snapshot: Snapshot?) -> Action? {
        if let target = Self.after(Self.clickVerbs, s) { return Self.button(target, snapshot).map { .press(element: $0) } }
        guard let target = Self.after(Self.pressVerbs, s) else { return nil }
        if let k = Self.key(target) {
            // "press space" while a button is called Space could mean either.
            return Self.candidates(target, snapshot).isEmpty ? .key(k) : nil
        }
        return Self.button(target, snapshot).map { .press(element: $0) }
    }

    private static let pronouns: Set<String> = ["it", "this", "that", "here", "there", "them", "one", "button", "the button", "link", "the link", "ca", "cela", "ici", "la", "le", "celui la", "bouton", "le bouton", "lien", "le lien", "dessus"]
    private static let clickable: Set<String> = ["button", "menubutton", "checkbox", "radio", "radiobutton", "link", "popup", "popupbutton", "tab", "menuitem", "menubaritem", "switch", "disclosuretriangle"]
    private static let kinds: [String: Set<String>] = [
        "button": ["button", "menubutton", "popup", "popupbutton"], "link": ["link"], "tab": ["tab", "radio", "radiobutton"],
        "checkbox": ["checkbox", "switch"],
    ]
    private static let kindWords: [(String, String)] = [("button", "button"), ("bouton", "button"), ("link", "link"), ("lien", "link"), ("tab", "tab"),
                                                        ("onglet", "tab"), ("checkbox", "checkbox"), ("case", "checkbox")]

    private static func button(_ target: String, _ snapshot: Snapshot?) -> Int? {
        guard !pronouns.contains(target) else { return nil }
        let found = candidates(target, snapshot)
        guard found.count == 1, let one = found.first else { return nil }
        return one
    }
    /// Every element the words could mean, over every way to read them.
    private static func candidates(_ target: String, _ snapshot: Snapshot?) -> Set<Int> {
        guard let snapshot else { return [] }
        var readings: [(label: String, roles: Set<String>)] = [(target, clickable)]
        var bare = [target]
        for a in ["the ", "le ", "la ", "les ", "l ", "on "] where target.hasPrefix(a) { bare.append(String(target.dropFirst(a.count))) }
        for t in bare {
            readings.append((t, clickable))
            for (word, kind) in kindWords {
                if t.hasSuffix(" " + word) { readings.append((String(t.dropLast(word.count + 1)), kinds[kind]!)) }
                if t.hasPrefix(word + " ") { readings.append((String(t.dropFirst(word.count + 1)), kinds[kind]!)) }
            }
        }
        var out: Set<Int> = []
        for e in snapshot.elements {
            let role = e.role.lowercased().replacingOccurrences(of: "ax", with: "", options: .anchored)
            let label = Phrase.compact(Phrase.normal(e.label))
            guard !label.isEmpty else { continue }
            if readings.contains(where: { $0.roles.contains(role) && Phrase.compact($0.label) == label }) { out.insert(e.id) }
        }
        return out
    }

    /// The words after the longest matching verb.
    private static func after(_ verbs: [String], _ s: String) -> String? {
        verbs.filter { s.hasPrefix($0 + " ") }.max { $0.count < $1.count }.map { String(s.dropFirst($0.count + 1)) }
    }
}

/// Text clean up shared by what was said and what is on screen.
enum Phrase {
    private static let opening = ["please", "hey skyglide", "hey sky glide", "ok skyglide", "ok sky glide", "skyglide", "sky glide", "hey glide", "glide", "ok glide", "okay glide", "um", "uh", "euh", "ok", "okay", "alright", "hey", "can you please", "could you please", "can you", "could you", "would you", "will you",
                                  "i want you to", "i d like you to", "s il te plait", "s il vous plait", "stp", "svp", "peux tu", "tu peux", "pouvez vous", "vous pouvez", "est ce que tu peux", "est ce que vous pouvez", "pourrais tu", "pourriez vous", "alors", "bon"]
    private static let closing = ["please", "thanks", "thank you", "for me", "now", "right now", "s il te plait", "s il vous plait", "stp", "svp", "merci", "pour moi", "maintenant"]

    /// "Hey Skyglide", "please", "thanks": words that ask for nothing.
    static func isPolite(_ text: String) -> Bool { let s = normal(text); return s.isEmpty || opening.contains(s) || closing.contains(s) }

    /// Nil when the text holds more than one clause.
    static func clean(_ text: String) -> String? {
        let text = WakeName.cut(text)
        // Marks that split clauses become " | ". Politeness is then peeled off both ends, and any mark left inside means two clauses.
        var marked = ""
        let chars = Array(text)
        for (i, c) in chars.enumerated() {
            let next = i + 1 < chars.count ? chars[i + 1] : " "
            if ",;:!?…\n".contains(c) || (c == "." && next.isWhitespace) || c == "." && i + 1 < chars.count && next == "." { marked += " | " } else { marked.append(c) }
        }
        var s = marked.split(separator: "|", omittingEmptySubsequences: false).map { normal(String($0)) }.joined(separator: " | ")
        var changed = true
        while changed {
            changed = false
            let t = s.trimmingCharacters(in: CharacterSet(charactersIn: " |"))
            if t != s { s = t; changed = true }
            for p in opening.sorted(by: { $0.count > $1.count }) where s.hasPrefix(p + " ") { s = String(s.dropFirst(p.count + 1)); changed = true; break }
            for p in closing.sorted(by: { $0.count > $1.count }) where s.hasSuffix(" " + p) { s = String(s.dropLast(p.count + 1)); changed = true; break }
        }
        return s.isEmpty || s.contains("|") ? nil : s
    }

    /// Lowercase, no accents, no quotes or trailing dots, single spaces. "C++" and "A-" keep their marks.
    static func normal(_ text: String) -> String {
        let folded = Array(text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US")).lowercased())
        var out = ""
        for (i, c) in folded.enumerated() {
            let inner = i > 0 && i + 1 < folded.count && folded[i - 1].isLetter && folded[i + 1].isLetter
            switch c {
            case "'", "’", "`", "\"", "“", "”", "«", "»", ",", ";", ":", "!", "?", "…", ".", "|", "(", ")", "_": out.append(" ")
            case "-", "‑": out.append(inner ? " " : "-")
            default: out.append(c.isWhitespace ? " " : c)
            }
        }
        return out.split(separator: " ").joined(separator: " ")
    }
    static func compact(_ s: String) -> String { s.replacingOccurrences(of: " ", with: "") }
}

/// Names of installed apps, read from the standard folders in the background and refreshed at most once a minute.
final class InstalledApps: @unchecked Sendable {
    private let lock = NSLock(), folders: [String]
    private var cached: [String] = [], at = -Double.infinity, busy = false
    init(folders: [String] = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", NSHomeDirectory() + "/Applications"]) {
        self.folders = folders
    }
    var names: [String] { refresh(); return lock.withLock { cached } }
    func refresh() {
        let due = lock.withLock { () -> Bool in
            guard !busy, ProcessInfo.processInfo.systemUptime - at > 60 else { return false }
            busy = true
            return true
        }
        guard due else { return }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let found = scan()
            lock.withLock { cached = found; at = ProcessInfo.processInfo.systemUptime; busy = false }
        }
    }
    func scan() -> [String] {
        // Finder lives in CoreServices, outside the folders above.
        var out: Set<String> = ["Finder"]
        for folder in folders {
            for item in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where item.hasSuffix(".app") { out.insert(String(item.dropLast(4))) }
        }
        return out.sorted()
    }
}
