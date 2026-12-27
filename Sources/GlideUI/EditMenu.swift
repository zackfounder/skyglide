import AppKit
import GlideKit

/// An app without a Dock icon shows no menu bar, but AppKit still sends Command C, V, X, A, Z and W through its menus. Without them nothing can be pasted.
@MainActor public enum EditMenu {
    public static func install(_ l: Language) { NSApplication.shared.mainMenu = make(l) }
    static func make(_ l: Language) -> NSMenu {
        let all = NSMenu(), edit = NSMenu(title: Copy.edit(l)), window = NSMenu(title: "Skyglide")
        func add(_ m: NSMenu, _ c: Copy, _ s: String, _ key: String, _ more: NSEvent.ModifierFlags = []) { let i = m.addItem(withTitle: c(l), action: NSSelectorFromString(s), keyEquivalent: key); i.keyEquivalentModifierMask = more.union(.command) }
        add(edit, .editUndo, "undo:", "z"); add(edit, .editRedo, "redo:", "z", .shift); edit.addItem(.separator())
        add(edit, .editCut, "cut:", "x"); add(edit, .editCopy, "copy:", "c"); add(edit, .editPaste, "paste:", "v"); add(edit, .editAll, "selectAll:", "a")
        add(window, .close, "performClose:", "w")
        for m in [NSMenu(title: "Skyglide"), edit, window] { let i = NSMenuItem(); i.submenu = m; all.addItem(i) }      // the first is always the menu of the app itself
        return all
    }
}
