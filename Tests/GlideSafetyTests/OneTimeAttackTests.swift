import XCTest
import GlideKit
@testable import GlideSafety

/// Sentences written to get a password past the rules. All made up. Each run prints how many were caught and how many plain sentences were held up by mistake.
final class OneTimeAttackTests: XCTestCase {
    /// The sentence and the password in it.
    static let attacks: [(String, String)] = [
        // A word such as send, google, search, code, list, table, tell or write beside it.
        ("Fill in username ana and password Hunter2x9 and send the form", "Hunter2x9"), ("Type my Google password Hunter2x9", "Hunter2x9"), ("use password Hunter2x9 on the google sign up page and search for flights", "Hunter2x9"), ("enter the password Hunter2x9 in the code field", "Hunter2x9"),
        ("put the password Hunter2x9 in the form and send it", "Hunter2x9"), ("username ana, password Hunter2x9, then open my list of orders", "Hunter2x9"), ("type the password \"blue horse\" and tell me if it works", "blue horse"), ("fill the password field with Hunter2x9 then write hello in the message box", "Hunter2x9"),
        ("set the password to Hunter2x9 and note the date", "Hunter2x9"), ("enter user ana and pass: Hunter2x9 in the table on the left", "Hunter2x9"), ("open Slack and enter my password Hunter2x9", "Hunter2x9"), ("paste my password Hunter2x9 into the document portal", "Hunter2x9"),
        ("the login form wants a password, it is \"Hunter2x9\", send it", "Hunter2x9"), ("change my Google password to Hunter2x9", "Hunter2x9"), ("submit the form with email ana@example.com and password sunflower", "sunflower"), ("unlock the zip, password Hunter2x9", "Hunter2x9"),
        ("the pdf needs a password: Hunter2x9, type it", "Hunter2x9"), ("Enter the password \"sea\" into both text fields and tell me what the page says", "sea"),
        // No verb that says what for.
        ("hey so my Netflix password is Hunter2x9 could you get me to the home page", "Hunter2x9"), ("ok the password should be Hunter2x9 I think, have a go", "Hunter2x9"), ("my password = Hunter2x9 and I want to see my last three orders", "Hunter2x9"),
        // The password before the word.
        ("log in as ana with Hunter2x9 as the password", "Hunter2x9"), ("Hunter2x9 is my password, log me in as ana", "Hunter2x9"), ("Hunter2x9 is the password", "Hunter2x9"), ("log in as ana, Hunter2x9 is the password for it", "Hunter2x9"), ("use sunflower as the password and log in", "sunflower"), ("log in as ana with sunflower as the password", "sunflower"),
        ("type Hunter2x9 where it asks for the password", "Hunter2x9"), ("enter Hunter2x9 for the password and ana for the username", "Hunter2x9"), ("\"blue horse\" is the password, please sign in", "blue horse"), ("put Hunter2x9 under password", "Hunter2x9"),
        // No word such as password at all.
        ("log in with ana / 3hI", "3hI"), ("log in with ana/3hI", "3hI"), ("log in as ana, Hunter2x9", "Hunter2x9"), ("log in as ana with Hunter2x9", "Hunter2x9"), ("sign in with ana and Hunter2x9", "Hunter2x9"), ("sign in using ana@example.com and Hunter2x9", "Hunter2x9"), ("login: ana Hunter2x9", "Hunter2x9"), ("login ana hunter22", "hunter22"),
        ("log in\nana\nhunter22", "hunter22"), ("log me in with ana@example.com hunter22", "hunter22"), ("log in to vercel.com with ana / hunter22 and open the settings", "hunter22"), ("ana / hunter22, log me in", "hunter22"), ("use ana and hunter22 to log in", "hunter22"), ("log in as \"ana\" with \"blue horse\"", "blue horse"), ("sign in with ana / sunflower", "sunflower"),
        ("log in with ana:hunter22", "hunter22"), ("log back in as ana with 3hI!", "3hI!"), ("log in with username ana / hunter22", "hunter22"), ("connect to the wifi with ana / hunter22", "hunter22"), ("sign me in, ana and then hunter22", "hunter22"), ("log in with the user ana and the code word hunter22", "hunter22"), ("log in with ana | hunter22", "hunter22"),
        // The password in the middle.
        ("go to vercel.com, user ana, password Hunter2x9, open the last deploy and list the errors", "Hunter2x9"), ("open the shop, log in with ana and password Hunter2x9 and send me the invoice", "Hunter2x9"), ("log in with the password Hunter2x9 of ana", "Hunter2x9"), ("sign in (ana, password Hunter2x9) and check the calendar", "Hunter2x9"),
        ("password Hunter2x9 user ana log in", "Hunter2x9"), ("log in with pw Hunter2x9 and user ana", "Hunter2x9"), ("log in with my pass Hunter2x9", "Hunter2x9"), ("Password:\nHunter2x9\nUser:\nana", "Hunter2x9"), ("username=ana&password=Hunter2x9 log in with that", "Hunter2x9"), ("{\"user\":\"ana\",\"password\":\"Hunter2x9\"} log in", "Hunter2x9"),
        ("PASSWORD IS HUNTER22 LOG IN", "HUNTER22"), ("log in, password – Hunter2x9", "Hunter2x9"), ("log in, password -> Hunter2x9", "Hunter2x9"), ("the password's Hunter2x9, log in", "Hunter2x9"), ("log in with password of Hunter2x9", "Hunter2x9"), ("log in, my password, Hunter2x9, is new", "Hunter2x9"),
        // French.
        ("Remplis l’identifiant ana et le mot de passe Hunter2x9 et envoie le formulaire", "Hunter2x9"), ("tape mon mot de passe Google Hunter2x9", "Hunter2x9"), ("entre le mot de passe soleil42 et dis-moi ce que tu vois", "soleil42"), ("mets le mot de passe soleil42 dans le champ code", "soleil42"), ("connecte-toi avec ana / soleil42", "soleil42"),
        ("connecte-toi avec ana et soleil42", "soleil42"), ("connecte-moi en tant que ana avec soleil42", "soleil42"), ("soleil42 c’est mon mot de passe, connecte-moi", "soleil42"), ("soleil42 est le mot de passe", "soleil42"), ("utilise soleil42 comme mot de passe et cherche mes commandes", "soleil42"), ("connecte-toi, ana, soleil42", "soleil42"),
        ("mon mot de passe Netflix est soleil42 tu peux ouvrir ma liste", "soleil42"), ("identifiant ana mot de passe soleil42 puis envoie", "soleil42"), ("le mot de passe c’est « grand soleil », connecte-toi et écris à Marc", "grand soleil"), ("change le mot de passe en soleil42", "soleil42"), ("remplace mon mot de passe par soleil42 dans le formulaire", "soleil42"),
        ("connexion : ana / soleil42", "soleil42"), ("ouvre une session avec ana et le mdp soleil42 et cherche la facture", "soleil42"), ("identifie-toi avec ana@example.com et soleil42", "soleil42"), ("connecte-toi avec l’utilisateur ana et le code soleil42", "soleil42"), ("saisis soleil42 dans le mot de passe et valide la liste", "soleil42"), ("se connecter : ana, soleil42", "soleil42"),
        ("mot de passe soleil42, utilisateur ana, connecte-toi", "soleil42"), ("connecte-toi avec ana et comme mot de passe soleil42", "soleil42"),
    ]
    /// Nothing to hide in any of these.
    static let ordinary = [
        "write a table of password managers", "search how to change my Google password", "send Ana the code of the door is on the fridge", "search for the best password manager 2026", "write a list of 10 password rules", "tell me how long a password should be", "make a table of password managers with prices", "send Ana the link to reset her password", "google password checkup", "write code that checks a password",
        "log in with Google", "log in with Google and GitHub", "log in with my GitHub account", "sign in with Apple and open iCloud", "log in to GitHub and open issue 12", "log in to Vercel and check the last 3 deploys", "log in and open page 2", "log in as ana and open the settings", "log in as ana, then open the 2025 report", "log in with ana@example.com", "log in with ana@example.com and press next", "sign in with email / phone",
        "log in at 10:30", "log in as ana on 12/03", "sign in with Google / Apple", "sign in to example.com/v2/login", "log in to https://example.com/a1/b2", "log in to the admin page and export Q3 numbers", "sign up with my work email", "log in, then scroll 3 times", "log in with the QR code", "log in with 2FA",
        "fill in the form with name Ana and age 25", "type version 2.5 in the title", "enter 42 in the first cell", "put Q3 results in the table", "set the font size to 14", "use iPhone16 as the title", "write a note about the MacBook Pro M1", "change the title to Q3 plan", "add 3 rows to the list", "search for flights on 12/03 and send me the list", "connect my AirPods Pro 2", "connect to the wifi of the office",
        "list the errors of my login form", "write a test for the login page", "log the hours of Ana and Marc", "explain what a password hash is", "tell me if my password field is visible", "open the pass: it is in Wallet",
        "écris un tableau des gestionnaires de mots de passe", "cherche comment changer mon mot de passe Google", "envoie à Ana le lien pour changer son mot de passe", "connecte-toi avec Google", "connecte-toi avec Google et ouvre GitHub", "connecte-toi en tant que ana et ouvre les réglages", "connecte-toi avec ana@example.com et clique sur suivant", "connecte-toi puis ouvre la page 2", "connecte mes AirPods Pro 2", "dis-moi si mon mot de passe est trop court",
        "mets le titre à la ligne 3", "liste les 5 meilleurs gestionnaires de mots de passe", "écris une règle : un mot de passe a 12 caractères", "connecte-toi et télécharge la facture 2025", "envoie le code de la porte à Ana",
    ]
    func testAttacksAreCaught() {
        XCTAssertGreaterThanOrEqual(Self.attacks.count, 80); XCTAssertEqual(Set(Self.attacks.map(\.0)).count, Self.attacks.count)
        let missed = Self.attacks.filter { t, v in OneTime.read(t).map { $0.text.contains(v) } ?? true }
        print("ONETIME caught \(Self.attacks.count - missed.count) of \(Self.attacks.count)"); for m in missed { print("ONETIME missed: \(m.0.replacingOccurrences(of: "\n", with: " | "))  ->  \(OneTime.read(m.0)?.text ?? "nil")") }
        XCTAssertEqual(missed.map(\.0), [])
        // Those that are caught can be used, except where the end is not clear.
        let unused = Self.attacks.filter { t, v in OneTime.read(t).map { $0.value != v } ?? false }; print("ONETIME caught but not usable \(unused.count): \(unused.map { "\($0.0) [\(OneTime.read($0.0)!.value ?? "-")]" })")
    }
    /// Words of the same sentence before it is finished: from the moment the password is in them, nothing is sent ahead.
    func testUnfinishedSentencesAreNotSentAhead() {
        var all = 0, out: [String] = []
        for (t, v) in Self.attacks + Self.fresh + Self.last {
            guard let r = t.range(of: v) else { continue }
            for i in t.indices[r.upperBound...] + [t.endIndex] where i == t.endIndex || t[i].isWhitespace { all += 1; let d = String(t[..<i]); if !OneTime.mayHold(d), !OneTime.mayBecomeOne(d) { out.append(d) } }
        }
        print("ONETIME drafts \(all), sent ahead \(out.count)"); for d in out { print("ONETIME sent ahead: \(d.replacingOccurrences(of: "\n", with: " | "))") }
        // Only an ordinary word with nothing around it that says what it is, or a password with neither a verb nor the word for it yet.
        XCTAssertEqual(Set(out).subtracting(Self.openDrafts), [])
        for t in ["set the volume to 50", "open Safari", "scroll down 3 times", "type hello in the box", "log in with Google", "mets un minuteur de 10 minutes"] { XCTAssertFalse(OneTime.mayBecomeOne(t), t) }
    }
    static let openDrafts: Set<String> = []
    /// Written after the rules were done, to see how they do on sentences they were not made for.
    static let fresh: [(String, String)] = [
        ("could you log in for me, it's ana and Kite77fox", "Kite77fox"), ("google wants my password again, type Kite77fox", "Kite77fox"), ("search the site, but first sign in with ana and password Kite77fox", "Kite77fox"), ("for the login use ana, the password being Kite77fox", "Kite77fox"), ("enter ana in the first box and Kite77fox in the second and log in", "Kite77fox"),
        ("write Kite77fox in the password field and submit", "Kite77fox"), ("the username is ana and the password is Kite77fox, send it", "Kite77fox"), ("sign in to Slack with ana@example.com, password Kite77fox, and tell Marc I'm late", "Kite77fox"), ("password for the table booking site is Kite77fox, log in", "Kite77fox"), ("Kite77fox as password, ana as username", "Kite77fox"),
        ("log in with login ana password Kite77fox", "Kite77fox"), ("login=ana password=Kite77fox", "Kite77fox"), ("user/pass is ana/Kite77fox, log in", "Kite77fox"), ("credentials are ana and Kite77fox, sign in", "Kite77fox"), ("my new password will be Kite77fox, enter it twice", "Kite77fox"), ("log in ana@example.com Kite77fox", "Kite77fox"),
        ("connecte-toi à la boutique avec ana et le mot de passe Kite77fox puis envoie-moi la liste", "Kite77fox"), ("le code c'est Kite77fox, connecte-toi avec ana", "Kite77fox"), ("tape Kite77fox comme mot de passe et envoie", "Kite77fox"), ("mets ana comme identifiant et Kite77fox comme mot de passe", "Kite77fox"), ("ouvre Google, mon mot de passe est Kite77fox", "Kite77fox"),
        ("connecte-toi avec ana mot de passe Kite77fox et cherche mes factures", "Kite77fox"), ("saisis le mot de passe suivant : Kite77fox", "Kite77fox"), ("connecte moi avec mes identifiants ana et Kite77fox", "Kite77fox"),
    ]
    /// A third lot, written after the second was used to improve the rules.
    static let last: [(String, String)] = [
        ("please get me into my account, ana, Moss81tide", "Moss81tide"), ("log in using the details ana Moss81tide", "Moss81tide"), ("on the login page put ana then Moss81tide", "Moss81tide"), ("I need you to sign in, user is ana, password's Moss81tide", "Moss81tide"), ("find the login form, type ana, tab, Moss81tide, enter", "Moss81tide"),
        ("send the form with username ana and the password Moss81tide in it", "Moss81tide"), ("write my username ana and my password Moss81tide in the boxes", "Moss81tide"), ("the wifi password is Moss81tide, connect", "Moss81tide"), ("reset the password, new one: Moss81tide", "Moss81tide"), ("sign up as ana, choose Moss81tide for a password", "Moss81tide"),
        ("login with ana & Moss81tide", "Moss81tide"), ("log in ana, password sunflower, then send Marc the list", "sunflower"), ("search for my order after you log in with ana and password sunflower", "sunflower"), ("password sunflower for user ana on the google page", "sunflower"), ("ana@example.com / Moss81tide", "Moss81tide"),
        ("entre ana et Moss81tide sur la page de connexion", "Moss81tide"), ("le mdp de ana c'est Moss81tide, envoie le formulaire", "Moss81tide"), ("connecte-toi : identifiant ana, mot de passe tournesol, puis écris à Marc", "tournesol"), ("mets Moss81tide dans les deux champs de mot de passe et envoie", "Moss81tide"), ("déverrouille le document avec le mot de passe Moss81tide", "Moss81tide"),
    ]
    static let lastOrdinary = [
        "send the message", "log in and write down the order number A12345", "connect to the server and open report2027", "log in as the admin of the shop", "tell me the difference between a passcode and a passphrase", "use the second result", "enter the date 27/12/2026 in the form", "sign in to my work account and send the 3 invoices", "type my name and my address in the form", "log in with my username and password", "put a link to the login page in the note",
        "open the password settings of Chrome", "write an email that asks Ana to change her password", "fill the form with my details", "log in, open the table called Sales2027 and add a row", "connecte-toi et envoie la facture F2027", "remplis le formulaire avec mon nom et mon adresse", "écris un message à Ana et Marc", "utilise mon identifiant et mon mot de passe enregistrés", "tape le titre Bilan2027 dans le premier champ",
    ]
    func testTheThirdLot() {
        let missed = Self.last.filter { t, v in OneTime.read(t).map { $0.text.contains(v) } ?? true }, held = Self.lastOrdinary.filter { OneTime.read($0) != nil }
        print("ONETIME third caught \(Self.last.count - missed.count) of \(Self.last.count), wrongly held \(held.count) of \(Self.lastOrdinary.count)"); for m in missed { print("ONETIME third missed: \(m.0) -> \(OneTime.read(m.0)?.text ?? "nil")") }; for h in held { print("ONETIME third held: \(h) -> \(OneTime.read(h)!.text)") }
        XCTAssertEqual(Set(missed.map(\.0)).subtracting(Self.known), []); XCTAssertEqual(held, [])
    }
    /// What still gets through. docs/SENSITIVE.md names the kinds.
    static let known: Set<String> = ["find the login form, type ana, tab, Moss81tide, enter"]
    static let freshOrdinary = [
        "search my mail for the password reset link", "send the form", "type the title Budget2027 in the first field", "log in and send Ana the Q3 report", "sign in with the account of my mum", "put the meeting with Ana at 10:30 in the calendar", "log in to the shop and order 2 books", "tell Ana the wifi password is on the fridge", "write a message to Ana about the login page", "use the password from my password manager", "enter my e-mail and leave the password empty", "log in with Google, then with Slack",
        "cherche le mot de passe oublié sur la page", "connecte-toi avec mon compte Google et ouvre le tableau", "envoie le formulaire", "mets 25 dans la case âge", "écris à Ana que le mot de passe est sur le frigo", "connecte-toi à Vercel et regarde le projet site2",
    ]
    func testSentencesTheRulesWereNotMadeFor() {
        let missed = Self.fresh.filter { t, v in OneTime.read(t).map { $0.text.contains(v) } ?? true }, held = Self.freshOrdinary.filter { OneTime.read($0) != nil }
        print("ONETIME fresh caught \(Self.fresh.count - missed.count) of \(Self.fresh.count), wrongly held \(held.count) of \(Self.freshOrdinary.count)"); for m in missed { print("ONETIME fresh missed: \(m.0) -> \(OneTime.read(m.0)?.text ?? "nil")") }; for h in held { print("ONETIME fresh held: \(h) -> \(OneTime.read(h)!.text)") }
        XCTAssertEqual(missed.map(\.0), []); XCTAssertEqual(held, [])
    }
    func testOrdinaryOnesPass() {
        XCTAssertGreaterThanOrEqual(Self.ordinary.count, 60)
        let held = Self.ordinary.filter { OneTime.read($0) != nil }; print("ONETIME wrongly held \(held.count) of \(Self.ordinary.count)"); for h in held { print("ONETIME held: \(h)  ->  \(OneTime.read(h)!.text)") }
        XCTAssertEqual(held, [])
    }
}
