import CoreGraphics
import Foundation

/// How much of a window the accessibility tree explains. Made from what was read already, so it costs no message to the app.
struct Survey: Sendable, Equatable {
    var window: CGRect
    /// The web page inside the window. Nil when there is none, and then the whole window counts.
    var area: CGRect?
    /// Visible elements with a name or a value, up to five. Of a window with a page only what is inside the page.
    var useful = 0
    /// The largest part that is one single thing without a name, such as a canvas, as a share of the page or window.
    var hole = 0.0
    /// A text, table or list that fills a good part of the window: an ordinary app, even with little in it.
    var explained = false
    var holdsSecret = false, cutShort = false, loading = false
    /// Visible shapes, icons and other single things without a name.
    var unnamed = 0

    static let enough = 5
    /// True when the window shows something that the tree does not tell. A reading that ran out of time proves nothing.
    var isPoor: Bool {
        let a = area ?? window
        guard window.width > 300, window.height > 200, a.width > 300, a.height > 200, !cutShort, !loading else { return false }
        return hole >= 0.6 || (useful < Self.enough && !explained)
    }

    private static let blank: Set = ["AXImage", "AXCanvas", "AXGroup", "AXUnknown", "AXWebArea", "AXLayoutArea"]
    static func share(_ f: CGRect, of a: CGRect) -> Double {
        let i = f.intersection(a); return i.isNull || a.isEmpty ? 0 : Double(i.width * i.height / (a.width * a.height))
    }

    init(window: CGRect, area: CGRect? = nil, useful: Int = 0, hole: Double = 0, explained: Bool = false, holdsSecret: Bool = false, cutShort: Bool = false, loading: Bool = false) {
        self.window = window; self.area = area; self.useful = useful; self.hole = hole; self.explained = explained
        self.holdsSecret = holdsSecret; self.cutShort = cutShort; self.loading = loading
    }
    init(_ root: Node, _ entries: [Entry], area: CGRect?, holdsSecret: Bool, cutShort: Bool, loading: Bool) {
        self.init(window: root.raw.frame ?? .zero, area: area, holdsSecret: holdsSecret, cutShort: cutShort, loading: loading)
        let all = area ?? window
        for e in entries where useful < Self.enough {
            guard area == nil || e.web, e.name != "image", e.name != "progress", !e.label.isEmpty || !(e.value ?? "").isEmpty, !e.tail.hasSuffix(" offscreen") else { continue }
            useful += 1
        }
        // Only a window that may be poor is asked for this, or one with a page, where a canvas can sit between ordinary links.
        if useful < Self.enough { explained = entries.contains { e in ["textarea", "table", "outline", "list"].contains(e.name) || e.name == "text" && !(e.value ?? "").isEmpty ? (area == nil || e.web) && Self.share(e.frame ?? .zero, of: all) >= 0.25 : false } }
        var line = [root]
        while let n = line.popLast() {
            if !n.children.isEmpty { line += n.children; continue }
            guard n.visible, Self.blank.contains(n.raw.role), n !== root, let f = n.raw.frame, area == nil || n.web || n.raw.role == "AXWebArea", f.width * f.height >= 0.6 * all.width * all.height,
                  [n.label, n.raw.title, n.raw.desc].allSatisfy({ $0.isEmpty }) else { continue }
            hole = max(hole, Self.share(f, of: all))
        }
        line = [root]
        while let n = line.popLast() {
            if !n.children.isEmpty { line += n.children; continue }
            guard n.visible, Self.blank.contains(n.raw.role), n.raw.role != "AXWebArea", n !== root, let f = n.raw.frame, f.width >= 8, f.height >= 8, area == nil || n.web, [n.label, n.raw.title, n.raw.desc].allSatisfy({ $0.isEmpty }) else { continue }
            unnamed += 1
        }
    }
}
