import XCTest
@_spi(GlideSafety) import GlideKit
@testable import GlideSafety

/// A password given in the request itself. Every value here is made up.
final class OneTimeTests: XCTestCase {
    /// Request, value, and what is left of it.
    static let real: [(String, String, String)] = [
        ("Enter the username \"keli\" and the password \"3hI\" into the text fields and press login.", "3hI", "Enter the username \"keli\" and the password \"[hidden]\" into the text fields and press login."),
        ("Enter the password \"Q3\" into both text fields and press submit.", "Q3", "Enter the password \"[hidden]\" into both text fields and press submit."),
        ("Enter the password \"KD\" into both text fields and press submit.", "KD", "Enter the password \"[hidden]\" into both text fields and press submit."),
        ("Enter the password \"sea\" into both text fields and press submit.", "sea", "Enter the password \"[hidden]\" into both text fields and press submit."),
        ("log in with username keli and password 3hI", "3hI", "log in with username keli and password [hidden]"),
        ("enter the password Q3 into both fields", "Q3", "enter the password [hidden] into both fields"),
        ("log in with username ana and password sunflower", "sunflower", "log in with username ana and password [hidden]"),
        ("sign in as ana@example.com, password: hunter2!", "hunter2!", "sign in as ana@example.com, password: [hidden]"),
        ("username ana, password hunter22.", "hunter22", "username ana, password [hidden]."),
        ("my password is hunter22, log me in", "hunter22", "my password is [hidden], log me in"),
        ("log in, the password is sunflower", "sunflower", "log in, the password is [hidden]"),
        ("log in to example.com with ana and the password “blue horse 42”", "blue horse 42", "log in to example.com with ana and the password “[hidden]”"),
        ("use hunter22 as the password and log in", "hunter22", "use [hidden] as the password and log in"),
        ("type hunter22 into the password field", "hunter22", "type [hidden] into the password field"),
        ("put \"Q3\" in both password fields", "Q3", "put \"[hidden]\" in both password fields"),
        ("log in with my password for Netflix: hunter22", "hunter22", "log in with my password for Netflix: [hidden]"),
        ("change the password to hunter22 and confirm hunter22", "hunter22", "change the password to [hidden] and confirm [hidden]"),
        ("password: 3hI", "3hI", "password: [hidden]"), ("log in, user: ana, pass: hunter22", "hunter22", "log in, user: ana, pass: [hidden]"), ("sign in with user=ana pw=\"blue horse\"", "blue horse", "sign in with user=ana pw=\"[hidden]\""),
        ("fill the password field with hunter22", "hunter22", "fill the password field with [hidden]"), ("fill in the password field with sunflower", "sunflower", "fill in the password field with [hidden]"), ("in the password box type hunter22 and press login", "hunter22", "in the password box type [hidden] and press login"),
        ("in the password field, type \"blue horse\"", "blue horse", "in the password field, type \"[hidden]\""), ("remplis le champ mot de passe avec soleil42", "soleil42", "remplis le champ mot de passe avec [hidden]"), ("log in with ana and password hunter22 and don't save it", "hunter22", "log in with ana and password [hidden] and don't save it"),
        ("Log in to my account. Username: ana. Password: hunter22", "hunter22", "Log in to my account. Username: ana. Password: [hidden]"), ("log in\nuser: ana\npassword: hunter22\nthen open settings", "hunter22", "log in\nuser: ana\npassword: [hidden]\nthen open settings"),
        ("log in with password a+b/c=9", "a+b/c=9", "log in with password [hidden]"),
        ("log in with user ana, passcode Zed-77x please", "Zed-77x", "log in with user ana, passcode [hidden] please"),
        ("connecte-toi avec l’identifiant ana et le mot de passe soleil42", "soleil42", "connecte-toi avec l’identifiant ana et le mot de passe [hidden]"),
        ("connecte-toi avec l'identifiant ana et le mot de passe soleil", "soleil", "connecte-toi avec l'identifiant ana et le mot de passe [hidden]"),
        ("mets le mot de passe « Q3 » dans les deux champs", "Q3", "mets le mot de passe « [hidden] » dans les deux champs"),
        ("mon mot de passe est soleil42, connecte-moi", "soleil42", "mon mot de passe est [hidden], connecte-moi"),
        ("identifiant ana, mdp : soleil42", "soleil42", "identifiant ana, mdp : [hidden]"),
        ("mon mot de passe c'est soleil42, connecte-moi", "soleil42", "mon mot de passe c'est [hidden], connecte-moi"),
    ]
    /// Sentences about passwords in which none is given.
    static let ordinary = [
        "open the password manager", "log in with my password manager", "log in with the password manager", "sign in with my saved password", "sign in with my password", "log in with username and password", "enter my username and password", "enter the password", "type my password", "log in to Vercel", "log in to Vercel with my Vercel password",
        "reset my password", "click forgot password", "click the password reset link", "change my password", "change the password to something stronger", "use a password generator", "is my password strong", "how long should a password be", "what makes a good password", "my password is wrong", "my password is not working, log me in with the link instead",
        "the password field is empty", "the password is in my notes, log in", "the password is saved, log in", "the password is correct, press login", "log in, the password is already filled in", "log in, the password is in the keychain", "put the cursor in the password field", "click in the password field", "type it into the password field", "enter it in the password field", "show the password field",
        "turn off password autofill", "press the \"password\" button", "press the password \"Show\" button", "fill in the form but leave the password blank", "fill in everything except the password", "enter the password from the email", "use the password from the note", "use the password that I saved", "log in and change my password", "sign up with email and password authentication",
        "write a login page with email and password fields", "write a password policy", "write an email that says the password is expired", "add a password field to the form", "search for password managers", "explain password hashing", "explain how password salting works", "make the password box wider", "set the password length to 12 characters", "enter the password 3 times", "log in with my Apple password",
        "fill the password field with my saved password", "leave the password field and press login", "in the password field press return", "fill in the password field with care", "log in, my password is wrong every single day", "log in with my saved password and open settings", "click the password box and wait", "sign in, the password will be asked later", "log in, the password is on the sticky note", "log in with the password from Bitwarden",
        "remplis le champ mot de passe avec celui enregistré", "clique dans le champ mot de passe et attends", "connecte-toi, le mot de passe est déjà rempli", "connecte-toi, mon mot de passe est dans Bitwarden",
        "sign in with email and password using Chrome", "log in with email and password via the website", "open the boarding pass: it is in Wallet", "sign up with email and password then open settings", "test the username and password reset flow",
        "use my password for Netflix", "log in with the password for Netflix", "log in to the wifi password page", "open Passwords", "open the passwords app", "enter the password when it asks", "enter the password and press login", "enter the password then submit", "type the password again", "confirm the password", "log in with a passkey, not a password", "log in without a password",
        "connecte-toi avec mon mot de passe", "connecte-toi avec mon mot de passe Netflix", "connecte-toi avec mon mot de passe netflix", "utilise le mot de passe Vercel", "entre mon mot de passe", "saisis l’identifiant et le mot de passe", "remplis le champ mot de passe", "clique sur mot de passe oublié", "j’ai oublié mon mot de passe", "change mon mot de passe", "le mot de passe est faux", "le mot de passe est enregistré, connecte-toi",
        "le mot de passe est dans mes notes, connecte-toi", "ouvre le gestionnaire de mots de passe", "connecte-toi avec identifiant et mot de passe", "mets le curseur dans le champ mot de passe", "utilise le mot de passe enregistré", "active la saisie automatique des mots de passe", "génère un mot de passe", "mets un mot de passe plus long", "tape le mot de passe et valide", "réinitialise le mot de passe",
    ]
    func testFindsTheValue() {
        for (t, v, left) in Self.real { let f = OneTime.read(t); XCTAssertEqual(f?.value, v, t); XCTAssertEqual(f?.text, left, t); XCTAssertNil(f?.trouble, t); XCTAssertTrue(OneTime.mayHold(t), t); XCTAssertNil(OneTime.read(left), "again: \(left)") }
    }
    func testOrdinarySentencesStayWhole() {
        XCTAssertGreaterThanOrEqual(Self.ordinary.count, 80)
        for t in Self.ordinary { let f = OneTime.read(t); XCTAssertNil(f, "\(t) -> \(f?.text ?? "")"); XCTAssertFalse(OneTime.mayHold(t), t) }
    }
    /// Every way to say it with every kind of password: whatever is found, the password is nowhere in the words that go on.
    func testNothingIsLeftInTheWords() {
        let ways = ["log in with username ana and password %", "log in with username ana and the password %.", "log in as ana@example.com with password %", "sign in, password: %", "sign in\nusername: ana\npassword: %", "enter the password % into both fields", "enter the password % and press login", "type % in the password field", "use % as the password and log in", "log in, my password is %", "username ana password %",
            "fill the password field with %", "set the password to % and confirm it", "log in, user ana, pass: %", "login ana, passcode %, then open settings", "connecte-toi avec l’identifiant ana et le mot de passe %", "mets le mot de passe % dans les deux champs", "connecte-toi, mot de passe : %", "mon mot de passe est %, connecte-moi", "remplis le champ mot de passe avec %"]
        let values = ["3hI", "Q3", "hunter22", "Tr0ub4dor&3", "p@ss.word!", "a+b/c=9", "$ecret_1", "x-9-y", "ZxCvBn", "#1a", "été2024", "50%off!", "a:b;c,d1", "(x9)", "C:\\x1"]
        for w in ways { for v in values { for (l, r) in [("", ""), ("\"", "\""), ("“", "”"), ("«\u{a0}", "\u{a0}»")] {
            let t = w.replacingOccurrences(of: "%", with: l + v + r), f = OneTime.read(t); XCTAssertNotNil(f, t); if let f { XCTAssertFalse(f.text.contains(v), "\(t) -> \(f.text)"); if !l.isEmpty { XCTAssertEqual(f.value, v, t) } else if let got = f.value { XCTAssertTrue(got == v || v.hasPrefix("(") || v.hasSuffix(")"), "\(t): \(got)") } }
        } } }
    }
    func testLongTextsAreReadQuickly() {
        for t in [String(repeating: "the password field and password then \"x\" ", count: 450), String(repeating: "password ", count: 2000), String(repeating: "a", count: 19_000) + " password", String(repeating: "\"", count: 5000) + "password", String(repeating: "a.b-", count: 4500)] { let s = Date(); _ = OneTime.read(t); _ = OneTime.sites(t); XCTAssertLessThan(Date().timeIntervalSince(s), 2, String(t.prefix(20))) }
    }
    func testOnlyForAField() {
        for t in ["add a note: the wifi password is hunter22", "send Ana a message that the password is hunter22", "write a story where the password is \"sunflower\"", "remember the wifi password is hunter22"] { XCTAssertNil(OneTime.read(t), t); XCTAssertTrue(OneTime.mayHold(t), "still never thought ahead: \(t)") }
    }
    func testBothAndName() {
        for t in ["enter the password Q3 into both fields", "password \"Q3\", twice", "sign up with ana, password hunter22, and confirm it", "mets le mot de passe \"Q3\" dans les deux champs"] { XCTAssertEqual(OneTime.read(t)?.both, true, t) }
        XCTAssertEqual(OneTime.read("log in with username ana and password hunter22")?.both, false)
        let same = OneTime.read("log in with username admin and password admin"); XCTAssertEqual(same?.value, "admin"); XCTAssertEqual(same?.isName, true); XCTAssertEqual(same?.text, "log in with username admin and password [hidden]")
        XCTAssertEqual(OneTime.read("log in with password \"Q3x\", that is Q3x with a capital Q")?.text, "log in with password \"[hidden]\", that is [hidden] with a capital Q")
    }
    /// Where the end is not clear, all of it goes out and none of it is used.
    func testUnclearEnds() {
        for (t, left) in [("log in with username ana and password blue horse", "log in with username ana and password [hidden]"), ("log in, my password is correct horse battery staple", "log in, my password is [hidden]"), ("log in with password hunter22 blue sky", "log in with password [hidden]"), ("log in, password: tiger lamp seven and press enter", "log in, password: [hidden] and press enter")] {
            let f = OneTime.read(t); XCTAssertEqual(f?.trouble, .unclear, t); XCTAssertNil(f?.value, t); XCTAssertEqual(f?.text, left, t)
        }
        let two = OneTime.read("change the password from \"Q3x\" with the password \"Z8y\""); XCTAssertNotEqual(two?.text.contains("Z8y"), true)
        for t in ["use the password \"Q3x\" and then the password \"Z8y\"", "enter the passwords \"Q3x\" and \"Z8y\""] { let f = OneTime.read(t); XCTAssertEqual(f?.trouble, .two, t); XCTAssertFalse(f!.text.contains("Q3x") || f!.text.contains("Z8y"), t) }
    }
    func testAnswers() {
        for q in ["What is the password?", "Which password should I use for the login?", "Quel est le mot de passe ?", "I need your password to go on"] { for (t, v) in [("3hI", "3hI"), ("sunflower", "sunflower"), ("it's hunter22.", "hunter22"), ("\"Q3\"", "Q3")] { let f = OneTime.read(t, question: q); XCTAssertEqual(f?.value, v, q); XCTAssertFalse(f!.text.contains(v)) } }
        for t in ["yes", "no", "skip", "Stop", "oui", "ana@example.com", "vercel.com", "leave it there"] { XCTAssertNil(OneTime.read(t, question: "What is the password?"), t) }
        for q in ["", "Which city?", "Shall I go on?"] { XCTAssertNil(OneTime.read("sunflower", question: q), q) }
    }
    func testSitesNamed() {
        XCTAssertEqual(OneTime.sites("log in to vercel.com as ana@example.com with password x9y"), ["vercel.com"]); XCTAssertEqual(OneTime.sites("on http://localhost:3000/login"), ["localhost:3000"]); XCTAssertEqual(OneTime.sites("evil-vercel.com."), ["evil-vercel.com"])
        XCTAssertFalse(OneTime.words("log in to vercel as ana@example.com").contains("gmail"))
    }

    // MARK: The keeper
    let fields = Fields(), presence = FakePresence(), signs = FakeSigns(), time = Seconds(), shield = Shield(), rig = Rig(snap(Apps.chrome, "w", []))
    final class Fields: SecretFields, @unchecked Sendable {
        var pages = ["https://example.com/login"], front = "https://example.com/login", app = Apps.chrome, labels = ["Password"], web = true, secure = true, trouble: Error?, got: [String] = [], late: (() -> Void)?, during: (() -> Void)?
        func find(_ t: SecretTarget, in a: AppRef) async throws -> SecretSpot { throw SecretTrouble.noField }
        func passwords(in a: AppRef) async throws -> [SecretSpot] { if let trouble { throw trouble }; during?(); return labels.enumerated().map { SecretSpot(id: $0.offset, app: app, window: "w", label: $0.element, role: "AXTextField", isSecure: secure, isWeb: web, pages: pages) } }
        func page(of a: AppRef) async -> String { front }
        func put(_ v: SecretBytes, in s: SecretSpot, while holds: @escaping @Sendable () -> Bool) async -> SecretPut { late?(); guard holds() else { return .moved }; got.append("\(s.id) \(v.text()!)"); return .done }
        func read(_ s: SecretSpot) async -> [SecretBytes] { [] }
    }
    lazy var k = SecretKeeper(vault: Vault(enclave: SoftEnclave(), disk: MemoryDisk(), marks: MemoryMarks()), fields: fields, presence: presence, signatures: signs, gate: rig.gate, stop: rig.stop, shield: shield, clock: { [time] in time.now }, locked: { [time] in time.locked })
    let say = "log in with username ana and password 3hIx"
    func on() async { let t = await k.turnOn(language: .en); XCTAssertEqual(t, .on) }
    /// As the agent does it.
    func ask(_ t: String, _ o: Origin = .typed, front: AppRef? = Apps.chrome) async -> Request { let r = k.receive(req(t, o), question: ""); await k.began(r, in: front); return r }
    func put(_ r: Request) async -> SecretStep { await k.fill(Shield.gone, .password, app: fields.app, request: r) }
    func refused(_ s: SecretStep, _ m: String = "", line: UInt = #line) { if case .refused(let w) = s { XCTAssertFalse(w.contains("3hIx"), line: line) } else { XCTFail("\(s) \(m)", line: line) }; XCTAssertEqual(fields.got, [], m, line: line) }

    func testFillsAndForgets() async {
        await on(); let r = await ask(say); XCTAssertEqual(r.text, "log in with username ana and password [hidden]"); XCTAssertEqual(k.given(r), .ready); XCTAssertTrue(k.hint(for: r).contains("secret|[hidden]|password")); XCTAssertFalse(k.hint(for: r).contains("3hIx"))
        XCTAssertTrue(shield.holds("your password is 3hIx.")); XCTAssertFalse(shield.mayPicture(snap(Apps.chrome, "x", [])), "no picture meanwhile")
        let s = await put(r); XCTAssertEqual(s, .did("Filled in the password you gave me on example.com")); XCTAssertEqual(fields.got, ["0 3hIx"])
        k.over([r.id]); fields.got = []; XCTAssertEqual(k.given(r), .none); XCTAssertFalse(shield.holds("3hIx")); XCTAssertFalse(k.hint(for: r).contains("gave a password")); refused(await put(r), "after its end")
        XCTAssertEqual(presence.reasons.count, 1, "only for the mode"); XCTAssertEqual(rig.presenter.cards.count, 0)
        // The next request goes on with the words, not with the value.
        var next = req("try again", .typed); next.before = [r.text]; refused(await put(next))
    }
    func testOffDoesNothingWithIt() async {
        let r = await ask(say); XCTAssertEqual(k.given(r), .refused(SecretKeeper.off(.en))); XCTAssertFalse(r.text.contains("3hIx")); XCTAssertFalse(shield.holdsOnce); await on(); refused(await put(r), "nor later")
        let fr = k.receive(req("connecte-toi avec l’identifiant ana et le mot de passe soleil42", .typed, .fr), question: ""); XCTAssertEqual(k.given(fr), .ready); k.end(); let off = k.receive(req("connecte-toi avec l’identifiant ana et le mot de passe soleil42", .typed, .fr), question: ""); XCTAssertEqual(k.given(off), .refused(SecretKeeper.off(.fr)))
    }
    func testOnlyTheUsersOwnWords() async {
        await on()
        for o in [Origin.chat(client: "c"), .routine("r")] { let r = await ask(say, o); XCTAssertEqual(r.text, say, "left as it is"); XCTAssertEqual(k.given(r), .none); refused(await put(r)) }
        let button = req(say, .typed); k.distrust(button); XCTAssertEqual(k.given(k.receive(button, question: "")), .none); refused(await put(button), "words of a button")
        let handed = Handed.$now.withValue(Handed()) { k.receive(req(say, .typed), question: "") }; XCTAssertEqual(k.given(handed), .none)
        var free = req(say, .voice); free.handsFree = true; let f = k.receive(free, question: ""); XCTAssertFalse(f.text.contains("3hIx")); XCTAssertTrue(f.handsFree); if case .refused = k.given(f) {} else { XCTFail() }; XCTAssertFalse(shield.holdsOnce)
        let mine = await ask(say, .voice), other = req("what is this page", .typed); refused(await put(other), "another request"); let s = await put(mine); if case .did = s {} else { XCTFail("\(s)") }
    }
    func testEveryWayItIsWiped() async {
        let a = NotificationCenter(), b = NotificationCenter(), c = NotificationCenter(); k.watch(workspace: a, system: b, app: c)
        let ways: [(String, () -> Void)] = [("stop", { self.rig.stop.stop(); self.rig.stop.reset() }), ("lock", { b.post(name: .init("com.apple.screenIsLocked"), object: nil) }), ("a lock nobody told of", { self.time.locked = true; _ = self.k.isOn; self.time.locked = false }), ("sleep", { a.post(name: NSWorkspace.willSleepNotification, object: nil) }),
            ("quit", { c.post(name: NSApplication.willTerminateNotification, object: nil) }), ("the menu", { self.k.end() }), ("ten minutes", { self.time.now += 601; _ = self.k.isOn })]
        for (n, end) in ways { await on(); let r = await ask(say); XCTAssertTrue(shield.holdsOnce, n); end(); XCTAssertFalse(shield.holdsOnce, n); XCTAssertEqual(k.given(r), .none, n); await on(); refused(await put(r), n) }
        // At the very last moment.
        await on(); let r = await ask(say); fields.late = { self.rig.stop.stop() }; refused(await put(r), "right before it goes in"); rig.stop.reset(); fields.late = nil
        await on(); let q = await ask(say); fields.late = { self.k.over([q.id]) }; refused(await put(q), "the request ended")
    }
    func testANewOneTakesThePlaceOfTheOld() async { await on(); let a = await ask(say), b = await ask("log in with username ana and password Zz81"); XCTAssertEqual(k.given(a), .none); refused(await put(a)); k.over([a.id]); XCTAssertEqual(k.given(b), .ready); XCTAssertFalse(shield.holds("3hIx")); XCTAssertTrue(shield.holds("Zz81")) }

    func testPlaces() async {
        await on()
        func go(_ t: String, front: String, page: [String]) async -> SecretStep { fields.got = []; fields.front = front; fields.pages = page; let r = await ask(t); defer { k.over([r.id]) }; return await put(r) }
        func did(_ s: SecretStep, _ m: String, line: UInt = #line) { if case .did = s { XCTAssertEqual(fields.got.count, 1, m, line: line) } else { XCTFail("\(s) \(m)", line: line) } }
        did(await go(say, front: "https://example.com/", page: ["https://example.com/login"]), "the page in front")
        did(await go(say + " on vercel.com", front: "https://example.com/", page: ["https://vercel.com/login"]), "named by its address")
        did(await go(say + " on vercel.com", front: "", page: ["https://www.vercel.com/login"]), "www")
        for local in ["http://localhost:3000/login", "http://127.0.0.1:8080/", "http://app.localhost/", "file:///tmp/page.html", "https://localhost/x"] { did(await go(say, front: local, page: [local]), local) }
        XCTAssertEqual(rig.presenter.cards.count, 0)
        refused(await go(say, front: "https://example.com/", page: ["https://other.com/login"]), "another site than the one in front")
        refused(await go(say, front: "http://localhost:3000/", page: ["http://localhost:4000/"]), "another port is another program")
        for bad in ["http://example.com/login", "http://192.168.1.4/", "http://localhost.evil.test/", "http://user@localhost/", "https://xn--vrcel-8ua.com/", "https://vеrcel.com/", "https://example.com:8443/", "https://paypal.com/", "about:blank", "", "data:text/html,x"] { refused(await go(say, front: bad, page: [bad]), bad) }
        refused(await go(say, front: "https://example.com/", page: ["https://ads.test/f", "https://example.com/"]), "a frame of another site"); refused(await go(say, front: "https://example.com/", page: ["https://example.com/f", "https://evil.test/"]), "inside another site"); refused(await go(say, front: "http://localhost:3000/", page: ["http://localhost:3000/", "https://evil.test/"]), "a local frame inside a site")
        refused(await go(say + " as ana@other.com", front: "https://example.com/", page: ["https://other.com/login"]), "an e-mail address names no site"); XCTAssertEqual(rig.presenter.cards.count, 0)
        // Only the name was said, or it is another part of that site: the user looks at the address first.
        rig.presenter.answer = { _ in false }
        for host in ["vercel.com", "vercel.evil.test", "login.vercel.com"] where host != "vercel.evil.test" { let n = rig.presenter.cards.count; refused(await go("log in to vercel with username ana and password 3hIx", front: "https://example.com/", page: ["https://\(host)/"]), host); XCTAssertEqual(rig.presenter.cards.count, n + 1); XCTAssertTrue(rig.presenter.cards.last!.rows.contains { $0.value == host }) }
        refused(await go("log in to vercel with username ana and password 3hIx", front: "https://example.com/", page: ["https://vercel.evil.test/"]), "a name in front of another site")
        rig.presenter.answer = { _ in true }; did(await go("log in to vercel with username ana and password 3hIx", front: "https://example.com/", page: ["https://vercel.com/"]), "yes on the card")
        signs.good = false; refused(await go(say, front: "https://example.com/", page: ["https://example.com/"]), "not the real browser"); signs.good = true
        fields.app = app("org.mozilla.firefox", "Firefox"); refused(await go(say, front: "https://example.com/", page: ["https://example.com/"]), "a browser nobody checked")
    }
    func testApps() async {
        await on(); fields.app = Apps.generic; fields.web = false; fields.pages = []; fields.front = ""
        var r = await ask(say, front: Apps.generic); let s = await put(r); XCTAssertEqual(s, .did("Filled in the password you gave me on Tool")); fields.got = []
        r = await ask(say, front: Apps.chrome); refused(await put(r), "another app than the one in front")
        // A page inside an app: only the very app and site the user was looking at.
        fields.web = true; fields.pages = ["https://example.com/login"]; fields.front = "https://example.com/"; r = await ask(say, front: Apps.generic); let p = await put(r); XCTAssertEqual(p, .did("Filled in the password you gave me on example.com")); fields.got = []
        fields.pages = ["https://evil.test/"]; refused(await put(r), "the page inside it went elsewhere"); fields.pages = ["http://example.com/"]; fields.front = "http://example.com/"; r = await ask(say, front: Apps.generic); refused(await put(r), "http inside an app")
        fields.pages = ["https://example.com/login"]; fields.front = fields.pages[0]; signs.sign = nil; r = await ask(say, front: Apps.generic); refused(await put(r), "no whole signature"); signs.sign = "maker A"
        for a in [Apps.terminal, Apps.slack, Apps.mail, app("com.1password.1password", "1Password")] { fields.app = a; for w in [true, false] { fields.web = w; r = await ask(say, front: a); refused(await put(r), a.name) } }
    }
    func testFields() async {
        await on(); let both = "enter the password 3hIx into both fields"
        fields.labels = ["Password", "Confirm password"]; var r = await ask(both); let s = await put(r); XCTAssertEqual(s, .did("Filled in the password you gave me in both fields on example.com")); XCTAssertEqual(fields.got, ["0 3hIx", "1 3hIx"]); fields.got = []
        r = await ask(say); refused(await put(r), "two fields and one asked for"); fields.labels = ["Old", "New", "Again"]; r = await ask(both); refused(await put(r), "three")
        for l in ["CVV", "PIN", "One-time code", "Master password", "Recovery phrase"] { fields.labels = [l]; r = await ask(say); refused(await put(r), l) }
        fields.labels = ["Password", "PIN"]; r = await ask(both); refused(await put(r), "one of the two is a PIN")
        fields.labels = ["Password"]; fields.secure = false; r = await ask(say); refused(await put(r), "in plain sight"); fields.secure = true
        fields.trouble = SecretTrouble.unsure; r = await ask(say); refused(await put(r)); fields.trouble = SecretTrouble.noField; if case .again = await put(r) {} else { XCTFail() }; fields.trouble = nil
        if case .again = await k.fill(Shield.gone, .element(4), app: fields.app, request: r) {} else { XCTFail("no other field") }
        for t in ["don't log in with username ana and password 3hIx", "ne te connecte pas avec l’identifiant ana et le mot de passe 3hIx"] { r = await ask(t); refused(await put(r), t) }
        r = await ask("log in with username ana and password 3hIx and don't save it"); if case .did = await put(r) {} else { XCTFail("that no is about something else") }
    }
    func testRefusedValues() async {
        await on()
        for t in ["log in with password 4821", "log in with password 482913", "log in with password \"4111 1111 1111 1111\"", "log in with password \"GB82 WEST 1234 5698 7654 32\"", "log in with password \"legal winner thank year wave sausage worth useful legal winner thank yellow\"", "log in, my master password is hunter22"] {
            let r = await ask(t); if case .refused = k.given(r) {} else { XCTFail(t) }; XCTAssertTrue(r.text.contains(Shield.gone), t); XCTAssertFalse(shield.holdsOnce, t); refused(await put(r), t)
        }
    }
    func testANameOfSomethingSavedIsNoPassword() async {
        await on(); _ = await k.store(name: "Netflix password", kind: .password, places: ["netflix.com"], value: SecretBytes("Zq7Rk2Xw9Lm4Tb8Vn3Hc"), language: .en)
        let t = "log in as ana with password netflix", r = k.receive(req(t, .typed), question: ""); XCTAssertEqual(r.text, t); XCTAssertEqual(k.given(r), .none)
    }

    // MARK: The shield
    func testShortValuesAreHiddenOnlyAsWholeWords() {
        shield.holdOnce(SecretBytes("Q3"))
        for t in ["the password \"Q3\" into", "Q3", "x=Q3&y", "(Q3)", "Q3."] { XCTAssertFalse(shield.clean(t).contains("Q3"), t) }
        for t in ["FAQ3", "Q34", "q3", "Q 3", "e13 button"] { XCTAssertEqual(shield.clean(t), t) }
        shield.dropOnce(); XCTAssertEqual(shield.clean("Q3"), "Q3"); XCTAssertTrue(shield.isEmpty)
        shield.holdOnce(SecretBytes("a+b/c=9!")); for t in ["pw a+b/c=9!", "p=a%2Bb%2Fc%3D9%21&x"] { XCTAssertTrue(shield.clean(t).contains(Shield.gone), t); XCTAssertFalse(shield.clean(t).contains("c%3D9"), t) }
        shield.holdOnce(SecretBytes("sunflower-Field42")); for t in ["Sunflower-field42", "sunflow er-Fie ld42", Data("sunflower-Field42".utf8).base64EncodedString()] { XCTAssertTrue(shield.clean(t).contains(Shield.gone), t) }
        shield.holdOnce(SecretBytes("admin"), hidden: false); XCTAssertEqual(shield.clean("user admin"), "user admin"); XCTAssertFalse(shield.mayPicture(snap(Apps.chrome, "x", []))); shield.dropOnce()
    }
    func testAPageThatShowsIt() {
        shield.holdOnce(SecretBytes("3hI")); var s = snap(Apps.chrome, "Task 3hI", [ScreenElement(id: 1, role: "text", label: "Enter the password \"3hI\" now", isWeb: true), ScreenElement(id: 13, role: "button", label: "Login", isWeb: true)], text: "e1 text \"Enter the password \"3hI\" now\"\ne13 button \"Login\""); s.page = "password 3hI"
        let c = shield.clean(s); XCTAssertFalse("\(c)".contains("3hI")); XCTAssertTrue(c.text.contains("e13 button \"Login\"")); XCTAssertEqual(c.elements[1].label, "Login")
    }
}
