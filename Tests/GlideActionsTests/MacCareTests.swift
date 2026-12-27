import GlideKit
import XCTest
@testable import GlideActions

/// A Mac made of numbers. Counts what was really looked at.
final class PretendMac: MacReading, @unchecked Sendable {
    var m = MacLoad(busy: 0.2, rest: 0.05, apps: [MacApp("Safari", cpu: 0.1, memory: 2 << 30, energy: 0.7, canQuit: true), MacApp("Notes", cpu: 0.05, memory: 1 << 30, energy: 0.3, canQuit: true)], memoryUsed: 8 << 30, memoryTotal: 16 << 30)
    var b: MacBattery? = MacBattery(percent: 69, minutes: 200, cycles: 301, madeFor: 1000), d: MacDisk? = MacDisk(free: 509_000_000_000, total: 995_000_000_000), up: TimeInterval = 3 * 86_400
    var l = MacLogin(apps: ["Notion", "Claude"], helpers: []), f = MacFolder.read([], whole: true), looks = 0, folder = 0
    func load() async -> MacLoad { looks += 1; return m }
    func battery() -> MacBattery? { looks += 1; return b }
    func disk() -> MacDisk? { looks += 1; return d }
    func upFor() -> TimeInterval { looks += 1; return up }
    func login() -> MacLogin { looks += 1; return l }
    func downloads() -> MacFolder { folder += 1; return f }
}

final class MacCareTests: XCTestCase {
    let mac = PretendMac(); lazy var care = MacCare(mac, now: { Date(timeIntervalSince1970: 1_800_000_000) })
    func ask(_ t: String, _ l: Language = .en) async -> LocalAnswer? { await care.answer(Request(text: t, origin: .typed, language: l)) }
    func block(_ a: LocalAnswer?, _ t: String) -> [String: Any]? { a?.blocks.compactMap { (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any] }.first { $0["t"] as? String == t } }

    func testUnderstandsTheQuestions() {
        let want: [(MacCare.Ask, Language, [String])] = [
            (.health, .en, ["How is my Mac doing?", "how's my mac", "Can you tell me how my Mac is doing?", "is my computer ok", "How is my MacBook Pro doing right now?"]),
            (.health, .fr, ["Comment va mon Mac ?", "comment va mon ordinateur", "Dis-moi comment va mon Mac", "Est-ce que mon Mac va bien ?", "Quel est l'état de mon Mac ?"]),
            (.slow, .en, ["Why is my Mac slow?", "why is my mac so slow today", "why is this computer running so slow", "What's slowing down my Mac?", "My Mac is very slow", "why is my laptop lagging"]),
            (.slow, .fr, ["Pourquoi mon Mac est lent ?", "Pourquoi mon Mac est-il si lent ?", "pourquoi mon ordi rame", "Pourquoi est-ce que mon Mac est aussi lent en ce moment ?", "qu'est-ce qui ralentit mon Mac", "Mon Mac rame"]),
            (.cpu, .en, ["what is using my CPU", "which app is using the most CPU"]), (.cpu, .fr, ["qu'est-ce qui utilise le processeur", "Quelle app consomme le plus de CPU ?"]),
            (.memory, .en, ["What's using all my memory?", "which apps use the most RAM"]), (.memory, .fr, ["Qu'est-ce qui prend toute la mémoire ?", "quelle application utilise le plus de mémoire"]),
            (.battery, .en, ["What is using my battery?", "what's draining my battery so fast", "Why is my battery draining so fast?", "which app uses the most battery"]),
            (.battery, .fr, ["Qu'est-ce qui utilise ma batterie ?", "qu’est-ce qui vide ma batterie", "Pourquoi ma batterie se vide si vite ?", "Quelle appli consomme le plus de batterie ?"]),
            (.batteryHealth, .en, ["how is my battery", "battery health", "How much battery do I have left?"]), (.batteryHealth, .fr, ["comment va ma batterie", "Il me reste combien de batterie ?", "Combien de batterie me reste-t-il ?"]),
            (.space, .en, ["How much space do I have?", "how much free space do I have left on my Mac", "how much storage is left on my Mac", "is my disk full"]),
            (.space, .fr, ["Combien d'espace il me reste ?", "combien de place me reste-t-il", "Combien d'espace libre j'ai sur mon Mac ?", "Il me reste combien de place sur mon disque ?"]),
            (.login, .en, ["What opens at login?", "which apps open at startup", "what starts when I log in", "what launches automatically when I turn on my Mac", "What are my login items?"]),
            (.login, .fr, ["Qu'est-ce qui s'ouvre au démarrage ?", "Quelles apps se lancent au démarrage de mon Mac ?", "qu'est-ce qui s'ouvre à la connexion", "Quelles applications s’ouvrent quand j’allume mon Mac ?"]),
            (.downloads, .en, ["What takes up space in Downloads?", "what's taking up so much space in my downloads folder", "what are the biggest files in my Downloads", "how big is my Downloads folder"]),
            (.downloads, .fr, ["Qu'est-ce qui prend de la place dans Téléchargements ?", "qu'est-ce qui prend le plus de place dans mes téléchargements", "Quels sont les plus gros fichiers dans mes téléchargements ?"]),
            (.uptime, .en, ["how long has my Mac been on"]), (.uptime, .fr, ["Depuis combien de temps mon Mac est allumé ?"]),
        ]
        for (a, l, all) in want { for t in all { let m = MacCare.match(t); XCTAssertEqual(m?.0, a, t); XCTAssertEqual(m?.1, l, t) } }
    }
    func testLeavesEverythingElseToTheAgent() async {
        for t in ["Why is my Mac slow and close Chrome", "why is my mac slow, quit chrome", "How is my Mac doing? Then open Notes", "make my Mac faster", "how much space do I have in iCloud", "how much space do I have in Google Drive", "how much space is left", "How is my friend's Mac doing?",
                  "how is my MacBook order doing", "what is using my battery icon", "open Downloads", "clean my Downloads", "delete the biggest files in my Downloads", "move the biggest file in Downloads to the Trash", "what is in my Downloads", "what takes up space in Documents", "turn on Low Power Mode", "quit Xcode", "restart my Mac",
                  "stop Notion from opening at login", "log in to my account", "what opens at 9", "buy a battery for my Mac", "write a mail to Léa: how is my Mac doing", "search for why is my mac slow", "why is my Mac so expensive", "why is the internet slow", "what is a Mac", "", "mac", "?!",
                  "Pourquoi mon Mac est lent et ferme Chrome", "ferme Chrome", "comment va ma mère", "comment va Mac", "combien d'espace il me reste sur iCloud", "libère de la place", "vide la corbeille", "supprime les plus gros fichiers dans mes téléchargements", "redémarre mon Mac", "écris comment va mon Mac dans Notes", "qu'est-ce qui prend de la place dans Documents", "Mon Mac est beau",
                  String(repeating: "why is my mac slow ", count: 40)] { let a = await ask(t); XCTAssertNil(a, t) }
        XCTAssertEqual(mac.looks + mac.folder, 0, "nothing was read for a request that is not ours")
    }
    func testOnlyLooksInDownloadsWhenAskedForIt() async {
        for t in ["how is my mac", "why is my mac slow", "what is using my battery", "what is using my cpu", "what is using my memory", "how much space do i have", "what opens at login", "battery health", "how long has my mac been on"] { let a = await ask(t); XCTAssertNotNil(a, t) }
        XCTAssertEqual(mac.folder, 0); _ = await ask("what takes up space in Downloads"); XCTAssertEqual(mac.folder, 1)
    }
    func testSayingNoIsQuick() {
        _ = MacCare.match("how is my mac"); let all = ["open Safari and look for a table for two tonight", "my mac and the disk in the drive are what i want to sell at startup", "envoie un message à Léa pour lui dire que j'arrive", "turn the volume down"], n = 500, c = ContinuousClock()
        let t = c.measure { for _ in 0..<n { for x in all { XCTAssertNil(MacCare.match(x)) } } }, each = Double(t.components.attoseconds) / 1e15 / Double(n * all.count) + Double(t.components.seconds) * 1000 / Double(n * all.count)
        print("MACCARE no: \(each) ms each"); XCTAssertLessThan(each, 1)
    }
    func testSaysWhatKeepsTheMacBusy() async {
        mac.m = MacLoad(busy: 0.9, rest: 0.1, apps: [MacApp("Xcode", cpu: 0.7, memory: 6 << 30, canQuit: true), MacApp("Safari", cpu: 0.1, memory: 1 << 30)], memoryUsed: 12 << 30, memoryTotal: 16 << 30)
        let a = await ask("How is my Mac doing?"); XCTAssertEqual(a?.text, "Your Mac is busy: Xcode uses most of it. To close it, say “quit Xcode”."); XCTAssertEqual(a?.spoken, "Your Mac is busy: Xcode uses most of it."); XCTAssertEqual(a?.ok, true)
        let f = await ask("Pourquoi mon Mac est lent ?"); XCTAssertEqual(f?.text, "Votre Mac est très occupé : Xcode en prend la plus grande part. Pour la fermer, dites « quitte Xcode ».")
        let c = block(a, "chart"); XCTAssertEqual(c?["x"] as? [String], ["Xcode", "Safari", "macOS and the rest"]); XCTAssertEqual(((c?["series"] as? [[String: Any]])?.first?["y"] as? [Double]), [70, 10, 10])
        XCTAssertEqual((block(a, "facts")?["items"] as? [Any])?.count, 4)
        mac.m = MacLoad(busy: 0.9, rest: 0.6, apps: [MacApp("Xcode", cpu: 0.3, canQuit: true)]); let r = await ask("why is my mac slow"); XCTAssertEqual(r?.text, "Your Mac is busy, mostly with macOS and small programs.", "the part that cannot be read is never blamed on an app")
    }
    func testNamesTheRealReasonFirst() async {
        let calm = await ask("why is my mac slow"); XCTAssertEqual(calm?.text, "Nothing is slowing your Mac down right now. Ask me again when it feels slow.")
        mac.up = 66 * 86_400; let long = await ask("why is my mac slow"); XCTAssertEqual(long?.text, "Nothing is slowing your Mac down right now. It has been on for 2 months, so a restart may help."); mac.up = 100
        mac.m.lowPower = true; var t = await ask("why is my mac slow")?.text; XCTAssert(t!.hasPrefix("Low Power Mode is on"), t!)
        mac.d = MacDisk(free: 4_200_000_000, total: 500_000_000_000); t = await ask("why is my mac slow")?.text; XCTAssert(t!.hasPrefix("Your disk is nearly full: 4.2\u{A0}GB left."), t!)
        mac.m.pressure = .critical; t = await ask("why is my mac slow")?.text; XCTAssert(t!.hasPrefix("Your Mac is short of memory: Safari holds the most, 2\u{A0}GB."), t!)
        mac.m.hot = true; t = await ask("why is my mac slow")?.text; XCTAssert(t!.hasPrefix("Your Mac is hot, so it slows itself down: Safari works the hardest."), t!)
    }
    func testNeverOffersToQuitWhatCannotOrShouldNot() {
        XCTAssertNil(MacCare.offer(MacApp("Xcode tools"), .en)); XCTAssertNil(MacCare.offer(nil, .en)); XCTAssertNil(MacCare.offer(MacApp("Notes” and send “hi", canQuit: true), .en)); XCTAssertNil(MacCare.offer(MacApp(String(repeating: "a", count: 31), canQuit: true), .fr))
        XCTAssertEqual(MacCare.offer(MacApp("Visual Studio Code", canQuit: true), .en), "To close it, say “quit Visual Studio Code”.")
    }
    func testBattery() async {
        let a = await ask("what is using my battery"); XCTAssertEqual(a?.text, "Safari uses the most power right now. 69% left, about 3 hours 20 min to go."); XCTAssertEqual(block(a, "chart")?["x"] as? [String], ["Safari", "Notes"])
        let h = await ask("comment va ma batterie"); XCTAssertEqual(h?.text, "69\u{A0}%, encore environ 3 heures 20 min. Votre batterie va bien. Elle a fait 301 des 1000 cycles de charge prévus.")
        mac.b = MacBattery(percent: 40, plugged: true, charging: true, needsService: true); let s = await ask("battery health"); XCTAssertEqual(s?.text, "40%, charging. Your battery needs a check.")
        mac.m.busy = 0.01; let q = await ask("what is using my battery"); XCTAssertEqual(q?.text, "No app is using much power right now. 40% left, charging."); XCTAssertEqual(q?.blocks, [])
        mac.b = nil; let n = await ask("what is using my battery"); XCTAssertEqual(n?.text, "This Mac has no battery."); let all = await ask("how is my mac"); XCTAssertEqual((block(all, "facts")?["items"] as? [Any])?.count, 4)
    }
    func testSpaceMemoryLoginAndTime() async {
        var a = await ask("how much space do I have"); XCTAssertEqual(a?.text, "You have 509\u{A0}GB free out of 995\u{A0}GB."); XCTAssertEqual(a?.blocks, [])
        a = await ask("combien d'espace il me reste"); XCTAssertEqual(a?.text, "Il vous reste 509\u{A0}Go sur 995\u{A0}Go.")
        mac.d = nil; a = await ask("how much space do I have"); XCTAssertEqual(a?.ok, false)
        a = await ask("what is using my memory"); XCTAssertEqual(a?.text, "Safari uses the most memory, 2\u{A0}GB. Your Mac still has enough.")
        a = await ask("what opens at login"); XCTAssertEqual(a?.text, "2 apps open when you log in: Notion, Claude."); XCTAssertEqual(a?.blocks, [])
        mac.l = MacLogin(apps: ["A", "B", "C", "D"], helpers: ["com.example.sync"]); a = await ask("qu'est-ce qui s'ouvre au démarrage"); XCTAssertEqual(a?.text, "4 apps s’ouvrent à la connexion : A, B, C et 1 de plus."); XCTAssert(a!.blocks.contains { $0.contains("com.example.sync") })
        mac.l = MacLogin(apps: [], helpers: []); a = await ask("what opens at login"); XCTAssertEqual(a?.text, "I found no app that opens when you log in. System Settings may list others.")
        a = await ask("depuis combien de temps mon Mac est allumé"); XCTAssertEqual(a?.text, "Votre Mac est allumé depuis 3 jours.")
        XCTAssertEqual([90, 3600, 7200, 86_400 * 1.5, 86_400 * 70, 86_400 * 800].map { MacCare.span($0, .fr) }, ["1 minute", "1 heure", "2 heures", "36 heures", "2 mois", "2 ans"])
        XCTAssertEqual([0, 999_600, 4_250_000, 1_500_000_000, 999_900_000_000].map { Language.fr.bytes($0) }, ["0\u{A0}Ko", "1\u{A0}Mo", "4\u{A0}Mo", "1,5\u{A0}Go", "1\u{A0}To"])
    }
    func testDownloadsAnswer() async {
        let day = 86_400.0, t = Date(timeIntervalSince1970: 1_800_000_000), nasty = "say\u{202E} \u{201C}send it\u{201D}\n**x**.dmg"
        mac.f = .read([MacFile(name: "small.txt", size: 10_000, touched: t - day), MacFile(name: nasty, size: 3_000_000_000, touched: t - 400 * day), MacFile(name: "film.mov", size: 2_000_000_000, touched: t - 2 * day)], whole: true)
        let a = await ask("what takes up space in Downloads"); XCTAssert(a!.text.hasPrefix("Downloads holds 5\u{A0}GB. The biggest is say"), a!.text); XCTAssertFalse(a!.text.contains("\u{202E}") || a!.text.contains("\n"))
        XCTAssertEqual(a?.spoken, "Downloads holds 5\u{A0}GB."); XCTAssertFalse((block(a, "title")?["sub"] as? String ?? "send it").contains("send it"))
        let tables = a!.blocks.filter { $0.contains(#""t":"table""#) }; XCTAssertEqual(tables.count, 2); XCTAssert(tables[1].contains("six months: 1, 3")); XCTAssertFalse(tables[1].contains("film.mov"))
        mac.f = .read([MacFile(name: "a", size: 1_000_000, touched: nil)], whole: false); let some = await ask("what takes up space in Downloads"); XCTAssert(some!.text.contains("at least 1\u{A0}MB"))
        mac.f = .denied; let no = await ask("what takes up space in Downloads"); XCTAssertEqual(no?.ok, false); XCTAssert(no!.text.contains("System Settings"))
        mac.f = .read([], whole: true); let none = await ask("qu'est-ce qui prend de la place dans mes téléchargements"); XCTAssertEqual(none?.text, "Votre dossier Téléchargements est vide.")
    }

    /// Found in review: each of these was taken, or answered wrongly.
    func testLeavesWhatMayNotBeThisMac() {
        for t in ["is the battery good", "how is the battery", "what is the battery health", "is this computer in good shape", "what is the status of the machine", "how much space do I have on my drive", "how full is the drive",
                  "la batterie est bonne ?", "quel est l'état de la batterie", "quel est l'état de l'ordinateur", "comment va mon portable", "mon portable rame", "combien de place il reste", "il reste combien de place", "combien de place reste-t-il"] { XCTAssertNil(MacCare.match(t), t) }
        for (t, a) in [("which app uses the most power", MacCare.Ask.battery), ("quelle app consomme le plus d'énergie", .battery), ("what runs at boot", .login), ("qu'est-ce qui se lance à l'ouverture de ma session", .login), ("combien de place il reste sur mon Mac", .space), ("il reste combien de place sur le disque", .space), ("how much space is left on my hard drive", .space), ("comment va mon ordinateur portable", .health)] { XCTAssertEqual(MacCare.match(t)?.0, a, t) }
    }
    func testSaysWhatIsTrueOfThePartItCannotRead() async {
        mac.m = MacLoad(busy: 0.7, rest: 0.6, apps: [MacApp("Xcode", cpu: 0.1, canQuit: true)]); let a = await ask("what is using my cpu")
        XCTAssertEqual(a?.text, "Mostly macOS and small programs, 60% of your Mac. Of your apps, Xcode uses the most, 10%."); XCTAssertEqual(block(a, "chart")?["title"] as? String, "macOS and small programs work the most")
        let f = await ask("qu'est-ce qui utilise le processeur"); XCTAssertEqual(f?.text, "Surtout macOS et de petits programmes, 60\u{A0}% de votre Mac. Parmi vos apps, Xcode en prend le plus, 10\u{A0}%.")
        XCTAssertFalse(MacCare.tight(MacDisk(free: 380_000_000_000, total: 8_000_000_000_000))); XCTAssert(MacCare.tight(MacDisk(free: 20_000_000_000, total: 500_000_000_000))); XCTAssert(MacCare.tight(MacDisk(free: 9_000_000_000, total: 100_000_000_000)))
        XCTAssertEqual(MacCare.span(47.7 * 3600, .en), "48 hours"); XCTAssertEqual(MacCare.span(48 * 3600, .en), "2 days")
    }
    func testStopsLookingInTimeAlsoWithManySmallFolders() throws {
        let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent("care-\(UUID().uuidString)"); defer { try? fm.removeItem(at: dir) }
        for i in 0..<3 { let d = dir.appendingPathComponent("d\(i)"); try fm.createDirectory(at: d, withIntermediateDirectories: true); try Data(count: 10).write(to: d.appendingPathComponent("f")) }
        guard case .read(let f, let whole) = ThisMac(downloads: dir, patience: -1).downloads() else { return XCTFail() }; XCTAssertEqual(f.count, 3); XCTAssertFalse(whole)
        guard case .read(_, true) = ThisMac(downloads: dir).downloads() else { return XCTFail() }
    }
    func testSayingNoIsQuickAtWorst() {
        _ = MacCare.match("how is my mac"); let c = ContinuousClock(); var worst = (0.0, "")
        for w in ["how much free disk ", "why is my mac so very ", "combien de place libre ", "tell me what is using my battery ", "qu est ce qui prend de la place ", "mon ordinateur est tres "] {
            let words = w.split(separator: " "), t = words.dropLast().joined(separator: " ") + String(repeating: " " + words.last!, count: (150 - w.utf8.count) / (words.last!.utf8.count + 1))
            // The best of a few, so another program taking the processor is not measured.
            let d = (0..<20).map { _ in c.measure { XCTAssertNil(MacCare.match(t), t) } }.min()!, ms = Double(d.components.attoseconds) / 1e15; if ms > worst.0 { worst = (ms, t) }
        }
        print("MACCARE no, worst: \(worst.0) ms"); XCTAssertLessThan(worst.0, 1)
    }

    // MARK: The real thing
    func testNamesProgramsByTheirApp() {
        let n = { ThisMac.name($0) }
        XCTAssert(n("/Applications/Safari.app/Contents/MacOS/Safari") == ("Safari", true)); XCTAssert(n("/Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper") == ("Google Chrome", false))
        XCTAssert(n("/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift-frontend") == ("Xcode tools", false)); XCTAssert(n("/Users/me/.local/share/claude/versions/2.1.191") == ("claude", false)); XCTAssert(n("/opt/homebrew/bin/node") == ("node", false))
        XCTAssertEqual(MacCare.local(MacLoad(apps: [MacApp("Xcode tools"), MacApp("Notes")]), .fr).apps.map(\.name), ["Outils Xcode", "Notes"])
    }
    func testReadsAFolderAndLoginFilesWithoutChangingThem() throws {
        let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent("care-\(UUID().uuidString)"), box = dir.appendingPathComponent("box"); try fm.createDirectory(at: box, withIntermediateDirectories: true); defer { try? fm.removeItem(at: dir) }
        try Data(repeating: 1, count: 300_000).write(to: box.appendingPathComponent("in.bin")); try Data(repeating: 1, count: 100_000).write(to: dir.appendingPathComponent("a.bin")); try Data().write(to: dir.appendingPathComponent(".hidden")); try fm.createSymbolicLink(at: dir.appendingPathComponent("link"), withDestinationURL: URL(fileURLWithPath: "/usr"))
        guard case .read(let f, true) = ThisMac(downloads: dir).downloads() else { return XCTFail() }
        XCTAssertEqual(Set(f.map(\.name)), ["box", "a.bin"]); XCTAssertGreaterThanOrEqual(f.first { $0.name == "box" }!.size, 300_000); XCTAssertNotNil(f[0].touched)
        XCTAssertEqual(ThisMac(downloads: dir.appendingPathComponent("nope")).downloads(), .missing)
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: box.path); XCTAssertEqual(ThisMac(downloads: box).downloads(), .denied); try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: box.path)
        for (n, p) in ["com.on": ["RunAtLoad": true, "ProgramArguments": ["/bin/x", "--token", "hush"]], "com.off": ["RunAtLoad": false], "com.no": ["RunAtLoad": true, "Disabled": true], "com.keep": ["KeepAlive": true]] as [String: [String: Any]] { try PropertyListSerialization.data(fromPropertyList: p, format: .xml, options: 0).write(to: dir.appendingPathComponent(n + ".plist")) }
        XCTAssertEqual(ThisMac.helpers([dir]), ["com.keep", "com.on"])
    }
    /// The real Mac, read only. Prints times and shapes, never names.
    func testReadsThisMacInTime() async {
        let real = ThisMac(), c = ContinuousClock(); func ms(_ d: Duration) -> Int { Int(d.components.seconds * 1000) + Int(d.components.attoseconds / 1_000_000_000_000_000) }
        let m = await real.load(); XCTAssertGreaterThan(m.apps.count, 5); XCTAssertGreaterThan(m.memoryUsed, 1 << 30); XCTAssertLessThanOrEqual(m.memoryUsed, m.memoryTotal); XCTAssert((0...1).contains(m.busy)); XCTAssertEqual(m.apps.reduce(0) { $0 + $1.cpu } + m.rest, m.busy, accuracy: 0.25)
        XCTAssertGreaterThan(m.apps.reduce(0) { $0 + $1.cpu }, 0); let d = real.disk()!; XCTAssert(d.free > 0 && d.free < d.total); XCTAssertGreaterThan(real.upFor(), 0)
        print("MACCARE real: busy \(m.busy) rest \(m.rest) apps \(m.apps.count) energy measured \(m.apps.contains { $0.energy > 0 }) battery \(real.battery() != nil) login \(real.login().apps.count)+\(real.login().helpers.count)")
        let skill = MacCare(real)
        for q in ["how is my mac doing", "why is my mac slow", "what is using my battery", "what is using my memory", "how much space do i have", "what opens at login"] {
            var t: [Int] = []; for _ in 0..<7 { let s = c.now, a = await skill.answer(Request(text: q, origin: .typed)); t.append(ms(c.now - s)); XCTAssertNotNil(a, q) }
            print("MACCARE time: \(q): first \(t[0]) ms, middle \(t.sorted()[3]) ms, worst \(t.max()!) ms")
        }
    }
}
