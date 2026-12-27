import GlideKit
import XCTest
@testable import GlideVoice

final class WakeNameTests: XCTestCase {
    /// What recognisers write for the name. Taken from real output on spoken test files, in both languages.
    static let calls: [(String, WakeName.Form)] = [
        ("Hey Skyglide", .hey), ("Hey, Sky Glide.", .hey), ("hey sky", .hey), ("Hey Skye,", .hey), ("Hey glide", .hey), ("Hey Sky Glides", .hey), ("high sky glide", .hey), ("Hi, Sky Glide", .hey),
        ("A Sky Glide", .hey), ("They Sky Glide", .hey), ("Hey Skydlide", .hey), ("Hey guy glide", .hey), ("Um, hey Skyglide", .hey), ("Hé Skyglide", .hey), ("Eh Sky Glide", .hey),
        ("Et Skyblade", .hey), ("Et Sky", .hey), ("K Sky Glide", .hey), ("Et Skyde", .hey), ("Hé skaï glaïde", .hey), ("Okay, sky glide", .bare), ("Okay, sky", .bare),
        ("Eglide", .hey), ("Eglide,", .hey), ("Hey, Glade", .hey), ("Eggly", .hey), ("Eglie", .hey), ("Egg Lai", .hey), ("Egg lie", .hey), ("Heyglide", .hey), ("Hé glaïd", .hey),
        ("Skyglide", .bare), ("Sky glide,", .bare), ("Sky Glide", .bare), ("Glide", .bare), ("glide,", .bare), ("Skylide", .bare), ("Skydlide", .bare), ("Skybleed", .bare), ("Skylde", .bare), ("Glaïde", .bare), ("Glade", .bare),
        ("Hey, Glade.", .hey), ("Skeglade", .bare), ("Skybllade", .bare), ("Et Skyyde", .hey), ("Est- Sky", .hey), ("Es Sky", .hey), ("Skay Glade", .bare),
    ]
    static let never = [
        "Église", "Église Saint-Paul", "Egg", "Eggs are ready", "Egg salad", "Ugly", "Ugly shoes", "Aglow", "Elide", "Eagle", "Hey Gladys", "Hey glad to see you", "Églantine arrive", "Big lights", "Hey lie down", "Agile",
        "Hey Siri", "Hey Siri open Notes", "Dis Siri", "Hey guys", "Hey guys, open the door", "Hey Skylar", "Hey Skyler, come here", "Hey Alexa", "OK Google", "Hey Scott", "Hey, is this on", "Hi", "Hey",
        "The sky is blue", "the sky glide", "Sky News is on", "sky", "Sky is blue", "Skype", "Skype is ringing", "Skyline", "Hey skyline", "Skylight", "Skyward", "Skydive", "Skydiving is fun", "Skyscraper", "Skydiver",
        "I use Skyglide", "Open Skyglide", "tell me about sky glide", "Birds glide over the lake", "a glide path", "Glide path", "glide over the hill", "Glider", "Glade is a word", "Glide ratio", "gliding", "Global", "Glad to see you",
        "Skyglide is a good app", "Sky glide was here", "This guy glides", "This guy", "Slide over", "Guide me", "My guide", "Lied", "Escalier", "Est-ce qu'il ouvre", "Qu'est-ce qui ouvre", "Eh bien", "Et ce soir", "Et ce qui compte",
        "Il glisse", "Le ciel", "J'utilise Skyglide", "Skyglide est bien", "Glisse le fichier", "Église", "Et il glisse", "K", "", " ", "...", "He glides over the ice", "He glides", "He glide over it", "Hey Clyde", "Clyde", "Blade", "Bleed", "Hey blade", "Est-ce que Sky est là", "Est-ce Sky", "C'est Sky", "Est skyline",
    ]
    func testCallsAndNearMisses() {
        var missed: [String] = [], false_: [String] = []
        for (s, form) in Self.calls {
            if WakeName.find(s)?.form != form { missed.append(s) }
            for (rest, l) in [("open Notes", " "), ("ouvre Notes", ", "), ("est-ce que tu m'entends", ", ")] {
                let whole = s.trimmingCharacters(in: .punctuationCharacters) + l + rest
                if WakeName.cut(whole) != rest { missed.append(whole + " -> " + WakeName.cut(whole)) }
            }
        }
        for s in Self.never where WakeName.find(s) != nil { false_.append(s) }
        print("MEASURED names: \(Self.calls.count * 4) calls, \(missed.count) missed. \(Self.never.count) near misses, \(false_.count) false starts")
        XCTAssertEqual(missed, []); XCTAssertEqual(false_, [])
    }
    func testCutKeepsTheRequestAsItWasSaid() {
        for (a, b) in [("Hey Skyglide, open Notes and write “Hello Marie”.", "open Notes and write “Hello Marie”."), ("Skyglide. Skyglide, ouvre Safari", "ouvre Safari"), ("Hey sky. Hey sky, stop", "stop"),
                       ("Hey Sky Glide, 20% of 80", "20% of 80"), ("Hey glide, what's the sky glide app", "what's the sky glide app"), ("Open Skyglide settings", "Open Skyglide settings"), ("Skyglide, is it raining", "is it raining"), ("Hey Skyglide", "")] {
            XCTAssertEqual(WakeName.cut(a), b)
        }
        // The last reading may spell the first word differently. It must not lose a word of the request for that.
        for s in ["Okay, Sky Glide open Notes", "Pay Sky Glide open Notes", "Play Sky open Notes", "Hey Sky open Notes"] { XCTAssertEqual(WakeName.find(s, again: true)?.rest, "open Notes", s) }
        for s in ["The sky open Notes", "Clear sky open Notes", "This sky glide open Notes"] { XCTAssertNil(WakeName.find(s, again: true), s) }
        // The fast lane and the model never see the name either.
        XCTAssertEqual(Phrase.clean("Hey Skye, open Notes"), Phrase.clean("open Notes")); XCTAssertEqual(Phrase.clean("Sky Glides, open Notes."), Phrase.clean("open Notes."))
    }
    /// What the recogniser really wrote for "Hey Glide" and "Glide" in the sentences of `WakeCorpus`.
    func testMoreMishearings() {
        for (t, rest) in [("A glide, be quiet.", "be quiet."), ("A glide close all the tabs", "close all the tabs"), ("I glide. Good morning", "Good morning"), ("Glides, are you listening?", "are you listening?"), ("Gline, open Notes", "open Notes")] { XCTAssertEqual(WakeName.find(t)?.rest, rest, t) }
        for t in ["A glide ratio of forty", "A glide path", "A glide is a slow step", "I glide down the hill", "I glide over it", "They glide, then stop", "Glides are sold in packs", "Glide wax is for skis", "Glide waxes for skis"] { XCTAssertNil(WakeName.find(t), t) }
        // Only once the name was heard: the last reading spells it as it likes.
        XCTAssertEqual(WakeName.find("Kay glide turned the volume down.", again: true)?.rest, "turned the volume down."); XCTAssertNil(WakeName.find("Kay glide turned the volume down.")); XCTAssertNil(WakeName.find("The glide turned", again: true))
        XCTAssertEqual(WakeName.find("Ein agrandit le texte.", heardAs: "Big line, bang", again: true)?.rest, "agrandit le texte."); XCTAssertNil(WakeName.find("Ein agrandit le texte.", heardAs: "Big line, bang"))
        XCTAssertEqual(WakeName.find("Gin", heardAs: "Line.")?.form, .bare); XCTAssertNil(WakeName.find("Gin tonic", heardAs: "Gin tonic")); XCTAssertNil(WakeName.find("La ligne est coupée", heardAs: "Line, a cooper"))
        for t in ["Gl est une très bonne application", "Glaïd était lent"] { XCTAssertTrue(WakeName.isTalkedAbout(t), t) }
        XCTAssertFalse(WakeName.isTalkedAbout("Gl est-ce que tu m'entends")); XCTAssertEqual(WakeName.cutTail("laine baisse le volume"), "baisse le volume"); XCTAssertEqual(WakeName.cutTail("aide-moi"), "aide-moi")
    }
    static let firstWords = """
        open close clear copy call create change check click mark make move mail mute play plan paste pause print post read reply remind rename stop start send search select show save scroll skip find fill write look list load turn type tell translate take text next back what when where which who why how can could is are do does did will would should delete drag undo give help add book buy order download upload install update raise lower increase decrease dim lock unlock log go come run launch quit exit switch set put get keep continue resume repeat say speak explain describe summarize summarise compare compute calculate count convert draw paint design build fix improve correct edit cut crop resize zoom record watch listen let leave join share invite answer accept decline cancel schedule wake sleep restart remove empty bring hide connect disconnect enable disable use try test think learn teach research analyze analyse review organize sort group merge split export import please be need want
        ouvre ouvrez ouvrir ferme fermez cherche cherchez clique copie colle cree crée change coche marque mets mettez montre lance lis envoie écris efface enregistre trouve tape traduis tourne supprime range réponds rappelle remets donne dis aide annule arrête quel quelle quels quelles quand comment combien pourquoi où qui que quoi est peux peut pourrais ajoute ajoutez monte montez baisse baissez allume allumez éteins éteignez fais faites va vas viens reviens descends remonte augmente diminue achète achetez commande réserve télécharge installe explique décris résume compare calcule compte convertis dessine peins construis répare corrige améliore modifie coupe découpe agrandis réduis renomme déplace vide verrouille déverrouille quitte passe appelle téléphone regarde écoute joue continue reprends recommence répète lève laisse partage invite accepte refuse planifie programme réveille redémarre affiche cache connecte déconnecte active désactive utilise essaie teste apprends analyse organise trie prends prépare garde surveille vérifie confirme imprime sauvegarde exporte importe valide sélectionne choisis il je tu on c la le les un une des mon ma mes
        """.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    /// The first word of a request is never taken for a part of the name, whichever way the two ears spell it.
    func testNoFirstWordIsLost() {
        var lost: Set<String> = []
        for v in Self.firstWords {
            let ask = "\(v) du lait à la liste"
            for name in ["Hey Glide, ", "Glide, ", "Hé glaïde, ", "Hey Skyglide "] where WakeName.cut(name + ask) != ask { lost.insert("\(name)\(v)") }
            for (before, english) in [("Et ", "Big light, do lay."), ("Hé ", "Big line, the lay."), ("", "Big line, do lay."), ("", "Eglide, do lay."), ("Eh ", "This guy, do lay."), ("Églade ", "Eglide, do lay."), ("Gin ", "Line, do lay")] {
                for again in [false, true] { if let f = WakeName.find(before + ask, heardAs: english, again: again), !f.rest.hasSuffix(ask) { lost.insert("\(before)\(v) / \(english) \(again)") } }
            }
            if let f = WakeName.find("Kay glide " + ask, again: true), f.rest != ask { lost.insert("Kay \(v)") }
            if WakeName.cutTail(ask) != ask { lost.insert("tail \(v)") }
        }
        print("MEASURED first words: \(Self.firstWords.count) tried, \(lost.count) ways to lose one"); XCTAssertEqual(lost.sorted().prefix(12), [])
    }
    func testANearMissNeedsAnOrderAfterIt() {
        for t in ["I glide, and then I fall", "I glide, you know", "I glide.", "A glide.", "A glide, she said", "Hi, glide is my favourite word"] { XCTAssertNil(WakeName.find(t), t) }
        XCTAssertEqual(WakeName.cutTail("laine mérinos, trouve le prix"), "laine mérinos, trouve le prix"); XCTAssertEqual(WakeName.cut("Hey Glide, laine mérinos, trouve le prix"), "laine mérinos, trouve le prix"); XCTAssertEqual(WakeName.cutTail("ligne deux"), "ligne deux")
    }
    func testStopAndUnfinished() {
        for s in ["stop", "Stop.", "stop it", "Arrête !", "arrête", "arrête-toi", "Arrête tout"] { XCTAssertTrue(WakeName.isStop(s), s) }
        for s in ["stop the timer", "stop at noon", "don't stop", "arrête la musique", ""] { XCTAssertFalse(WakeName.isStop(s), s) }
        for s in ["open Notes and", "send it to", "open the", "write hello,", "search for um"] { XCTAssertTrue(WakeName.isUnfinished(s, .en), s) }
        for s in ["open Notes", "turn it on", "log in", "what is this for?", ""] { XCTAssertFalse(WakeName.isUnfinished(s, .en), s) }
        for s in ["ouvre Notes et", "écris à", "cherche des", "ouvre l'"] { XCTAssertTrue(WakeName.isUnfinished(s, .fr), s) }
        for s in ["va sur", "cherche un vol sur", "ouvre", "Ouvrez"] { XCTAssertTrue(WakeName.isUnfinished(s, .fr), s) }
        for s in ["open", "Search.", "go on", "Set a timer", "compare", "book a table."] { XCTAssertTrue(WakeName.isUnfinished(s, .en), s) }
        for s in ["clique dessus", "je suis sûr", "va sur YouTube"] { XCTAssertFalse(WakeName.isUnfinished(s, .fr), s) }
        for s in ["ouvre Notes", "mets-le là", "descends un peu"] { XCTAssertFalse(WakeName.isUnfinished(s, .fr), s) }
    }
    func testAnswersToACard() {
        for s in ["yes", "Yes, send it.", "ok go ahead", "yes please", "send it", "Oui, envoyez-le", "d\u{2019}accord", "vas-y"] { XCTAssertEqual(SpokenReply(s), .yes, s) }
        for s in ["no", "No, don't send it", "no thanks", "cancel", "non merci", "Non, n\u{2019}envoie pas"] { XCTAssertEqual(SpokenReply(s), .no, s) }
        for s in ["no, send it to Paul", "yes, but open Notes first", "send it tomorrow", "oui ouvre Mail", "nothing", "", "open Notes"] { XCTAssertNil(SpokenReply(s), s) }
    }
    /// The key went down again before the first words were read.
    func testAnotherPressTakesNothingAway() {
        var p = SpokenParts()
        p.begin(1); XCTAssertEqual(p.ended(1, "open Notes"), .request("open Notes")); XCTAssertTrue(p.isEmpty)
        p.begin(2); p.begin(3); XCTAssertEqual(p.ended(3, ""), .wait, "a tap"); XCTAssertEqual(p.ended(2, "move the invoices"), .request("move the invoices"))
        p.begin(4); p.begin(5); XCTAssertEqual(p.ended(4, "move the invoices"), .wait); XCTAssertEqual(p.ended(5, "to the archive"), .request("move the invoices to the archive"))
        p.begin(6); XCTAssertEqual(p.ended(6, ""), .nothing); p.begin(7); p.forget(); XCTAssertEqual(p.ended(7, "open Notes"), .wait, "stopped")
    }
    /// Said within seconds of a request, without the name. Only what clearly goes on with it may touch the running task.
    func testARemarkDoesNotGoOnWithARequest() {
        for t in ["Yeah, I know it's definitely true.", "La si gité. Che von, photo.", "I think so too", "What do you want for dinner", "Ouais je sais", "C'est vrai", "Can you pass me the salt", "Notre voiture est là", "Nobody knows"] { XCTAssertFalse(WakeName.goesOn(t), t) }
        for t in ["and search for the last video", "no, the other one", "Actually, make it for six people", "wait a second", "make it blue", "en fait mets du bleu", "non, l'autre", "attends un peu", "et ajoute du lait", "plutôt en rouge"] { XCTAssertTrue(WakeName.goesOn(t), t) }
    }
}
