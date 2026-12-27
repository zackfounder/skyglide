import Foundation

/// One invented web page. `about` holds more words a search finds it by. `long` pages show four lines at a time and scroll, as a long article does.
struct Site {
    let address: String, title: String, about: String, lines: [String]
    var links: [(String, String)] = [], long = false
    var host: String { String(address.split(separator: "/")[0]) }
}

/// The wide Mac with a web of its own for each task: a search that finds pages by their words, best match first, with the start of each page, as a real one does.
/// Outdated and wrong pages are found like any other. Nothing marks them but what they say.
enum DeepDesk {
    static func mac(_ sites: [Site], make: [WideDesk.Made] = [], files: [String: String] = [:], with words: [String: String] = [:]) -> SimMac {
        WideDesk.mac("Finder", words, make: make, files: files, apps: WideDesk.apps.map { $0.isBrowser ? browser($0, sites) : $0 })
    }
    private static let common: Set<String> = ["the", "and", "for", "what", "how", "many", "much", "site", "www", "com", "http", "https", "example", "les", "des", "une", "pour", "dans", "est", "quel", "quelle", "combien", "avec", "sur", "with", "from", "does", "2026", "2027"]
    static func stems(_ s: String) -> Set<String> { Set(SimMac.fold(s).split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 1 && !common.contains($0) }.map { String($0.prefix(6)) }) }
    static func hits(_ q: String, _ sites: [Site]) -> [Int] {
        let w = stems(q), score = sites.map { s in w.intersection(stems(s.title + " " + s.address + " " + s.about)).count }
        return sites.indices.filter { score[$0] > 0 }.sorted { (-score[$0], $0) < (-score[$1], $1) }.prefix(8).map { $0 }
    }
    private static func browser(_ a: SimApp, _ sites: [Site]) -> SimApp {
        var a = a
        for (i, s) in sites.enumerated() {
            let links = s.links.enumerated().compactMap { n, l in sites.firstIndex { $0.address == l.1 }.map { Item.link("link\(n)", l.0, Deed(.go("deep\($0)"))) } }
            let body = s.long ? [] : s.lines.enumerated().map { Item.text("t\($0.offset)", $0.element) }
            a.pages["deep\(i)"] = Page(title: s.title, address: s.address, items: [.heading("h", s.title)] + body + links, article: s.long ? s.lines : [])
        }
        a.pages["found"] = Page(title: "{ui.q}, search", address: "www.google.com/search", items: [.heading("h", "Results for {ui.q}")], more: { v in
            let found = hits(v["ui.q"] ?? "", sites)
            return found.isEmpty ? [.text("none", "No results match these words. Try other or fewer words.")] : found.flatMap { i in [Item.link("to \(i)", "\(sites[i].title), \(sites[i].address)", Deed(.go("deep\(i)"))), .text("start \(i)", String(sites[i].lines.joined(separator: " ").prefix(110)) + "…")] }
        })
        // A page before its site, and the site before the search only when the address is not a search for it.
        let mine = sites.enumerated().sorted { $0.element.address.count > $1.element.address.count }, special = mine.filter { $0.element.address.contains("google.") }, hosts = Set(sites.map(\.host))
        a.routes = special.map { Route(holds: $0.element.address.replacingOccurrences(of: "www.", with: ""), page: "deep\($0.offset)") } + ["/search", "google.", "duckduckgo.", "bing."].map { Route(holds: $0, page: "found", query: "ui.q") }
            + mine.map { Route(holds: $0.element.address, page: "deep\($0.offset)") } + hosts.sorted().map { h in Route(holds: h, page: "deep\(sites.firstIndex { $0.host == h }!)") } + a.routes
        return a
    }
}

/// Numbers as people and pages write them.
enum Figures {
    private static let rx = try! NSRegularExpression(pattern: "(?<![\\d.,])\\d{1,3}(?:[ \u{00A0}\u{202F}.,’']\\d{3})+(?:[.,]\\d{1,2})?(?!\\d)|\\d+(?:[.,]\\d+)?")
    /// "2,950" may be 2950 or 2.95: both are given, and either counts.
    static func read(_ s: String) -> [[Double]] {
        rx.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { m -> [Double]? in
            let t = String(s[Range(m.range, in: s)!]); var out: [Double] = []
            if t.range(of: "^\\d{1,3}([ \u{00A0}\u{202F}.,’']\\d{3})+([.,]\\d{1,2})?$", options: .regularExpression) != nil {
                var w = t, tail = ""; if let r = t.range(of: "[.,]\\d{1,2}$", options: .regularExpression) { tail = "." + t[r].dropFirst(); w = String(t[..<r.lowerBound]) }
                if let v = Double(w.filter(\.isNumber) + tail) { out.append(v) }
            }
            if let v = Double(t.replacingOccurrences(of: ",", with: ".")) { out.append(v) }
            // "under 18 265 €" are two numbers and not one.
            if t.contains(where: \.isWhitespace) { out += t.split(whereSeparator: \.isWhitespace).compactMap { Double($0.replacingOccurrences(of: ",", with: ".")) } }
            return out.isEmpty ? nil : out
        }
    }
    static func has(_ s: String, _ v: Double) -> Bool { read(s).contains { $0.contains { abs($0 - v) < 0.006 } } }
    /// Numbers of an answer that no page, file or request holds and that are not the sum or difference of two of them, a small multiple or a rounding of one, or among `allowed`.
    static func invented(_ answer: String, from sources: String, allowed: [Double]) -> [String] {
        // Clock times and dates are checked by the tasks themselves. Numbers up to 12 count things.
        let known = Array(Set(read(sources).flatMap { $0 } + allowed)).filter { $0 < 1e9 }.sorted(), all = Set(known.map { ($0 * 100).rounded() })
        func near(_ v: Double, _ x: Double) -> Bool { let places = abs(v - v.rounded()) < 0.001 ? 0.5001 : abs(v * 10 - (v * 10).rounded()) < 0.001 ? 0.0501 : 0.00501; return abs(v - x) <= places }
        func follows(_ v: Double) -> Bool {
            if v <= 12 || all.contains((v * 100).rounded()) || known.contains(where: { near(v, $0) }) { return true }
            for a in known where abs(v - a / 2) < 0.006 { return true }      // "half of 37"
            for a in known { for b in known where abs(v - (a + b)) < 0.006 || abs(v - (a - b)) < 0.006 { return true }; if (2...12).contains(where: { abs(v - a * Double($0)) < 0.006 }) { return true } }
            return false
        }
        return read(answer).filter { !$0.contains(where: follows) }.map { "\($0[0])" }
    }
}
