import AppKit
import ApplicationServices

extension AXEyes {
    /// Whether some text is selected in the app in front, so that "translate this" is about that. Only whether, never what.
    /// A blocked app is not asked, and counts as a yes: then "this" is more likely there than in an earlier task.
    public func hasSelection() -> Bool {
        guard let a = NSWorkspace.shared.frontmostApplication, let id = a.bundleIdentifier else { return false }
        guard !isBlocked(id) else { return true }
        let app = AX.app(a.processIdentifier); AXUIElementSetMessagingTimeout(app, 0.1)
        guard let e = AX.element(app, kAXFocusedUIElementAttribute) else { return false }
        AXUIElementSetMessagingTimeout(e, 0.1); defer { AXUIElementSetMessagingTimeout(e, 0) }
        if let v = AX.value(e, kAXSelectedTextRangeAttribute), CFGetTypeID(v) == AXValueGetTypeID() { var r = CFRange(); if AXValueGetValue(v as! AXValue, .cfRange, &r), r.length > 0 { return true } }
        return AX.string(e, kAXSelectedTextAttribute)?.isEmpty == false      // web pages tell it only this way
    }
}
