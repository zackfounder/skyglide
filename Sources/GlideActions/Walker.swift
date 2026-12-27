import ApplicationServices
import Foundation

final class Node {
    let element: AXUIElement, raw: RawElement, name: String?, label: String, web: Bool, visible: Bool
    var children: [Node] = [], rows: Int?
    init(_ e: AXUIElement, _ raw: RawElement, name: String?, label: String, web: Bool, visible: Bool) {
        element = e; self.raw = raw; self.name = name; self.label = label; self.web = web; self.visible = visible
    }
}

/// One line of a snapshot, before it has an id.
struct Entry {
    let element: AXUIElement, axRole: String, name: String, label: String, value: String?, isOn: Bool?, web: Bool, frame: CGRect?
    let row: (element: AXUIElement, label: String)?
    let score: Int, tail: String

    /// Everything after the id. `newest`: of a long text the end counts, as in a terminal.
    var line: String { line(newest: false) }
    func line(newest: Bool) -> String {
        var s = name
        if !label.isEmpty { s += " \"\(label)\"" }
        if let value, !(value.isEmpty && Role.quiet.contains(name)) { s += " = \"\(Clean.value(value, newest: newest))\"" }
        return s + tail
    }
    /// The words of the task found in the name of this control, or of the row it sits in. Plain text and pictures are not controls.
    func fits(_ focus: Set<String>) -> Set<String> {
        focus.isEmpty || Role.quiet.contains(name) ? [] : focus.intersection(AXEyes.words([label, row?.label ?? ""]))
    }
}

/// Reads one tree. Visible parts first, then whatever the time and count budgets still allow.
struct Walker {
    var maxNodes = 1500, budget: TimeInterval = 0.35
    private(set) var sawFilledWebArea = false, sawBlank = false, ranOut = false, sawSecret = false
    private var secureTitles: [AXUIElement] = []
    /// What protected fields hold in clear, only to take it out of the page text. Never leaves the reader.
    private(set) var secretValues: [String] = []

    init(maxNodes: Int = 1500, budget: TimeInterval = 0.35) { self.maxNodes = maxNodes; self.budget = budget }

    private struct Job { let element: AXUIElement, parent: Node?, slot: Int, depth: Int, web: Bool, tabs: Bool, row: Bool, clip: CGRect?; var options = false }

    private typealias Found = (raw: RawElement, name: String?, label: String)

    /// Four requests in flight: most of the time goes to messages crossing over, not to the app's own work.
    private static func read(_ jobs: [Job]) -> [(Job, Found?)] {
        var out = [Found?](repeating: nil, count: jobs.count)
        func one(_ job: Job) -> Found? {
            guard job.depth < 90, let raw = RawElement(job.element), !Role.windowButtons.contains(raw.subrole),
                  raw.role != "AXMenuBar", raw.role != "AXScrollBar", raw.role != "AXColumn" else { return nil }
            if job.options, raw.role == "AXStaticText" { return (raw, "option", raw.optionLabel) }
            let name = Role.name(raw, inTabs: job.tabs)
            return (raw, name, name == nil || name == "row" ? "" : raw.label())
        }
        if jobs.count < 4 { return jobs.map { ($0, one($0)) } }
        out.withUnsafeMutableBufferPointer { b in
            nonisolated(unsafe) let b = b
            let lanes = 4
            DispatchQueue.concurrentPerform(iterations: lanes) { lane in for i in stride(from: lane, to: jobs.count, by: lanes) { b[i] = one(jobs[i]) } }
        }
        return Array(zip(jobs, out))
    }

    /// Level by level, so running out of time loses the deepest details and never a whole side of the window.
    mutating func walk(_ root: AXUIElement) -> Node? {
        let end = Date().addingTimeInterval(budget)
        var top: Node?, count = 0, now = [Job(element: root, parent: nil, slot: 0, depth: 0, web: false, tabs: false, row: false, clip: nil)], later: [Job] = []
        var order: [ObjectIdentifier: [(Int, Node)]] = [:], owners: [Node] = []
        var batch: ArraySlice<(Job, Found?)> = []
        while true {
            if batch.isEmpty {
                if now.isEmpty { now = later; later = [] }
                if now.isEmpty { break }
                if count >= maxNodes || Date() > end { ranOut = true; break }
                let size = min(now.count, 48, maxNodes - count)
                batch = Self.read(Array(now.prefix(size)))[...]
                now.removeFirst(size); count += size
            }
            let (job, found) = batch.removeFirst()
            guard let (raw, name, label) = found else { continue }
            if raw.isSecure(label: label) { sawSecret = true; if let t = raw.titleElement { secureTitles.append(t) }; if let v = AX.text(raw.value), v.count > 2, !v.allSatisfy({ "•●∙*".contains($0) }) { secretValues.append(v) }; continue }   // never kept, not even as a gap

            var visible = true
            if let clip = job.clip, !job.row, let f = raw.frame {
                if f.width > 0 && f.height > 0 { visible = f.intersects(clip) } else { visible = name == nil }
            }
            let node = Node(job.element, raw, name: name, label: label, web: job.web, visible: visible)
            if let p = job.parent {
                if order[ObjectIdentifier(p)] == nil { owners.append(p) }
                order[ObjectIdentifier(p), default: []].append((job.slot, node))
            } else { top = node }

            var kids = raw.children
            if raw.role == "AXTable" || raw.role == "AXOutline" {
                var n: CFIndex = 0
                if AXUIElementGetAttributeValueCount(job.element, kAXRowsAttribute as CFString, &n) == .success { node.rows = n }
                let shown = AX.elements(job.element, kAXVisibleRowsAttribute)
                if !shown.isEmpty { kids = shown + (AX.element(job.element, kAXHeaderAttribute).map { [$0] } ?? []) }
            } else if name == "popup" || name == "menubutton" {
                // A menu exists here only while it is open.
                kids = kids.filter { AX.string($0, kAXRoleAttribute) == "AXMenu" }
            } else if name == "heading", job.web {
                // On most sites the title is a heading around the real link. Keep the link.
            } else if name != nil, name != "row", name != "list", name != "dialog", name != "menuitem" { kids = [] }
            let page = raw.role == "AXWebArea" && !AX.isBrowserUI(job.element)
            if page, !kids.isEmpty { sawFilledWebArea = true }
            // What a web view looks like before it has built its tree.
            if visible, kids.isEmpty, label.isEmpty, raw.role == "AXGroup" || raw.role == "AXWebArea" || raw.role == "AXScrollArea",
               let f = raw.frame, f.width >= 100, f.height >= 100 { sawBlank = true }

            var clip = job.clip
            switch raw.role {
            case "AXWindow", "AXSheet", "AXDialog": clip = raw.frame
            case "AXMenu": clip = nil                                                        // menus hang outside their window
            case "AXScrollArea": if let f = raw.frame { clip = clip.map { $0.intersection(f) } ?? f }
            default: break
            }
            // One that lets something be chosen, not a plain list. Safari says so on the list. Chrome never does, but there the words themselves can be pressed.
            let options = raw.role == "AXList" && job.web && kids.first.map { AX.settable(job.element, kAXSelectedChildrenAttribute) || AX.string($0, kAXRoleAttribute) == "AXStaticText" && AX.actions($0).contains(kAXPressAction) } ?? false
            let jobs = kids.enumerated().map {
                Job(element: $1, parent: node, slot: $0, depth: job.depth + 1, web: job.web || page,
                    tabs: raw.role == "AXTabGroup", row: job.row || name == "row", clip: clip, options: options)
            }
            if visible { now.append(contentsOf: jobs) } else { later.append(contentsOf: jobs) }
        }
        for p in owners { p.children = order[ObjectIdentifier(p)]!.sorted { $0.0 < $1.0 }.map { $0.1 } }
        return top
    }

    /// The words inside a row. Used to name the row and, later, to prove it is still the same row.
    static func rowLabel(_ node: Node) -> String {
        var parts: [String] = []
        func gather(_ n: Node) {
            guard parts.count < 12 else { return }
            if let name = n.name, name != "row" {
                let s = ["text", "field", "textarea", "date"].contains(name) ? Clean.label(AX.text(n.raw.value) ?? "") : ""
                if !s.isEmpty { parts.append(s) } else if !n.label.isEmpty, name != "image", name != "disclosure" { parts.append(n.label) }
            }
            n.children.forEach(gather)
        }
        node.children.forEach(gather)
        let own = Clean.label(node.raw.title.isEmpty ? node.raw.desc : node.raw.title)
        return Clean.label((own.isEmpty ? [] : [own]).appending(parts).joined(separator: " | "))
    }

    private static func pressable(_ n: Node) -> [Node] { n.children.flatMap { $0.name == "link" || $0.name == "button" ? [$0] : pressable($0) } }

    func entries(_ root: Node) -> [Entry] {
        var out: [Entry] = []
        func emit(_ n: Node, name: String, label: String, value: String?, on: Bool?, row: (AXUIElement, String)?, visible: Bool, extra: String = "") {
            var score: Int
            if Role.containers.contains(name) { score = 40 } else if name == "image" { score = 10 }
            else if name == "heading" { score = 35 } else if Role.quiet.contains(name) || name == "option" { score = 30 } else { score = 50 }
            if !visible { score -= 40 }
            if n.raw.focused { score += 100 }
            var tail = extra
            if !n.raw.enabled { tail += " disabled" }
            if n.raw.focused { tail += " focused" }
            if !visible { tail += " offscreen" }
            out.append(Entry(element: n.element, axRole: n.raw.role, name: name, label: label, value: value, isOn: on, web: n.web, frame: n.raw.frame,
                             row: row.map { (element: $0.0, label: $0.1) }, score: score, tail: tail))
        }
        func go(_ n: Node, _ row: (AXUIElement, String)?, _ parentVisible: Bool) {
            let visible = n.visible && parentVisible
            var row = row
            // Of a web heading only the links and buttons inside count, its words are already its name.
            let inside = n.name == "heading" && n.web ? Walker.pressable(n) : nil
            defer { (inside ?? n.children).forEach { go($0, row, visible) } }
            if let inside, inside.contains(where: { $0.name == "link" && !$0.label.isEmpty }) { return }
            guard let name = n.name, !secureTitles.contains(where: { CFEqual($0, n.element) }) else { return }
            let r = n.raw, text = AX.text(r.value)
            switch name {
            case "row":
                let label = Walker.rowLabel(n)
                row = (n.element, label)
                if !label.isEmpty { emit(n, name: name, label: label, value: nil, on: r.selected, row: nil, visible: visible, extra: r.selected ? " selected" : "") }
            case "table", "outline", "list":
                if name == "list", n.label.isEmpty { return }
                emit(n, name: name, label: n.label, value: nil, on: nil, row: nil, visible: visible, extra: n.rows.map { " \($0) rows" } ?? "")
            case "checkbox", "switch", "radio", "tab", "disclosure":
                let v = (r.value as? NSNumber)?.intValue ?? Int(text ?? "")
                let on: Bool? = v == 2 ? nil : (v.map { $0 != 0 } ?? r.selected)
                let word = name == "tab" ? (on == true ? " selected" : "") : name == "disclosure" ? (on == true ? " open" : " closed") : on.map { $0 ? " on" : " off" } ?? " mixed"
                emit(n, name: name, label: n.label, value: nil, on: on, row: row, visible: visible, extra: word)
            case "text", "field", "textarea", "date":
                if name == "text", (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, n.label.isEmpty { return }
                // A row already carries its own words. Keep only what can be edited in it.
                if row != nil, name == "text" || !(r.focused || AX.settable(n.element, kAXValueAttribute)) { return }
                // A date field answers with today while it is empty. Its parts say what is really in it, and in which order the page writes a date.
                if name == "date", n.web, let f = DateField(n.element) { emit(n, name: name, label: n.label, value: f.text, on: nil, row: row, visible: visible, extra: " order \(f.order.replacingOccurrences(of: "am or pm", with: "am/pm"))"); return }
                // A native one answers with a moment instead of words. On a page that moment is today while the field is empty, so it is not shown there.
                let own = name == "date" && !n.web ? (r.value as? Date).map { DateKeys.plain($0, holds: (AX.value(n.element, "AXDateTimeComponents") as? NSNumber)?.intValue ?? 0) } : nil
                emit(n, name: name, label: n.label, value: text ?? own ?? "", on: nil, row: row, visible: visible)
            case "slider", "stepper", "progress", "popup", "color":
                emit(n, name: name, label: n.label, value: text ?? (name == "slider" ? "" : nil), on: nil, row: row, visible: visible)
            case "option":
                if n.label.isEmpty { return }
                emit(n, name: name, label: n.label, value: nil, on: nil, row: row, visible: visible, extra: r.selected ? " selected" : "")
            case "button", "image", "menuitem", "menubutton", "link", "heading":
                if n.label.isEmpty { return }
                emit(n, name: name, label: n.label, value: nil, on: nil, row: row, visible: visible)
            default:
                emit(n, name: name, label: n.label, value: nil, on: nil, row: row, visible: visible)
            }
        }
        go(root, nil, true)
        return out
    }
}

private extension Array { func appending(_ o: [Element]) -> [Element] { self + o } }
