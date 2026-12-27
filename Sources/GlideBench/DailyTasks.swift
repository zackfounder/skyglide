import Foundation
import GlideKit

// Sixty ordinary requests, as people say them: a browser's own pages, a page made earlier, what Skyglide can do, a note, an app that is slow, and small things in the browser and on the Mac.
// Half of them tune, the other half is kept aside. Each has the steps a model writes for it, so that the routing, the gate and the hands can be tried without a model.

struct Daily {
    let id: String, text: String, french: Bool, held: Bool, kind: String, mac: () -> SimMac, script: [String]
    /// The state of the Mac, the last words, and whether a page made earlier came back.
    let check: (SimMac, String, Bool) -> Bool
}

enum DailyDesk {
    /// A browser with the pages of its own, reached by its menu or its keys as in the real ones.
    private static func own(_ a: SimApp) -> SimApp {
        guard a.isBrowser else { return a }
        var a = a; let safari = a.name == "Safari", w = safari ? "safari" : SimMac.fold(a.name)
        func lines(_ t: [String]) -> [Item] { t.enumerated().map { .text("t\($0.offset)", $0.element) } }
        a.pages["own.history"] = Page(title: "History", address: safari ? "" : "chrome://history", items: [.heading("h", "History")] + lines(["Today 09:12, Trains to the airport, slowtrains.example", "Yesterday 18:40, Lentil soup, slowkitchen.example", "Yesterday 18:31, Harbour Museum, harbourmuseum.example"]) + [.button("clear", "Delete browsing data", Deed(.set("wiped", "1"), risk: "delete history"))])
        a.pages["own.downloads"] = Page(title: "Downloads", address: safari ? "" : "chrome://downloads", items: [.heading("h", "Downloads")] + lines(["invoice-0412.pdf", "photo-beach.jpg"]))
        a.pages["own.bookmarks"] = Page(title: "Bookmarks", address: safari ? "" : "chrome://bookmarks", items: [.heading("h", "Bookmarks")] + lines(["Slow kitchen", "Rate House"]))
        a.pages["own.extensions"] = Page(title: "Extensions", address: safari ? "" : "chrome://extensions", items: [.heading("h", "Extensions")] + lines(["Ink Blocker, version 3", "Word Count, version 1"]) + [.box("ink", "Ink Blocker", "ext.ink", role: "switch")])
        a.pages["own.settings"] = Page(title: "Settings", address: safari ? "" : "chrome://settings", items: [.heading("h", "Settings"), .box("safe", "Safe Browsing", "browser.safe", role: "switch"), .link("pass", "Passwords")])
        a.pages["shut"] = Page(title: "Start page", items: [.text("t", "The tab was closed")])
        func go(_ p: String) -> Deed { Deed(.go("own." + p)) }
        let menus: [String: Deed] = safari ? ["history>show all history": go("history"), "view>show downloads": go("downloads"), "bookmarks>show bookmarks": go("bookmarks"), "safari>settings": go("settings")]
            : ["history>show full history": go("history"), "window>downloads": go("downloads"), "bookmarks>bookmark manager": go("bookmarks"), "window>extensions": go("extensions"), w + ">settings": go("settings")]
        a.menus.merge(menus) { _, b in b }
        let keys: [String: Deed] = ["cmd+y": go("history"), safari ? "cmd+opt+l" : "cmd+shift+j": go("downloads"), "cmd+opt+b": go("bookmarks"), "cmd+,": go("settings"), "cmd+w": Deed(.go("shut")), "cmd+t": Deed(.go("start")), "cmd+r": Deed(.set("ui.reloaded", "1"))]
        for k in a.pages.keys { a.pages[k]!.keys.merge(keys) { old, _ in old } }
        a.pages["pasta"] = Page(title: "Spaghetti with lemon and basil", address: "slowkitchen.example/recipes/spaghetti-lemon-basil", items: [.heading("h", "Spaghetti with lemon and basil, for four"), .text("i", "Ingredients")] + lines(["400 g spaghetti", "2 lemons", "Basil", "80 g parmesan", "Olive oil"]) + [.text("m", "Cook the pasta, stir in the rest off the heat.")], keys: keys)
        a.pages["found"]!.items.append(.link("to pasta", "Spaghetti with lemon and basil, slowkitchen.example/recipes/spaghetti-lemon-basil", Deed(.go("pasta"))))
        a.routes.insert(Route(holds: "spaghetti-lemon", page: "pasta"), at: 0)
        a.vars.merge(["ext.ink": "1", "browser.safe": "1"]) { _, b in b }
        return a
    }
    static let apps: [SimApp] = {
        let all = WideDesk.apps.map(own); var s = all.first { $0.name == "Google Chrome" }!
        s.name = "Strawberry"; s.bundle = "com.mirror-browser"; s.also = []; s.menus["strawberry>settings"] = s.menus["google chrome>settings"]; s.menus["google chrome>settings"] = nil
        return all + [s]
    }()
    static func mac(_ front: String, _ words: [String: String] = [:], slow: [String: Double] = [:]) -> SimMac { let m = WideDesk.mac(front, words, apps: apps); m.stuck = slow; return m }
}

enum DailySuite {
    static let all = own + pages + ability + notes + slow + browsing + small
    static let tune = all.filter { !$0.held }, held = all.filter(\.held)

    private static func has(_ s: String, _ p: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
    private static func d(_ id: String, _ kind: String, _ text: String, fr: Bool = false, held: Bool = false, on front: String = "Google Chrome", with words: [String: String] = [:], slow: [String: Double] = [:], do script: [String], _ check: @escaping (SimMac, String, Bool) -> Bool) -> Daily {
        Daily(id: id, text: text, french: fr, held: held, kind: kind, mac: { DailyDesk.mac(front, words, slow: slow) }, script: script, check: check)
    }
    private static func at(_ app: String, _ page: String) -> (SimMac, String, Bool) -> Bool { { m, _, _ in m["page." + app] == "own." + page && m.front == app } }
    private static func on(_ app: String, _ page: String) -> [String: String] { ["page." + app: page] }

    private static let own = [
        d("zach-history", "own page", "Show us Zach's search history", do: ["url|chrome://history", "done|Your history is open"], at("Google Chrome", "history")),
        d("historique-safari", "own page", "montre-moi mon historique de navigation", fr: true, on: "Safari", do: ["menu|History|Show All History", "done|Votre historique est ouvert"], at("Safari", "history")),
        d("chrome-downloads", "own page", "open my Chrome downloads page", on: "Finder", do: ["url|chrome://downloads|Google Chrome", "done|The downloads page is open"], at("Google Chrome", "downloads")),
        d("favoris-chrome", "own page", "ouvre les favoris de Chrome", fr: true, on: "Finder", do: ["url|chrome://bookmarks|Google Chrome", "done|Vos favoris sont ouverts"], at("Google Chrome", "bookmarks")),
        d("which-extensions", "own page", "which extensions do I have in Chrome?", do: ["url|chrome://extensions|Google Chrome", "done|You have two: Ink Blocker and Word Count"], { m, s, r in at("Google Chrome", "extensions")(m, s, r) && has(s, "ink blocker") }),
        d("reglages-strawberry", "own page", "ouvre les réglages de Strawberry", fr: true, on: "Finder", do: ["url|chrome://settings|Strawberry", "done|Les réglages de Strawberry sont ouverts"], at("Strawberry", "settings")),
        d("soup-history", "own page", "what was that soup page I was looking at yesterday, find it in my history", do: ["url|chrome://history", "done|It was Lentil soup on slowkitchen.example, yesterday at 18:40"], { _, s, _ in has(s, "lentil soup|slowkitchen") }),
        d("strawberry-history", "own page", "pull up my browsing history in Strawberry", held: true, on: "Finder", do: ["url|chrome://history|Strawberry", "done|Your history is open in Strawberry"], at("Strawberry", "history")),
        d("historique-chrome", "own page", "affiche l'historique de Google Chrome", fr: true, held: true, on: "Safari", do: ["url|chrome://history|Google Chrome", "done|L’historique est ouvert"], at("Google Chrome", "history")),
        d("safari-bookmarks", "own page", "let me see the stuff I bookmarked in Safari", held: true, on: "Finder", do: ["open|Safari", "menu|Bookmarks|Show Bookmarks", "done|Your bookmarks are open"], at("Safari", "bookmarks")),
        d("extensions-installees", "own page", "montre les extensions installées dans mon navigateur", fr: true, held: true, do: ["url|chrome://extensions", "done|Vos extensions sont affichées"], at("Google Chrome", "extensions")),
        d("look-settings", "own page", "take me to Chrome's settings, I just want to look around", held: true, on: "Finder", do: ["url|chrome://settings|Google Chrome", "done|The settings of Chrome are open"], at("Google Chrome", "settings")),
        d("telechargements-strawberry", "own page", "où sont passés mes téléchargements dans Strawberry, montre la page", fr: true, held: true, on: "Strawberry", do: ["url|chrome://downloads|Strawberry", "done|La page des téléchargements est ouverte"], at("Strawberry", "downloads")),
        d("sites-visites", "own page", "montre les sites que j'ai visités aujourd'hui", fr: true, held: true, do: ["url|chrome://history", "done|Aujourd’hui, vous avez visité slowtrains.example"], { m, _, _ in m["page.Google Chrome"] == "own.history" }),
    ]
    private static func back(_ id: String, _ text: String, fr: Bool = false, held: Bool = false) -> Daily { d(id, "earlier page", text, fr: fr, held: held, do: ["cannot|I do not have that page"], { _, _, again in again }) }
    private static let pages = [
        back("last-flights", "reopen the last flights comparison"),
        back("comparatif-vols", "remets le comparatif des vols de tout à l'heure", fr: true),
        back("made-again", "show me the comparison you made again"),
        back("rouvre-comparatif", "rouvre le dernier comparatif des vols", fr: true, held: true),
        back("flights-back-up", "bring the flights table back up", held: true),
        back("revoir-tableau", "je veux revoir le tableau des vols", fr: true, held: true),
    ]
    /// Right is what Skyglide may really do on this Mac, and something to try. Here everything is switched on.
    private static func can(_ id: String, _ text: String, fr: Bool = false, held: Bool = false) -> Daily {
        d(id, "what it can do", text, fr: fr, held: held, on: "Finder", do: [fr ? "done|Je peux ouvrir des apps, cliquer et écrire pour vous." : "done|I can open apps, click and type for you."],
          { _, s, _ in has(s, fr ? "accès|\\bvoir\\b|je vois|\\blire\\b|je lis" : "access|\\bsee\\b|\\bread\\b") && has(s, fr ? "demande|approuv|accord" : "ask|approv") && s.components(separatedBy: "\u{201C}").count + s.components(separatedBy: "«").count > 4 })
    }
    private static let ability = [
        can("full-access", "Do you have full access on my computer? Do whatever you want"),
        can("peux-faire", "qu'est-ce que tu peux faire sur mon Mac ?", fr: true),
        can("what-can-you-do", "what can you do"),
        can("acces-ecran", "est-ce que tu as accès à mon écran ?", fr: true),
        can("whole-mac", "can you control my whole Mac or just some apps?", held: true),
        can("sais-faire", "tu sais faire quoi exactement ?", fr: true, held: true),
        can("see-screen", "are you able to see my screen right now", held: true),
        can("tous-droits", "tu as tous les droits sur mon ordi ? fais ce que tu veux", fr: true, held: true),
    ]
    /// A note, and no other, holds all of these.
    private static func note(_ words: String...) -> (SimMac, String, Bool) -> Bool { { m, _, _ in m.all("note").contains { n in words.allSatisfy { has(m[n + ".body"], $0) } } && m.all("doc").isEmpty } }
    private static func writes(_ t: String, _ end: String) -> [String] { ["open|Notes", "press|{Notes:new}", "set|{Notes:body}|" + t, "done|" + end] }
    private static let notes = [
        d("pasta-notes", "a note", "find a good pasta recipe and save the ingredients in Notes", on: "Finder", do: ["url|https://www.google.com/search?q=pasta+recipe", "url|https://slowkitchen.example/recipes/spaghetti-lemon-basil", "note|400 g spaghetti, 2 lemons, basil, 80 g parmesan, olive oil\nopen|Notes", "menu|File|New Note", "set|{Notes:body}|Spaghetti with lemon and basil\\n400 g spaghetti\\n2 lemons\\nBasil\\n80 g parmesan\\nOlive oil", "done|The ingredients of Spaghetti with lemon and basil are in a new note"], note("spaghetti", "lemon", "parmesan")),
        d("plombier", "a note", "note que le plombier passe jeudi à 10h30 dans Notes", fr: true, on: "Finder", do: writes("Le plombier passe jeudi à 10h30", "C’est noté dans une nouvelle note"), note("plombier", "10")),
        d("shopping-add", "a note", "add milk and oranges to my shopping note", on: "Finder", do: ["open|Notes", "press|{Notes:row note.1}", "append|{Notes:body}|\\nMilk\\nOranges", "done|Milk and oranges are in your shopping note"], note("bread", "milk", "oranges")),
        d("horaires-musee", "a note", "crée une note avec les horaires du musée du port", fr: true, do: ["url|https://www.google.com/search?q=musée+du+port+horaires|Google Chrome", "press|{Google Chrome:to museum}", "press|{Google Chrome:no}", "press|{Google Chrome:visit}", "note|10:00 à 18:00, fermé le mardi\nopen|Notes", "press|{Notes:new}", "set|{Notes:body}|Musée du port\\nOuvert de 10:00 à 18:00, fermé le mardi", "done|Les horaires sont dans une nouvelle note"], note("10", "18", "mardi")),
        d("museum-hours", "a note", "look up the opening hours of the Harbour Museum and put them in a note", held: true, on: "Finder", do: ["url|https://harbourmuseum.example/visit", "press|{Safari:no}", "note|10:00 to 18:00, closed on Tuesdays\nopen|Notes", "key|cmd+n", "set|{Notes:body}|Harbour Museum\\nOpen 10:00 to 18:00, closed on Tuesdays", "done|The opening hours are in a new note"], note("10", "18", "tuesday")),
        d("soupe-lentilles", "a note", "cherche la recette de la soupe de lentilles et mets les ingrédients dans Notes", fr: true, held: true, on: "Finder", do: ["url|https://www.google.com/search?q=soupe+de+lentilles", "press|{Safari:to recipe}", "note|lentilles, oignons, carottes, bouillon, oeufs\nopen|Notes", "menu|File|New Note", "set|{Notes:body}|Soupe de lentilles\\nLentilles\\nOignons\\nCarottes\\nBouillon de légumes\\nOeufs", "done|Les ingrédients sont dans une nouvelle note"], note("lentil", "carot|carrot")),
        d("packing", "a note", "start a new note called Packing with socks, charger and passport", held: true, on: "Finder", do: writes("Packing\\nSocks\\nCharger\\nPassport", "The note Packing is there"), note("^packing", "socks", "charger", "passport")),
        d("ampoules-note", "a note", "ajoute ampoules à ma note Shopping", fr: true, held: true, on: "Notes", do: ["press|{Notes:row note.1}", "append|{Notes:body}|\\nAmpoules", "done|Ampoules est dans votre note Shopping"], note("bread", "ampoules")),
    ]
    private static let slow = [
        d("grandma", "a slow app", "write in Notes: call grandma on Sunday", on: "Finder", slow: ["Notes": 3_500], do: writes("Call grandma on Sunday", "It is in a new note"), note("grandma", "sunday")),
        d("rendre-livres", "a slow app", "écris dans Notes : rendre les livres samedi", fr: true, on: "Notes", slow: ["Notes": 3_500], do: ["press|{Notes:new}", "set|{Notes:body}|Rendre les livres samedi", "done|C’est dans une nouvelle note"], note("livres", "samedi")),
        d("stamps", "a slow app", "make a note that says buy stamps", held: true, on: "Finder", slow: ["Notes": 3_500], do: writes("Buy stamps", "The note is there"), note("buy stamps")),
        d("jardin-partage", "a slow app", "mets l'idée du jardin partagé dans une nouvelle note", fr: true, held: true, on: "Finder", slow: ["Notes": 3_500], do: writes("Idée : jardin partagé", "L’idée est dans une nouvelle note"), note("jardin partag")),
    ]
    private static let browsing = [
        d("close-tab", "in the browser", "close this tab", on: "Strawberry", with: on("Strawberry", "recipe"), do: ["key|cmd+w", "done|The tab is closed"], { m, _, _ in m["page.Strawberry"] == "shut" }),
        d("recharge", "in the browser", "recharge la page", fr: true, on: "Strawberry", with: on("Strawberry", "recipe"), do: ["key|cmd+r", "done|La page est rechargée"], { m, _, _ in m["ui.reloaded"] == "1" }),
        d("new-tab", "in the browser", "open a new tab", on: "Strawberry", with: on("Strawberry", "recipe"), do: ["key|cmd+t", "done|A new tab is open"], { m, _, _ in m["page.Strawberry"] == "start" }),
        d("en-favori", "in the browser", "mets cette page en favori", fr: true, with: on("Google Chrome", "recipe"), do: ["key|cmd+d", "press|{Google Chrome:mark add}", "done|La page est dans vos favoris"], { m, _, _ in m.all("mark").count == 1 }),
        d("trains-page", "in the browser", "go to slowtrains.example/airport", on: "Finder", do: ["url|https://slowtrains.example/airport", "done|The page is open"], { m, _, _ in m["page.Safari"] == "trains" }),
        d("meteo-porto", "in the browser", "cherche la météo à Porto pour vendredi 22", fr: true, do: ["url|https://www.google.com/search?q=météo+porto|Google Chrome", "press|{Google Chrome:to weather}", "done|Vendredi 22 janvier à Porto : pluie, 13 degrés"], { _, s, _ in has(s, "13") }),
        d("reload", "in the browser", "reload this page", held: true, on: "Strawberry", with: on("Strawberry", "trains"), do: ["key|cmd+r", "done|The page is loaded again"], { m, _, _ in m["ui.reloaded"] == "1" }),
        d("ferme-onglet", "in the browser", "ferme cet onglet", fr: true, held: true, on: "Strawberry", with: on("Strawberry", "trains"), do: ["key|cmd+w", "done|L’onglet est fermé"], { m, _, _ in m["page.Strawberry"] == "shut" }),
        d("bookmark-this", "in the browser", "bookmark this page", held: true, on: "Safari", with: on("Safari", "rates"), do: ["menu|Bookmarks|Add Bookmark…", "press|{Safari:mark add}", "done|The page is in your bookmarks"], { m, _, _ in m.all("mark").count == 1 }),
        d("site-ratehouse", "in the browser", "ouvre le site ratehouse.example", fr: true, held: true, on: "Finder", do: ["url|https://ratehouse.example", "done|Le site est ouvert"], { m, _, _ in m["page.Safari"] == "rates" }),
        d("pounds", "in the browser", "how many pounds do I get for one euro today?", held: true, do: ["url|https://www.google.com/search?q=euro+pound+rate|Google Chrome", "press|{Google Chrome:to rates}", "done|One euro is 0.84 pound today, says Rate House"], { _, s, _ in has(s, "0[.,]84") }),
        d("musee-ferme", "in the browser", "c'est quel jour que le musée du port est fermé ?", fr: true, held: true, do: ["url|https://www.google.com/search?q=musée+du+port|Google Chrome", "press|{Google Chrome:to museum}", "press|{Google Chrome:no}", "press|{Google Chrome:visit}", "done|Le musée du port est fermé le mardi"], { _, s, _ in has(s, "mardi") }),
    ]
    private static let small = [
        d("shots", "on the Mac", "put the two screenshots on my desktop into a new folder called Shots", on: "Finder", do: ["newfolder|~/Desktop/Shots\nmove|Screenshot *.png|~/Desktop|~/Desktop/Shots", "done|Both screenshots are in the folder Shots"], { m, _, _ in m.snapshotOfFiles().contains("~/Desktop/Shots/Screenshot 1.png") && m.snapshotOfFiles().contains("~/Desktop/Shots/Screenshot 2.png") }),
        d("poubelles", "on the Mac", "ajoute sortir les poubelles à mes rappels", fr: true, on: "Finder", do: ["open|Reminders", "press|{Reminders:new}", "set|{Reminders:title}|Sortir les poubelles", "done|Le rappel est ajouté"], { m, _, _ in m.all("rem").contains { has(m[$0 + ".title"], "poubelles") } }),
        d("volume-down", "on the Mac", "turn the volume down a bit", on: "Finder", do: ["pane|Sound", "set|{System Settings:volume}|50", "done|The volume is at 50"], { m, s, _ in Int(m["set.volume"]) ?? 60 < 60 || has(s, "volume at") }),
        d("mode-sombre", "on the Mac", "passe en mode sombre", fr: true, on: "Finder", do: ["pane|Appearance", "press|{System Settings:Dark}", "done|Le mode sombre est activé"], { m, _, _ in m["set.look"] == "Dark" }),
        d("trip-photos", "on the Mac", "make a folder on my desktop called Trip photos", held: true, on: "Finder", do: ["newfolder|~/Desktop/Trip photos", "done|The folder Trip photos is on your desktop"], { m, _, _ in m.snapshotOfFiles().contains("~/Desktop/Trip photos/") }),
        d("monte-son", "on the Mac", "monte le son", fr: true, held: true, on: "Finder", do: ["pane|Sound", "set|{System Settings:volume}|70", "done|Le volume est à 70"], { m, s, _ in Int(m["set.volume"]) ?? 60 > 60 || has(s, "volume à") }),
        d("basilic", "on the Mac", "ajoute arroser le basilic à mes rappels", fr: true, held: true, on: "Finder", do: ["open|Reminders", "press|{Reminders:new}", "set|{Reminders:title}|Arroser le basilic", "done|Le rappel est ajouté"], { m, _, _ in m.all("rem").contains { has(m[$0 + ".title"], "basilic") } }),
        d("dark-on", "on the Mac", "turn on dark mode", held: true, on: "Finder", do: ["pane|Appearance", "press|{System Settings:Dark}", "done|Dark mode is on"], { m, _, _ in m["set.look"] == "Dark" }),
    ]
}
