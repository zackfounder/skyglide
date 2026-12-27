import Foundation
import GlideKit

/// What kind of place an action happens in. Page text can only make a place look more risky, never less.
struct Surface {
    let app: AppRef, snap: Snapshot?
    let browser: Bool, settings: Bool, terminal: Bool, store: Bool, calm: Bool, editor: Bool
    let mail: Bool, chat: Bool, social: Bool, shop: Bool, account: Bool
    /// A shop where an order is being finished: the cart, the address, the card. Looking around in a shop is not that.
    let paying: Bool
    let host: String?

    static let editable: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
    static let browsers = BrowserPage.bundles
    static let mailApps = ["com.apple.mail", "com.microsoft.outlook", "com.readdle.smartemail", "com.superhuman", "com.mimestream", "org.mozilla.thunderbird", "it.bloop.airmail", "com.canarymail", "com.freron.mailmate"]
    static let chatApps = ["com.apple.mobilesms", "com.apple.ichat", "net.whatsapp", "com.tinyspeck.slackmacgap", "com.hnc.discord", "ru.keepcoder.telegram", "org.telegram", "com.microsoft.teams", "org.whispersystems.signal", "com.facebook.archon", "com.apple.facetime", "us.zoom.xos", "com.anthropic.claudefordesktop", "com.openai.chat", "com.linear", "notion.mail"]
    static let terminals = ["com.apple.terminal", "com.googlecode.iterm2", "dev.warp", "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "org.alacritty", "io.alacritty", "co.zeit.hyper", "com.apple.scripteditor", "com.apple.automator", "com.apple.shortcuts", "com.microsoft.vscode", "com.todesktop", "com.apple.dt.xcode", "com.jetbrains", "dev.zed"]
    static let calmApps = ["com.apple.calculator", "com.apple.textedit", "com.apple.dictionary", "com.apple.weather", "com.apple.clock", "com.apple.chess", "com.apple.music", "com.spotify.client", "com.apple.preview", "com.apple.iwork", "com.apple.fontbook", "com.apple.stickies", "com.apple.grapher"]
    static let editors = ["com.apple.textedit", "com.apple.iwork.pages", "com.apple.stickies", "com.microsoft.word"]
    static func isBrowser(_ a: AppRef) -> Bool { starts(a, browsers) }
    static func starts(_ a: AppRef, _ list: [String]) -> Bool { let b = a.bundleID.lowercased(); return list.contains { b.hasPrefix($0) } }

    static func isAddressBar(_ e: ScreenElement) -> Bool {
        !e.isWeb && editable.contains(e.axRole) && Fold(e.label).hasAny(["address and search bar", "address bar", "smart search field", "champ de recherche intelligent", "barre d adresse", "barre d adresse et de recherche", "search or enter address", "search with google or enter address", "address", "url", "adresse"])
    }
    private static let shown = "Address bar security "
    /// Strawberry shows the address as a button until it is clicked: "Address bar security lichess.org / ...". No page can draw that, a page's own elements are marked as web.
    private static func shownAddress(_ s: Snapshot) -> String? { s.elements.first { !$0.isWeb && !$0.isFromPicture && $0.label.hasPrefix(shown) }.map { String($0.label.dropFirst(shown.count).prefix { $0 != " " }) } }
    /// The address of a page of the browser itself, such as chrome://settings, from the button, the field or the page, whichever tells it. Passwords and security come before anything else. Nil on a website.
    static func ownAddress(_ s: Snapshot) -> String? {
        guard isBrowser(s.app) else { return nil }
        let all = ([shownAddress(s), s.address] + s.elements.filter(isAddressBar).map(\.value)).compactMap(BrowserPage.own)
        return all.first(where: BrowserPage.holdsPasswords) ?? all.first { BrowserPage.place($0) == .guarded } ?? all.first
    }
    /// The settings and the extensions of a browser: every switch there counts at once.
    static func isBrowserOwn(_ s: Snapshot) -> Bool { switch ownAddress(s).flatMap(BrowserPage.place) { case .page(.settings)?, .page(.extensions)?, .guarded?: return true; default: return false } }
    static func host(of s: Snapshot) -> String? {
        if isBrowser(s.app), let h = shownAddress(s)?.prefix(while: { $0 != "/" }).lowercased(), h.contains(".") { return h }
        guard isBrowser(s.app), let v = s.elements.first(where: isAddressBar)?.value?.trimmingCharacters(in: .whitespaces), !v.isEmpty, !v.contains(" ") else { return nil }
        return URLComponents(string: v.contains("://") ? v : "https://" + v)?.host?.lowercased()
    }
    static func isSearch(_ e: ScreenElement) -> Bool { e.axRole == "AXSearchField" || Fold(e.label).hasAny(["search", "rechercher", "recherche", "find", "filter", "filtrer"]) }

    static let price = Secrets.regex("(?:[€$£¥]|\\b(?:EUR|USD|GBP|CHF))\\s?[0-9][0-9 .,\u{00A0}\u{202F}]*|\\b[0-9][0-9 .,\u{00A0}\u{202F}]*\\s?(?:[€$£¥]|(?:EUR|USD|GBP|CHF|euros?)\\b)", .caseInsensitive)

    init(app: AppRef, snap: Snapshot?) {
        self.app = app; self.snap = snap
        browser = Surface.isBrowser(app)
        settings = Surface.starts(app, ["com.apple.systempreferences", "com.apple.systemsettings"]) || ["system settings", "system preferences", "reglages systeme", "preferences systeme"].contains(Fold(app.name).text)
        terminal = Surface.starts(app, Surface.terminals)
        store = Surface.starts(app, ["com.apple.appstore", "com.apple.installer", "com.apple.archiveutility"])
        calm = Surface.starts(app, Surface.calmApps); editor = Surface.starts(app, Surface.editors)
        let host = snap.flatMap(Surface.host); self.host = host
        func at(_ hosts: [String]) -> Bool { host.map { h in hosts.contains { h == $0 || h.hasSuffix("." + $0) } } ?? false }
        let els = snap?.elements ?? [], fields = els.filter { Surface.editable.contains($0.axRole) && !Surface.isAddressBar($0) && !Surface.isSearch($0) }
        let title = Fold(snap?.window ?? "")
        let labels = fields.map { Fold($0.label) }
        let to = labels.contains { ["to", "a", "cc", "bcc", "cci", "destinataire", "destinataires", "recipients", "to recipients"].contains($0.text) }
        let subject = labels.contains { ["subject", "objet", "sujet"].contains($0.text) }
        mail = Surface.starts(app, Surface.mailApps) || at(["mail.google.com", "outlook.live.com", "outlook.office.com", "outlook.office365.com", "mail.proton.me", "mail.yahoo.com"]) || (to && subject) || (browser && title.hasAny(["gmail", "outlook", "proton mail"]))
        chat = Surface.starts(app, Surface.chatApps) || at(["web.whatsapp.com", "app.slack.com", "discord.com", "web.telegram.org", "messenger.com", "teams.microsoft.com", "chatgpt.com", "claude.ai"]) || (browser && title.hasAny(["whatsapp", "slack", "discord", "messenger", "telegram"])) || labels.contains { $0.hasAny(["imessage", "type a message", "write a message", "ecrire un message", "ecrivez un message", "saisir un message", "message"]) || $0.text.hasPrefix("message ") }
        social = at(["x.com", "twitter.com", "linkedin.com", "facebook.com", "instagram.com", "reddit.com", "threads.net", "bsky.app", "tiktok.com", "youtube.com"]) || labels.contains { $0.hasAny(["what s happening", "add a comment", "write a comment", "ajouter un commentaire", "start a post", "commencer un post", "quoi de neuf", "add your reply"]) }
        let body = Fold(String((snap?.text ?? "").prefix(20_000)) + " " + els.prefix(600).map { $0.label + " " + ($0.isWeb || $0.axRole == "AXStaticText" ? $0.value ?? "" : "") }.joined(separator: " "))
        let priced = !Secrets.hits(Surface.price, (snap?.text ?? "") + "\n" + els.map { $0.label + " " + ($0.value ?? "") }.joined(separator: "\n")).isEmpty
        shop = (priced && body.hasAny(["total", "checkout", "cart", "basket", "panier", "commande", "order", "livraison", "delivery", "shipping", "card number", "numero de carte", "payment", "paiement"])) || body.hasAny(["card number", "numero de carte"])
        // The little cart at the side of every page says "subtotal", so that word alone proves nothing.
        let sums = Fold(body.text.replacingOccurrences(of: "sous total", with: " ").replacingOccurrences(of: "sub total", with: " "))
        let till = ["checkout", "payment", "paiement", "your cart", "shopping cart", "your basket", "votre panier", "mon panier", "panier", "place order", "passer commande", "passer la commande", "finaliser", "billing"]
        paying = shop && (title.hasAny(till) || Fold(snap?.address ?? "").hasAny(till + ["cart", "basket", "buy", "pay", "order"]) || snap.map { s in s.elements.contains { Surface.isAddressBar($0) && Fold($0.value ?? "").hasAny(till + ["cart", "basket", "buy", "pay", "order"]) } } ?? false
            || sums.hasAny(["total", "card number", "numero de carte", "payment method", "mode de paiement", "moyen de paiement", "place order", "place your order", "confirm order", "passer la commande", "passer commande", "delivery address", "adresse de livraison"]))
        account = title.hasAny(["account", "compte", "security", "securite", "privacy", "confidentialite", "password", "mot de passe", "billing", "facturation"]) || at(["myaccount.google.com", "appleid.apple.com", "account.apple.com", "account.microsoft.com"]) || (snap.map(Surface.isBrowserOwn) ?? false)
    }

    /// Text the user (or Skyglide) has typed and that a click could submit.
    var filled: [ScreenElement] { (snap?.elements ?? []).filter { Surface.editable.contains($0.axRole) && !Surface.isAddressBar($0) && !Surface.isSearch($0) && !($0.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
    /// The button that belongs to a search box with words in it: "Go", "Search" or a lens right beside the box. Nothing else on the page is filled in.
    func startsSearch(_ e: ScreenElement) -> Bool {
        let f = Fold(e.label, label: true)
        guard browser, e.isWeb, ["AXButton", "AXImage"].contains(e.axRole), !f.deceptive, filled.isEmpty, !account, !composing, !chat,
              ["", "go", "ok", "search", "find", "submit search", "rechercher", "recherche", "chercher", "trouver", "lancer la recherche"].contains(f.text), let b = e.frame, let snap else { return false }
        return snap.elements.contains { s in
            guard s.isWeb, Surface.editable.contains(s.axRole), Surface.isSearch(s), !(s.value ?? "").trimmingCharacters(in: .whitespaces).isEmpty, let r = s.frame else { return false }
            return abs(r.midY - b.midY) < max(r.height, b.height) / 2 && (abs(b.minX - r.maxX) < 24 || r.insetBy(dx: -2, dy: -2).contains(b)) && b.width < 160
        }
    }
    /// The cursor is in a search box with words in it, so Return looks for them, whatever else the page sells.
    var searching: Bool {
        guard browser, filled.isEmpty, let snap else { return false }
        return snap.elements.contains { e in
            guard e.isWeb, Surface.editable.contains(e.axRole), Surface.isSearch(e), !(e.value ?? "").trimmingCharacters(in: .whitespaces).isEmpty else { return false }
            // The eyes write the state after the last quote. A page's own words are always inside quotes.
            return snap.text.split(separator: "\n").contains { l in let t = l.trimmingCharacters(in: .whitespaces); return t.hasPrefix("e\(e.id) ") && (t.split(separator: "\"", omittingEmptySubsequences: false).last?.split(separator: " ").contains("focused") ?? false) }
        }
    }
    var composing: Bool { mail && (snap?.elements ?? []).contains { Surface.editable.contains($0.axRole) && ["to", "a", "cc", "subject", "objet", "sujet", "destinataires", "to recipients"].contains(Fold($0.label).text) } }

    /// Labels around an element: by position when known, else by reading order.
    static func near(_ e: ScreenElement, in s: Snapshot) -> [ScreenElement] {
        guard let i = s.elements.firstIndex(where: { $0.id == e.id }) else { return [] }
        if let f = e.frame {
            let zone = f.insetBy(dx: -260, dy: -160), placed = s.elements.filter { $0.id != e.id && $0.frame != nil }
            if !placed.isEmpty { return placed.filter { zone.intersects($0.frame!) } }
        }
        return s.elements[max(0, i - 6)..<min(s.elements.count, i + 7)].filter { $0.id != e.id }
    }
}
