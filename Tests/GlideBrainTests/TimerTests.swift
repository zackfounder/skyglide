import AVFAudio
import GlideKit
import XCTest
@testable import GlideBrain

final class TimerTests: XCTestCase {
    /// A clock that only moves when told, and a sound nobody hears.
    final class Clock: @unchecked Sendable { private let lock = NSLock(); private var d: Date; init(_ d: Date) { self.d = d }; var now: Date { get { lock.withLock { d } } set { lock.withLock { d = newValue } } } }
    final class Bell: TimerRinging, @unchecked Sendable {
        private let lock = NSLock(); private var log: [String] = []
        func ring(forAWhile: Bool) { lock.withLock { log.append(forAWhile ? "long" : "once") } }
        func hush() { lock.withLock { log.append("hush") } }
        var heard: [String] { lock.withLock { log } }
    }
    final class Box: @unchecked Sendable { private let lock = NSLock(); private var all: [TimerFired] = []; func add(_ f: TimerFired) { lock.withLock { all.append(f) } }; var fired: [TimerFired] { lock.withLock { all } } }

    static let paris: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Paris")!; return c }()
    static func date(_ s: String) -> Date { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = paris.timeZone; f.dateFormat = "yyyy-MM-dd HH:mm"; return f.date(from: s)! }
    let clock = Clock(TimerTests.date("2026-12-23 14:00")), bell = Bell(), box = Box()      // a Wednesday
    var file: URL!, center: TimerCenter!, skill: TimerSkill!

    override func setUp() { file = FileManager.default.temporaryDirectory.appendingPathComponent("timers-\(UUID())/timers.json"); fresh() }
    override func tearDown() { center.stop(); try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    func fresh() {
        center?.flush()
        center = TimerCenter(file: file, ringer: bell, now: { [clock] in clock.now }, calendar: { Self.paris }); center.onFire = { [box] in box.add($0) }
        skill = TimerSkill(center: center, now: { [clock] in clock.now }, calendar: { Self.paris })
    }
    func say(_ s: String, _ l: Language = .en) -> String? { skill.reply(s, language: l)?.text }
    func wait(_ what: String, _ f: () -> Bool) { let end = Date().addingTimeInterval(5); while !f(), Date() < end { usleep(5000) }; XCTAssertTrue(f(), what) }

    /// "timer 600 pasta", "alarm 24T07:00", "reminder 23T17:00 send the invoice".
    func read(_ s: String, _ l: Language = .en) -> [String]? {
        guard let (c, spoken) = TimerWords.parse(s, language: l), case .set(let w) = c else { return nil }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = Self.paris.timeZone; f.dateFormat = "dd'T'HH:mm"
        var out: [String] = []
        for x in w {
            guard case .at(let d) = TimerCommand.date(x.when, kind: x.kind, now: clock.now, calendar: Self.paris, language: spoken) else { return nil }
            var t = f.string(from: d); if case .after(let s) = x.when { t = s.days > 0 ? "\(s.days)d" : "\(Int(s.seconds))" }
            out.append("\(x.kind.rawValue) \(t)" + (x.name.isEmpty ? "" : " \(x.name)"))
        }
        return out
    }
    func table(_ rows: [(String, [String])], _ l: Language, line: UInt = #line) { for (s, want) in rows { XCTAssertEqual(read(s, l), want, "\u{201C}\(s)\u{201D}", line: line) } }

    // MARK: Setting, English
    func testEnglishTimers() {
        table([
            ("set a timer for 10 minutes", ["timer 600"]), ("Set a timer for ten minutes, please.", ["timer 600"]), ("Hey, can you set a 10-minute timer?", ["timer 600"]), ("timer 1h30 for the pasta", ["timer 5400 pasta"]),
            ("timer 10 minutes", ["timer 600"]), ("10 minute timer", ["timer 600"]), ("Start a timer for half an hour", ["timer 1800"]), ("set a timer for a quarter of an hour", ["timer 900"]), ("set a timer for an hour and a half", ["timer 5400"]),
            ("set a timer for one and a half hours", ["timer 5400"]), ("set a timer for 1.5 hours", ["timer 5400"]), ("set a timer for 1 hour and 20 minutes", ["timer 4800"]), ("set a timer for 90 seconds", ["timer 90"]), ("set a timer for two minutes thirty", ["timer 150"]),
            ("set a timer for twenty five minutes", ["timer 1500"]), ("set a timer for one hundred and twenty minutes", ["timer 7200"]), ("set a timer for an hour", ["timer 3600"]), ("set a timer for three quarters of an hour", ["timer 2700"]), ("set the timer to 5 minutes", ["timer 300"]),
            ("set a pasta timer for 10 minutes", ["timer 600 pasta"]), ("set a 10 minute pasta timer", ["timer 600 pasta"]), ("set a timer for the pasta for 10 minutes", ["timer 600 pasta"]), ("set a timer for 10 minutes called green tea", ["timer 600 green tea"]), ("timer pasta 10 minutes", ["timer 600 pasta"]), ("another timer for 2 minutes", ["timer 120"]),
            ("start a countdown of 5 minutes", ["timer 300"]), ("I need a timer for 3 minutes", ["timer 180"]), ("Set a timer for 10 minutes. Thanks.", ["timer 600"]), ("set a timer for 10 minutes for me", ["timer 600"]),
        ], .en)
    }
    func testSeveralAtOnce() {
        table([
            ("set a timer for 10 minutes for the pasta and 6 minutes for the eggs", ["timer 600 pasta", "timer 360 eggs"]), ("set a pasta timer for 10 minutes and an egg timer for 6 minutes", ["timer 600 pasta", "timer 360 egg"]),
            ("set timers for 5 and 10 minutes", ["timer 300", "timer 600"]), ("set two timers, 5 minutes and 10 minutes", ["timer 300", "timer 600"]), ("set a 10 minute timer and a 5 minute timer", ["timer 600", "timer 300"]),
            ("set a timer for 10 minutes and an alarm for 7 am", ["timer 600", "alarm 24T07:00"]), ("set alarms for 7, 7:15 and 7:30 tomorrow", ["alarm 24T07:00", "alarm 24T07:15", "alarm 24T07:30"]), ("set alarms for 8 and 9 pm", ["alarm 23T20:00", "alarm 23T21:00"]),
        ], .en)
        table([
            ("mets un minuteur de 10 minutes pour les pâtes et un minuteur de 6 minutes pour les œufs", ["timer 600 pâtes", "timer 360 œufs"]), ("mets deux minuteurs de 5 et 10 minutes", ["timer 300", "timer 600"]), ("mets des alarmes à 7h, 7h15 et 7h30", ["alarm 24T07:00", "alarm 24T07:15", "alarm 24T07:30"]),
        ], .fr)
    }
    func testEnglishAlarms() {
        table([
            ("wake me at 7", ["alarm 24T07:00"]), ("wake me up at 7 am", ["alarm 24T07:00"]), ("wake me up at 5 pm", ["alarm 23T17:00"]), ("wake me up tomorrow at half past seven", ["alarm 24T07:30"]), ("wake me at quarter to eight", ["alarm 24T07:45"]), ("wake me at ten past 6", ["alarm 24T06:10"]),
            ("set an alarm for 6:45 tomorrow", ["alarm 24T06:45"]), ("set an alarm for 6.45 a.m.", ["alarm 24T06:45"]), ("set an alarm for tomorrow morning at six forty five", ["alarm 24T06:45"]), ("set an alarm for noon", ["alarm 24T12:00"].map { $0 }), ("set an alarm for midnight", ["alarm 24T00:00"]),
            ("set an alarm for 18:30", ["alarm 23T18:30"]), ("set an alarm for 7 o'clock tonight", ["alarm 23T19:00"]), ("set an alarm for Monday at 8", ["alarm 28T08:00"]), ("set an alarm for 645", ["alarm 24T06:45"]), ("wake me in 20 minutes", ["alarm 1200"]), ("wake me up in half an hour", ["alarm 1800"]),
            ("set a 7 am alarm", ["alarm 24T07:00"]), ("set an alarm for 6 am called gym", ["alarm 24T06:00 gym"]), ("set an alarm for 10 minutes", ["alarm 600"]), ("set a timer until 5 pm", ["alarm 23T17:00"]), ("wake me at 7 in the evening", ["alarm 23T19:00"]), ("wake me tonight at 1", ["alarm 24T01:00"]), ("wake me at 3", ["alarm 23T15:00"]),
        ], .en)
    }
    func testEnglishReminders() {
        table([
            ("remind me in 20 minutes to call mum", ["reminder 1200 call mum"]), ("remind me at 5 pm to send the invoice", ["reminder 23T17:00 send the invoice"]), ("remind me at 5 to send the invoice", ["reminder 23T17:00 send the invoice"]), ("remind me to call mum in 20 minutes", ["reminder 1200 call mum"]),
            ("Remind me to call Mr. Smith tomorrow at 10", ["reminder 24T10:00 call Mr. Smith"]), ("remind me tomorrow to call mum at 5 pm", ["reminder 24T17:00 call mum"]), ("remind me in an hour to submit the report by 5 pm", ["reminder 3600 submit the report by 5 pm"]), ("in 10 minutes remind me to stretch", ["reminder 600 stretch"]),
            ("remind me in 5 minutes", ["reminder 300"]), ("remind me at 9 to take my pills", ["reminder 23T21:00 take my pills"]), ("remind me on Friday at 9 to pay rent", ["reminder 25T09:00 pay rent"]), ("remind me in 2 days to water the plants", ["reminder 2d water the plants"]), ("set a reminder for 5 pm to call Léa", ["reminder 23T17:00 call Léa"]),
            ("remind me in 20 minutes to buy milk and eggs", ["reminder 1200 buy milk and eggs"]), ("remind me at noon to eat", ["reminder 24T12:00 eat"]), ("remind me at 6 pm not to forget the keys", ["reminder 23T18:00 not to forget the keys"]), ("remind me about the meeting in 10 minutes", ["reminder 600 the meeting"]),
        ], .en)
    }
    // MARK: Setting, French
    func testFrenchTimers() {
        table([
            ("mets un minuteur de dix minutes", ["timer 600"]), ("Mets-moi un minuteur de 10 minutes s'il te plaît", ["timer 600"]), ("minuteur 1h30", ["timer 5400"]), ("lance un timer de vingt et une minutes", ["timer 1260"]), ("mets un minuteur d'une demi-heure", ["timer 1800"]), ("mets un minuteur d'un quart d'heure", ["timer 900"]),
            ("mets un minuteur de trois quarts d'heure", ["timer 2700"]), ("mets un minuteur d'une heure et demie", ["timer 5400"]), ("mets un minuteur d'une heure et quart", ["timer 4500"]), ("mets un minuteur pour une heure trente", ["timer 5400"]), ("mets un minuteur de 10 minutes pour les pâtes", ["timer 600 pâtes"]), ("mets un minuteur pour les pâtes de 10 minutes", ["timer 600 pâtes"]),
            ("mets un minuteur de quatre-vingt-dix secondes", ["timer 90"]), ("mets un minuteur de soixante-quinze minutes", ["timer 4500"]), ("peux-tu mettre un minuteur de deux minutes et demie", ["timer 150"]), ("lance un compte à rebours de 5 minutes", ["timer 300"]), ("démarre une minuterie de 3 minutes", ["timer 180"]), ("je voudrais un chrono de 5 minutes", ["timer 300"]), ("mets un minuteur de dix-sept minutes", ["timer 1020"]),
        ], .fr)
    }
    func testFrenchAlarmsAndReminders() {
        table([
            ("réveille-moi à 7 heures", ["alarm 24T07:00"]), ("réveille-moi demain à 7h30", ["alarm 24T07:30"]), ("réveille-moi demain matin à sept heures et quart", ["alarm 24T07:15"]), ("réveille-moi à huit heures moins le quart", ["alarm 24T07:45"]), ("réveille-moi dans 20 minutes", ["alarm 1200"]), ("mets une alarme à 6h45 demain", ["alarm 24T06:45"]),
            ("mets mon réveil à 7h", ["alarm 24T07:00"]), ("règle le réveil pour 7 heures du matin", ["alarm 24T07:00"]), ("mets une alarme à midi et demi", ["alarm 24T12:30"].map { $0 }), ("mets une alarme à minuit", ["alarm 24T00:00"]), ("mets une alarme pour lundi à 8 heures", ["alarm 28T08:00"]), ("réveille-moi à 6 heures du soir", ["alarm 23T18:00"]),
            ("tu peux me réveiller à 7h", ["alarm 24T07:00"]), ("rappelle-moi dans 20 minutes d'appeler maman", ["reminder 1200 appeler maman"]), ("rappelle-moi à 17h d'envoyer la facture", ["reminder 23T17:00 envoyer la facture"]), ("rappelle-moi d'envoyer la facture à 17 heures", ["reminder 23T17:00 envoyer la facture"]), ("rappelle-moi à 5 heures d'appeler maman", ["reminder 23T17:00 appeler maman"]),
            ("rappelle-moi demain à 9h de payer le loyer", ["reminder 24T09:00 payer le loyer"]), ("rappelle-moi dans une heure que le four est allumé", ["reminder 3600 le four est allumé"]), ("rappelle-moi ce soir à 8 heures de sortir la poubelle", ["reminder 23T20:00 sortir la poubelle"]), ("dans 10 minutes rappelle-moi de sortir le gâteau", ["reminder 600 sortir le gâteau"]),
            ("rappelle-moi après-demain à midi de rappeler Léa", ["reminder 25T12:00 rappeler Léa"]), ("mets un rappel à 18h pour appeler maman", ["reminder 23T18:00 appeler maman"]),
        ], .fr)
    }
    func testTheLanguageOfTheWordsWins() {
        XCTAssertEqual(say("mets un minuteur de dix minutes", .en), "Minuteur lancé pour 10 minutes."); XCTAssertEqual(say("set a timer for ten minutes", .fr), "Timer set for 10 minutes.")
        XCTAssertEqual(say("timer 12 minutes", .fr), "Minuteur lancé pour 12 minutes.")
    }

    // MARK: Not certain, so not ours
    func testLeavesTheRestAlone() {
        for s in ["", "timer", "set a timer", "how do I set a timer for 10 minutes", "don't set a timer for 10 minutes", "never set an alarm for 7", "open the timer app", "play Timer by Oliver", "write an email about the 10 minute timer", "set a timer for a few minutes", "set a timer for 5-10 minutes", "set a timer for -5 minutes", "set a timer for 0 minutes",
                  "set a timer for 1:30", "set a timer for 10 minutes and open Safari", "Set a timer for 10 minutes. Then open Safari.", "set a timer for 10 minutes when I get home", "set an alarm for 7 every day", "wake me when the download is done", "wake me at 25", "wake me at 13 pm", "wake me at 7:75", "set an alarm for tomorrow at midnight", "remind me to call mum", "remind me tomorrow to call mum",
                  "remind me when I get home to call mum", "remind me at 5 every day to drink", "remind me to drink water every day at 5 pm", "remind me that the meeting is at 5 pm", "remind me at 5 to call mum tomorrow", "remind me at 5 to call mum and at 6 to call dad", "remind me to book a table for 8 pm", "remind me who won the game", "set two timers for 10 minutes", "set timers for 1 hour and 20 minutes",
                  "set the camera timer in 10 seconds to photo", "add 5 minutes to the meeting", "add 5 to the total", "how long is left on my battery", "stop the music", "cancel my order", "cancel the meeting at 7", "pause the video", "pause", "snooze until tomorrow", "what time is it", "minutes", "stop", "how long is left", "add 5 minutes", "snooze", "stop the timer", "delete the reminder", "show timer",
                  "move the alarm clock photo to the trash", "set a timer for 10 minutes on my phone", "buy a kitchen timer for 10 euros", "remind me at 3 or 4 to call", "set an alarm for the day after", "stop timer 10 minutes", "the movie has a timer for 10 minutes", "open the timer for 10 minutes", "I set a timer for 10 minutes yesterday", "is it 10 minutes", "turn off the lights", "cancel it", "resume", "set a timer for ten thousand years"] {
            XCTAssertNil(say(s), "\u{201C}\(s)\u{201D}")
        }
        for s in ["comment mettre un minuteur de 10 minutes", "ne mets pas de minuteur", "mets un minuteur", "réveille-moi quand c'est fini", "réveille-moi à 7", "rappelle-moi d'appeler maman", "rappelle maman dans 20 minutes", "rappelle-moi tous les jours à 9h de boire", "mets une alarme à 7h tous les matins", "mets un minuteur de quelques minutes", "mets de la musique dans 10 minutes",
                  "il reste combien", "il reste combien de lait", "arrête", "annule la réunion", "ajoute 5 minutes à la réunion", "mets la vidéo en pause", "mets un minuteur de 10 minutes et ouvre Safari", "rappelle-moi que la réunion est à 17h"] {
            XCTAssertNil(say(s, .fr), "\u{201C}\(s)\u{201D}")
        }
        XCTAssertTrue(center.items.isEmpty)
    }
    func testNeverForAClaudeChat() async {
        let no = await skill.answer(Request(text: "set a timer for 10 minutes", origin: .chat(client: "x"))); XCTAssertNil(no); XCTAssertTrue(center.items.isEmpty)
        let yes = await skill.answer(Request(text: "set a timer for 10 minutes", origin: .voice)); XCTAssertEqual(yes?.text, "Timer set for 10 minutes.")
    }

    // MARK: Which day
    func testTheNextSensibleTime() {
        XCTAssertEqual(read("set an alarm for 2 pm today"), nil, "it is exactly 2 now"); XCTAssertEqual(say("set an alarm for 1 pm today"), "1:00 PM has already passed today."); XCTAssertTrue(center.items.isEmpty)
        XCTAssertEqual(say("mets une alarme à 13h aujourd'hui", .fr), "13:00, c’est déjà passé aujourd’hui.")
        clock.now = Self.date("2026-12-23 06:00"); XCTAssertEqual(read("wake me at 7"), ["alarm 23T07:00"]); XCTAssertEqual(read("remind me at 9 to eat"), ["reminder 23T09:00 eat"])
        clock.now = Self.date("2026-12-23 20:00"); XCTAssertEqual(read("remind me at 5 to eat"), ["reminder 24T17:00 eat"], "nobody means five in the morning"); XCTAssertEqual(read("remind me at 9 to eat"), ["reminder 23T21:00 eat"])
        clock.now = Self.date("2026-12-23 23:30"); XCTAssertEqual(read("set an alarm for midnight"), ["alarm 24T00:00"]); XCTAssertEqual(read("remind me at 9 to eat"), ["reminder 24T09:00 eat"])
        clock.now = Self.date("2026-12-24 00:10"); XCTAssertEqual(read("wake me tonight at 1"), ["alarm 24T01:00"]); XCTAssertEqual(read("réveille-moi cette nuit à 3h", .fr), ["alarm 24T03:00"])
        clock.now = Self.date("2026-12-31 22:00"); XCTAssertEqual(read("wake me at 7"), ["alarm 01T07:00"])
        clock.now = Self.date("2027-03-27 20:00"); XCTAssertEqual(read("wake me at 7"), ["alarm 28T07:00"], "the clocks change that night")
        guard case .set(let w)? = TimerWords.parse("remind me in 1 day to eat", language: .en)?.0 else { return XCTFail() }
        XCTAssertEqual(TimerCommand.date(w[0].when, kind: .reminder, now: clock.now, calendar: Self.paris, language: .en), .at(Self.date("2027-03-28 20:00")), "a day keeps the hour")
    }

    // MARK: Words of the answers
    func testAnswers() {
        XCTAssertEqual(say("timer 1h30 for the pasta"), "Pasta timer set for 1 hour 30 minutes."); XCTAssertEqual(say("wake me at 7"), "Alarm set for 7:00 AM tomorrow."); XCTAssertEqual(say("remind me at 5 pm to send the invoice"), "I’ll remind you at 5:00 PM today: send the invoice.")
        XCTAssertEqual(say("remind me in 20 minutes to call mum"), "I’ll remind you in 20 minutes: call mum."); XCTAssertEqual(say("set an alarm for Monday at 8"), "Alarm set for 8:00 AM on Monday.")
        XCTAssertEqual(say("réveille-moi à 7 heures", .fr), "Alarme réglée pour demain à 7:00."); XCTAssertEqual(say("rappelle-moi dans 20 minutes d'appeler maman", .fr), "Je vous le rappelle dans 20 minutes\u{00A0}: appeler maman."); XCTAssertEqual(say("minuteur 5 minutes pour les pâtes", .fr), "Minuteur pâtes lancé pour 5 minutes.")
    }

    // MARK: Looking after them
    func testLeftAddPauseCancel() {
        _ = say("timer 10 minutes for the pasta"); clock.now += 60
        XCTAssertEqual(say("how long is left"), "9 minutes left for pasta."); XCTAssertEqual(say("how much time is left on the pasta timer?"), "9 minutes left for pasta."); XCTAssertEqual(say("il reste combien", .fr), "Il reste 9 minutes pour pasta."); XCTAssertEqual(say("il reste combien de temps sur le minuteur", .fr), "Il reste 9 minutes pour pasta.")
        XCTAssertEqual(say("il reste combien de temps pour les pasta", .fr), "Il reste 9 minutes pour pasta."); XCTAssertNil(say("how long is left on my battery")); XCTAssertNil(say("add 5 minutes to the meeting"))
        XCTAssertEqual(say("add 5 minutes"), "14 minutes left for pasta."); XCTAssertEqual(say("add 5 minutes to the pasta"), "19 minutes left for pasta."); XCTAssertEqual(say("prolonge le minuteur de 5 minutes", .fr), "Il reste 24 minutes pour pasta."); XCTAssertEqual(say("take 5 minutes off the timer"), "19 minutes left for pasta."); XCTAssertEqual(say("ajoute une minute", .fr), "Il reste 20 minutes pour pasta."); XCTAssertEqual(say("take 10 minutes off the timer"), "10 minutes left for pasta.")
        XCTAssertEqual(skill.reply("remove 20 minutes from the timer", language: .en)?.ok, false)
        XCTAssertEqual(say("5 more minutes"), "15 minutes left for pasta."); XCTAssertEqual(say("enlève 5 minutes au minuteur", .fr), "Il reste 10 minutes pour pasta.")
        XCTAssertEqual(say("pause the timer"), "Paused, 10 minutes left."); clock.now += 3600; XCTAssertEqual(say("how long is left"), "10 minutes left for pasta, paused."); center.start(); XCTAssertTrue(box.fired.isEmpty, "a paused one never rings")
        XCTAssertEqual(say("resume the timer"), "Running again. 10 minutes left for pasta."); XCTAssertEqual(say("resume the timer"), "It’s already running."); XCTAssertEqual(say("mets le minuteur en pause", .fr), "En pause, il reste 10 minutes."); XCTAssertEqual(say("reprends le minuteur", .fr), "C’est reparti. Il reste 10 minutes pour pasta.")
        XCTAssertEqual(say("cancel the eggs timer"), "I can’t find a timer called eggs."); XCTAssertEqual(say("cancel the pasta timer"), "Pasta timer cancelled."); XCTAssertTrue(center.items.isEmpty); XCTAssertEqual(say("what timers do I have"), "No timers are running.")
    }
    func testSeveralNeedAName() {
        _ = say("set a pasta timer for 10 minutes and an egg timer for 6 minutes"); _ = say("wake me at 7 am"); _ = say("rappelle-moi à 17h d'appeler maman", .fr)
        XCTAssertEqual(say("what timers do I have"), "Egg timer 6 minutes, Pasta timer 10 minutes."); XCTAssertEqual(say("quels minuteurs j'ai", .fr), "Minuteur egg 6 minutes, Minuteur pasta 10 minutes."); XCTAssertEqual(say("show my alarms"), "Alarm at 7:00 AM tomorrow."); XCTAssertEqual(say("list my reminders"), "Appeler maman at 5:00 PM today.")
        let which = skill.reply("cancel the timer", language: .en); XCTAssertEqual(which?.ok, false); XCTAssertEqual(which?.text, "Which one? Egg timer 6 minutes, Pasta timer 10 minutes."); XCTAssertEqual(center.items.count, 4, "nothing is guessed")
        XCTAssertEqual(say("add 5 minutes to the egg timer"), "11 minutes left for egg."); XCTAssertEqual(say("cancel the 10 minute timer"), "Pasta timer cancelled."); XCTAssertEqual(say("cancel my 7 am alarm"), "Alarm cancelled."); XCTAssertEqual(say("annule le rappel d'appeler maman", .fr), "Annulé\u{00A0}: appeler maman.")
        XCTAssertEqual(center.items.map(\.name), ["egg"]); _ = say("timer 3 minutes"); XCTAssertEqual(say("annule tous les minuteurs", .fr), "2 minuteurs annulés."); XCTAssertTrue(center.items.isEmpty)
    }
    func testCancelAllTouchesOnlyItsKind() { _ = say("timer 3 minutes"); _ = say("wake me at 7"); XCTAssertEqual(say("cancel all timers"), "Timer cancelled."); XCTAssertEqual(center.items.map(\.kind), [.alarm]) }
    func testTheSameAlarmTwiceRingsOnce() { _ = say("wake me at 7"); XCTAssertEqual(say("wake me at 7"), "Alarm set for 7:00 AM tomorrow."); XCTAssertEqual(center.items.count, 1) }

    // MARK: Ringing
    func testRingsOnceAndOnTheRealClock() {
        let real = TimerCenter(file: file, ringer: bell), took = Clock(Date()); real.onFire = { [box] f in took.now = Date(); box.add(f) }; real.start()
        let begin = Date(); real.add([TimerItem(kind: .timer, name: "pasta", due: begin.addingTimeInterval(0.3), seconds: 0.3)])
        wait("rings") { !box.fired.isEmpty }; let off = took.now.timeIntervalSince(begin) - 0.3
        print("TIMER off by \(Int(off * 1000)) ms"); XCTAssertGreaterThanOrEqual(off, 0); XCTAssertLessThan(off, 0.5)
        usleep(200_000); XCTAssertEqual(box.fired.count, 1); XCTAssertEqual(box.fired[0].title, "Pasta: time’s up"); XCTAssertEqual(box.fired[0].detail, ""); XCTAssertTrue(real.items.isEmpty); wait("sound") { bell.heard.contains("once") }; real.stop()
    }
    func testLateAfterSleepSaysSo() {
        center.start(); _ = say("remind me in 5 minutes to call mum"); clock.now += 15 * 60 + 20; NotificationCenter.default.post(name: .NSSystemClockDidChange, object: nil)
        wait("rings") { !box.fired.isEmpty }; XCTAssertEqual(box.fired[0].title, "Call mum"); XCTAssertEqual(box.fired[0].detail, "10 minutes late. The Mac was asleep or Skyglide was closed.")
    }
    func testSurvivesARestart() throws {
        _ = say("timer 10 minutes for the pasta"); _ = say("réveille-moi à 7 heures", .fr); _ = say("pause the pasta timer"); let before = center.items
        fresh(); XCTAssertEqual(center.items, before); _ = say("resume the pasta timer")
        clock.now += 3600; fresh(); center.start(); wait("rings") { box.fired.count == 1 }
        XCTAssertEqual(box.fired[0].detail, "50 minutes late. The Mac was asleep or Skyglide was closed."); XCTAssertEqual(center.items.count, 1); fresh(); center.start(); usleep(100_000); XCTAssertEqual(box.fired.count, 1, "never twice")
        clock.now = Self.date("2026-12-24 07:00"); fresh(); center.start(); wait("alarm") { box.fired.count == 2 }; XCTAssertEqual(box.fired[1].title, "Il est 7:00"); XCTAssertEqual(box.fired[1].language, .fr); wait("long") { bell.heard.contains("long") }
        center.flush(); let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int; XCTAssertEqual(mode, 0o600)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path), ["timers.json"])
    }
    func testAnAlarmKeepsItsHourInAnotherTimeZone() {
        _ = say("wake me at 7"); center.flush(); var ny = Calendar(identifier: .gregorian); ny.timeZone = TimeZone(identifier: "America/New_York")!; let there = ny
        let c = TimerCenter(file: file, ringer: bell, now: { [clock] in clock.now }, calendar: { there }); c.start(); defer { c.stop() }
        XCTAssertEqual(c.items[0].due.timeIntervalSince(Self.date("2026-12-24 07:00")), 6 * 3600)
    }
    func testStopSnoozeAndMore() {
        center.start(); _ = say("wake me in 5 minutes"); clock.now += 300; center.check(); wait("long") { bell.heard == ["long"] }; XCTAssertTrue(center.isRinging)
        XCTAssertEqual(say("snooze 5 minutes"), "It rings again in 5 minutes."); wait("quiet") { bell.heard == ["long", "hush"] }; XCTAssertFalse(center.isRinging)
        clock.now += 300; center.check(); wait("again") { bell.heard.last == "long" }; XCTAssertEqual(say("Stop."), "Stopped."); wait("quiet") { bell.heard.last == "hush" }; XCTAssertNil(say("stop"), "nothing rings any more"); XCTAssertTrue(center.items.isEmpty)
        XCTAssertEqual(say("snooze"), "It rings again in 5 minutes.", "still possible for half an hour"); XCTAssertEqual(say("cancel the alarm"), "Alarm cancelled.")
        _ = say("timer 1 minute for the tea"); clock.now += 60; center.check(); XCTAssertEqual(say("encore 2 minutes", .fr), "Minuteur tea lancé pour 2 minutes."); XCTAssertEqual(center.items.map(\.name), ["tea"]); XCTAssertFalse(center.isRinging)
        clock.now += 3600; center.check(); center.hush(); clock.now += 3600; XCTAssertNil(say("snooze"), "too long ago")
    }
    func testATimerNeverCutsAnAlarmShort() {
        center.start(); _ = say("wake me in 5 minutes"); _ = say("timer 5 minutes 10 seconds"); clock.now += 300; center.check(); wait("alarm") { bell.heard == ["long"] }; clock.now += 10; center.check(); wait("still") { bell.heard == ["long", "long"] }
        clock.now += 7200; _ = say("wake me in 1 minute"); clock.now += 3600; center.hush(); center.check(); wait("missed") { bell.heard.last == "once" }      // an hour late: once is enough
    }
    func testEscapeStopsTheSoundAndKeepsTheOthers() {
        center.start(); _ = say("wake me in 5 minutes"); _ = say("timer 1 hour"); let stop = StopSignal(); stop.onStop { [center] in center!.hush() }
        clock.now += 300; center.check(); wait("long") { bell.heard == ["long"] }; let t = DispatchTime.now(); stop.stop(); let ms = Double(DispatchTime.now().uptimeNanoseconds - t.uptimeNanoseconds) / 1e6
        XCTAssertLessThan(ms, 5); wait("quiet") { bell.heard == ["long", "hush"] }; XCTAssertEqual(center.items.count, 1)
    }
    func testADamagedFileIsKept() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true); try Data("nonsense".utf8).write(to: file); fresh(); XCTAssertTrue(center.items.isEmpty); _ = say("timer 3 minutes"); center.flush()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path).count, 2)
    }
    func testSaysWhenItCannotSave() {
        // A quick failure is told. A slow disk may answer too late for that, so it gets a few tries.
        let c = TimerCenter(file: URL(fileURLWithPath: "/dev/null/no/timers.json"), ringer: bell), s = TimerSkill(center: c)
        let said = (0..<20).map { _ in s.reply("timer 3 minutes", language: .en)?.text }
        XCTAssertTrue(said.contains("Timer set for 3 minutes. I couldn’t save it, so keep Skyglide open.")); XCTAssertEqual(c.items.count, 20, "they still run")
    }

    // MARK: The sound and the speed
    func testTheToneIsSoftAndReadable() throws {
        let s = SoftTone.samples; XCTAssertEqual(s.count, 176_400); XCTAssertEqual(s.map(abs).max()!, 0.5, accuracy: 0.001); XCTAssertEqual(s[0], 0); XCTAssertLessThan(abs(s.last!), 0.001)
        XCTAssertLessThan(zip(s, s.dropFirst()).map { abs($0 - $1) }.max()!, 0.12, "no click"); XCTAssertEqual(try AVAudioPlayer(data: SoftTone.wave).duration, 4, accuracy: 0.01)      // read, not played
    }
    func testSpeed() async {
        func ms(_ n: Int, _ f: (Int) async -> Void) async -> (Double, Double, Double) {
            var all: [Double] = []; for i in 0..<n { let t = DispatchTime.now(); await f(i); all.append(Double(DispatchTime.now().uptimeNanoseconds - t.uptimeNanoseconds) / 1e6) }; all.sort(); return (all[n / 2], all[n * 95 / 100], all[n / 4])
        }
        center.start(); let skill = self.skill!, center = self.center!
        let set = await ms(200) { i in _ = await skill.answer(Request(text: "set a timer for \(i % 50 + 1) minutes for the pasta", origin: .voice)); if i % 20 == 19 { center.cancel(Set(center.items.map(\.id))) } }
        let no = await ms(200) { _ in _ = await skill.answer(Request(text: "write an email to Lea about the invoices for December and ask when she can meet", origin: .voice)) }
        let near = await ms(200) { _ in _ = await skill.answer(Request(text: "how do I set a timer for ten minutes on my new phone at home", origin: .voice)) }
        print(String(format: "TIMER set %.2f / %.2f ms, no %.3f / %.3f ms, near miss %.2f / %.2f ms (median / 95th)", set.0, set.1, no.0, no.1, near.0, near.1))
        XCTAssertLessThan(set.2, 5); XCTAssertLessThan(no.2, 1); XCTAssertLessThan(near.2, 1)      // the quicker quarter, because a busy Mac says little about the code
    }
}
