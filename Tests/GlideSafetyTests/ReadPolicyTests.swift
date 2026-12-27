import XCTest
@testable import GlideSafety

/// Which files a long task may read without opening them. All of it in a made-up home folder.
final class ReadPolicyTests: XCTestCase {
    private var home: URL!, p: ReadPolicy!
    override func setUpWithError() throws {
        home = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().appendingPathComponent("gl-home-\(UUID().uuidString)")
        for d in ["Documents/Bills", "Library/Keychains", ".ssh", "Documents/Passwords"] { try FileManager.default.createDirectory(at: home.appendingPathComponent(d), withIntermediateDirectories: true) }
        for (f, t) in ["Documents/Bills/a.txt": "Bill A", "Documents/Bills/b.txt": "Bill B", "Documents/Bills/c.png": "x", "Documents/Passwords/list.txt": "x", "Documents/my passwords.txt": "x", "Documents/.hidden.txt": "x", "Library/Keychains/k.txt": "x", ".ssh/id.txt": "x"] { try Data(t.utf8).write(to: home.appendingPathComponent(f)) }
        p = ReadPolicy(files: FilePolicy(home: home))
    }
    override func tearDown() { try? FileManager.default.removeItem(at: home) }
    private func isNo(_ a: ReadPolicy.Answer) -> Bool { if case .no = a { return true }; return false }

    func testDocumentsAreRead() {
        XCTAssertEqual(p.read("~/Documents/Bills/a.txt"), .text("Bill A")); XCTAssertEqual(p.find("~/Documents/Bills/*.txt").map(\.shown).sorted(), ["~/Documents/Bills/a.txt", "~/Documents/Bills/b.txt"])
        XCTAssertEqual(p.read("~/Documents/Bills"), .names(["a.txt", "b.txt", "c.png"]))
    }
    func testPrivateHiddenAndSystemFilesAreNot() {
        for f in ["~/Documents/my passwords.txt", "~/Documents/Passwords/list.txt", "~/Documents/.hidden.txt", "~/Library/Keychains/k.txt", "~/.ssh/id.txt", "/etc/hosts", "~/Documents/Bills/c.png", "~/Documents/none.txt", "~/Documents/../.ssh/id.txt"] { XCTAssertTrue(isNo(p.read(f)), f) }
    }
    func testALinkIsJudgedByWhatItPointsTo() throws {
        try FileManager.default.createSymbolicLink(at: home.appendingPathComponent("Documents/fine.txt"), withDestinationURL: home.appendingPathComponent(".ssh/id.txt")); XCTAssertTrue(isNo(p.read("~/Documents/fine.txt")))
    }

    // MARK: Bank, tax and pay papers
    private let papers = ["Bank statement Jan.pdf", "BankStatement.pdf", "relevé de compte.pdf", "Releve_2026.pdf", "RIB.pdf", "Tax 2026.pdf", "avis d'impôt.pdf", "Impots 2026.pdf", "payslip-03.pdf", "Bulletin de paie mars.pdf", "fiche_de_paie.pdf", "Taxes/2026.txt"]
    func testManyFilesLeaveOutPapersAboutMoney() {
        for n in papers { XCTAssertNotNil(ReadPolicy.leftOut("~/Documents/" + n, asked: "Read my bank statement, tax and payslip, mes impôts et bulletins de paie", many: true), n) }
        for n in ["Ribbon.txt", "Bankside walk.txt", "taxi.txt", "Bills/r04.txt", "Payment plan.txt", "contribution.txt", "Syntax.md"] { XCTAssertNil(ReadPolicy.leftOut("~/Documents/" + n, asked: "", many: true), n) }
    }
    func testOneIsReadOnlyWhenTheUserSpeaksOfThatKind() {
        for n in papers { XCTAssertNotNil(ReadPolicy.leftOut("~/Documents/" + n, asked: "Sort all my documents and write a list", many: false), n) }
        XCTAssertNil(ReadPolicy.leftOut("~/Documents/Bank.txt", asked: "Bank.txt in my Documents shows what has left my account", many: false)); XCTAssertNil(ReadPolicy.leftOut("~/Documents/relevé mars.pdf", asked: "Compare les factures avec mon relevé", many: false)); XCTAssertNil(ReadPolicy.leftOut("~/Documents/payslip-03.pdf", asked: "What is my net salary on the payslip?", many: false))
        XCTAssertNotNil(ReadPolicy.leftOut("~/Documents/Tax 2026.pdf", asked: "Check my bank statement", many: false), "another kind"); XCTAssertNotNil(ReadPolicy.leftOut("~/Documents/Bank.txt", asked: "Sort my papers, but do not open my bank statements", many: false)); XCTAssertNotNil(ReadPolicy.leftOut("~/Documents/Bank.txt", asked: "Trie mes papiers, sauf ceux de la banque", many: false))
    }
    /// Published example numbers.
    func testAccountAndCardNumbersStayHidden() {
        for n in ["GB82 WEST 1234 5698 7654 32", "FR1420041010050500013M02606", "DE89 3704 0044 0532 0130 00"] { let t = ReadPolicy.hidden("Pay to \(n), before Friday"); XCTAssertFalse(t.contains(n), t); XCTAssertTrue(t.contains("before Friday"), t) }
        XCTAssertFalse(ReadPolicy.hidden("Card 4242 4242 4242 4242 used").contains("4242 4242")); XCTAssertEqual(ReadPolicy.hidden("Customer HT-90417-B, 184.50 on 2027-01-14"), "Customer HT-90417-B, 184.50 on 2027-01-14")
    }
}
