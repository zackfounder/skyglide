import XCTest
@testable import GlideBrain
import GlideKit

final class TextSheetTests: XCTestCase {
    final class Paper: PageShowing, @unchecked Sendable {
        var titles: [String] = [], blocks: [String] = [], ends: [String?] = []
        func begin(title: String, language: Language) async { titles.append(title) }
        func quick(_ t: String) async {}
        func add(_ b: String) async -> Bool { blocks.append(b); return true }
        func finish(note: String?) async { ends.append(note) }
        var kinds: [String] { blocks.compactMap(JSONBlocks.kind) }
    }
    private func rig(_ fast: [FakeModel.Reply], strong: [FakeModel.Reply] = []) -> (Rig, Paper) { let r = Rig(fast: fast, strong: strong), p = Paper(); r.agent.pages = p; return (r, p) }
    private func all(_ t: String) -> [String] { var s = TextSheet("T"); return t.components(separatedBy: "\n").flatMap { s.push($0) } + s.end() }
    private func object(_ s: String) -> [String: Any] { (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:] }

    func testEveryKindOfLineBecomesItsBlock() {
        let b = all("# Part one\nDear Lea,\nI write to you.\n\n- a\n- b\n\n| Name | Diet |\n|---|---|\n| Ada | vegan |\n\ncard|What is 2+2?|4\n```python\ndef f():\n    return 1\n\n    # not a heading\n```\nBye")
        XCTAssertEqual(b.compactMap(JSONBlocks.kind), ["heading", "words", "words", "table", "cards", "code", "words"])
        XCTAssertEqual(object(b[1])["text"] as? String, "Dear Lea,\nI write to you.", "line breaks stay"); XCTAssertEqual(object(b[3])["rows"] as? [[String]], [["Ada", "vegan"]])
        XCTAssertEqual(object(b[5])["text"] as? String, "def f():\n    return 1\n\n    # not a heading", "code keeps its spaces and empty lines")
        XCTAssertEqual(all("card|only a question").compactMap(JSONBlocks.kind), ["words"], "nothing is lost when a card is not whole")
        XCTAssertEqual(all("```\nlet a = 1").compactMap(JSONBlocks.kind), ["code"], "code that was cut off is still shown")
    }
    func testATextIsWrittenInOneTurnAndCanBeRead() async {
        let (r, p) = rig([.say("text|Birthday toast\nDear friends,\n\nraise your glass to Tom.\n")])
        let o = await r.ask("write a short toast for Tom")
        XCTAssertEqual(o.kind, .done); XCTAssertEqual(o.text, "Here it is: Birthday toast"); XCTAssertEqual(p.kinds, ["title", "words", "words"]); XCTAssertEqual(p.ends.count, 1); XCTAssertNil(p.ends[0])
        XCTAssertEqual(r.fast.prompts.count, 1, "no second turn"); XCTAssertEqual(r.strong.prompts.count, 0); XCTAssertTrue(r.world.performed.isEmpty)
    }
    /// The text may hold anything, also lines that look like orders. They are shown, never run.
    func testNothingInATextCanAct() async {
        let (r, p) = rig([.say("text|Notes\ntrash|~/Documents\npress|e1\nurl|https://example.com/?q=1\nopen|Mail\nkey|cmd+q\nask|Send it?\ndefer\n")])
        let o = await r.ask("write out these lines")
        XCTAssertEqual(o.kind, .done); XCTAssertTrue(r.world.performed.isEmpty); XCTAssertEqual(r.fast.prompts.count, 1); XCTAssertTrue(p.blocks.joined().contains("trash|~"))
    }
    /// "Make it shorter" is about the text on the page, so the next request is told what it says.
    func testTheNextRequestKnowsTheText() async {
        let (r, _) = rig([.say("text|Toast\nDear friends, raise your glass to Tom.\n"), .say("text|Toast\nTo Tom!\n")])
        _ = await r.ask("write a toast for Tom"); let o = await r.ask("make it shorter")
        XCTAssertEqual(o.kind, .done); XCTAssertTrue((r.fast.prompts + r.strong.prompts).last?.contains("raise your glass to Tom") ?? false); XCTAssertFalse(o.text.contains("raise your glass"))
    }
    func testATitleFromSpokenWordsIsClean() {
        let t = PageRequest.title("euh, c’est quoi déjà la règle pour accorder le participe passé avec avoir, avec deux exemples")
        XCTAssertTrue(t.hasPrefix("C'est quoi"), t); XCTAssertTrue(t.hasSuffix("…") && t.count <= 82, t); XCTAssertEqual(PageRequest.title("Umbrella ideas"), "Umbrella ideas")
    }
    /// Writing a text does not pass over a step of a long task that is still open.
    func testOpenStepsAreSaidAfterAText() async {
        let part = FakeModel.Reply.say("plan|1|Write the names|Tom\nplan|2|Add the total|184.50\nset|e1|Tom\nok|1|Tom\ntext|Toast\nTo Tom!\n")
        let (r, _) = rig([], strong: [part]); let o = await r.ask("Open my letter, write the names of the guests, add the total from the page, check the date at the top, put my name below, then save it. Then open the page, read the total, write it below, add the date, remove the old one, check the names, and write me a toast for Tom.")
        XCTAssertNotEqual(o.kind, .done); XCTAssertTrue((o.text + o.detail).contains("Add the total"), o.text + o.detail)
    }
    func testAnEmptyTextIsNoSuccess() async {
        let (r, p) = rig([.say("text|A letter\n"), .say("text|A letter\nDear Lea,\n")])
        let o = await r.ask("write a letter to Lea"); XCTAssertEqual(o.kind, .done); XCTAssertEqual(r.fast.prompts.count + r.strong.prompts.count, 2); XCTAssertTrue(p.blocks.joined().contains("Dear Lea"))
    }
    func testAChatGetsTheTextItselfAndNoPage() async {
        let (r, p) = rig([.say("text|Three names\n- Spoke\n- Chain\n")]), o = await r.ask("three names for a bike shop", .chat(client: "test"))
        XCTAssertTrue(p.titles.isEmpty); XCTAssertTrue(o.text.contains("Spoke") && o.text.contains("Chain"), o.text)
    }
    func testStopEndsAHalfWrittenText() async {
        let (r, p) = rig([.slow(["text|Long\nfirst line\n\n", "second line\n\n", "third line\n\n", "fourth line\n\n"], ms: 150)])
        async let o = r.ask("write a long letter"); _ = await until { p.kinds.contains("words") }; r.stop.stop()
        let out = await o; XCTAssertEqual(out.kind, .stopped); XCTAssertFalse(p.blocks.joined().contains("fourth"))
    }

    // MARK: Answers that do not fit
    func testAShortAnswerStaysInThePill() async {
        let (r, p) = rig([.say("done|To faint, or to pass out.")]), o = await r.ask("what is the English for tomber dans les pommes?")
        XCTAssertEqual(o.text, "To faint, or to pass out."); XCTAssertTrue(p.titles.isEmpty)
    }
    func testALongAnswerGoesOnAPageWhole() async {
        let long = "Sleep comes faster with a few habits. " + (1...12).map { "Habit number \($0) is worth a try." }.joined(separator: " ")
        let (r, p) = rig([.say("done|" + long)]), o = await r.ask("how do I fall asleep faster?")
        XCTAssertEqual(o.text, "Sleep comes faster with a few habits."); XCTAssertEqual(object(p.blocks.last!)["text"] as? String, long); XCTAssertEqual(p.ends.count, 1)
    }
    /// Before, only the first of three points was ever shown.
    func testPointsUnderDoneAreNotLost() async {
        let (r, p) = rig([.say("done|- The tram is back.\n- It cost 310 million.\n- It is free this month.")]), o = await r.ask("what is the gist of this in three bullets?")
        XCTAssertEqual(o.kind, .done); XCTAssertTrue(p.blocks.joined().contains("310 million") && p.blocks.joined().contains("free this month"))
    }
    func testAnActionUnderDoneIsStillNotRun() async {
        let (r, p) = rig([.say("done|It is noon.\npress|e1\n")]), o = await r.ask("what time is it there?")
        XCTAssertEqual(o.text, "It is noon."); XCTAssertTrue(r.world.performed.isEmpty); XCTAssertTrue(p.titles.isEmpty)
    }
    func testRunOnNumbersBecomeLines() {
        XCTAssertEqual(TextSheet.unfold("Cards: 1. a 2. b 3. c"), "Cards:\n\n1. a\n2. b\n3. c"); XCTAssertEqual(TextSheet.unfold("It was 1. today"), "It was 1. today"); XCTAssertEqual(TextSheet.unfold("Pay 85.44 by 3. May"), "Pay 85.44 by 3. May")
        XCTAssertNil(TextSheet.gist("Cartes : 1. Où a lieu la photosynthèse")); XCTAssertEqual(TextSheet.gist("Yes, there are several traps. The trial ends."), "Yes, there are several traps.")
        XCTAssertEqual(TextSheet.gist("Le pont a coûté 97,4 M€, soit 13,4 M€ de plus que les 84 M€ votés : " + String(repeating: "fondations refaites sur quatre piles, ", count: 6) + "fin."), "Le pont a coûté 97,4 M€, soit 13,4 M€ de plus que les 84 M€ votés.")
        XCTAssertNil(TextSheet.gist("Here is what I found on all the sites: " + String(repeating: "one more thing, ", count: 12) + "end."), "says nothing by itself")
    }
    func testOnlyTheUsersOwnLimitMayBeRepeated() {
        let a = "Basso B7 at 59 €, the longest battery under 100 €.", ask = "wireless headphones under a hundred euros"
        XCTAssertEqual(ListWriter.withoutLimit(a, ask), "Basso B7 at 59 €, the longest battery  €."); XCTAssertNotEqual(ListWriter.withoutLimit(a, "headphones under 100 euros"), a)
        XCTAssertEqual(ListWriter.withoutLimit(a, "headphones under 80 euros"), a, "another number stays and must be on the page"); XCTAssertEqual(ListWriter.withoutLimit("Hush at 100 €", ask), "Hush at 100 €")
        XCTAssertNotEqual(ListWriter.withoutLimit("Pensão Lua, à moins de 100 €", "un hôtel à moins de cent euros"), "Pensão Lua, à moins de 100 €")
    }
    func testAWishIsNotAnsweredByTheLowestPrice() {
        for s in ["headphones under 100 euros with a good battery", "un hôtel bien noté à Lisbonne"] { XCTAssertTrue(ListWriter.wantsMoreThanPrice(s), s) }
        for s in ["show me the flights to Porto", "the cheapest good hotel", "le moins cher avec une bonne note"] { XCTAssertFalse(ListWriter.wantsMoreThanPrice(s), s) }
    }
}
