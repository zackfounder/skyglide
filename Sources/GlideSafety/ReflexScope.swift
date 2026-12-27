import CoreGraphics
import Foundation
import GlideKit

/// What is allowed right now. One run at a time.
final class ReflexDesk: @unchecked Sendable {
    struct Open { let pass: ReflexPass, era: Int, until: Date, address: String, host: String?, french: Bool; var used = 0, last: [Date] = [] }
    let lock = NSLock(); var open: Open?
}

/// The scope a run gets is one window, these places in it, these keys, this long and this many presses. Whatever else a page shows, it cannot make that wider.
/// Each press comes back here, so a page that turns into something else is met by the same words that stop an ordinary press.
extension Gate: ReflexGate {
    static let pressesPerSecond = 15
    /// Asking for something to be pressed again and again, or for a game, is asking for this. Anything else gets a card.
    static func wantsReflex(_ r: Request) -> Bool {
        let want: Set<String> = ["play", "game", "win", "click", "tap", "press", "hit", "catch", "pop", "shoot", "aim", "dodge", "avoid", "drag", "react", "reaction", "reflex", "whenever", "follow", "hover", "mouse", "pointer", "cursor", "suis", "suivre", "souris", "pointeur", "curseur",
                                 "joue", "jouer", "jeu", "partie", "gagne", "gagner", "clique", "cliquer", "appuie", "appuyer", "tape", "taper", "touche", "toucher", "attrape", "attraper", "tire", "tirer", "test", "challenge", "score", "target", "targets", "trainer", "level", "round", "defi", "cible", "cibles", "niveau", "manche", "vise", "viser", "esquive", "esquiver", "evite", "eviter", "reflexe"]
        let no = Intent.no.subtracting(["avoid", "evite"])
        return Intent.said(r, about: want, last: 1, no: no) { !$0.isDisjoint(with: want) }
    }
    /// A game with other people in it. Presses by colour are a bot there, whichever loop makes them.
    private func unfair(_ s: Snapshot, _ fr: Bool) -> String? {
        switch WorldPlace(s.app, window: s.window) {
        case .forbidden(let n): return WorldPlace.kindNo(Fold.visible(n), fr ? .fr : .en)
        case .shared: return fr ? "D'autres personnes peuvent être dans ce monde, donc je n'y joue pas." : "Other people may be in this world, so I do not play in it."
        default: return nil
        }
    }
    /// Why a window is no place for this at all.
    func unfit(_ s: Snapshot, _ fr: Bool) -> String? {
        func say(_ e: String, _ f: String) -> String { fr ? f : e }
        if policy.rule(for: s.app) == .block { return say("\(Fold.visible(s.app.name)) is blocked.", "\(Fold.visible(s.app.name)) est bloqué.") }
        if let b = policy.blockedSite(in: s) { return say("\(Fold.visible(b)) is blocked.", "\(Fold.visible(b)) est bloqué.") }
        guard mayPicture(s) else { return say("Skyglide may not look at a picture of this window.", "Skyglide n'a pas le droit de regarder une image de cette fenêtre.") }
        if s.elements.contains(where: { Secrets.isSecureField(role: $0.axRole, label: Surface.editable.contains($0.axRole) ? $0.label : "") }) { return say("The page asks for a password, a card or a code.", "La page demande un mot de passe, une carte ou un code.") }
        let p = Surface(app: s.app, snap: s)
        if p.mail || p.chat || p.social || p.shop || p.store || p.account || p.settings || p.terminal || s.app.bundleID.lowercased() == "com.apple.finder" {
            return say("Fast presses are not allowed in a place where something can be sent, bought, installed or changed.", "Les appuis rapides ne sont pas permis là où l'on peut envoyer, acheter, installer ou modifier quelque chose.")
        }
        return nil
    }

    public func begin(_ plan: ReflexPlan, app: AppRef, snapshot s: Snapshot, window: UInt32, areas: [CGRect], request r: Request) async -> Result<ReflexPass, ReflexProblem> {
        let fr = r.language == .fr, start = era
        func no(_ e: String, _ f: String) -> Result<ReflexPass, ReflexProblem> { let t = fr ? f : e; log("reflex refused: \(t)", request: r.id); return .failure(ReflexProblem(t)) }
        guard !stopped(since: start) else { return no("Stopped.", "Arrêté.") }
        // A chat never starts it, and neither does a routine: nobody may be looking.
        guard r.origin == .voice || r.origin == .typed else { return no("Only the user's own request can start this.", "Seule une demande de l'utilisateur peut lancer cela.") }
        guard !dryRun else { return no("Practice mode is on, so nothing is pressed.", "Le mode essai est actif, donc rien n'est pressé.") }
        guard !ledger.isOverLimit else { return no("Today's limit is reached.", "La limite du jour est atteinte.") }
        guard s.app == app, abs(now().timeIntervalSince(s.takenAt)) < 10 else { return no("That view is too old. Look again.", "Cette vue est trop ancienne. Il faut regarder à nouveau.") }
        guard plan.isWithinLimits, plan.keysUsed.isSubset(of: ReflexPlan.keys), !areas.isEmpty || !plan.clicks && !plan.drags else { return no("These rules are outside the limits.", "Ces règles dépassent les limites.") }
        if let why = unfair(s, fr) ?? unfit(s, fr) { return no(why, why) }
        if policy.rule(for: app) == .ask || !config.asksOnlyForBigThings && (r.handsFree && !r.ownVoice || !Self.wantsReflex(r)) {
            let what = [plan.clicks ? (fr ? "clics" : "clicks") : nil, plan.drags ? (fr ? "glissers" : "drags") : nil, plan.keysUsed.isEmpty ? nil : (fr ? "touches " : "keys ") + plan.keysUsed.sorted().joined(separator: ", ")].compactMap { $0 }.joined(separator: ", ")
            let card = ApprovalCard(title: fr ? "Réagir seul dans cette fenêtre ?" : "React by itself in this window?",
                                    rows: [.init("App", Fold.visible(app.name)), .init(fr ? "Fenêtre" : "Window", String(Fold.visible(s.window).prefix(80))), .init(fr ? "Autorise" : "Allows", what),
                                           .init(fr ? "Limites" : "Limits", fr ? "\(Int(plan.seconds)) secondes, \(plan.presses) appuis" : "\(Int(plan.seconds)) seconds, \(plan.presses) presses")],
                                    warning: fr ? "Skyglide appuie sans demander à chaque fois. Échap deux fois arrête tout." : "Skyglide presses without asking each time. Escape twice stops it.", confirm: fr ? "Autoriser" : "Allow", refuse: fr ? "Non" : "No")
            guard case .yes = await ask(card, print: "reflex:\(app.bundleID)", request: r.id, epoch: start) else { return stopped(since: start) ? no("Stopped.", "Arrêté.") : no("Not approved.", "Pas approuvé.") }
        }
        let pass = ReflexPass(id: UUID(), app: app, requestID: r.id, window: window, areas: areas, keys: plan.keysUsed, clicks: plan.clicks, drags: plan.drags, seconds: plan.seconds, presses: plan.presses)
        let until = now().addingTimeInterval(plan.seconds + 3)      // the loop needs a moment to start
        let ok = reflexes.lock.withLock { () -> Bool in guard !stopped(since: start) else { return false }; reflexes.open = .init(pass: pass, era: start, until: until, address: s.address, host: Surface.host(of: s), french: fr); return true }
        guard ok else { return no("Stopped.", "Arrêté.") }
        log("reflex allowed: \(plan.rules.count) rules, \(Int(plan.seconds)) s, \(plan.presses) presses", request: r.id)
        return .success(pass)
    }

    public func still(_ s: Snapshot, _ pass: ReflexPass) -> String? {
        guard let o = reflexes.lock.withLock({ reflexes.open }), o.pass.id == pass.id, !stopped(since: o.era) else { return "Stopped." }
        guard s.app == pass.app else { return o.french ? "L'app a changé." : "The app changed." }
        if s.address != o.address || Surface.host(of: s) != o.host { return o.french ? "La fenêtre montre une autre page." : "The window shows another page." }
        return unfair(s, o.french) ?? unfit(s, o.french)
    }

    /// Only for a game or a test the user asked for, only where fast presses are fine too, and never while sensitive mode is on.
    public func mayListen(_ s: Snapshot, _ r: Request) -> String? {
        guard r.origin == .voice || r.origin == .typed, !r.handsFree else { return "Only the user's own request can start listening." }
        let named: Set<String> = ["game", "games", "test", "tests", "quiz", "jeu", "jeux", "partie"]
        guard Self.wantsReflex(r), !Set(Fold(r.text).tokens).isDisjoint(with: named) else { return "Sound is listened to only for a game or a test that the user asked for." }
        guard !dryRun else { return "Practice mode is on, so nothing is listened to." }
        if shield.isUp { return "Sensitive mode is on, so nothing is listened to." }
        // Other people speak there, and they did not agree to it.
        let host = Surface.host(of: s) ?? s.address.flatMapHost, calls = ["meet.google.com", "zoom.us", "zoom.com", "whereby.com", "webex.com", "meet.jit.si", "teams.live.com", "teams.microsoft.com", "gather.town", "discord.com", "skype.com"]
        if let host, calls.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return "People may be talking here, so it is not listened to." }
        if Surface.starts(s.app, ["com.apple.facetime", "us.zoom.xos", "com.cisco.webex", "com.skype", "com.apple.voicememos"]) { return "People may be talking here, so it is not listened to." }
        return unfair(s, r.language == .fr) ?? unfit(s, r.language == .fr)
    }
    public func leave(for t: ReflexTarget, _ given: ReflexPass) -> ReflexLeave {
        let n = now()
        guard let o = reflexes.lock.withLock({ reflexes.open }), o.pass.id == given.id, !stopped(since: o.era), n < o.until, o.used < o.pass.presses else { return .never("Stopped.") }
        let pass = o.pass       // what was allowed, not what the caller says was allowed
        func never(_ e: String, _ f: String) -> ReflexLeave { let w = o.french ? f : e; log("reflex press refused: \(w)", request: pass.requestID); return .never(w) }
        guard t.window == pass.window else { return never("That is another window.", "C'est une autre fenêtre.") }
        let action: Action, inside = { (p: CGPoint) in pass.areas.contains { $0.contains(p) } }
        switch t.kind {
        case .click(let p):
            guard pass.clicks, inside(p) else { return never("That place was not approved.", "Cet endroit n'a pas été approuvé.") }
            action = .drag(from: p, to: p, what: "a click")
        case .drag(let a, let b):
            guard pass.drags, inside(a), inside(b) else { return never("That place was not approved.", "Cet endroit n'a pas été approuvé.") }
            action = .drag(from: a, to: b, what: "a drag")
        case .line(let p):
            guard pass.drags, (2...120).contains(p.count), p.allSatisfy(inside) else { return never("That place was not approved.", "Cet endroit n'a pas été approuvé.") }
            action = .point(Pointing(.drag, p.map { .init(at: $0) }, what: "a line"))
        case .key(let k):
            guard pass.keys.contains(k), ReflexPlan.keys.contains(k) else { return never("That key was not approved.", "Cette touche n'a pas été approuvée.") }
            action = .key(k)
        }
        if t.isSecret { return never("Skyglide never touches password, card or code fields.", "Skyglide ne touche jamais aux champs de mot de passe, de carte ou de code.") }
        if shield.isUp, ([t.words.joined(separator: " ")] + t.words + t.under.flatMap { [$0.label, $0.value ?? ""] }).contains(where: { SecretRules.saysCopy($0, orShare: false) }) { return never("The button there copies something, and a password or key could be in this window.", "Le bouton à cet endroit copie quelque chose, et il pourrait y avoir un mot de passe ou une clé dans cette fenêtre.") }
        for e in t.under {
            if Surface.editable.contains(e.axRole) || Secrets.isSecureField(role: e.axRole, label: e.label) { return never("There is a text field there.", "Il y a un champ de texte à cet endroit.") }
            if case .key(let k) = t.kind { if k == "space", ["AXButton", "AXLink", "AXCheckBox", "AXSwitch", "AXRadioButton", "AXPopUpButton", "AXMenuButton"].contains(e.axRole) { return never("Space would press a button.", "Espace appuierait sur un bouton.") } }
            else {
                if ["AXLink", "AXMenuItem", "AXMenuButton", "AXPopUpButton", "AXMenuBarItem"].contains(e.axRole) { return never("There is a link or a menu there.", "Il y a un lien ou un menu à cet endroit.") }
                if Self.isRisky(e.label) || Self.isRisky(e.value ?? "") { return never("The button there does more than play.", "Le bouton à cet endroit fait plus que jouer.") }
            }
        }
        if case .key = t.kind {} else if (t.words + [t.words.joined(separator: " ")]).contains(where: Self.isRisky) { return never("The words there name more than a game.", "Les mots à cet endroit désignent plus qu'un jeu.") }
        return reflexes.lock.withLock {
            guard var o = reflexes.open, o.pass.id == pass.id, !stopped(since: o.era), o.used < pass.presses else { return .never("Stopped.") }
            o.last.removeAll { n.timeIntervalSince($0) >= 1 }
            guard o.last.count < Self.pressesPerSecond else { return .wait }
            o.last.append(n); o.used += 1; reflexes.open = o
            return .go(fastPress(action, pass))
        }
    }
    /// Send, buy, delete, install and their like, also with a reading mistake or a hidden letter in them. There is no second opinion and no card here, so any doubt is a no.
    static func isRisky(_ label: String) -> Bool {
        guard !label.isEmpty else { return false }
        let (kind, _, f) = Vocabulary.reading(label)
        if f.deceptive || Misread.risk(label) != nil || Secrets.isSecureField(role: "", label: label) || !Secrets.hits(Surface.price, label).isEmpty { return true }
        if RiskAssessor.programs.contains(where: { label.lowercased().hasSuffix("." + $0) }) || Intent.final.contains(where: { f.has($0) }) { return true }
        if case .sensitive = kind { return true }; if case .weak = kind { return true }; return false
    }
    public func end(_ pass: ReflexPass, _ line: String) {
        reflexes.lock.withLock { if reflexes.open?.pass.id == pass.id { reflexes.open = nil } }
        log("reflex ended: \(line)", request: pass.requestID)
    }
}

private extension String {
    /// The host of an address with or without https in front.
    var flatMapHost: String? { isEmpty ? nil : URLComponents(string: contains("://") ? self : "https://" + self)?.host?.lowercased() }
}
