import Foundation
import XCTest
import GlideKit
@testable import GlideBrain

final class MathQuickTests: XCTestCase {
    private func say(_ s: String, _ l: Language = .en) -> String? { MathQuick.answer(s, l)?.text }
    func testSumsAreExact() {
        for (q, a) in [("3/4 + 5/6", "3/4 + 5/6 = 19/12 = 1 7/12 ≈ 1.5833"), ("what is (12 + 8) * 3 - 4^2", "(12 + 8) × 3 − 4² = 44"), ("two to the power of 64", "2^64 = 18,446,744,073,709,551,616"), ("racine carrée de 50", "√50 = 5√2 ≈ 7,0711"), ("25!", "25! = 15,511,210,043,330,985,984,000,000"),
                       ("quatre-vingt-dix-sept plus quatre puissance trois", "97 + 4³ = 161"), ("square root of 144 plus 5 squared", "√144 + 5² = 37"), ("what is 48 times 17?", "48 × 17 = 816"), ("0.1 + 0.2", "0.1 + 0.2 = 0.3")] { XCTAssertEqual(say(q), a, q) }
    }
    func testEquationsAndSystems() {
        for (q, a) in [("x squared plus three x equals ten", "x = 2 or x = −5"), ("résous 3x - 7 = 2x + 5", "x = 12"), ("solve 2x^2 - 4x - 1 = 0", "x = (2 + √6)/2 ≈ 2.2247 or x = (2 − √6)/2 ≈ −0.2247"), ("x² + x + 1 = 0", "No real solution"), ("solve 2x + 3y = 12 and x - y = 1", "x = 3, y = 2"),
                       ("solve x^3 - 6x^2 + 11x - 6 = 0", "x = 3 or x = 2 or x = 1"), ("solve x^2 = 2", "x = √2 ≈ 1.4142 or x = −√2 ≈ −1.4142"), ("2x = 5", "x = 5/2 = 2.5"), ("solve 3(x+2) = 3x", "No solution"), ("solve 3(x+2) = 3x + 6", "True for every x")] { XCTAssertEqual(say(q), a, q) }
        XCTAssertNil(say("solve 2x + 3y = 7 and 4x + 6y = 14"), "endlessly many: the model explains")
        XCTAssertNil(say("solve x^3 + x + 1 = 0"), "no simple root: nothing is guessed")
    }
    /// Every root goes back into the equation, for many equations with known roots.
    func testRootsOfManyQuadratics() throws {
        for p in -6...6 { for q in p...6 { for a in 1...3 {
            let t = "solve \(a)x^2 + (\(-a * (p + q)))x + (\(a * p * q)) = 0", s = try XCTUnwrap(say(t), t)
            XCTAssertEqual(s, (p == q ? [q] : [q, p]).map { "x = \($0 < 0 ? "−" : "")\(abs($0))" }.joined(separator: " or "), t)
        } } }
    }
    func testWordsOfSchool() {
        for (q, a) in [("30 is what percent of 120", "30 / 120 = 25%"), ("decrease 80 by 15%", "80 − 15% = 68"), ("is 97 prime", "Yes, 97 is prime"), ("91 est-il premier ?", "Non, 91 = 7 × 13"), ("factor 360 into primes", "360 = 2³ × 3² × 5"), ("greatest common divisor of 252 and 198", "GCD(252, 198) = 18"), ("lcm of 4, 6 and 10", "LCM(4, 6, 10) = 60"), ("least common multiple of 4 and 6", "LCM(4, 6) = 12"), ("the lowest common multiple of 9 and 12", "LCM(9, 12) = 36"), ("le plus petit commun multiple de 4 et 6", "PPCM(4 ; 6) = 12"),
                       ("moyenne de 12,5 et 14", "Moyenne = 13,25"), ("mean and median of 1, 2, 6", "Mean = 3, median = 2"), ("aire d'un cercle de rayon 7 cm", "Aire = π × 7² = 49π ≈ 153,94 cm²"), ("dérivée de 3x² - 5x + 2", "6x − 5"), ("integrate x^2 from 0 to 3", "9"), ("primitive de x^2", "x³/3 + C")] { XCTAssertEqual(say(q), a, q) }
    }
    /// Each of these was wrong once.
    func testAMinusStaysAMinus() throws {
        XCTAssertEqual(say("solve 2x-sqrt(4)=0"), "x = 1"); XCTAssertTrue(say("what is pi-sqrt(2)")?.hasSuffix("≈ 1.7274") == true, say("what is pi-sqrt(2)") ?? "nil"); XCTAssertEqual(say("plot x-sin(x)"), "Graph of y = x − sin(x)")
        XCTAssertEqual(say("twenty-five plus one"), "25 + 1 = 26"); XCTAssertEqual(say("vingt-et-un fois deux", .fr), "21 × 2 = 42")
    }
    func testThousandsInLists() {
        for (q, l, a) in [("average of 1,200 and 1,300", .en, "Mean = 1,250"), ("moyenne de 1 200 et 1 300", .fr, "Moyenne = 1\u{202F}250"), ("average of 100,000 and 200,000", .en, "Mean = 150,000"), ("average of 4,8,6", .en, "Mean = 6"), ("average of 4, 8, 6", .en, "Mean = 6"), ("moyenne de 12,5 et 13,5", .fr, "Moyenne = 13"), ("gcd of 1,200 and 1,300", .en, "GCD(1200, 1300) = 100"), ("mean of 2 4 9", .en, "Mean = 5")] as [(String, Language, String)] { XCTAssertEqual(say(q, l), a, q) }
        for (q, l) in [("average of 100,200 and 300", .en), ("average of 1,200,300", .en), ("average of 10 200 300", .en), ("moyenne de 1,200 et 1,300", .fr), ("moyenne de 1.200 et 1.300", .fr), ("average of 1,5 and 2,5", .en), ("combien font 1,200 + 5", .fr), ("gcd of 100,200 and 300", .en)] as [(String, Language)] { XCTAssertNil(say(q, l), q); XCTAssertNil(Arithmetic.parse(q, l), q) }
    }
    /// As on a pocket calculator: a percent after plus or minus is taken of what stands before it.
    func testPercent() {
        for (q, a) in [("100 - 20% + 5", "100 − 20% + 5 = 85"), ("50 + 10% - 3", "50 + 10% − 3 = 52"), ("50 + 10%", "50 + 10% = 55"), ("200 minus 15 percent", "200 − 15% = 170"), ("100 + 10% + 10%", "100 + 10% + 10% = 121"), ("50 * 10%", "50 × 10% = 5"), ("5 + 50 * 20%", "5 + 50 × 20% = 15"), ("(100 - 20%) * 2", "(100 − 20%) × 2 = 160")] { XCTAssertEqual(say(q), a, q) }
        XCTAssertEqual(say("100 moins 20 pour cent", .fr), "100 − 20\u{202F}% = 80")
        for q in ["10% + 5", "100 + 10% * 50", "17 % 5", "50%", "20% + 30%"] { XCTAssertNil(say(q), q) }
        let long = "100" + String(repeating: " + 1%", count: 100), t0 = Date(); _ = say(long); XCTAssertLessThan(Date().timeIntervalSince(t0), 2)
        XCTAssertEqual(Formula.read("17 % 5", long: true)?.value(), 2, "a model means the remainder")
    }
    func testDegrees() {
        for (q, a) in [("sin 30", "sin(30°) = 0.5 (in degrees; in radians, sin(30) ≈ −0.988)"), ("what is cos(60)", "cos(60°) = 0.5 (in degrees; in radians, cos(60) ≈ −0.9524)"), ("sin 30°", "sin(30°) = 0.5"), ("tan 45 degrees", "tan(45°) = 1"), ("sin(pi/6)", "sin(π/6) = 0.5"), ("cos 2", "cos(2) ≈ −0.4161 (angle in radians)"), ("sin 2 pi", "sin(2 × π) = 0")] { XCTAssertEqual(say(q), a, q) }
        XCTAssertEqual(say("sin 30", .fr), "sin(30°) = 0,5 (en degrés ; en radians, sin(30) ≈ −0,988)")
        for q in ["tan 90", "tan 90°", "sin 30 + sin 2", "sin pi/2", "30° + 5"] { XCTAssertNil(say(q), q) }
    }
    func testWhatCanBeReadInTwoWaysIsLeftAlone() { for q in ["6/2(1+2)", "square root of 16 times 4", "-5 squared", "minus 3 squared", "show me x", "sqrt 16 x 2 y"] { XCTAssertNil(say(q), q) }; XCTAssertNil(say("affiche x", .fr)); XCTAssertNotNil(say("plot x")); XCTAssertNotNil(say("show me the graph of x")) }
    func testLongNumbersKeepTheirEnd() { XCTAssertEqual(say("(200,000,000.25) * 3"), "200,000,000.25 × 3 = 600,000,000.75"); _ = say("9223372036854.775808 + 1"); _ = say("9223372.036854775808 + 1"); XCTAssertNil(Ratio("9223372036854775807.5")) }
    func testAPlotHoldsNoInfinity() throws {
        for p in [#"[["10^400","1"]]"#, #"[[1,"inf"]]"#, #"[["-inf","inf"]]"#, #"[[1,1e300]]"#] { for e in ["x", "10^(300*x)", "1/x"] {
            let o = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(#"{"t":"plot","from":-1,"to":2,"curves":[{"expr":"\#(e)"}],"points":\#(p),"area":[0,"inf"]}"#.utf8)) as? [String: Any]); _ = MathPlot.asked(o) } }
        XCTAssertEqual(PageProgress.json(["x": Double.infinity]), "{}")
    }
    func testWhatIsNoSumIsLeftAlone() {
        for q in ["9/11", "24/7", "12/25/2026", "2026-12-27", "555-1234-99", "open a new tab", "x", "play 2 songs and pause", "what is love", "call mom at 5", "set volume to 50%", "solve this equation", "meeting 3-4", "show me the graph", "draw a house", "what is 5", "find x", "version 2.1.3", "buy 2 + 1 tickets", "plot of the movie", "factor in the cost", "the area of france", "e", "trace a line", "1 2 3", ""] { XCTAssertNil(say(q), q) }
    }
    func testAnEquationHasStepsACheckAndAGraph() throws {
        let a = try XCTUnwrap(MathQuick.answer("x^2 + 3x = 10", .en)), b = try a.blocks.map { try XCTUnwrap(JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]) }
        XCTAssertEqual(b.map { $0["t"] as? String }, ["title", "working", "plot"]); XCTAssertEqual(b[1]["checked"] as? String, "Checked: x = 2 gives 10 on both sides; x = −5 gives 10 on both sides."); XCTAssertEqual((b[2]["points"] as? [Any])?.count, 2)
    }
}

final class MathCheckTests: XCTestCase {
    private func run(_ c: String, _ a: String) throws -> MathCheck.Verdict { MathCheck.run([try XCTUnwrap(JSONSerialization.jsonObject(with: Data(c.utf8)) as? [String: Any])], answer: a) }
    private func agrees(_ v: MathCheck.Verdict) -> Bool { if case .agrees = v { return true }; return false }
    private func differs(_ v: MathCheck.Verdict) -> Bool { if case .differs = v { return true }; return false }
    func testRightAnswersHold() throws {
        for (c, a) in [(#"{"kind":"equation","equation":"cos(2*x)=sin(2*x)","roots":["pi/8","5*pi/8"],"from":"0","to":"pi"}"#, "x = π/8 or x = 5π/8"), (#"{"kind":"integral","expr":"1/(1+x^4)","from":0,"to":"inf","is":"pi/(2*sqrt(2))"}"#, "π/(2√2) ≈ 1.1107"), (#"{"kind":"integral","expr":"ln(x)","from":0,"to":1,"is":"-1"}"#, "−1"),
                       (#"{"kind":"limit","expr":"(1-cos(x))/x^2","to":0,"is":"1/2"}"#, "1/2"), (#"{"kind":"sum","expr":"1/n^2","var":"n","from":1,"to":"inf","is":"pi^2/6"}"#, "π²/6 ≈ 1.6449"), (#"{"kind":"derivative","of":"x^3*ln(x)","is":"3*x^2*ln(x)+x^2"}"#, "3x² ln(x) + x²"),
                       (#"{"kind":"extremes","expr":"x^3-3*x+1","from":-2,"to":3,"max":19,"min":-1}"#, "Maximum 19, minimum −1"), (#"{"kind":"count","vars":{"a":[1,6],"b":[1,6]},"when":"a+b>=9","share":"5/18"}"#, "5/18 ≈ 27.8%"), (#"{"kind":"which","vars":{"n":[-1000,1000]},"when":"issquare(n^2+19*n+92)","are":["-8","-11"]}"#, "n = −8 or n = −11"),
                       (#"{"kind":"same","a":"sin(2*x)","b":"2*sin(x)*cos(x)"}"#, "They are equal")] { XCTAssertTrue(agrees(try run(c, a)), c) }
    }
    func testRootsThatAreDecimals() throws {
        let a = "2 real solutions: x ≈ 0.6191 and x ≈ 1.5121"
        for r in [#""0.6190612867359","1.5121345516578""#, #""0.6191","1.5121""#, "0.619061,1.512135"] { XCTAssertTrue(agrees(try run(#"{"kind":"equation","equation":"e^x=3*x","roots":[\#(r)],"from":-50,"to":50}"#, a)), r) }
        XCTAssertTrue(differs(try run(#"{"kind":"equation","equation":"e^x=3*x","roots":["0.6291","1.5121"],"from":-50,"to":50}"#, a)), "a near miss is no rounding")
    }
    /// Numbers so large that adding 1 changes nothing, or that take for ever to try.
    func testHugeNumbersEnd() throws {
        let t0 = Date()
        for c in [#"{"kind":"sum","expr":"n","var":"n","from":"10^17","to":"10^17+100","is":"1"}"#, #"{"kind":"sum","expr":"1/n","var":"n","from":"10^17","to":"inf","is":"1"}"#, #"{"kind":"count","vars":{"n":["10^30","10^30"]},"when":"n>1","is":"1"}"#, #"{"kind":"count","vars":{"n":[1,3000000]},"when":"isprime(10^14+31+0*n)","is":"1"}"#] { if case .unknown = try run(c, "1") {} else { XCTFail(c) } }
        XCTAssertLessThan(Date().timeIntervalSince(t0), 10)
    }
    func testWrongAnswersAreCaught() throws {
        for (c, a) in [(#"{"kind":"equation","equation":"x^2+3*x=10","roots":["2"],"from":-20,"to":20}"#, "x = 2"), (#"{"kind":"equation","equation":"x^2+3*x=10","roots":["2","5"]}"#, "x = 2 or 5"), (#"{"kind":"derivative","of":"x^3*ln(x)","is":"3*x^2*ln(x)"}"#, "3x² ln(x)"), (#"{"kind":"integral","expr":"x^2","from":0,"to":3,"is":"8"}"#, "8"),
                       (#"{"kind":"count","vars":{"a":[1,6],"b":[1,6]},"when":"a+b>=9","share":"1/4"}"#, "1/4"), (#"{"kind":"which","vars":{"n":[-1000,1000]},"when":"issquare(n^2+19*n+92)","are":["-8"]}"#, "n = −8"), (#"{"kind":"all","vars":{"n":[1,60]},"when":"isprime(n^2+n+41)"}"#, "Proof"), (#"{"kind":"system","equations":["2*x+3*y=12","x-y=1"],"at":{"x":"3","y":"1"}}"#, "x = 3, y = 1")] { XCTAssertTrue(differs(try run(c, a)), c) }
    }
    /// A check that cannot be made, or that is about something else, never counts as one.
    func testNothingIsCalledCheckedForNothing() throws {
        for (c, a) in [(#"{"kind":"value","expr":"2+2","is":"4"}"#, "About 7 hours"), (#"{"kind":"integral","expr":"1/x","from":0,"to":1,"is":"5"}"#, "5"), (#"{"kind":"limit","expr":"sin(1/x)","to":0,"is":"0"}"#, "0"), (#"{"kind":"value","expr":"system(1)","is":"1"}"#, "1"), (#"{"kind":"wishful"}"#, "1"), (#"{"kind":"count","vars":{"a":[1,99999],"b":[1,99999]},"when":"a=b","is":"1"}"#, "1")] {
            if case .unknown = try run(c, a) {} else { XCTFail(c) } }
        XCTAssertEqual(MathCheck.run([], answer: "4"), .unknown("no check"))
    }
}

final class MathFlowTests: XCTestCase {
    final class Paper: PageShowing, @unchecked Sendable {
        var blocks: [[String: Any]] = [], begun = 0, ended: [String?] = []
        func begin(title: String, language: Language) async { begun += 1 }; func quick(_ t: String) async {}
        func add(_ b: String) async -> Bool { blocks.append((try? JSONSerialization.jsonObject(with: Data(b.utf8))) as? [String: Any] ?? [:]); return true }
        func finish(note: String?) async { ended.append(note) }
        var checked: String { blocks.first { $0["t"] as? String == "working" }?["checked"] as? String ?? "" }
    }
    private func agent(_ w: World, _ solver: FakeModel, _ p: Paper, fast: FakeModel = FakeModel("f"), stop: StopSignal = StopSignal(), gate: FakeGate = FakeGate()) -> GlideAgent {
        let a = GlideAgent(eyes: w, hands: w, gate: gate, presenter: Screen(), lane: NoLane(), context: NoFacts(), stop: stop, fast: fast, strong: FakeModel("s"), routines: RoutineStore(file: URL(fileURLWithPath: "/tmp/gl-\(UUID().uuidString.prefix(8))/r.json")))
        a.pages = p; a.mathModel = { solver }; return a
    }
    private let ask = Request(text: "Two dice are rolled. What is the probability that the sum is at least 9?", origin: .typed)
    private func result(_ share: String) -> String { #"{"t":"result","ask":"Two dice","answer":"\#(share)","checks":[{"kind":"count","vars":{"a":[1,6],"b":[1,6]},"when":"a+b>=9","share":"\#(share)"}]}"# + "\n" + #"{"t":"working","items":[{"say":"Count the pairs","tex":"\frac{10}{36} = \frac{5}{18}"}]}"# }

    func testEasyOnesNeedNoModel() async {
        let w = World(), p = Paper(), m = FakeModel("m"), f = FakeModel("f"), a = agent(w, m, p, fast: f)
        let o = await a.handle(Request(text: "x squared plus three x equals ten", origin: .voice)); XCTAssertEqual(o.text, "x = 2 or x = −5"); XCTAssertEqual(p.blocks.count, 3); XCTAssertEqual(p.ended.count, 1)
        let q = await a.handle(Request(text: "3/4 + 5/6", origin: .typed)); XCTAssertTrue(q.text.contains("19/12")); XCTAssertEqual(p.begun, 1, "a plain number needs no page")
        XCTAssertTrue(m.prompts.isEmpty && f.prompts.isEmpty && w.performed.isEmpty)
    }
    func testAPlainSumStillShowsInCalculator() async { let w = World(); _ = await agent(w, FakeModel("m"), Paper()).handle(Request(text: "what is 48 times 17", origin: .typed)); XCTAssertFalse(w.performed.isEmpty) }
    func testACheckedAnswer() async {
        let p = Paper(), m = FakeModel("m", [.say(result("5/18"))]), g = FakeGate(), o = await agent(World(), m, p, gate: g).handle(ask)
        XCTAssertEqual(o.text, "5/18"); XCTAssertTrue(p.checked.contains("every case was counted")); XCTAssertEqual(m.prompts.count, 1); XCTAssertGreaterThan(g.spent, 0)
        XCTAssertEqual(((p.blocks[1]["items"] as? [[String: Any]])?[0]["tex"] as? String), #"\frac{10}{36} = \frac{5}{18}"#, "one stroke is enough")
    }
    func testAWrongAnswerIsSolvedAgainBeforeAnyoneSeesIt() async {
        let p = Paper(), m = FakeModel("m", [.say(result("1/4")), .say(result("5/18"))]), o = await agent(World(), m, p).handle(ask)
        XCTAssertEqual(o.text, "5/18"); XCTAssertEqual(m.prompts.count, 2); XCTAssertEqual(p.blocks.filter { $0["t"] as? String == "title" }.count, 1); XCTAssertFalse("\(p.blocks)".contains("1/4"))
    }
    func testAnAnswerThatStaysWrongSaysSo() async {
        let p = Paper(), o = await agent(World(), FakeModel("m", [.say(result("1/4")), .say(result("1/4"))]), p).handle(ask)
        XCTAssertTrue(o.text.hasSuffix("(careful: a second calculation finds a different result)"), o.text); XCTAssertTrue(p.checked.hasPrefix("Not confirmed"))
    }
    func testNoCheckIsSaidPlainly() async {
        let p = Paper(), o = await agent(World(), FakeModel("m", [.say(#"{"t":"result","answer":"5/18","checks":[]}"# + "\n" + #"{"t":"working","items":[{"say":"x","tex":"y"}]}"#)]), p).handle(ask)
        XCTAssertTrue(o.text.hasSuffix("(not checked by a second calculation)")); XCTAssertEqual(p.checked, "Not checked by a separate calculation.")
    }
    func testWhatIsNoMathematicsGoesOnAsBefore() async {
        let p = Paper(), f = FakeModel("f", [.say("done|Hello.")]), o = await agent(World(), FakeModel("m", [.say(#"{"t":"not"}"#)]), p, fast: f).handle(ask)
        XCTAssertEqual(o.text, "Hello."); XCTAssertEqual(p.begun, 0)
    }
    func testAModelThatFailsIsNoAnswer() async { let o = await agent(World(), FakeModel("m", [.fail("no network")]), Paper()).handle(ask); XCTAssertNotEqual(o.kind, .done) }
    func testTheRemarkStaysForASolution() {
        for q in ["Montre-moi la solution de x^5 - x = 1", "show me the solution of x^5 - x = 1", "prove x"] { XCTAssertFalse(MathRequest.isProof(q), q) }
        for q in ["prove that n^2 is even", "Montre que 7 divise 21", "Démontre-moi que n^5 - n est divisible par 30", "give a proof that 2 is prime"] { XCTAssertTrue(MathRequest.isProof(q), q) }
    }
    final class Deaf: ModelProvider, @unchecked Sendable {
        let name = "deaf"; func start(instructions: String) async throws { throw GlideError.unsupported("no Claude Code") }
        func turn(_ text: String) -> AsyncStream<ModelEvent> { AsyncStream { $0.finish() } }; func turn(_ text: String, picture: Sight?) -> AsyncStream<ModelEvent> { turn(text) }
        func interrupt() async {}; func stop() async {}; func forgetPictures() async {}
    }
    func testWithoutTheSolverTheRequestGoesOn() async {
        let p = Paper(), f = FakeModel("f", [.say("done|Hello.")]), a = agent(World(), FakeModel("m"), p, fast: f); a.mathModel = { Deaf() }
        let o = await a.handle(ask); XCTAssertEqual(o.text, "Hello."); XCTAssertEqual(p.begun, 0)
    }
    func testQuitStopsTheSolver() async {
        let m = FakeModel("m", [.hang(#"{"t":"result""#)]), w = MathWriter(make: { m }), t = Task { await w.solve("x", .en, live: { true }, onCost: { _ in }, begin: {}, block: { _ in }) }
        _ = await until { !m.prompts.isEmpty }; await w.quit(); let end = await t.value; if case .solved = end { XCTFail("\(end)") }; XCTAssertEqual(m.prompts.count, 1)
        let again = await w.solve("y", .en, live: { true }, onCost: { _ in }, begin: {}, block: { _ in }); XCTAssertEqual(again, .stopped)
    }
    func testStopEndsIt() async {
        let s = StopSignal(), m = FakeModel("m", [.hang(#"{"t":"result""#)]), a = agent(World(), m, Paper(), stop: s), t = Task { await a.handle(ask) }
        _ = await until { !m.prompts.isEmpty }; s.stop(); let o = await t.value; XCTAssertEqual(o.kind, .stopped)
    }
    func testWhichRequestsAreMathematics() {
        for q in ["derivative of x^3 ln(x)", "solve e^x = 3x", "prove that the square root of 2 is irrational", "A train leaves at 9 at 80 km/h, another at 10 at 120 km/h. When will the second catch up?", "une urne contient 5 boules rouges et 3 bleues, on en tire 3, quelle est la probabilité d'en avoir 2 rouges", "how many different arrangements of the letters in BANANA are there, with 6 letters", "find the maximum of x^3 - 3x + 1 on [-2, 3]", "démontre que n^5 - n est divisible par 30"] { XCTAssertTrue(MathRequest.wants(q), q) }
        for q in ["What is the best phone under 500 euros with 256 GB", "Find a train from Paris to Lyon at 8 for 2 adults under 50 euros", "How many minutes until 15:30", "What are the 3 best scenes in The Matrix", "What is 15 percent of 240 euros and send it to Marie", "Trouve un train de Paris à Lyon pour 2 personnes à moins de 50 euros", "Quel est le meilleur téléphone à moins de 500 euros avec 256 Go", "Combien de minutes jusqu'à 15h30"] { XCTAssertFalse(MathRequest.wants(q), q) }
        for q in ["what is the weather in 2 hours", "how much is a flight to Rome for 2 people", "how long is the drive from Paris to Lyon", "explain how derivatives work", "open the file report 2", "how many unread emails do I have", "set a timer for 5 minutes", "what's 20 dollars in euros", "write an email to Lea about the 3 invoices", "remind me in 2 hours", "how do I solve a conflict with my boss", "show me how to split a cell", "what is the average price of a house in Lyon", "turn the volume to 30 percent", "translate prime numbers into French", "play x 2", "find the largest file on my mac"] { XCTAssertFalse(MathRequest.wants(q), q) }
    }
}
