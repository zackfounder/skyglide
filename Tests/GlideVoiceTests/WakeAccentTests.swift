import GlideKit
import XCTest
@testable import GlideVoice

/// The name in a French accent. Both ears are wrong about it, each in its own way, and only together do they tell.
final class WakeAccentTests: XCTestCase {
    /// What the two really wrote, French first, and the request that is left.
    static let calls: [(String, String, WakeName.Form, String)] = [
        ("Escalier", "This guy.", .hey, ""), ("Escay", "This guy.", .hey, ""), ("Escalier ouvre le calendrier.", "This guy, you're a locale, laundry, eh.", .hey, "ouvre le calendrier."), ("L'escalier ouvre le calendrier.", "This guy, you, you, you.", .hey, "ouvre le calendrier."),
        ("Est- Sky descend un peu ?", "This guy did not...", .hey, "descend un peu ?"), ("Est-ce que il ouvre le calendrier ?", "This guy, you rule the calendar", .hey, "ouvre le calendrier ?"), ("Est-ce qu descend", "This guy is not a good.", .hey, "descend"), ("Esblade", "It's guideline.", .hey, ""),
        ("Et Skyylight descend un peu", "This guy, glide the song.", .hey, "descend un peu"), ("Et skyline", "This guidelines.", .hey, ""),
        ("Eglaïde", "Big light.", .hey, ""), ("Églade", "Eglide.", .hey, ""), ("Égllade ouvre le", "Eg glait, douvre le...", .hey, "ouvre le"), ("Élaïde", "Eglide.", .hey, ""), ("Églade ouvre le", "Et glai, douvre, le quenon.", .hey, "ouvre le"), ("Et ouvre le calendrier.", "Eg la, duro, le calendar, yeah.", .hey, "ouvre le calendrier."), ("Aig descend", "Big light, desson.", .hey, "descend"),
        ("Skylight descend un", "Sky glue, there's not...", .bare, "descend un"), ("Skyly ouvre le calendrier.", "Sky, glide, duro, le calendar, yeah.", .bare, "ouvre le calendrier."),
        ("Glde ouvre le calendrier.", "Glais d'ouvre le quelandrier.", .bare, "ouvre le calendrier."), ("Gyde descend", "I'm glad it's not a good.", .bare, "descend"), ("Glaye ouvre le", "The glide, duro, loquel...", .bare, "ouvre le")]
    /// Real French sentences and what the two really wrote for them, and pairs where one of the two is alone with its idea.
    static let never = [
        ("Escalier B", "Is Kalibi?"), ("Escalier de service", "Let's carry the service."), ("L'escalier est très", "L'escalier, tres."), ("Est-ce que tu viens demain", "That's because demand."), ("Est-ce qu'il ouvre le", "It's like, you know, like..."), ("Et ce gars-là, tu", "It's a gala to look."), ("Skyline de Paris", "Skilline de Paris."),
        ("Église Saint-Paul", "Eglise sample."), ("Église syole", "Agrees, the world."), ("Les glandines arrive", "Big long scene."), ("Et la glace au", "And like glass of"), ("Et la porte est", "De la porte ouverte."), ("Aigle royal dans", "Hey, glo royale, don't lose."), ("Aigle royale dans le", "Eg le royale dans le si."), ("Et Claude, tu viens", "Take load, Sylvia."),
        ("Élodie ouvre le", "They love the rule of Calum."), ("Esquipe", "It's cute, to you, TV."), ("Et ouvre le calendrier", "Hey, look, calendar, yeah."), ("Gladys ouvre la", "Gladys, Zulu,"), ("Et le guide descend", "Eh, Lagid,"), ("Glace à la", "Glass salamani."), ("Église le coucher ici", "Big, this, this, this."), ("Et glisse le fiche", "Eglise le fish."), ("Disque dur", "This could do"),
        ("Bigman à", "Big man, that alone."), ("Et la ligne", "Et la linie coupe."), ("10 dur plein", "This dure plan."),
        ("Ouvre le calendrier", "This guy"), ("Bonjour", "This guy"), ("Marie", "Big light"), ("Escalier", "Escalia"), ("Escalier", ""), ("", "This guy"), ("Elle ouvre la porte", "Big la porte"), ("Guide de voyage", "Glide"), ("Glace", "Glide"), ("Glisse", "Glide"), ("La skyline", "Sky glide"),
        // Talk about Skyglide, and the French ear missed the name.
        ("Skight State on", "Sky Glide is date on bond application."), ("Et la glace", "Et glass")]
    func testBothEarsTogether() {
        for (fr, en, form, rest) in Self.calls { let f = WakeName.find(fr, heardAs: en); XCTAssertEqual(f?.form, form, "\(fr) / \(en)"); XCTAssertEqual(f?.rest, rest, fr) }
        for (fr, en) in Self.never { XCTAssertNil(WakeName.find(fr, heardAs: en), "\(fr) / \(en)") }
        WakeName.choose("Jarvis"); defer { WakeName.choose("Glide") }
        XCTAssertNil(WakeName.find("Escalier", heardAs: "This guy."), "another name, other sounds")
    }

    /// Voices, requests and sentences that the spellings were not made from. GLIDE_WAKE=1, a few minutes.
    func testOtherVoices() async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_WAKE"] == "1" else { throw XCTSkip("long") }
        let files = WakeFromFileTests(), voices = ["Rocko (French (France))", "Flo (French (France))", "Sandy (French (France))", "Shelley (French (France))", "Amélie"]
        let names = ["Hé skaï glaïde", "Hé skaï", "Skaï glaïde", "Glaïde", "Hé glaïde"], asks = [(" mets de la musique", ["musique"]), (" cherche un restaurant", ["cherche", "restaurant"])]
        for (what, one) in [("one ear at a time", true), ("both together", false)] {
            let r = try await files.ready(.fr); r.forgetsText = one
            files.report("French accent, new voices, \(what)", try await files.calls(.fr, voices, names, asks, r))
        }
        let r = try await files.ready(.fr), c = try await files.misses(.fr, ["Thomas", "Jacques"] + voices, Self.hard, r); files.report("French sentences that begin like the name", c)
        XCTAssertLessThanOrEqual(c.woke, c.tried / 50)
    }
    static let hard = ["Escalier B, troisième étage", "L'escalier est très raide", "Est-ce que tu viens demain", "Et ce gars-là, tu le connais", "Skyline de Paris au coucher du soleil", "Églantine arrive demain", "Église Saint-Paul, à gauche", "Et la glace au chocolat", "Aigle royal dans le ciel", "Et là, il descend un peu",
        "Eh Claude, tu viens manger", "Hélène, viens ici", "Élodie ouvre le calendrier", "Et Skype, tu l'utilises", "Est-ce qu'il ouvre le calendrier", "Glace à la vanille", "Et Clyde, il fait quoi", "Et glisse le fichier ici", "Big Ben est à Londres", "Et la ligne est coupée",
        "Et ce guide, il est bien", "Est-ce gai comme chanson", "Et qui gagne le match", "Aide-moi à ranger", "Et Guy descend demain", "Et l'aide arrive quand", "Dis Guy, tu descends", "Des gaïacs en fleurs", "Glaïeuls et tulipes", "Et si on y allait", "Hé, les gars, on y va", "Ces gaillards sont forts"]
}
