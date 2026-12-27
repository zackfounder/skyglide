import Foundation
import GlideKit

/// Small habits that keep a long task right. Each came from a run that went wrong on the simulated Mac.
enum Steadier {
    private static let menus: Set<String> = ["popup", "menubutton", "AXPopUpButton", "AXMenuButton"]
    /// The step before opened a pop up menu. Its choices are on no screen the model has seen, and a press on anything else closes it with the old choice still set. Keys go to the open menu.
    static func menuIsOpen(after last: Routine.Step?, next: Action?) -> Bool {
        guard case .press? = last?.action, let r = last?.target?.role, menus.contains(r) else { return false }
        if case .key? = next { return false }
        return next?.needsScreen ?? true
    }

    /// A window that has only its title yet. The apps of the Mac show that for a moment when they open.
    static func isBare(_ s: Snapshot) -> Bool { s.page.isEmpty && s.elements.allSatisfy { ["progress", "AXProgressIndicator"].contains($0.role) } }
    /// Milliseconds such a window is given. A window that never has anything, such as a game, costs no more than this, and only at the first look.
    static let bareFor = 1000.0

    private static let throwing = try! NSRegularExpression(pattern: "\\b(trash\\w*|bin|delet\\w*|remov\\w*|throw\\w*|clean\\w*|clear\\w*|discard\\w*|eras\\w*|wip(e|ed|ing)|undo|rid of|corbeille|poubelle|supprim\\w*|effac\\w*|enl[eè]v\\w*|jet(te|er|ez|tes)|vide[rzs]?|nettoy\\w*|nettoi\\w*|retir\\w*|d[ée]barrass\\w*|annul\\w*|vire[rz]?)\\b", options: .caseInsensitive)
    /// A folder that this very task made, though nobody asked for anything to be thrown away. Deleting always needs the user, and a slip of our own is no reason to disturb them or to end the task.
    static func isOwnSlip(_ a: Action, did: [Action], asked: String) -> Bool {
        guard case .trash(let p) = a, throwing.firstMatch(in: asked, range: NSRange(asked.startIndex..., in: asked)) == nil else { return false }
        func plain(_ s: String) -> String { let t = (s as NSString).expandingTildeInPath; return (t.count > 1 && t.hasSuffix("/") ? String(t.dropLast()) : t).lowercased() }
        return did.contains { if case .newFolder(let q) = $0 { return plain(p) == plain(q) }; return false }
    }
    static let leaveIt = "You made that folder yourself in this task and nobody asked for it. Deleting needs the user, so leave it where it is, finish the request and name the extra folder in done."

    /// Said in the check when nothing was seen to happen after the last press: it may have missed what it was meant for, and then nothing is done.
    static func noAnswer(_ last: (action: Action, line: String)?) -> String {
        guard let last, last.line.hasSuffix("no change seen yet") else { return "" }
        switch last.action {
        case .press, .point: return "\nThe window looked the same after the last step, so it may have missed. Say done only if the screens above show its result. If they do not, look at the place again with see| and press what the request means, but never repeat something that sends, posts or pays."
        default: return ""
        }
    }

    /// Said in the check when a press or a menu choice was done twice: the first try may have left something behind.
    static func looseEnds(_ did: [(action: Action, line: String)]) -> String {
        var seen: Set<String> = []
        for d in did { switch d.action { case .press, .menu: if !seen.insert(d.line).inserted { return "\nSome of these steps were done twice. If the first try left something nobody asked for, such as a second file, put it right when that needs no deleting, or else name it in done." }; default: continue } }
        return ""
    }
}
