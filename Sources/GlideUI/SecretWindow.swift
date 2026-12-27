import AppKit
import GlideKit
import SwiftUI

/// What the window of saved passwords and keys shows and asks for. It decides nothing and holds no value longer than one click.
@MainActor @Observable public final class SecretDesk {
    public enum Trouble: Sendable, Equatable { case older, damaged, unknown, missing, noEnclave }
    public enum Unlocked: Sendable, Equatable { case yes, no, trouble(Trouble) }
    public var items: [SecretItem] = []
    public var isOn = false
    public var trouble: Trouble?
    /// The last thing that went right or wrong, in words.
    public var note = ""
    var name = ""
    var kind = SecretKind.password
    var places = ""
    var adding = false
    var busy = false
    var sure: Sure?
    enum Sure: Equatable { case one(SecretItem), all }
    fileprivate(set) var shown: (id: UUID, value: SecretBytes)? { didSet { if (shown == nil) != (oldValue == nil) { onShown(shown != nil) } } }
    /// A value stands on the screen, or no longer does.
    @ObservationIgnored public var onShown: (Bool) -> Void = { _ in }
    @ObservationIgnored private var turn = 0
    @ObservationIgnored let field = SecretBox()
    @ObservationIgnored private var hiding: Task<Void, Never>?
    @ObservationIgnored private var waiting: (id: UUID, value: SecretBytes)?
    /// Skyglide's window is the one in use. A value is only drawn while it is: behind another window nobody would be looking at it.
    @ObservationIgnored var isActive: () -> Bool = { true }
    /// `true`: go on with an older copy.
    @ObservationIgnored public var onUnlock: (Bool) async -> Unlocked = { _ in .no }
    @ObservationIgnored public var onLock: () -> Void = {}
    /// Nil when it was saved, else why not.
    @ObservationIgnored public var onSave: (_ name: String, SecretKind, _ places: [String], SecretBytes) async -> String? = { _, _, _, _ in nil }
    @ObservationIgnored public var onReveal: (SecretItem) async -> SecretBytes? = { _ in nil }
    @ObservationIgnored public var onDelete: (SecretItem) async -> Bool = { _ in false }
    @ObservationIgnored public var onDeleteAll: () async -> Bool = { false }
    public init() {}

    func begin(_ n: String) { adding = true; name = n; note = ""; places = ""; kind = n.range(of: "key|token|cl[eé]|jeton", options: [.regularExpression, .caseInsensitive]) == nil ? .password : .key; field.clear() }
    func stopAdding() { adding = false; field.clear(); name = ""; places = "" }
    func save() async {
        guard !busy, let v = field.take() else { return }
        busy = true; defer { busy = false }
        if let why = await onSave(name, kind, places.split { $0 == "," || $0 == " " || $0 == ";" }.map(String.init), v) { note = why } else { note = ""; stopAdding() }
    }
    func unlock(older: Bool = false) async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        switch await onUnlock(older) { case .yes: trouble = nil; note = ""; case .no: break; case .trouble(let t): trouble = t }
    }
    func reveal(_ i: SecretItem) async {
        if shown?.id == i.id { return hide() }
        guard !busy else { return }
        busy = true; defer { busy = false }
        hide(); let t = turn; guard let v = await onReveal(i), t == turn else { return }      // closed or locked while the question was open
        // The question of the system can still be going away, or the user went elsewhere meanwhile. Then the value waits a moment for the window to be used again.
        if isActive() { show(i.id, v) } else { waiting = (i.id, v); hideLater(3) }
    }
    private func show(_ id: UUID, _ v: SecretBytes) { waiting = nil; shown = (id, v); hideLater(20) }
    private func hideLater(_ s: Double) { hiding?.cancel(); hiding = Task { [weak self] in try? await Task.sleep(for: .seconds(s)); if !Task.isCancelled { self?.hide() } } }
    /// The window is in use again.
    public func returned() { if let w = waiting, isActive() { show(w.id, w.value) } }
    /// Sensitive mode ended: nothing is shown, also not what was just asked for.
    public func lock() { turn += 1; hide() }
    func hide() { hiding?.cancel(); hiding = nil; waiting = nil; shown = nil }
    func confirm() async {
        guard let s = sure, !busy else { return }
        busy = true; defer { busy = false }
        sure = nil; hide()
        switch s { case .one(let i): _ = await onDelete(i); case .all: if await onDeleteAll() { trouble = nil } }
    }
    /// The window went away or to the back: nothing stays on it.
    public func leave(closing: Bool = false) { hide(); if closing { turn += 1; stopAdding(); sure = nil; note = "" } }
}

/// The clipboard, behind a protocol so that no test touches the real one.
protocol Clips: AnyObject { var text: String? { get }; var count: Int { get }; func clear() }
final class SystemClips: Clips { var text: String? { NSPasteboard.general.string(forType: .string) }; var count: Int { NSPasteboard.general.changeCount }; func clear() { NSPasteboard.general.clearContents() } }

/// Reads the secure field once, at the moment of saving. SwiftUI's own secure field would copy the text at every letter.
@MainActor final class SecretBox {
    weak var view: NSSecureTextField?
    var clips: Clips = SystemClips()
    /// Used by a test in place of a view.
    var typed: String?
    private var pasted: Int?
    private var current: String { typed ?? view?.stringValue ?? "" }
    func take() -> SecretBytes? {
        let t = current.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { return nil }
        tidy(); clear(); return SecretBytes(t)
    }
    func clear() { typed = typed == nil ? nil : ""; view?.stringValue = "" }
    /// After a paste, the clipboard is emptied if it still holds just that.
    func tidy() {
        let t = current.trimmingCharacters(in: .whitespacesAndNewlines), before = clips.count
        guard t.count > 3, let c = clips.text?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty, c == t, clips.count == before else { return }
        clips.clear()
    }
}
/// macOS keeps other programs from listening to the keyboard while this field has it. It never gives its text away by copying.
private final class HushField: NSSecureTextField {
    // A menu bar app has no Edit menu, so the usual keys are answered here.
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        guard e.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command, currentEditor() != nil else { return super.performKeyEquivalent(with: e) }
        switch e.charactersIgnoringModifiers {
        case "v": return NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: self)
        case "a": return NSApp.sendAction(#selector(NSResponder.selectAll(_:)), to: nil, from: self)
        default: return super.performKeyEquivalent(with: e)
        }
    }
}
private struct HushInput: NSViewRepresentable {
    let box: SecretBox, label: String, hint: String, submit: () -> Void
    @Environment(\.ink) private var ink
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var box: SecretBox?, submit: () -> Void = {}
        func controlTextDidChange(_ n: Notification) { MainActor.assumeIsolated { box?.tidy() } }
        func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool { if s == #selector(NSResponder.insertNewline(_:)) { submit(); return true }; return false }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context c: Context) -> NSSecureTextField {
        let f = HushField(); f.isBordered = false; f.drawsBackground = false; f.focusRingType = .none; f.font = .systemFont(ofSize: 13); f.delegate = c.coordinator
        f.contentType = nil; f.isAutomaticTextCompletionEnabled = false; f.setContentHuggingPriority(.defaultLow, for: .horizontal); f.cell?.isScrollable = true; f.cell?.wraps = false; box.view = f; return f
    }
    func updateNSView(_ f: NSSecureTextField, context c: Context) { c.coordinator.box = box; c.coordinator.submit = submit; box.view = f; f.setAccessibilityLabel(label); f.placeholderString = hint }
}

/// The one place where a value can be read, for twenty seconds. Not offered to VoiceOver's list or to other programs that read the screen's words.
private struct RevealedValue: NSViewRepresentable {
    let value: SecretBytes
    func makeNSView(context: Context) -> NSView { V(value) }
    func updateNSView(_ v: NSView, context: Context) { (v as? V)?.value = value; v.needsDisplay = true }
    final class V: NSView {
        var value: SecretBytes?
        init(_ v: SecretBytes) { value = v; super.init(frame: .zero); setAccessibilityElement(false) }
        required init?(coder: NSCoder) { nil }
        override var isFlipped: Bool { true }
        override func draw(_ r: NSRect) {
            let p = NSMutableParagraphStyle(); p.lineBreakMode = .byCharWrapping
            (value?.text() as NSString?)?.draw(in: bounds, withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular), .foregroundColor: NSColor.labelColor, .paragraphStyle: p])
        }
    }
}

struct SecretView: View {
    @Bindable var d: SecretDesk
    let settings: GlideSettings
    @Environment(\.ink) private var ink
    var body: some View {
        let l = settings.values.language
        Page(settings: settings) {
            VStack(alignment: .leading, spacing: 0) {
                Text(SensitiveCopy.title(l)).font(.title).accessibilityAddTraits(.isHeader)
                Text(SensitiveCopy.why(l)).font(.body13).foregroundStyle(ink.muted).fixedSize(horizontal: false, vertical: true).padding(.top, Space.half).padding(.bottom, Space.two)
                if let t = d.trouble { trouble(t, l) } else if let s = d.sure { sure(s, l) } else if d.adding { form(l) } else { list(l) }
                if !d.note.isEmpty { Text(verbatim: d.note).font(.body13).fixedSize(horizontal: false, vertical: true).padding(.top, Space.two).accessibilityAddTraits(.updatesFrequently) }
                Spacer(minLength: 0)
            }.padding(.horizontal, Space.four).padding(.top, 28).padding(.bottom, Space.three).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }.frame(width: 560, height: 480)
    }
    private func says(_ t: String) -> some View { Text(t).font(.body13).fixedSize(horizontal: false, vertical: true) }
    @ViewBuilder private func trouble(_ t: SecretDesk.Trouble, _ l: Language) -> some View {
        says((t == .older ? SensitiveCopy.older : t == .damaged ? .damaged : t == .unknown ? .unknown : t == .missing ? .missing : .noEnclave)(l))
        if t != .noEnclave {
            HStack(spacing: Space.one) {
                if t == .older { Button(SensitiveCopy.olderUse(l)) { Task { await d.unlock(older: true) } }.buttonStyle(QuietButton(main: true)) }
                if t == .missing { Button(SensitiveCopy.add(l)) { d.trouble = nil; d.begin("") }.buttonStyle(QuietButton(main: true)) }
                else { Button(SensitiveCopy.deleteAll(l)) { d.trouble = nil; d.sure = .all }.buttonStyle(QuietButton()) }
            }.disabled(d.busy).padding(.top, Space.two)
        }
    }
    @ViewBuilder private func sure(_ s: SecretDesk.Sure, _ l: Language) -> some View {
        switch s { case .one(let i): says(SensitiveCopy.deleteSure(l, i.name)); case .all: says(SensitiveCopy.deleteAllSure(l)) }
        HStack(spacing: Space.one) {
            Button(SensitiveCopy.keep(l)) { d.sure = nil }.buttonStyle(QuietButton(main: true)).keyboardShortcut(.cancelAction)
            Button((s == .all ? SensitiveCopy.deleteAll : .delete)(l)) { Task { await d.confirm() } }.buttonStyle(QuietButton())
        }.padding(.top, Space.two)
    }
    private func row<V: View>(_ t: String, @ViewBuilder _ v: () -> V) -> some View { VStack(alignment: .leading, spacing: 6) { Text(t).font(.strong13).accessibilityHidden(true); v() } }
    private func form(_ l: Language) -> some View {
        VStack(alignment: .leading, spacing: Space.two) {
            row(SensitiveCopy.name(l)) { QuietField(label: SensitiveCopy.name(l), text: $d.name, placeholder: SensitiveCopy.nameHint(l)) }
            row(SensitiveCopy.value(l)) {
                HushInput(box: d.field, label: SensitiveCopy.value(l), hint: SensitiveCopy.valueHint(l)) { Task { await d.save() } }
                    .padding(.horizontal, 10).frame(height: 32)
                    .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(ink.surface))
                    .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(ink.edge, lineWidth: 1))
            }
            Choice(name: SensitiveCopy.kind(l), options: [(SecretKind.password, SensitiveCopy.password(l)), (.key, SensitiveCopy.key(l))], value: $d.kind)
            row(SensitiveCopy.places(l)) {
                QuietField(label: SensitiveCopy.places(l), text: $d.places, placeholder: SensitiveCopy.placesHint(l))
                Text(SensitiveCopy.placesWhy(l)).font(.body13).foregroundStyle(ink.muted).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Space.one) {
                Button((d.busy ? SensitiveCopy.saving : .save)(l)) { Task { await d.save() } }.buttonStyle(QuietButton(main: true)).disabled(d.busy || d.name.trimmingCharacters(in: .whitespaces).isEmpty)
                Button(SensitiveCopy.cancel(l)) { d.stopAdding() }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
            }
        }
    }
    @ViewBuilder private func list(_ l: Language) -> some View {
        HStack(spacing: Space.one) {
            Button(SensitiveCopy.add(l)) { d.begin("") }.buttonStyle(QuietButton(main: d.isOn))
            if d.isOn { Button(SensitiveCopy.end(l)) { d.onLock() }.buttonStyle(QuietButton()) } else { Button(SensitiveCopy.unlock(l)) { Task { await d.unlock() } }.buttonStyle(QuietButton(main: true)).disabled(d.busy) }
            Spacer()
            Button(SensitiveCopy.deleteAll(l)) { d.sure = .all }.buttonStyle(QuietButton(small: true))
        }.padding(.bottom, Space.two)
        if !d.isOn { Text(SensitiveCopy.unlockWhy(l)).font(.body13).foregroundStyle(ink.muted) } else if d.items.isEmpty { Text(SensitiveCopy.empty(l)).font(.body13).foregroundStyle(ink.muted) } else {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(d.items) { i in
                        item(i, l)
                    }
                }
            }.scrollBounceBehavior(.basedOnSize)
        }
    }
    @ViewBuilder private func item(_ i: SecretItem, _ l: Language) -> some View {
        let open = d.shown?.id == i.id, at = i.places.isEmpty ? SensitiveCopy.nowhere(l) : i.places.map(\.name).joined(separator: ", ")
        SettingRow(i.name, at) {
            HStack(spacing: Space.half) {
                Button((open ? SensitiveCopy.hide : .show)(l)) { Task { await d.reveal(i) } }.buttonStyle(QuietButton(small: true)).accessibilityLabel("\(SensitiveCopy.show(l)) \(i.name)")
                Button(SensitiveCopy.delete(l)) { d.hide(); d.sure = .one(i) }.buttonStyle(QuietButton(small: true)).accessibilityLabel("\(SensitiveCopy.delete(l)) \(i.name)")
            }
        }
        if open, let v = d.shown?.value { RevealedValue(value: v).frame(maxWidth: .infinity).frame(height: CGFloat(16 * (1 + v.count / 60))).padding(.vertical, Space.one) }
    }
}

/// The window itself. Older ways of taking pictures of the screen leave it out; the newest ones may not, so a value is only there when asked for.
@MainActor public final class SecretWindow: NSObject, NSWindowDelegate {
    public let desk = SecretDesk(); let settings: GlideSettings; private var window: NSWindow?
    public init(settings: GlideSettings) { self.settings = settings; super.init(); desk.isActive = { [weak self] in self?.window?.isKeyWindow == true } }
    /// With a name it starts on the form, without one on the list.
    public func show(adding name: String? = nil) {
        if window == nil { let w = plainWindow(SecretView(d: desk, settings: settings), size: CGSize(width: 560, height: 480)); w.sharingType = .none; w.delegate = self; w.isRestorable = false; window = w }
        window?.title = SensitiveCopy.title(settings.values.language)
        if let name, desk.trouble == nil { desk.begin(name) }
        front(window)
    }
    public func windowWillClose(_ n: Notification) { desk.leave(closing: true) }
    public func windowDidBecomeKey(_ n: Notification) { desk.returned() }
    public func windowDidResignKey(_ n: Notification) { desk.leave(closing: false) }
}

/// The row for Settings, under Privacy.
public struct SensitiveRow: View {
    let l: Language, open: () -> Void
    public init(_ l: Language, open: @escaping () -> Void) { self.l = l; self.open = open }
    public var body: some View { SettingRow(SensitiveCopy.row(l), SensitiveCopy.rowWhy(l)) { Button(SensitiveCopy.open(l), action: open).buttonStyle(QuietButton()).accessibilityLabel("\(SensitiveCopy.open(l)), \(SensitiveCopy.row(l))") } }
}
