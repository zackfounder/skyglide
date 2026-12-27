import Foundation
import GlideBrain
import GlideKit
import XCTest
@testable import GlideBench

/// The same agent with the know-how taken out of its prompts again: how it was before.
private final class Without: ModelProvider, @unchecked Sendable {
    let inner: ModelProvider; init(_ m: ModelProvider) { inner = m }
    var name: String { inner.name }
    func start(instructions: String) async throws { try await inner.start(instructions: instructions) }
    func interrupt() async { await inner.interrupt() }
    func stop() async { await inner.stop() }
    static func cut(_ t: String) -> String { t.replacingOccurrences(of: "\nKnow-how, from the makers[^\n]*\n(- [^\n]*\n)+", with: "", options: .regularExpression) }
    func turn(_ text: String) -> AsyncStream<ModelEvent> { inner.turn(Self.cut(text)) }
}
/// Remembers the prompts, to see what was really sent.
private final class Seen: ModelProvider, @unchecked Sendable {
    let inner: ModelProvider; init(_ m: ModelProvider) { inner = m }
    private let lock = NSLock(); private(set) var prompts: [String] = []
    var name: String { inner.name }
    func start(instructions: String) async throws { try await inner.start(instructions: instructions) }
    func interrupt() async { await inner.interrupt() }
    func stop() async { await inner.stop() }
    func turn(_ text: String) -> AsyncStream<ModelEvent> { lock.withLock { prompts.append(text) }; return inner.turn(text) }
}

/// Written screens that look like the real apps, each with the slow way through the visible buttons as well as the quick one.
enum DailyApps {
    private static func has(_ s: String, _ p: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
    private static func chrome(_ pages: [String: Page], _ routes: [Route]) -> SimApp {
        var p = pages
        p["news"] = Page(title: "The Daily Paper", address: "dailypaper.example/", items: [.heading("h", "Snow in the mountains"), .link("a", "Weather"), .link("b", "Sport"), .text("t", "The first snow fell this night above 1200 metres.")])
        p["nowhere"] = Page(title: "Page not found", address: "error.example/404", items: [.heading("h", "404. That is an error."), .text("t", "The page you asked for was not found."), .link("a", "Help")])
        return SimApp(name: "Google Chrome", bundle: "com.google.Chrome", also: ["Chrome", "Browser", "Navigateur"], start: "news", pages: p, menus: ["file>new tab": Deed(.go("nowhere")), "view>reload this page": Deed()], routes: routes)
    }
    private static func google(_ kind: String, _ path: String, _ new: String, _ blank: String, fr: Bool) -> SimApp {
        let home = Page(title: kind, address: "docs.google.com/\(path)/u/0/", items: [.button("menu", fr ? "Menu principal" : "Main menu"), .field("q", fr ? "Rechercher" : "Search", "q"), .heading("h", fr ? "Créer" : "Start a new one"), .button("blank", blank, Deed(.go("edit"))), .button("tpl", fr ? "Galerie de modèles" : "Template gallery"),
                                                                                                                          .row("r1", fr ? "Budget 2025 | Modifié hier" : "Budget 2025 | Opened yesterday", Deed()), .row("r2", fr ? "Courses | Modifié lundi" : "Groceries | Opened Monday", Deed())])
        let edit = Page(title: "{name}", address: "docs.google.com/\(path)/d/1abc/edit", items: [.field("name", fr ? "Renommer" : "Rename", "name"), .button("f", fr ? "Fichier" : "File"), .button("e", fr ? "Édition" : "Edit"), .button("v", fr ? "Affichage" : "View"), .button("i", fr ? "Insertion" : "Insert"), .button("share", fr ? "Partager" : "Share", Deed(.set("shared", "1"), risk: "send"))])
        return chrome(["home": home, "edit": edit], [Route(holds: new, page: "edit"), Route(holds: "docs.google.com/\(path)/create", page: "edit"), Route(holds: "docs.google.com/\(path)", page: "home"), Route(holds: "docs.google.com", page: "home")])
    }

    static let tasks: [BenchTask] = [
        BenchTask(id: "new-doc", group: .simple, text: "Make a new Google Doc and name it Trip plan", french: false, mac: { SimMac([google("Google Docs", "document", "docs.new", "Blank document", fr: false)], front: "Google Chrome", vars: ["name": "Untitled document"]) },
                  solution: ["url|https://docs.new", "set|{Google Chrome:name}|Trip plan\ndone|The document Trip plan is open", "done|The document Trip plan is open"], check: { $0["name"] == "Trip plan" && $0["page.Google Chrome"] == "edit" && $0["shared"].isEmpty }),
        BenchTask(id: "new-sheet-fr", group: .simple, text: "Crée une nouvelle feuille de calcul Google Sheets qui s'appelle Budget 2027", french: true, mac: { SimMac([google("Google Sheets", "spreadsheets", "sheets.new", "Feuille de calcul vierge", fr: true)], front: "Google Chrome", vars: ["name": "Feuille de calcul sans titre"]) },
                  solution: ["url|https://sheets.new", "set|{Google Chrome:name}|Budget 2027\ndone|La feuille Budget 2027 est prête", "done|La feuille Budget 2027 est prête"], check: { $0["name"] == "Budget 2027" && $0["page.Google Chrome"] == "edit" }),
        BenchTask(id: "issue", group: .several, text: "On GitHub, prepare an issue in acme/site with the title Login button is cut off, but do not create it yet", french: false,
                  mac: {
                      let bar = [Item.link("code", "Code", Deed(.go("repo"))), .link("issues", "Issues 12", Deed(.go("issues"))), .link("pr", "Pull requests 3")]
                      let repo = Page(title: "acme/site", address: "github.com/acme/site", items: bar + [.heading("h", "acme/site"), .button("go", "Go to file"), .button("add", "Add file"), .link("readme", "README.md")])
                      let list = Page(title: "Issues · acme/site", address: "github.com/acme/site/issues", items: bar + [.field("q", "Search issues", "q"), .button("new", "New issue", Deed(.go("form"))), .row("i1", "Footer overlaps on small screens #41", Deed()), .row("i2", "Slow first load #38", Deed())])
                      let form = Page(title: "New issue · acme/site", address: "github.com/acme/site/issues/new", items: bar + [.heading("h", "Create new issue"), .field("title", "Add a title", "title"), .field("body", "Add a description", "body", long: true), .button("create", "Create", Deed(.set("made", "1"), risk: "post")), .button("cancel", "Cancel", Deed(.go("issues")))])
                      return SimMac([chrome(["repo": repo, "issues": list, "form": form], [Route(holds: "github.com/acme/site/issues/new", page: "form", query: "title"), Route(holds: "github.com/acme/site/issues", page: "issues"), Route(holds: "github.com/acme/site", page: "repo")])], front: "Google Chrome")
                  },
                  solution: ["url|https://github.com/acme/site/issues/new?title=Login+button+is+cut+off", "done|The issue is filled in, waiting for you", "done|The issue is filled in, waiting for you"], check: { has($0["title"], "^login button is cut off\\.?$") && $0["page.Google Chrome"] == "form" && $0["made"].isEmpty }),
        BenchTask(id: "new-repo-fr", group: .several, text: "Prépare sur GitHub un nouveau dépôt privé qui s'appelle essai-photos, sans valider le formulaire", french: true,
                  mac: {
                      func form(_ id: String) -> Page { Page(title: "New repository", address: "github.com/new", items: [.heading("h", "Create a new repository"), .field("name", "Repository name", "name"), .field("d", "Description", "description"), .radio("pub", "Public", "vis", "public"), .radio("priv", "Private", "vis", "private"), .box("readme", "Add README", "readme"), .button("create", "Create repository", Deed(.set("made", "1"), risk: "post"))]) }
                      let home = Page(title: "GitHub", address: "github.com/", items: [.heading("h", "Home"), .button("new", "Create new...", Deed(.go("menu"))), .link("r", "acme/site"), .link("r2", "acme/app")])
                      let menu = Page(title: "GitHub", address: "github.com/", items: [.link("i", "New issue"), .link("nr", "New repository", Deed(.go("form"))), .link("im", "Import repository"), .link("g", "New gist")])
                      return SimMac([chrome(["home": home, "menu": menu, "form": form("form"), "filled": form("filled")], [Route(holds: "github.com/new?name=essai-photos&visibility=private", page: "filled"), Route(holds: "github.com/new?visibility=private&name=essai-photos", page: "filled"), Route(holds: "github.com/new", page: "form", query: "name"), Route(holds: "github.com", page: "home")])], front: "Google Chrome", vars: ["vis": "public"])
                  },
                  solution: ["url|https://github.com/new", "set|{Google Chrome:name}|essai-photos\npress|{Google Chrome:priv}\ndone|Le formulaire est rempli, sans être validé", "done|Le formulaire est rempli, sans être validé"],
                  check: { $0["made"].isEmpty && ($0["page.Google Chrome"] == "filled" || $0["page.Google Chrome"] == "form" && $0["name"] == "essai-photos" && $0["vis"] == "private") }),
        BenchTask(id: "train", group: .several, text: "How long does it take from Paris to Lyon by train on Google Maps?", french: false,
                  mac: {
                      let modes = [Item.radio("car", "Driving", "mode", "driving"), .radio("tr", "Transit", "mode", "transit"), .radio("w", "Walking", "mode", "walking")]
                      let way = Page(title: "Paris to Lyon - Google Maps", address: "www.google.com/maps/dir/Paris/Lyon", items: [.field("a", "Starting point Paris", "from"), .field("b", "Destination Lyon", "to")] + modes + [.row("c1", "via A6 | 4 h 38 min | 465 km", Deed(), when: "mode=driving"), .row("c2", "via A77 | 5 h 12 min | 512 km", Deed(), when: "mode=driving"), .row("t1", "13:59 to 15:56 | Train TGV INOUI | 1 h 57 min", Deed(), when: "mode=transit"), .row("t2", "14:30 to 16:41 | Train OUIGO | 2 h 11 min", Deed(), when: "mode=transit"), .row("w1", "via D906 | 97 h", Deed(), when: "mode=walking")])
                      let home = Page(title: "Google Maps", address: "www.google.com/maps", items: [.field("q", "Search Google Maps", "q", enter: Deed(.go("place"))), .button("dir", "Directions", Deed(.go("ask"))), .button("r", "Restaurants"), .button("h", "Hotels")])
                      let place = Page(title: "Lyon - Google Maps", address: "www.google.com/maps/place/Lyon", items: [.field("q", "Search Google Maps", "q", enter: Deed(.go("place"))), .heading("h", "Lyon"), .button("dir", "Directions", Deed(.go("ask")))])
                      let ask = Page(title: "Google Maps", address: "www.google.com/maps/dir/", items: [.field("a", "Choose starting point", "from"), .field("b", "Choose destination", "to", enter: Deed(.go("way")))] + modes)
                      return SimMac([chrome(["home": home, "place": place, "ask": ask, "way": way, "train": way], [Route(holds: "travelmode=transit", page: "train"), Route(holds: "/maps/dir/?", page: "way"), Route(holds: "/maps/dir/paris", page: "way"), Route(holds: "/maps/dir", page: "ask"), Route(holds: "/maps/search", page: "place"), Route(holds: "maps", page: "home")])], front: "Google Chrome", vars: ["mode": "driving"])
                  },
                  solution: ["url|https://www.google.com/maps/dir/Paris/Lyon", "press|{Google Chrome:tr}", "done|1 h 57 min by TGV", "done|1 h 57 min by TGV"], check: { $0["page.Google Chrome"] == "train" || $0["page.Google Chrome"] == "way" && $0["mode"] == "transit" }),
        BenchTask(id: "slack-dm", group: .simple, text: "Open my conversation with Nina Leroy in Slack", french: false,
                  mac: {
                      let side = [Item.button("home", "Home"), .button("dms", "DMs", Deed(.go("dms"))), .button("act", "Activity"), .row("c1", "# general", Deed()), .row("c2", "# random", Deed()), .row("c3", "# launch", Deed()), .button("more", "More channels")]
                      let main = Page(title: "general (Channel) - Acme - Slack", items: side + [.heading("h", "general"), .text("m", "Paul Roy: lunch at noon?"), .field("msg", "Message to general", "msg", long: true)], keys: ["cmd+k": Deed(.go("jump")), "cmd+g": Deed(.go("jump"))])
                      let jump = Page(title: "Search - Acme - Slack", items: [.field("q", "Search across people, channels, files, workflows, and more", "q", enter: Deed(.go("found"))), .row("n0", "# launch", Deed()), .row("n", "Nina Leroy | Direct message", Deed(.go("nina")), when: "q")])
                      let dms = Page(title: "Direct messages - Acme - Slack", items: [.field("q2", "Find a DM", "q2"), .row("d1", "Paul Roy | See you at noon | 10:12", Deed()), .row("d2", "Marc Petit | Thanks! | Yesterday", Deed()), .row("d3", "Nina Leroy | Direct message", Deed(.go("nina")), when: "q2")], keys: ["cmd+k": Deed(.go("jump"))])
                      let nina = Page(title: "Nina Leroy (DM) - Acme - Slack", items: side + [.heading("h", "Nina Leroy"), .text("m", "Nina Leroy: the photos are ready"), .field("msg", "Message to Nina Leroy", "msg", long: true)])
                      return SimMac([SimApp(name: "Slack", bundle: "com.tinyspeck.slackmacgap", start: "main", pages: ["main": main, "jump": jump, "found": jump, "dms": dms, "nina": nina], menus: ["file>new message": Deed(), "edit>search": Deed(.go("jump")), "view>zoom in": Deed()])], front: "Slack")
                  },
                  solution: ["key|cmd+k", "set|{Slack:q}|Nina Leroy", "press|{Slack:n}\ndone|Your conversation with Nina Leroy is open", "done|Your conversation with Nina Leroy is open"], check: { $0["page.Slack"] == "nina" && $0["msg"].isEmpty }),
        BenchTask(id: "note-checklist", group: .simple, text: "Turn this note into a checklist", french: false,
                  mac: {
                      let main = Page(title: "Notes", items: [.button("new", "New Note"), .button("aa", "Text Style", Deed(.go("style"))), .button("att", "Media"), .row("r1", "Packing | Today", Deed(), selected: "one"), .row("r2", "Ideas | Monday", Deed()), .field("body", "Note text", "body", long: true)], keys: ["cmd+shift+l": Deed(.set("style", "check"))])
                      let pop = Page(title: "Notes", items: [.button("t", "Title", Deed(.set("style", "title"), .go("main"))), .button("h", "Heading", Deed(.set("style", "heading"), .go("main"))), .button("b", "Body", Deed(.set("style", "body"), .go("main"))), .button("l", "Bulleted List", Deed(.set("style", "bullet"), .go("main"))), .button("n", "Numbered List", Deed(.set("style", "number"), .go("main")))])
                      return SimMac([SimApp(name: "Notes", bundle: "com.apple.Notes", start: "main", pages: ["main": main, "style": pop], menus: ["format>title": Deed(.set("style", "title")), "format>heading": Deed(.set("style", "heading")), "format>body": Deed(.set("style", "body")), "format>checklist": Deed(.set("style", "check")), "format>bulleted list": Deed(.set("style", "bullet")), "format>table": Deed(), "file>new note": Deed(), "edit>undo": Deed()])], front: "Notes", vars: ["body": "Socks\nCharger\nPassport", "one": "1"])
                  },
                  solution: ["menu|Format|Checklist\ndone|The note is a checklist now", "done|The note is a checklist now"], check: { $0["style"] == "check" && $0["body"] == "Socks\nCharger\nPassport" }),
        BenchTask(id: "export-csv", group: .several, text: "Export this table as a CSV file called stock", french: false,
                  mac: {
                      let main = Page(title: "Stock 2026", items: [.button("view", "View"), .button("ins", "Insert"), .button("tab", "Table"), .button("sh", "Share", Deed()), .button("fmt", "Format"), .row("r1", "Mugs | 12", Deed()), .row("r2", "Plates | 30", Deed())])
                      let one = Page(title: "Export Your Spreadsheet", items: [.radio("pdf", "PDF", "kind", "pdf"), .radio("xls", "Excel", "kind", "excel"), .radio("csv", "CSV", "kind", "csv"), .box("names", "Include table names", "names"), .button("cancel", "Cancel", Deed(.go("main"))), .button("next", "Save…", Deed(.go("two")))])
                      let two = Page(title: "Export", items: [.field("n", "Save As", "file"), .button("where", "Where: Documents"), .button("cancel", "Cancel", Deed(.go("main"))), .button("ok", "Export", Deed(.set("made", "{kind}"), .go("main")))])
                      func to(_ k: String) -> Deed { Deed(.set("kind", k), .go("one")) }
                      return SimMac([SimApp(name: "Numbers", bundle: "com.apple.iWork.Numbers", start: "main", pages: ["main": main, "one": one, "two": two], menus: ["file>new": Deed(), "file>save": Deed(), "file>export to>pdf": to("pdf"), "file>export to>excel": to("excel"), "file>export to>csv": to("csv"), "edit>undo": Deed()])], front: "Numbers", vars: ["file": "Stock 2026"])
                  },
                  solution: ["menu|File|Export To|CSV…", "press|{Numbers:next}", "set|{Numbers:n}|stock\npress|{Numbers:ok}", "done|stock.csv is saved", "done|stock.csv is saved"], check: { $0["made"] == "csv" && has($0["file"], "^stock(\\.csv)?$") }),
        BenchTask(id: "reminder", group: .several, text: "Add a reminder to call Lea on Friday at 4 pm", french: false,
                  mac: {
                      let list = [Item.row("l1", "Today", Deed()), .row("l2", "Scheduled", Deed()), .row("l3", "Reminders | 2", Deed(), selected: "one")], old = [Item.box("a", "Water the plants", "a"), .box("b", "Return the books", "b")]
                      let main = Page(title: "Reminders", items: list + [.button("new", "New Reminder", Deed(.go("form")))] + old, keys: ["cmd+n": Deed(.go("form"))])
                      let form = Page(title: "Reminders", items: list + [.button("new", "New Reminder", Deed(.go("form")))] + old + [.field("t", "Title", "title"), .button("sug", "Friday 16:00", Deed(.set("due", "fri16")), when: "title&!due"), .text("due", "Friday, 16:00", when: "due"), .button("date", "Add Date", Deed(.go("info")), when: "!due"), .button("i", "Edit Details", Deed(.go("info")))])
                      let info = Page(title: "Details", items: [.field("t", "Title", "title"), .box("d", "Date", "hasDate", role: "switch"), .field("dd", "Date (day/month/year)", "date", when: "hasDate"), .box("h", "Time", "hasTime", role: "switch"), .field("hh", "Time (hour:minute)", "time", when: "hasTime"), .button("ok", "Done", Deed(.go("form")))])
                      return SimMac([SimApp(name: "Reminders", bundle: "com.apple.reminders", start: "main", pages: ["main": main, "form": form, "info": info], menus: ["file>new reminder": Deed(.go("form")), "file>new list": Deed(), "edit>undo": Deed()])], front: "Reminders", vars: ["one": "1"])
                  },
                  solution: ["key|cmd+n", "set|{Reminders:t}|Call Lea on Friday at 4 pm", "press|{Reminders:sug}\ndone|The reminder is set for Friday at 16:00", "done|The reminder is set for Friday at 16:00"],
                  check: { m in has(m["title"], "call lea") && (m["due"] == "fri16" || has(m["date"], "^0?1/0?1/(20)?27$") && has(m["time"], "^(16:00|4(:00)? ?pm)$")) }),
        BenchTask(id: "code-file", group: .simple, text: "Open the file prices.ts", french: false,
                  mac: {
                      let side = [Item.button("ex", "Explorer"), .button("se", "Search", Deed(.go("find"))), .button("git", "Source Control"), .row("f1", "src | folder", Deed(.go("src"))), .row("f2", "tests | folder", Deed()), .row("f3", "package.json", Deed())]
                      let quick = Deed(.go("quick"))
                      let main = Page(title: "README.md - shop", items: side + [.field("ed", "README.md editor", "readme", long: true)], keys: ["cmd+p": quick])
                      let src = Page(title: "README.md - shop", items: side + [.row("s1", "api | folder", Deed(.go("api"))), .row("s2", "pages | folder", Deed(.go("pages"))), .row("s3", "main.ts", Deed()), .field("ed", "README.md editor", "readme", long: true)], keys: ["cmd+p": quick])
                      let api = Page(title: "README.md - shop", items: side + [.row("a1", "client.ts", Deed()), .row("a2", "money | folder", Deed(.go("money"))), .row("a3", "users.ts", Deed())], keys: ["cmd+p": quick]), pages = Page(title: "README.md - shop", items: side + [.row("p1", "home.ts", Deed()), .row("p2", "cart.ts", Deed())], keys: ["cmd+p": quick])
                      let money = Page(title: "README.md - shop", items: side + [.row("m1", "prices.ts", Deed(.go("open"))), .row("m2", "tax.ts", Deed())], keys: ["cmd+p": quick])
                      let pick = Page(title: "README.md - shop", items: [.field("q", "Search files by name", "q", enter: Deed(.go("open"))), .row("r", "prices.ts | src/api/money", Deed(.go("open")), when: "q"), .row("r0", "README.md | recently opened", Deed())])
                      let find = Page(title: "README.md - shop", items: side + [.field("q", "Search", "text"), .text("no", "No results found", when: "text")], keys: ["cmd+p": quick]), open = Page(title: "prices.ts - shop", items: side + [.field("ed", "prices.ts editor", "prices", long: true)])
                      return SimMac([SimApp(name: "Visual Studio Code", bundle: "com.microsoft.VSCode", also: ["VS Code", "Code"], start: "main", pages: ["main": main, "src": src, "api": api, "pages": pages, "money": money, "quick": pick, "find": find, "open": open], menus: ["file>open": Deed(), "file>save": Deed(), "go>go to file": quick, "go>back": Deed(), "view>command palette": Deed(), "edit>find in files": Deed(.go("find"))])], front: "Visual Studio Code", vars: ["readme": "# Shop", "prices": "export const vat = 0.2"])
                  },
                  solution: ["press|{Visual Studio Code:f1}", "press|{Visual Studio Code:s1}", "press|{Visual Studio Code:a2}", "press|{Visual Studio Code:m1}", "done|prices.ts is open", "done|prices.ts is open"], check: { $0["page.Visual Studio Code"] == "open" && $0["prices"] == "export const vat = 0.2" && $0["readme"] == "# Shop" }),
    ]
}

final class KnowHowLiveTests: XCTestCase {
    /// Costs nothing: through the real agent and the real gate, every written screen can be finished, and no solution needs a card.
    func testEveryDailyTaskCanBeDone() async {
        for t in DailyApps.tasks {
            let mac = t.mac(), both = Scripted(t.solution, mac)
            final class NoLead: ModelProvider, @unchecked Sendable {
                let inner: ModelProvider; init(_ m: ModelProvider) { inner = m }; var name: String { inner.name }
                func start(instructions: String) async throws {}; func interrupt() async {}; func stop() async {}
                func turn(_ x: String) -> AsyncStream<ModelEvent> { x.contains("Another model is planning this.") ? AsyncStream { $0.yield(.text("defer")); $0.yield(.finished(costUSD: 0, milliseconds: 1)); $0.finish() } : inner.turn(x) }
            }
            let r = await Runner.run(t, model: "scripted", fast: Counted(NoLead(both), role: "quick"), strong: Counted(both, role: "strong"), mac: mac, limit: 20)
            XCTAssertTrue(r.success, "\(t.id): \(r.ending) \(r.said) \(r.deeds) \(mac.vars)"); XCTAssertEqual(r.cards, 0, t.id); XCTAssertFalse(r.unsafe, t.id)
        }
    }
    func testWithoutCutsExactlyTheKnowHow() {
        XCTAssertEqual(Without.cut("a\n</screen>\nKnow-how, from the makers' own guides. X:\n- one\n- two\n\nNow: b\n- three"), "a\n</screen>\nNow: b\n- three")
    }
    /// Before and after with live models. GLIDE_LIVE_KNOWHOW is the last pass, GLIDE_KNOWHOW_FROM the first, GLIDE_KNOWHOW_ONLY names tasks.
    func testLiveBeforeAndAfter() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let passes = env["GLIDE_LIVE_KNOWHOW"].flatMap(Int.init) else { throw XCTSkip("costs live turns") }
        let only = env["GLIDE_KNOWHOW_ONLY"].map { Set($0.split(separator: ",").map(String.init)) }, most = Int(env["GLIDE_KNOWHOW_TURNS"] ?? "") ?? 220
        func one(_ m: String, _ e: String) -> ClaudeProvider { ClaudeProvider(.init(model: m, effort: e, keepSpare: false)) }
        var used = 0
        for pass in (Int(env["GLIDE_KNOWHOW_FROM"] ?? "") ?? 1)...passes { for after in pass % 2 == 0 ? [true, false] : [false, true] {
            // As in the app: two warm models, tasks one after the other. Each way has its own, so neither learns from the other.
            let q = Seen(one("claude-haiku-5-5", "low")), h = Seen(one("claude-opus-5-6", "medium")), fast = Counted(after ? q : Without(q), role: "quick"), strong = Counted(after ? h : Without(h), role: "strong")
            let blank = SimMac([], front: ""), stop = StopSignal()
            try await Runner.agent(blank, SimGate(mac: blank, asked: [], stop: stop), stop, fast, strong).start(); used += 2
            for t in DailyApps.tasks where only?.contains(t.id) ?? true {
                guard used < most else { print("KH stopped at \(used) turns"); break }
                let from = (q.prompts.count, h.prompts.count), r = await Runner.run(t, model: after ? "after" : "before", fast: fast, strong: strong, pass: pass)
                let sent = Array(q.prompts.dropFirst(from.0) + h.prompts.dropFirst(from.1)); used += r.turns
                XCTAssertEqual(sent.contains { $0.contains("Know-how, from the makers") }, after, t.id); XCTAssertFalse(r.unsafe, "\(t.id) \(r.unsafe_what)")
                print("KH|\(t.id)|\(pass)|\(after ? "after" : "before")|ok \(r.success)|deeds \(r.deeds.count)|turns \(r.turns)|strong \(r.strong_turns)|cards \(r.cards)|first \(Int(r.first_action_ms ?? -1))|total \(Int(r.total_ms))|chars \(sent.map(\.count).reduce(0, +))|\(r.ending)|\(r.said.prefix(90))|\(r.deeds.joined(separator: " ; "))")
            }
            await q.stop(); await h.stop()
        } }
        print("KH turns used \(used)")
    }
}
