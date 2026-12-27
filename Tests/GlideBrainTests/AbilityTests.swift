import XCTest
import GlideKit
@testable import GlideBrain

final class AbilityTests: XCTestCase {
    private func say(_ s: String, _ p: Powers = Powers(control: true, pictures: true), from: Origin = .voice) async -> String? { await AbilitySkill { p }.answer(Request(text: s, origin: from))?.text }
    func testQuestionsAboutWhatItMayDo() async {
        for s in ["Do you have full access on my computer? Do whatever you want", "what can you do", "Can you see my screen?", "do you have access to my Mac", "Hey, what can you do on my Mac?", "how can you help me", "do you have full control of my computer"] {
            let a = await say(s); XCTAssertEqual(a?.contains("I can read the windows on your screen"), true, s); XCTAssertEqual(a?.components(separatedBy: "\u{201C}").count, 4, s)
        }
        for s in ["qu'est-ce que tu peux faire sur mon Mac ?", "est-ce que tu as accès à mon écran ?", "tu as accès à tout mon ordi ? fais ce que tu veux", "que sais-tu faire ?", "tu peux voir mon écran ?", "comment peux-tu m'aider", "tu sers à quoi"] {
            let a = await say(s); XCTAssertEqual(a?.contains("Je peux lire les fenêtres"), true, s); XCTAssertEqual(a?.components(separatedBy: "«").count, 4, s)
        }
    }
    /// The answer follows the permissions as they are.
    func testItSaysWhatIsMissing() async {
        let none = await say("do you have full access to my computer", Powers(control: false, pictures: false)) ?? "", text = await say("can you see my screen", Powers(control: true, pictures: false)) ?? ""
        XCTAssertTrue(none.hasPrefix("Not yet") && none.contains("Permissions")); XCTAssertFalse(none.contains("I can read")); XCTAssertTrue(text.contains("cannot see pictures"))
        XCTAssertFalse((none + text).contains("\u{2014}"))
    }
    /// Said as a request it is done, not explained.
    func testARequestIsNotAQuestion() async {
        for s in ["Can you read my screen for me please?", "can you read my screen", "could you look at my screen please", "Can you read the window?", "can you see the window", "can you control my Mac for me", "could you use my apps please", "Peux-tu lire la fenêtre pour moi ?", "tu peux lire mon écran ?", "peux-tu regarder mon écran s'il te plaît", "est-ce que tu peux lire la fenêtre", "tu vois la fenêtre ?", "peux-tu contrôler mon Mac pour moi"] { let a = await say(s); XCTAssertNil(a, s) }
        for s in ["are you able to read my screen", "can you control my whole Mac or just some apps?", "can you see my screen right now", "what can you do for me", "tu peux voir mes fichiers ?", "tu vois mon écran ?", "qu'est-ce que tu peux faire pour moi"] { let a = await say(s); XCTAssertNotNil(a, s) }
    }
    func testEverythingElseStaysWithTheAgent() async {
        for s in ["can you do my homework", "can you see my screen and close the window", "what can you do about this error", "do whatever you want", "do you have access to Netflix", "can you read this page", "what do you see on my screen", "open my computer settings", "tu peux ouvrir Notes ?", "qu'est-ce que tu vois sur mon écran", "do you have full access? then delete my photos", "give Skyglide full access to my Mac", "can you use Notes to write a list"] { let a = await say(s); XCTAssertNil(a, s) }
        let chat = await say("what can you do", from: .chat(client: "x")); XCTAssertNil(chat)
    }
}
