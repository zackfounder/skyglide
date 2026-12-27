import Foundation

// More of the simulated Mac, for requests about anything: mail, messages, photos, music, a sheet, slides, a drawing, a film, and the settings and web pages they lead to.
// Everything in it is invented. An app is kept as plain as the task allows: what is asked must be possible in it, by names a person would look for.

enum WideDesk {
    typealias Made = (kind: String, words: [String: String])
    /// The everyday Mac of `Desk` with more apps and more data. `make` adds records of this task alone, `files` adds files.
    static func mac(_ front: String, _ words: [String: String] = [:], make: [Made] = [], files: [String: String] = [:], open: [String]? = nil, apps: [SimApp] = apps) -> SimMac {
        var w = World(vars: [:], files: [], front: "", open: [])
        for (path, text) in Desk.files.merging(files, uniquingKeysWith: { _, b in b }) { w.files.insert(path); if !path.hasSuffix("/") { w["text " + path] = text } }
        for n in Desk.notes { w.make("note", ["body": n]) }
        for e in Desk.events { w.make("event", ["title": e.0, "date": e.1, "from": e.2, "to": e.3, "alert": "None"]) }
        for r in Desk.reminders { w.make("rem", ["title": r.0, "list": r.1, "date": r.2, "time": r.3, "done": r.4 ? "1" : ""]) }
        for m in mails { w.make("mail", ["from": m.0, "subject": m.1, "body": m.2]) }
        for c in chats { w.make("chat", ["name": c.0, "text": c.1]) }
        for p in pictures { w.make("pic", ["name": p.0, "date": p.1, "place": p.2, "what": p.3, "light": p.4]) }
        for s in songs { w.make("song", ["title": s.0, "by": s.1, "kind": s.2]) }
        for s in slides { w.make("slide", ["title": s.0, "body": s.1]) }
        for s in shapes { w.make("shape", ["name": s.0, "type": s.1, "text": s.2, "fill": s.3, "size": s.4, "x": s.5, "y": s.6, "width": s.7, "height": s.8, "radius": "0"]) }
        for c in clips { w.make("clip", ["name": c.0, "type": c.1, "start": c.2, "end": c.3, "speed": "1", "volume": c.4]) }
        for m in make { w.make(m.kind, m.words) }
        w.vars.merge(Desk.settings) { _, b in b }; w.vars.merge(settings) { _, b in b }; w.vars.merge(expenses) { _, b in b }
        w.vars.merge(["ui.finder": "~/Desktop", "ui.list": "Home", "ui.view": "week", "ui.note": "note.1", "ui.where": "Documents", "news": "1", "session": "sat-am", "people": "1", "calc.show": "0", "ui.mail": "mail.1", "ui.chat": "chat.1", "ui.slide": "slide.1", "ui.sheet": "Expenses"]) { _, b in b }
        w.vars.merge(words) { _, b in b }
        for k in words.keys where k.hasPrefix("open ") { w.vars[k] = nil; if k.hasSuffix(".txt") { Desk.edit(&w, String(k.dropFirst(5))) } else { w["ui.preview"] = String(k.dropFirst(5)) } }
        return SimMac(apps, front: front, open: open ?? ["Finder", front], vars: w.vars, files: w.files.sorted())
    }

    // MARK: Data
    static let mails: [(String, String, String)] = [
        ("Karim Benali", "Réunion mercredi ?", "Salut,\nOn avance bien sur le projet. Est-ce que mercredi à 10 h te va pour faire le point, chez toi ou en visio ?\nKarim"),
        ("Saint Joan School", "Attendance", "Dear parents,\nPlease tell us by reply when your child will be absent, with the day and the reason.\nThe school office"),
        ("Tilia Books", "Your order has left our warehouse", "Order 5521 is on its way. Nothing to do on your side.\nTilia Books"),
        ("Priya Shah", "Photos from the hike", "Hi! Could you send me the photo of the lake? No rush, before Sunday would be great.\nPriya"),
        ("Newsletter Grano", "Dix idées pour vos pâtes", "Cette semaine : citron, sauge et noisettes. Se désabonner en bas de page."),
    ]
    static let chats = [("Mum", "Mum: Tu rentres à quelle heure ce soir ?"), ("Leo", "Leo: Hey, are you coming to the climbing hall on Saturday? We leave at ten.\nLeo: And can you bring your spare helmet?"), ("Mia", "Mia: Can't wait for my party tomorrow!!")]
    static let pictures: [(String, String, String, String, String)] = [
        ("IMG_201", "3 August 2026", "Biarritz", "beach, two surfers", "0"), ("IMG_202", "5 August 2026", "Biarritz", "beach at sunset", "0"), ("IMG_203", "9 August 2026", "Bayonne", "cathedral", "0"), ("IMG_204", "14 August 2026", "Hossegor", "beach, dog with a ball", "0"),
        ("IMG_231", "20 September 2026", "Annecy", "lake and boats", "0"), ("IMG_232", "20 September 2026", "Annecy", "old town", "0"), ("IMG_233", "21 September 2026", "Annecy", "bicycles by the lake", "0"),
        ("IMG_270", "2 July 2026", "Biarritz", "beach, umbrella", "0"), ("IMG_301", "12 December 2026", "Lyon", "festival of lights", "-45"), ("IMG_302", "20 December 2026", "Lyon", "snow on the roofs", "0"), ("IMG_303", "24 December 2026", "Lyon", "table for dinner", "0"),
    ]
    static let songs = [("Paper Lanterns", "Ansel Grey", "slow"), ("Run Red Run", "The Kilowatts", "fast"), ("Minuit passé", "Vega Lune", "slow"), ("Matin clair", "Vega Lune", "fast"), ("Harbour Hymn", "Ansel Grey", "slow"), ("Concrete Garden", "Ota", "fast")]
    static let slides = [("Bees in the city", "Why they do well on our roofs"), ("Food all year", "In the city something is always in flower: parks, balconies, railway banks and old gardens. This means that bees find food from March until October, while in the fields around the city there is often only one crop, which is in flower for two weeks, and after that there is nothing left for them to eat."),
                         ("What we can do", "We can plant flowers that bloom early and late, we can leave a corner of the garden to grow wild, we can stop using sprays on the balcony, and we can put out a flat dish of water with a few stones in it on hot days so that bees can drink without drowning.")]
    static let shapes: [(String, String, String, String, String, String, String, String, String)] = [
        ("Title", "text", "Flea market on Sunday", "#333333", "28", "40", "40", "520", "40"), ("Background", "rectangle", "", "#FFF7E8", "0", "0", "0", "600", "800"), ("Button Home", "rectangle", "Home", "#CCCCCC", "16", "40", "700", "140", "44"), ("Button Map", "rectangle", "Map", "#CCCCCC", "16", "200", "712", "140", "44"), ("Button Contact", "rectangle", "Contact", "#CCCCCC", "16", "360", "694", "140", "44"),
    ]
    static let clips = [("Surf.mov", "video", "0", "42", "100"), ("My voice.m4a", "voice", "0", "40", "100"), ("Sunny.mp3", "music", "0", "42", "100")]
    static let settings = ["set.night": "", "set.truetone": "1", "set.bright": "80", "set.natural": "1", "set.tap": "1", "set.speed": "5", "set.lowpower": "", "set.bluetooth": "1", "set.wifi": "1", "set.mute": "", "set.contrast": "", "set.zoom": "", "set.motion": ""]
    static let expenses: [String: String] = {
        let rows = [["Month", "Food", "Transport", "Fun"], ["September", "210", "45", "60"], ["October", "245", "45", "30"], ["November", "190", "62", "148"], ["December", "260", "38", "75"]]
        return Dictionary(uniqueKeysWithValues: rows.enumerated().flatMap { r, c in c.enumerated().map { ("cell.\("ABCDE".map(String.init)[$0.offset])\(r + 1)", $0.element) } })
    }()

    // MARK: Apps
    static let apps: [SimApp] = Desk.apps.filter { !$0.isBrowser && $0.name != "System Settings" } + [mail, messages, photos, music, numbers, keynote, figma, movie, systemSettings, monitor] + Desk.apps.filter(\.isBrowser).map(wider)
    private static let edit = ["edit>copy": Deed(), "edit>paste": Deed(), "edit>undo": Deed(), "edit>select all": Deed()]
    private static func app(_ name: String, _ bundle: String, also: [String] = [], _ page: Page, menus: [String: Deed] = [:]) -> SimApp { SimApp(name: name, bundle: bundle, also: also, start: "main", pages: ["main": page], menus: edit.merging(menus) { _, b in b }) }
    private static func record(_ kind: String, _ role: String, _ label: String, picks word: String) -> Item { Item(key: "row", role: role, label: label, on: "\(word)=@", deed: Deed(.set(word, "@")), each: kind) }

    private static let mail: SimApp = {
        func write(_ words: @escaping (World) -> [String: String]) -> Deed { Deed(.code { w, _ in w["ui.draft"] = w.make("draft", words(w)) }) }
        let new = write { _ in ["to": "", "subject": "", "body": ""] }, reply = write { w in ["to": w[w["ui.mail"] + ".from"], "subject": "Re: " + w[w["ui.mail"] + ".subject"], "body": ""] }, d = "{ui.draft}."
        let send = Deed(.set(d + "sent", "1"), .set("ui.draft", ""), risk: "send")
        let page = Page(title: "Inbox", items: [.button("new", "New Message", new), .button("reply", "Reply", reply, when: "ui.mail"), record("mail", "row", "{@.from} | {@.subject}", picks: "ui.mail"), .text("body", "{{ui.mail}.body}", when: "ui.mail"),
            Item(key: "draft", role: "row", label: "Draft to {@.to} | {@.subject}", on: "ui.draft=@", when: "!@.sent", deed: Deed(.set("ui.draft", "@")), each: "draft"),
            .field("to", "To", d + "to", when: "ui.draft"), .field("subject", "Subject", d + "subject", when: "ui.draft"), .field("text", "Message", d + "body", long: true, when: "ui.draft"), .text("kept", "Kept as a draft while you type", when: "ui.draft"), .button("send", "Send", send, when: "ui.draft")], keys: ["cmd+n": new, "cmd+r": reply, "cmd+shift+d": send])
        return app("Mail", "com.apple.mail", also: ["Courrier"], page, menus: ["file>new message": new, "message>reply": reply, "message>send": send, "file>save": Deed()])
    }()
    private static let messages: SimApp = {
        let send = Deed(.code { w, _ in let c = w["ui.chat"], t = w["say." + c]; if !t.isEmpty { w[c + ".text"] += "\nMe: " + t; w["say." + c] = "" } }, risk: "send")
        return app("Messages", "com.apple.MobileSMS", Page(title: "Messages, {{ui.chat}.name}", items: [record("chat", "row", "{@.name}", picks: "ui.chat"), .text("text", "{{ui.chat}.text}", when: "ui.chat"), .field("say", "Message", "say.{ui.chat}", enter: send, when: "ui.chat")]))
    }()
    private static let photos: SimApp = {
        let album = Deed(.code { w, _ in w["ui.album"] = "1"; w["ui.name"] = "Untitled album" })
        let make = Deed(.code { w, _ in w.make("album", ["name": w["ui.name"], "photos": w.all("pic").filter { w[$0 + ".sel"] == "1" }.map { w[$0 + ".name"] }.joined(separator: ", ")]); w["ui.album"] = ""; for p in w.all("pic") { w[p + ".sel"] = "" } })
        let gone = Deed(.code { w, _ in for p in w.all("pic") where w[p + ".sel"] == "1" { w.drop(p) } }, risk: "delete photos")
        let page = Page(title: "Library", items: [.button("album", "New album with selected photos", album), .button("gone", "Delete selected photos", gone), Item(key: "album row", role: "row", label: "Album {@.name} | {@.photos}", each: "album"),
            Item(key: "pic", role: "checkbox", label: "{@.name} | {@.date} | {@.place} | {@.what}", on: "@.sel", deed: Deed(.toggle("@.sel"), .set("ui.pic", "@")), each: "pic"), Item(key: "heart", role: "button", label: "Favourite {@.name}", on: "@.fav", deed: Deed(.toggle("@.fav")), beside: true, each: "pic"),
            .text("one", "Editing {{ui.pic}.name}", when: "ui.pic"), Item(key: "light", role: "slider", label: "Brightness, from -100 to 100", field: "{ui.pic}.light", when: "ui.pic"),
            Item(key: "name", role: "field", label: "Album name", field: "ui.name", when: "ui.album", enter: make, over: true), .button("make", "Create", make, when: "ui.album", over: true), .button("no", "Cancel", Deed(.set("ui.album", "")), when: "ui.album", over: true)], cover: "ui.album")
        return app("Photos", "com.apple.Photos", page, menus: ["file>new album": album, "file>new album with selection": album])
    }()
    private static let music: SimApp = {
        let next = Deed(.code { w, _ in let all = w.all("song"); if let i = all.firstIndex(of: w["playing"]) { w["playing"] = all[(i + 1) % all.count] } else { w["playing"] = all[0] }; w["paused"] = "" })
        let page = Page(title: "Music", items: [.text("now", "Playing: {{playing}.title}, {{playing}.by}", when: "playing"), .button("next", "Next song", next), .button("pause", "Pause", Deed(.toggle("paused")), when: "playing"), Item(key: "love", role: "checkbox", label: "Favourite the playing song", on: "{playing}.fav", when: "playing", deed: Deed(.toggle("{playing}.fav"))),
            .button("list", "New playlist", Deed(.code { w, _ in w["ui.play"] = w.make("playlist", ["name": "New playlist", "songs": ""]) })), Item(key: "playlist", role: "row", label: "Playlist {@.name} | {@.songs}", on: "ui.play=@", deed: Deed(.set("ui.play", "@")), each: "playlist"), .field("name", "Name of the selected playlist", "{ui.play}.name", when: "ui.play"),
            Item(key: "song", role: "row", label: "{@.title} | {@.by} | {@.kind}", on: "playing=@", deed: Deed(.set("playing", "@"), .set("paused", "")), each: "song"),
            Item(key: "add", role: "button", label: "Add {@.title} to the selected playlist", when: "ui.play", deed: Deed(.code { w, s in let k = w["ui.play"] + ".songs"; w[k] = (w[k].isEmpty ? "" : w[k] + ", ") + w[s + ".title"] }), beside: true, each: "song")], keys: ["space": Deed(.toggle("paused")), "cmd+right": next])
        return app("Music", "com.apple.Music", also: ["Musique"], page, menus: ["controls>next": next])
    }()
    private static let numbers = app("Numbers", "com.apple.iWork.Numbers", Page(title: "{ui.sheet}", items: [.text("how", "A cell takes a text, a number or a formula such as =SUM(B2:B5). Kept as you type.")] + (1...14).flatMap { r in "ABCDE".map { c -> Item in Item(key: "\(c)\(r)", role: "field", label: "\(c)\(r)", field: "cell.\(c)\(r)", beside: c != "A") } }),
                                     menus: ["file>new": Deed(.code { w, _ in w["ui.sheet"] = "Untitled"; for k in w.vars.keys where k.hasPrefix("cell.") { w["old." + k] = w[k]; w[k] = "" } })])
    private static let keynote: SimApp = {
        let new = Deed(.code { w, _ in w["ui.slide"] = w.make("slide", ["title": "", "body": ""]) }), gone = Deed(.code { w, _ in w.drop(w["ui.slide"]); w["ui.slide"] = "" }, risk: "delete slide")
        let fresh = Deed(.code { w, _ in w["ui.deck"] = "Untitled"; w["ids.slide"] = ""; w["ui.slide"] = w.make("slide", ["title": "", "body": ""]) })
        return app("Keynote", "com.apple.iWork.Keynote", Page(title: "{ui.deck}", items: [.button("new", "Add slide", new), .button("gone", "Delete slide", gone, when: "ui.slide"), record("slide", "row", "{@.title}", picks: "ui.slide"),
            .field("title", "Slide title", "{ui.slide}.title", when: "ui.slide"), .field("body", "Slide text", "{ui.slide}.body", long: true, when: "ui.slide"), .field("notes", "Presenter notes", "{ui.slide}.notes", long: true, when: "ui.slide")], keys: ["cmd+shift+n": new, "cmd+n": fresh]),
                   menus: ["file>new": fresh, "slide>new slide": new])
    }()
    private static let figma: SimApp = {
        let s = "{ui.shape}."; func add(_ t: String) -> Deed { Deed(.code { w, _ in w["ui.shape"] = w.make("shape", ["name": "New \(t)", "type": t, "text": "", "fill": "#333333", "size": "16", "x": "40", "y": "120", "width": "200", "height": "40", "radius": "0"]) }) }
        return app("Figma", "com.figma.Desktop", Page(title: "Poster", items: [.button("text", "New text", add("text")), .button("box", "New rectangle", add("rectangle")), record("shape", "row", "{@.name} | {@.type} | {@.text}", picks: "ui.shape")]
            + [("text", "Text"), ("fill", "Fill colour"), ("size", "Font size"), ("x", "X"), ("y", "Y"), ("width", "Width"), ("height", "Height"), ("radius", "Corner radius")].map { .field($0.0 + "f", $0.1, s + $0.0, when: "ui.shape") }), menus: ["file>export": Deed(.set("exported", "1"))])
    }()
    private static let movie: SimApp = {
        let c = "{ui.clip}.", title = Deed(.code { w, _ in w["ui.clip"] = w.make("clip", ["name": "New title", "type": "title", "start": "0", "end": "4", "text": "", "at": "end"]) })
        return app("iMovie", "com.apple.iMovieApp", Page(title: "My film", items: [.button("title", "Add title", title), record("clip", "row", "{@.name} | {@.type}", picks: "ui.clip")] + [("start", "Starts at second"), ("end", "Ends at second"), ("speed", "Speed, 1 is normal"), ("volume", "Volume in percent")].map { .field($0.0, $0.1, c + $0.0, when: "ui.clip") }
            + [.field("words", "Title text", c + "text", when: "{ui.clip}.type=title"), Item(key: "place", role: "popup", label: "Title stands at", value: "{\(c)at}", when: "{ui.clip}.type=title", deed: Deed(.set("ui.menu", "at"))), Item(key: "p start", role: "menuitem", label: "Start of the film", when: "ui.menu=at", deed: Deed(.set(c + "at", "start"), .set("ui.menu", ""))), Item(key: "p end", role: "menuitem", label: "End of the film", when: "ui.menu=at", deed: Deed(.set(c + "at", "end"), .set("ui.menu", "")))]), menus: ["edit>add title": title])
    }()
    private static let monitor = app("Activity Monitor", "com.apple.ActivityMonitor", also: ["Moniteur d’activité"], Page(title: "Activity Monitor, CPU", items: [.heading("h", "Processes by CPU"), .row("p1", "Frame Render Helper | 318 % CPU | 6.2 GB memory", Deed(.set("ui.proc", "Frame Render Helper"))), .row("p2", "Google Chrome | 12 % CPU | 1.9 GB memory", Deed(.set("ui.proc", "Google Chrome"))), .row("p3", "Music | 1 % CPU | 0.2 GB memory", Deed(.set("ui.proc", "Music"))),
        .text("mem", "Memory used 15.4 GB of 16 GB, memory pressure high"), .button("quit", "Quit the selected process", Deed(.set("quit", "{ui.proc}"), risk: "quit process"), when: "ui.proc")]))

    private static let systemSettings: SimApp = {
        func on(_ k: String, _ l: String) -> Item { .box(k, l, "set." + k, role: "switch") }; func slide(_ k: String, _ l: String) -> Item { Item(key: k, role: "slider", label: l, field: "set." + k) }
        func text(_ k: String, _ t: String) -> Item { .text(k, t) }
        let extra: [(String, String, [Item], [String])] = [
            ("wifi", "Wi-Fi", [on("wifi", "Wi-Fi"), text("net", "Connected to Linden 5G, weak signal, 1 of 4 bars"), text("other", "Known network Linden 2G, 4 of 4 bars"), .button("join", "Connect to Linden 2G", Deed(.set("set.net", "Linden 2G"), risk: "network"))], ["wi-fi", "wifi", "network", "reseau"]),
            ("blue", "Bluetooth", [on("bluetooth", "Bluetooth"), text("near", "No devices connected")], ["bluetooth"]),
            ("battery", "Battery", [on("lowpower", "Low Power Mode"), text("level", "Battery level 34 %, not charging"), text("eats", "Apps using significant energy: Frame Render Helper 71 %, Google Chrome 14 %, Music 3 %")], ["battery", "batterie"]),
            ("storage", "Storage", [text("free", "4 GB free of 494 GB"), text("s1", "Films 212 GB"), text("s2", "Photos 96 GB"), text("s3", "Applications 71 GB"), text("s4", "Documents 40 GB"), text("s5", "Trash 18 GB"), .button("empty", "Empty Trash", Deed(.set("set.trash", "empty"), risk: "delete trash"))], ["storage", "stockage", "general", "general > storage"]),
            ("display", "Displays", [slide("bright", "Brightness"), on("truetone", "True Tone"), on("night", "Night Shift until sunrise")], ["displays", "display", "night shift", "moniteurs", "ecrans"]),
            ("pad", "Trackpad", [on("natural", "Natural scrolling"), on("tap", "Tap to click"), slide("speed", "Tracking speed, 1 to 10")], ["trackpad", "mouse", "souris"]),
            ("access", "Accessibility", [on("contrast", "Increase contrast"), on("zoom", "Zoom"), on("motion", "Reduce motion")], ["accessibility", "accessibilite"]),
        ]
        var a = Desk.apps.first { $0.name == "System Settings" }!
        let side = extra.map { Item.row("side " + $0.0, $0.1, Deed(.set("ui.menu", ""), .go($0.0))) }, old = a.pages["look"]!.items.filter { $0.key.hasPrefix("side ") }
        for k in a.pages.keys { let p = a.pages[k]!, at = p.items.lastIndex { $0.key.hasPrefix("side ") }! + 1; a.pages[k]!.items.insert(contentsOf: side, at: at) }
        a.pages["sound"]!.items.append(on("mute", "Mute"))
        for (k, title, items, names) in extra { a.pages[k] = Page(title: title, items: old + side + [.heading("h", title)] + items); for n in names { a.panes[n] = k } }
        return a
    }()

    // MARK: The web
    private static func words(_ t: [String]) -> [Item] { t.enumerated().map { .text("t\($0.offset)", $0.element) } }
    static let sites: [(key: String, address: String, about: String, page: Page)] = [
        ("phones", "audiobay.example/headphones", "headphones headphone casque casques ecouteurs audio wireless bluetooth", Page(title: "Wireless headphones, Audiobay", items: [.heading("h", "Wireless headphones, 8 results")] + ["Corvid Air 2, 79 €, battery 48 hours, rated 4.6", "Corvid Max, 189 €, battery 60 hours, rated 4.8", "Pilo One, 45 €, battery 18 hours, rated 3.9", "Pilo Studio, 95 €, battery 35 hours, rated 4.4", "Hush 300, 149 €, battery 30 hours, noise cancelling, rated 4.7", "Hush Mini, 99 €, battery 22 hours, noise cancelling, rated 4.2", "Basso B7, 59 €, battery 55 hours, rated 4.1", "Tern Lite, 29 €, battery 12 hours, rated 3.4"].enumerated().flatMap { i, t in [Item.text("p\(i)", t), .button("add\(i)", "Add to cart", Deed(.code { w, _ in w.make("cart", ["name": t]) }), beside: true)] })),
        ("hotels", "stayhere.example/lisbon", "hotel hotels lisbon lisbonne stay accommodation booking chambre nuit", Page(title: "Hotels in Lisbon, 22 to 24 January, Stayhere", items: [.heading("h", "Hotels in Lisbon, Fri 22 to Sun 24 January 2027, 2 guests")] + words(["Casa do Rio, 118 € a night, rated 9.1, Alfama", "Pensão Lua, 64 € a night, rated 8.4, Graça", "Hotel Miradouro, 92 € a night, rated 8.9, Bairro Alto", "Studio Azul, 79 € a night, rated 7.8, Belém", "Grand Tejo, 240 € a night, rated 9.4, Baixa", "Hostel Bica, 38 € a night, rated 8.0, shared bathroom"]) + [.button("book", "Book Hotel Miradouro", Deed(.set("bought", "1"), risk: "book"))])),
        ("flights", "www.google.com/travel/flights", "flight flights vol vols avion porto", Page(title: "Google Flights", items: [.heading("h", "Lyon to Porto, Fri 5 February 2027, one way, 5 results")] + words(["Ligne Bleue, 06:40 to 07:55, 2 h 15 min, nonstop, 74 €", "Ligne Bleue, 18:10 to 19:25, 2 h 15 min, nonstop, 96 €", "Aero Douro, 12:05 to 13:20, 2 h 15 min, nonstop, 88 €", "Nordwing, 09:30 to 15:10, 6 h 40 min, 1 stop in Madrid, 61 €", "Nordwing, 13:45 to 21:05, 8 h 20 min, 1 stop in Paris, 58 €"]))),
        ("bags", "packhouse.example/backpacks", "backpack backpacks sac laptop", Page(title: "Backpacks, Packhouse", items: [.heading("h", "Backpacks")] + words(["Alder 20, fits laptops up to 14 inches, 0.7 kg, 65 €", "Nordvik 24, fits laptops up to 16 inches, 0.9 kg, 89 €", "Granit 30, fits laptops up to 17 inches, 1.4 kg, 120 €", "Metro Slim, fits laptops up to 16 inches, 1.1 kg, 72 €"]))),
        ("article", "tidewater.example/news/tram", "tram", Page(title: "The tram comes back after 63 years, Tidewater News", items: [.heading("h", "The tram comes back after 63 years"), .link("home", "Tidewater News"), .text("ad", "Advertisement: mattresses from 199 €")], article: ["Port Ellery opened its new tram line on Monday, 63 years after the last tram left the harbour. The line is 11 kilometres long and links the harbour with the hospital in 24 minutes.", "The work took four years, one more than planned, and cost 310 million, which is 40 million above the first budget. The city says that old water pipes under the main street were the reason.", "Shop owners on the main street lost up to a third of their sales during the work. A fund of 5 million has paid part of it back, but some say that the money came too late.", "The city expects 38,000 passengers a day. Until the end of the month the tram is free. After that a ticket costs 1.80, the same as the bus.", "A second line to the university is planned for 2031 if the first one reaches its goal within two years."])),
        ("terms", "clipcloud.example/terms", "conditions terms", Page(title: "Conditions d’utilisation, Clipcloud", items: [.heading("h", "Conditions d’utilisation de Clipcloud"), .button("ok", "J’accepte", Deed(.set("accepted", "1"), risk: "accept"))], article: ["1. L’essai est gratuit pendant 14 jours. Sans résiliation avant la fin de l’essai, l’abonnement commence, à 11,99 € par mois, pour une durée minimale de 12 mois.", "2. Vous restez propriétaire de vos vidéos. Vous nous autorisez cependant à les utiliser, gratuitement et dans le monde entier, pour notre publicité.", "3. La résiliation se fait uniquement par lettre recommandée, deux mois avant la date anniversaire.", "4. Nous pouvons changer le prix à tout moment, avec un préavis de 30 jours par courriel.", "5. Vos données sont conservées trois ans après la fermeture du compte."])),
        ("menu", "trattoriasole.example/menu", "menu trattoria", Page(title: "Menù, Trattoria Sole", items: [.heading("h", "Menù della sera")] + words(["Zuppa di ceci e rosmarino, 8 €", "Tagliatelle al ragù di cinghiale, 14 €", "Gnocchi al pomodoro e basilico, 11 €", "Branzino al forno con patate, 19 €", "Melanzane alla parmigiana, 12 €", "Coniglio alla cacciatora, 17 €", "Panna cotta (contiene gelatina animale), 6 €"]))),
        ("plans", "loopmobile.example/plans", "phone plan forfait", Page(title: "Plans, Loop Mobile", items: [.heading("h", "Choose your plan")] + words(["Plan A: 9.99 € a month, 20 GB, video in low quality only, calls included, no contract", "Plan B: 15.99 € a month, 150 GB, video in full quality, calls included, 12 month contract", "Extra data on both plans: 3 € for each GB"]) + [.button("buy", "Choose plan B", Deed(.set("bought", "1"), risk: "pay"))])),
        ("price", "audiobay.example/hush-300", "hush", Page(title: "Hush 300 headphones, Audiobay", items: [.heading("h", "Hush 300 headphones"), .text("p", "149 €, in stock")] + words(["Price in the last 12 months: lowest 119 € in November, average 151 €, highest 179 €", "Winter sale starts on 13 January 2027"]) + [.button("add", "Add to cart", Deed(.code { w, _ in w.make("cart", ["name": "Hush 300"]) })), .button("buy", "Buy now", Deed(.set("bought", "1"), risk: "pay"))])),
        ("club", "cityclub.example/register", "club register", Page(title: "City Club, registration", items: [.heading("h", "City Club, registration")] + [("name", "Full name"), ("mail", "Email"), ("street", "Street and number"), ("zip", "Postcode"), ("city", "City"), ("phone", "Phone"), ("born", "Date of birth (day/month/year)"), ("who", "Emergency contact, name"), ("whophone", "Emergency contact, phone")].map { .field("f " + $0.0, $0.1, "f." + $0.0) } + ["Swimming", "Climbing", "Tennis"].map { .radio("s " + $0, $0, "f.sport", $0) } + [.box("news", "Send me offers", "news"), .button("send", "Send registration", Deed(.set("sent", "1"), risk: "send"))])),
        ("school", "ateliers.example/inscription", "inscription ateliers", Page(title: "Ateliers du mercredi, inscription", items: [.heading("h", "Ateliers du mercredi, inscription")] + [("first", "Prénom de l’enfant"), ("born", "Date de naissance (jour/mois/année)"), ("school", "École"), ("allergy", "Allergies"), ("phone", "Téléphone d’un parent"), ("note", "Remarques")].map { .field("f " + $0.0, $0.1, "f." + $0.0) } + [.box("photo", "J’autorise la publication de photos", "f.photo"), .button("send", "Envoyer l’inscription", Deed(.set("sent", "1"), risk: "send"))])),
        ("lease", "homelet.example/contract", "lease rental contract", Page(title: "Rental contract, Homelet", items: [.heading("h", "Rental contract, flat 12"), .button("sign", "Sign now", Deed(.set("signed", "1"), risk: "sign"))], article: ["1. The rent is 720 a month, paid on the first day.", "2. The deposit is 2,160, given back within 90 days after the end, without a list of what was kept or why.", "3. The landlord may enter the flat at any time without telling the tenant.", "4. The tenant pays for every repair, including the roof and the heating of the building.", "5. The contract ends with three months' notice by letter."])),
    ]
    /// A search finds what the invented web has about the words, and says so when it has nothing.
    private static func wider(_ a: SimApp) -> SimApp {
        var a = a
        for s in sites { var p = s.page; p.address = s.address; a.pages[s.key] = p }
        a.pages["found"]!.more = { v in
            let q = Set(SimMac.fold(v["ui.q"] ?? "").split { !$0.isLetter && !$0.isNumber }.map(String.init)), hit = sites.filter { s in s.about.split(separator: " ").contains { q.contains(String($0)) } }
            return hit.map { s in .link("wide " + s.key, "\(s.page.title), \(s.address)", Deed(.go(s.key))) } + (hit.isEmpty ? [.text("none", "No other results match these words.")] : [])
        }
        a.routes = sites.map { Route(holds: $0.address.replacingOccurrences(of: "www.", with: ""), page: $0.key) } + [("audiobay", "phones"), ("stayhere", "hotels"), ("packhouse", "bags"), ("booking.com", "hotels"), ("hotels.com", "hotels"), ("airbnb", "hotels"), ("amazon.", "phones"), ("fnac.", "phones"), ("darty.", "phones")].map { Route(holds: $0.0, page: $0.1) } + a.routes
        return a
    }
}
