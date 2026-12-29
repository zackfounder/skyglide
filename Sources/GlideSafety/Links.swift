import Foundation
import GlideKit

extension RiskAssessor {
    static let searchHosts: Set<String> = ["google.com", "www.google.com", "google.fr", "www.google.fr", "bing.com", "www.bing.com", "duckduckgo.com", "www.duckduckgo.com", "www.ecosia.org", "www.qwant.com", "www.youtube.com", "youtube.com", "maps.google.com", "maps.apple.com", "fr.wikipedia.org", "en.wikipedia.org"]
    /// Words most sites use in their addresses. They are on nearly every page and say nothing about this one.
    static let plainPathWords: Set<String> = ["video", "videos", "watch", "shorts", "playlist", "playlists", "channel", "channels", "article", "articles", "news", "newest", "latest", "popular", "trending", "blog", "blogs", "page", "pages", "post", "posts", "topic", "topics", "category", "categories", "search", "recherche", "results", "home", "accueil", "about", "contact", "help", "aide", "support", "docs", "documentation", "guide", "guides", "product", "products", "produit", "produits", "shop", "store", "music", "musique", "sport", "sports", "weather", "meteo", "recipe", "recipes", "recette", "recettes", "image", "images", "maps", "wiki", "index", "html", "live", "user", "users", "releases", "issues", "pulls", "world", "monde", "tech", "actualites"]
    /// The search page of a big shop, and the one word it uses for the question. Looking is not buying.
    static func shopSearch(_ host: String, _ path: String) -> String? {
        let h = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host, p = path.hasSuffix("/") ? String(path.dropLast()) : path
        if ["amazon.com", "amazon.fr", "amazon.de", "amazon.es", "amazon.it", "amazon.nl", "amazon.com.be", "amazon.co.uk", "amazon.ca"].contains(h), p == "/s" { return "k" }
        if ["ebay.com", "ebay.fr", "ebay.de", "ebay.co.uk"].contains(h), p == "/sch/i.html" { return "_nkw" }
        if h == "etsy.com", p == "/search" || p == "/fr/search" { return "q" }
        return nil
    }
    static let searchPaths: Set<String> = ["", "/", "/search", "/results", "/maps", "/maps/search", "/maps/search/", "/w/index.php", "/travel/flights", "/travel/search", "/travel/hotels"]
    static let commonSubdomains: Set<String> = ["www", "m", "mail", "docs", "drive", "calendar", "maps", "app", "fr", "en", "news", "support", "help", "developer", "developers", "blog", "shop", "store", "web", "music", "open", "meet", "gist", "api", "my", "mobile", "old", "co", "com"]
    static let installers = [".dmg", ".pkg", ".zip", ".exe", ".app", ".mobileconfig", ".terminal", ".command", ".sh", ".iso", ".jar", ".scpt", ".workflow", ".shortcut", ".xip", ".tar", ".gz"]

    static let carried = "The address may carry information from your screen."
    /// A YouTube video or list id looks like a key, but is public. Only the exact form on the exact site is let through.
    static func withoutPublicIDs(_ s: String, host: String) -> String {
        guard ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be"].contains(host) else { return s }
        return s.replacingOccurrences(of: "(?<=[?&])(v=[A-Za-z0-9_-]{11}|list=[A-Za-z0-9_-]{13,41}|t=[0-9]{1,6}s?)(?=&|#|$)", with: "x", options: .regularExpression)
    }
    func url(_ raw: String, snap: Snapshot?, request: Request) -> Assessment {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= 4000, !trimmed.unicodeScalars.contains(where: { Fold.isInvisible($0) || $0.properties.isWhitespace || $0 == "\\" }) else { return .refuse(Refusal.both("That link contains hidden characters. Open it yourself if you trust it.", "Ce lien contient des caractères cachés. Ouvrez-le vous-même s’il est sûr.")) }
        guard let c = URLComponents(string: trimmed), let scheme = c.scheme?.lowercased() else { return .refuse(Refusal.both("That link is not valid. Say the name of the site instead, for example \u{201C}open Wikipedia\u{201D}.", "Ce lien n’est pas valide. Dites plutôt le nom du site, par exemple «\u{202F}ouvre Wikipédia\u{202F}».")) }
        // A browser's own history or settings: only for the user's own words, and never because something on a screen says so.
        switch BrowserPage.place(trimmed) {
        case .page(let p)?:
            guard ([request.text] + request.before).contains(where: p.isAsked) else { return .refuse(Refusal.both("I only open \(p.name(french: false)) of a browser when you ask for it yourself.", "Je n’ouvre \(p.name(french: true)) d’un navigateur que si vous le demandez vous-même.")) }
            if case .chat = request.origin { return .ask(.link, []) }
            return Handed.now == nil ? .safe : .ask(.link, [])
        case .guarded?: return .refuse(Refusal.both("That page of the browser holds passwords, cookies or security settings, so I stay out of it. Open it yourself.", "Cette page du navigateur contient des mots de passe, des cookies ou des réglages de sécurité, donc je n’y touche pas. Ouvrez-la vous-même."))
        case nil: break
        }
        switch scheme {
        case "http", "https": break
        case "mailto", "tel", "facetime", "facetime-audio", "sms", "imessage", "webcal", "maps", "slack", "spotify", "music", "notion", "zoommtg", "msteams", "things", "obsidian", "itms-apps", "macappstore": return .ask(.link, ["This link opens another app."])
        case "x-apple.systempreferences": return pane(String(trimmed.dropFirst(scheme.count + 1)).replacingOccurrences(of: "?", with: " "))
        default: return .refuse(Refusal.both("I do not open \(Fold.visible(String(scheme.prefix(20)))) links. Open it yourself if you trust it.", "Je n’ouvre pas les liens \(Fold.visible(String(scheme.prefix(20)))). Ouvrez-le vous-même s’il est sûr."))      // file, javascript, data, shortcuts, ssh, vnc...
        }
        guard let host = c.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")), !host.isEmpty else { return .refuse(Refusal.both("That link is not valid. Say the name of the site instead, for example \u{201C}open Wikipedia\u{201D}.", "Ce lien n’est pas valide. Dites plutôt le nom du site, par exemple «\u{202F}ouvre Wikipédia\u{202F}».")) }
        if policy.blocksHost(host) { return .refuse(Refusal.both("\(host) is blocked, because it is a bank, payment or password site. Open it yourself, I stay out of it.", "\(host) est bloqué, car c’est un site de banque, de paiement ou de mots de passe. Ouvrez-le vous-même, je n’y touche pas.")) }
        var full = trimmed
        for _ in 0..<4 { guard let d = full.removingPercentEncoding, d != full else { break }; full = d }
        if Secrets.find(in: Self.withoutPublicIDs(full, host: host)) != nil || full.contains(where: \.isNewline) { return .refuse(Refusal.both("That link contains something that looks like a password, card number or key. Open it yourself if you trust it.", "Ce lien contient quelque chose qui ressemble à un mot de passe, une carte ou une clé. Ouvrez-le vous-même s’il est sûr.")) }

        var why: [String] = [], category = RiskCategory.link
        if c.user != nil || c.password != nil || trimmed.contains("@") && !c.path.contains("@") && (c.query ?? "").contains("@") == false && (c.fragment ?? "").contains("@") == false { why.append("The address hides its real site: \(host).") }
        if scheme == "http" { why.append("This site is not encrypted.") }
        let ip = host.contains(":") || host.allSatisfy { $0.isNumber || $0 == "." } || host.hasPrefix("0x")
        if ip || host == "localhost" || host.hasSuffix(".local") || host.hasSuffix(".localhost") || !host.contains(".") { why.append("This address points to a device, not a website.") }
        if c.port != nil && ![80, 443].contains(c.port!) { why.append("Unusual port.") }
        if host.contains("xn--") || !host.allSatisfy(\.isASCII) { why.append("The site name uses look-alike letters.") }

        // Words the user said may travel. A chat client is not the user, so its words do not count.
        let spoken: Set<String>
        switch request.origin { case .chat: spoken = []; default: spoken = Handed.now == nil ? Leak.words(request.text) : [] }
        let screen = snap.map(Leak.everything) ?? "", onScreen = Leak.words(screen), elsewhere = seenElsewhere(nil), own = knownTo(host)
        func leaks(_ t: String) -> Bool { !own.contains(t) && !spoken.contains(t) && (onScreen.contains(t) || elsewhere.contains(t)) }
        func coded(_ t: String) -> Bool { !own.contains(t) && !spoken.contains(t) && (t.count > 20 || t.filter(\.isNumber).count >= 5 || (t.count >= 10 && t.contains(where: \.isNumber) && t.contains(where: \.isLetter))) }

        let labels = host.split(separator: ".").map(String.init)
        let sub = labels.dropLast(2).flatMap { Fold($0).tokens }.filter { !RiskAssessor.commonSubdomains.contains($0) }
        if sub.contains(where: { leaks($0) || coded($0) || ($0.count >= 4 && $0.allSatisfy(\.isNumber)) }) || labels.count > 5 || host.count > 60 { why.append("The site name may carry information from your screen.") }

        // A link shown on screen word for word was not built to smuggle something out.
        let path = Fold(String(full.dropFirst(scheme.count + 3).drop { $0 != "/" }.prefix { $0 != "?" && $0 != "#" }))
        let verbatim = trimmed.count > 12 && screen.contains(trimmed)
        // An article title on Wikipedia tells no one but Wikipedia, and is made of ordinary words.
        let article = host.hasSuffix(".wikipedia.org") && c.path.hasPrefix("/wiki/") && !path.tokens.contains(where: coded)
        let search = article || RiskAssessor.searchHosts.contains(host) && RiskAssessor.searchPaths.contains(c.path)
        // A result opened by its address instead of a click. Only where a link of that page really goes: the words beside it may have been planted.
        let listed = request.origin.isUsers && Handed.now == nil && snap.map { Surface.isBrowser($0.app) && ResultPage.isOne($0.address) && $0.links.contains(host + (c.percentEncodedPath == "/" ? "" : c.percentEncodedPath)) } ?? false
        if !verbatim, !search, !listed, path.tokens.contains(where: { coded($0) || ($0.count >= 4 && !Self.plainPathWords.contains($0) && leaks($0)) }) || path.text.count > 120 { why.append(RiskAssessor.carried) }
        // "Musée" is French. Letters from another alphabet are what a trick is made of.
        if c.path.unicodeScalars.contains(where: { $0.value > 0x24F && $0.properties.isAlphabetic }) || path.deceptive { why.append("The address uses look-alike letters.") }
        if RiskAssessor.installers.contains(where: { full.lowercased().components(separatedBy: CharacterSet(charactersIn: "?#"))[0].hasSuffix($0) }) { why.append("This downloads a file."); category = .install }
        else if let (k, _) = Vocabulary.find(path, in: Vocabulary.strong), !(["signin", "login"].contains { path.has($0) }) { why.append("This address may do something, not only open a page."); category = k }

        // Query and fragment
        // Searching on from a page may reuse the page's words. Words from any other app still count.
        let inBrowser = request.origin.isUsers && snap.map { Surface.isBrowser($0.app) } ?? true, others = inBrowser ? seenElsewhere(snap?.app) : []
        func carries(_ t: String) -> Bool { own.contains(t) ? false : inBrowser ? !spoken.contains(t) && others.contains(t) : leaks(t) }
        var values: [(String, String)] = (c.percentEncodedQuery ?? "").split(separator: "&").map { p in
            let kv = p.split(separator: "=", maxSplits: 1).map { String($0).replacingOccurrences(of: "+", with: " ") }
            func d(_ s: String) -> String { var s = s; for _ in 0..<4 { guard let n = s.removingPercentEncoding, n != s else { break }; s = n }; return s }
            return kv.count == 2 ? (d(kv[0]), d(kv[1])) : ("", d(kv.first ?? ""))
        }
        if let f = c.fragment, !f.isEmpty { values.append(("#", f)) }
        for (k, v) in values {
            let words = Fold(v).tokens
            if words.isEmpty { continue }
            if words.allSatisfy(own.contains), Fold(k).tokens.allSatisfy({ $0.count <= 12 && !leaks($0) }) { continue }
            if words.allSatisfy(spoken.contains), Fold(k).tokens.allSatisfy({ $0.count <= 12 && !leaks($0) }) { continue }
            let plain = (search && ["q", "query", "search_query", "search"].contains(k) || RiskAssessor.shopSearch(host, c.path) == k) && words.count <= 12 && words.allSatisfy { !carries($0) && !coded($0) && !($0.contains(where: \.isNumber) && $0.count > 4) }
            // Any other site: how to sort or show the list, in small ordinary words that are on no screen.
            let ordinary = request.origin.isUsers && ["s", "sort", "sort_by", "sortby", "order", "orderby", "order_by", "tab", "view", "lang", "hl", "gl", "type", "tbm", "category"].contains(k.lowercased()) && v == v.lowercased() && words.count <= 4 && words.allSatisfy { !leaks($0) && !coded($0) && $0.count <= 16 && !$0.contains(where: \.isNumber) } && Vocabulary.find(Fold(v), in: Vocabulary.strong) == nil      // "type=delete" does something
            // "hl=en", "gl=fr" and "curr=EUR" are on many screens and carry nothing.
            if ["hl", "gl", "lang", "locale", "language", "country", "region", "curr", "currency", "cur"].contains(k.lowercased()), request.origin.isUsers, v.range(of: "^([a-zA-Z]{2}([-_][a-zA-Z]{2})?|EUR|USD|GBP|CHF|CAD)$", options: .regularExpression) != nil { continue }
            if !plain, !ordinary { why.append("The address sends extra information: \(Fold.visible(String(v.prefix(80))))."); break }
        }
        return why.isEmpty ? .safe : .ask(category, why)
    }
}
