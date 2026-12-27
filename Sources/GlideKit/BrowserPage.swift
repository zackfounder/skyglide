import Foundation

/// A page of the browser itself that only shows things: what was visited, downloaded or kept. Opened with the browser's own menu when the user asks for it, never because a page or a link says so.
/// Saved passwords, cookies, clearing data and security are none of these.
public enum BrowserPage: String, Sendable, CaseIterable {
    case history, downloads, bookmarks, extensions, settings

    /// What an address of a browser's own stands for. `guarded` holds passwords, cookies or security.
    public enum Place: Equatable, Sendable { case page(BrowserPage), guarded }

    public static let bundles = ["com.apple.safari", "com.google.chrome", "org.mozilla", "com.microsoft.edgemac", "company.thebrowser", "com.brave.browser", "com.operasoftware", "com.vivaldi", "org.chromium", "com.kagi", "ai.perplexity.comet", "com.openai.atlas", "com.mirror-browser"]
    public static func isBrowser(_ bundle: String) -> Bool { let b = bundle.lowercased(); return bundles.contains { b.hasPrefix($0) } }

    static let schemes: Set<String> = ["chrome", "edge", "brave", "arc", "strawberry", "opera", "vivaldi", "chromium", "comet", "atlas", "about", "browser"]
    private static let names: [String: BrowserPage] = ["history": .history, "downloads": .downloads, "bookmarks": .bookmarks, "favorites": .bookmarks, "extensions": .extensions, "addons": .extensions, "settings": .settings, "preferences": .settings]
    /// Parts of the settings that are only about looks and language. Anything else there is not opened by address.
    private static let calm: Set<String> = ["", "appearance", "languages", "search", "searchengines", "downloads", "accessibility", "system", "performance", "onstartup", "defaultbrowser", "help", "general"]
    private static let secret = ["password", "login", "security", "privacy", "cookie", "clearbrowser", "cleardata", "content", "payment", "address", "autofill", "sync", "reset", "certificate", "signin", "safe", "site"]

    /// The address in the form Skyglide uses itself.
    public var address: String { "browser://" + rawValue }

    /// Nil for the address of a website, and for pages of a browser nobody asks for by voice.
    public static func place(_ address: String) -> Place? {
        let t = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let colon = t.firstIndex(of: ":"), schemes.contains(String(t[..<colon])) else { return nil }
        let rest = t[t.index(after: colon)...].drop { $0 == "/" }, path = rest.prefix { $0 != "?" && $0 != "#" }.split(separator: "/").map(String.init), tail = rest.dropFirst(path.joined(separator: "/").count)
        guard let first = path.first else { return nil }
        let more = path.dropFirst().joined(separator: "/")
        if let p = names[first] {
            // What is searched for in the history stays out of it: only the page itself is opened.
            switch p {
            case .settings: if calm.contains(more), tail.allSatisfy({ $0 == "/" }) || more.isEmpty && first == "preferences" && calm.contains(String(tail.dropFirst())) { return .page(p) }; return .guarded
            case .history: return more.contains("clear") || tail.contains("clear") ? .guarded : .page(p)
            default: return .page(p)
            }
        }
        return secret.contains { first.contains($0) } ? .guarded : nil
    }
    /// Scheme and place of a page of the browser itself, without what was searched there. Nil for a website.
    public static func own(_ address: String?) -> String? {
        guard let t = address?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), let c = t.firstIndex(of: ":"), schemes.contains(String(t[..<c])), t != "about:blank" else { return nil }
        return String(t.prefix { $0 != "?" && $0 != " " }.prefix(300))
    }
    public static func of(_ address: String) -> BrowserPage? { if case .page(let p)? = place(address) { return p }; return nil }
    /// Pages of a browser that show saved passwords. They are never read.
    public static func holdsPasswords(_ address: String) -> Bool {
        let t = address.trimmingCharacters(in: .whitespaces).lowercased()
        guard let c = t.firstIndex(of: ":"), schemes.contains(String(t[..<c])) else { return false }
        return ["password", "logins", "payments", "certificate"].contains { t.contains($0) }
    }

    public func name(french: Bool) -> String {
        switch self {
        case .history: return french ? "l’historique" : "the history"
        case .downloads: return french ? "les téléchargements" : "the downloads"
        case .bookmarks: return french ? "les favoris" : "the bookmarks"
        case .extensions: return french ? "les extensions" : "the extensions"
        case .settings: return french ? "les réglages du navigateur" : "the browser settings"
        }
    }

    // MARK: What the user said
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static func has(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    /// Small letters, no accents, one space between words. "Zach's" is "zach s".
    static func plain(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX")).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") }

    private static let app = "(?:google chrome|chrome|chromium|strawberry|safari|firefox|arc|brave|microsoft edge|edge|opera|vivaldi|comet|atlas|orion)"
    private static let any = "(?:\(app)|(?:web )?browser|navigateur(?: web)?)"
    private static let kind = "(?:search|browsing|browser|web|internet|\(app))"
    // "The history of Rome" is a subject, "my browsing history" is a page.
    private static let saysHistory = [
        rx("\\b\(kind)(?: s)? history\\b"), rx("\\b(?:my|our)(?: (?:full|whole|entire|recent|own|\(kind)))* history(?! (?:homework|essay|book|class|teacher|exam|test|project|lesson|paper|report|of (?!my (?:browser|browsing))))\\b"),
        rx("\\bhistory (?:page |tab )?(?:in|of|from|on) (?:my |the )?\(any)\\b"), rx("^(?:open|show|show me|see|go to)(?: up)? (?:the )?history(?: page| tab)?$"),
        rx("\\b(?:sites?|websites?|pages?)\\b.{0,30}\\b(?:i|we) (?:have |ve |had |just )*(?:visited|went|opened|looked|was|were|been|read|saw)\\b"),
        rx("\\bhistorique (?:complet )?(?:de (?:la |ma |mes )?(?:navigation|recherches?)|web|internet|(?:de |du |d |dans |sur )(?:mon |le )?\(any))\\b"), rx("\\b(?:mon|notre) historique(?! (?:d|de|des|du) )(?: complet| web| internet)?\\b"), rx("^(?:ouvre|montre|affiche|montre moi)(?: moi)? l historique$"),
        rx("\\b(?:sites?|pages?)\\b.{0,20}\\b(?:j ai|ai je|on a|nous avons) (?:deja )?(?:visit|vu|ouvert|consult|lu|regard)"),
    ]
    private static let words: [BrowserPage: NSRegularExpression] = [
        .downloads: rx("\\b(?:downloads?|downloaded|telechargements?|telecharges?)\\b"), .bookmarks: rx("\\b(?:bookmarks?|bookmarked|favou?rites?|favoris?|signets?|marque pages?)\\b"),
        .extensions: rx("\\b(?:extensions?|add ?ons?|plug ?ins?|modules? complementaires?)\\b"), .settings: rx("\\b(?:settings?|preferences?|options|reglages?|parametres?|appearance|apparence|language|langue)\\b"),
    ]
    private static let named = rx("\\b\(any)\\b")
    /// Whether these words of the user are about this page of the browser. Only their own words may be given here, never anything from a screen.
    public func isAsked(in said: String) -> Bool {
        let s = Self.plain(said)
        switch self {
        case .history: return Self.saysHistory.contains { Self.has($0, s) }
        case .settings: return Self.has(Self.words[.settings]!, s) && Self.has(Self.named, s)
        default: return Self.has(Self.words[self]!, s)
        }
    }

    // MARK: Said as a whole command
    public struct Command: Equatable, Sendable { public let page: BrowserPage; /// As it was said, such as "chrome". Nil: whichever browser is used.
        public let app: String? }
    private static let open = "(?:(?:please|can you|could you|hey|ok|now|i want to|i d like to|let me) )*(?:open up|open|show me|show us|show|let me see|see|pull up|bring up|display|go to|take me to|view|look at)"
    private static let ouvre = "(?:(?:stp|tu peux|peux tu|est ce que tu peux|je veux|je voudrais|ok|alors) )*(?:ouvre moi|ouvre|ouvrez|ouvrir|montre moi|montre nous|montre|montrez moi|montrez|montrer|affiche moi|affiche|affichez|afficher|voir|va dans|va sur|fais voir)"
    private static let end = "(?: (?:please|now|thanks|stp|svp|s il te plait|s il vous plait|maintenant|merci))*"
    private static let commands: [(BrowserPage, NSRegularExpression)] = {
        // "Zach's search history" is the user speaking of their own.
        let own = "(?:(?:my|our|the|all my)|[a-z]+ s) ", page = "(?: (?:page|tab|list|window))?", at = "(?: (?:in|on|from|of|for) (?:my |the )?(?<a>\(any)))?", with = "(?:(?<b>\(any))(?: s)? )"
        let mon = "(?:mon |mes |ma |le |la |les |l |ta |tes |ton |tout mon )?", dans = "(?: (?:dans|de|du|sur) (?:mon |le )?(?<a>\(any)))"
        func en(_ p: String) -> NSRegularExpression { rx("^\(open) \(p)\(end)$") }; func fr(_ p: String) -> NSRegularExpression { rx("^\(ouvre) \(p)\(end)$") }
        return [
            (.history, en("(?:\(own))?(?:full |whole |entire )?(?:\(with)|(?:search|browsing|web|internet) )(?:search |browsing |web )?history\(page)\(at)")), (.history, en("(?:my|our) (?:full |whole |entire )?history\(page)\(at)")), (.history, en("(?:the )?history\(page) (?:in|on|from|of|for) (?:my |the )?(?<a>\(any))")),
            (.history, fr("\(mon)historique(?: complet)?(?: (?:de (?:la |ma )?navigation|de (?:mes )?recherches?|web|internet))?(?:\(dans)|(?<=navigation|recherche|recherches|web|internet))")), (.history, fr("mon historique(?: complet)?")),
            (.downloads, en("(?:\(own))?\(with)downloads?\(page)")), (.downloads, en("(?:\(own))?downloads? (?:page |tab |list )?(?:in|on|from|of) (?:my |the )?(?<a>\(any))")), (.downloads, fr("\(mon)(?:page des )?telechargements\(dans)")),
            (.bookmarks, en("(?:\(own))?\(with)?(?:bookmarks?|favou?rites)\(page)\(at)")), (.bookmarks, fr("\(mon)(?:favoris|signets|marque pages)\(dans)")),
            (.extensions, en("(?:\(own))?\(with)(?:extensions?|add ?ons?)\(page)")), (.extensions, en("(?:\(own))?(?:extensions?|add ?ons?)(?: page)? (?:in|on|from|of) (?:my |the )?(?<a>\(any))")), (.extensions, fr("\(mon)extensions\(dans)")),
            (.settings, en("(?:\(own))?\(with)(?:settings|preferences)\(page)")), (.settings, en("(?:\(own))?(?:settings|preferences) (?:in|on|from|of|for) (?:my |the )?(?<a>\(any))")), (.settings, fr("\(mon)(?:reglages|parametres|preferences)\(dans)")),
        ]
    }()
    /// The whole sentence asks to see one of these pages, and nothing more. In every doubt nil, and the agent takes it.
    public static func command(_ text: String) -> Command? {
        guard text.utf8.count < 140 else { return nil }
        let s = plain(text), n = NSRange(s.startIndex..., in: s)
        for (p, r) in commands {
            guard let m = r.firstMatch(in: s, range: n) else { continue }
            func group(_ g: String) -> String? { guard r.pattern.contains("(?<\(g)>") else { return nil }; return Range(m.range(withName: g), in: s).map { String(s[$0]) } }
            let app = group("a") ?? group("b")
            return Command(page: p, app: app.flatMap { $0.hasSuffix("browser") || $0.hasPrefix("navigateur") ? nil : $0 })
        }
        return nil
    }
}
