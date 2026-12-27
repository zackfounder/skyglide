import AppKit
import ApplicationServices
import GlideKit

/// Finds the item of a browser's own menu that opens its history, downloads, bookmarks, extensions or settings. No address is typed and no link is followed.
enum OwnPages {
    enum Family { case chromium, safari, firefox
        init(_ bundle: String) { let b = bundle.lowercased(); self = b.hasPrefix("com.apple.safari") ? .safari : b.hasPrefix("org.mozilla") ? .firefox : .chromium }
    }
    struct Item { let title: String, key: String, modifiers: Int }
    /// As macOS says them: Command alone is 0, Shift adds 1, Option 2, Control 4, and 8 is no Command at all.
    private static let shift = 1, option = 2

    /// The keys each browser documents for these pages. They are the same in every language, so they find the item when its title is not known.
    private static func keys(_ p: BrowserPage, _ f: Family) -> [(String, Int)] {
        switch (f, p) {
        case (.safari, .extensions): return keys(.settings, f)       // Safari keeps them in a tab of its settings
        case (_, .settings): return [(",", 0)]
        case (.chromium, .history), (.safari, .history): return [("y", 0)]
        case (.chromium, .downloads): return [("j", shift), ("l", option)]
        case (.safari, .downloads): return [("l", option)]
        case (.chromium, .bookmarks), (.safari, .bookmarks): return [("b", option)]
        case (.firefox, .history): return [("h", shift)]
        case (.firefox, .downloads): return [("j", 0)]
        case (.firefox, .bookmarks): return [("o", shift)]
        case (.firefox, .extensions): return [("a", shift)]
        case (.chromium, .extensions): return []
        }
    }
    private static let titles: [BrowserPage: [String]] = [
        .history: ["show full history", "show all history", "manage history", "view history", "afficher l historique complet", "afficher tout l historique", "gerer l historique", "tout afficher l historique"],
        .downloads: ["downloads", "show downloads", "view downloads", "telechargements", "afficher les telechargements"],
        .bookmarks: ["bookmark manager", "show bookmarks", "manage bookmarks", "edit bookmarks", "favorites", "manage favorites", "gestionnaire de favoris", "gerer les favoris", "afficher les signets", "modifier les signets", "gerer les marque pages"],
        .extensions: ["extensions", "manage extensions", "add ons and themes", "extensions and themes", "gerer les extensions", "extensions et themes", "modules complementaires et themes"],
        .settings: ["settings", "preferences", "reglages", "parametres"],
    ]
    static func plain(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") }
    /// The history menu also lists pages that were visited, whose titles their sites wrote, so a title counts only outside of that list: it needs the right keys, or stands among the other menus.
    static func pick(_ menus: [[Item]], _ p: BrowserPage, _ f: Family) -> (menu: Int, item: Int)? {
        for (key, mods) in keys(p, f) { for (m, items) in menus.enumerated() { if let i = items.firstIndex(where: { $0.key.lowercased() == key && $0.modifiers == mods && harmless($0.title) }) { return (m, i) } } }
        guard f != .safari || p != .extensions else { return nil }
        for (m, items) in menus.enumerated() { if let i = items.firstIndex(where: { titles[p]!.contains(plain($0.title)) }) { return (m, i) } }
        return nil
    }
    /// Keys can be given to something else. Nothing that clears, removes or hides is ever chosen.
    private static func harmless(_ title: String) -> Bool { Set(plain(title).split(separator: " ").map(String.init)).isDisjoint(with: ["clear", "delete", "remove", "hide", "quit", "close", "effacer", "supprimer", "masquer", "quitter", "fermer", "vider", "add", "ajouter", "reset"]) }

    /// The menu item in a running browser, and what its menus hold is not kept.
    static func find(_ pid: pid_t, _ bundle: String, _ p: BrowserPage) -> AXUIElement? {
        guard let bar = AX.element(AX.app(pid), kAXMenuBarAttribute) else { return nil }
        let tops = AX.elements(bar, kAXChildrenAttribute).map { t in AX.elements(t, kAXChildrenAttribute).first.map { AX.elements($0, kAXChildrenAttribute) } ?? [] }
        let read = tops.map { $0.map { e in Item(title: AX.string(e, kAXTitleAttribute) ?? "", key: AX.string(e, kAXMenuItemCmdCharAttribute) ?? "", modifiers: (AX.value(e, kAXMenuItemCmdModifiersAttribute) as? NSNumber)?.intValue ?? 0) } }
        return pick(read, p, Family(bundle)).map { tops[$0.menu][$0.item] }
    }
}
