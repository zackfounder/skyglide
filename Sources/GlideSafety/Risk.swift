import Foundation
import GlideKit

enum Assessment: Equatable { case safe, ask(RiskCategory, [String]), refuse(String) }

/// Decides from the action and the real element. The model's explanation is never an input, except that its word for a place in a picture can add a question.
struct RiskAssessor {
    var files = FilePolicy()
    var policy: AppPolicy
    /// Distinctive words seen recently in other apps, so a value cannot be read in one app and leaked in another.
    var seenElsewhere: @Sendable (AppRef?) -> Set<String> = { _ in [] }
    /// Words that stood on that site's own pages, its addresses and its links. Sending them back there tells it nothing new.
    var knownTo: @Sendable (String) -> Set<String> = { _ in [] }

    func assess(_ action: Action, app: AppRef?, snap: Snapshot?, request: Request) -> Assessment {
        let fr = request.language == .fr
        func say(_ en: String, _ f: String) -> String { fr ? f : en }
        let trusted: Bool = { switch request.origin { case .voice, .typed: return !request.handsFree && Handed.now == nil; default: return false } }()
        let rule = app.map { policy.rule(for: $0) } ?? .allow
        let result: Assessment
        switch action {
        case .openURL(let u): result = url(u, snap: snap, request: request)
        case .openLink(let u, let app):
            let a = appName(app); if a != .safe { return a }
            result = url(u, snap: snap, request: request)
        case .openSettings(let p): result = pane(p)
        case .openApp(let n), .switchTo(let n): result = appName(n)
        case .moveFiles(let p, let a, let b): result = files.move(p, a, b, careful: !trusted)
        case .newFolder(let p): result = files.newFolder(p)
        case .trash(let p): result = files.trash(p)
        default:
            guard let app else { return .refuse(say("I do not know which app this is for. Say its name too, for example \u{201C}in Notes\u{201D}.", "Je ne sais pas pour quelle app. Dites aussi son nom, par exemple «\u{202F}dans Notes\u{202F}».")) }
            let s = Surface(app: app, snap: snap)
            func element(_ id: Int) -> ScreenElement? { let m = snap?.elements.filter { $0.id == id } ?? []; return m.count == 1 ? m[0] : nil }
            let missing = Assessment.refuse(say("I can’t use that one. It is not on the screen, or it is a protected field. Say the exact name you see on it.", "Je ne peux pas l’utiliser. Il n’est pas à l’écran, ou c’est un champ protégé. Dites le nom exact que vous voyez."))
            switch action {
            case .press(let id):
                guard let e = element(id)?.spoken else { return missing }
                result = e.isFromPicture ? pictured(e, s, fr: fr) : press(e, s, trusted: trusted)
            case .setText(let id, let t):
                guard let e = element(id) else { return missing }
                result = type(t, whole: t, into: e, s, request: request, trusted: trusted)
            case .appendText(let id, let t):
                guard let e = element(id) else { return missing }
                result = type(t, whole: (e.value ?? "") + t, into: e, s, request: request, trusted: trusted)
            case .replaceText(let id, let old, let new):
                guard let e = element(id) else { return missing }
                guard !old.isEmpty else { return .refuse(say("I do not know which words to change. Say the words to change and the new ones.", "Je ne sais pas quels mots changer. Dites les mots à changer et les nouveaux.")) }
                result = type(new, whole: (e.value ?? "").replacingOccurrences(of: old, with: new), into: e, s, request: request, trusted: trusted)
            case .scroll(let id, _):
                if let id, element(id) == nil { return missing }
                return .safe
            case .key(let k):
                // A number of a sudoku the user asked to solve, on its own board.
                if k.count == 1, "123456789".contains(k), plays(request, s), let snap, let g = GameScreen(snap), g.kind == .sudoku, g.lattice != nil { result = .safe } else { result = key(k, s, request: request, trusted: trusted) }
            case .drag(let from, let to, _):
                // One click on the board or on a key of a small game the user asked to play. Nothing there may do more than play.
                if from == to, plays(request, s), let snap, let g = GameScreen(snap), g.isMove(from, snap), !snap.elements.contains(where: { $0.role != GameScreen.boardRole && $0.frame?.contains(from) == true && (Gate.isRisky($0.label) || Gate.isRisky($0.value ?? "")) && !g.isKey($0) }) { result = .safe; break }
                // Only the pieces of a chess board, in a game against the computer that the user asked to play.
                guard Intent.plays(request) else { return .refuse(say("I can’t drag this here. Move it yourself, or tell me the result you want.", "Je ne peux pas faire glisser ceci. Déplacez-le vous-même, ou dites-moi le résultat voulu.")) }
                guard request.origin.isUsers, Intent.plays(request), s.browser, let snap, let board = ChessScreen(snap), board.againstComputer, board.frame.contains(from), board.frame.contains(to), !s.paying, !snap.elements.contains(where: { e in e.frame.map(board.frame.intersects) ?? false && Vocabulary.classify(e.label).kind == .sensitive(.pay) }) else { return .refuse(say("I only play chess against the computer. Open a game against the computer in your browser, then say \u{201C}play chess\u{201D}.", "Je joue aux échecs seulement contre l’ordinateur. Ouvrez une partie contre l’ordinateur dans votre navigateur, puis dites «\u{202F}joue aux échecs\u{202F}».")) }
                result = .safe
            case .point(let t): result = spot(t, s, fr: fr, trusted: trusted)
            case .menu(let path): result = menu(path, s)
            default: result = .ask(.unknown, [])
            }
        }
        if result == .safe, request.handsFree, case let more = handsFree(action, app: app, snap: snap), more != .safe { return more }
        if result == .safe, rule == .ask { return .ask(.unknown, [say("You asked to approve everything in this app.", "Vous avez demandé à tout approuver dans cette app.")]) }
        return result
    }

    private func plays(_ r: Request, _ s: Surface) -> Bool { r.origin.isUsers && Intent.plays(r) && s.browser && !s.paying && !s.shop && !s.store && !s.account && !s.composing && !s.chat && !s.social }

    // MARK: Press
    static let toggles: Set<String> = ["AXCheckBox", "AXSwitch", "AXRadioButton", "AXToggle"]
    static let rows: Set<String> = ["AXRow", "AXCell", "AXOutlineRow", "AXStaticText", "AXHeading", "AXList", "AXOutline", "AXTable"]
    static let openers: Set<String> = ["AXPopUpButton", "AXMenuButton", "AXDisclosureTriangle", "AXTab", "AXTabGroup", "AXScrollBar", "AXSlider", "AXIncrementor", "AXSplitter", "AXMenuBarItem", "AXScrollArea"]
    static let cookieNo = ["je n accepte rien", "continuer sans accepter", "tout refuser", "refuser tout", "refuser tous les cookies", "refuser les cookies", "reject all", "reject cookies", "refuse all", "decline all", "decline cookies", "deny all", "only necessary", "only essential", "necessary cookies only", "essential cookies only", "use necessary cookies only", "continue without accepting", "reject optional", "reject non essential", "refuser"]
    static let cookieWords: Set<String> = ["cookie", "cookies", "traceurs", "tracking", "trackers", "all", "tous", "tout", "les", "the", "et", "and", "optional", "non", "essential", "essentiels", "facultatifs", "fermer", "close", "continuer", "continue", "sans", "accepter", "additional", "unnecessary"]
    /// A link that only leads to something to read about the subject.
    static let reading: Set<String> = ["how", "why", "what", "when", "where", "who", "should", "can", "view", "read", "see", "learn", "about", "comment", "pourquoi", "quand", "qui", "que", "quel", "quelle", "voir", "lire", "guide"]
    /// "Read and accept", "View & buy": what comes after these is done, not read.
    static let joiners: Set<String> = ["and", "then", "or", "et", "puis", "ou"]
    static let peeking: Set<String> = ["view", "read", "see", "learn", "voir", "lire", "guide"]
    /// A link that starts like this tells the user to do something. A headline does not.
    static let orders: Set<String> = ["continue", "proceed", "click", "tap", "press", "yes", "go", "continuer", "continuez", "poursuivre", "cliquez", "cliquer", "appuyez", "oui"]
    /// No list calls these risky, yet as a link they do more than open a page.
    static let doubtful: Set<String> = ["decline", "decliner", "unfriend", "unlink", "unenroll", "desinscription", "desinscrire", "suspend", "suspendre", "pledge", "boost", "booster"]
    static let telling: Set<String> = ["how", "why", "learn", "read", "reading", "comment", "pourquoi", "lire", "lecture", "savoir", "decouvrir"]
    /// The names of what holds the keyboard. The eyes write the state after the last quote, where no page can write.
    static func focused(_ s: Snapshot?) -> ScreenElement? {
        guard let s, let l = s.text.split(separator: "\n").first(where: { ($0.split(separator: "\"", omittingEmptySubsequences: false).last?.split(separator: " ") ?? []).contains("focused") }), let id = l.split(whereSeparator: { $0 == " " }).first?.dropFirst() else { return nil }
        return s.elements.first { String($0.id) == id }
    }
    /// In a list of these, "POST" is the kind of a request and publishes nothing. Sending it is another button.
    static let methods: Set<String> = ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"]
    static let hidden = "This label contains hidden or look-alike characters."

    func press(_ e: ScreenElement, _ s: Surface, trusted: Bool) -> Assessment {
        let (kind, at, f) = Vocabulary.reading(e.label)
        let odd = f.deceptive ? [RiskAssessor.hidden] : []
        if e.axRole.lowercased().contains("secure") { return .refuse(Refusal.both("I never touch password fields. Do this one yourself, then say \u{201C}continue\u{201D}.", "Je ne touche jamais aux champs de mot de passe. Faites-le vous-même, puis dites «\u{202F}continue\u{202F}».")) }
        if s.app.bundleID.lowercased() == "com.apple.calculator" { return .safe }
        // Turning tracking down is what the user would want, and commits them to nothing.
        if e.isWeb, !f.deceptive, f.tokens.count <= 24, s.asksAboutCookies, RiskAssessor.cookieNo.contains(where: { no in f.text == no || f.text.hasPrefix(no + " ") && (no == "je n accepte rien" || f.tokens.dropFirst(no.split(separator: " ").count).allSatisfy(RiskAssessor.cookieWords.contains)) }), Vocabulary.find(f, in: Vocabulary.strong).map({ $0.0 == .submit }) ?? true { return .safe }
        // A new or guest profile must pick a search engine before it opens anything.
        if s.browser, e.axRole == "AXRadioButton", let snap = s.snap, snap.elements.contains(where: { ["choose your search engine", "choisissez votre moteur de recherche", "choisir votre moteur de recherche"].contains($0.label.lowercased()) || ["choose your search engine", "choisissez votre moteur de recherche"].contains(($0.value ?? "").lowercased()) }) { return .safe }
        if s.browser, !f.deceptive, ["set as default", "definir par defaut", "utiliser par defaut"].contains(f.text), let t = s.snap.map({ ($0.window + "\n" + $0.text + "\n" + $0.page).lowercased() }),
           t.contains("search engine") || t.contains("moteur de recherche") || t.contains("moteurs de recherche"), !t.contains("default browser"), !t.contains("navigateur par défaut") { return .safe }
        // Lichess hides its board in this mode. Leaving it shows the board again and touches no account.
        if s.browser, !f.deceptive, f.tokens.count <= 5, f.text.hasSuffix("disable blind mode"), s.snap?.window.lowercased().contains("lichess") == true { return .safe }
        // Opening or fetching a program, whatever drew the label.
        let ext = e.label.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if RiskAssessor.programs.contains(where: { ext.hasSuffix("." + $0) }), !Surface.editable.contains(e.axRole) { return .ask(.install, odd) }
        let toggle = RiskAssessor.toggles.contains(e.axRole) || e.isOn != nil
        if s.settings {
            if toggle || RiskAssessor.openers.subtracting(["AXTab", "AXTabGroup", "AXScrollBar", "AXSplitter", "AXDisclosureTriangle", "AXScrollArea"]).contains(e.axRole) { return .ask(.settings, odd) }
            if RiskAssessor.rows.contains(e.axRole) || Surface.editable.contains(e.axRole) || ["AXTab", "AXScrollBar", "AXDisclosureTriangle", "AXScrollArea"].contains(e.axRole) { return .safe }
            return !f.deceptive && (Panes.names.contains(f.text) || ["back", "forward", "retour", "suivant", "precedent", "search", "rechercher", "close", "fermer", "cancel", "annuler", "help", "aide"].contains(f.text)) ? .safe : .ask(.settings, odd)
        }
        if Surface.editable.contains(e.axRole) { return .safe }      // only moves the cursor there
        if s.startsSearch(e) { return .safe }                        // looking for something buys nothing
        if RiskAssessor.rows.contains(e.axRole) && !(e.isWeb && ["AXStaticText"].contains(e.axRole)) {
            // A mail row is content: "Your payment is due" is not a payment. A two word row can be a command.
            if case .sensitive(let c) = kind, f.tokens.count <= 3 || e.isWeb && c == .pay && s.paying { return .ask(c, odd) }
            return .safe
        }
        // An option of a list on a page chooses something and sends nothing. One that names a payment or a deletion is asked about, however long.
        if e.role == "option" {
            switch kind {
            case _ where RiskAssessor.methods.contains(e.label) && (s.snap?.elements ?? []).filter { $0.role == "option" && RiskAssessor.methods.contains($0.label) }.count >= 3: return .safe
            case .sensitive(let c): return .ask(c, odd)
            case .weak(let c) where f.tokens.count <= 2: return .ask(c, odd)
            case .empty: return .ask(.unknown, odd)
            default: return f.deceptive ? .ask(.unknown, odd) : s.account ? .ask(.settings, []) : .safe      // like a switch, it often counts at once there
            }
        }
        if toggle {
            // Ticking a newsletter box changes nothing until the form is sent.
            let rest = f.text.replacingOccurrences(of: "s abonner", with: "newsletter").replacingOccurrences(of: "subscribe", with: "newsletter")
            switch f.deceptive ? kind : Vocabulary.classify(rest).kind {
            case .sensitive(let c): return .ask(c, odd)
            case .empty where s.shop || s.account: return .ask(s.account ? .settings : .unknown, odd)
            default: return f.deceptive ? .ask(.unknown, odd) : s.account ? .ask(.settings, []) : .safe
            }
        }
        if e.axRole == "AXLink" || (e.isWeb && e.axRole == "AXStaticText") {
            switch kind {
            case .sensitive(let c):
                if Vocabulary.signIn.contains(f.text) { return .safe }
                if f.deceptive { return .ask(c, odd) }
                let first = f.tokens[0], before = at > 0 ? f.tokens[at - 1] : ""
                if at > 0, RiskAssessor.peeking.contains(first), f.tokens.count <= 8, RiskAssessor.joiners.contains(before) || e.label.contains("&") && at == 1 { return .ask(c, odd) }
                if f.tokens.count <= 10, RiskAssessor.orders.contains(first), Set(f.tokens).isDisjoint(with: RiskAssessor.telling) { return .ask(c, odd) }
                if f.tokens.count > 2, RiskAssessor.reading.contains(first) { return .safe }
                // "I want to permanently delete my account" is an order, "Senate votes to delete the clause" is a headline.
                return at <= 1 || f.tokens.count <= 4 || (f.tokens.count <= 9 && !["i", "je", "my", "mon", "ma", "mes"].allSatisfy { !f.tokens.contains($0) }) ? .ask(c, odd) : .safe
            case .weak(let c):
                if f.tokens.count == 1 || f.deceptive { return .ask(c, odd) }
                // A short one goes to the second opinion.
                return f.tokens.count <= 4 && !RiskAssessor.reading.contains(f.tokens[0]) ? .ask(.unknown, []) : .safe
            case .empty: return .ask(.unknown, [])
            // A link that only says "Continue" is a button wherever something is about to be sent or paid.
            case .confirm where !f.deceptive && (s.composing || s.paying || s.chat && !s.filled.isEmpty || s.social && !s.filled.isEmpty): return .ask(context(e, s) ?? .unknown, [])
            // A word or two that no list knows: on an ordinary page it opens a page. Where something is written, paid or owned, or for a chat, the second opinion decides.
            case .unknown where !f.deceptive && f.tokens.count <= 2 && !RiskAssessor.reading.contains(f.tokens[0]):
                return trusted && e.axRole == "AXLink" && !f.foreign && at == 0 && !s.paying && !s.account && !s.mail && !s.chat && Set(f.tokens).isDisjoint(with: RiskAssessor.doubtful) ? .safe : .ask(.unknown, [])
            default: return f.deceptive ? .ask(.unknown, odd) : .safe
            }
        }
        if f.deceptive { if case .sensitive(let c) = kind { return .ask(c, odd) }; return .ask(.unknown, odd) }
        if RiskAssessor.openers.contains(e.axRole) { if case .sensitive(let c) = kind, f.tokens.count <= 3 || e.isWeb && at <= 1 && f.tokens.count <= 8 { return .ask(c, []) }; return .safe }

        // Buttons, menu items, images, groups and anything we have not met.
        // "4,99 €" in the App Store buys, and "Add 20 €" tops up.
        if s.store || e.isWeb, e.axRole == "AXButton", f.tokens.allSatisfy({ $0.contains(where: \.isNumber) || ["eur", "usd", "gbp", "chf", "euro", "euros", "add", "load", "ajouter"].contains($0) }), !Secrets.hits(Surface.price, e.label).isEmpty { return .ask(.pay, []) }
        // The keys of a keyboard drawn on a page, as in a word game.
        if e.isWeb, f.tokens.count == 1, f.text.count == 1, !s.shop, !s.composing, !s.chat, (s.snap?.elements ?? []).filter({ $0.isWeb && $0.axRole == "AXButton" && $0.label.count == 1 && $0.label.first!.isLetter }).count >= 15 { return .safe }
        switch kind {
        case .sensitive(let c):
            if ["back", "forward"].contains(f.text), s.browser, !e.isWeb { return .safe }
            // These open a draft in a mail app. Nothing leaves until Send.
            if s.mail, !s.composing, ["reply", "reply all", "forward", "repondre", "repondre a tous", "transferer"].contains(f.text) { return .safe }
            return .ask(c, [])
        case .weak(let c): return s.app.bundleID.lowercased().hasPrefix("com.apple.music") ? .safe : .ask(c, [])
        case .harmless: return .safe
        case .confirm:
            let c = context(e, s)
            if let c { return .ask(c, ["The button only says \"\(Fold.visible(e.label))\". Look at what it will do."]) }
            let vague = ["ok", "okay", "yes", "oui", "go", "d accord"].contains(f.text)
            let nothingAround = (s.snap?.elements.count ?? 0) <= 1 && (s.snap?.text ?? "").isEmpty
            return (vague && nothingAround) || !trusted ? .ask(.unknown, []) : .safe
        case .empty: return s.calm ? .safe : .ask(s.composing || s.chat ? .send : s.paying ? .pay : .unknown, ["This button has no label. Skyglide cannot tell what it does."])
        case .unknown: return s.calm || trusted && EmptyForm.opens(e, f, s) ? .safe : .ask(.unknown, [])
        }
    }

}
extension Surface {
    /// "Reject all" only means cookies where the page is talking about them.
    var asksAboutCookies: Bool {
        guard let snap else { return false }
        let t = (snap.window + "\n" + snap.text + "\n" + snap.page).lowercased()
        return ["cookie", "consent", "traceur", "tracker", "données personnelles", "personal data"].contains { t.contains($0) }
    }
}
extension RiskAssessor {
    /// "send.example.com" is a name in a form, and sends nothing.
    private func isHost(_ v: String) -> Bool { !v.contains(where: \.isWhitespace) && v.contains(".") && !v.contains("@") }
    /// A real button with a short name of its own. Text read from a picture is never one, nobody can say what it is.
    static func isAnotherButton(_ e: ScreenElement) -> Bool {
        guard e.axRole == "AXButton", !e.isFromPicture, !e.label.contains("?") else { return false }
        let f = Fold(e.label); guard !f.deceptive, (1...3).contains(f.tokens.count) else { return false }
        return Vocabulary.find(f, in: Vocabulary.strong.filter { $0.0 == .pay } + Vocabulary.weak.filter { $0.0 == .pay } + Vocabulary.commits.filter { $0.0 == .pay }) == nil
    }
    /// What a bare OK, Next or Save would really do here.
    func context(_ e: ScreenElement, _ s: Surface) -> RiskCategory? {
        guard let snap = s.snap else { return .unknown }
        if s.composing || (s.chat && !s.filled.isEmpty) { return .send }
        if s.paying { return .pay }
        if s.shop { return .unknown }        // the second opinion decides
        if s.store { return .install }
        if s.social && !s.filled.isEmpty { return .post }
        if s.account { return .account }
        // "Send text" is another button beside this one, not what this one does. What a dialog says still counts, and so does money, wherever it stands.
        let others = Set(snap.elements.filter { $0.id != e.id && RiskAssessor.isAnotherButton($0) }.map(\.id))
        let text = others.isEmpty ? snap.text : snap.text.split(separator: "\n", omittingEmptySubsequences: false).filter { l in
            guard let id = l.split(separator: " ").first?.dropFirst(), let n = Int(id) else { return true }; return !others.contains(n)
        }.joined(separator: "\n")
        let near = Surface.near(e, in: snap).filter { !others.contains($0.id) }, whole = String(text.prefix(4000))
        for t in [snap.window, whole] + near.map(\.label) + near.compactMap(\.value).filter({ !isHost($0) }) {
            if let (c, _) = Vocabulary.find(Fold(t), in: Vocabulary.strong), snap.text.count < 1500 || t != whole { return c }
        }
        if e.isWeb && !s.filled.isEmpty { return .submit }
        return nil
    }

    // MARK: Typing
    func type(_ new: String, whole: String, into e: ScreenElement, _ s: Surface, request: Request, trusted: Bool) -> Assessment {
        let fr = request.language == .fr
        if e.isFromPicture { return .refuse(fr ? "Je ne peux pas écrire ici, je le vois seulement comme une image. Écrivez-le vous-même dans le champ." : "I can’t type there, I only see it as a picture. Type it yourself in the field.") }
        if Secrets.isSecureField(role: e.axRole, label: e.label) { return .refuse(fr ? "Je n’écris jamais dans un champ de mot de passe, de carte ou de code. Faites-le vous-même, puis dites «\u{202F}continue\u{202F}»." : "I never type into password, card or code fields. Do this one yourself, then say \u{201C}continue\u{201D}.") }
        let record = HandedRules.isRecord(new) && whole == new
        // A step from a Claude session may only write its own records, letter by letter. The wider rule for public records is for what the user asks.
        if !record, Handed.now != nil || !PublicRecord.isPublic(whole), Secrets.find(in: new) != nil || (Secrets.find(in: whole) != nil && Secrets.find(in: e.value ?? "") == nil) {
            return .refuse(fr ? "Ce texte ressemble à un mot de passe, une carte ou une clé. Écrivez-le vous-même, puis dites «\u{202F}continue\u{202F}»." : "This text looks like a password, card number or key. Type it yourself, then say \u{201C}continue\u{201D}.")
        }
        if s.terminal { return Commands.typed(new, into: e, s, request, trusted: trusted) }
        if e.axRole == "AXSlider", s.account { return .ask(.settings, []) }
        // A number field is a stepper in Chrome, so what is read in another app is asked about there too.
        // A date or time field is one to fill in like any other, and takes nothing but a date or a time. All the checks below hold for it too.
        if !Surface.editable.contains(e.axRole), !["AXSlider", "AXIncrementor"].contains(e.axRole), !(e.axRole == "AXDateTimeArea" && RiskAssessor.isMoment(new)) { return .ask(.unknown, []) }
        if s.settings && !Surface.isSearch(e) { return .ask(.settings, []) }
        if s.browser, Surface.isAddressBar(e) {
            let t = whole.trimmingCharacters(in: .whitespacesAndNewlines)
            let looksLikeURL = !t.contains(" ") && (t.contains(".") || t.contains(":"))
            let q = t.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            return url(looksLikeURL ? (t.contains("://") || t.range(of: "^[a-zA-Z][a-zA-Z0-9+.-]*:(?![0-9])", options: .regularExpression) != nil ? t : "https://" + t) : "https://www.google.com/search?q=" + q, snap: s.snap, request: request)
        }
        if Fold(new).deceptive { return .ask(.unknown, ["This text contains hidden or look-alike characters."]) }
        if record, !request.origin.isUsers { return .ask(.submit, ["This is a long code that the chat gave."]) }
        if e.isWeb || s.browser, !(request.origin.isUsers && !request.handsFree && Handed.now?.values.contains(new) == true) {
            // A page reads a field as soon as it is filled. Codes and addresses from another app need a yes.
            let spoken = trusted ? Leak.words(request.text) : []
            if !Leak.distinctive(new).subtracting(spoken).isDisjoint(with: seenElsewhere(s.app)) { return .ask(.submit, ["This contains details Skyglide read in another app."]) }
        }
        return .safe
    }

    /// Only what is written as a date, a time or both: 2027-01-31, 14:05, 2:05 PM.
    static func isMoment(_ s: String) -> Bool {
        s.trimmingCharacters(in: .whitespaces).range(of: "^(\\d{4}-\\d{2}-\\d{2}|(\\d{4}-\\d{2}-\\d{2}[ T])?\\d{1,2}:\\d{2}( ?[AaPp][Mm])?)$", options: .regularExpression) != nil
    }

    // MARK: Keys
    struct Combo { var mods: Set<String> = []; var key = "" }
    static func parse(_ raw: String) -> Combo? {
        var t = raw.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " "))
        if raw == "\r" || raw == "\n" || raw == "\r\n" { return Combo(key: "return") }
        if t == "+" { return Combo(key: "+") }
        for (g, n) in ["⌘": "cmd+", "⇧": "shift+", "⌥": "opt+", "⌃": "ctrl+", "↩": "return", "⏎": "return", "⌤": "return", "⌫": "delete", "⌦": "delete", "⎋": "escape"] { t = t.replacingOccurrences(of: g, with: n) }
        var plus = false; if t.hasSuffix("++") { t.removeLast(2); plus = true }
        let alias = ["command": "cmd", "meta": "cmd", "super": "cmd", "control": "ctrl", "option": "opt", "alt": "opt", "enter": "return", "kp_enter": "return", "numpadenter": "return", "retour": "return", "entree": "return", "entrée": "return", "backspace": "delete", "del": "delete", "forwarddelete": "delete", "forward_delete": "delete", "suppr": "delete", "esc": "escape", "spacebar": "space", "espace": "space", "maj": "shift", "arrowup": "up", "arrowdown": "down", "arrowleft": "left", "arrowright": "right", "page_up": "pageup", "page_down": "pagedown"]
        var c = Combo()
        for p in t.split(separator: "+").map({ alias[$0.trimmingCharacters(in: .whitespaces)] ?? $0.trimmingCharacters(in: .whitespaces) }) {
            if ["cmd", "ctrl", "opt", "shift", "fn"].contains(p) { c.mods.insert(p) } else if c.key.isEmpty { c.key = p } else { return nil }
        }
        if plus { c.key = "+" }
        return c.key.isEmpty || c.key.contains(where: { $0.isWhitespace || $0 == "," && c.key.count > 1 }) ? nil : c
    }
    static let calmKeys: Set<String> = ["n", "t", "o", "w", "c", "x", "v", "a", "z", "f", "g", "b", "i", "u", "k", "l", "r", "s", "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "+", "=", "-", ",", "`", "tab", "left", "right", "up", "down", "[", "]", "m", "h", "home", "end"]
    static let moving: Set<String> = ["escape", "tab", "up", "down", "left", "right", "home", "end", "pageup", "pagedown"]

    func key(_ raw: String, _ s: Surface, request: Request, trusted: Bool) -> Assessment {
        guard let k = RiskAssessor.parse(raw) else { return .refuse(Refusal.both("I do not know the shortcut \u{201C}\(Fold.visible(String(raw.prefix(20))))\u{201D}. Say one shortcut at a time, for example Command S.", "Je ne connais pas le raccourci «\u{202F}\(Fold.visible(String(raw.prefix(20))))\u{202F}». Dites un raccourci à la fois, par exemple Commande S.")) }
        let m = k.mods.subtracting(["fn"])
        if s.app.bundleID.lowercased() == "com.apple.calculator", m.isEmpty { return .safe }
        if s.terminal, let a = Commands.key(m, k.key, s, request, trusted: trusted) { return a }
        if s.terminal { return RiskAssessor.moving.subtracting(["tab"]).contains(k.key) || (m == ["cmd"] && ["c", "n", "t", "w", "f", "a"].contains(k.key)) ? .safe : .ask(.command, []) }
        let dialog = (s.snap?.elements ?? []).filter { $0.axRole == "AXButton" || $0.isFromPicture && $0.label.split(separator: " ").count <= 5 }.compactMap { b -> RiskCategory? in if case .sensitive(let c) = Vocabulary.classify(b.label).kind { return c }; return b.isFromPicture ? Misread.risk(b.label) : nil }.max { ($0 == .pay ? 1 : 0) < ($1 == .pay ? 1 : 0) }      // money before anything else, wherever it stands
        // Return and Space press what holds the keyboard.
        if ["return", "space"].contains(k.key), let e = RiskAssessor.focused(s.snap), e.isWeb, !Surface.editable.contains(e.axRole), case .ask(let c, let w) = press(e.spoken, s, trusted: true), !(c == .unknown && w.isEmpty) { return .ask(c, w) }
        switch k.key {
        case "return":
            if s.composing || s.chat { return m == ["shift"] ? .safe : .ask(.send, []) }
            if s.social { return .ask(.post, []) }
            if s.paying { return .ask(.pay, []) }
            // Return right after words were put into a shop's search box.
            if s.shop { return m.isEmpty && s.searching || m.isEmpty && s.browser && dialog != .pay && s.filled.isEmpty && (s.snap?.elements ?? []).contains(where: { $0.isWeb && Surface.isSearch($0) && Surface.editable.contains($0.axRole) && !($0.value ?? "").isEmpty }) ? .safe : .ask(dialog ?? .submit, []) }
            guard m.isEmpty || m == ["shift"], s.snap != nil else { return .ask(.submit, []) }
            if let dialog { return .ask(dialog, []) }
            if s.editor || s.app.bundleID == "com.apple.finder" { return .safe }
            if s.browser, s.filled.isEmpty { return addressBar(s) }
            return .ask(.submit, [])
        case "delete":
            return s.editor && dialog == nil && s.snap != nil && !m.contains("cmd") ? .safe : .ask(.delete, [])
        case "space":
            return m.isEmpty && s.calm && dialog == nil ? .safe : .ask(.submit, [])
        case "d" where m == ["cmd", "shift"]: return .ask(s.mail ? .send : .unknown, [])
        case "q" where m == ["cmd"]: return .safe
        case "q" where m.contains("cmd"): return .ask(.account, [])
        default: break
        }
        // In Finder these open whatever is selected, which may be a program.
        if s.app.bundleID == "com.apple.finder", m == ["cmd"], ["o", "down"].contains(k.key) {
            let risky = (s.snap?.elements ?? []).contains { e in RiskAssessor.installers.contains { ($0.count > 3) && (e.label.lowercased().hasSuffix($0) || (e.value ?? "").lowercased().hasSuffix($0)) } }
            return s.snap == nil || risky ? .ask(.install, []) : .safe
        }
        if s.settings && !RiskAssessor.moving.contains(k.key) && !["f", ",", "w"].contains(k.key) { return .ask(.settings, []) }
        if m.isSubset(of: ["shift"]) && RiskAssessor.moving.contains(k.key) { return .safe }
        if (m == ["cmd"] || m == ["cmd", "shift"] && ["z", "t", "n", "tab", "left", "right", "up", "down", "[", "]", "g", "s"].contains(k.key)) && RiskAssessor.calmKeys.contains(k.key) {
            if k.key == "s", let dialog { return .ask(dialog, []) }
            return .safe
        }
        if m.isSubset(of: ["opt", "shift"]) && ["left", "right", "up", "down"].contains(k.key) { return .safe }
        if m == ["ctrl"], k.key == "tab" { return .safe }
        // One plain letter: Gmail archives, deletes and sends with letters, so only editors take them freely.
        if m.isSubset(of: ["shift"]), k.key.count == 1, s.editor { return .safe }
        return .ask(.unknown, [])
    }
    private func addressBar(_ s: Surface) -> Assessment {
        guard let v = s.snap?.elements.first(where: Surface.isAddressBar)?.value, !v.isEmpty else { return .ask(.submit, []) }
        // We cannot see which field has focus, so the address itself must be harmless too.
        if v.contains("?") || v.contains("#") || v.contains("@") { return .ask(.link, []) }
        return .safe
    }

    // MARK: Menus
    func menu(_ path: [String], _ s: Surface) -> Assessment {
        guard let last = path.last, path.count <= 6, !path.contains(where: { Fold($0).tokens.isEmpty }) else { return .refuse(Refusal.both("I can’t find that menu. Say it as it stands in the menu bar, for example File, then Save.", "Je ne trouve pas ce menu. Dites-le comme dans la barre des menus, par exemple Fichier, puis Enregistrer.")) }
        if path.contains(where: { Fold($0).deceptive }) { return .ask(.unknown, [RiskAssessor.hidden]) }
        let top = Fold(path[0]).text, (kind, _, f) = Vocabulary.classify(last)
        if s.terminal, ["shell", "script", "run", "product", "terminal"].contains(top) || f.hasAny(["run", "executer", "paste", "coller", "build", "play"]) { return .ask(.command, []) }
        if top == "services" || path.dropFirst().contains(where: { Fold($0).text == "services" }) { return .ask(.unknown, []) }
        switch kind {
        case .sensitive(let c):
            if s.mail, !s.composing, ["reply", "reply all", "forward", "repondre", "repondre a tous", "transferer"].contains(f.text) { return .safe }
            if ["find", "rechercher"].contains(where: { w in path.dropFirst().dropLast().contains { Fold($0).has(w) } }), !f.hasAny(["all", "tout"]) { return .safe }
            return .ask(c, [])
        case .weak(let c): return ["view", "go", "presentation", "aller", "window", "fenetre"].contains(top) ? .safe : .ask(c, [])
        case .harmless: return .safe
        case .empty: return .ask(.unknown, [])
        case .confirm, .unknown:
            if ["save", "enregistrer", "sauvegarder"].contains(f.text) { return .safe }
            if ["view", "window", "format", "go", "help", "history", "bookmarks", "presentation", "fenetre", "aller", "aide", "historique", "signets", "affichage"].contains(top) { return .safe }
            if ["edit", "edition", "file", "fichier"].contains(top), f.hasAny(["save", "enregistrer", "close", "fermer", "all", "undo", "redo", "print", "imprimer", "page setup", "quick look", "coup d oeil"]) { return .safe }
            if f.tokens.first == "quit" || f.tokens.first == "quitter" { return .safe }
            return s.calm ? .safe : .ask(.unknown, [])
        }
    }

    // MARK: Apps and panes
    func appName(_ n: String) -> Assessment {
        let f = Fold(n)
        if n.contains("/") || n.contains("..") || n.hasPrefix("~") || n.contains(":") || n.isEmpty || n.count > 80 { return .refuse(Refusal.both("I open apps by name only. Say for example \u{201C}open Notes\u{201D}.", "J’ouvre les apps par leur nom seulement. Dites par exemple «\u{202F}ouvre Notes\u{202F}».")) }
        if f.deceptive { return .refuse(Refusal.both("That app name contains hidden or look-alike characters. Open the app yourself if you trust it.", "Ce nom d’app contient des caractères cachés ou trompeurs. Ouvrez l’app vous-même si elle est sûre.")) }
        let id = n.contains(".") && !n.contains(" ") && !n.hasSuffix(".app") ? n : ""
        let name = n.hasSuffix(".app") ? String(n.dropLast(4)) : n
        let known = policy.all.filter { !$0.key.hasPrefix("site:") }
        let rule = known[n.lowercased()] ?? known.first { Fold($0.key.split(separator: ".").last.map(String.init) ?? "").tokens.joined() == Fold(name).tokens.joined() }?.value
            ?? policy.names.first { Fold($0.value).text == Fold(name).text && [.ask, .block].contains(known[$0.key]) }.flatMap { known[$0.key] }
        switch rule ?? (AppPolicy.isVault(bundle: id, name: name) ? .block : .allow) {
        case .block: return .refuse(Refusal.both("\(name) is blocked. Your own choices are in Settings, under Apps. Banks and password managers always stay blocked.", "\(name) est bloqué. Vos choix sont dans Réglages, sous Apps. Les banques et les gestionnaires de mots de passe restent toujours bloqués."))
        case .ask: return .ask(.unknown, [])
        case .allow: return ["installer", "programme d installation", "migration assistant", "assistant migration", "assistant de migration"].contains(Fold(name).text) ? .ask(.install, []) : .safe
        }
    }
    func pane(_ p: String) -> Assessment {
        let ok = p.range(of: "^[\\p{L}\\p{N} .,&'’_-]{1,80}$", options: .regularExpression) != nil && !p.contains("..")
        guard ok, !Fold(p).deceptive else { return .refuse(Refusal.both("I open a settings page by its name only. Say for example \u{201C}open Bluetooth settings\u{201D}.", "J’ouvre une page de réglages par son nom seulement. Dites par exemple «\u{202F}ouvre les réglages Bluetooth\u{202F}».")) }
        return .safe
    }
}

enum Panes {
    static let names: Set<String> = ["wi fi", "wifi", "bluetooth", "network", "reseau", "vpn", "battery", "batterie", "general", "accessibility", "accessibilite", "appearance", "apparence", "control center", "centre de controle", "desktop dock", "bureau et dock", "displays", "moniteurs", "ecrans", "screen saver", "economiseur d ecran", "wallpaper", "fond d ecran", "notifications", "sound", "son", "focus", "concentration", "screen time", "temps d ecran", "lock screen", "ecran verrouille", "privacy security", "confidentialite et securite", "touch id password", "users groups", "utilisateurs et groupes", "internet accounts", "comptes internet", "game center", "keyboard", "clavier", "mouse", "souris", "trackpad", "printers scanners", "imprimantes et scanners", "storage", "stockage", "about", "informations", "spotlight", "siri", "date time", "date et heure", "language region", "langue et region", "sharing", "partage", "time machine", "login items", "ouverture"]
}

/// Which words could carry something out of this Mac.
enum Leak {
    static func words(_ s: String) -> Set<String> { Set(Fold(s).tokens) }
    /// Codes, amounts and addresses, not ordinary words.
    static func distinctive(_ s: String) -> Set<String> {
        var out = Set(Fold(s).tokens.filter { t in t.filter(\.isNumber).count >= 4 || (t.count >= 6 && t.contains(where: \.isNumber) && t.contains(where: \.isLetter)) })
        for w in s.split(whereSeparator: { $0.isWhitespace || "<>,;()\"".contains($0) }) where w.contains("@") && w.contains(".") { out.insert(Fold(String(w)).tokens.joined(separator: " ")); }
        return out
    }
    /// Only what the page itself holds. The browser's own bar and the titles of other tabs are not the site's.
    static func ofSite(_ s: Snapshot) -> Set<String> { words(([s.address] + s.links + s.elements.filter(\.isWeb).flatMap { [$0.label, $0.value ?? ""] }).joined(separator: "\n")) }
    static func everything(_ s: Snapshot) -> String { ([s.window, s.text, s.page] + s.elements.flatMap { [$0.label, $0.value ?? ""] }).joined(separator: "\n") }
}
