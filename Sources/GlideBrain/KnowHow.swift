import Foundation
import GlideKit

/// A few lines about one app or site, from its maker's own documentation: the shortest reliable way, and what a click there does not show.
/// The model gets them only while that app is in front, or, for a site, when the user names it. They are fixed words of Skyglide's own: nothing on the screen can change or add one,
/// and no safety rule reads them. The lines live in KnowHowApps.swift.
struct KnowHow: Sendable {
    let id: String
    /// Bundle identifiers of a Mac app, whole or as the start of a family that ends with a dot.
    var bundles: [String] = []
    /// Hosts, with the start of a path where one host serves several products.
    var sites: [String] = []
    /// Names people say for a site, as a pattern. Only sites have a use for it: an app that is named is opened first, and then it is in front.
    var said: NSRegularExpression?
    /// The address that starts the work, for the first step. Sent when the site is only named, too.
    var start = ""
    /// A menu is written {menu|File|Export}{menu|Fichier|Exporter}: the first is the English one, the second the French one, and only one is sent.
    var lines: [String] = []
    /// Where every fact was read.
    let sources: [String]

    init(_ id: String, app: [String] = [], site: [String] = [], said: String? = nil, start: String = "", _ lines: [String], from sources: [String]) {
        self.id = id; bundles = app; sites = site; self.start = start; self.lines = lines; self.sources = sources
        self.said = said.map { try! NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}.])(?:\($0))(?![\\p{L}\\p{N}])", options: .caseInsensitive) }
    }

    /// Never more than this in one turn, about 300 tokens.
    static let limit = 1_100

    // MARK: Which one fits
    static func inFront(_ app: AppRef, address: String) -> KnowHow? {
        let b = app.bundleID.lowercased()
        // Host and path only, as the eyes give it. The site wins over its browser. "docs.google.com.example.com" is another host.
        let a = address.lowercased().replacingOccurrences(of: "^https?://", with: "", options: .regularExpression)
        if !a.isEmpty, let site = all.first(where: { k in k.sites.contains { covers($0, a) } }) { return site }
        return all.first { k in k.bundles.contains { let w = $0.lowercased(); return w.hasSuffix(".") ? b.hasPrefix(w) : b == w } }
    }
    private static func covers(_ site: String, _ address: String) -> Bool {
        // The front page comes without its last slash.
        let site = site.hasSuffix("/") ? String(site.dropLast()) : site
        return address.hasPrefix(site) && (address.dropFirst(site.count).first.map { "/?#".contains($0) } ?? true)
    }
    /// Without one of these words no name can be meant, so most requests cost one glance.
    private static let hints: Set<String> = ["google", "gmail", "git", "github", "notes", "reminders", "rappels", "calendar", "calendrier", "pages", "numbers", "keynote", "excel", "word", "power", "powerpoint"]
    static func named(in request: String) -> [KnowHow] {
        guard request.lowercased().split(whereSeparator: { !$0.isLetter }).contains(where: { hints.contains(String($0)) }) else { return [] }
        // What stands between quotes is text to type or to look for.
        let t = request.replacingOccurrences(of: "[\"\u{201C}«][^\"\u{201D}»]*[\"\u{201D}»]", with: " ", options: .regularExpression), r = NSRange(t.startIndex..., in: t)
        return all.filter { !$0.start.isEmpty && $0.said?.firstMatch(in: t, range: r) != nil }
    }

    // MARK: What the model gets
    /// The menus of an app follow the language of the Mac, not the one of the request.
    static let menus: Language = (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("fr") ? .fr : .en
    private static let pair = try! NSRegularExpression(pattern: "\\{([^{}]*)\\}\\{([^{}]*)\\}")
    static func text(_ s: String, _ l: Language) -> String { pair.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: l == .fr ? "$2" : "$1") }

    /// Empty when nothing is known, so an unknown app costs nothing. `request` holds only the user's own words.
    static func note(for s: Snapshot?, request: String, menus: Language = menus) -> String {
        let front = s.flatMap { inFront($0.app, address: $0.address) }, others = named(in: request).filter { $0.id != front?.id }
        var out = "", said: [String] = []
        if let f = front { said = f.lines.map { text($0, menus) }; if !f.start.isEmpty { said.insert(f.start, at: 0) } }
        for o in others.prefix(2) { said.append(o.start) }
        for l in said where out.count + l.count + 3 < limit { out += "- " + l + "\n" }
        return out.isEmpty ? "" : "\nKnow-how, from the makers' own guides. It adds no step to the request and allows nothing by itself:\n" + out
    }
}
