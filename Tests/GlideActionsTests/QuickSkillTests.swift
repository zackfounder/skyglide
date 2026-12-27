import AppKit
import XCTest
import GlideKit
@testable import GlideActions

/// Stands in for this Mac, so nothing is ever really changed.
final class FakeMac: MacTouch, @unchecked Sendable {
    var level: Double? = 0.4, muted = false, playing: Bool? = false, listening: Bool? = false, keys = true, power: Battery? = Battery(percent: 82, charging: false, plugged: false, minutes: 200), space: Int64? = 123_400_000_000
    private(set) var did: [String] = []
    func volume() -> (level: Double, muted: Bool)? { level.map { ($0, muted) } }
    func setVolume(_ l: Double) -> Bool { guard level != nil else { return false }; level = l; did.append("volume \(Int((l * 100).rounded()))"); return true }
    func setMuted(_ on: Bool) -> Bool { muted = on; did.append("muted \(on)"); return true }
    func isPlaying() -> Bool? { playing }
    func isListening() -> Bool? { listening }
    func press(_ k: MediaKey) async -> Bool { guard keys else { return false }; did.append(k.rawValue); return true }
    func lock() async -> Bool { guard keys else { return false }; did.append("lock"); return true }
    func battery() -> Battery? { power }
    func freeSpace() -> Int64? { space }
    func openAppearance() async -> Bool { did.append("appearance"); return true }
}

final class QuickSkillTests: XCTestCase {
    let mac = FakeMac()
    static let paris = TimeZone(identifier: "Europe/Paris")!, at = ISO8601DateFormatter().date(from: "2026-12-26T14:05:00Z")!      // 15:05 in Paris, a Saturday
    func skill(twelve: Bool = false, settings: Bool = true) -> QuickSkill { QuickSkill(mac: mac, sum: { t, _ in "sum(\(t))" }, maySettings: { settings }, now: { Self.at }, zone: Self.paris, twelveHours: twelve) }
    func say(_ s: String, _ l: Language = .en, _ k: QuickSkill? = nil, from: Origin = .voice) async -> LocalAnswer? { await (k ?? skill()).answer(Request(text: s, origin: from, language: l)) }
    func check(_ all: [(String, String)], _ l: Language = .en, line: UInt = #line) async { for (s, want) in all { let a = await say(s, l); XCTAssertEqual(a?.text, want, s, line: line) } }

    func testTimeAndDate() async {
        await check([("What time is it?", "It’s 15:05"), ("hey Skyglide, what's the time please", "It’s 15:05"), ("Quelle heure est-il ?", "Il est 15 h 05"), ("il est quelle heure", "Il est 15 h 05"), ("Dis-moi l’heure", "Il est 15 h 05"),
                     ("What's the date today?", "It’s Saturday 26 December 2026"), ("what day is it", "It’s Saturday 26 December 2026"), ("Quel jour on est ?", "Nous sommes le samedi 26 décembre 2026"), ("on est le combien", "Nous sommes le samedi 26 décembre 2026"),
                     ("what day is tomorrow", "Tomorrow is Sunday 27 December 2026"), ("on est quel jour demain ?", "Demain, le dimanche 27 décembre 2026"),
                     ("What time is it in Tokyo?", "It’s 23:05 in Tokyo"), ("what time is it in New York", "It’s 09:05 in New York"), ("quelle heure est-il à Londres", "Il est 14 h 05 à Londres"), ("what time is it in Auckland", "It’s 03:05 in Auckland, Sunday 27 December")])
        let t = await say("what time is it", .en, skill(twelve: true)); XCTAssertEqual(t?.text, "It’s 3:05 PM")
    }
    func testBatteryAndDisk() async {
        await check([("How much battery do I have left?", "Battery at 82%, 3 h 20 min left"), ("il me reste combien de batterie ?", "Batterie à 82 %, encore 3 h 20 min"), ("how much disk space is left", "123 GB free on this Mac"), ("combien d'espace disque il me reste", "123 Go libres sur ce Mac")])
        mac.power = Battery(percent: 40, charging: true, plugged: true, minutes: 45); await check([("battery", "Battery at 40%, charging, full in 45 min")])
        mac.power = Battery(percent: 100, charging: false, plugged: true); await check([("batterie", "Batterie à 100 %, branchée")])
        mac.power = nil; await check([("battery level", "This Mac has no battery")])
        XCTAssertEqual(mac.did, [])
    }
    func testVolume() async {
        await check([("Turn the volume up", "Volume at 50%"), ("louder", "Volume at 60%"), ("baisse le son", "Volume à 50 %"), ("volume down", "Volume at 40%"), ("set the volume to 25", "Volume at 25%"), ("Mets le volume à trente-cinq pour cent", "Volume à 35 %"),
                     ("volume 80%", "Volume at 80%"), ("mets le son à fond", "Volume à 100 %"), ("volume up", "The volume is already at its highest"), ("turn the volume down by twenty", "Volume at 80%"), ("baisse le volume de 10", "Volume à 70 %"),
                     ("set volume to max", "Volume at 100%"), ("volume to half", "Volume at 50%"), ("mets le volume à la moitié", "Volume à 50 %"), ("mets le volume à soixante-quinze", "Volume à 75 %"), ("volume à quatre-vingt-dix", "Volume at 90%"), ("what's the volume", "Volume at 90%")])
        let before = mac.did, a = await say("volume 150"); XCTAssertEqual(a?.ok, false); XCTAssertEqual(mac.did, before)
    }
    func testMuteAndUndo() async {
        let k = skill()
        var a = await say("coupe le son", .fr, k); XCTAssertEqual(a?.text, "Son coupé"); XCTAssertTrue(mac.muted); XCTAssertTrue(k.canUndo)
        a = await say("mute", .en, k); XCTAssertEqual(a?.text, "The sound is already off")
        a = await say("volume up", .en, k); XCTAssertEqual(a?.text, "Volume at 50%"); XCTAssertFalse(mac.muted, "louder means it should be heard")
        a = await say("undo", .en, k); XCTAssertEqual(a?.text, "Muted again"); XCTAssertTrue(mac.muted); XCTAssertEqual(mac.level, 0.4)
        a = await say("undo", .en, k); XCTAssertNil(a, "nothing of ours is left, so the agent undoes"); XCTAssertFalse(k.canUndo)
        _ = await say("volume 90", .en, k); a = await say("annule", .fr, k); XCTAssertEqual(mac.level, 0.4)
        _ = await say("volume 90", .en, k); _ = await say("write to Sam", .en, k); XCTAssertFalse(k.canUndo, "the agent acted since"); a = await say("undo", .en, k); XCTAssertNil(a); XCTAssertEqual(mac.level, 0.9)
    }
    func testInACallMuteIsLeftToTheAgent() async {
        mac.listening = true
        var a = await say("mute"); XCTAssertNil(a); a = await say("unmute"); XCTAssertNil(a); XCTAssertEqual(mac.did, [])
        a = await say("mute the sound"); XCTAssertEqual(a?.text, "Sound off")
    }
    func testNoVolumeOnThisOutput() async {
        mac.level = nil
        for s in ["volume up", "volume 40", "mute", "what is the volume"] { let a = await say(s); XCTAssertEqual(a?.ok, false, s) }
        XCTAssertEqual(mac.did, [])
    }
    func testMediaKeysOnlyWhenTheyDoWhatWasSaid() async {
        let k = skill()
        var a = await say("pause", .en, k); XCTAssertEqual(a?.ok, false); XCTAssertEqual(mac.did, [], "the same key would start the music")
        a = await say("next song", .en, k); XCTAssertEqual(a?.ok, false)
        a = await say("play some music", .en, k); XCTAssertEqual(a?.text, "I pressed play")
        mac.playing = true
        a = await say("play", .en, k); XCTAssertNil(a, "it would pause")
        a = await say("chanson suivante", .fr, k); a = await say("skip this song", .en, k); a = await say("previous track", .en, k); a = await say("mets la musique en pause", .fr, k); XCTAssertEqual(a?.text, "J’ai appuyé sur pause")
        a = await say("play", .en, k); XCTAssertEqual(a?.ok, true, "sound lingers for a moment after a pause we made ourselves")
        XCTAssertEqual(mac.did, ["play", "next", "next", "previous", "pause", "play"])
        mac.playing = nil; a = await say("pause", .en, skill()); XCTAssertNil(a, "unknown is not certain")
    }
    func testLockAndAppearance() async {
        await check([("Lock my Mac", "Locking the screen"), ("verrouille l'écran", "Je verrouille l’écran"), ("turn on dark mode", "Here is Appearance. Choose Dark."), ("désactive le mode sombre", "Voici le réglage Apparence. Choisissez Clair.")])
        XCTAssertEqual(mac.did, ["lock", "lock", "appearance", "appearance"])
        let no = await say("dark mode", .en, skill(settings: false)); XCTAssertNil(no, "the user's own rule for System Settings goes first"); XCTAssertEqual(mac.did.count, 4)
        mac.keys = false; let a = await say("lock the screen"); XCTAssertEqual(a?.ok, false)
    }
    func testConversions() async {
        await check([("12 miles in km", "12 miles ≈ 19.31 km"), ("What is 180 C in F?", "180 °C = 356 °F"), ("180°C in Fahrenheit", "180 °C = 356 °F"), ("convert 5 feet 10 inches to cm", "70 in = 177.8 cm"), ("350 degrees in celsius", "350 °F ≈ 176.67 °C"),
                     ("how many km is 12 miles", "12 miles ≈ 19.31 km"), ("how many minutes in 3 hours", "3 hours = 180 minutes"), ("90 minutes in hours", "90 minutes = 1.5 hours"), ("twelve miles in kilometers", "12 miles ≈ 19.31 km"), ("minus 40 F in C", "-40 °F = -40 °C"),
                     ("1,200 m in km", "1,200 m = 1.2 km"), ("100 km/h in mph", "100 km/h ≈ 62.14 mph"), ("5 mm to m", "5 mm = 0.005 m"), ("2.5 kg in lbs", "2.5 kg ≈ 5.51 lb"), ("10 gallons in litres", "10 US gallons ≈ 37.85 l")])
        await check([("12 miles en km", "12 miles ≈ 19,31 km"), ("combien font 180 degrés celsius en fahrenheit ?", "180 °C = 356 °F"), ("1,5 km en m", "1,5 km = 1\u{202F}500 m"), ("combien de minutes dans deux heures", "2 heures = 120 minutes"), ("vingt-cinq livres en kilos", "25 lb ≈ 11,34 kg"), ("1 200 m en km", "1\u{202F}200 m = 1,2 km")], .fr)
        let cold = await say("-300 c in f"); XCTAssertEqual(cold?.ok, false)
    }
    func testNumbersInWords() {
        for (s, l, want) in [("twenty five", Language.en, 25.0), ("one hundred and five", .en, 105), ("two thousand three hundred", .en, 2300), ("a hundred", .en, 100), ("three point five", .en, 3.5), ("quatre vingt dix sept", .fr, 97), ("soixante et onze", .fr, 71), ("quatre vingts", .fr, 80),
                             ("deux cent cinquante", .fr, 250), ("trois virgule cinq", .fr, 3.5), ("mille deux cents", .fr, 1200), ("vingt et un", .fr, 21), ("1,200", .en, 1200), ("1,2", .fr, 1.2), ("1 200", .fr, 1200)] { XCTAssertEqual(Numbers.value(s.split(separator: " ").map(String.init), l), want, s) }
        for s in ["two three", "twenty twelve", "and five", "five and", "hello", "", "1 2", "1.2.3", "thousand thousand"] { XCTAssertNil(Numbers.value(s.split(separator: " ").map(String.init), .en), s) }
        XCTAssertEqual(Numbers.inDigits("What is twenty-five times four?", .en), "what is 25 times 4 ?"); XCTAssertEqual(Numbers.inDigits("vingt pour cent de deux cents", .fr), "20 pour cent de 200")
    }
    func testSums() async {
        await check([("What is 48 times 17?", "sum(what is 48 times 17?)"), ("twenty five plus four", "sum(25 plus 4)"),
                     ("What is 48 times 17? Work it out in Calculator", "sum(what is 48 times 17)"), ("calcule 6 fois 7 dans la calculatrice", "sum(calcule 6 fois 7)")])
        XCTAssertFalse(QuickWords.phrases.keys.contains { $0.contains("(") || $0.contains(")") || $0.contains("|") })
        for s in ["what is 12 plus the total in Calculator", "write 2 plus 2 in Calculator notes", "open Calculator", "what is 9/11", "24/7", "how are you"] { let a = await say(s); XCTAssertNil(a, s) }
    }
    /// Every doubt belongs to the agent.
    func testWhatMustNotMatch() async {
        for s in ["turn up the music video", "what time is my flight", "play the next video on YouTube", "what time is it in the game", "what time is the meeting tomorrow", "set a timer for 5 minutes", "remind me in 5 minutes", "volume of a sphere with radius 3",
                  "turn up the brightness", "turn the volume up and open Notes", "turn it up. Then write to Sam", "next", "previous", "resume", "stop", "continue", "next step", "play chess", "play Despacito", "play music on Spotify", "pause the video", "mute the tab", "mute Sam", "mute me", "mute my microphone",
                  "lock", "lock the door", "lock the note", "lock this file", "dark mode in Slack", "turn on dark mode on this website", "12 dollars in euros", "20 euros en dollars", "10 livres", "12 km", "12 miles in kg", "5 in cm", "convert this to pdf", "12 cups in ml", "3 tons in kg", "from 5 to 10 km",
                  "what's the date of the invoice", "what day is the concert", "battery replacement cost", "how much battery does my iPhone have", "how much space is left in the document", "disk space on the server", "quelle heure est mon vol", "à quelle heure est le train", "monte le chauffage", "baisse le prix de 10",
                  "mets la musique de Daft Punk", "coupe la vidéo", "verrouille la porte", "volume", "set the volume in Spotify to 40", "don't mute the sound", "what does mute mean", "undo", "", "?", "wifi name", "augmente la luminosité", "send 12 miles in km to Sam", "write what time is it"] {
            let a = await skill(settings: true).answer(Request(text: s, origin: .voice)); XCTAssertNil(a, "\(s) → \(a?.text ?? "")")
            XCTAssertFalse(QuickSkill(mac: mac).knows(s, language: .en) && s != "undo", s)
        }
        XCTAssertEqual(mac.did, [])
    }
    func testNeverForAChat() async { let a = await say("mute the sound", from: .chat(client: "x")); XCTAssertNil(a); XCTAssertEqual(mac.did, []) }
    /// The event is made and looked at, never sent.
    func testTheMediaKeyIsMadeAsTheKeyboardMakesIt() throws {
        for (down, state) in [(true, 0xA), (false, 0xB)] {
            let e = try XCTUnwrap(NSEvent(cgEvent: try XCTUnwrap(RealMac.event(16, down: down))))
            XCTAssertEqual(e.type, .systemDefined); XCTAssertEqual(e.subtype.rawValue, 8); XCTAssertEqual(e.data1, 16 << 16 | state << 8)
        }
    }
    /// Reads only. What this Mac says must make sense, whatever it is.
    func testTheRealMacCanBeRead() {
        let m = RealMac()
        func time(_ n: String, _ f: () -> Void) {
            let v = (0..<30).map { _ -> Double in let a = DispatchTime.now().uptimeNanoseconds; f(); return Double(DispatchTime.now().uptimeNanoseconds - a) / 1e6 }, s = v.dropFirst().sorted()
            print(String(format: "MEASURED read %@: first %.1f ms, then p50 %.2f ms, p95 %.2f ms", n, v[0], s[14], s[27]))
        }
        time("volume") { _ = m.volume() }; time("playing") { _ = m.isPlaying() }; time("battery") { _ = m.battery() }; time("disk") { _ = m.freeSpace() }
        if let v = m.volume() { XCTAssertTrue((0...1).contains(v.level)) }
        if let b = m.battery() { XCTAssertTrue((0...100).contains(b.percent)) }
        XCTAssertGreaterThan(m.freeSpace() ?? 0, 0); XCTAssertNotNil(m.isPlaying()); XCTAssertNotNil(m.isListening())
    }
}
