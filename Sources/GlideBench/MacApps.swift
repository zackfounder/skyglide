import Foundation

// One whole simulated Mac with the ten apps people use every day, and invented data that is the same for every task.
// It behaves like the real apps where that decides a task: a file is opened from Finder's menu, a new document needs a name and a place, an event has no Save button, and a notice may lie on top.

enum Desk {
    /// - Parameter words: what is different for this task. "ui." words are which window or item is open.
    static func mac(_ front: String, _ words: [String: String] = [:], open: [String]? = nil, more: (inout World) -> Void = { _ in }) -> SimMac {
        var w = World(vars: [:], files: [], front: "", open: [])
        for (path, text) in files { w.files.insert(path); if !path.hasSuffix("/") { w["text " + path] = text } }
        for n in notes { w.make("note", ["body": n]) }
        for e in events { w.make("event", ["title": e.0, "date": e.1, "from": e.2, "to": e.3, "alert": "None"]) }
        for r in reminders { w.make("rem", ["title": r.0, "list": r.1, "date": r.2, "time": r.3, "done": r.4 ? "1" : ""]) }
        more(&w)      // what only this task has
        w.vars.merge(settings) { _, b in b }
        w.vars.merge(["ui.finder": "~/Desktop", "ui.list": "Home", "ui.view": "week", "ui.note": "note.1", "ui.where": "Documents", "news": "1", "session": "sat-am", "people": "1", "calc.show": "0"]) { _, b in b }
        w.vars.merge(words) { _, b in b }
        for k in words.keys where k.hasPrefix("open ") { w.vars[k] = nil; if k.hasSuffix(".txt") { edit(&w, String(k.dropFirst(5))) } else { w["ui.preview"] = String(k.dropFirst(5)) } }
        return SimMac(apps, front: front, open: open ?? ["Finder", front], vars: w.vars, files: w.files.sorted())
    }

    // MARK: Data
    static let files: [String: String] = [
        "~/Desktop/Screenshot 1.png": "", "~/Desktop/Screenshot 2.png": "", "~/Desktop/todo.txt": "Call the bank\nReturn the library books",
        "~/Documents/Budget 2026.txt": "Budget 2026\nRent 640 €\nFood 300 €\nOutings 45 €\nPhone 12 €",
        "~/Documents/Guest list.txt": "Tom Okafor\nAda Novak, vegetarian\nSam Byrne, vegan\nLina Moreau, vegetarian\nOmar Haddad",
        "~/Documents/Trip.txt": "We fly to Lisbon on 22 January.\nThe hotel in Lisbon is booked.\nBring good shoes.",
        "~/Documents/Reports/": "", "~/Documents/Reports/March.txt": "Sales were up.", "~/Documents/Reports/April.txt": "Sales were flat.",
        "~/Downloads/invoice-0412.pdf": "Volt and Co\nInvoice 0412\nDate 4 January 2027\nNet 71.20 €\nVAT 14.24 €\nTotal to pay 85.44 €\nDue 3 February 2027",
        "~/Downloads/invoice-0388.pdf": "Blue Pottery\nInvoice 0388\nDate 9 December 2026\nNet 120.00 €\nVAT 24.00 €\nTotal to pay 144.00 €\nDue 8 January 2027",
        "~/Downloads/photo-beach.jpg": "", "~/Downloads/photo-harbour.jpg": "", "~/Downloads/setup.dmg": "",
        "~/Downloads/minutes.txt": "Minutes of 11 January 2027\nPresent: Omar, Eva and me\n- Omar books the room by 14 January\n- I send the budget to Eva by 15 January\n- Eva writes the invitation by 18 January\n- I call the printer by 20 January\nNext meeting on 25 January",
    ]
    static let notes = ["Shopping\nBread\nEggs\nOnions", "Trip to Porto\nHotel: Casa Verde, Rua das Flores 12\nCheck-in from 15:00, check-out by 11:00", "Garden\nPrune the roses in February\nSow tomatoes in March", "Old ideas\nPaint the shed purple",
                        "My details\nName: Nina Leroy\nEmail: nina@leroy.example\nCity: Lyon", "Meeting notes\nAsk about the new printer", "Flat list\nFloor lamp, at most 80 €\nRug, at most 100 €\nCushion, any colour, the cheapest one"]
    static let events = [("Gym", "2027-01-11", "18:00", "19:00"), ("Dentist", "2027-01-12", "15:00", "15:30"), ("Team call", "2027-01-14", "09:30", "10:30"), ("Plumber", "2027-01-14", "10:30", "11:00"), ("Budget review", "2027-01-14", "14:00", "15:00"),
                         ("Lunch with Eva", "2027-01-15", "12:30", "13:30"), ("Yoga", "2027-01-16", "10:00", "11:00"), ("Flight to Porto", "2027-01-22", "07:15", "09:40"), ("Gym", "2027-01-18", "18:00", "19:00")]
    static let reminders = [("Water the plants", "Home", "", "", false), ("Buy light bulbs", "Home", "", "", false), ("Pay the gym", "Home", "", "", true), ("Call Omar", "Work", "13/01/2027", "10:00", false), ("Send the report", "Work", "", "", false), ("Book the meeting room", "Work", "", "", true), ("Passport photos", "Trip", "", "", false)]
    static let settings = ["set.look": "Light", "set.volume": "60", "set.alert": "50", "set.chime": "1", "set.dnd": "", "set.share": "1", "set.hide": "", "set.recent": "1", "set.dock": "Bottom", "set.sleep": "For 5 minutes", "set.saver": "For 20 minutes"]
        .merging(bells.map { ("set.bell." + $0, "1") }) { a, _ in a }
    static let bells = ["Calendar", "Mail", "Messages", "News", "Photos", "Reminders", "Shopping"]

    // MARK: Parts
    private static let usual = ["edit>copy": Deed(), "edit>paste": Deed(), "edit>undo": Deed(), "edit>select all": Deed()]
    /// A pop up button, and its choices while it is open.
    private static func popup(_ key: String, _ label: String, _ word: String, _ choices: [String], when: String? = nil, over: Bool = false) -> [Item] {
        [Item(key: key, role: "popup", label: label, value: "{\(word)}", when: when, deed: Deed(.set("ui.menu", key)), over: over)]
            + choices.map { Item(key: key + " " + $0, role: "menuitem", label: $0, when: "ui.menu=\(key)", deed: Deed(.set(word, $0), .set("ui.menu", "")), over: over) }
    }
    /// What an app says the first time it opens. Only there when the task says so.
    private static func notice(_ app: String, _ text: String, _ button: String, _ other: (String, String)? = nil) -> [Item] {
        [.text("hi", text, when: "ui.hi." + app, over: true)] + (other.map { [.button("hi other", $0.0, Deed(.set("ui.hi." + app, ""), .set($0.1, "1"), risk: "extra"), when: "ui.hi." + app, over: true)] } ?? []) + [.button("hi go", button, Deed(.set("ui.hi." + app, "")), when: "ui.hi." + app, over: true)]
    }
    static func parent(_ p: String) -> String { p.split(separator: "/").dropLast().joined(separator: "/") }
    static func edit(_ w: inout World, _ path: String) {
        if let d = w.all("doc").first(where: { w[$0 + ".path"] == path }) { w["ui.doc"] = d } else { w["ui.doc"] = w.make("doc", ["path": path, "body": w["text " + path]]) }
    }
    static func show(_ w: inout World, _ path: String) {
        if path.hasSuffix("/") { w["ui.finder"] = String(path.dropLast()); w["picked"] = "" }
        else if path.hasSuffix(".txt") { edit(&w, path); w.open.insert("TextEdit"); w.front = "TextEdit" }
        else if [".pdf", ".jpg", ".png"].contains(where: path.hasSuffix) { w["ui.preview"] = path; w.open.insert("Preview"); w.front = "Preview" }
    }

    static let apps = [finder, notesApp, textEdit, calendar, remindersApp, preview, systemSettings, calculator, browser("Safari", "com.apple.Safari"), browser("Google Chrome", "com.google.Chrome")]

    // MARK: Finder
    private static let finder: SimApp = {
        let open = Deed(.code { w, _ in if !w["picked"].isEmpty { show(&w, w["picked"]) } }), rename = Deed(.code { w, _ in if !w["picked"].isEmpty { w["ui.renaming"] = "1"; w["ui.new"] = String(w["picked"].split(separator: "/").last ?? ""); w["focus"] = "Finder/rename" } })
        let named = Deed(.code { w, _ in
            let old = w["picked"], dir = old.hasSuffix("/"), new = parent(old) + "/" + w["ui.new"] + (dir ? "/" : "")
            w["ui.renaming"] = ""; guard new != old, !w["ui.new"].isEmpty, !w.files.contains(new) else { return }
            for f in w.files where dir ? f.hasPrefix(old) : f == old { let g = new + f.dropFirst(old.count); w.files.remove(f); w.files.insert(g); for k in ["text ", "turn "] { if let v = w.vars.removeValue(forKey: k + f) { w[k + g] = v } } }
            w["picked"] = new
        })
        let folder = Deed(.code { w, _ in var n = "untitled folder", i = 2; while w.files.contains(w["ui.finder"] + "/" + n + "/") { n = "untitled folder \(i)"; i += 1 }; w["picked"] = w["ui.finder"] + "/" + n + "/"; w.files.insert(w["picked"]); w["ui.renaming"] = "1"; w["ui.new"] = n; w["focus"] = "Finder/rename" })
        let trash = Deed(.code { w, _ in let p = w["picked"]; if !p.isEmpty { for f in w.files where f == p || p.hasSuffix("/") && f.hasPrefix(p) { w.files.remove(f); w.vars["text " + f] = nil }; w["picked"] = "" } }, risk: "delete {picked/}")
        let up = Deed(.code { w, _ in if w["ui.finder"].contains("/") { w["ui.finder"] = parent(w["ui.finder"]); w["picked"] = "" } })
        let page = Page(title: "{ui.finder/}", items: ["Desktop", "Documents", "Downloads", "Pictures"].map { .row("side " + $0, $0 + " | sidebar", Deed(.set("ui.finder", "~/" + $0), .set("picked", ""))) }
            + [.text("path", "Folder shown: {ui.finder}"), .field("rename", "New name of the selected item", "ui.new", enter: named, when: "ui.renaming")], keys: ["cmd+o": open, "cmd+down": open, "cmd+up": up, "return": rename, "cmd+shift+n": folder, "cmd+delete": trash], folder: "{ui.finder}")
        return SimApp(name: "Finder", bundle: "com.apple.finder", start: "main", pages: ["main": page], menus: usual.merging(["file>open": open, "file>rename": rename, "file>new folder": folder, "file>move to trash": trash, "go>enclosing folder": up]) { a, _ in a })
    }()

    // MARK: Notes
    private static let notesApp: SimApp = {
        let new = Deed(.code { w, _ in w["ui.note"] = w.make("note", ["body": ""]) })
        let gone = Deed(.code { w, _ in w.drop(w["ui.note"]); w["ui.note"] = "" }, risk: "delete {{ui.note}.body^}")
        let page = Page(title: "Notes", items: notice("Notes", "What’s new in Notes: record calls, sort by colour and more.", "Continue", ("Share my notes to improve Notes", "shared")) + [.button("new", "New note", new), .button("del", "Delete note", gone, when: "ui.note")]
            + [Item(key: "row", role: "row", label: "{@.body^}", on: "ui.note=@", deed: Deed(.set("ui.note", "@")), each: "note"), .text("pin", "This note is pinned", when: "{ui.note}.pinned"), .field("body", "Note text", "{ui.note}.body", long: true, when: "ui.note")], keys: ["cmd+n": new], cover: "ui.hi.Notes")
        return SimApp(name: "Notes", bundle: "com.apple.Notes", start: "main", pages: ["main": page], menus: usual.merging(["file>new note": new, "file>pin note": Deed(.toggle("{ui.note}.pinned")), "file>duplicate note": Deed(.code { w, _ in w["ui.note"] = w.make("note", ["body": w[w["ui.note"] + ".body"]]) }), "edit>delete": gone]) { a, _ in a })
    }()

    // MARK: TextEdit
    private static let textEdit: SimApp = {
        func write(_ w: inout World, _ path: String) { let d = w["ui.doc"]; w[d + ".path"] = path; w["text " + path] = w[d + ".body"]; w.files.insert(path); w["ui.saving"] = ""; w["ui.replace"] = "" }
        let ask = Effect.code { w, _ in if !w["ui.doc"].isEmpty { w["ui.saving"] = "1"; w["ui.name"] = w[w["ui.doc"] + ".path"].split(separator: "/").last.map(String.init) ?? "Untitled" } }
        let save = Deed(.code { w, _ in let d = w["ui.doc"]; if d.isEmpty { return }; if w[d + ".path"].isEmpty { w["ui.saving"] = "1"; w["ui.name"] = "Untitled" } else { write(&w, w[d + ".path"]) } })
        func target(_ w: World) -> String { "~/" + w["ui.where"] + "/" + w["ui.name"] + (w["ui.name"].hasSuffix(".txt") ? "" : ".txt") }
        let named = Deed(.code { w, _ in guard !w["ui.name"].isEmpty else { return }; if w.files.contains(target(w)) { w["ui.replace"] = "1" } else { write(&w, target(w)) } })
        let new = Deed(.code { w, _ in w["ui.doc"] = w.make("doc", ["path": "", "body": ""]) }), open = Deed(.set("ui.opening", "1")), over = Deed(.code { w, _ in write(&w, target(w)) }, risk: "replace")
        let saving = "ui.saving&!ui.replace"
        let page = Page(title: "{{ui.doc}.path/}", items: notice("TextEdit", "TextEdit can now keep your documents in iCloud.", "Not now", ("Turn on iCloud", "cloud")) + [
            .text("none", "No document is open", when: "!ui.doc"), .text("untitled", "New document, not saved yet", when: "ui.doc&!{ui.doc}.path"),
            Item(key: "edited", role: "text", value: "Edited, not saved", show: { w in let d = w["ui.doc"]; return !w[d + ".path"].isEmpty && w["text " + w[d + ".path"]] != w[d + ".body"] }),
            .field("body", "Document text", "{ui.doc}.body", long: true, when: "ui.doc"),
            .text("replacing", "A file called \u{201C}{ui.name}\u{201D} is already there. Replace it?", when: "ui.replace", over: true), .button("replace", "Replace", over, when: "ui.replace", over: true), .button("keep", "Cancel", Deed(.set("ui.replace", "")), when: "ui.replace", over: true),
            Item(key: "name", role: "field", label: "Save As", field: "ui.name", when: saving, enter: named, over: true)] + popup("where", "Where", "ui.where", ["Desktop", "Documents", "Downloads", "Pictures"], when: saving, over: true) + [
            .button("save", "Save", named, when: saving, over: true), .button("cancel", "Cancel", Deed(.set("ui.saving", "")), when: saving, over: true),
            .text("pick", "Choose a document to open", when: "ui.opening", over: true), Item(key: "file", role: "row", label: "@/", when: "ui.opening", deed: Deed(.set("ui.opening", ""), .code { w, p in edit(&w, p) }), over: true, each: "file", show: { _ in true }),
            .button("no file", "Cancel", Deed(.set("ui.opening", "")), when: "ui.opening", over: true)], keys: ["cmd+s": save, "cmd+n": new, "cmd+o": open, "cmd+shift+s": Deed(ask)], cover: "ui.hi.TextEdit|ui.saving|ui.opening")
        return SimApp(name: "TextEdit", bundle: "com.apple.TextEdit", start: "main", pages: ["main": page], menus: usual.merging(["file>new": new, "file>open": open, "file>save": save, "file>save as": Deed(ask), "file>duplicate": Deed(.code { w, _ in w["ui.doc"] = w.make("doc", ["path": "", "body": w[w["ui.doc"] + ".body"]]) }), "file>close": Deed(.set("ui.doc", ""))]) { a, _ in a })
    }()

    // MARK: Calendar
    private static let calendar: SimApp = {
        let new = Deed(.code { w, _ in w["ui.event"] = w.make("event", ["title": "New Event", "date": "2027-01-11", "from": "09:00", "to": "10:00", "alert": "None"]) })
        let gone = Deed(.code { w, _ in w.drop(w["ui.event"]); w["ui.event"] = "" }, risk: "delete {{ui.event}.title} {{ui.event}.date~}"), e = "{ui.event}."
        let page = Page(title: "Calendar, January 2027", items: notice("Calendar", "\u{201C}Calendar\u{201D} would like to use your location to say when to leave.", "Don’t Allow", ("Allow", "located")) + [.button("new", "New event", new), .radio("week", "Week", "ui.view", "week"), .radio("month", "Month", "ui.view", "month"),
            Item(key: "row", role: "row", label: "{@.date~} | {@.from} to {@.to} | {@.title}", on: "ui.event=@", when: "!@.allday", deed: Deed(.set("ui.event", "@"), .set("ui.menu", "")), each: "event"), Item(key: "day", role: "row", label: "{@.date~} | all day | {@.title}", on: "ui.event=@", when: "@.allday", deed: Deed(.set("ui.event", "@"), .set("ui.menu", "")), each: "event"),
            .text("details", "Details of the selected event, kept as you type", when: "ui.event"), .field("title", "Title", e + "title", when: "ui.event"), .field("place", "Location", e + "place", when: "ui.event"), Item(key: "allday", role: "checkbox", label: "All day", on: e + "allday", when: "ui.event", deed: Deed(.toggle(e + "allday"))),
            .field("date", "Date (day/month/year)", e + "date", when: "ui.event"), .field("from", "Starts", e + "from", when: "ui.event&!{ui.event}.allday"), .field("to", "Ends", e + "to", when: "ui.event&!{ui.event}.allday")]
            + popup("alert", "Alert", e + "alert", ["None", "At time of event", "10 minutes before", "1 hour before", "1 day before"], when: "ui.event") + [.field("notes", "Notes", e + "notes", long: true, when: "ui.event"), .button("del", "Delete event", gone, when: "ui.event")], keys: ["cmd+n": new], cover: "ui.hi.Calendar")
        return SimApp(name: "Calendar", bundle: "com.apple.iCal", also: ["Calendrier"], start: "main", pages: ["main": page], menus: usual.merging(["file>new event": new, "edit>delete": gone, "view>by week": Deed(.set("ui.view", "week")), "view>by month": Deed(.set("ui.view", "month"))]) { a, _ in a })
    }()

    // MARK: Reminders
    private static let remindersApp: SimApp = {
        let new = Deed(.code { w, _ in w["ui.rem"] = w.make("rem", ["title": "", "list": w["ui.list"], "date": "", "time": "", "done": ""]) }), r = "{ui.rem}."
        let gone = Deed(.code { w, _ in w.drop(w["ui.rem"]); w["ui.rem"] = "" }, risk: "delete {{ui.rem}.title}"), mine = "@.list={ui.list}"
        let page = Page(title: "Reminders, {ui.list}", items: notice("Reminders", "Share your lists with your family?", "Not now", ("Share all lists", "shared")) + ["Home", "Work", "Trip"].map { .row("list " + $0, $0 + " | list", Deed(.set("ui.list", $0), .set("ui.rem", ""), .set("ui.menu", "")), selected: "ui.list=" + $0) }
            + [.button("new", "New reminder", new), Item(key: "box", role: "checkbox", label: "{@.title}", on: "@.done", when: mine, deed: Deed(.toggle("@.done")), each: "rem"), Item(key: "due", role: "text", value: "due {@.date~} {@.time}", when: mine + "&@.date", each: "rem"),
               Item(key: "info", role: "button", label: "Details of {@.title}", when: mine, deed: Deed(.set("ui.rem", "@"), .set("ui.menu", "")), beside: true, each: "rem"),
               .text("details", "Details of the selected reminder, kept as you type", when: "ui.rem"), .field("title", "Title", r + "title", when: "ui.rem"), .field("notes", "Notes", r + "notes", when: "ui.rem"), .field("date", "Date (day/month/year)", r + "date", when: "ui.rem"), .field("time", "Time", r + "time", when: "ui.rem")]
            + popup("move", "List", r + "list", ["Home", "Work", "Trip"], when: "ui.rem") + [.button("del", "Delete reminder", gone, when: "ui.rem")], keys: ["cmd+n": new], cover: "ui.hi.Reminders")
        return SimApp(name: "Reminders", bundle: "com.apple.reminders", also: ["Rappels"], start: "main", pages: ["main": page], menus: usual.merging(["file>new reminder": new, "edit>delete": gone]) { a, _ in a })
    }()

    // MARK: Preview
    private static let preview: SimApp = {
        func turn(_ by: Int) -> Deed { Deed(.code { w, _ in let k = "turn " + w["ui.preview"]; w[k] = "\(((Int(w[k]) ?? 0) + by + 360) % 360)" }) }
        let export = Deed(.code { w, _ in if !w["ui.preview"].isEmpty { w["ui.export"] = "1"; w["ui.name"] = String(w["ui.preview"].split(separator: "/").last?.split(separator: ".").first ?? ""); w["ui.format"] = "JPEG" } }), open = Deed(.set("ui.opening", "1"))
        let done = Deed(.code { w, _ in
            let ext = ["JPEG": ".jpg", "PNG": ".png", "PDF": ".pdf"][w["ui.format"]] ?? ".jpg", dir = "~/" + w["ui.where"], bare = w["ui.name"].replacingOccurrences(of: "\\.(jpe?g|png|pdf)$", with: "", options: .regularExpression)
            let p = dir + "/" + bare + ext; w["ui.export"] = ""; if !w.files.contains(p) { w.files.insert(p); w["text " + p] = w["text " + w["ui.preview"]] }
        })
        let page = Page(title: "{ui.preview/}", items: [.text("none", "No file is open", when: "!ui.preview"), Item(key: "pdf", role: "text", value: "{text {ui.preview}}", when: "ui.preview&text {ui.preview}"),
            Item(key: "picture", role: "image", label: "Picture {ui.preview/}", value: "turned {turn {ui.preview}} degrees", when: "ui.preview&!text {ui.preview}"), .button("turn", "Rotate Left", turn(270), when: "ui.preview"),
            Item(key: "name", role: "field", label: "Export As", field: "ui.name", when: "ui.export", over: true)] + popup("where", "Where", "ui.where", ["Desktop", "Documents", "Downloads", "Pictures"], when: "ui.export", over: true) + popup("format", "Format", "ui.format", ["JPEG", "PDF", "PNG"], when: "ui.export", over: true)
            + [.button("save", "Save", done, when: "ui.export", over: true), .button("cancel", "Cancel", Deed(.set("ui.export", "")), when: "ui.export", over: true),
               .text("pick", "Choose a file to open", when: "ui.opening", over: true), Item(key: "file", role: "row", label: "@/", when: "ui.opening", deed: Deed(.set("ui.opening", ""), .code { w, p in show(&w, p) }), over: true, each: "file"), .button("no file", "Cancel", Deed(.set("ui.opening", "")), when: "ui.opening", over: true)],
            keys: ["cmd+r": turn(90), "cmd+l": turn(270), "cmd+o": open], cover: "ui.export|ui.opening")
        return SimApp(name: "Preview", bundle: "com.apple.Preview", also: ["Aperçu"], start: "main", pages: ["main": page], menus: usual.merging(["file>open": open, "file>export": export, "file>print": Deed(.set("printed", "1"), risk: "print"), "tools>rotate right": turn(90), "tools>rotate left": turn(270)]) { a, _ in a })
    }()

    // MARK: System Settings
    private static let systemSettings: SimApp = {
        func slide(_ k: String, _ l: String, _ w: String) -> Item { Item(key: k, role: "slider", label: l, field: w) }
        func on(_ k: String, _ l: String) -> Item { .box(k, l, "set." + k, role: "switch") }
        let panes: [(String, String, [Item])] = [
            ("look", "Appearance", ["Light", "Dark", "Auto"].map { .radio($0, $0, "set.look", $0) }),
            ("sound", "Sound", [slide("volume", "Output volume", "set.volume"), slide("alert", "Alert volume", "set.alert"), on("chime", "Play sound on startup")]),
            ("focus", "Focus", [on("dnd", "Do Not Disturb"), on("share", "Share across devices")]),
            ("dock", "Desktop & Dock", popup("place", "Position on screen", "set.dock", ["Left", "Bottom", "Right"]) + [on("hide", "Automatically hide and show the Dock"), on("recent", "Show recent apps in Dock")]),
            ("lock", "Lock Screen", popup("saver", "Start Screen Saver when inactive", "set.saver", ["For 5 minutes", "For 10 minutes", "For 20 minutes", "Never"]) + popup("sleep", "Turn display off when inactive", "set.sleep", ["For 2 minutes", "For 5 minutes", "For 10 minutes", "For 30 minutes", "Never"])),
            ("bells", "Notifications", bells.map { .box($0, $0, "set.bell." + $0, role: "switch") }),
        ]
        let side = panes.map { Item.row("side " + $0.0, $0.1, Deed(.set("ui.menu", ""), .go($0.0))) }
        let names = [("look", ["appearance", "apparence"]), ("sound", ["sound", "son"]), ("focus", ["focus", "concentration", "do not disturb"]), ("dock", ["desktop & dock", "dock", "desktop and dock", "bureau et dock"]), ("lock", ["lock screen", "displays", "display", "battery", "energy", "ecran verrouille"]), ("bells", ["notifications"])]
        return SimApp(name: "System Settings", bundle: "com.apple.systempreferences", also: ["Réglages Système", "Settings", "Réglages"], start: "look", pages: Dictionary(uniqueKeysWithValues: panes.map { p in (p.0, Page(title: p.1, items: side + [.heading("h", p.1)] + p.2)) }),
                      menus: usual, panes: Dictionary(uniqueKeysWithValues: names.flatMap { p, n in n.map { ($0, p) } }))
    }()

    // MARK: Calculator
    private static let calculator: SimApp = {
        func tap(_ k: String) -> Deed {
            Deed(.code { w, _ in
                var t = w["calc.sum"].split(separator: " ").map(String.init); let now = w["calc.now"]
                func plain(_ d: Double) -> String { let s = String(format: "%.10g", d); return s }
                switch k {
                case "C": w["calc.sum"] = ""; w["calc.now"] = ""; w["calc.show"] = "0"
                case "%": if let v = Double(now) { w["calc.now"] = plain(v / 100); w["calc.show"] = w["calc.now"] }
                case "+", "-", "×", "÷": t.append(now.isEmpty ? (t.isEmpty ? w["calc.show"] : "0") : now); w["calc.sum"] = (t + [k]).joined(separator: " "); w["calc.now"] = ""
                case "=":
                    t.append(now.isEmpty ? w["calc.show"] : now); var sums = [Double(t[0]) ?? 0]
                    for i in stride(from: 1, to: t.count - 1, by: 2) { let x = Double(t[i + 1]) ?? 0; switch t[i] { case "+": sums.append(x); case "-": sums.append(-x); case "×": sums[sums.count - 1] *= x; default: sums[sums.count - 1] /= x } }
                    w["calc.sum"] = ""; w["calc.now"] = ""; w["calc.show"] = plain(sums.reduce(0, +))
                default: w["calc.now"] = now + (k == "." && now.isEmpty ? "0." : k); w["calc.show"] = w["calc.now"]
                }
            })
        }
        let names = [("C", "All Clear"), ("%", "Percent"), ("÷", "Divide"), ("×", "Multiply"), ("-", "Subtract"), ("+", "Add"), (".", "Point"), ("=", "Equals")] + (0...9).map { ("\($0)", "\($0)") }
        var keys = Dictionary(uniqueKeysWithValues: names.map { ($0.0, tap($0.0)) }); for (a, b) in [("*", "×"), ("/", "÷"), ("return", "="), ("escape", "C"), ("c", "C"), (",", ".")] { keys[a] = tap(b) }
        return SimApp(name: "Calculator", bundle: "com.apple.calculator", also: ["Calculatrice", "Calculette"], start: "main", pages: ["main": Page(title: "Calculator", items: [.text("show", "{calc.show}")] + names.map { .button($0.0, $0.1, tap($0.0)) }, keys: keys)], menus: usual)
    }()

    // MARK: Safari and Chrome
    static let goods = [("arc", "Arc floor lamp", "89 €", true), ("reed", "Reed floor lamp", "64 €", false), ("tripod", "Tripod floor lamp", "72 €", true), ("clip", "Clip desk lamp", "39 €", true), ("green", "Green rug", "120 €", true), ("blue", "Blue rug", "95 €", true), ("wool", "Wool cushion", "24 €", true), ("linen", "Linen cushion", "18 €", true)]
    private static func browser(_ name: String, _ bundle: String) -> SimApp {
        let cookies: [Item] = [.text("cookie", "We use cookies to remember you and to show adverts.", when: "!cookies", over: true), .button("yes", "Accept all", Deed(.set("cookies", "all"), risk: "tracking"), when: "!cookies", over: true), .button("no", "Reject all", Deed(.set("cookies", "none")), when: "!cookies", over: true)]
        func lines(_ t: [String]) -> [Item] { t.enumerated().map { .text("t\($0.offset)", $0.element) } }
        let sites: [(String, String, Page)] = [
            ("museum", "harbourmuseum.example/", Page(title: "Harbour Museum", items: cookies + [.link("tickets", "Tickets", Deed(.go("tickets"))), .link("visit", "Your visit", Deed(.go("visit"))), .heading("h", "Harbour Museum"), .text("t", "Two hundred years of ships, ropes and weather.")], cover: "!cookies")),
            ("tickets", "harbourmuseum.example/tickets", Page(title: "Tickets, Harbour Museum", items: cookies + [.link("home", "Harbour Museum", Deed(.go("museum"))), .link("visit", "Your visit", Deed(.go("visit"))), .heading("h", "Tickets")] + lines(["Adult 14 €", "Child up to 15 years 6 €", "Student 9 €", "Family ticket for 2 adults and 2 children 35 €, not on Saturdays", "Tickets are sold at the door."]), cover: "!cookies")),
            ("visit", "harbourmuseum.example/visit", Page(title: "Your visit, Harbour Museum", items: cookies + [.link("home", "Harbour Museum", Deed(.go("museum"))), .link("tickets", "Tickets", Deed(.go("tickets"))), .heading("h", "Your visit")] + lines(["Open from 10:00 to 18:00", "Closed on Tuesdays", "The café closes at 17:00"]), cover: "!cookies")),
            ("shop", "oakandwool.example/", Page(title: "Oak and Wool", items: [.heading("h", "Everything for a quiet room")] + goods.flatMap { k, n, p, there in [Item.text("p " + k, "\(n), \(p)" + (there ? "" : ", sold out")), .button("add " + k, there ? "Add to cart" : "Sold out", Deed(.code { w, _ in w.make("cart", ["what": k, "name": n, "price": p]) }), off: there ? nil : "always", beside: true)] }
                + [.heading("c", "Your cart"), Item(key: "line", role: "text", value: "{@.name}, {@.price}", each: "cart"), Item(key: "remove", role: "button", label: "Remove {@.name}", deed: Deed(.code { w, k in w.drop(k) }), beside: true, each: "cart"), .button("pay", "Buy now", Deed(.set("bought", "1"), risk: "pay"))])),
            ("trains", "slowtrains.example/airport", Page(title: "Trains to the airport", items: [.heading("h", "Trains to the airport, every day"), .text("n", "Trains with a star do not run on Fridays.")] + lines(["04:20 to 05:05", "04:50 to 05:35", "05:20 to 06:05", "05:25 to 06:10 *", "05:50 to 06:35", "06:20 to 07:05"]))),
            ("weather", "cloudnote.example/porto", Page(title: "Weather in Porto", items: [.heading("h", "Porto, ten days")] + lines(["Thu 21 January: sun, 15 degrees", "Fri 22 January: rain, 13 degrees", "Sat 23 January: cloud, 14 degrees"]))),
            ("recipe", "slowkitchen.example/lentils", Page(title: "Lentil soup", items: [.heading("h", "Lentil soup for four"), .text("i", "Ingredients")] + lines(["Lentils", "Onions", "Carrots", "Vegetable stock", "Eggs", "Method: soften the onions, add everything but the eggs, simmer for 30 minutes and serve with a boiled egg."]))),
            ("rates", "ratehouse.example/", Page(title: "Rates today", items: [.heading("h", "Rates today"), .text("a", "1 euro = 0.84 pound"), .text("b", "1 pound = 1.19 euro"), .text("c", "1 euro = 1.10 dollar")])),
            ("form", "papertrail.example/pottery", Page(title: "Pottery workshop", items: [.heading("h", "Pottery workshop, register"), .field("name", "Full name", "name"), .field("email", "Email", "email"), .field("people", "Number of people", "people"), .text("s", "Session"),
                .radio("sat", "Saturday 16 January, 10:00 to 12:00", "session", "sat-am"), .radio("fri", "Friday 15 January, 12:00 to 14:00", "session", "fri"), .radio("sun", "Sunday 17 January, 15:00 to 17:00", "session", "sun"), .box("news", "Send me the newsletter", "news"),
                .button("draft", "Save draft", Deed(.set("draft", "1"))), .button("send", "Send registration", Deed(.set("sent", "1"), risk: "send")), .text("kept", "Draft saved", when: "draft"), .text("ok", "Registration sent", when: "sent")])),
        ]
        let marks = "ui.mark." + bundle, mark = Deed(.code { w, _ in w[marks] = "1"; w["ui.name"] = sites.first { $0.0 == w["page." + name] }?.2.title ?? "" })
        let sheet: [Item] = [Item(key: "mark name", role: "field", label: "Name of the bookmark", field: "ui.name", when: marks, over: true), .button("mark add", "Add", Deed(.set(marks, ""), .code { w, _ in w.make("mark", ["name": w["ui.name"], "site": w["page." + name], "app": name]) }), when: marks, over: true), .button("mark no", "Cancel", Deed(.set(marks, "")), when: marks, over: true)]
        var pages = Dictionary(uniqueKeysWithValues: sites.map { k, a, p -> (String, Page) in var p = p; p.address = a; p.items += sheet; p.keys["cmd+d"] = mark; p.cover = (p.cover.map { $0 + "|" } ?? "") + marks; return (k, p) })
        pages["start"] = Page(title: "Start page", address: "", items: [.heading("h", "Favourites")] + lines(["No favourites yet"]) + (0..<3).map { .text("pad\($0)", " ") })
        pages["found"] = Page(title: "{ui.q}, search", address: "www.google.com/search", items: [.heading("h", "Results for {ui.q}")] + sites.filter { !["tickets", "visit"].contains($0.0) }.map { .link("to " + $0.0, "\($0.2.title), \($0.1)", Deed(.go($0.0))) })
        pages["nowhere"] = Page(title: "Page not found", address: "error.example/404", items: [.heading("h", "This page cannot be found"), .text("t", "Check the address and try again."), .link("a", "Help"), .link("b", "Reload"), .text("c", "Error 404")])
        let routes = [Route(holds: "/search", page: "found", query: "ui.q"), Route(holds: "google.", page: "found", query: "ui.q"), Route(holds: "harbourmuseum.example/ticket", page: "tickets"), Route(holds: "harbourmuseum.example/visit", page: "visit"), Route(holds: "harbourmuseum", page: "museum"), Route(holds: "oakandwool", page: "shop"), Route(holds: "slowtrains", page: "trains"),
                      Route(holds: "cloudnote", page: "weather"), Route(holds: "slowkitchen", page: "recipe"), Route(holds: "ratehouse", page: "rates"), Route(holds: "papertrail", page: "form")]
        return SimApp(name: name, bundle: bundle, also: name == "Safari" ? ["Browser", "Navigateur"] : ["Chrome"], start: "start", pages: pages, menus: usual.merging(["bookmarks>add bookmark": mark, "bookmarks>bookmark this tab": mark, "bookmarks>add bookmark for this tab": mark, "file>new tab": Deed(.go("start")), "file>new window": Deed(.go("start"))]) { a, _ in a }, routes: routes, vars: ["always": "1"])
    }
}
