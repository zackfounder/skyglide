import XCTest
import GlideKit

/// Every value here is made up.
final class ShieldTests: XCTestCase {
    let key = "Zq7Rk2Xw9Lm4Tb8Vn3Hc6Yd1", odd = "p@s$/w0rd &<é>!z"
    func shield(_ v: String...) -> Shield { let s = Shield(); for x in v { s.learn(SecretBytes(x)) }; return s }

    func testEveryFormOfAValueIsTakenOut() {
        for v in [key, odd, "blue-Tiger_42-moss"] {
            let s = shield(v), d = Data(v.utf8)
            var forms = [v, "x" + v + "y", v.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!, d.map { String(format: "%02X", $0) }.joined(), v.uppercased(), v.lowercased(),
                         v.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;"),
                         v.map(String.init).joined(separator: "\u{200B}"), v.map(String.init).joined(separator: " "), v.map(String.init).joined(separator: "\n"), v.decomposedStringWithCanonicalMapping,
                         String(decoding: try! JSONSerialization.data(withJSONObject: ["k": v]), as: UTF8.self)]
            for pad in ["", "a", "ab", "user@example.com:"] { forms.append(Data((pad + v + "zz").utf8).base64EncodedString()); forms.append(Data((pad + v).utf8).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")) }
            for f in forms { let c = s.clean("before \(f) after"); XCTAssertTrue(c.contains(Shield.gone), "\(forms.firstIndex(of: f)!) of a value with \(v.count) signs"); XCTAssertFalse(c.contains(f)); XCTAssertTrue(c.hasPrefix("before ") && c.hasSuffix(" after"), "only the value goes") }
        }
    }
    func testAnyPieceOfEightIsTakenOut() {
        let s = shield(key)
        for i in 0...(key.count - 8) { let p = String(key.dropFirst(i).prefix(8)); XCTAssertEqual(s.clean("<< \(p) >>"), "<< [hidden] >>") }
        XCTAssertEqual(s.clean("url https://x.test/?k=\(key)&z=1 end"), "url https://x.test/?k=[hidden]&z=1 end")
    }
    func testOnlyTheEndsShown() {
        let s = shield(key)
        for t in ["••••6Yd1", "Zq7R••••••", "Zq7R...6Yd1", "**** 6Yd1", "key ending in 6Yd1", "se termine par 6Yd1", "xxxx6Yd1", "Zq7R…c6Yd1"] { let c = s.clean(t); XCTAssertFalse(c.contains("6Yd1") || c.contains("Zq7R"), t) }
        for t in ["ending in 2026", "•••• 1234", "room 6Yd1 is open"] { XCTAssertEqual(s.clean(t), t) }
    }
    func testOrdinaryTextStays() {
        let s = shield(key, "password2024!", "correct horse battery staple")
        for t in ["Enter your password to continue", "The horse was correct", "A battery of tests", "Order 2024 is on its way", "", "ok"] { XCTAssertEqual(s.clean(t), t) }
        XCTAssertEqual(s.clean("it is correct horse battery staple."), "it is [hidden]."); XCTAssertEqual(s.clean("password2024!"), "[hidden]")
        XCTAssertEqual(Shield().clean("sk_\("live")_abcdefgh12345678"), "sk_\("live")_abcdefgh12345678", "without a vault nothing changes")
    }
    func testKeysNobodyStoredYet() {
        let s = Shield(); s.shapes = .known
        let live = "sk_" + "live_51Habcdefgh12345678", odd = "a8f3k2j5h7g9d1s4q6w8e0r2"
        XCTAssertEqual(s.clean("Your key: \(live)."), "Your key: [hidden]."); XCTAssertTrue(s.clean(odd) == odd)
        s.shapes = .any
        XCTAssertEqual(s.clean(odd), "[hidden]"); XCTAssertEqual(s.clean("id 3f2504e0-4f89-41d3-9a0c-0305e82c3301"), "id [hidden]")
        for t in ["my-project-git-main-user1.vercel.app", "press e12 button", "https://vercel.com/dashboard", "internationalization", "2026-12-27 10:30"] { XCTAssertEqual(s.clean(t), t) }
    }
    /// What the keeper may take in from a page is exactly what a model must not have read before.
    func testWhateverCountsAsAKeyIsHiddenFirst() {
        let s = Shield(); s.shapes = .any
        let made = ["wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY", "Ab3+Cd4/Ef5+Gh6/Ij7+Kl8/Mn9=", "x7Qm2.Rt9Lp4.Vb8Nc3.Wk5Hd6", "9fQ2xLr8Tz4Kc7Vm1Bn6Wp3Hs5Jd0Gy", "Zk4/Pq9+Lm2/Xv7+Bn3/Rt8+Hc5/Wd1", "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.c2lnbmF0dXJlLTEyMw", "re_9Kd3Lm5Np7Qr2St4Vw6", "0123456789abcdef0123456789abcdef01234567", "com.K7x9Qw2.Lp4Rt8.Vn3Hc6Yd1", "a1b2c3/d4e5f6/g7h8i9/j0k1l2", "WXYZ-QRST-1234-ABCD-5678"]
        for k in made {
            XCTAssertTrue(Shield.looksLikeKey(k), k)
            for t in [k, "Your key: \(k).", "\"\(k)\"", "AWS_SECRET (\(k))", "<\(k)>", "`\(k)`, copy it", "{\(k)}!"] { XCTAssertEqual(Shield.keys(in: t), [k], t); let c = s.clean(t); XCTAssertFalse(c.contains(k) || !Shield.keys(in: c).isEmpty, t); XCTAssertTrue(c.contains(Shield.gone)) }
        }
        // Many made at random, from the letters of base64 and with dots.
        var g = SystemRandomNumberGenerator(); let signs = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/._-=")
        for _ in 0..<3000 { let t = "a \(String((0..<Int.random(in: 16...60, using: &g)).map { _ in signs.randomElement(using: &g)! })) b"; for k in Shield.keys(in: t) { XCTAssertFalse(s.clean(t).contains(k), t) } }
        XCTAssertEqual(s.clean("https://x.example/keys/x7QmRt9Lp4Vb8Nc3Wk5Hd6?a=1"), "https://x.example/keys/[hidden]?a=1", "the site stays, or nobody knows which page it is")
        XCTAssertEqual(s.clean("x.example/t?token=x7QmRt9Lp4Vb8Nc3Wk5Hd6"), "x.example/t?token=[hidden]")
    }
    func testThePasswordInAnAddress() {
        let s = Shield()
        for shapes in [Shield.Shapes.known, .any] {
            s.shapes = shapes
            for (t, w) in [("DATABASE_URL=postgresql://admin:tiger@db.example.com:5432/app", "tiger"), ("postgres://a.b:p%40ss@db.example.com/x", "p%40ss"), ("mysql://root:12345@localhost", "12345"), ("redis://:hush@cache.example:6379", "hush"), ("mongodb+srv://u:ab/cd+e@db.example.com/x", "ab/cd+e"), ("https://me:p@ss@example.com/x", "p@ss"), ("amqp://me@x.example:moss@mq.example", "moss"), ("{\"url\":\"postgres://u:lion@h.example/x\"}", "lion")] {
                let c = s.clean(t); XCTAssertEqual(c, t.replacingOccurrences(of: ":" + w + "@", with: ":[hidden]@"), t)
            }
            for t in ["http://localhost:3000/@me", "https://example.com:8443/users/@bob?mail=a@example.com", "see http://localhost:3000 or a@example.com", "https://medium.com/@bob/a:b@c", "git@github.com:me/site.git", "ssh://git@github.com/me/site"] { XCTAssertEqual(s.clean(t), t) }
        }
        s.shapes = .off; XCTAssertEqual(s.clean("postgres://u:lion@h.example"), "postgres://u:lion@h.example")
    }
    func testNamesPathsAndAddressesStay() {
        let s = Shield(); s.shapes = .any
        for t in ["/Users/marie/Documents/report2.pdf", "https://docs.example.com/guides/getting-started-with-version2/index.html", "docs.example.com/guides/chapter-12/page-3", "~/Projects/site2/src/components/Header.swift", "2026-12-27T10:30:00", "marie.dupont2@example.com", "my-long-project-name-version-2", "com.example.app.version2", "e14 button \"Save changes\" = \"on\"", "press|e12", "https://www.example.com/search?q=cheap+flights+to+rome+2027&page=2"] { XCTAssertEqual(s.clean(t), t); XCTAssertEqual(Shield.keys(in: t), [], t) }
    }
    func testAWholeWindow() {
        let s = shield(key), a = app("com.google.Chrome")
        let e = [b(1, "Name", "AXTextField", value: "PROD_KEY", web: true), b(2, "Value", "AXTextField", value: key, web: true), b(3, String(key.prefix(6)), "AXStaticText", web: true), b(4, String(key.dropFirst(6).prefix(6)), "AXStaticText", web: true), b(5, "Save", web: true)]
        var w = snap(a, "Keys \(key)", e, text: "e1 field \"Name\" = \"PROD_KEY\"\n  e2 field \"Value\" = \"\(key)\"\ne3 text \"\(key.prefix(6))\"\ne4 text \"\(key.dropFirst(6).prefix(6))\"\ne5 button \"Save\""); w.page = "It is \(key)"; w.address = "x.test/\(key)"
        let c = s.clean(w), all = [c.window, c.text, c.page, c.address] + c.elements.flatMap { [$0.label, $0.value ?? ""] }
        for t in all { XCTAssertFalse(t.contains(key.prefix(6)) || t.contains(key.dropFirst(6).prefix(6)), "a piece is left") }
        XCTAssertEqual(c.elements.map(\.id), [1, 2, 3, 4, 5]); XCTAssertEqual(c.elements[0].value, "PROD_KEY"); XCTAssertEqual(c.elements[1].label, "Value"); XCTAssertEqual(c.elements[1].value, "[hidden]"); XCTAssertEqual(c.elements[4].label, "Save")
        XCTAssertTrue(c.text.contains("  e2 field \"Value\" = \"[hidden]\"")); XCTAssertTrue(c.text.contains("e5 button \"Save\""))
    }
    func testNoPictureWhereAValueCouldBe() {
        let s = shield(key), a = app("com.google.Chrome")
        func page(_ host: String, _ text: String = "hello") -> Snapshot { var w = snap(a, "Page", [], text: text); w.address = host; return w }
        XCTAssertTrue(s.mayPicture(page("vercel.com/x"))); XCTAssertFalse(s.mayPicture(page("vercel.com/x", "see \(key)")))
        s.taint(app: a.bundleID, host: "vercel.com")
        XCTAssertFalse(s.mayPicture(page("vercel.com/y"))); XCTAssertTrue(s.mayPicture(page("example.com"))); XCTAssertFalse(s.mayPicture(page("")), "a browser that does not say where it is")
        s.taint(app: "com.example.tool", host: nil); XCTAssertFalse(s.mayPicture(snap(Apps.generic, "x", [])))
        s.expecting = true; XCTAssertFalse(s.mayPicture(page("example.com")))
    }
    func testBytesNeverPrint() {
        let v = SecretBytes(key)
        for t in ["\(v)", String(describing: v), String(reflecting: v), { var o = ""; dump(v, to: &o); return o }(), "\([v])", "\(Optional(v) as Any)"] { XCTAssertFalse(t.contains(key), "printed") }
        XCTAssertEqual(v.text(), key); XCTAssertTrue(v.isSame(as: SecretBytes(key))); XCTAssertFalse(v.isSame(as: SecretBytes(key + "x"))); XCTAssertFalse(v.isSame(as: SecretBytes(String(key.dropLast()) + "x")))
        var d = Data(key.utf8); _ = SecretBytes(taking: &d); XCTAssertTrue(d.isEmpty)
    }
    func testSpeed() {
        let s = shield(key, "an0ther-Value_99", "th1rd.secret!pass"); s.shapes = .any
        let page = String((0..<4000).map { "Line \($0) of an ordinary page with some words in it. " }.joined().prefix(200_000)), t = Date()
        XCTAssertEqual(s.clean(page), page)
        print("shield: 200000 characters in \(Int(-t.timeIntervalSinceNow * 1000)) ms (debug build)")
    }
}
