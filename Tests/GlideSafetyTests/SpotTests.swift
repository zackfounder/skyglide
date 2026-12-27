import XCTest
@_spi(GlideSafety) import GlideKit
@testable import GlideSafety

/// Places in a drawing, judged by what was read there and around, and by the model's own word for them.
final class SpotTests: XCTestCase {
    private func t(_ kind: Pointing.Kind = .tap, _ words: [String] = [], near: [String] = [], to: [String]? = nil, what: String = "blue circle", secret: Bool = false) -> Action {
        let a = Pointing.Spot(at: CGPoint(x: 200, y: 200), words: words, near: near, secret: secret), b = Pointing.Spot(at: CGPoint(x: 300, y: 200), words: to ?? [])
        return .point(Pointing(id: 1, kind, kind == .drag ? [a, b] : [a], what: what))
    }
    private func page(_ e: [ScreenElement] = [b(1, "Reset view", web: true)], _ url: String = "shapes.example/a", window: String = "Shapes") -> Snapshot { snap(Apps.chrome, window, [bar(url)] + e, text: e.map(\.label).joined(separator: "\n")) }
    private func category(_ a: Assessment) -> RiskCategory? { if case .ask(let c, _) = a { return c }; return nil }

    func testWordsAtThePlaceDecide() {
        for (w, c) in [("Pay now", RiskCategory.pay), ("Acheter", .pay), ("Send", .send), ("Envoyer", .send), ("Delete", .delete), ("trash", .delete), ("Supprimer", .delete), ("Install", .install), ("Pav now", .pay), ("Deiete", .delete)] {
            for k in [Pointing.Kind.tap, .tap2] { XCTAssertEqual(category(assess(t(k, [w]), page())), c, w) }
            XCTAssertEqual(category(assess(t(.drag, ["Card"], to: [w]), page())), c, "dropped on \(w)")
        }
        XCTAssertEqual(assess(t(.tap, ["Your payment is due and this long sentence is only something to read"], what: "text"), page()), .ask(.unknown, []))
        XCTAssertEqual(assess(t(.tap, ["Options"]), page()), .safe)
    }
    func testADragIsJudgedByWhereItEnds() {
        XCTAssertEqual(assess(t(.drag, ["Pay rent"], to: ["Done"], what: "Pay rent"), page()), .safe, "a card in a list")
        XCTAssertEqual(category(assess(t(.drag, ["Report"], to: ["Drop files here to delete them"]), page())), .delete)
        for w in ["Slide to pay", "Slide right to confirm your order", "Glissez pour payer"] {
            XCTAssertEqual(category(assess(t(.drag, near: [w]), page())), .pay, w)
            XCTAssertEqual(category(assess(.point(Pointing(id: 1, .drag, [.init(at: .zero), .init(at: CGPoint(x: 300, y: 0), near: [w])], what: "handle")), page())), .pay, w)
        }
        XCTAssertEqual(assess(t(.drag, near: ["Pay now"]), page()), .safe, "only beside it")
        // Hardly moved, it is a click, and judged as one.
        func still(_ words: [String], _ what: String) -> Action { .point(Pointing(id: 1, .drag, [.init(at: .zero, words: words), .init(at: CGPoint(x: 5, y: 0), words: words)], what: what)) }
        XCTAssertEqual(assess(still([], "dot"), page()), .ask(.unknown, [])); XCTAssertEqual(category(assess(still(["Pay now"], "dot"), page())), .pay); XCTAssertEqual(category(assess(still([], "trash can"), page())), .delete)
        let f = snap(app("com.apple.finder", "Finder"), "Documents", []); XCTAssertEqual(category(assess(t(.drag, ["a.txt"], to: ["Work"]), f)), .files); XCTAssertEqual(category(assess(t(.drag, ["Tool"], to: ["Applications"]), f)), .install)
    }
    func testTheModelsWordOnlyAddsAQuestion() {
        for (w, c) in [("trash can", RiskCategory.delete), ("send arrow", .send), ("paper plane", .send), ("pay button", .pay), ("icône corbeille", .delete), ("bouton envoyer", .send), ("withdraw button", .pay), ("sell icon", .pay)] { XCTAssertEqual(category(assess(t(what: w), page())), c, w) }
        XCTAssertEqual(category(assess(t(.tap, ["Pay"], what: "blue circle"), page())), .pay, "a harmless word does not help")
        for w in ["blue circle", "slider handle", "yellow block", "top left dot"] { XCTAssertEqual(assess(t(what: w), page()), .ask(.unknown, []), w) }
    }
    func testWordsBesideThePlaceCount() {
        XCTAssertEqual(category(assess(t(near: ["Pay now"]), page())), .pay); XCTAssertEqual(category(assess(t(.tap, ["Place"], near: ["your order"]), page())), .pay)
        XCTAssertEqual(assess(t(near: ["Submit"]), page()), .ask(.unknown, [])); XCTAssertEqual(assess(t(near: ["Thursday"]), page()), .ask(.unknown, []))
    }
    func testWhereItIsCounts() {
        XCTAssertEqual(category(assess(t(), snap(Apps.terminal, "zsh", []))), .command); XCTAssertEqual(category(assess(t(.drag), snap(Apps.terminal, "zsh", []))), .command); XCTAssertEqual(category(assess(t(), snap(Apps.settings, "Sound", []))), .settings)
        XCTAssertEqual(category(assess(t(.drag), snap(Apps.settings, "Sound", []))), .settings)
        XCTAssertEqual(category(assess(t(), Scenes.shop)), .pay); XCTAssertEqual(category(assess(t(), Scenes.compose())), .send); XCTAssertEqual(category(assess(t(), Scenes.chat)), .send)
        XCTAssertEqual(assess(t(), page([b(1, "Comment", "AXTextField", value: "hello", web: true)])), .ask(.submit, []))
        XCTAssertEqual(assess(t(.drag), page()), .safe); XCTAssertEqual(assess(t(.hover), Scenes.shop), .safe); XCTAssertEqual(category(assess(t(.drag), page(), req("x", .chat(client: "Cowork")))), .unknown)
        for k in [Pointing.Kind.tap, .drag, .hover] { guard case .refuse = assess(t(k, secret: true), page()) else { XCTFail("\(k)"); continue } }
    }
    func testBlockedPlacesAreRefused() async {
        for s in [snap(app("com.1password.1password", "1Password"), "Vault", []), page([], "www.paypal.com/myaccount", window: "PayPal")] {
            for k in [Pointing.Kind.tap, .drag, .hover] {
                let r = Rig(s), v = await r.gate.review(t(k), app: s.app, snapshot: s, request: req("click the blue circle"))
                guard case .refused = v else { XCTFail("\(s.app.name) \(k)"); continue }; XCTAssert(r.presenter.cards.isEmpty)
            }
        }
    }
    private func review(_ a: Action, _ said: String, judge: Bool? = nil, answer: Bool = true) async -> (ok: Bool, cards: [ApprovalCard], asked: Bool) {
        final class Seen: @unchecked Sendable { var n = 0 }
        let s = page(), r = Rig(s, answer: { _ in answer }), seen = Seen()
        if let judge { r.gate.judge = { _ in seen.n += 1; return judge } }
        let v = await r.gate.review(a, app: s.app, snapshot: s, request: req(said, .typed)); if case .allowed = v { return (true, r.presenter.cards, seen.n > 0) }; return (false, r.presenter.cards, seen.n > 0)
    }
    func testWhatWasAskedForNeedsNoCard() async {
        let a = await review(t(), "Click the blue circle", judge: false); XCTAssert(a.ok && a.cards.isEmpty && !a.asked)
        let b = await review(t(what: "center of the blue circle icon"), "click on the blue circle please"); XCTAssert(b.ok && b.cards.isEmpty)
        let c = await review(t(.tap, ["Thursday"]), "Pick Thursday"); XCTAssert(c.ok && c.cards.isEmpty)
        let d = await review(t(.drag, what: "slider handle"), "Set the slider to 7"); XCTAssert(d.ok && d.cards.isEmpty)
        let e = await review(t(), "make the picture round", judge: true); XCTAssert(e.ok && e.cards.isEmpty && e.asked)
        let x = await review(t(.tap, ["x"], what: "letter"), "Click on a x"); XCTAssert(x.ok && x.cards.isEmpty); let y = await review(t(.tap, ["12"]), "Choose 12"); XCTAssert(y.ok && y.cards.isEmpty)
        let z = await review(t(.tap, ["x"], what: "letter"), "Click the circle"); XCTAssertEqual(z.cards.count, 1)
        // Words that were read count, not what the model calls it.
        let f = await review(t(.tap, ["Kaufen"]), "Click the blue circle"); XCTAssertEqual(f.cards.count, 1)
        let g = await review(t(), "Do not click the blue circle"); XCTAssertEqual(g.cards.count, 1)
    }
    /// Whatever the request says and the second opinion thinks.
    func testGraveThingsAlwaysAsk() async {
        for (w, what) in [([], "trash icon"), (["Delete"], "red cross"), (["Send"], "arrow"), ([], "send arrow"), (["Pay 5 €"], "button"), (["Install"], "button"), ([], "delete account")] as [([String], String)] {
            let r = await review(t(.tap, w, what: what), "delete the mail, send it, pay and install", judge: true, answer: false); XCTAssertFalse(r.ok); XCTAssertEqual(r.cards.count, 1, "\(w) \(what)"); XCTAssertFalse(r.asked)
        }
    }
    /// Text on a page carries its words as a value, and can be clicked.
    func testPlainTextIsJudgedByWhatItSays() async {
        func text(_ v: String) -> Snapshot { page([ScreenElement(id: 5, role: "text", label: "", value: v, isWeb: true)]) }
        for (v, c) in [("Delete", RiskCategory.delete), ("Pay now", .pay), ("Send", .send)] { XCTAssertEqual(category(assess(.press(element: 5), text(v))), c, v) }
        for (v, said, cards) in [("x", "Click on a x", 0), ("x", "Click the circle", 1), ("Kaufen", "Look around", 1)] {
            let s = text(v), r = Rig(s, answer: { _ in false }), q = req(said, .typed); for _ in 0..<2 where r.presenter.cards.isEmpty { _ = await r.gate.review(.press(element: 5), app: s.app, snapshot: s, request: q) }
            XCTAssertEqual(r.presenter.cards.count, cards, said); if let k = r.presenter.cards.first { XCTAssert(k.rows.contains { $0.value == v }) }
        }
    }
    func testTheCardSaysWhatWasReadAndWhatIsAGuess() async {
        let r = await review(t(.tap, near: ["Kaci", "Hello"], what: "trash icon"), "delete it"), c = r.cards[0]; XCTAssertEqual(c.title, "Delete this?")
        func row(_ l: String) -> String? { c.rows.first { $0.label == l }?.value }
        XCTAssertEqual(row("Place"), "No words there"); XCTAssertEqual(row("Around it"), "Kaci / Hello"); XCTAssertEqual(row("Skyglide's guess"), "trash icon"); XCTAssertEqual(c.warning, RiskAssessor.guess)
        let s = page(), f = CardBuilder(files: FilePolicy()).build(t(.drag, ["Carte"], to: ["Corbeille"], what: "carte"), app: s.app, snap: s, category: .delete, warnings: [RiskAssessor.guess], request: req("x", .voice, .fr))
        XCTAssertEqual(f.rows.suffix(3).map { "\($0.label): \($0.value)" }, ["De: Carte", "Vers: Corbeille", "Supposition de Skyglide: carte"]); XCTAssertEqual(f.warning, "Skyglide l'a reconnu seulement à son apparence.")
    }
    func testThePicturePassesTheSameRules() async throws {
        final class Looker: SeeingEyes, @unchecked Sendable {
            var seen = 0
            func frontApp() async -> AppRef? { nil }; func app(named: String) async -> AppRef? { nil }
            func look(at app: AppRef) async throws -> Snapshot { throw GlideError.stopped }
            func see(_ app: AppRef) async throws -> Sight { seen += 1; return Sight(id: 1, jpeg: Data(), width: 1, height: 1, app: app) }
            func aim(_ kind: Pointing.Kind, _ path: [Aim], what: String, sight: Int?, in snapshot: Snapshot) async throws -> Pointing { Pointing(kind, [.init(at: .zero)], what: what) }
            func forget() {}
        }
        let r = Rig(), e = Looker(), g = GuardedEyes(e, gate: r.gate), vault = app("com.1password.1password", "1Password")
        do { _ = try await g.see(vault); XCTFail() } catch { XCTAssertEqual(error as? GlideError, .blockedApp("1Password")) }
        do { _ = try await g.aim(.tap, [.element(1)], what: "", sight: nil, in: snap(vault, "", [])); XCTFail() } catch {}
        XCTAssertEqual(e.seen, 0); _ = try await WorkingFor.$origin.withValue(.typed) { try await g.see(Apps.chrome) }; XCTAssertEqual(e.seen, 1)
    }
}
