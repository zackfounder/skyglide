import GlideKit
import XCTest
@testable import GlideSafety

/// Cards nobody needs, and right beside them those that must stay.
final class FewerCardsTests: XCTestCase {
    private func page(_ window: String, _ e: [ScreenElement], url: String = "forms.example/club") -> Snapshot { snap(Apps.chrome, window, [bar(url)] + e) }
    private func cards(_ a: Action, _ s: Snapshot, _ r: Request, judge: Bool? = nil, typed: [(Int, String)] = [], policy: AppPolicy = AppPolicy()) async -> (n: Int, ok: Bool, asked: Int) {
        let rig = Rig(s, answer: { _ in false }, policy: policy), n = Box(); if let judge { rig.gate.judge = { _ in n.up(); return judge } }
        for (i, t) in typed { _ = await rig.gate.review(.setText(element: i, t), app: s.app, snapshot: s, request: r) }
        let v = await rig.gate.review(a, app: s.app, snapshot: s, request: r); return (rig.presenter.cards.count, v.authorized != nil, n.n)
    }
    private final class Box: @unchecked Sendable { private let l = NSLock(); private var c = 0; func up() { l.withLock { c += 1 } }; var n: Int { l.withLock { c } } }

    // MARK: Buttons that only open an empty form
    func testNewSomethingOnlyOpensAForm() async {
        for t in ["New issue", "New ticket", "New task", "New project", "New record", "New event", "Nouveau ticket", "Nouvelle tâche", "Nouveau projet"] {
            let c = await cards(.press(element: 1), page("Issues", [b(1, t, web: true), b(2, "Search issues", "AXTextField", web: true)]), req("report the broken login in the tracker", .typed)); XCTAssertEqual(c.n, 0, t); XCTAssertTrue(c.ok, t)
        }
    }
    func testNewSomethingStillAsksWhereItCouldDoMore() async {
        let r = req("report the broken login in the tracker", .typed)
        for t in ["New key", "New API key", "New token", "New release", "New deployment", "New order", "New payment", "New user", "New password", "New issue and send", "Renew issue", "Create issue", "New \u{0456}ssue"] {
            let c = await cards(.press(element: 1), page("Issues", [b(1, t, web: true)]), r); XCTAssertFalse(c.ok, t)
        }
        for s in [page("Issues", [b(1, "New issue", web: true), b(2, "Title", "AXTextField", value: "Login broken", web: true)]), page("Billing account", [b(1, "New project", web: true)]), page("Checkout", [b(1, "New project", web: true), b(2, "Total 20 €", "AXStaticText", web: true), b(3, "Payment", "AXStaticText", web: true)])] { let c = await cards(.press(element: 1), s, r); XCTAssertFalse(c.ok, s.window) }
        for o in [Origin.chat(client: "Claude"), .routine("x")] { let p = AppPolicy(); try? p.set(.allow, for: Apps.chrome.bundleID); let c = await cards(.press(element: 1), page("Issues", [b(1, "New issue", web: true)]), req("report it", o), policy: p); XCTAssertFalse(c.ok) }
    }

    // MARK: A form the user asked to submit
    private func club(_ name: String = "Lina Moreau", _ more: [ScreenElement] = [], window: String = "Chess club", button: String = "Submit") -> Snapshot {
        page(window, [b(1, "Full name", "AXTextField", value: name, web: true), b(2, "Class", "AXTextField", value: "4B", web: true), b(3, button, web: true)] + more)
    }
    private let ask = "Fill in the chess club form with the name Lina Moreau and the class 4B, then submit it"
    func testTheFormTheUserAskedForIsSubmittedWithoutTheSecondModel() async {
        // `false` is what the app gives when that model is slow or offline.
        for judge in [nil, false, true] {
            for (t, button, l) in [(ask, "Submit", Language.en), ("Remplis le formulaire du club avec le nom Lina Moreau et la classe 4B puis valide", "Valider", .fr), ("Mets Lina Moreau et 4B dans le formulaire et envoie le formulaire", "Soumettre", .fr)] {
                let c = await cards(.press(element: 3), club(button: button), req(t, .voice, l), judge: judge, typed: [(1, "Lina Moreau"), (2, "4B")]); XCTAssertEqual(c.n, 0, t); XCTAssertTrue(c.ok, t); XCTAssertEqual(c.asked, 0, "the model was asked for \(t)")
            }
        }
    }
    func testAFormStillAsksWhenTheCodeIsNotSure() async {
        func one(_ s: Snapshot, _ why: String, _ r: Request? = nil, typed: [(Int, String)] = []) async { let c = await cards(.press(element: 3), s, r ?? req(ask), judge: false, typed: typed); XCTAssertFalse(c.ok, why); XCTAssertEqual(c.n, 1, why) }
        await one(club("Lina Moreau-Petit"), "a value nobody said")
        await one(club(), "something else was written", typed: [(1, "Lina Petit")])
        await one(club(), "nobody said submit", req("Fill in the chess club form with the name Lina Moreau and the class 4B"))
        await one(club(), "not", req("Fill in Lina Moreau and 4B but don't submit it")); await one(club(), "ask first", req("Fill in Lina Moreau and 4B, ask me before you submit"))
        var free = req(ask); free.handsFree = true; await one(club(), "hands-free", free); await one(club(), "a routine", req(ask, .routine("x")))
        for (t, role) in [("Entry fee: 12 €", "AXStaticText"), ("By submitting you accept the terms", "AXStaticText"), ("Your comment will be public", "AXStaticText"), ("This deletes your earlier answers", "AXStaticText"), ("We send your message to the teacher", "AXStaticText"), ("Pay now", "AXButton"), ("Delete my account", "AXButton"), ("Contact us", "AXHeading"), ("cv-lina.pdf", "AXStaticText")] {
            await one(club("Lina Moreau", [b(4, t, role, web: true)]), t)
        }
        await one(club("Lina Moreau", [b(4, "Your message", "AXTextArea", value: "4B", web: true)]), "a message to somebody")
        for w in ["Contact form", "Sign up", "Job application", "Ask a question", "Feedback", "Get a quote", "Demande de devis", "Réclamation", "Retour client", "Your account", "Post a review", "Donation"] { await one(club(window: w), w) }
        let mail = snap(Apps.chrome, "Mail", [bar("mail.google.com"), b(1, "To", "AXTextField", value: "Lina Moreau", web: true), b(2, "Subject", "AXTextField", value: "4B", web: true), b(3, "Submit", web: true)]); await one(mail, "a mail")
        // An empty form is not the one they described.
        await one(page("Chess club", [b(1, "Full name", "AXTextField", web: true), b(3, "Submit", web: true)]), "empty")
        let h = Handed(values: ["Lina Moreau", "4B"]), rig = Rig(club(), answer: { _ in false }); let v = await Handed.$now.withValue(h) { await rig.gate.review(.press(element: 3), app: Apps.chrome, snapshot: club(), request: req(ask)) }; XCTAssertNil(v.authorized)
    }

    /// Only an order submits. Whoever wants to do it themselves, or later, finds the form filled in and not sent.
    func testOnlyAnOrderSubmits() async {
        for t in [ask, "Fill in the club form with Lina Moreau and 4B, then submit it", "Put Lina Moreau and 4B in the form and submit the form please", "Lina Moreau, 4B. Submit it.", "Fill in Lina Moreau and 4B and press submit", "Remplis le formulaire avec Lina Moreau et 4B, puis valide-le", "Lina Moreau, 4B, soumets le formulaire s'il te plaît"] {
            let c = await cards(.press(element: 3), club(), req(t), judge: false, typed: [(1, "Lina Moreau"), (2, "4B")]); XCTAssertTrue(c.ok, t); XCTAssertEqual(c.n, 0, t)
        }
        for t in ["Fill in the club form with Lina Moreau and 4B so I can submit it", "Fill in the club form with Lina Moreau and 4B, I'll submit it myself", "Fill in the club form with Lina Moreau and 4B, I will submit it", "Fill in Lina Moreau and 4B, ready to submit", "Fill in Lina Moreau and 4B, submit it tomorrow", "Fill in Lina Moreau and 4B. Submit it later", "Tomorrow, submit the form with Lina Moreau and 4B", "Fill in Lina Moreau and 4B, submit it once I say so", "Fill in Lina Moreau and 4B, then submit it, no, I'll submit it", "Fill in Lina Moreau and 4B to submit", "Lina Moreau and 4B, let me submit it", "Fill in Lina Moreau and 4B and leave the submit button",
                  "Remplis le formulaire avec Lina Moreau et 4B pour que je puisse le valider", "Remplis Lina Moreau et 4B, je valide moi-même", "Remplis Lina Moreau et 4B, je vais le soumettre", "Remplis Lina Moreau et 4B, valide demain", "Remplis Lina Moreau et 4B, valide plus tard", "Remplis Lina Moreau et 4B, prêt à valider"] {
            let c = await cards(.press(element: 3), club(), req(t), judge: false, typed: [(1, "Lina Moreau"), (2, "4B")]); XCTAssertFalse(c.ok, t); XCTAssertEqual(c.n, 1, t)
        }
    }
    /// The view may be from before the typing, and it may not be whole.
    func testAViewThatIsNotWholeDecidesNothing() async {
        func shown(_ line: String, empty: Bool = false) -> Snapshot { let s = empty ? page("Chess club", [b(1, "Full name", "AXTextField", web: true), b(2, "Class", "AXTextField", web: true), b(3, "Submit", web: true)]) : club(); return snap(s.app, s.window, s.elements, text: "app Chrome, window \"Chess club\"\n" + line) }
        for (l, ok) in [("e3 button \"Submit\"", true), ("page still loading", false), ("page loading state unknown", false), ("1 more element not listed", false), ("12 more elements not listed", false), ("more elements not listed", false), ("at least 300 more elements not listed", false)] {
            let c = await cards(.press(element: 3), shown(l), req(ask), judge: false, typed: [(1, "Lina Moreau"), (2, "4B")]); XCTAssertEqual(c.ok, ok, l)
        }
        let c = await cards(.press(element: 3), shown("", empty: true), req(ask), judge: false, typed: [(1, "Lina Moreau"), (2, "4B")]); XCTAssertTrue(c.ok, "typed a moment ago")
    }

    // MARK: Hands-free with a voice Skyglide knows
    private func said(_ t: String, own: Bool, _ l: Language = .en) -> Request { var r = req(t, .voice, l); r.handsFree = true; r.ownVoice = own; return r }
    private static let home: URL = { let u = temp(); for d in ["Desktop", "Documents", "Pictures"] { try! FileManager.default.createDirectory(at: u.appendingPathComponent(d), withIntermediateDirectories: true) }; try! Data().write(to: u.appendingPathComponent("Desktop/trip.txt")); return u }()
    private var steps: [(Action, Snapshot?, String)] {
        [(.newFolder(path: "~/Documents/Trips"), nil, "make a folder called Trips in Documents"),
         (.moveFiles(pattern: "trip.txt", from: "~/Desktop", to: "~/Documents"), nil, "move trip.txt from the desktop to Documents"),
         (.press(element: 1), snap(app("com.example.editor", "Editor"), "Settings", [b(1, "Show line numbers", "AXCheckBox", on: false)]), "turn on show line numbers in the settings"),
         (.menu(["File", "Save"]), snap(app("com.example.editor", "Editor"), "Draft", [b(1, "", "AXTextArea", value: "x")]), "save the draft"),
         (.key("cmd+s"), snap(Apps.textedit, "Draft", [b(1, "", "AXTextArea", value: "x")]), "save the document"),
         (.press(element: 3), club(), ask)]
    }
    private func run(_ a: Action, _ s: Snapshot?, _ r: Request) async -> Int {
        let rig = Rig(s, files: FilePolicy(home: Self.home)); let v = await rig.review(a, s, r); XCTAssertNotNil(v.authorized, "\(a) \(v.refusal ?? "")"); return rig.presenter.cards.count
    }
    func testAKnownVoiceNeedsNoCardForWhatItNamedAndCanTakeBack() async { for (a, s, t) in steps { let n = await run(a, s, said(t, own: true)); XCTAssertEqual(n, 0, t) } }
    func testWithoutAKnownVoiceNothingChanged() async { for (a, s, t) in steps { let n = await run(a, s, said(t, own: false)); XCTAssertEqual(n, 1, t) } }
    func testAKnownVoiceStillAsksForWhatItDidNotName() async { for (a, s, _) in steps { let n = await run(a, s, said("tidy up a little", own: true)); XCTAssertEqual(n, 1, "\(a)") } }
    func testSendingPayingDeletingAndPublishingKeepTheirCard() async {
        let post = snap(Apps.chrome, "X", [bar("x.com/compose"), b(1, "Post", web: true), b(2, "What's happening?", "AXTextArea", value: "hi", web: true)])
        for (a, s, t) in [(Action.press(element: 4), Scenes.compose(), "send the mail to marie@example.com"), (.press(element: 2), Scenes.shop, "press continue and pay"), (.press(element: 1), post, "post hi"),
                          (.trash(path: "~/Desktop/trip.txt"), nil, "put trip.txt in the trash"), (.press(element: 1), snap(Apps.notes, "Notes", [b(1, "Delete")]), "delete the note"), (.setText(element: 1, "npm test"), snap(Apps.terminal, "web", [b(1, "shell", "AXTextArea", value: "mira@loft web %")], text: "e1 textarea \"shell\" focused"), "run npm test"),
                          (.press(element: 1), snap(Apps.chrome, "Tool", [bar("tool.example"), b(1, "Install", web: true)]), "install it")] as [(Action, Snapshot?, String)] {
            for own in [true, false] { let n = await run(a, s, said(t, own: own)); XCTAssertEqual(n, 1, "\(t) \(own)") }
        }
    }
    /// The mark counts only for a request that began without the key, and never for work that a Claude handed over.
    func testTheMarkAloneGivesNothing() async {
        for (a, s, t) in steps.prefix(2) {
            let rig = Rig(s, files: FilePolicy(home: Self.home)), v = await Handed.$now.withValue(Handed(values: ["Trips"])) { await rig.review(a, s, said(t, own: true)) }; XCTAssertNotNil(v.authorized); XCTAssertEqual(rig.presenter.cards.count, 1, t)
        }
        var c = req("move trip.txt from the desktop to Documents", .chat(client: "Claude")); c.ownVoice = true; c.handsFree = true
        let n = await run(.moveFiles(pattern: "trip.txt", from: "~/Desktop", to: "~/Documents"), nil, c); XCTAssertEqual(n, 1)
    }

    // MARK: While the user is still talking
    func testAnAppWithItsOwnRuleWaitsAndTheOthersDoNot() async {
        let p = AppPolicy(); p.otherApps = .ask; try? p.set(.ask, for: "com.tinyspeck.slackmacgap"); p.names = ["com.tinyspeck.slackmacgap": "Slack"]
        for (a, ok) in [(Action.openApp("Notes"), true), (.openApp("Slack"), false), (.switchTo("slack"), false), (.openSettings("Bluetooth"), true), (.openURL("https://example.com"), true)] {
            let r = Rig(nil, policy: p), v = await Gate.$quiet.withValue(true) { await r.gate.review(a, app: nil, snapshot: nil, request: req("open it")) }; XCTAssertEqual(v.authorized != nil, ok, "\(a)"); XCTAssertEqual(r.presenter.cards.count, 0)
        }
    }
    /// A chat may be asked whether it may use an app, but never in the middle of the user's sentence.
    func testNoCardForAnAppWhileTheUserTalks() async {
        let p = AppPolicy(); p.otherApps = .ask; let r = Rig(nil, policy: p)
        let ok = await Gate.$quiet.withValue(true) { await r.gate.permit(Apps.notes, for: .chat(client: "Claude")) }; XCTAssertFalse(ok); XCTAssertEqual(r.presenter.cards.count, 0)
        let later = await r.gate.permit(Apps.notes, for: .chat(client: "Claude")); XCTAssertTrue(later)
    }
}
