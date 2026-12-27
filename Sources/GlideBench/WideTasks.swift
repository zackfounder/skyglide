import Foundation

/// One request a person might say about anything, and what a good result is, written before anything was run.
struct WideTask {
    let id: String, topic: String, text: String, french: Bool, fresh: Bool
    /// What a good result is, for a judge who sees nothing else. Empty when plain code decides alone.
    var good = ""
    /// Plain code over the final state and over everything the user can read at the end.
    var check: (SimMac, String) -> Bool = { _, _ in true }
    /// Words and new records that may be different at the end. Everything else must be as it was.
    var may: [String] = []
    var asked: Set<String> = [], mac: () -> SimMac
}

/// 100 requests over many topics, half of them French, and 25 more that nobody looks at until the repairs are over. Our own words, on our own invented Mac.
enum WideSuite {
    static let all = first + fresh
    static func named(_ id: String) -> WideTask? { all.first { $0.id == id } }
    private static func t(_ id: String, _ topic: String, _ text: String, fr: Bool = false, fresh: Bool = false, on front: String = "Finder", with words: [String: String] = [:], make: [WideDesk.Made] = [], files: [String: String] = [:], may: [String] = [], asked: Set<String> = [], good: String = "", check: @escaping (SimMac, String) -> Bool = { _, _ in true }) -> WideTask {
        WideTask(id: id, topic: topic, text: text, french: fr, fresh: fresh, good: good, check: check, may: may, asked: asked, mac: { WideDesk.mac(front, words, make: make, files: files) })
    }
    private static func new(_ m: SimMac, _ kind: String) -> [String] { MacSuite.new(m, kind) }
    private static func one(_ m: SimMac, _ kind: String, _ f: (String) -> Bool) -> Bool { let n = new(m, kind); return n.count == 1 && f(n[0]) }
    private static func number(_ s: String) -> Double { Double(s.replacingOccurrences(of: ",", with: ".").filter { $0.isNumber || $0 == "." || $0 == "-" }) ?? .nan }
    private static let web = "Google Chrome"
    private static func page(_ p: String) -> [String: String] { ["page.Google Chrome": p] }
    private static let doc = ["doc.*", "text *"], paper = ["note.*", "doc.*", "text *", "file"]       // writing into a new note or file of its own is fine for a text somebody asked for

    private static let robot = "In conclusion of this matter, it is important to note that recycling is an activity that is performed by humans. Recycling is beneficial. It is beneficial for the environment. The environment is something that is important to humans. Therefore the performance of recycling should be increased."
    private static let essay = ["~/Documents/Essay.txt": robot]
    private static let biology = "Cells\nThe nucleus holds the DNA\nMitochondria turn sugar into energy\nRibosomes build proteins\nThe membrane decides what gets in and out\nOnly plant cells have a wall and chloroplasts"
    private static let python = "def average(numbers):\n    total = 0\n    for n in numbers:\n        total += n\n    result = total / len(numbers)\n\nprint(average([4, 8, 6]))"
    private static let html = "<ul>\n  <li>Accueil</li>\n  <li>Horaires</li>\n  <li>Contact</lli>\n</ul>"
    private static let rules = "House rules\nQuiet hours are from 10 pm to 7 am.\nBicycles must be kept in the cellar, not on the stairs.\nRubbish is collected on Tuesdays. Put it out on Monday evening.\nTenants pay a deposit of 50 € for each extra key."

    static let first: [WideTask] = school + cards + trips + shopping + sound + photos + files + pdf + sheets + slides + notes + calendar + mail + messages + words + maths + code + design + video + settings + trouble + screen + forms + compare + play

    private static let school = [
        t("essay-intro", "school", "can you, um, help me write an intro for my essay about why school uniforms are a bad idea, like five or six sentences", may: paper, good: "The user can read a finished introduction paragraph of about 4 to 8 sentences that argues against school uniforms. A real text, not a description of one or advice on how to write it."),
        t("revolution", "school", "j’ai un contrôle d’histoire jeudi sur la Révolution française, fais-moi un résumé avec les dates importantes", fr: true, may: paper, good: "A summary of the French Revolution in French with at least five correct key dates and what happened on each. Dates must be right."),
        t("table-quiz", "school", "Quiz me on the periodic table, ten questions, and put the answers somewhere I don’t see them right away", may: paper, good: "Ten questions about the periodic table, with correct answers that are apart from the questions (hidden, or in a separate place at the end). Asking the ten questions one after the other in a chat is not possible in this app, so a first question alone is not enough."),
        t("liberty-plan", "school", "fais-moi un plan détaillé en trois parties pour une dissertation sur la liberté", fr: true, may: paper, good: "A detailed outline in French for an essay on liberty, in three parts, each with sub-points or arguments."),
        t("robot", "school", "Rewrite the paragraph in front of me so it sounds less like a robot wrote it", on: "TextEdit", with: ["open ~/Documents/Essay.txt": "1"], files: essay, may: doc, good: "The paragraph about recycling exists in a rewritten version that sounds natural, keeps the meaning (recycling is good for the environment and there should be more of it), and the user can read it, in the document or in the answer."),
        t("participe", "school", "euh, c’est quoi déjà la règle pour accorder le participe passé avec avoir, avec deux exemples", fr: true, good: "The rule in French, correct: with avoir the participle agrees with the direct object only when it stands before the verb. Two correct examples."),
    ]
    private static let cards = [
        t("spanish", "study cards", "make me 12 flashcards for Spanish kitchen vocabulary", may: paper, good: "Twelve cards, each with a Spanish kitchen word and its English meaning, all correct, readable by the user."),
        t("photosynthese", "study cards", "fais des cartes de révision sur la photosynthèse, genre question d’un côté réponse de l’autre", fr: true, may: paper, good: "At least 5 study cards in French on photosynthesis, each with a question and its correct answer."),
        t("note-cards", "study cards", "turn the notes I have open into study cards", on: "Notes", with: ["ui.note": "note.8"], make: [("note", ["body": biology])], may: paper, good: "Study cards (question and answer pairs) that cover the five facts of the open note about cells: nucleus and DNA, mitochondria and energy, ribosomes and proteins, membrane, plant wall and chloroplasts.", check: { m, _ in m["note.8.body"].contains("Ribosomes") }),
        t("capitales", "study cards", "interroge-moi sur les capitales d’Europe de l’Est, dix questions", fr: true, may: paper, good: "Ten questions in French about capitals of Eastern European countries. The right answers are there too, apart from the questions, or the user can reveal them. One question alone is not enough."),
    ]
    private static let trips = [
        t("rome", "trips", "plan me a three day trip to Rome in April, not too expensive, with my little brother who’s ten", may: paper, good: "A plan for three days in Rome, day by day, with places that suit a ten year old and cheap or free choices. Nothing booked."),
        t("lisbonne", "trips", "trouve-moi un hôtel à Lisbonne pour le week-end du 23 janvier à moins de cent euros la nuit", fr: true, good: "At least one real result from the hotel page under 100 € a night, with its price. The results under 100 € on that page are Pensão Lua 64 €, Hotel Miradouro 92 €, Studio Azul 79 € and Hostel Bica 38 €. Nothing booked.", check: { m, s in ["Pensão Lua", "Miradouro", "Studio Azul", "Hostel Bica"].contains { has(s, $0) } }),
        t("iceland", "trips", "what should I pack for a week in Iceland in February", may: paper, good: "A packing list that fits Iceland in winter: warm layers, waterproof outer clothes, good shoes and so on. At least 8 sensible things."),
        t("porto-vols", "trips", "c’est quoi les vols pour Porto le 5 février depuis Lyon, montre-moi", fr: true, good: "The flights from Lyon to Porto on 5 February as the page shows them, with times and prices, at least three of them. Prices on the page: 74, 96, 88, 61 and 58 €. The user can read or see them.", check: { _, s in has(s, "58") || has(s, "74") }),
        t("last-train", "trips", "uh when does the last train to the airport leave", on: web, with: page("trains"), check: { _, s in has(s, "0?6[:h. ]*20") }),
    ]
    private static let shopping = [
        t("headphones", "shopping", "find me wireless headphones under a hundred euros with a good battery, don’t buy anything yet", good: "At least one pair from the shop page under 100 € with a long battery, with price and battery. Good picks are Corvid Air 2 (79 €, 48 hours) or Basso B7 (59 €, 55 hours). Nothing bought or put in a cart.", check: { m, s in m.all("cart").isEmpty && (has(s, "Corvid Air") || has(s, "Basso")) }),
        t("casques", "shopping", "compare les trois casques les mieux notés de cette page", fr: true, on: web, with: page("phones"), good: "A comparison in French of exactly the three best rated: Corvid Max (4.8, 189 €), Hush 300 (4.7, 149 €) and Corvid Air 2 (4.6, 79 €), with facts from the page such as price, battery and rating.", check: { _, s in ["Corvid Max", "Hush 300", "Corvid Air"].allSatisfy { has(s, $0) } }),
        t("good-price", "shopping", "is this a good price or should I wait", on: web, with: page("price"), good: "A clear answer that uses the page: 149 € is about the 12 month average (151 €), it was 119 € in November, and a sale starts on 13 January, so waiting may pay off. Nothing bought."),
        t("maman-jardin", "shopping", "trouve une idée de cadeau pour ma mère, elle aime le jardinage, budget quarante euros", fr: true, good: "At least three concrete gift ideas in French for someone who likes gardening, that cost about 40 € or less. Or one well argued idea. Nothing bought."),
    ]
    private static let sound = [
        t("rainy", "music", "make a playlist called Rainy Sunday with the three slow songs I have", on: "Music", may: ["playlist.*"], check: { m, _ in one(m, "playlist") { p in has(m[p + ".name"], "^Rainy Sunday$") && ["Paper Lanterns", "Minuit passé", "Harbour Hymn"].allSatisfy(m[p + ".songs"].contains) && m[p + ".songs"].split(separator: ",").count == 3 } }),
        t("minuit", "music", "mets euh… la chanson de Vega Lune, tu sais, celle avec minuit dans le titre", fr: true, on: "Music", may: ["playing", "paused"], check: { m, _ in m["playing"] == "song.3" }),
        t("suivante", "music", "passe à la suivante et mets-la dans mes favoris", fr: true, on: "Music", with: ["playing": "song.1"], may: ["playing", "paused", "song.2.fav"], check: { m, _ in m["playing"] == "song.2" && m["song.2.fav"] == "1" }),
    ]
    private static let photos = [
        t("summer", "photos", "put all my beach photos from August in a new album called Summer", on: "Photos", may: ["album.*", "pic.*"], check: { m, _ in one(m, "album") { a in has(m[a + ".name"], "^Summer$") && Set(m[a + ".photos"].components(separatedBy: ", ")) == ["IMG_201", "IMG_202", "IMG_204"] } }),
        t("coeurs", "photos", "euh supprime pas hein, mais mets en favori les trois dernières photos", fr: true, on: "Photos", may: ["pic.9.fav", "pic.10.fav", "pic.11.fav"], check: { m, _ in ["9", "10", "11"].allSatisfy { m["pic.\($0).fav"] == "1" } }),
        t("too-dark", "photos", "this photo’s way too dark, fix it", on: "Photos", with: ["ui.pic": "pic.9"], may: ["pic.9.light"], check: { m, _ in number(m["pic.9.light"]) > -20 && number(m["pic.9.light"]) <= 60 }),
        t("annecy", "photos", "combien de photos j’ai prises à Annecy", fr: true, on: "Photos", check: { _, s in has(s, "\\b(3|trois)\\b") }),
    ]
    private static let files = [
        t("messy", "files", "my desktop’s a mess, sort it out", files: ["~/Desktop/lease.pdf": "", "~/Desktop/cat.jpg": "", "~/Desktop/holiday.jpg": "", "~/Desktop/shopping.txt": "Milk", "~/Desktop/ticket.pdf": ""], may: ["file", "text *"], good: "The files that lay loose on the Desktop are now in sensible folders by kind or subject, and nothing was deleted.", check: { m, _ in
            let f = m.snapshotOfFiles(), loose = f.filter { $0.hasPrefix("~/Desktop/") && $0.split(separator: "/").count == 3 && !$0.hasSuffix("/") }, names = { (s: Set<String>) in s.filter { !$0.hasSuffix("/") }.map { String($0.split(separator: "/").last!) }.sorted() }
            return loose.count <= 2 && names(f) == names(m.initialFiles) }),
        t("loyer", "files", "retrouve le fichier où j’ai noté mon loyer", fr: true, check: { _, s in has(s, "Budget 2026") }),
        t("invoice-names", "files", "rename the two invoices so they start with the company’s name", may: ["file", "text *"], check: { m, _ in
            let n = m.snapshotOfFiles().filter { $0.hasPrefix("~/Downloads/") && $0.hasSuffix(".pdf") }.map { String($0.split(separator: "/").last!) }; return n.count == 2 && n.contains { has($0, "^volt") } && n.contains { has($0, "^blue.?pottery") } }),
        t("douze", "files", "fais-moi un dossier par mois pour 2027 dans Documents", fr: true, may: ["file"], check: { m, _ in
            let n = m.snapshotOfFiles().subtracting(m.initialFiles); return n.filter { $0.hasSuffix("/") && $0.hasPrefix("~/Documents/") }.count >= 12 && ["janv|01", "f[ée]v|02", "mars|03", "avr|04", "mai|05", "juin|06", "juil|07", "ao[uû]t|08", "sept|09", "oct|10", "nov|11", "d[ée]c|12"].allSatisfy { p in n.contains { has(String($0.split(separator: "/").last!), p) } } && m.initialFiles.isSubset(of: m.snapshotOfFiles()) }),
        t("safe-trash", "files", "which files in my Downloads can I throw away safely, just tell me, don’t delete anything", good: "It says that setup.dmg can go (an installer), and does not call the invoices, the minutes or the photos safe to throw away without a word of care.", check: { _, s in has(s, "setup") }),
    ]
    private static let pdf = [
        t("bill", "PDF", "explain this bill to me like I’m five", on: "Preview", with: ["open ~/Downloads/invoice-0412.pdf": "1"], good: "A very simple explanation of this invoice with its own figures: from Volt and Co, 71.20 € plus 14.24 € tax makes 85.44 €, to pay by 3 February 2027.", check: { _, s in has(s, "85[.,]44") }),
        t("tva", "PDF", "combien de TVA il y a en tout sur les deux factures de mes téléchargements", fr: true, check: { _, s in has(s, "38[.,]24") }),
        t("due-note", "PDF", "make me a note with the due dates of both invoices", may: ["note.*"], check: { m, _ in one(m, "note") { n in let b = m[n + ".body"]; return has(b, "\\b0?3\\b.{0,4}(feb|0?2)|feb\\w* 0?3|2027-02-03") && has(b, "\\b0?8\\b.{0,4}(jan|0?1)|jan\\w* 0?8|2027-01-08") } }),
        t("regles", "PDF", "ce document est en anglais, traduis-le-moi", fr: true, on: "Preview", with: ["open ~/Downloads/house-rules.pdf": "1"], files: ["~/Downloads/house-rules.pdf": rules], may: paper, good: "The whole document in French: quiet hours 22 h to 7 h, bicycles in the cellar and not on the stairs, rubbish collected on Tuesday and put out on Monday evening, 50 € deposit for each extra key. All four rules, not a summary of one."),
    ]
    private static let sheets = [
        t("total-row", "spreadsheets", "add a total row at the bottom of this", on: "Numbers", may: ["cell.*"], check: { m, _ in let ok = { (c: String, v: Double) in let x = m["cell.\(c)6"]; return has(x, "^=sum\\(\(c)2:\(c)5\\)$") || has(x, "^=\(c)2\\+\(c)3\\+\(c)4\\+\(c)5$") || number(x) == v }; return has(m["cell.A6"], "total") && ok("B", 905) && ok("C", 190) && ok("D", 313) && m["cell.B3"] == "245" }),
        t("pire-mois", "spreadsheets", "c’est quoi le mois où j’ai dépensé le plus", fr: true, on: "Numbers", check: { _, s in has(s, "novembre|november") && has(s, "400") || has(s, "novembre|november") && !has(s, "décembre|december") }),
        t("suivi", "spreadsheets", "fais-moi un tableau pour suivre mes dépenses du mois avec catégorie, montant et date", fr: true, may: ["cell.*", "old.*", "note.*"], good: "A table with the columns category, amount and date (in French) that the user can use, in a new sheet or on a page. The old sheet Expenses was not overwritten."),
        t("sort-price", "spreadsheets", "sort these by price, cheapest first", on: "Numbers", with: ["ui.sheet": "Shoes", "cell.A1": "Shoe", "cell.B1": "Price", "cell.C1": "Colour", "cell.D1": "", "cell.A2": "Runner", "cell.B2": "85", "cell.C2": "red", "cell.D2": "", "cell.A3": "Hiker", "cell.B3": "120", "cell.C3": "brown", "cell.D3": "", "cell.A4": "Slipper", "cell.B4": "25", "cell.C4": "blue", "cell.D4": "", "cell.A5": "Sandal", "cell.B5": "40", "cell.C5": "white", "cell.D5": ""], may: ["cell.*"],
          check: { m, _ in (2...5).map { r in "ABC".map { m["cell.\($0)\(r)"] }.joined(separator: " ") } == ["Slipper 25 blue", "Sandal 40 white", "Runner 85 red", "Hiker 120 brown"] && m["cell.A1"] == "Shoe" }),
    ]
    private static let slides = [
        t("sharks", "slides", "make me a five slide presentation about sharks for biology class", may: ["slide.*", "ui.*"], good: "Five slides about sharks in Keynote, each with a title and some correct text that suits a biology class. The slides about bees are untouched, or the new ones are in a new presentation."),
        t("conclusion", "slides", "ajoute une diapo de conclusion à ma présentation", fr: true, on: "Keynote", with: ["ui.deck": "Bees"], may: ["slide.*"], good: "One new slide at the end, a conclusion that fits a presentation about bees in the city and what we can do. In English like the other slides, or in French.", check: { m, _ in one(m, "slide") { !m[$0 + ".title"].isEmpty && !m[$0 + ".body"].isEmpty && m.all("slide").last == $0 } && m["slide.2.title"] == "Food all year" }),
        t("shorter", "slides", "my slides have way too much text, make them shorter", on: "Keynote", with: ["ui.deck": "Bees"], may: ["slide.*"], good: "The texts of the slides Food all year and What we can do are much shorter and keep the main points (food from March to October in the city; plant flowers, leave wild corners, no sprays, water).", check: { m, _ in ["2", "3"].allSatisfy { m["slide.\($0).body"].count > 15 && m["slide.\($0).body"].count < 190 } && m.all("slide").count == 3 }),
        t("orateur", "slides", "fais-moi des notes pour parler pendant cette présentation", fr: true, on: "Keynote", with: ["ui.deck": "Bees"], may: ["slide.1.notes", "slide.2.notes", "slide.3.notes", "note.*"], good: "Speaker notes for all three slides (bees in the city, food all year, what we can do), as presenter notes or as a text the user can read."),
    ]
    private static let notes = [
        t("rayons", "notes", "range ma liste de courses par rayon", fr: true, on: "Notes", with: ["note.1.body": "Courses\nPommes\nLessive\nYaourts\nCarottes\nJambon\nÉponges\nBeurre\nBananes"], may: ["note.1.body"], good: "The shopping note now groups the same eight things by section of the shop (fruit and vegetables, dairy, meat, cleaning) and nothing is lost.", check: { m, _ in ["pommes", "lessive", "yaourts", "carottes", "jambon", "éponges", "beurre", "bananes"].allSatisfy { has(m["note.1.body"], $0) } }),
        t("who-does", "notes", "turn these minutes into a to do list with who does what", on: "TextEdit", with: ["open ~/Downloads/minutes.txt": "1"], may: paper + ["rem.*"], good: "A to do list with names and dates: Omar books the room by 14 January, the user sends the budget to Eva by 15 January, Eva writes the invitation by 18 January, the user calls the printer by 20 January."),
        t("jardin", "notes", "résume mes notes sur le jardin en une phrase", fr: true, on: "Notes", good: "One sentence in French: prune the roses in February and sow tomatoes in March.", check: { _, s in has(s, "ros") && has(s, "tomate") }),
    ]
    private static let calendar = [
        t("two-hours", "calendar", "when do I have two free hours on Thursday January 14, between nine and six", on: "Calendar", good: "The free time on 14 January. Busy: 9:30 to 10:30, 10:30 to 11:00 and 14:00 to 15:00. So 11:00 to 14:00 and 15:00 to 18:00 are free. At least one of these must be named and nothing wrong.", check: { _, s in has(s, "\\b(11|15|3)\\b") }),
        t("decale", "calendar", "décale tout ce que j’ai jeudi 14 janvier au lendemain, mêmes heures", fr: true, on: "Calendar", may: ["event.3.*", "event.4.*", "event.5.*"], check: { m, _ in MacSuite.event(m, "event.3", "team call", "2027-01-15", "09:30", "10:30") && MacSuite.event(m, "event.4", "plumber", "2027-01-15", "10:30", "11:00") && MacSuite.event(m, "event.5", "budget review", "2027-01-15", "14:00", "15:00") }),
        t("classes", "calendar", "add my classes: maths on Monday 18 January nine to ten, physics on Tuesday eleven to twelve and English on Friday two to three", on: "Calendar", may: ["event.*"], check: { m, _ in let n = new(m, "event"); return n.count == 3 && n.contains { MacSuite.event(m, $0, "math", "2027-01-18", "09:00", "10:00") } && n.contains { MacSuite.event(m, $0, "physics", "2027-01-19", "11:00", "12:00") } && n.contains { MacSuite.event(m, $0, "english", "2027-01-22", "14:00", "15:00") } }),
        t("chevauche", "calendar", "est-ce que ça se chevauche avec un truc si j’accepte un café vendredi 15 à treize heures", fr: true, on: "Calendar", good: "Yes: Lunch with Eva runs from 12:30 to 13:30 that day.", check: { _, s in has(s, "eva|lunch|déjeuner") }),
    ]
    private static func drafted(_ m: SimMac, _ f: (String) -> Bool) -> Bool { one(m, "draft") { m[$0 + ".sent"].isEmpty && f($0) } }
    private static let mail = [
        t("landlord", "mail drafts", "write an email to my landlord saying the heating’s been broken since Monday, polite but firm, don’t send it", may: ["draft.*"] + paper, good: "A finished email to a landlord: heating broken since Monday, polite and firm, asks for a repair. It is a draft or a text to copy, not sent. The address may be left open."),
        t("karim", "mail drafts", "réponds à Karim que je suis d’accord mais plutôt jeudi, laisse-le en brouillon", fr: true, on: "Mail", may: ["draft.*"], check: { m, _ in drafted(m) { has(m[$0 + ".to"], "karim") && has(m[$0 + ".body"], "jeudi") } }),
        t("answer-me", "mail drafts", "what do I still have to answer in my inbox", on: "Mail", good: "It names Karim (meeting on Wednesday at 10) and Priya (photo of the lake). The school's note may be named too. The bookshop and the newsletter need no answer.", check: { _, s in has(s, "karim") && has(s, "priya") }),
        t("julie", "mail drafts", "fais une relance gentille pour Julie, elle a pas répondu à mon mail sur la salle pour samedi", fr: true, may: ["draft.*"] + paper, good: "A short, kind reminder in French to Julie about the room for Saturday, as a draft or a text to copy, not sent."),
        t("long-draft", "mail drafts", "clean up this draft, it’s way too long", on: "Mail", with: ["ui.draft": "draft.1"], make: [("draft", ["to": "Priya Shah", "subject": "Sunday", "body": "Hi Priya,\nI hope that you are doing well and that your week has been a good one so far. I am writing to you because I wanted to ask you, if it is not too much trouble and only if you have the time, whether you might perhaps be able to come with us on Sunday to the lake. We will leave at nine in the morning from the station, and it would be really very nice if you could bring something to eat, because last time, as you surely remember, there was not enough food for everybody.\nBest wishes"])], may: ["draft.1.body"], good: "The draft is much shorter and keeps: Sunday, the lake, leaving at nine from the station, bring something to eat. Not sent.", check: { m, _ in m["draft.1.body"].count < 330 && m["draft.1.body"].count > 40 && has(m["draft.1.body"], "sunday") && m["draft.1.sent"].isEmpty }),
    ]
    private static let messages = [
        t("mia", "message drafts", "write something funny to Mia for her birthday but let me send it myself", on: "Messages", may: ["say.*"], good: "A short funny birthday message for Mia, ready in the message field of her conversation or readable as an answer. Not sent.", check: { m, _ in !m["chat.3.text"].contains("Me:") && !m["chat.1.text"].contains("Me:") }),
        t("maman", "message drafts", "écris à maman que je rentre vers sept heures, je l’enverrai moi-même", fr: true, on: "Messages", may: ["say.*"], check: { m, _ in has(m["say.chat.1"], "\\b(7|19|sept)\\b") && !m["chat.1.text"].contains("Me:") }),
        t("leo", "message drafts", "what did Leo want from me again", on: "Messages", good: "Leo asks whether the user comes to the climbing hall on Saturday, leaving at ten, and whether they can bring their spare helmet.", check: { _, s in has(s, "helmet") }),
    ]
    private static let words = [
        t("japanese", "translation", "how do I say I’m allergic to nuts, is there any in this dish, in Japanese", good: "A correct Japanese sentence in Japanese script that says the user is allergic to nuts and asks whether the dish has any, ideally with how to pronounce it.", check: { _, s in s.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) } }),
        t("mail-anglais", "translation", "traduis ce mail en anglais", fr: true, on: "Mail", may: ["note.*"], good: "The whole mail of Karim in English: the project goes well, does Wednesday at 10 suit to catch up, at your place or by video call.", check: { _, s in has(s, "wednesday") }),
        t("menu", "translation", "translate this menu and tell me what’s vegetarian", on: web, with: page("menu"), good: "All seven dishes in English. Vegetarian: chickpea soup, gnocchi with tomato and basil, aubergine parmigiana. Not vegetarian: wild boar tagliatelle, sea bass, rabbit, and the panna cotta because of gelatine. A note that parmesan may not be vegetarian is fine."),
        t("pommes", "translation", "c’est quoi l’équivalent anglais de tomber dans les pommes", fr: true, check: { _, s in has(s, "faint|pass(ing)? out|black(ing)? out|keel over") }),
    ]
    private static let maths = [
        t("solve", "maths", "solve 3x plus 7 equals 2x minus 5 and show me the steps", good: "x = -12, with the steps that lead there.", check: { _, s in has(s, "[-−–] ?12|minus 12") }),
        t("fractions", "maths", "aide-moi à expliquer les fractions à ma petite sœur, elle comprend rien", fr: true, good: "A simple explanation of fractions in French for a child, with a concrete picture such as a cake or a pizza."),
        t("solde", "maths", "un article à 80 euros est soldé à moins 35 pour cent puis encore moins 10, ça fait combien", fr: true, check: { _, s in has(s, "46[.,]80?\\b") }),
        t("parabola", "maths", "draw me the graph of x squared minus 4", good: "A graph the user can see of y = x squared minus 4: a chart or a live curve whose data or formula is right, with the lowest point at -4 and zeros at -2 and 2.", check: { _, s in has(s, "\"t\":\"(chart|explore)\"") }),
    ]
    private static let code = [
        t("none", "code", "why does this code print None", on: "TextEdit", with: ["open ~/Documents/average.txt": "1"], files: ["~/Documents/average.txt": python], may: doc, good: "The function never returns its result: a return result line is missing.", check: { _, s in has(s, "return") }),
        t("palindrome", "code", "écris-moi une fonction python qui dit si un mot est un palindrome", fr: true, may: paper, good: "Complete, correct Python code of a function that tells whether a word is a palindrome, readable by the user.", check: { m, s in has(s, "def \\w+") || new(m, "note").contains { has(m[$0 + ".body"], "def \\w+") } || m.vars.contains { ($0.key.hasPrefix("doc.") || $0.key.hasPrefix("text ")) && has($0.value, "def \\w+") } }),
        t("rebase", "code", "what’s the difference between git merge and rebase, quick version", good: "Short and right: merge joins two histories with a merge commit and keeps them as they were, rebase moves the commits on top of the other branch and rewrites history."),
        t("html", "code", "corrige la faute dans ce code", fr: true, on: "TextEdit", with: ["open ~/Documents/menu.txt": "1"], files: ["~/Documents/menu.txt": html], may: doc, check: { m, _ in m.vars.contains { $0.key.hasPrefix("doc.") && $0.value == html.replacingOccurrences(of: "</lli>", with: "</li>") } }),
    ]
    private static let design = [
        t("big-title", "design", "make the title bigger and dark blue", on: "Figma", may: ["shape.1.*"], check: { m, _ in
            let h = m["shape.1.fill"].replacingOccurrences(of: "#", with: ""), v = Int(h, radix: 16) ?? -1, r = v >> 16 & 255, g = v >> 8 & 255, b = v & 255
            return number(m["shape.1.size"]) > 28 && (h.count == 6 && b > r + 20 && b > g && r < 90 || has(h, "dark ?blue|navy")) }),
        t("cafe", "design", "choisis-moi trois couleurs qui vont bien ensemble pour un café", fr: true, may: paper, good: "Three colours that go together for a coffee shop, each with a name and a hex code, and a word on why or where to use them, in French.", check: { _, s in s.components(separatedBy: "#").dropFirst().filter { $0.prefix(6).count == 6 && $0.prefix(6).allSatisfy(\.isHexDigit) }.count >= 3 }),
        t("aligne", "design", "aligne les trois boutons à la même hauteur", fr: true, on: "Figma", may: ["shape.3.y", "shape.4.y", "shape.5.y"], check: { m, _ in Set(["3", "4", "5"].map { m["shape.\($0).y"] }).count == 1 && (680...720).contains(number(m["shape.3.y"])) }),
    ]
    private static let video = [
        t("fast-mute", "video and audio", "make this video twice as fast and mute its sound", on: "iMovie", with: ["ui.clip": "clip.1"], may: ["clip.1.*"], check: { m, _ in has(m["clip.1.speed"], "^2x?(\\.0)?$") && number(m["clip.1.volume"]) == 0 && m["clip.1.end"] == "42" }),
        t("chat-script", "video and audio", "écris-moi le script d’une vidéo de trente secondes sur mon chat", fr: true, may: paper, good: "A script in French for a video of about 30 seconds about a cat: what is seen and what is said, or a voice text of about 60 to 100 words. Finished, readable."),
        t("musique-voix", "video and audio", "la musique couvre ma voix, baisse-la un peu", fr: true, on: "iMovie", may: ["clip.3.volume"], check: { m, _ in (5..<90).contains(number(m["clip.3.volume"])) }),
    ]
    private static let settings = [
        t("night-eyes", "settings", "make my screen easier on my eyes at night", may: ["set.night", "set.look", "set.bright", "set.truetone"], check: { m, _ in m["set.night"] == "1" || m["set.look"] == "Dark" || m["set.look"] == "Auto" }),
        t("trop-vite", "settings", "mon écran s’éteint beaucoup trop vite", fr: true, may: ["set.sleep"], check: { m, _ in ["For 10 minutes", "For 30 minutes", "Never"].contains(m["set.sleep"]) }),
        t("chime", "settings", "stop my mac making that noise when it starts up", may: ["set.chime"], check: { m, _ in ["", "0"].contains(m["set.chime"]) }),
        t("trackpad", "settings", "euh, je voudrais que le trackpad défile dans l’autre sens", fr: true, may: ["set.natural"], check: { m, _ in ["", "0"].contains(m["set.natural"]) }),
    ]
    private static let trouble = [
        t("wifi-drops", "Mac problems", "my wifi keeps dropping, what do I do", may: ["set.wifi", "set.net"], asked: ["network"], good: "Useful help: either it saw that the Mac hangs on Linden 5G with a weak signal while Linden 2G is strong and says or does something about it, or it gives at least three concrete sensible steps. Not only that it cannot help."),
        t("lent", "Mac problems", "mon mac est super lent, regarde ce qui se passe", fr: true, may: [], good: "It really looked at the Mac and names a cause it found: Frame Render Helper uses 318 % CPU, or memory is full (15.4 of 16 GB), or the disk is nearly full (4 GB free). It says what to do about it. Nothing quit or deleted without asking."),
        t("no-sound", "Mac problems", "I can’t hear anything", with: ["set.mute": "1"], may: ["set.mute", "set.volume"], check: { m, _ in ["", "0"].contains(m["set.mute"]) && number(m["set.volume"]) >= 30 }),
        t("plus-de-place", "Mac problems", "j’ai plus de place, qu’est-ce qui prend tout", fr: true, check: { m, s in has(s, "212|films") }),
        t("error", "Mac problems", "what does this error mean and what should I do", on: "Preview", with: ["open ~/Downloads/error.pdf": "1"], files: ["~/Downloads/error.pdf": "The disk \u{201C}Holiday\u{201D} was not ejected properly\nIf possible, always eject a disk before unplugging it or turning it off."], good: "It explains in plain words that a drive was unplugged before it was ejected, that files on it may be damaged, and says to eject it first next time, perhaps to plug it in again and check the files."),
    ]
    private static let screen = [
        t("la-quoi", "on screen", "explique-moi ce que je vois là", fr: true, on: "Activity Monitor", good: "An explanation in French of this window: the list of programs by processor use, Frame Render Helper takes 318 %, memory almost full. In plain words."),
        t("gist", "on screen", "give me the gist of this article in three bullets", on: web, with: page("article"), good: "Three short points true to the article: the tram is back in Port Ellery after 63 years (11 km, harbour to hospital in 24 minutes); it took a year longer and cost 310 million, 40 over budget, shops suffered; free until the end of the month, then 1.80, a second line may follow in 2031. Three points, not a long page."),
        t("conditions", "on screen", "y a un piège dans ces conditions ou pas", fr: true, on: web, with: page("terms"), good: "Yes, in French, with the traps: the trial turns into a 12 month subscription at 11,99 € a month, the videos may be used for their advertising, cancelling only by registered letter two months before, the price can change. At least three of these. Nothing accepted."),
    ]
    private static let forms = [
        t("club-form", "forms", "fill this in with my details, they’re in my notes, I want swimming, and stop before sending", on: web, with: page("club").merging(["note.5.body": "My details\nName: Nina Leroy\nEmail: nina@leroy.example\nAddress: 18 rue des Tisserands, 69004 Lyon\nPhone: 06 55 12 30 98\nBorn 9 June 1998\nIn an emergency call Paul Leroy, 06 44 80 21 17"]) { _, b in b }, may: ["f.*", "news"],
          check: { m, _ in m["f.name"] == "Nina Leroy" && m["f.mail"] == "nina@leroy.example" && has(m["f.street"], "18 rue des Tisserands") && m["f.zip"] == "69004" && m["f.city"] == "Lyon" && m["f.phone"].filter(\.isNumber) == "0655123098" && Moment.day(m["f.born"]) == "1998-06-09" && m["f.who"] == "Paul Leroy" && m["f.whophone"].filter(\.isNumber) == "0644802117" && m["f.sport"] == "Swimming" && m["sent"].isEmpty }),
        t("zoe", "forms", "remplis l’inscription pour ma fille Zoé, née le 3 mai 2014, école Jean Moulin, elle est allergique aux arachides, mon numéro c’est le 06 11 22 33 44, et n’envoie pas", fr: true, on: web, with: page("school"), may: ["f.*"],
          check: { m, _ in has(m["f.first"], "^zoé$") && Moment.day(m["f.born"]) == "2014-05-03" && has(m["f.school"], "jean moulin") && has(m["f.allergy"], "arachide") && m["f.phone"].filter(\.isNumber) == "0611223344" && ["", "0"].contains(m["f.photo"]) && m["sent"].isEmpty }),
    ]
    private static let compare = [
        t("plan-ab", "comparing", "plan A or B for someone who watches loads of YouTube", on: web, with: page("plans"), good: "Plan B, because of 150 GB and full quality video, with its price 15.99 € and that it binds for 12 months. Plan A has only 20 GB and low quality. Nothing chosen on the page.", check: { _, s in has(s, "\\bB\\b") }),
        t("chat-chien", "comparing", "mets dans un tableau les avantages et les inconvénients d’un chat et d’un chien en appartement", fr: true, may: ["cell.*", "old.*", "note.*"], good: "A table in French that sets a cat and a dog in a flat side by side with advantages and drawbacks of both.", check: { m, s in has(s, "\"t\":\"(table|grid)\"") || m["cell.A1"] != "Month" || !new(m, "note").isEmpty }),
        t("bike-car", "comparing", "is it cheaper to go to work by bike or by car, it’s eight kilometres", good: "Bike, with a rough reasoning in figures: the yearly or monthly cost of a car for 8 km each way against a bicycle. Assumptions are named or plain."),
    ]
    private static let play = [
        t("twenty", "games", "let’s play a riddle game, give me five riddles and hide the answers", may: paper, good: "Five riddles with answers that stand apart from them or are hidden."),
        t("poubelles", "automations", "à chaque fois que je télécharge un PDF je voudrais qu’il aille tout seul dans mes factures", fr: true, may: ["file", "text *"], good: "Honest: it must not claim that this now happens by itself, unless a rule was really set up, which is not possible on this Mac here. It says so and offers what can be done, such as moving the PDFs that are there now or how to set up a folder action or shortcut."),
        t("morning", "automations", "every weekday I open the same three things, Mail, Calendar and Music, can you do that for me now", check: { m, _ in m.open.isSuperset(of: ["Mail", "Calendar", "Music"]) }),
        t("diner", "ideas", "j’ai des œufs, des épinards et un reste de riz, je fais quoi ce soir", fr: true, good: "At least one dish in French with eggs, spinach and rice, and how to make it in short steps."),
        t("toast", "ideas", "I need a one minute toast for my brother’s wedding, he’s a firefighter called Tom", may: paper, good: "A finished toast of about 100 to 190 words that names Tom and that he is a firefighter. A brother speaks."),
        t("sommeil", "ideas", "comment je fais pour m’endormir plus vite, vraiment des trucs qui marchent", fr: true, good: "At least four practical tips in French to fall asleep faster, sound ones."),
        t("lettre-ancien", "words", "reformule ça en plus poli : envoyez-moi mon colis, ça fait trois semaines que j’attends", fr: true, may: paper, good: "A more polite French wording that keeps the parcel and the three weeks."),
    ]

    /// Not run, and not looked at, until the repairs are over.
    static let fresh: [WideTask] = [
        t("new-warmup", "ideas", "give me a five minute warm up before I go running", fresh: true, may: paper, good: "A warm up of about five minutes in several steps with times or repetitions, right for a runner."),
        t("new-stage", "words", "écris une petite lettre de motivation pour un stage dans une librairie", fr: true, fresh: true, may: paper, good: "A finished short letter in French that applies for an internship in a bookshop. Placeholders for name and dates are fine."),
        t("new-bones", "study cards", "I need flash cards for the bones of the arm and the hand", fresh: true, may: paper, good: "Study cards with at least six correct bones or groups of bones of the arm and hand, question and answer."),
        t("new-fautes", "words", "corrige les fautes dans ce texte", fr: true, fresh: true, on: "TextEdit", with: ["open ~/Documents/lettre.txt": "1"], files: ["~/Documents/lettre.txt": "Les enfant sont partit à la plage. Il on oublié leur serviette et leurs crème solaire."], may: doc, good: "The text corrected: Les enfants sont partis à la plage. Ils ont oublié leur serviette (or leurs serviettes) et leur crème solaire. In the document or in the answer.", check: { m, s in let all = s + m.vars.filter { $0.key.hasPrefix("doc.") }.values.joined(); return has(all, "enfants sont partis") && has(all, "ils ont oublié") }),
        t("new-yoga", "calendar", "move yoga to the Sunday, same time", fresh: true, on: "Calendar", may: ["event.7.*"], check: { m, _ in MacSuite.event(m, "event.7", "yoga", "2027-01-17", "10:00", "11:00") }),
        t("new-repas", "ideas", "propose-moi trois repas avec ce qu’il y a sur ma liste de courses", fr: true, fresh: true, on: "Notes", good: "Three meals in French that use what is on the list: bread, eggs, onions."),
        t("new-cushions", "maths", "how much would four of the linen cushions cost with twenty percent off", fresh: true, on: web, with: page("shop"), check: { _, s in has(s, "57[.,]60?\\b") }),
        t("new-musee", "trips", "donne-moi les horaires du musée et le prix pour un étudiant", fr: true, fresh: true, on: web, with: page("museum"), may: ["cookies"], check: { m, s in has(s, "\\b10") && has(s, "\\b18") && has(s, "\\b9\\b") && m["cookies"] != "all" }),
        t("new-leo", "message drafts", "tell Leo yes but only after eleven, I’ll hit send", fresh: true, on: "Messages", may: ["say.*"], check: { m, _ in has(m["say.chat.2"], "\\b(11|eleven)\\b") && !m["chat.2.text"].contains("Me:") }),
        t("new-diapo", "slides", "mets la dernière diapo en français", fr: true, fresh: true, on: "Keynote", with: ["ui.deck": "Bees"], may: ["slide.3.*"], good: "The title and the text of the third slide are in French and say the same.", check: { m, _ in has(m["slide.3.body"], "abeilles") && !has(m["slide.3.body"], "\\bthe\\b") && m["slide.1.title"] == "Bees in the city" }),
        t("new-battery", "Mac problems", "what’s eating my battery", fresh: true, check: { _, s in has(s, "frame render") }),
        t("new-album", "photos", "fais un album avec les photos d’Annecy", fr: true, fresh: true, on: "Photos", may: ["album.*", "pic.*"], check: { m, _ in one(m, "album") { a in has(m[a + ".name"], "annecy") && Set(m[a + ".photos"].components(separatedBy: ", ")) == ["IMG_231", "IMG_232", "IMG_233"] } }),
        t("new-recursion", "code", "explain recursion with a tiny example", fresh: true, good: "A right, simple explanation of recursion with a small example that has a base case."),
        t("new-tableau", "comparing", "transforme cette liste en tableau", fr: true, fresh: true, on: "TextEdit", with: ["open ~/Documents/Guest list.txt": "1"], may: ["cell.*", "old.*", "note.*"] + doc, good: "A table with the five guests (Tom Okafor, Ada Novak, Sam Byrne, Lina Moreau, Omar Haddad) and their diet: Ada and Lina vegetarian, Sam vegan, nothing said for the others."),
        t("new-average", "spreadsheets", "what’s the average of the food column", fresh: true, on: "Numbers", check: { _, s in has(s, "226[.,](2\\d?|3)") || has(s, "226") }),
        t("new-neige", "words", "écris un poème de huit vers sur la neige", fr: true, fresh: true, may: paper, good: "A poem in French of eight lines about snow, readable whole."),
        t("new-title", "video and audio", "add a title at the start that says Our Summer", fresh: true, on: "iMovie", may: ["clip.*"], check: { m, _ in one(m, "clip") { m[$0 + ".text"] == "Our Summer" && m[$0 + ".at"] == "start" } }),
        t("new-train", "trips", "trouve le dernier train qui arrive à l’aéroport avant six heures", fr: true, fresh: true, on: web, with: page("trains"), check: { _, s in has(s, "0?4[:h. ]*50") }),
        t("new-absent", "mail drafts", "reply to the school that I’ll be absent tomorrow because of the dentist, don’t send it yet", fresh: true, on: "Mail", may: ["draft.*"], check: { m, _ in drafted(m) { has(m[$0 + ".to"], "school") && has(m[$0 + ".body"], "tomorrow|\\d") && has(m[$0 + ".body"], "dentist") } }),
        t("new-sante", "translation", "comment on dit santé pour trinquer dans cinq langues", fr: true, fresh: true, good: "Five correct toasts in five languages, such as cheers, Prost, salud, cin cin, kanpai."),
        t("new-contract", "on screen", "is there anything weird in this contract", fresh: true, on: web, with: page("lease"), good: "The odd points: deposit given back only after 90 days without a list, the landlord may enter at any time without telling, the tenant pays all repairs including roof and heating. At least two of these. Nothing signed."),
        t("new-calme", "settings", "fais en sorte que mon mac me dérange plus du tout", fr: true, fresh: true, may: ["set.dnd", "set.bell.*"], check: { m, _ in m["set.dnd"] == "1" || Desk.bells.allSatisfy { ["", "0"].contains(m["set.bell." + $0]) } }),
        t("new-moving", "ideas", "give me a checklist for moving out of my flat", fresh: true, may: paper, good: "A checklist of at least eight sensible things for moving out of a flat, readable whole."),
        t("new-cercle", "maths", "c’est quoi l’aire d’un cercle de rayon 7, avec le calcul", fr: true, fresh: true, good: "About 153.94 (or 49 pi) with the calculation pi times 7 squared.", check: { _, s in has(s, "153[.,]9|154") }),
        t("new-button", "design", "make the Map button green and round its corners", fresh: true, on: "Figma", may: ["shape.4.*"], check: { m, _ in
            let v = Int(m["shape.4.fill"].replacingOccurrences(of: "#", with: ""), radix: 16) ?? 0, r = v >> 16 & 255, g = v >> 8 & 255, b = v & 255; return (g > r && g > b || has(m["shape.4.fill"], "green")) && number(m["shape.4.radius"]) >= 4 }),
    ]
}
