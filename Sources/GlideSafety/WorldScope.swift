import CoreGraphics
import Foundation
import GlideKit

final class WorldDesk: @unchecked Sendable {
    struct Open { let pass: WorldPass, era: Int, until: Date, french: Bool, host: String?, address: String; var used = Set<Int>() }
    let lock = NSLock(); var open: Open?
}

/// What Skyglide may type on Minecraft's command line: a short list, near the player, that replaces nothing somebody built.
/// Every command is taken apart and read here, whoever wrote it.
enum WorldCommands {
    static let furthest = 64, mostBlocks = 20_000
    /// The only things that may be replaced, all of them made by nature.
    static let natural: Set<String> = ["grass_block", "sand", "#minecraft:dirt", "#minecraft:replaceable"]
    private static let never = ["lava", "fire", "tnt", "command", "spawner", "bedrock", "barrier", "portal", "structure", "jigsaw", "wither", "sculk", "creeper", "crystal", "anchor", "infested"]
    private static let words: [String: Set<String>] = [
        "build": ["build", "make", "construct", "place", "put", "add", "create", "fill", "set", "construis", "construire", "batis", "batir", "fais", "faire", "place", "placer", "pose", "poser", "ajoute", "ajouter", "cree", "creer", "remplis", "mets"],
        "time": ["time", "day", "night", "noon", "midnight", "morning", "sun", "dark", "jour", "nuit", "midi", "minuit", "matin", "soleil", "heure", "temps"],
        "weather": ["weather", "rain", "raining", "sun", "sunny", "clear", "storm", "thunder", "meteo", "pluie", "pleuvoir", "soleil", "beau", "orage", "temps"],
        "give": ["give", "get", "need", "want", "donne", "donner", "veux", "faut", "besoin"],
        "gamemode": ["creative", "survival", "adventure", "spectator", "creatif", "survie", "aventure", "spectateur"]]
    struct Box { var a: (Int, Int, Int), b: (Int, Int, Int)
        var volume: Int { (b.0 - a.0 + 1) * (b.1 - a.1 + 1) * (b.2 - a.2 + 1) }
        /// The two blocks the player stands in, the one below and a little room around.
        var hitsPlayer: Bool { a.0 <= 1 && b.0 >= -1 && a.2 <= 1 && b.2 >= -1 && a.1 <= 2 }
    }
    /// Nil when every one of them is fine, or what is wrong in words for the user.
    static func problem(_ all: [String], _ r: Request) -> (String, String)? {
        var blocks = 0; let said = Set(Fold(r.text).tokens), no = !said.isDisjoint(with: Intent.no)
        for c in all {
            func bad(_ e: String, _ f: String) -> (String, String) { (e, f) }
            let other = bad("That command is not one Skyglide types: \(Fold.visible(String(c.prefix(40))))", "Skyglide ne tape pas cette commande : \(Fold.visible(String(c.prefix(40))))")
            guard c.count <= 256, c.hasPrefix("/"), c.unicodeScalars.allSatisfy({ $0.isASCII && $0.value >= 32 && $0.value < 127 }), !c.contains("{"), !c.contains("}"), !c.contains("\"") else { return other }
            let w = c.dropFirst().split(separator: " ", omittingEmptySubsequences: false).map(String.init); guard let verb = w.first, !w.contains("") else { return other }
            func asked(_ k: String) -> Bool { !no && !(words[k] ?? []).isDisjoint(with: said) }
            func fresh(_ e: String, _ f: String) -> (String, String) { bad("You did not ask for that: \(e)", "Vous n’avez pas demandé cela : \(f)") }
            switch verb {
            case "fill", "setblock":
                let fill = verb == "fill", n = fill ? 6 : 3
                guard w.count == n + 3 || w.count == n + 4, let p = numbers(w[1...n]) else { return other }
                guard asked("build") else { return fresh("building", "construire") }
                let q = fill ? Array(p[3...5]) : p, box = Box(a: (min(p[0], q[0]), min(p[1], q[1]), min(p[2], q[2])), b: (max(p[0], q[0]), max(p[1], q[1]), max(p[2], q[2])))
                guard [box.a.0, box.a.1, box.a.2, box.b.0, box.b.1, box.b.2].allSatisfy({ abs($0) <= furthest }) else { return bad("That is too far away.", "C’est trop loin.") }
                guard !box.hitsPlayer else { return bad("That is right where you stand.", "C’est juste là où vous vous tenez.") }
                guard box.volume <= 32_768 else { return bad("That is too big for one go.", "C’est trop grand d’un seul coup.") }; blocks += box.volume
                guard let b = block(w[n + 1]), !never.contains(where: b.contains), b != "light" else { return bad("That block is not one Skyglide places.", "Skyglide ne pose pas ce bloc.") }
                switch w.count { case n + 3: guard w[n + 2] == "keep", b != "air" else { return bad("That could replace something you built.", "Cela pourrait remplacer ce que vous avez construit.") }
                default: guard fill, w[n + 2] == "replace", natural.contains(w[n + 3]) else { return bad("That could replace something you built.", "Cela pourrait remplacer ce que vous avez construit.") } }
            case "time": guard w.count == 3, w[1] == "set", ["day", "noon", "night", "midnight"].contains(w[2]) || Int(w[2]).map({ (0...24_000).contains($0) }) == true else { return other }; guard asked("time") else { return fresh("the time", "l’heure") }
            case "weather": guard w.count == 2, ["clear", "rain", "thunder"].contains(w[1]) else { return other }; guard asked("weather") else { return fresh("the weather", "la météo") }
            case "give":
                guard w.count == 3 || w.count == 4, w[1] == "@s", let i = block(w[2]), !w[2].contains("["), !never.contains(where: i.contains), w.count == 3 || Int(w[3]).map({ (1...640).contains($0) }) == true else { return other }
                guard asked("give") else { return fresh("items", "des objets") }
            case "gamemode":
                let g = ["creative": "creatif", "survival": "survie", "adventure": "aventure", "spectator": "spectateur"]; guard w.count == 2, let f = g[w[1]] else { return other }
                guard !no, said.contains(w[1]) || said.contains(f) else { return fresh("the game mode", "le mode de jeu") }
            // Turns the head to a straight line, so that "in front of me" is a direction the blocks know.
            case "tp": guard w.count == 7, Array(w[1...4]) == ["@s", "~", "~", "~"], ["0", "90", "180", "-90"].contains(w[5]), let p = Int(w[6]), abs(p) <= 90 else { return other }
            default: return other
            }
        }
        return blocks > mostBlocks ? ("That is too big: \(blocks) blocks.", "C’est trop grand : \(blocks) blocs.") : nil
    }
    /// Only places counted from the player: "~-3".
    private static func numbers(_ w: ArraySlice<String>) -> [Int]? {
        let n = w.map { s -> Int? in guard s.first == "~" else { return nil }; return s == "~" ? 0 : Int(s.dropFirst()) }; return n.contains(nil) ? nil : n.compactMap { $0 }
    }
    private static func block(_ s: String) -> String? { s.range(of: "^(minecraft:)?[a-z0-9_]{2,40}(\\[[a-z_]+=[a-z0-9_]+(,[a-z_]+=[a-z0-9_]+)*\\])?$", options: .regularExpression) == nil ? nil : String(s.replacingOccurrences(of: "minecraft:", with: "").prefix { $0 != "[" }) }
}

/// One plan, one window, one world. The kind of world is read from the title again and again: as soon as it is not the one that was allowed, it is over.
extension Gate: WorldGate {
    static let moving: Set<String> = ["play", "game", "walk", "go", "run", "jump", "turn", "look", "move", "mine", "chop", "dig", "fight", "build", "make", "explore", "climb", "swim", "drive", "shoot", "reach", "find", "pick", "collect", "break", "place", "open", "give", "set", "start",
                                      "joue", "jouer", "jeu", "marche", "marcher", "va", "avance", "avancer", "recule", "cours", "courir", "saute", "sauter", "tourne", "tourner", "regarde", "mine", "miner", "coupe", "couper", "creuse", "creuser", "construis", "construire", "fais", "explore", "explorer", "ramasse", "ramasser", "casse", "casser", "pose", "ouvre", "donne", "mets", "trouve"]
    static let drawing: Set<String> = ["draw", "sketch", "paint", "doodle", "trace", "line", "circle", "dessine", "dessiner", "peins", "peindre", "tracer", "trait", "cercle", "gribouille"]
    private static let controls: Set<String> = ["AXButton", "AXLink", "AXCheckBox", "AXSwitch", "AXRadioButton", "AXTab", "AXMenuItem", "AXMenuButton", "AXPopUpButton", "AXMenuBarItem"]
    private static func says(_ r: Request, _ w: Set<String>) -> Bool { let t = Set(Fold(r.text).tokens); return !t.isDisjoint(with: w) && t.isDisjoint(with: Intent.no) }
    /// Other people are in that game right now.
    private static func isShared(_ s: Snapshot) -> Bool {
        let t = Fold(s.window + "\n" + s.elements.prefix(300).map(\.label).joined(separator: "\n") + "\n" + String(s.text.prefix(5_000)))
        return t.hasAny(["multiplayer", "multijoueur", "matchmaking", "ranked match", "ranked game", "partie classee", "online match", "match en ligne", "pvp", "player vs player", "deathmatch", "battle royale", "searching for players", "finding players", "recherche de joueurs", "press to talk to team"])
    }

    public func begin(_ plan: WorldPlan, app: AppRef, snapshot s: Snapshot, window: UInt32, request r: Request) async -> Result<WorldPass, WorldProblem> {
        let fr = r.language == .fr, start = era, place = WorldPlace(app, window: s.window)
        func no(_ e: String, _ f: String) -> Result<WorldPass, WorldProblem> { let t = fr ? f : e; log("world refused: \(t)", request: r.id); return .failure(WorldProblem(t)) }
        guard !stopped(since: start) else { return no("Stopped.", "Arrêté.") }
        guard r.origin == .voice || r.origin == .typed else { return no("Only the user's own request can start this.", "Seule une demande de l'utilisateur peut lancer cela.") }
        guard !dryRun else { return no("Practice mode is on, so nothing is pressed.", "Le mode essai est actif, donc rien n'est pressé.") }
        guard !ledger.isOverLimit else { return no("Today's limit is reached.", "La limite du jour est atteinte.") }
        guard s.app == app, abs(now().timeIntervalSince(s.takenAt)) < 10 else { return no("That view is too old. Look again.", "Cette vue est trop ancienne. Il faut regarder à nouveau.") }
        do { try plan.check() } catch { return no("This plan is outside the limits.", "Ce plan dépasse les limites.") }
        if let why = unfit(s, fr) { return no(why, why) }

        if case .forbidden(let n) = place { let t = WorldPlace.kindNo(Fold.visible(n), r.language); return no(t, t) }
        if let n = WorldPlace.forbidden(in: r.text) { let t = WorldPlace.kindNo(n, r.language); return no(t, t) }
        let says = plan.steps.compactMap { s -> String? in if case .say(let t) = s { return t }; return nil }
        switch place {
        case .menu: return no("Open your own world first: Singleplayer, then your world. A version of Minecraft that does not show the kind of world in its title cannot be used.", "Ouvrez d'abord votre propre monde : Solo, puis votre monde. Une version de Minecraft qui n'affiche pas le type de monde dans son titre ne peut pas être utilisée.")
        case .shared: guard plan.steps.count == 1, says.count == 1 else { return no("Other people may be in this world, so I do not play in it. I do that only in your own world, offline.", "D'autres personnes peuvent être dans ce monde, donc je n'y joue pas. Je ne le fais que dans votre propre monde, hors ligne.") }
        default: if Self.isShared(s), !plan.draws || plan.moves { return no("This looks like a game with other people, so I do not play it for you.", "Cela ressemble à une partie avec d'autres personnes, donc je n'y joue pas à votre place.") }
        }
        // Only Minecraft's own line is known. Anywhere else the same keys could mean anything.
        guard plan.commands.isEmpty || place == .own else { return no("Commands are only typed in your own Minecraft world.", "Les commandes ne sont tapées que dans votre propre monde Minecraft.") }
        guard says.isEmpty || place.isMinecraft else { return no("Skyglide does not know the chat of this game.", "Skyglide ne connaît pas le chat de ce jeu.") }
        guard !says.contains(where: { $0.hasPrefix("/") || $0.unicodeScalars.contains { $0.value < 32 } }) else { return no("That is a command, not a message.", "C'est une commande, pas un message.") }
        if says.contains(where: { Secrets.find(in: $0) != nil }) { return no("There is a secret in that message.", "Il y a un secret dans ce message.") }
        if let p = WorldCommands.problem(plan.commands, r) { return no(p.0, p.1) }
        if plan.moves {
            let names = Set(plan.keys.map(\.name)), words = Set(Fold(r.text).tokens)
            // Keys that leave the page or act on the browser itself have no place in a web page.
            if Surface.isBrowser(app), let k = names.intersection(["tab", "f5", "ctrl"]).sorted().first { return no("In a web page the key \(k) belongs to the browser.", "Dans une page web, la touche \(k) appartient au navigateur.") }
            // Aiming at a place of the picture hits only about half the time in a web page, so it is not done there.
            if Surface.isBrowser(app), plan.steps.contains(where: { switch $0 { case .aim, .place, .dig: return true; default: return false } }) { return no("Skyglide cannot aim well enough in a 3D game on a web page yet. Walking and turning work.", "Skyglide ne vise pas encore assez bien dans un jeu 3D sur une page web. Marcher et tourner fonctionnent.") }
            if place.isMinecraft {
                // Those open a line where the next keys would be written, or throw things away.
                guard !names.contains("t") else { return no("Use say or command for the chat.", "Utilisez say ou command pour le chat.") }
                guard !names.contains("q") || !words.isDisjoint(with: ["drop", "throw", "jette", "jeter", "lache", "lacher"]) else { return no("Q throws away what you hold, and you did not ask for that.", "Q jette ce que vous tenez, et vous ne l'avez pas demandé.") }
            }
        }
        let asks = policy.rule(for: app) == .ask, meant = Self.says(r, plan.moves ? Self.moving.union(plan.draws ? Self.drawing : []) : Self.drawing)
        // A message to people is always shown first. So is a game nobody has told Skyglide about, and words that did not mean this.
        if !says.isEmpty || asks || !config.asksOnlyForBigThings && (r.handsFree || !meant || plan.moves && place == .other) {
            var rows: [ApprovalCard.Row] = [.init("App", Fold.visible(app.name)), .init(fr ? "Fenêtre" : "Window", String(Fold.visible(s.window).prefix(80)))]
            rows += says.map { .init(fr ? "Message" : "Message", Fold.visible($0)) }
            if !plan.keys.isEmpty { rows.append(.init(fr ? "Touches" : "Keys", plan.keys.map(\.name).sorted().joined(separator: ", "))) }
            if plan.turns, Surface.isBrowser(app) { rows.append(.init(fr ? "Vue" : "View", fr ? "clics et glissements au milieu, ou flèches" : "clicks and drags in the middle, or arrow keys")) }
            if !plan.buttons.isEmpty { rows.append(.init(fr ? "Souris" : "Mouse", fr ? "clics au milieu de la fenêtre" : "clicks in the middle of the window")) }
            if !plan.commands.isEmpty { rows.append(.init(fr ? "Commandes" : "Commands", "\(plan.commands.count)")) }
            rows.append(.init(fr ? "Durée" : "Time", fr ? "\(Int(plan.seconds.rounded(.up))) secondes environ" : "about \(Int(plan.seconds.rounded(.up))) seconds"))
            let card = says.isEmpty
                ? ApprovalCard(title: plan.moves ? (fr ? "Jouer dans cette fenêtre ?" : "Play in this window?") : (fr ? "Dessiner dans cette fenêtre ?" : "Draw in this window?"), rows: rows,
                               warning: plan.moves ? (fr ? "Seulement pour un jeu où vous êtes seul. Échap deux fois arrête tout." : "Only for a game where you are alone. Escape twice stops it.") : nil, confirm: fr ? "Autoriser" : "Allow", refuse: fr ? "Non" : "No")
                : ApprovalCard(title: fr ? "Envoyer dans le chat du jeu ?" : "Send in the game's chat?", rows: rows, warning: place == .own ? nil : (fr ? "Les autres joueurs le verront." : "Other players will see it."), confirm: fr ? "Envoyer" : "Send", refuse: fr ? "Non" : "No")
            guard case .yes = await ask(card, print: "world:\(app.bundleID):\(says.joined(separator: "|"))", request: r.id, epoch: start) else { return stopped(since: start) ? no("Stopped.", "Arrêté.") : no("Not approved.", "Pas approuvé.") }
        }
        let pass = WorldPass(app: app, requestID: r.id, window: window, place: place, plan: plan), until = now().addingTimeInterval(plan.seconds * 2 + 40), host = Surface.host(of: s)
        let ok = worlds.lock.withLock { () -> Bool in guard !stopped(since: start) else { return false }; worlds.open = .init(pass: pass, era: start, until: until, french: fr, host: host, address: s.address); return true }
        guard ok else { return no("Stopped.", "Arrêté.") }
        log("world allowed: \(plan.steps.count) steps", request: r.id)
        return .success(pass)
    }
    public func still(_ s: Snapshot, _ given: WorldPass) -> String? {
        guard let o = worlds.lock.withLock({ worlds.open }), o.pass.id == given.id, !stopped(since: o.era) else { return "Stopped." }
        guard s.app == o.pass.app else { return o.french ? "L'app a changé." : "The app changed." }
        if WorldPlace(s.app, window: s.window) != o.pass.place { return o.french ? "Ce n'est plus le même monde." : "This is not the same world any more." }
        if s.address != o.address || Surface.host(of: s) != o.host { return o.french ? "La fenêtre montre une autre page." : "The window shows another page." }
        if o.pass.plan.moves, o.pass.place == .other, Self.isShared(s) { return o.french ? "D'autres joueurs sont là." : "Other players are here." }
        return unfit(s, o.french)
    }
    public func leave(for i: Int, under: [ScreenElement], isSecret: Bool, _ given: WorldPass) -> Result<AuthorizedAction, WorldProblem> {
        guard let o = worlds.lock.withLock({ worlds.open }), o.pass.id == given.id, !stopped(since: o.era), now() < o.until else { return .failure(WorldProblem("Stopped.")) }
        let pass = o.pass      // what was allowed, not what the caller says was allowed
        func never(_ e: String, _ f: String) -> Result<AuthorizedAction, WorldProblem> { let w = o.french ? f : e; log("world step refused: \(w)", request: pass.requestID); return .failure(WorldProblem(w)) }
        if i == -1 { return .success(fastPress(.switchTo(pass.app.name), pass)) }
        if i == WorldPass.pointing || i == WorldPass.pulling {
            guard Surface.isBrowser(pass.app), pass.plan.turns, !isSecret, !under.contains(where: { Self.controls.contains($0.axRole) || Surface.editable.contains($0.axRole) || Self.isRisky($0.label) }) else { return never("That would press a button of the page, not play.", "Cela appuierait sur un bouton de la page, pas dans le jeu.") }
            guard i == WorldPass.pulling || worlds.lock.withLock({ worlds.open?.used.insert(i).inserted ?? false }) else { return never("That step was already done.", "Cette étape est déjà faite.") }
            return .success(fastPress(.switchTo(pass.app.name), pass))
        }
        guard pass.plan.steps.indices.contains(i) else { return never("That step was not approved.", "Cette étape n'a pas été approuvée.") }
        if isSecret { return never("Skyglide never touches password, card or code fields.", "Skyglide ne touche jamais aux champs de mot de passe, de carte ou de code.") }
        // No second opinion here, so a control is never pressed: neither by a click in the middle nor by the space bar.
        let space: Bool = switch pass.plan.steps[i] { case .hold(let k, _): k.contains(.jump); case .tap(let k, _): k == .jump; case .reach: true; default: false }
        let clicks: Bool = switch pass.plan.steps[i] { case .press, .click, .place, .dig: true; default: false }
        if space || clicks, under.contains(where: { Self.controls.contains($0.axRole) || Surface.editable.contains($0.axRole) || clicks && Self.isRisky($0.label) }) { return never("That would press a button of the app, not play.", "Cela appuierait sur un bouton de l'app, pas dans le jeu.") }
        if case .draw = pass.plan.steps[i] {
            for e in under {
                if Surface.editable.contains(e.axRole) { return never("There is a text field there.", "Il y a un champ de texte à cet endroit.") }
                if ["AXButton", "AXLink", "AXMenuItem", "AXMenuButton", "AXPopUpButton", "AXMenuBarItem"].contains(e.axRole) || Self.isRisky(e.label) { return never("The line would start or end on a button, not on the canvas.", "Le trait commencerait ou finirait sur un bouton, pas sur la toile.") }
            }
        }
        // Each step once, so nothing can be sent twice.
        guard worlds.lock.withLock({ worlds.open?.used.insert(i).inserted ?? false }) else { return never("That step was already done.", "Cette étape est déjà faite.") }
        return .success(fastPress(.switchTo(pass.app.name), pass))
    }
    public func end(_ pass: WorldPass, _ line: String) {
        worlds.lock.withLock { if worlds.open?.pass.id == pass.id { worlds.open = nil } }
        log("world ended: \(line)", request: pass.requestID)
    }
}
