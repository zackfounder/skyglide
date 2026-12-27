import AppKit
import ApplicationServices
import GlideKit

/// Thin helpers over the public Accessibility API. Everything here blocks on the target app: call it off the main thread.
enum AX {
    /// The header says a timeout on one element covers only that element, so set the process-wide one, once.
    static let setup: Void = { _ = AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1.0) }()

    static func app(_ pid: pid_t) -> AXUIElement { _ = setup; return AXUIElementCreateApplication(pid) }

    static func value(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }
    static func string(_ e: AXUIElement, _ name: String) -> String? { text(value(e, name)) }
    static func url(_ e: AXUIElement) -> String? { (value(e, "AXURL") as? NSURL)?.absoluteString }
    static func bool(_ e: AXUIElement, _ name: String) -> Bool? { (value(e, name) as? NSNumber)?.boolValue }
    static func element(_ e: AXUIElement, _ name: String) -> AXUIElement? { asElement(value(e, name)) }
    static func elements(_ e: AXUIElement, _ name: String) -> [AXUIElement] { (value(e, name) as? [AXUIElement]) ?? [] }
    static func set(_ e: AXUIElement, _ name: String, _ v: CFTypeRef) -> AXError { AXUIElementSetAttributeValue(e, name as CFString, v) }
    static func settable(_ e: AXUIElement, _ name: String) -> Bool {
        var b = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(e, name as CFString, &b) == .success && b.boolValue
    }
    static func actions(_ e: AXUIElement) -> [String] {
        var a: CFArray?
        return AXUIElementCopyActionNames(e, &a) == .success ? (a as? [String]) ?? [] : []
    }
    static func asElement(_ v: AnyObject?) -> AXUIElement? {
        guard let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
    static func text(_ v: AnyObject?) -> String? {
        if let s = v as? String { return s }
        if let a = v as? NSAttributedString { return a.string }
        if let n = v as? NSNumber { return n.stringValue }
        return nil
    }
    static func frame(position: AnyObject?, size: AnyObject?) -> CGRect? {
        guard let position, let size, CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &p), AXValueGetValue(size as! AXValue, .cgSize, &s) else { return nil }
        return CGRect(origin: p, size: s)
    }
    static func frame(_ e: AXUIElement) -> CGRect? {
        frame(position: value(e, kAXPositionAttribute), size: value(e, kAXSizeAttribute))
    }

    /// One window: the focused one, else the main one, else the first listed.
    /// AXWindows omits windows on other Spaces, but the focused and main windows stay reachable.
    /// Every word of a web page in two messages. Works in Chrome and Safari, password fields come as dots.
    static func wholeText(_ area: AXUIElement, limit: Int = 200_000) -> String {
        guard let a = value(area, "AXStartTextMarker"), let b = value(area, "AXEndTextMarker") else { return "" }
        var range: CFTypeRef?, text: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(area, "AXTextMarkerRangeForUnorderedTextMarkers" as CFString, [a, b] as CFArray, &range) == .success, let range,
              AXUIElementCopyParameterizedAttributeValue(area, "AXStringForTextMarkerRange" as CFString, range, &text) == .success, let s = text as? String else { return "" }
        return String(s.prefix(limit)).replacingOccurrences(of: "\u{FFFC}", with: " ")
    }
    /// Some browsers, such as Strawberry, draw their own tabs and address bar as web pages. Those are not the page the user is on.
    static func isBrowserUI(_ area: AXUIElement) -> Bool {
        guard let u = value(area, "AXURL") as? NSURL, u.scheme?.lowercased() == "strawberry" else { return false }
        let p = u.path ?? ""; return p.hasPrefix("/shell") || p.hasPrefix("/ui/")
    }
    /// Whether a web page has finished loading, said by the browser itself. Nil when it does not say.
    static func isLoaded(_ area: AXUIElement) -> Bool? { bool(area, "AXLoaded") }
    /// True when the app does not answer at all. Two tries, so a short pause is not mistaken for a freeze.
    static func isFrozen(_ pid: pid_t) -> Bool {
        // An app that is still starting does not answer either.
        if let r = NSRunningApplication(processIdentifier: pid), !r.isFinishedLaunching || (r.launchDate.map { -$0.timeIntervalSinceNow < 20 } ?? false) { return false }
        let app = AX.app(pid)
        for _ in 0..<2 {
            var v: CFTypeRef?
            if AXUIElementCopyAttributeValue(app, kAXRoleAttribute as CFString, &v) != .cannotComplete { return false }
        }
        return true
    }
    static func window(of app: AXUIElement) -> AXUIElement? {
        element(app, kAXFocusedWindowAttribute) ?? element(app, kAXMainWindowAttribute) ?? elements(app, kAXWindowsAttribute).first
    }
}

/// Everything we need about one element, fetched in one message, two for text fields.
struct RawElement {
    static let names = [
        kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXChildrenAttribute,
        kAXEnabledAttribute, kAXFocusedAttribute, kAXSelectedAttribute, kAXPositionAttribute, kAXSizeAttribute,
    ] as CFArray
    private static let extra = [kAXPlaceholderValueAttribute, kAXTitleUIElementAttribute] as CFArray      // slow to answer, so asked for only where useful

    let element: AXUIElement, role: String, subrole: String, title: String, desc: String, value: AnyObject?, children: [AXUIElement]
    let enabled: Bool, focused: Bool, selected: Bool, frame: CGRect?, placeholder: String, titleElement: AXUIElement?

    init?(_ e: AXUIElement) {
        var out: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(e, Self.names, AXCopyMultipleAttributeOptions(), &out) == .success,
              let v = out as? [AnyObject], v.count == 11, let r = v[0] as? String else { return nil }
        // An attribute that failed comes back as an AXValue holding an error, so every cast below is a check.
        element = e; role = r; subrole = v[1] as? String ?? ""
        title = v[2] as? String ?? ""; desc = v[3] as? String ?? ""
        value = CFGetTypeID(v[4]) == AXValueGetTypeID() ? nil : v[4]
        children = v[5] as? [AXUIElement] ?? []
        enabled = (v[6] as? NSNumber)?.boolValue ?? true
        focused = (v[7] as? NSNumber)?.boolValue ?? false
        selected = (v[8] as? NSNumber)?.boolValue ?? false
        frame = AX.frame(position: v[9], size: v[10])
        var more: CFArray?
        if Role.textInputs.contains(r), AXUIElementCopyMultipleAttributeValues(e, Self.extra, AXCopyMultipleAttributeOptions(), &more) == .success, let m = more as? [AnyObject], m.count == 2 {
            placeholder = m[0] as? String ?? ""; titleElement = AX.asElement(m[1])
        } else { placeholder = ""; titleElement = nil }
    }

    var isTextInput: Bool { Role.textInputs.contains(role) }
    /// A choice in a list on a page: the browser gives it as plain words, sometimes in its value only.
    var optionLabel: String { let l = label(); return l.isEmpty ? Clean.label(AX.text(value) ?? "") : l }

    /// The element's own name, always computed the same way so it can be compared again just before acting.
    func label() -> String {
        for s in [title, desc] where !Clean.label(s).isEmpty { return Clean.label(s) }
        if role == "AXStaticText" { return "" }
        if let t = titleElement ?? (Role.titledNearby.contains(role) ? AX.element(element, kAXTitleUIElementAttribute) : nil), let s = AX.string(t, kAXValueAttribute) ?? AX.string(t, kAXTitleAttribute), !Clean.label(s).isEmpty { return Clean.label(s) }
        if !Clean.label(placeholder).isEmpty { return Clean.label(placeholder) }
        if Role.namedByChildren.contains(role) {
            var parts: [String] = [], budget = 16
            func gather(_ es: [AXUIElement], _ depth: Int) {
                for e in es where budget > 0 {
                    budget -= 1
                    guard let r = RawElement(e) else { continue }
                    if r.isSecure(label: "") { continue }
                    let s = Clean.label(r.role == "AXStaticText" ? AX.text(r.value) ?? r.title : (r.desc.isEmpty ? r.title : r.desc))
                    if !s.isEmpty { parts.append(s) } else if depth < 4 { gather(r.children, depth + 1) }
                }
            }
            gather(children, 0)
            if !parts.isEmpty { return Clean.label(parts.joined(separator: " ")) }
        }
        return Clean.label(AX.string(element, kAXHelpAttribute) ?? "")
    }

    /// Password fields, plus fields a page has switched to plain text but still calls a password.
    func isSecure(label: String) -> Bool {
        if role == "AXSecureTextField" || subrole == (kAXSecureTextFieldSubrole as String) { return true }
        guard ["AXTextField", "AXComboBox", "AXIncrementor"].contains(role) else { return false }      // Chrome calls a number field a stepper, and a CVC is often one
        return [label, placeholder, title, desc].contains { Clean.namesASecret($0) }
    }
}

enum Clean {
    private static let secret = try! NSRegularExpression(
        pattern: "\\b(pass\\s?word|passcode|passphrase|mot de passe|mdp|code secret|pin code|code pin|cvv|cvc)\\b|^\\W*pin\\W*$", options: .caseInsensitive)
    static func namesASecret(_ s: String) -> Bool { !s.isEmpty && secret.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }

    /// Screen text must stay on its own line, or a page could forge an element line.
    static func line(_ s: String) -> String {
        var out = ""
        for u in s.unicodeScalars {
            switch u {
            case "\n", "\r", "\u{2028}", "\u{2029}", "\u{85}", "\u{0B}", "\u{0C}": out += "\\n"
            case "\t": out += " "
            default:
                switch u.properties.generalCategory {
                case .control: continue
                case .format where u != "\u{200D}": continue      // keep the emoji joiner
                default: out.unicodeScalars.append(u)
                }
            }
        }
        return out
    }
    static func label(_ s: String) -> String {
        let one = line(s).replacingOccurrences(of: "\\n", with: " ").replacingOccurrences(of: "\"", with: "'").trimmingCharacters(in: .whitespaces)
        return one.count > 160 ? String(one.prefix(160)) + "…" : one
    }
    /// Long text keeps its start and its end: people mostly ask to add to the end.
    static func value(_ s: String, newest: Bool = false) -> String {
        let clipped = LongText.line(s, last: newest)
        return line(clipped)
    }
}

enum Role {
    static let textInputs: Set = ["AXTextField", "AXTextArea", "AXComboBox"]
    static let namedByChildren: Set = ["AXButton", "AXLink", "AXHeading", "AXCheckBox", "AXRadioButton", "AXMenuButton", "AXPopUpButton", "AXMenuItem", "AXDisclosureTriangle"]
    static let titledNearby: Set = ["AXPopUpButton", "AXSlider", "AXIncrementor", "AXCheckBox", "AXDateTimeArea", "AXColorWell"]
    static let toggles: Set = ["AXCheckBox", "AXRadioButton", "AXSwitch", "AXDisclosureTriangle"]
    static let containers: Set = ["table", "outline", "list", "dialog"]
    static let quiet: Set = ["text", "heading", "image", "progress"]          // readable, not operable
    static let dials: Set = ["slider", "stepper"]                              // hold a number that can be set
    static let windowButtons: Set = ["AXCloseButton", "AXMinimizeButton", "AXFullScreenButton", "AXZoomButton"]

    static let short: [String: String] = [
        "AXButton": "button", "AXCheckBox": "checkbox", "AXSwitch": "switch", "AXRadioButton": "radio", "AXTextField": "field", "AXTextArea": "textarea",
        "AXComboBox": "field", "AXLink": "link", "AXPopUpButton": "popup", "AXMenuButton": "menubutton", "AXStaticText": "text", "AXHeading": "heading",
        "AXSlider": "slider", "AXIncrementor": "stepper", "AXDisclosureTriangle": "disclosure", "AXRow": "row", "AXImage": "image",
        "AXMenuItem": "menuitem", "AXProgressIndicator": "progress", "AXDateTimeArea": "date", "AXColorWell": "color",
        "AXTable": "table", "AXOutline": "outline", "AXList": "list", "AXSheet": "dialog",
    ]
    static func name(_ r: RawElement, inTabs: Bool) -> String? {
        if r.role == "AXRadioButton", inTabs || r.subrole == "AXTabButton" { return "tab" }
        if r.subrole == "AXSwitch" || r.subrole == "AXToggle" { return "switch" }
        return short[r.role]
    }
}
