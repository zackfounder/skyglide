import AppKit
import XCTest
@_spi(GlideSafety) import GlideKit
@testable import GlideSafety

final class FakeFields: SecretFields, @unchecked Sendable {
    var pages = ["https://vercel.com/login"], app = Apps.chrome, label = "Password", role = "AXTextField", secure = true, web = true, answer = SecretPut.done, trouble: Error?, shows: [String] = []
    var got: [String] = [], finds = 0, during: (() -> Void)?, late: (() -> Void)?
    func find(_ t: SecretTarget, in a: AppRef) async throws -> SecretSpot { finds += 1; if let trouble { throw trouble }; during?(); return SecretSpot(id: 1, app: app, window: "w", label: label, role: role, isSecure: secure, isWeb: web, pages: pages) }
    func put(_ v: SecretBytes, in s: SecretSpot, while holds: @escaping @Sendable () -> Bool) async -> SecretPut { late?(); guard holds() else { return .moved }; got.append(v.text()!); return answer }
    func read(_ s: SecretSpot) async -> [SecretBytes] { shows.map { SecretBytes($0) } }
}
final class FakeSigns: Signatures, @unchecked Sendable {
    var good = true, sign: String? = "maker A"
    func requirement(of pid: Int32) -> String? { sign }
    func satisfies(_ r: String, pid: Int32) -> Bool { good }
}
final class Seconds: @unchecked Sendable { var now = 1000.0, locked = false }

final class SecretKeeperTests: XCTestCase {
    let pw = "Zq7Rk2Xw9Lm4Tb8Vn3Hc", stripe = "st-Key-77-abcd-9911-xy"
    let disk = MemoryDisk(), marks = MemoryMarks(), fields = FakeFields(), presence = FakePresence(), signs = FakeSigns(), time = Seconds(), shield = Shield(), rig = Rig(snap(Apps.chrome, "w", []))
    lazy var vault = Vault(enclave: SoftEnclave(), disk: disk, marks: marks)
    lazy var k = SecretKeeper(vault: vault, fields: fields, presence: presence, signatures: signs, gate: rig.gate, stop: rig.stop, shield: shield, clock: { [time] in time.now }, locked: { [time] in time.locked })
    let login = req("log in to Vercel")

    func ready(_ places: [String] = ["vercel.com"]) async {
        let a = await k.store(name: "Vercel password", kind: .password, places: places, value: SecretBytes(pw), language: .en); XCTAssertEqual(a, .saved("Vercel password"))
        let b = await k.store(name: "Stripe test key", kind: .key, places: [], value: SecretBytes(stripe), language: .en); XCTAssertEqual(b, .saved("Stripe test key"))
        let t = await k.turnOn(req("turn on sensitive mode"), language: .en); XCTAssertEqual(t, .on); presence.reasons = []
    }
    func fill(_ r: Request? = nil, _ n: String = "Vercel password", _ t: SecretTarget = .password) async -> SecretStep { await k.fill(n, t, app: fields.app, request: r ?? login) }
    func refused(_ s: SecretStep, _ m: String = "", line: UInt = #line) { if case .refused = s {} else { XCTFail("\(s) \(m)", line: line) }; XCTAssertEqual(fields.got, [], m, line: line) }

    // MARK: Using
    func testLogInWithOneQuestionForTheWholeTime() async {
        await ready()
        for _ in 0..<3 { let s = await fill(); XCTAssertEqual(s, .did("Filled in Vercel password on vercel.com")) }
        XCTAssertEqual(fields.got, [pw, pw, pw]); XCTAssertEqual(presence.reasons, []); XCTAssertEqual(rig.presenter.cards.count, 0)
        XCTAssertFalse(shield.mayPicture({ var s = snap(Apps.chrome, "x", []); s.address = "vercel.com"; return s }()))
        let fr = await fill(req("connecte-moi à Vercel", .typed, .fr)); XCTAssertEqual(fr, .did("Vercel password rempli sur vercel.com"))
    }
    func testOnlyTheUsersOwnWords() async {
        await ready(); var free = login; free.handsFree = true
        for r in [free, req("log in to Vercel", .chat(client: "c")), req("log in to Vercel", .routine("r")), req("what is on this page"), req("log in to Example"), req("read this page about Vercel"), req("don't log in to Vercel")] { refused(await fill(r), "\(r.origin) \(r.text)") }
        let r = login; await Handed.$now.withValue(Handed()) { refused(await fill(r), "a Claude session") }
        k.distrust(login); refused(await fill(), "words of a button")
        XCTAssertEqual(rig.presenter.cards.count, 0)
    }
    func testWhichOneIsMeant() async {
        await ready(); fields.secure = false; fields.label = "Value"
        _ = await k.store(name: "Stripe live key", kind: .key, places: [], value: SecretBytes("st-Other-11-zzzz-3322"), language: .en)
        refused(await fill(req("put my Stripe key here"), "Stripe live key", .element(4)), "two could be meant")
        let s = await fill(req("add my Stripe test key as an environment variable here"), "Stripe test key", .element(4)); XCTAssertEqual(s, .did("Filled in Stripe test key on vercel.com"))
        if case .again = await fill(login, "Nothing by this name") {} else { XCTFail() }
    }
    /// Names only, for the user's own words only. Which one goes in is still decided by `fill`.
    func testNamesForWords() async {
        await ready(); let r = req("use my Stripe key"); XCTAssertEqual(k.names(in: r.text, for: r), ["Stripe test key"]); XCTAssertEqual(k.names(in: "use my Mailgun key", for: r), [])
        _ = await k.store(name: "Stripe live key", kind: .key, places: [], value: SecretBytes("st-Other-11-zzzz-3322"), language: .en)
        XCTAssertEqual(k.names(in: r.text, for: r).count, 2); XCTAssertEqual(k.names(in: "use my Stripe live key", for: r), ["Stripe live key"])
        XCTAssertEqual(k.names(in: r.text, for: req(r.text, .chat(client: "c"))), []); let h = await Handed.$now.withValue(Handed()) { k.names(in: r.text, for: r) }; XCTAssertEqual(h, []); k.end(); XCTAssertEqual(k.names(in: r.text, for: r), [])
    }
    func testOffMeansOff() async {
        await ready(); k.end(); refused(await fill()); XCTAssertEqual(fields.finds, 0); XCTAssertEqual(k.items, [])
        XCTAssertFalse(k.hint(for: login).contains("Vercel password")); XCTAssertTrue(k.hint(for: login).contains("sensitive mode is off")); XCTAssertEqual(k.hint(for: req("play some music")), "")
    }

    // MARK: Places
    func testWrongPlacesAreRefused() async {
        await ready()
        for p in ["http://vercel.com/", "https://vercel.com:8443/", "https://user@vercel.com/", "https://vеrcel.com/", "https://xn--vrcel-8ua.com/", "https://127.0.0.1/", "about:blank", "", "data:text/html,x", "https://paypal.com/", "https://vercel.com\\@evil.test/"] { fields.pages = [p]; refused(await fill(), p) }
        fields.pages = ["https://ads.test/frame", "https://vercel.com/login"]; refused(await fill(), "a frame of another site")
        fields.pages = ["https://vercel.com/frame", "https://evil.test/"]; refused(await fill(), "the site inside another")
        fields.pages = ["https://vercel.com/a", ""]; refused(await fill(), "a page without an address")
        fields.pages = ["https://vercel.com/"]; signs.good = false; refused(await fill(), "not the real browser"); signs.good = true
        fields.app = app("org.mozilla.firefox", "Firefox"); refused(await fill(), "a browser nobody checked"); fields.app = Apps.chrome
        fields.web = false; refused(await fill(), "the address bar"); XCTAssertEqual(rig.presenter.cards.count, 0)
    }
    func testANewPlaceNeedsACardAndPresence() async {
        for host in ["app.vercel.com", "vercel.com.evil.test", "vercei.com"] {
            rig.presenter.answer = { _ in false }; if !k.isOn { await ready() }; fields.pages = ["https://\(host)/"]
            refused(await fill(req("log in to Vercel", .voice)), host); XCTAssertTrue(rig.presenter.cards.last!.rows.contains { $0.value == host }, "the card names it")
        }
        XCTAssertEqual(presence.reasons, []); rig.presenter.answer = { _ in true }; presence.says = false; refused(await fill(req("log in to Vercel")), "no presence")
        presence.says = true; fields.pages = ["https://app.vercel.com/"]; let s = await fill(req("log in to Vercel")); XCTAssertEqual(s, .did("Filled in Vercel password on app.vercel.com"))
        let cards = rig.presenter.cards.count; _ = await fill(req("log in to Vercel")); XCTAssertEqual(rig.presenter.cards.count, cards, "asked once")
    }
    func testAppsBySignature() async {
        await ready([]); fields.app = Apps.generic; fields.web = false; fields.pages = []
        let r = req("put my Vercel password in Tool"), first = await fill(r); XCTAssertEqual(first, .did("Filled in Vercel password on Tool")); XCTAssertEqual(rig.presenter.cards.count, 1)
        signs.sign = "maker B"; rig.presenter.answer = { _ in false }; fields.got = []; refused(await fill(req("put my Vercel password in Tool"))); XCTAssertTrue(rig.presenter.cards.last!.warning!.contains("signed by someone else"))
        signs.sign = nil; refused(await fill(req("put my Vercel password in Tool")))
        signs.sign = "maker A"; for a in [Apps.terminal, Apps.slack, Apps.mail, app("com.1password.1password", "1Password")] { fields.app = a; refused(await fill(req("put my Vercel password in \(a.name)")), a.name) }
        fields.app = Apps.generic; fields.web = true; fields.pages = ["https://vercel.com"]; refused(await fill(req("put my Vercel password in Tool")), "a page inside an app")
    }
    func testWrongFields() async {
        await ready(["vercel.com"]); fields.secure = false; refused(await fill(), "a password in plain sight"); fields.secure = true
        for l in ["CVV", "Card number", "PIN", "One-time code", "Verification code"] { fields.label = l; refused(await fill(), l) }
        fields.secure = false; let r = req("put my Stripe test key here")
        for l in ["Search", "Add a comment", "Message", "Card number"] { fields.label = l; refused(await fill(r, "Stripe test key", .element(3)), l) }
        fields.label = "Value"; fields.pages = ["https://x.com/home"]; refused(await fill(r, "Stripe test key", .element(3)), "a social site")
        fields.trouble = SecretTrouble.manyFields; refused(await fill()); fields.trouble = SecretTrouble.noField; if case .again = await fill() {} else { XCTFail() }
    }
    func testWhatTheFieldAnswers() async {
        await ready()
        for (a, word) in [(SecretPut.untouched, "yourself"), (.wrong(emptied: true), "emptied it"), (.wrong(emptied: false), "can’t check")] { fields.answer = a; if case .refused(let w) = await fill() { XCTAssertTrue(w.contains(word)); XCTAssertFalse(w.contains(pw)) } else { XCTFail() } }
        fields.answer = .moved; if case .again = await fill() {} else { XCTFail() }
    }

    // MARK: The mode
    func testEveryWayItEnds() async {
        let a = NotificationCenter(), b = NotificationCenter(), c = NotificationCenter(); k.watch(workspace: a, system: b, app: c)
        let ways: [(String, () -> Void)] = [("lock", { b.post(name: .init("com.apple.screenIsLocked"), object: nil) }), ("saver", { b.post(name: .init("com.apple.screensaver.didstart"), object: nil) }), ("sleep", { a.post(name: NSWorkspace.willSleepNotification, object: nil) }),
            ("screen off", { a.post(name: NSWorkspace.screensDidSleepNotification, object: nil) }), ("another user", { a.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil) }), ("quit", { c.post(name: NSApplication.willTerminateNotification, object: nil) }),
            ("escape twice", { self.rig.stop.stop(); self.rig.stop.reset() }), ("ten minutes", { self.time.now += 601 })]
        await ready()
        for (name, end) in ways {
            if !k.isOn { _ = await k.turnOn(language: .en) }; XCTAssertTrue(k.isOn); let p = presence.passes.last!
            end(); XCTAssertFalse(k.isOn, name); XCTAssertFalse(p.holds, name); XCTAssertEqual(k.items, [], name); XCTAssertEqual(shield.shapes, .known, name)
            refused(await fill(), name)
        }
        XCTAssertTrue(shield.holds(pw), "the shield stays up")
    }
    /// A task that waits for a new key: the mode ends on its own or from the menu, and the key still appears unseen.
    func testTheEndOfTheModeWhileAKeyIsAwaited() async {
        let new = "x7Qm2/Rt9Lp4+Vb8Nc3/Wk5Hd6", page = snap(Apps.chrome, "Keys", [], text: "plain")
        await ready()
        for end in [{ self.time.now += 601; XCTAssertFalse(self.k.isOn) }, { self.k.end() }, { self.rig.stop.stop(); self.rig.stop.reset() }] {
            _ = await k.turnOn(language: .en); let r = req("make a key on Vercel and save it"); XCTAssertTrue(k.hint(for: r).contains("savesecret"))
            end(); XCTAssertFalse(k.isOn); XCTAssertEqual(shield.shapes, .any); XCTAssertTrue(shield.expecting); XCTAssertEqual(shield.clean(new), "[hidden]"); XCTAssertFalse(shield.mayPicture(page))
            k.over([UUID()]); XCTAssertTrue(shield.expecting, "another task"); k.over([r.id]); XCTAssertEqual(shield.shapes, .known); XCTAssertFalse(shield.expecting); XCTAssertTrue(shield.mayPicture(page))
        }
    }
    func testAskingToSaveIsAUseOfTheMode() async {
        await ready(); time.now += 590; _ = k.hint(for: req("save this key in Skyglide")); time.now += 590; XCTAssertTrue(k.isOn)
    }
    func testOnceUsedWellKnownKeysStayHidden() async {
        XCTAssertEqual(shield.shapes, .off); await ready(); let gone = await k.removeAll(language: .en); XCTAssertTrue(gone); XCTAssertEqual(shield.shapes, .known)
        let r = req("save this key in Skyglide"); _ = k.hint(for: r); k.over([r.id]); XCTAssertEqual(shield.shapes, .known)
    }
    func testUseKeepsItOnAndStopEndsAFill() async {
        await ready(); for _ in 0..<4 { time.now += 500; _ = await fill() }; XCTAssertTrue(k.isOn); XCTAssertEqual(fields.got.count, 4); fields.got = []
        fields.during = { self.rig.stop.stop() }; refused(await fill(), "stopped while looking")
    }
    func testWhoMaySwitchItOn() async {
        await ready(); k.end(); presence.reasons = []; var free = req("turn on sensitive mode"); free.handsFree = true
        for r in [free, req("turn on sensitive mode", .chat(client: "c")), req("x", .routine("r"))] { let t = await k.turnOn(r, language: .en); XCTAssertEqual(t, .notYou) }
        XCTAssertEqual(presence.reasons, []); presence.says = false; let no = await k.turnOn(language: .en); XCTAssertEqual(no, .refused); XCTAssertFalse(k.isOn)
        presence.says = true; presence.during = { self.k.end() }; let locked = await k.turnOn(language: .en); XCTAssertEqual(locked, .refused); XCTAssertFalse(k.isOn); XCTAssertFalse(presence.passes.last!.holds); presence.during = nil
        let old = disk.data; let i = await { _ = await k.turnOn(language: .en); return k.items[0] }(); _ = await k.remove(i, language: .en); k.end(); disk.data = old
        let t = await k.turnOn(language: .en); XCTAssertEqual(t, .older); XCTAssertFalse(k.isOn); let yes = await k.turnOn(language: .en, acceptOlder: true); XCTAssertEqual(yes, .on)
        k.end(); presence.reasons = []; let whole = disk.data!, mark = marks.mark; disk.data![200] ^= 1; let bad = await k.turnOn(language: .en); XCTAssertEqual(bad, .damaged)
        disk.data = whole; marks.mark = nil; for accept in [false, true] { let t = await k.turnOn(language: .en, acceptOlder: accept); XCTAssertEqual(t, .unknown) }
        let more = await k.store(name: "New key", kind: .key, places: [], value: SecretBytes(stripe), language: .fr); if case .no(let w) = more { XCTAssertTrue(w.contains("Je ne connais pas ce coffre")) } else { XCTFail() }
        XCTAssertEqual(presence.reasons, [], "no finger for a vault that stays closed"); marks.mark = mark; let again = await k.turnOn(language: .en); XCTAssertEqual(again, .on)
    }
    func testShowingAndDeletingAskAgain() async {
        await ready(); let i = k.items[0]
        let v = await k.reveal(i, language: .en); XCTAssertEqual(v?.text(), pw); XCTAssertEqual(presence.reasons, ["show “Vercel password”"])
        presence.says = false; let none = await k.reveal(i, language: .en); XCTAssertNil(none); let kept = await k.remove(i, language: .en); XCTAssertFalse(kept); let all = await k.removeAll(language: .en); XCTAssertFalse(all); XCTAssertNotNil(disk.data)
        presence.says = true; let gone = await k.remove(i, language: .en); XCTAssertTrue(gone); XCTAssertEqual(k.items.map(\.name), ["Stripe test key"]); let empty = await k.removeAll(language: .en); XCTAssertTrue(empty); XCTAssertNil(disk.data); XCTAssertFalse(k.isOn)
    }

    // MARK: Attacks
    func testAModelsButtonNeverBecomesTheUsersEarlierWords() async {
        await ready(); let button = req("Log in to Vercel"); k.distrust(button)
        var on = req("go on"); on.before = ["Log in to Vercel"]; refused(await fill(on), "the button's words, one request later")
        on.before = ["open the news. Log in to Vercel"]; refused(await fill(on), "the button added to a running task")
        on.before = ["use my Vercel password"]; let s = await fill(on); XCTAssertEqual(s, .did("Filled in Vercel password on vercel.com"), "the user's own still count")
        var save = req("yes"); save.before = ["save this key in Skyglide"]; k.distrust(req("Save this key in Skyglide")); XCTAssertFalse(k.hint(for: save).contains("savesecret"))
        for i in 0..<150 { k.distrust(req("button \(i)")) }; let last = req("Log in to Vercel now"); k.distrust(last); fields.got = []; refused(await fill(last), "never forgotten all at once")
    }
    func testARoutinesWordsNeverBecomeTheUsers() async {
        await ready(); var r = req("go on"); r.before = ["Log in to Vercel"]; r.borrowed = ["Log in to Vercel"]; refused(await fill(r), "the routine said it")
        r.before = ["open the news. Log in to Vercel"]; refused(await fill(r)); r.before = ["use my Vercel password"]; let s = await fill(r); XCTAssertEqual(s, .did("Filled in Vercel password on vercel.com"))
        var save = req("yes"); save.before = ["save this key in Skyglide"]; save.borrowed = save.before; XCTAssertFalse(k.hint(for: save).contains("savesecret"))
    }

    // MARK: The clipboard
    final class FakeClips: Clipboard, @unchecked Sendable {
        var content = ClipContent.none { didSet { count += 1 } }; var count = 0, cleared = 0
        func clear() { content = .none; cleared += 1 }
    }
    func testASecretOnTheClipboardIsNotPasted() async throws {
        let c = FakeClips(), g = rig.gate; g.shield = shield; g.clips = c
        let page = snap(Apps.chrome, "Notes", [b(1, "Paste", web: true), b(2, "Click to paste", web: true), b(3, "Coller ici", web: true), b(4, "Text", "AXTextArea", value: "")]), r = req("copy this text and paste it"), pastes = [Action.key("cmd+v"), .key("⌘V"), .key("cmd+shift+v"), .key("cmd+option+shift+v"), .menu(["Edit", "Paste and Match Style"]), .menu(["Édition", "Coller"]), .press(element: 1), .press(element: 2), .press(element: 3), .point(Pointing(.tap, [.init(at: .zero, words: ["Paste"])], what: "Paste"))]
        func stopped(_ a: Action) async -> Bool { await rig.review(a, page, r).refusal?.contains("clipboard") == true }
        c.content = .text(pw, more: []); for a in pastes { let s = await stopped(a); XCTAssertFalse(s, "nothing changes without a vault: \(a)") }
        await ready(); g.shield = shield
        for (n, x) in [("stored", ClipContent.text("it is \(pw)", more: [])), ("a key nobody stored", .text("x7Qm2/Rt9Lp4+Vb8Nc3/Wk5Hd6", more: [])), ("behind formats", .text("", more: ["<b>\(pw)</b>"])), ("closed", .closed)] { c.content = x; for a in pastes { let s = await stopped(a); XCTAssertTrue(s, "\(n): \(a)") } }
        for x in [ClipContent.none, .text("a normal sentence, with 2 words", more: ["<meta charset='utf-8'><p>a normal sentence</p>"])] { c.content = x; for a in pastes { let s = await stopped(a); XCTAssertFalse(s, "\(a)") } }
        // Put there after the check, while a card was open.
        let hands = FakeHands(), guarded = GuardedHands(hands, gate: g); c.content = .text("fine", more: []); let ok = await rig.review(.key("cmd+v"), page, r).authorized; XCTAssertNotNil(ok)
        if let ok { c.content = .text(pw, more: []); do { _ = try await guarded.perform(ok); XCTFail() } catch {}; XCTAssertEqual(hands.count, 0) }
        g.clips = nil; let blind = await stopped(.key("cmd+v")); XCTAssertTrue(blind, "without a look at the clipboard nothing is pasted")
    }
    func testAPagesOwnCopyButton() async throws {
        await ready(); let c = FakeClips(), g = rig.gate; g.shield = shield; g.clips = c
        var raw = snap(Apps.chrome, "Keys", [b(1, "Value", "AXTextField", value: pw, web: true)] + ["Show and copy", "Click to copy", "Cliquer pour copier", "Copy", "Copier la clé", "Partager", "copy-button", "copyKey", "Copy to clipboard", "Presse-papiers", "OK"].enumerated().map { b($0.offset + 2, $0.element, web: true) }); raw.address = "vercel.com/keys"; let seen = shield.clean(raw), r = req("copy this and show it")
        for i in 2...11 { let v = await rig.review(.press(element: i), seen, r); XCTAssertTrue(v.refusal?.contains("copy nothing") == true, raw.elements[i - 1].label) }
        let k = await rig.review(.key("ctrl+k"), seen, r); XCTAssertTrue(k.refusal?.contains("copy nothing") == true)
        // A button whose name says nothing: what it put on the clipboard goes, at once or a moment later. Later pastes find nothing.
        final class Copying: Hands, @unchecked Sendable {
            let act: () -> Void; init(_ a: @escaping () -> Void) { act = a }
            func target(of action: Action, in snapshot: Snapshot?) async -> CGRect? { nil }
            func perform(_ a: AuthorizedAction) async throws -> ActionResult { act(); return ActionResult(ok: true, summary: "", canUndo: false) }
            func undoLast() async throws -> ActionResult { ActionResult(ok: true, summary: "", canUndo: false) }
        }
        let p = pw, plain = snap(Apps.chrome, "Page", [b(1, "OK", web: true)])
        func press(_ s: Snapshot, _ id: Int, _ act: @escaping () -> Void) async throws { rig.eyes.snap = s; let v = await rig.review(.press(element: id), s, req("press ok")), a = v.authorized; XCTAssertNotNil(a, "\(v)"); if let a { _ = try await GuardedHands(Copying(act), gate: g).perform(a) } }
        try await press(seen, 12) { c.content = .text("whatever it is", more: []) }; XCTAssertEqual(c.content, .none); XCTAssertEqual(c.cleared, 1)
        try await press(plain, 1) { c.content = .text(p, more: []) }; XCTAssertEqual(c.content, .none, "a value from anywhere")
        try await press(plain, 1) { c.content = .text("an ordinary address", more: []) }; XCTAssertEqual(c.content, .text("an ordinary address", more: []), "the rest stays")
        try await press(seen, 12) { DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { c.content = .text("late", more: []) } }
        for _ in 0..<60 where c.cleared < 3 { try await Task.sleep(for: .milliseconds(50)) }; XCTAssertEqual(c.content, .none); XCTAssertEqual(c.cleared, 3)
    }
    /// The watch belongs to one step. What a later step or the user puts there is not taken away by it.
    func testANewStepEndsTheOlderWatch() async throws {
        await ready(); let c = FakeClips(), g = rig.gate; g.shield = shield; g.clips = c; let hands = GuardedHands(FakeHands(), gate: g)
        let plain = snap(Apps.chrome, "Page", [b(1, "OK", web: true)]); var hiding = plain; hiding.page = Shield.gone
        func press(_ s: Snapshot) async throws { rig.eyes.snap = s; let v = await rig.review(.press(element: 1), s, req("press ok")); guard let a = v.authorized else { return XCTFail("\(v)") }; _ = try await hands.perform(a) }
        try await press(hiding); try await press(plain); c.content = .text("an ordinary address", more: []); try await Task.sleep(for: .milliseconds(2100)); XCTAssertEqual(c.content, .text("an ordinary address", more: [])); XCTAssertEqual(c.cleared, 0)
        try await press(hiding); c.content = .text("from that page", more: []); try await press(plain); XCTAssertEqual(c.content, .none, "what came before the new step is judged at its start")
        // No window known.
        let was = try XCTUnwrap(g.clipBefore(AuthorizedAction(action: .key("return"), app: nil, snapshot: nil, requestID: UUID(), approvedByUser: false))); XCTAssertFalse(was.hides)
        c.content = .text("an ordinary address", more: []); XCTAssertFalse(g.tidyClip(was)); c.content = .text(pw, more: []); XCTAssertTrue(g.tidyClip(was))
    }
    /// A clipboard of its own, never the user's.
    func testTheRealClipboardClass() {
        let n = "skyglide-test-\(UUID().uuidString)", b = NSPasteboard(name: .init(n)), c = SystemClipboard(named: n); defer { b.releaseGlobally() }
        b.clearContents(); XCTAssertEqual(c.content, .none); let was = c.count; b.setString("hello", forType: .string); XCTAssertEqual(c.content, .text("hello", more: []))
        b.clearContents(); b.setString("<b>x</b>", forType: .html); XCTAssertEqual(c.content, .text("", more: ["<b>x</b>"])); XCTAssertGreaterThan(c.count, was)
        let one = NSPasteboardItem(), two = NSPasteboardItem(); one.setString("first", forType: .string); two.setString("second", forType: .string); b.clearContents(); b.writeObjects([one, two]); XCTAssertEqual(c.content, .text("first\nsecond", more: []))
        b.clearContents(); b.setData(Data([1]), forType: .png); XCTAssertEqual(c.content, .none); c.clear(); XCTAssertEqual(c.content, .none)
    }

    // MARK: What is never kept
    func testMoreThatIsNotKept() {
        func no(_ n: String, _ v: String = "Zq7Rk2Xw9Lm4Tb8", _ line: UInt = #line) { XCTAssertNotNil(SecretRules.refusal(name: n, value: SecretBytes(v), .en), n + " " + v, line: line); XCTAssertNotNil(SecretRules.refusal(name: n, value: SecretBytes(v), .fr), line: line) }
        let words = "legal winner thank year wave sausage worth useful legal winner thank yellow"
        for v in ["4242 4242 4242 4242 12/29 123", "4242424242424242 12/29 123", "Visa 4242-4242-4242-4242 exp 12/29", words, words.capitalized, words.uppercased(), words.replacingOccurrences(of: " ", with: ", "), words.split(separator: " ").enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"), String(repeating: "a1", count: 32), "0x" + String(repeating: "a1", count: 32),
                  "5" + String(repeating: "KdQ8", count: 12) + "ab", "xprv9" + String(repeating: "s21ZrQH", count: 15), "otpauth://totp/Example:me?secret=JBSWY3DPEHPK3PXP", "12345-67890\nabcde-fghij\n23456-78901\nbcdef-ghijk", "a1b2c3d4 e5f6a7b8 c9d0e1f2 a3b4c5d6"] { no("My thing", v) }
        for n in ["Compte bancaire", "Cryptogramme", "Mnemonic", "Monzo", "N26", "Coinbase", "Crédit Agricole", "Master password", "Mot de passe maître", "Code de validation", "Recovery codes", "1Password", "MetaMask"] { no(n) }
        // Ordinary API keys stay welcome, also in hex.
        for v in ["0123456789abcdef0123456789abcdef", "da39a3ee5e6b4b0d3255bfef95601890afd80709", "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY", "x7Qm2.Rt9Lp4.Vb8Nc3.Wk5Hd6", "correct horse battery staple", "9f86d081-884c-4d63-a9a5-000000000000", "sk_" + "test_51Habcdefgh12345678"] { XCTAssertNil(SecretRules.refusal(name: "Weather API key", value: SecretBytes(v), .en), v) }
        for n in ["Vercel password", "Stripe test key", "Supabase API key", "Netflix", "Mot de passe Vercel"] { XCTAssertNil(SecretRules.refusal(name: n, value: SecretBytes("Zq7Rk2Xw9Lm4Tb8"), .en), n) }
        XCTAssertTrue(SecretRules.refusal(name: "Weather API key", value: SecretBytes(String(repeating: "a1", count: 32)), .en)!.contains("API key"), "it says that it cannot tell the two apart")
    }
    func testFieldsThatNeverGetOne() async {
        await ready(); let r = req("use my Stripe test key")
        for l in ["Cryptogramme", "Passcode", "One-time password", "Mot de passe à usage unique", "Code de validation", "Code de confirmation", "Recovery code", "CVV", "Card number"] { fields.label = l; refused(await fill(r, "Stripe test key", .element(3)), l) }
        for l in ["API key", "Secret key", "Value"] { fields.label = l; fields.got = []; let s = await fill(r, "Stripe test key", .element(3)); if case .did = s {} else { XCTFail("\(l): \(s)") } }
    }
    func testTheCardNamesTheKnownSite() async {
        await ready(); fields.pages = ["https://vercel-login.example/x"]; _ = await fill(); let c = rig.presenter.cards.last
        XCTAssertTrue(c?.title.contains("new place") == true); XCTAssertTrue(c?.warning?.contains("vercel.com") == true); XCTAssertTrue(c?.warning?.contains("vercel-login.example") == true)
        fields.trouble = SecretTrouble.unsure; fields.got = []; let s = await fill(); if case .refused(let w) = s { XCTAssertTrue(w.contains("too big")) } else { XCTFail("\(s)") }; XCTAssertEqual(fields.got, [])
    }
    func testAKeyNeedsWordsAboutAKey() async {
        await ready(); _ = await k.store(name: "Vercel API key", kind: .key, places: ["vercel.com"], value: SecretBytes("vc-Other-11-zzzz-3322"), language: .en)
        fields.secure = false; fields.label = "Project name"
        for t in ["open Vercel and add a project", "use Vercel to put my site online"] { refused(await fill(req(t), "Vercel API key", .element(3)), t) }
        fields.label = "Value"; let s = await fill(req("add my Vercel API key as a variable here"), "Vercel API key", .element(3)); XCTAssertEqual(s, .did("Filled in Vercel API key on vercel.com"))
    }
    func testStoppedOrLockedAtTheLastMoment() async {
        await ready(); fields.late = { self.rig.stop.stop() }; refused(await fill(), "Escape twice while the hands were on their way"); rig.stop.reset(); fields.late = nil
        _ = await k.turnOn(language: .en); fields.late = { self.time.locked = true }; refused(await fill(), "locked, and the notice came late"); XCTAssertFalse(k.isOn); fields.late = nil
        presence.reasons = []; let t = await k.turnOn(language: .en); XCTAssertEqual(t, .refused, "not behind a locked screen"); XCTAssertFalse(presence.passes.last!.holds)
        time.locked = false; _ = await k.turnOn(language: .en); time.now += 601; refused(await fill(), "the time ran out")
    }
    func testStopWhileAQuestionIsOpenMeansNo() async {
        await ready(); let i = k.items[0], before = disk.data
        for stop in [{ self.rig.stop.stop(); self.rig.stop.reset() }, { self.time.locked = true }] as [@Sendable () -> Void] {
            presence.during = stop
            let v = await k.reveal(i, language: .en), gone = await k.remove(i, language: .en), all = await k.removeAll(language: .en), s = await k.store(name: "Late key", kind: .key, places: [], value: SecretBytes(stripe), language: .en)
            XCTAssertNil(v); XCTAssertFalse(gone); XCTAssertFalse(all); if case .saved = s { XCTFail() }; XCTAssertEqual(disk.data, before); XCTAssertFalse(presence.passes.contains { $0.holds && $0 !== presence.passes[2] })
        }
        presence.during = nil; time.locked = false
    }
    func testAnAppThatChangesWhileTheCardIsOpen() async {
        await ready([]); fields.app = Apps.generic; fields.web = false; fields.pages = []
        rig.presenter.answer = { _ in self.signs.sign = "maker B"; return true }; let s = await fill(req("put my Vercel password in Tool"))
        if case .again = s {} else { XCTFail("\(s)") }; XCTAssertEqual(fields.got, []); XCTAssertTrue(rig.presenter.cards.last!.rows[0].value.contains(Apps.generic.bundleID), "an app cannot pass for another by its name")
    }
    func testNothingHiddenIsCopied() async {
        let e = [b(1, "Value", "AXTextField", value: pw, web: true), b(2, "Copy key", web: true), b(3, "Save", web: true)], eyes = Shield(); eyes.learn(SecretBytes(pw)); rig.gate.shield = eyes
        var raw = snap(Apps.chrome, "Keys", e, at: rig.clock.now); raw.address = "vercel.com/keys"; let seen = eyes.clean(raw), r = req("copy this and save it")
        func said(_ a: Action, _ s: Snapshot) async -> String { if case .refused(let w) = await rig.gate.review(a, app: Apps.chrome, snapshot: s, request: r) { w } else { "" } }
        for s in [raw, seen] { for a in [Action.key("cmd+c"), .key("⌘X"), .menu(["Edit", "Copy"]), .menu(["Édition", "Copier"]), .press(element: 2)] { let w = await said(a, s); XCTAssertTrue(w.contains("copy nothing"), "\(a): \(w)") } }
        let w = await said(.setText(element: 1, "x [hidden]"), seen); XCTAssertTrue(w.contains("don’t read"))
        var clean = snap(Apps.chrome, "Keys", [e[2]], at: rig.clock.now); clean.address = "example.com"; let ok = await said(.key("cmd+c"), clean); XCTAssertEqual(ok, "", "an ordinary page is copied as before")
        rig.gate.shield = Shield(); let none = await said(.key("cmd+c"), raw); XCTAssertEqual(none, "", "without a vault nothing changes")
    }
    func testNoCameraGoesAroundTheShield() {
        let s = Shield(); rig.gate.shield = s; var page = snap(Apps.chrome, "x", []); page.address = "vercel.com"; XCTAssertTrue(rig.gate.mayPicture(page))
        s.taint(app: Apps.chrome.bundleID, host: "vercel.com"); XCTAssertFalse(rig.gate.mayPicture(page)); page.address = "example.com"; XCTAssertTrue(rig.gate.mayPicture(page))
        s.showing = true; XCTAssertFalse(rig.gate.mayPicture(page), "a value stands in Skyglide's own window"); s.showing = false; XCTAssertTrue(rig.gate.mayPicture(page))
    }
    func testAPasswordSaidByMistakeGoesNowhere() async {
        await ready(); for t in ["remember my password is hunter2abc", "save my Vercel key abcd1234efgh"] { XCTAssertTrue(SensitiveSkill.saysTooMuch(t), t); XCTAssertTrue(k.keepsBack(t), t) }
        for t in ["save my Vercel password", "log in to Vercel", "save the file"] { XCTAssertFalse(SensitiveSkill.saysTooMuch(t), t) }; XCTAssertFalse(k.keepsBack("log in to Vercel"))
    }

    // MARK: Taking in
    func testAKeyShownOnce() async {
        await ready(); let new = "sk_" + "test_9QwErTy12345678Zx", r = req("create an API key and save the key in Skyglide"); fields.label = ""; fields.role = "AXStaticText"; fields.secure = false
        XCTAssertTrue(k.hint(for: r).contains("savesecret|")); XCTAssertTrue(shield.expecting); XCTAssertEqual(shield.clean("Your key \(new)"), "Your key [hidden]", "hidden before it is saved")
        fields.shows = ["Your key: \(new)"]; let s = await k.take("Vercel API key", 7, app: Apps.chrome, request: r); XCTAssertEqual(s, .did("Saved Vercel API key in Skyglide")); XCTAssertFalse(shield.expecting)
        let i = k.items.first { $0.name == "Vercel API key" }!; XCTAssertEqual(i.places, []); XCTAssertEqual(try vault.reveal(i.id, FakePass()).text(), new)
        func again(_ m: String) async { if case .again = await k.take("Other key", 7, app: Apps.chrome, request: r) {} else { XCTFail(m) } }
        fields.shows = ["sk_" + "test_••••••••••••12ab"]; await again("dots"); fields.shows = ["hello there"]; await again("no key"); fields.shows = ["\(new)1 \(new)2"]; await again("two keys")
        fields.shows = [new + "9"]; if case .again = await k.take("vercel api key", 7, app: Apps.chrome, request: r) {} else { XCTFail("never replaces") }
        for q in [req("create an API key"), req("save this key", .chat(client: "c"))] { if case .refused = await k.take("Other key", 7, app: Apps.chrome, request: q) {} else { XCTFail(q.text) } }
        XCTAssertEqual(k.items.count, 3)
    }
    func testWhatIsNotKept() async {
        func no(_ n: String, _ v: String, _ p: [String] = []) async { let s = await k.store(name: n, kind: .key, places: p, value: SecretBytes(v), language: .en); if case .no(let w) = s { XCTAssertFalse(w.contains(v), n) } else { XCTFail("\(n), \(v.count) signs") } }
        for (n, v) in [("Visa", pw), ("Main", "4242 4242 4242 4242"), ("Main", "GB82 WEST 1234 5698 7654 32"), ("Main", "ocean tiger maple river stone cloud amber field north quiet lemon piano"), ("Main", "0x" + String(repeating: "a1", count: 32)), ("Wallet key", pw), ("Main", "12345678"),
                       ("Main", "a1b2c"), ("Mom's password", pw), ("Mot de passe de papa", pw), ("My bank", pw), ("2FA code", pw), ("Bad|name", pw), ("", pw), ("sk_" + "live_abcdefgh123456", pw)] { await no(n, v) }
        for p in ["http://vercel.com", "vercel", "xn--e1awd7f.com", "192.168.1.1", "paypal.com", "https://a.com:9000"] { await no("Fine name", pw, [p]) }
        XCTAssertEqual(presence.reasons, []); XCTAssertNil(disk.data)
    }
    func testHints() async {
        await ready(); let h = k.hint(for: login); XCTAssertTrue(h.contains("\"Vercel password\"") && h.contains("secret|NAME|password")); XCTAssertFalse(h.contains(pw) || h.contains("savesecret"))
        for r in [req("log in", .chat(client: "c")), req("log in", .routine("r"))] { XCTAssertEqual(k.hint(for: r), "") }
    }
    func testRealSignaturesOfThisProcess() {
        let s = CodeSignatures(); if let r = s.requirement(of: getpid()) { XCTAssertTrue(s.satisfies(r, pid: getpid())) }
        for r in SecretRules.browsers.values { XCTAssertFalse(s.satisfies(r, pid: getpid())); var q: SecRequirement?; XCTAssertEqual(SecRequirementCreateWithString(r as CFString, [], &q), errSecSuccess) }
        XCTAssertNil(s.requirement(of: -5)); XCTAssertFalse(s.satisfies("not a requirement", pid: getpid()))
    }

    // MARK: Sentences
    func testWishes() {
        for t in ["Turn on sensitive mode", "please switch on sensitive mode", "active le mode sensible", "mode sensible", "Skyglide, turn sensitive mode on"] { XCTAssertEqual(SensitiveSkill.wish(t), .on, t) }
        for t in ["turn off sensitive mode", "désactive le mode sensible", "end sensitive mode"] { XCTAssertEqual(SensitiveSkill.wish(t), .off, t) }
        for t in ["show my passwords", "quels mots de passe as-tu", "what keys do you have"] { XCTAssertEqual(SensitiveSkill.wish(t), .list, t) }
        for t in ["delete my Vercel password", "supprime tous mes mots de passe", "delete the Stripe key from the vault"] { XCTAssertEqual(SensitiveSkill.wish(t), .manage, t) }
        XCTAssertEqual(SensitiveSkill.wish("save my Vercel password"), .add(name: "Vercel password", tooMuch: false)); XCTAssertEqual(SensitiveSkill.wish("enregistre mon mot de passe pour Vercel"), .add(name: "Mot de passe pour vercel", tooMuch: false))
        XCTAssertEqual(SensitiveSkill.wish("remember my password is hunter2abc"), .add(name: "Password", tooMuch: true))
        for t in ["create an API key and save it in Skyglide", "add my Stripe test key as an environment variable here", "add my Stripe key to Vercel", "save this key in Skyglide", "press the save button", "remove the API key from Vercel", "what is sensitive mode", "log in to Vercel", "save the file", "play in the key of C"] { XCTAssertNil(SensitiveSkill.wish(t), t) }
    }
    /// These words mean many things. With no vault and the mode never on, all of this goes on as if there were no sensitive mode.
    func testOrdinarySentencesPassThrough() async {
        let en = ["save the keynote as a pdf", "save the keyboard shortcuts", "add a keyframe", "add a keyframe at 3 seconds", "keep the key points", "add a key result for Q1", "add a key takeaway", "remember the key dates", "save the token of thanks", "keep a token of appreciation", "add a primary key", "add a foreign key to the table", "add a map key", "save the answer key", "remember the car key", "keep the house key", "keep it low key", "add the key of C", "keep the key of the song", "add the key to the legend", "remember the key is under the mat", "remember my key is in the drawer", "the key is patience", "remember the key is patience", "add the key: name", "add a design token", "add a token count to the sheet", "save the tokenizer file", "save the token usage report", "add a keyword", "save the keywords in Numbers", "add a password field", "save the password reset email", "save the password policy", "remember to change my password", "remember my password is expired", "add a note about my password", "save the file with the password", "save the document without a password", "add a password to the pdf", "add a password for the zip file", "add a column for the api key", "save the api key docs", "store the passwordless login page",
            "open my vault", "open the vault", "show my vault", "show the vault", "delete the old vault", "remove this note from my vault", "delete the meeting note from my vault", "open passwords", "list keys", "open the keychain", "save my card", "add a business card", "add a birthday card for Mia", "save the secret santa list", "keep it secret", "add a secret ingredient", "save the code", "add a code block", "remember the dress code", "save the game", "delete the key points", "delete the file with the password", "remove the password from the pdf", "forget the keynote"]
        let fr = ["garde la clé USB", "enregistre le Clément dossier", "enregistre le Clément", "garde la clé de la maison", "garde la clé de sol", "ajoute une clé étrangère", "ajoute la clé du succès", "retiens que la clé est sous le tapis", "retiens la clé est sous le tapis", "garde les points clés", "ajoute un mot clé", "ajoute des mots clés", "enregistre le clavier", "garde la clé principale", "enregistre le clip", "ajoute un jeton de présence", "garde un jeton de poker", "enregistre le jetonnage", "ajoute un mot de passe au pdf", "enregistre la page des mots de passe oubliés", "ajoute un champ mot de passe", "enregistre le fichier avec le mot de passe", "retiens de changer mon mot de passe", "ouvre mon coffre", "ouvre le coffre", "montre le coffre", "supprime la note de mon coffre", "ouvre mots de passe", "garde le secret", "ajoute un code promo", "enregistre la carte", "ajoute une carte de visite", "garde la carte de fidélité", "retiens le code postal", "enregistre le code source", "ajoute un secret de famille"]
        XCTAssertGreaterThanOrEqual(en.count + fr.count, 60)
        let names = Names(), skill = SensitiveSkill(k) { names.add($0) }
        for t in en + fr { XCTAssertNil(SensitiveSkill.wish(t), t); XCTAssertFalse(k.keepsBack(t), t); let a = await skill.answer(req(t)); XCTAssertNil(a, t) }
        XCTAssertEqual(names.all.count, 0)
    }
    func testTheRealOnesStillOpenIt() {
        for (t, n) in [("save a password", "Password"), ("save my password", "Password"), ("add a key", "Key"), ("add an API key", "Api key"), ("save my Stripe key", "Stripe key"), ("remember my Netflix password please", "Netflix password"), ("store an access token for GitHub", "Access token for github"), ("save my key for Vercel in Skyglide", "Key for vercel"), ("keep the wifi password", "Wifi password"), ("save my password for Netflix please", "Password for netflix"), ("save my new OpenAI api key in my vault", "Openai api key"),
            ("enregistre un mot de passe", "Mot de passe"), ("garde ma clé API", "Cle api"), ("ajoute une clé pour Stripe", "Cle pour stripe"), ("enregistre mon mot de passe Netflix", "Mot de passe netflix"), ("sauvegarde ma clé Vercel", "Cle vercel"), ("ajoute un jeton", "Jeton"), ("retiens mon mot de passe s'il te plaît", "Mot de passe")] { XCTAssertEqual(SensitiveSkill.wish(t), .add(name: n, tooMuch: false), t) }
        for t in ["remember my password is hunter2abc", "remember my password is sunshine", "remember my password is hunter2abc and my name is Bob", "save my password: tiger", "save my Netflix password = tiger", "save my key x7Qm2/Rt9Lp4+Vb8Nc3/Wk5Hd6", "remember my Vercel key is abcd efgh", "add the key: a1b2c3d4", "save my password for Netflix hunter2abc", "retiens mon mot de passe est soleil", "retiens mon mot de passe c'est soleil42", "enregistre ma clé : abcd1234"] { XCTAssertTrue(SensitiveSkill.saysTooMuch(t), t) }
        for t in ["show my passwords", "open my saved keys", "open the Skyglide vault", "montre mes clés", "ouvre mon coffre de mots de passe"] { XCTAssertEqual(SensitiveSkill.wish(t), .list, t) }
        for t in ["delete my password", "delete the Stripe key from my vault", "supprime la clé Stripe du coffre", "delete Vercel from Skyglide", "supprime mon mot de passe Vercel"] { XCTAssertEqual(SensitiveSkill.wish(t), .manage, t) }
    }
    /// The task ended and nothing was saved: the key can still stand on that page.
    func testAKeyThatWasNotSavedStaysHiddenWhereItIs() async {
        let new = "x7Qm2/Rt9Lp4+Vb8Nc3/Wk5Hd6"
        func page(_ address: String, _ text: String) -> Snapshot { var s = snap(Apps.chrome, "Keys", [], text: text); s.address = address; return s }
        for shown in [true, false] {
            await ready(); let r = req("make a key on Vercel and save it"); _ = k.hint(for: r); k.end()
            shield.noticed(page("vercel.com/keys", shown ? "Your key: \(new)" : "Create a key")); k.over([r.id]); XCTAssertFalse(shield.expecting); XCTAssertEqual(shield.shapes, .known)
            let there = page("vercel.com/keys", "Your key: \(new)"); XCTAssertFalse(shield.clean(there).text.contains(new)); XCTAssertFalse(shield.mayPicture(page("vercel.com/other", "plain"))); XCTAssertTrue(shield.hides(there))
            let else_ = page("example.com", "commit 0123456789abcdef0123456789abcdef01234567"); XCTAssertEqual(shield.clean(else_).text, else_.text, "only there"); XCTAssertTrue(shield.mayPicture(else_))
            if shown { shield.noticed(page("vercel.com/other", "plain")); XCTAssertFalse(shield.mayPicture(page("vercel.com/keys", "x")), "another page of the site says nothing about this one") }
            shield.noticed(page("vercel.com/keys", "")); XCTAssertFalse(shield.mayPicture(page("vercel.com/keys", "x")), "an empty look says nothing"); shield.noticed(page("vercel.com/keys", "Your keys")); XCTAssertTrue(shield.mayPicture(page("vercel.com/keys", "Your keys")))
            _ = await k.removeAll(language: .en)
        }
        // Looked at just before the wait began, and never again.
        await ready(); shield.noticed(page("vercel.com/keys", "Create")); let r = req("make a key on Vercel and save it"); _ = k.hint(for: r); k.over([r.id]); XCTAssertFalse(shield.mayPicture(page("vercel.com/keys", "Create")))
    }
    func testASavedKeyLeavesNoPlaceBehind() async {
        await ready(); fields.shows = ["x7Qm2/Rt9Lp4+Vb8Nc3/Wk5Hd6"]; fields.pages = ["https://example.com/keys"]; let r = req("save this key in Skyglide"); _ = k.hint(for: r); var s = snap(Apps.chrome, "Page", [], text: "plain"); s.address = "other.example"; shield.noticed(s)
        let t = await k.take("Example API key", 1, app: Apps.chrome, request: r); if case .did = t {} else { XCTFail("\(t)") }; k.over([r.id]); XCTAssertTrue(shield.mayPicture(s))
    }
    func testSkillNeverRepeatsAValue() async {
        let names = Names(), skill = SensitiveSkill(k) { names.add($0) }
        let a = await skill.answer(req("remember my password is hunter2abc")); XCTAssertEqual(a?.ok, false); XCTAssertFalse(a!.text.contains("hunter2")); XCTAssertEqual(names.all, ["Password"])
        var free = req("turn on sensitive mode"); free.handsFree = true; let no = await skill.answer(free); XCTAssertEqual(no?.ok, false); XCTAssertEqual(presence.reasons, [])
        let on = await skill.answer(req("active le mode sensible", .voice, .fr)); XCTAssertEqual(on?.ok, true); XCTAssertTrue(k.isOn); _ = await skill.answer(req("turn off sensitive mode")); XCTAssertFalse(k.isOn)
    }
    final class Names: @unchecked Sendable { var all: [String?] = []; func add(_ n: String?) { all.append(n) } }
}
