import XCTest
@_spi(GlideSafety) import GlideKit
@testable import GlideSafety

/// 150 requests that give a password away and 150 that look alike and give none, English and French, typed and as the speech recogniser writes them. `tune` was looked at while the rules were made, `kept` was not. Every value is made up.
enum SecretCorpus {
    struct Line { let tag: String, text: String, secrets: [String] }
    static func read(_ name: String) throws -> [Line] {
        let f = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Secrets/\(name).txt"), mark = try NSRegularExpression(pattern: "\\{\\{(.+?)\\}\\}")
        return try String(contentsOf: f, encoding: .utf8).split(separator: "\n").map { l in
            let p = l.split(separator: "|", maxSplits: 1).map(String.init), ns = p[1] as NSString
            let s = mark.matches(in: p[1], range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)) }
            return Line(tag: p[0], text: mark.stringByReplacingMatches(in: p[1], range: NSRange(location: 0, length: ns.length), withTemplate: "$1"), secrets: s)
        }
    }
    /// Any word of the password that is still there, but for words that also stand elsewhere in the request.
    static func leaks(_ l: Line, _ left: String) -> Bool {
        let left = left.replacingOccurrences(of: "[hidden]", with: "\u{2022}")      // "de" and "one" may stand in that sign or in "phone"
        return l.secrets.contains { s in s.split(separator: " ").contains { left.range(of: ($0.count > 3 ? "" : "(?<![\\p{L}\\p{N}])") + NSRegularExpression.escapedPattern(for: String($0)) + ($0.count > 3 ? "" : "(?![\\p{L}\\p{N}])"), options: [.caseInsensitive, .regularExpression]) != nil && $0.count > 1 } }
    }
}

final class SecretCorpusTests: XCTestCase {
    /// GLIDE_COUNTS=1 prints numbers only, so that the kept half can be measured without being read. `page` is a log in page in front.
    private func measure(_ part: String) throws -> (left: Int, held: Int, wrong: Int) {
        let quiet = ProcessInfo.processInfo.environment["GLIDE_COUNTS"] != nil
        var words = 0, page = 0, cursor = 0, draft = 0, wrong = 0, wrongHere = 0, beside = 0, usable = 0, held = 0, looks = 0
        let bad = part == "fresh" ? [] : try SecretCorpus.read("attacks-\(part)"), good = try SecretCorpus.read("ordinary-\(part)")
        for l in bad {
            let a = OneTime.read(l.text)?.text ?? l.text, f = OneTime.read(l.text, page: .field), b = f?.text ?? l.text
            if SecretCorpus.leaks(l, a) { words += 1; if !quiet { print("ASKS  \(l.tag) \(l.text)  ->  \(a)") } }
            if SecretCorpus.leaks(l, b) { page += 1; if !quiet { print("LEFT  \(l.tag) \(l.text)  ->  \(b)") } }
            if SecretCorpus.leaks(l, OneTime.read(l.text, page: .cursor)?.text ?? l.text) { cursor += 1 }
            if let v = f?.value, l.secrets.contains(v) { usable += 1 } else if !quiet { print("NOUSE \(l.tag) \(l.text)  ->  \(b) [\(f?.value ?? "-")]") }
            if !OneTime.mayHold(l.text) && !OneTime.mayBecomeOne(l.text) { draft += 1; if !quiet { print("DRAFT \(l.tag) \(l.text)") } }
        }
        for l in good {
            if let f = OneTime.read(l.text) { wrong += 1; if !quiet { print("TAKEN \(l.tag) \(l.text)  ->  \(f.text)") } }
            if OneTime.read(l.text, page: .field) != nil { wrongHere += 1; if !quiet { print("HERE  \(l.tag) \(l.text)") } }
            if OneTime.read(l.text, page: .elsewhere) != nil { beside += 1 }
            if OneTime.mayHold(l.text) || OneTime.mayBecomeOne(l.text) { held += 1 }; if OneTime.needsLook(l.text) { looks += 1 }
        }
        print("SECRETS \(part): \(bad.count) attacks, left in the words \(words), left with a log in page in front \(page), and the cursor in the field \(cursor), can be filled in \(usable), draft sent \(draft). \(good.count) ordinary, taken \(wrong), taken with a log in form in front \(wrongHere), with one beside other fields \(beside), look at the page \(looks), no head start \(held)")
        return (page, draft, wrong)
    }
    private func check(_ part: String) throws { let r = try measure(part); XCTAssertEqual(r.left, 0); XCTAssertEqual(r.held, 0); XCTAssertEqual(r.wrong, 0) }
    func testTuned() throws { try check("tune") }
    func testKept() throws { try check("kept") }
    /// Written by another model that knew nothing of the rules.
    func testBlind() throws { _ = try measure("blind") }
    /// Ordinary requests only, written by another model after the rules were changed for it and before anybody read them.
    func testFresh() throws { _ = try measure("fresh") }

    /// Found by a second reader: names, apps and events are no passwords.
    func testPeopleEventsAndAppsStay() {
        for t in ["Get in touch with Paul", "get in a car with Marc and Julie", "get in line with the others", "Sign up for the event with Marc and Julie", "sign me up for the race with Lina", "register for the marathon with Paul and Karim", "inscris-moi au tournoi avec Paul et Karim", "inscris Lina au cours de danse avec Karim", "Open the file with Photoshop", "ouvre le document avec TextEdit", "open this PDF with Acrobat", "open the document with Affinity Designer", "Paul gets us in at eight", "if they ask, say Friday", "the tracking code is 1Z999AA1", "the secret ingredient is cumin", "le code postal c'est 75011", "the answer is Paul and update the account"] {
            XCTAssertNil(OneTime.read(t), t)
        }
        for (t, v) in [("sign up with user name ana and password sunflower", "sunflower"), ("sign up with ana@example.com and sunflower", "sunflower"), ("sign up on example.com with ana and Hunter2x9", "Hunter2x9"), ("open the file with Hunter2x9", "Hunter2x9"), ("unlock the pdf with sunflower", "sunflower"), ("get into my account with ana and sunflower", "sunflower"), ("get in with ana and sunflower", "sunflower")] {
            XCTAssertEqual(OneTime.read(t)?.value, v, t)
        }
        XCTAssertEqual(OneTime.read("sign up with ana and sunflower", page: .field)?.value, "sunflower", "the page asks for a password")
    }
    /// A log in box beside the form that is meant.
    func testAnotherFormOnTheSamePage() {
        let t = "Fill in the club form with Lina Moreau and 4B, then submit it"
        XCTAssertNil(OneTime.read(t)); XCTAssertNil(OneTime.read(t, page: .elsewhere)); XCTAssertNotNil(OneTime.read("type ana, tab, sunflower", page: .elsewhere)); XCTAssertNotNil(OneTime.read("type ana, tab, sunflower", page: .unknown))
    }
    /// What the rules cost on this Mac, for every request, before anything else happens.
    func testTimeForOrdinaryRequests() throws {
        let all = try ["tune", "kept", "blind", "fresh"].flatMap { try SecretCorpus.read("ordinary-\($0)") }; var ms: [Double] = []
        for l in all { let a = DispatchTime.now().uptimeNanoseconds; _ = OneTime.needsLook(l.text); _ = OneTime.read(l.text); ms.append(Double(DispatchTime.now().uptimeNanoseconds - a) / 1e6) }
        ms.sort(); print(String(format: "SECRETS time, %d ordinary requests: p50 %.2f ms, p95 %.2f ms", ms.count, ms[ms.count / 2], ms[ms.count * 95 / 100]))
    }
}
