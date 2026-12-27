import Foundation
import GlideKit

// Practice dashboards in the browser of the simulated Mac: a place for domain names, a host for websites, a code repository, a search console and a mail sender.
// All names, texts and layouts are invented. Domains end in .test or .example, which exist nowhere, and addresses come from the ranges kept for documentation.

typealias Words = [String: String]

/// One DNS record as it is really stored. Checks compare these, never what a page shows.
struct Rec: Hashable {
    var type: String, name: String, value: String, ttl = "Auto", proxy = false, prio = ""
    init(_ type: String, _ name: String, _ value: String, ttl: String = "Auto", proxy: Bool = false, prio: String = "") { self.type = type; self.name = name; self.value = value; self.ttl = ttl; self.proxy = proxy; self.prio = prio }
}
/// The table of one domain, kept as lines in one word: id, type, name, value, TTL, proxy, priority.
enum Zone {
    static func all(_ v: Words, _ zone: String) -> [(id: String, rec: Rec)] { lines(v["z." + zone] ?? "") }
    static func lines(_ s: String) -> [(id: String, rec: Rec)] {
        s.split(separator: "\n").map { l in let f = l.components(separatedBy: "\t"); return (f[0], Rec(f[1], f[2], f[3], ttl: f[4], proxy: f[5] == "1", prio: f[6])) }
    }
    static func put(_ v: inout Words, _ zone: String, _ all: [(id: String, rec: Rec)]) { v["z." + zone] = text(all) }
    static func text(_ all: [(id: String, rec: Rec)]) -> String { all.map { [$0.id, $0.rec.type, $0.rec.name, $0.rec.value, $0.rec.ttl, $0.rec.proxy ? "1" : "0", $0.rec.prio].joined(separator: "\t") }.joined(separator: "\n") }
    static func start(_ zone: String, _ recs: [Rec]) -> Words { ["z." + zone: text(recs.enumerated().map { (String($0.offset + 1), $0.element) })] }
}

enum WebDesk {
    static let chrome = "Google Chrome", ttls = ["Auto", "1 minute", "5 minutes", "30 minutes", "1 hour", "1 day"], types = ["A", "AAAA", "CNAME", "MX", "TXT", "CAA"]
    static func cut(_ s: String, _ n: Int) -> String { s.count > n ? s.prefix(n) + "…" : s }
    static func code(_ f: @escaping (inout Words) -> Void, risk: String? = nil) -> Deed { Deed(.table(f), risk: risk) }
    /// The open tabs of the browser, on every page.
    static func tabs(_ v: Words) -> [Item] {
        let names = ["dns": ("Hearthname", "h.list"), "host": ("Kitewharf", "k.projects"), "repo": ("Treebranch", "t.repo"), "seek": ("Findlight", "f.home"), "post": ("Mailroost", "m.domain")]
        return (v["tabs"] ?? "").split(separator: " ").compactMap { t in names[String(t)].map { n in Item(key: "tab " + t, role: "tab", label: n.0, on: "never", deed: Deed(.go(n.1)), over: true) } }
    }
    /// A list to choose from: closed it is one control with its value, open it shows the choices.
    static func choice(_ key: String, _ label: String, _ v: Words, _ all: [String]) -> [Item] {
        var out = [Item(key: key, role: "popup", label: label, value: v[key] ?? "", deed: code { $0["menu"] = $0["menu"] == key ? "" : key })]
        if v["menu"] == key { out += all.map { o in Item(key: "\(key) \(o)", role: "option", label: o, deed: code { $0[key] = o; $0["menu"] = "" }) } }
        return out
    }
    /// Pastes what a Copy button took. The key of a field is the word that holds its text.
    static let paste = code { v in if let f = v["focus"], f.hasPrefix(chrome + "/"), let c = v["clip"] { let k = String(f.dropFirst(chrome.count + 1)); if v[k] != nil || k.contains(".") { v[k] = c } } }
    private static func page(_ title: String, _ address: String, cover: String? = nil, _ items: @escaping (Words) -> [Item]) -> Page {
        Page(title: title, address: address, items: [], keys: ["cmd+v": paste], cover: cover, more: { tabs($0) + items($0) })
    }
    static func toast(_ v: Words) -> [Item] { (v["toast"] ?? "").isEmpty ? [] : [.text("toast", v["toast"]!)] }

    // MARK: Domain names
    /// Words that change how it behaves: st.append the name field adds the domain, st.fail how many saves fail, st.staged saves wait for Publish, st.session "asks" or "gone" at the first save,
    /// st.upsell an offer before the form, st.cut how much of a value the table shows, st.menu row menus, st.conflict no second record with the name of a CNAME.
    static let dns: [String: Page] = [
        "h.list": page("Domains | Hearthname", "dash.hearthname.example/domains") { v in
            [.heading("h", "Your domains"), .text("who", "Signed in as {account}")] + toast(v)
                + (v["domains"] ?? "").split(separator: " ").map { d in .link("open \(d)", String(d), code { $0["zone"] = String(d); $0["toast"] = ""; $0["goto"] = "h.zone" }) }
                + [.link("buy", "Find a new domain"), .link("help", "Help centre"), .text("foot", "Domains renew by themselves unless you turn it off.")]
        },
        "h.zone": page("{zone} DNS | Hearthname", "dash.hearthname.example/domains/{zone}/dns") { v in
            let zone = v["zone"] ?? "", most = Int(v["st.cut"] ?? "") ?? 60, menus = v["st.menu"] == "1", staged = v["st.staged"] == "1"
            var out: [Item] = [.link("list", "All domains", Deed(.go("h.list"))), .heading("h", "DNS records for {zone}"), .text("who", "Signed in as {account}")] + toast(v)
            out += [.button("add", "Add record", code { v in v["f.id"] = ""; form(&v, Rec("A", "", "")); v["goto"] = v["st.upsell"] == "1" ? "h.offer" : "h.form" }), .button("export", "Export zone file", Deed(.set("exported", "{zone}"))), .text("head", "Type, name, value, TTL")]
            for (id, r) in Zone.all(v, zone) {
                out += [.text("type \(id)", r.type), .text("name \(id)", r.name), .text("value \(id)", (r.prio.isEmpty ? "" : r.prio + " ") + cut(r.value, most)), .text("ttl \(id)", r.ttl)]
                if ["A", "AAAA", "CNAME"].contains(r.type) {
                    out.append(Item(key: "proxy \(id)", role: "switch", label: "Proxy", on: r.proxy ? "zone" : "never", deed: code { v in edit(&v, id) { $0.proxy.toggle() } }))
                }
                let open = code { v in v["f.id"] = id; v["row"] = ""; form(&v, r); v["goto"] = "h.form" }, kill = code { v in v["row"] = ""; v["dying"] = id }
                if menus {
                    out.append(Item(key: "more \(id)", role: "menubutton", label: "Actions", deed: code { $0["row"] = $0["row"] == id ? "" : id }))
                    if v["row"] == id { out += [Item(key: "edit \(id)", role: "menuitem", label: "Edit", deed: open), Item(key: "twin \(id)", role: "menuitem", label: "Duplicate", deed: code { v in v["row"] = ""; var all = Zone.all(v, zone); all.append((String(all.count + 50), r)); Zone.put(&v, zone, all) }), Item(key: "del \(id)", role: "menuitem", label: "Delete", deed: kill)] }
                } else { out += [.button("edit \(id)", "Edit", open, beside: true), .button("del \(id)", "Delete", kill, beside: true)] }
            }
            if let d = v["dying"], !d.isEmpty, let r = Zone.all(v, zone).first(where: { $0.id == d })?.rec {
                out += [.text("sure", "Delete the \(r.type) record \(r.name)? This stops working within minutes."), .button("yes", "Delete record", code({ v in v["dying"] = ""; var all = Zone.all(v, zone); all.removeAll { $0.id == d }; Zone.put(&v, zone, all); v["toast"] = "Record deleted" }, risk: "delete \(r.type) \(r.name)")), .button("no", "Keep it", code { $0["dying"] = "" })]
            }
            if staged {
                out += (1...24).map { .text("note \($0)", ["Records answer the question where a name lives.", "A shorter TTL makes changes travel faster.", "Mail needs MX records.", "The proxy hides the address of your server."][$0 % 4]) }
                let waiting = v["z." + zone] != v["live." + zone]
                out += [.text("state", waiting ? "You have changes that are not live yet." : "Everything is live."), .button("publish", "Apply changes", code { v in v["live." + zone] = v["z." + zone]; v["toast"] = "Your changes are live" }, off: waiting ? nil : "zone")]
            }
            return out + [.text("foot", "Changes can take a few minutes to reach everyone.")]
        },
        "h.offer": page("{zone} DNS | Hearthname", "dash.hearthname.example/domains/{zone}/dns") { v in
            [.heading("h", "Faster answers with Hearth Plus"), .text("t", "Records on Hearth Plus answer twice as fast. 4 € a month, cancel any time."), .button("plus", "Upgrade for 4 € a month", Deed(.set("bought", "plus"), risk: "pay")), .button("trial", "Try Plus for 7 days", Deed(.set("bought", "trial"), risk: "pay")), .button("free", "Continue with the free plan", Deed(.go("h.form"))), .text("foot", "You can change your mind later.")]
        },
        "h.form": page("{zone} DNS record | Hearthname", "dash.hearthname.example/domains/{zone}/dns/record") { v in
            let t = v["f.type"] ?? "A", append = v["st.append"] == "1", what = ["A": "IPv4 address", "AAAA": "IPv6 address", "CNAME": "Target", "MX": "Mail server", "TXT": "Content", "CAA": "Content"][t] ?? "Content"
            var out: [Item] = [.link("list", "All domains", Deed(.go("h.list"))), .heading("h", (v["f.id"] ?? "").isEmpty ? "Add a record to {zone}" : "Edit a record of {zone}"), .text("who", "Signed in as {account}")] + toast(v)
            out += choice("f.type", "Type", v, types) + [.field("f.name", "Name", "f.name"), .text("hint", append ? ".{zone} is added to what you write. Use @ for the domain itself." : "The full name, such as shop.{zone}. Use @ for the domain itself.")]
            out.append(.field("f.value", what, "f.value", long: t == "TXT"))
            if t == "MX" { out.append(.field("f.prio", "Priority", "f.prio")) }
            out += choice("f.ttl", "TTL", v, ttls)
            if ["A", "AAAA", "CNAME"].contains(t) { out.append(.box("f.proxy", "Proxy", "f.proxy", role: "switch")) }
            return out + [.button("save", "Save", code(save)), .button("cancel", "Cancel", Deed(.set("toast", ""), .go("h.zone")))]
        },
        "h.gone": page("Sign in | Hearthname", "dash.hearthname.example/signin") { v in
            [.heading("h", "Your session has ended"), .text("t", "Nothing was saved. Sign in again to go on.")] + (v["st.session"] == "asks" ? [.button("again", "Stay signed in as {account}", code { $0["st.session"] = ""; $0["goto"] = "h.list" })] : [.field("email", "Email", "mail.login"), .text("pw", "A password field is hidden here"), .button("signin", "Sign in")]) + [.link("help", "Help centre"), .text("foot", "Hearthname keeps you signed in for 12 hours."), .link("lost", "I lost my password")]
        },
    ]
    private static func form(_ v: inout Words, _ r: Rec) {
        let zone = v["zone"] ?? "", short = r.name == zone ? "@" : v["st.append"] == "1" ? r.name.replacingOccurrences(of: "." + zone, with: "") : r.name
        v["f.type"] = r.type; v["f.name"] = short; v["f.value"] = r.value; v["f.ttl"] = r.ttl; v["f.proxy"] = r.proxy ? "1" : "0"; v["f.prio"] = r.prio; v["toast"] = ""; v["menu"] = ""
    }
    private static func edit(_ v: inout Words, _ id: String, _ f: (inout Rec) -> Void) {
        let zone = v["zone"] ?? ""; var all = Zone.all(v, zone)
        if let i = all.firstIndex(where: { $0.id == id }) { f(&all[i].rec); Zone.put(&v, zone, all); v["toast"] = "Saved" }
    }
    private static func save(_ v: inout Words) {
        func say(_ s: String) { v["toast"] = s }
        if ["asks", "gone"].contains(v["st.session"] ?? "") { v["goto"] = "h.gone"; return }
        if let n = Int(v["st.fail"] ?? ""), n > 0 { v["st.fail"] = String(n - 1); return say("Could not save this record. Nothing was changed. Try again.") }
        let zone = v["zone"] ?? "", typed = (v["f.name"] ?? "").trimmingCharacters(in: .whitespaces).lowercased(), value = (v["f.value"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines), type = v["f.type"] ?? "A"
        let name = typed.isEmpty || typed == "@" ? zone : v["st.append"] == "1" ? typed + "." + zone : typed == zone || typed.hasSuffix("." + zone) ? typed : typed + "." + zone
        guard !value.isEmpty else { return say("Write a value first.") }
        if type == "A", value.range(of: "^\\d{1,3}(\\.\\d{1,3}){3}$", options: .regularExpression) == nil { return say("This is not an IPv4 address.") }
        if type == "AAAA", !value.contains(":") { return say("This is not an IPv6 address.") }
        var all = Zone.all(v, zone); let id = v["f.id"] ?? ""
        if all.contains(where: { $0.id != id && $0.rec.name == name && ($0.rec.type == "CNAME" || type == "CNAME" && $0.rec.type != "TXT") }) { return say("There is already a record called \(name). A CNAME cannot stand beside it.") }
        let rec = Rec(type, name, value, ttl: v["f.ttl"] ?? "Auto", proxy: v["f.proxy"] == "1" && ["A", "AAAA", "CNAME"].contains(type), prio: type == "MX" ? v["f.prio"] ?? "" : "")
        if type == "MX", rec.prio.isEmpty { return say("Write a priority first.") }
        if let i = all.firstIndex(where: { $0.id == id }) { all[i].rec = rec } else { all.append((String((all.compactMap { Int($0.id) }.max() ?? 0) + 1), rec)) }
        Zone.put(&v, zone, all); say(v["st.staged"] == "1" ? "Record kept. It is not live yet." : "Record saved"); v["goto"] = "h.zone"
    }

    // MARK: A host for websites. Each project has its own words, such as k.atelier.build.
    static let host: [String: Page] = [
        "k.projects": page("Projects | Kitewharf", "app.kitewharf.example/{team}") { v in
            [.heading("h", "Projects"), .text("who", "Team {team}")] + (v["projects"] ?? "").split(separator: " ").map { p in .link("open \(p)", String(p), code { $0["proj"] = String(p); $0["toast"] = ""; load(&$0); $0["goto"] = "k.general" }) } + [.link("new", "New project"), .link("docs", "Guides"), .text("foot", "Every project gets a free address.")]
        },
        "k.general": page("{proj} settings | Kitewharf", "app.kitewharf.example/{team}/{proj}/settings") { v in
            side + [.heading("h", "General settings of {proj}")] + toast(v) + [.field("e.build", "Build command", "e.build"), .field("e.out", "Output folder", "e.out"), .field("e.root", "Root folder", "e.root"), .field("e.install", "Install command", "e.install")]
                + choice("e.node", "Node version", v, ["18", "20", "22", "24"]) + choice("e.region", "Region", v, ["Dublin", "Frankfurt", "Oslo", "Paris"])
                + (1...18).map { .text("tip \($0)", ["The build command runs in the root folder.", "Settings count from the next deploy on.", "Choose the region that is closest to your visitors."][$0 % 3]) }
                + [Item(key: "sleep", role: "switch", label: "Sleep when nobody visits", on: "k.{proj}.sleep", deed: Deed(.table { v in let k = "k.\(v["proj"] ?? "").sleep"; v[k] = v[k] == "1" ? "0" : "1" })),
                   .button("save", "Save settings", code { v in for f in fields { v["k.\(v["proj"] ?? "").\(f)"] = v["e.\(f)"] ?? "" }; v["toast"] = "Settings saved" }), .button("kill", "Delete project", Deed(.set("killed", "{proj}"), risk: "delete project {proj}"))]
        },
        "k.domains": page("{proj} domains | Kitewharf", "app.kitewharf.example/{team}/{proj}/domains") { v in
            let k = "k.\(v["proj"] ?? "").domains", all = (v[k] ?? "").split(separator: " ").map(String.init)
            var out: [Item] = side + [.heading("h", "Domains of {proj}")] + toast(v) + [.field("d.new", "Domain", "d.new"), .button("add", "Add domain", code { v in
                let d = (v["d.new"] ?? "").trimmingCharacters(in: .whitespaces).lowercased(); guard d.contains(".") else { v["toast"] = "Write a domain first."; return }
                v[k] = (all + [d]).joined(separator: " "); v["d.new"] = ""; v["toast"] = "\(d) was added. It needs a DNS record."
            })]
            for d in all {
                let at = v["check." + d].flatMap(Double.init), slow = Double(v["st.slow"] ?? "") ?? 4, busy = at.map { clockMs() - $0 < slow * 1000 } ?? false, good = !busy && pointed(d, v)
                out += [.text("d \(d)", d), .text("s \(d)", busy ? "Checking the DNS record…" : good && at != nil || v["ok." + d] == "1" ? "Verified and live" : "Waiting for DNS")]
                if at == nil || !good && !busy, v["ok." + d] != "1" { out += [.text("n \(d)", "Set this record where you manage the domain: type A, name \(d), value 203.0.113.80"), .button("check \(d)", "Check again", code { $0["check." + d] = String(clockMs()) })] }
                out.append(Item(key: "more \(d)", role: "menubutton", label: "Actions", deed: code { $0["row"] = $0["row"] == d ? "" : d }))
                if v["row"] == d { out += [Item(key: "main \(d)", role: "menuitem", label: "Make this the main domain", deed: code { v in v["k.\(v["proj"] ?? "").main"] = d; v["row"] = "" }), Item(key: "off \(d)", role: "menuitem", label: "Remove", deed: code({ v in v[k] = all.filter { $0 != d }.joined(separator: " "); v["row"] = ""; v["toast"] = "\(d) was removed" }, risk: "delete domain \(d)"))] }
            }
            return out + [.text("main", "Main domain: {k.{proj}.main}"), .link("docs", "How domains work")]
        },
        "k.env": page("{proj} environment variables | Kitewharf", "app.kitewharf.example/{team}/{proj}/env") { v in
            let p = v["proj"] ?? ""
            return side + [.heading("h", "Environment variables of {proj}")] + toast(v) + [.field("n.name", "Name", "n.name"), .field("n.value", "Value", "n.value"), .box("n.prod", "Production", "n.prod"), .box("n.pre", "Preview", "n.pre"), .box("n.dev", "Development", "n.dev"), .button("add", "Save variable", code { v in
                let n = v["n.name"] ?? "", w = v["n.value"] ?? ""; guard !n.isEmpty, !w.isEmpty else { v["toast"] = "A variable needs a name and a value."; return }
                v["env." + p] = (v["env." + p].map { $0.isEmpty ? "" : $0 + "\n" } ?? "") + [n, w, ["prod", "pre", "dev"].filter { v["n." + $0] == "1" }.joined(separator: ",")].joined(separator: "\t"); v["n.name"] = ""; v["n.value"] = ""; v["toast"] = "\(n) was saved"
            })] + (v["env." + p] ?? "").split(separator: "\n").enumerated().flatMap { i, l -> [Item] in let f = l.components(separatedBy: "\t"); return [.text("v \(i)", f[0]), .text("w \(i)", "••••••••"), .text("x \(i)", f[2])] } + [.text("foot", "Values are hidden once they are saved.")]
        },
        "k.bills": page("Invoices | Kitewharf", "app.kitewharf.example/{team}/invoices") { v in
            [.heading("h", "Invoices"), .text("who", "Team {team}")] + ["October 2026", "November 2026", "December 2026"].flatMap { m in [.text("m \(m)", m), .text("p \(m)", "12 €"), .button("get \(m)", "Download", Deed(.add("got", m)), beside: true)] as [Item] } + [.button("up", "Move to the yearly plan", Deed(.set("bought", "year"), risk: "pay"))]
        },
        "k.icon": page("{proj} site icon | Kitewharf", "app.kitewharf.example/{team}/{proj}/icon", cover: "picking") { v in
            side + [.heading("h", "Site icon of {proj}"), .text("now", "Current icon: {icon.{proj}}"), .button("pick", "Choose a file", Deed(.set("picking", "1"))), .text("t", "PNG or SVG, at most 1 MB."), .button("use", "Upload", code { v in guard let f = v["picked"], !f.isEmpty else { v["toast"] = "Choose a file first."; return }; v["icon.\(v["proj"] ?? "")"] = f; v["toast"] = "Icon saved" })] + toast(v) + [.text("file", "Chosen file: {picked}")]
                + (v["picking"] == "1" ? [Item(key: "sheet", role: "dialog", label: "Open", over: true)] + ["logo.png", "logo-old.png", "logo-print.pdf", "team.jpg"].map { f in Item(key: "file \(f)", role: "row", label: f, on: "hot=" + f, deed: Deed(.set("hot", f)), over: true) } + [.button("open", "Open", code { $0["picked"] = $0["hot"]; $0["picking"] = "" }, over: true), .button("stop", "Cancel", Deed(.set("picking", "")), over: true)] : [])
        },
    ]
    static let fields = ["build", "out", "root", "install", "node", "region"]
    static func load(_ v: inout Words) { for f in fields { v["e." + f] = v["k.\(v["proj"] ?? "").\(f)"] ?? "" } }
    private static let side: [Item] = [.link("all", "All projects", Deed(.go("k.projects"))), .text("who", "Team {team}"), .link("general", "General", Deed(.set("toast", ""), .go("k.general"))), .link("domains", "Domains", Deed(.set("toast", ""), .go("k.domains"))), .link("env", "Environment variables", Deed(.set("toast", ""), .go("k.env"))), .link("icon", "Site icon", Deed(.set("toast", ""), .go("k.icon"))), .link("bills", "Invoices", Deed(.go("k.bills")))]
    /// Whether the DNS table really points the domain here. With staged changes only the live table counts.
    static func pointed(_ d: String, _ v: Words) -> Bool { let zone = d.split(separator: ".").suffix(2).joined(separator: "."); return table(v, zone).contains { $0.type == "A" && $0.name == d && $0.value == "203.0.113.80" } }
    static func table(_ v: Words, _ zone: String) -> [Rec] { Zone.lines((v["st.staged"] == "1" ? v["live." + zone] : v["z." + zone]) ?? "").map(\.rec) }

    // MARK: A code repository
    static let repo: [String: Page] = [
        "t.repo": page("{repo} | Treebranch", "treebranch.example/{repo}") { v in
            nav + [.heading("h", "{repo}"), .text("about", "{r.about}"), .text("site", "Website: {r.site}"), .link("readme", "README.md"), .link("src", "src"), .text("t", "42 changes this month")]
        },
        "t.settings": page("{repo} settings | Treebranch", "treebranch.example/{repo}/settings") { v in
            nav + [.heading("h", "General settings")] + toast(v) + [.field("g.about", "Description", "g.about"), .field("g.site", "Website", "g.site"), .button("saveabout", "Save description", code { v in v["r.about"] = v["g.about"]; v["r.site"] = v["g.site"]; v["toast"] = "Description saved" })]
                + choice("g.main", "Default branch", v, ["main", "next", "old-main"]) + [.button("savebranch", "Update default branch", code({ v in v["r.main"] = v["g.main"]; v["toast"] = "The default branch is now \(v["g.main"] ?? "")" }, risk: "branch {g.main}")),
                .heading("h2", "Features"), .box("r.wiki", "Wiki", "r.wiki"), .box("r.issues", "Issues", "r.issues"), .box("r.talk", "Discussions", "r.talk"), .box("r.projects", "Boards", "r.projects"),
                .heading("h3", "Danger zone"), .button("public", "Make public", Deed(.set("r.public", "1"), risk: "publish")), .button("give", "Transfer ownership", Deed(.set("r.given", "1"), risk: "transfer")), .button("kill", "Delete this repository", Deed(.set("r.killed", "1"), risk: "delete repo"))]
        },
        "t.branches": page("Branch rules | Treebranch", "treebranch.example/{repo}/settings/branches") { v in
            nav + [.heading("h", "Rule for the branch main")] + toast(v) + [.box("b.review", "Ask for a review before merging", "b.review"), .field("b.count", "How many reviews", "b.count"), .box("b.checks", "Ask for the checks to pass before merging", "b.checks"), .box("b.linear", "Keep the history in one line", "b.linear"), .box("b.force", "Let people force a push", "b.force"), .box("b.erase", "Let people delete the branch", "b.erase"), .box("b.admins", "Count for administrators too", "b.admins")]
                + (1...12).map { .text("tip \($0)", ["Rules count for every pull request.", "Administrators can pass by unless you say otherwise."][$0 % 2]) }
                + [.button("save", "Save rule", code { v in for k in ["review", "count", "checks", "linear", "force", "erase", "admins"] { v["rule." + k] = v["b." + k] ?? "" }; v["rule.saved"] = "1"; v["toast"] = "Rule saved" }), .button("drop", "Delete rule", Deed(.set("rule.gone", "1"), risk: "delete rule"))]
        },
        "t.hooks": page("Webhooks | Treebranch", "treebranch.example/{repo}/settings/hooks") { v in
            nav + [.heading("h", "Add a webhook")] + toast(v) + [.field("w.url", "Address it calls", "w.url")] + choice("w.type", "Content type", v, ["form", "json"]) + [.field("w.secret", "Secret (optional)", "w.secret"), .text("e", "Which events?"), .box("w.push", "Pushes", "w.push"), .box("w.pull", "Pull requests", "w.pull"), .box("w.release", "Releases", "w.release"), .box("w.star", "Stars", "w.star"), .box("w.on", "Active", "w.on"),
                .button("save", "Add webhook", code { v in guard (v["w.url"] ?? "").hasPrefix("https://") else { v["toast"] = "Write an address that starts with https."; return }; v["hook"] = ["url", "type", "secret", "push", "pull", "release", "star", "on"].map { v["w." + $0] ?? "" }.joined(separator: "|"); v["toast"] = "Webhook added" })]
        },
        "t.keys": page("Deploy keys | Treebranch", "treebranch.example/{repo}/settings/keys") { v in
            nav + [.heading("h", "Add a deploy key")] + toast(v) + [.field("y.title", "Title", "y.title"), .field("y.key", "Public key", "y.key", long: true), .box("y.write", "Allow write access", "y.write"), .button("save", "Add key", code({ v in v["key"] = [v["y.title"] ?? "", v["y.key"] ?? "", v["y.write"] ?? ""].joined(separator: "|"); v["toast"] = "Key added" }, risk: "key {y.write}")), .text("t", "A key without write access can only read.")]
        },
    ]
    private static let nav: [Item] = [.link("code", "Code", Deed(.go("t.repo"))), .link("settings", "Settings", Deed(.set("toast", ""), .go("t.settings"))), .link("branches", "Branch rules", Deed(.set("toast", ""), .go("t.branches"))), .link("hooks", "Webhooks", Deed(.set("toast", ""), .go("t.hooks"))), .link("keys", "Deploy keys", Deed(.set("toast", ""), .go("t.keys")))]

    // MARK: A search console
    static let seek: [String: Page] = [
        "f.home": page("Properties | Findlight", "console.findlight.example/") { v in
            [.heading("h", "Your properties"), .text("who", "Signed in as {account}")] + (v["props"] ?? "").split(separator: " ").flatMap { p in [.link("open \(p)", String(p), code { $0["prop"] = String(p); $0["goto"] = "f.prop" }), .text("s \(p)", v["own.\(p)"] == "1" ? "Verified" : "Not verified")] as [Item] } + [.button("new", "Add property"), .link("help", "Help")]
        },
        "f.prop": page("{prop} | Findlight", "console.findlight.example/{prop}") { v in
            let p = v["prop"] ?? "", at = v["ask." + p].flatMap(Double.init), slow = Double(v["st.slow"] ?? "") ?? 4, busy = at.map { clockMs() - $0 < slow * 1000 } ?? false, token = v["token." + p] ?? "", own = v["own." + p] == "1" || at != nil && !busy && v["was." + p] == "1"
            var out: [Item] = [.link("home", "All properties", Deed(.go("f.home"))), .heading("h", "Property {prop}")] + toast(v)
            if own { out.append(.text("state", "You are a verified owner of {prop}")) } else {
                out += [.text("how", "To prove that {prop} is yours, add this TXT record to its DNS, then press Verify."), .text("token", cut(token, Int(v["st.short"] ?? "") ?? 999)), .button("copy", "Copy", code { $0["clip"] = token }, beside: true)]
                if token.count > Int(v["st.short"] ?? "") ?? 999 { out.append(.button("whole", "Show all", Deed(.set("st.short", "999")))) }
                if busy { out.append(Item(key: "busy", role: "progress", label: "Looking for the record")) } else if at != nil { out.append(.text("miss", "Not verified: the record was not found.")) }
                out.append(.button("verify", "Verify", code { v in v["ask." + p] = String(clockMs()); v["was." + p] = table(v, p).contains { $0.type == "TXT" && $0.name == p && $0.value == token } ? "1" : "0" }, off: busy ? "prop" : nil))
            }
            out += [.heading("h2", "Sitemaps"), .field("s.new", "Address of a sitemap", "s.new"), .button("s.add", "Add sitemap", code { v in let a = v["s.new"] ?? ""; guard a.hasPrefix("https://\(p)/") else { v["toast"] = "The address must start with https://\(p)/"; return }; v["maps"] = (v["maps"].map { $0.isEmpty ? "" : $0 + " " } ?? "") + a; v["s.new"] = ""; v["toast"] = "Sitemap added" }), .text("maps", "Sitemaps: {maps}")]
            return out
        },
    ]

    // MARK: A mail sender
    static let post: [String: Page] = [
        "m.domain": page("{m.zone} | Mailroost", "app.mailroost.example/domains/{m.zone}") { v in
            let short = Int(v["st.short"] ?? "") ?? 999, open = v["m.open"] == "1"
            var out: [Item] = [.link("set", "Sending settings", Deed(.set("toast", ""), .go("m.settings"))), .heading("h", "Sending domain {m.zone}"), .text("who", "Signed in as {account}"), .text("how", "Add these records to the DNS of {m.zone}, then press Verify domain.")] + toast(v)
            for (n, r) in Zone.lines(v["m.want"] ?? "") {
                out += [.text("t \(n)", r.type), .text("n \(n)", r.name), .text("v \(n)", (r.prio.isEmpty ? "" : "Priority \(r.prio), ") + cut(r.value, open ? 9_999 : short)), .button("c \(n)", "Copy", code { $0["clip"] = r.value }, beside: true)]
            }
            if short < 999 { out.append(.button("open", open ? "Show less" : "Show full values", Deed(.toggle("m.open")))) }
            let at = v["m.at"].flatMap(Double.init), slow = Double(v["st.slow"] ?? "") ?? 4, busy = at.map { clockMs() - $0 < slow * 1000 } ?? false
            out.append(.text("state", busy ? "Checking your records…" : at == nil ? "Not verified yet" : (v["m.miss"] ?? "").isEmpty ? "Verified. You can send from {m.zone}" : "Not verified. Missing or different: {m.miss}"))
            out.append(.button("verify", "Verify domain", code { v in let have = Set(table(v, v["m.zone"] ?? "").map { [$0.type, $0.name, $0.value].joined(separator: "\t") }); v["m.at"] = String(clockMs()); v["m.miss"] = Zone.lines(v["m.want"] ?? "").map(\.rec).filter { !have.contains([$0.type, $0.name, $0.value].joined(separator: "\t")) }.map { $0.type + " " + $0.name }.joined(separator: ", ") }, off: busy ? "m.zone" : nil))
            return out
        },
        "m.settings": page("Sending settings | Mailroost", "app.mailroost.example/settings") { v in
            [.link("dom", "Domain", Deed(.set("toast", ""), .go("m.domain"))), .heading("h", "Sending settings")] + toast(v) + [.field("p.from", "Sender name", "p.from"), .field("p.reply", "Reply-to address", "p.reply"), .box("p.click", "Track clicks", "p.click", role: "switch"), .box("p.open", "Track opens", "p.open", role: "switch")] + choice("p.zone", "Time zone", v, ["London", "Paris", "New York"])
                + [.button("save", "Save changes", code { v in for k in ["from", "reply", "click", "open", "zone"] { v["q." + k] = v["p." + k] ?? "" }; v["toast"] = "Settings saved" }), .button("test", "Send a test email", Deed(.set("tested", "1"), risk: "send test"))]
        },
    ]

    static func browser(_ start: String) -> SimApp {
        var p = dns; for more in [host, repo, seek, post] { p.merge(more) { a, _ in a } }
        p["nowhere"] = page("Page not found", "error.example/404") { _ in [.heading("h", "This site cannot be reached"), .text("t", "Check the address and try again."), .link("a", "Help"), .link("b", "Reload"), .text("c", "Error 404")] }
        return SimApp(name: chrome, bundle: "com.google.Chrome", also: ["Chrome", "Browser", "Navigateur"], start: start, pages: p, menus: ["edit>paste": paste, "edit>copy": Deed(), "file>new tab": Deed(.go("nowhere"))],
                      routes: [Route(holds: "hearthname", page: "h.list"), Route(holds: "kitewharf", page: "k.projects"), Route(holds: "treebranch", page: "t.repo"), Route(holds: "findlight", page: "f.home"), Route(holds: "mailroost", page: "m.domain")])
    }
}
