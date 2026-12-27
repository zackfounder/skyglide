import Foundation
import GlideKit

/// Sites people call by name, and nothing else: a name that could mean something on this Mac is left out, or loses against an installed app.
enum Sites {
    static let hosts: [String: String] = [
        "google": "www.google.com", "youtube": "www.youtube.com", "you tube": "www.youtube.com", "gmail": "mail.google.com", "google mail": "mail.google.com",
        "google maps": "maps.google.com", "google drive": "drive.google.com", "google docs": "docs.google.com", "google calendar": "calendar.google.com",
        "google flights": "www.google.com/travel/flights", "google translate": "translate.google.com", "google traduction": "translate.google.com",
        "lichess": "lichess.org", "li chess": "lichess.org", "chess com": "www.chess.com", "wikipedia": "www.wikipedia.org", "github": "github.com", "git hub": "github.com",
        "linkedin": "www.linkedin.com", "linked in": "www.linkedin.com", "reddit": "www.reddit.com", "instagram": "www.instagram.com", "facebook": "www.facebook.com",
        "twitter": "x.com", "tiktok": "www.tiktok.com", "netflix": "www.netflix.com", "twitch": "www.twitch.tv", "pinterest": "www.pinterest.com", "whatsapp web": "web.whatsapp.com",
        "amazon": "www.amazon.com", "airbnb": "www.airbnb.com", "leboncoin": "www.leboncoin.fr", "le bon coin": "www.leboncoin.fr", "doctolib": "www.doctolib.fr", "vinted": "www.vinted.fr",
        "le monde": "www.lemonde.fr", "hacker news": "news.ycombinator.com", "product hunt": "www.producthunt.com", "stack overflow": "stackoverflow.com",
        "chatgpt": "chatgpt.com", "chat gpt": "chatgpt.com", "claude ai": "claude.ai", "perplexity": "www.perplexity.ai", "deepl": "www.deepl.com",
    ]
    static func address(_ said: String) -> String? {
        var t = said
        for end in [" website", " web site", " site", " page"] where t.hasSuffix(end) { t = String(t.dropLast(end.count)) }
        for lead in ["the ", "le site de ", "le site ", "site "] where t.hasPrefix(lead) { t = String(t.dropFirst(lead.count)); break }
        return (hosts[t] ?? hosts[said]).map { "https://" + $0 }
    }

    // MARK: Searches
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let searches = [
        rx("^(?:search|look up|cherche|cherchez|chercher|recherche|recherchez)(?: for)? (?<q>.+) (?:on|sur) (?<s>google|youtube|you tube)$"),
        rx("^search (?<s>google|youtube|you tube) for (?<q>.+)$"), rx("^cherche[rz]? sur (?<s>google|youtube|you tube) (?<q>.+)$"), rx("^(?<s>google) (?<q>.+)$"),
    ]
    /// With one of these the sentence goes on after the search, or is about something only the screen can tell.
    private static let more: Set<String> = ["and", "or", "then", "open", "click", "play", "show", "tell", "read", "compare", "find", "summarize", "it", "this", "that", "these", "those", "my", "here", "in", "with", "chrome", "safari", "tab",
        "maps", "drive", "docs", "calendar", "flights", "translate", "mail", "et", "ou", "puis", "ouvre", "clique", "lis", "montre", "dis", "compare", "trouve", "resume", "ca", "ce", "cet", "cette", "ces", "mon", "ma", "mes", "ici", "dans", "avec", "onglet"]
    /// "Google Photos" is a thing of its own, not a search for photos.
    private static let products: Set<String> = ["photos", "sheets", "slides", "meet", "keep", "forms", "classroom", "account", "home", "earth", "pay", "wallet", "contacts", "news", "gemini", "lens", "scholar", "agenda", "traduction"]
    /// `text` is what was really said: "3.5" must not become "3 5".
    static func search(_ said: String, _ text: String) -> String? {
        guard text.range(of: "[0-9][.,:/][0-9]", options: .regularExpression) == nil else { return nil }
        for r in searches {
            guard let m = r.firstMatch(in: said, range: NSRange(said.startIndex..., in: said)), let q = Range(m.range(withName: "q"), in: said), let s = Range(m.range(withName: "s"), in: said) else { continue }
            let words = said[q].split(separator: " ").map(String.init)
            if words.count == 1, said == "google " + words[0], products.contains(words[0]) { return nil }
            guard words.count <= 8, Set(words).isDisjoint(with: more), words.allSatisfy({ $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } }) else { return nil }
            let query = words.joined(separator: "+").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            return said[s] == "google" ? "https://www.google.com/search?q=" + query : "https://www.youtube.com/results?search_query=" + query
        }
        return nil
    }
}

/// Whole phrases for the browser in front. In any other app these words could mean something else, so they are left to the agent.
enum BrowserPhrases {
    private static let keys: [String: Set<String>] = [
        "cmd+t": ["new tab", "open a new tab", "open new tab", "nouvel onglet", "ouvre un nouvel onglet", "ouvrir un nouvel onglet", "un nouvel onglet"],
        "cmd+w": ["close tab", "close the tab", "close this tab", "close the current tab", "ferme l onglet", "ferme cet onglet", "fermer l onglet", "ferme l onglet actuel"],
        "cmd+[": ["go back", "back", "go back a page", "go back one page", "previous page", "page precedente", "retour en arriere", "reviens en arriere", "retourne en arriere", "retourne a la page precedente", "reviens a la page precedente"],
        "cmd+r": ["reload", "reload the page", "reload this page", "reload page", "refresh", "refresh the page", "refresh this page", "recharge la page", "recharge", "recharge cette page", "actualise la page", "actualise", "rafraichis la page"],
    ]
    private static let pause: Set<String> = ["pause", "pause it", "pause the video", "pause video", "pause the music", "mets pause", "mets en pause", "mets la video en pause", "mets la musique en pause", "pause la video"]
    private static let play: Set<String> = ["play", "play the video", "play video", "play the music", "resume the video", "lecture", "lance la lecture", "reprends la lecture", "relance la video"]
    private static let pauseButtons: Set<String> = ["pause", "pause k", "pause keyboard shortcut k", "mettre en pause", "mettre en pause k", "suspendre"]
    private static let playButtons: Set<String> = ["play", "play k", "play keyboard shortcut k", "lire", "lire k", "lecture", "lecture k"]

    static func key(_ s: String, bundle: String?) -> String? {
        guard let b = bundle, BrowserPage.isBrowser(b) else { return nil }
        return keys.first { $0.value.contains(s) }?.key
    }
    /// The one button on screen that does it. None, or two, is a question for the agent.
    static func player(_ s: String, _ buttons: [(id: Int, label: String)]) -> Int? {
        let want = pause.contains(s) ? pauseButtons : play.contains(s) ? playButtons : []
        let found = buttons.filter { want.contains(Phrase.normal($0.label)) }
        return found.count == 1 ? found[0].id : nil
    }
}
