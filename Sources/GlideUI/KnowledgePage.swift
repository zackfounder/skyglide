import AppKit
import GlideKit
import SwiftUI
import UniformTypeIdentifiers

/// What the Knowledge page shows and what its buttons do. The app fills it in, the page only draws.
@MainActor @Observable public final class KnowledgeDesk {
    public var sources: [KnowledgeSource] = []
    public var about: [AboutItem] = []
    public var isPrivate = false
    /// One line under the buttons, such as why something was not added.
    public var note = ""
    enum Part: Hashable { case notes, about, paste, claude }
    var part = Part.notes
    @ObservationIgnored public var onAdd: ([URL]) -> Void = { _ in }
    @ObservationIgnored public var onText: (_ text: String, _ name: String) -> Bool = { _, _ in true }
    @ObservationIgnored public var onStop: (Int64) -> Void = { _ in }
    @ObservationIgnored public var onGoOn: (Int64) -> Void = { _ in }
    @ObservationIgnored public var onRemove: (Int64) -> Void = { _ in }
    @ObservationIgnored public var onAbout: (AboutKind, String, UUID?) -> AboutRefusal? = { _, _, _ in nil }
    @ObservationIgnored private var panel: NSOpenPanel?
    public init() {}
    /// The window of macOS that picks a folder or a file. Skyglide gets to see only what is picked.
    func pick(_ l: Language) {
        guard panel == nil else { panel?.makeKeyAndOrderFront(nil); return }
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = true; p.allowsMultipleSelection = true; p.message = KnowledgeCopy.pickTitle(l); p.prompt = KnowledgeCopy.pickButton(l)
        p.directoryURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first; panel = p
        p.begin { [weak self] r in MainActor.assumeIsolated { let u = p.urls; self?.panel = nil; if r == .OK { self?.onAdd(u) } } }
    }
}

struct KnowledgePage: View {
    @Bindable var s: GlideSettings
    @State private var over = false
    @Environment(\.ink) private var ink
    private var desk: KnowledgeDesk { s.knowledge }
    var body: some View {
        let l = s.values.language, d = desk
        VStack(alignment: .leading, spacing: 0) {
            switch d.part {
            case .paste: PasteText(d: d, l: l)
            case .claude: FromClaude(d: d, l: l)
            case .notes, .about:
                Choice(name: KnowledgeCopy.title(l), options: [(.notes, KnowledgeCopy.notes(l)), (.about, KnowledgeCopy.about(l))], value: Binding(get: { d.part }, set: { d.part = $0; d.note = "" })).padding(.bottom, Space.two)
                Text(d.isPrivate ? KnowledgeCopy.privateNow(l) : d.part == .about ? KnowledgeCopy.aboutWhy(l) : KnowledgeCopy.why(l)).font(.body13).foregroundStyle(ink.muted).fixedSize(horizontal: false, vertical: true)
                if d.part == .about { AboutPage(d: d, l: l) } else { notes(d, l) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, _ in let f = urls.filter(\.isFileURL); guard !f.isEmpty, !d.isPrivate, d.part != .about else { return false }; d.part = .notes; d.onAdd(f); return true } isTargeted: { over = $0 && !d.isPrivate && d.part != .about }
    }
    @ViewBuilder private func notes(_ d: KnowledgeDesk, _ l: Language) -> some View {
        if d.sources.isEmpty {
            VStack(spacing: Space.one) {
                Text(KnowledgeCopy.drop(l)).font(.heading)
                Text(KnowledgeCopy.dropWhy(l)).font(.body13).foregroundStyle(ink.muted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 360)
            }.frame(maxWidth: .infinity).padding(.vertical, Space.four).accessibilityElement(children: .combine)
                .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(over ? ink.line.opacity(0.5) : ink.surface))
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(over ? ink.accent : ink.edge, style: StrokeStyle(lineWidth: over ? 2 : 1, dash: [5, 4])))
                .padding(.top, Space.two)
        } else {
            Capped(height: 212) { ScrollView { VStack(spacing: 0) { ForEach(d.sources) { SourceRow(x: $0, d: d, l: l) } } }.scrollBounceBehavior(.basedOnSize) }
                .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).stroke(ink.accent, lineWidth: 2).padding(-6).opacity(over ? 1 : 0)).padding(.top, Space.half)
        }
        Flow {
            Button(KnowledgeCopy.add(l)) { d.note = ""; d.pick(l) }.buttonStyle(QuietButton(main: true))
            Button(KnowledgeCopy.claude(l)) { d.note = ""; d.part = .claude }.buttonStyle(QuietButton())
            Button(KnowledgeCopy.paste(l)) { d.note = ""; d.part = .paste }.buttonStyle(QuietButton())
        }.disabled(d.isPrivate).padding(.top, Space.two)
        if !d.note.isEmpty { Text(d.note).font(.body13).fixedSize(horizontal: false, vertical: true).padding(.top, 12).accessibilityAddTraits(.updatesFrequently) }
        let out = d.sources.reduce(0) { $0 + $1.leftOut }
        if out > 0 {
            HStack(alignment: .center, spacing: Space.two) {
                Text((out == 1 ? KnowledgeCopy.leftOutOne(l) : String(format: KnowledgeCopy.leftOut(l), out.formatted(.number.locale(l.locale)))) + " " + KnowledgeCopy.sensitive(l)).font(.body13).foregroundStyle(ink.muted).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                if let open = s.onSecrets { Button(KnowledgeCopy.sensitiveOpen(l), action: open).buttonStyle(QuietButton(small: true)) }
            }.padding(.top, 12)
        }
    }
}
extension Language { var locale: Locale { Locale(identifier: self == .en ? "en_GB" : "fr_FR") } }

struct SourceRow: View {
    let x: KnowledgeSource, d: KnowledgeDesk, l: Language
    @State private var sure = false
    private static func n(_ i: Int, _ l: Language) -> String { i == 1 ? KnowledgeCopy.note(l) : String(format: KnowledgeCopy.count(l), i.formatted(.number.locale(l.locale))) }
    private var line: String { Self.line(x, l) }
    static func line(_ x: KnowledgeSource, _ l: Language) -> String {
        let more = x.skipped > 0 && x.state == .ready ? ", " + (x.skipped == 1 ? KnowledgeCopy.unreadOne(l) : String(format: KnowledgeCopy.unread(l), x.skipped.formatted(.number.locale(l.locale)))) : ""
        return switch x.state {
        case .reading(let done, let all): all == 0 ? KnowledgeCopy.starting(l) : String(format: KnowledgeCopy.reading(l), "\(done.formatted(.number.locale(l.locale))) / \(all.formatted(.number.locale(l.locale)))")
        case .stopped(let done, _): String(format: KnowledgeCopy.stopped(l), n(done, l))
        case .missing: KnowledgeCopy.missing(l)
        case .failed: KnowledgeCopy.failed(l)
        case .ready: (x.kind == .text ? String(format: (x.notes == 1 ? KnowledgeCopy.pastedOne : .pasted)(l), n(x.notes, l)) : x.kind.isLinked ? n(x.notes, l) : String(format: (x.notes == 1 ? KnowledgeCopy.readOnceOne : .readOnce)(l), n(x.notes, l))) + more
        }
    }
    var body: some View {
        SettingRow(x.name, line) {
            HStack(spacing: Space.half) {
                if sure {
                    Button(KnowledgeCopy.keep(l)) { sure = false }.buttonStyle(QuietButton(small: true))
                    Button(KnowledgeCopy.remove(l)) { d.onRemove(x.id) }.buttonStyle(QuietButton(main: true, small: true)).accessibilityLabel("\(KnowledgeCopy.sure(l)) \(x.name)")
                } else {
                    switch x.state {
                    case .reading: Button(KnowledgeCopy.stop(l)) { d.onStop(x.id) }.buttonStyle(QuietButton(small: true)).accessibilityLabel("\(KnowledgeCopy.stop(l)), \(x.name)")
                    case .stopped: Button(KnowledgeCopy.goOn(l)) { d.onGoOn(x.id) }.buttonStyle(QuietButton(small: true)).disabled(d.isPrivate).accessibilityLabel("\(KnowledgeCopy.goOn(l)), \(x.name)")
                    default: EmptyView()
                    }
                    Button(KnowledgeCopy.remove(l)) { sure = true }.buttonStyle(QuietButton(small: true)).accessibilityLabel("\(KnowledgeCopy.remove(l)), \(x.name)")
                }
            }
        }.help(x.path)
    }
}

private struct FromClaude: View {
    let d: KnowledgeDesk, l: Language
    @Environment(\.ink) private var ink
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(KnowledgeCopy.claudeTitle(l)).font(.heading).accessibilityAddTraits(.isHeader)
            Text(KnowledgeCopy.claudeWhy(l)).font(.body13).foregroundStyle(ink.muted).fixedSize(horizontal: false, vertical: true).padding(.top, Space.half)
            SettingRow(KnowledgeCopy.stepChats(l), KnowledgeCopy.stepChatsWhy(l)) { EmptyView() }
            SettingRow(KnowledgeCopy.stepMemory(l), KnowledgeCopy.stepMemoryWhy(l)) { Button(KnowledgeCopy.paste(l)) { d.part = .paste }.buttonStyle(QuietButton()) }
            SettingRow(KnowledgeCopy.stepAdd(l), KnowledgeCopy.stepAddWhy(l)) { Button(KnowledgeCopy.pickButton(l)) { d.part = .notes; d.pick(l) }.buttonStyle(QuietButton(main: true)) }
            Text(KnowledgeCopy.claudeNote(l)).font(.body13).foregroundStyle(ink.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 12)
            Button(KnowledgeCopy.back(l)) { d.part = .notes }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction).padding(.top, Space.two)
        }
    }
}

private struct PasteText: View {
    let d: KnowledgeDesk, l: Language
    @State private var text = ""
    @State private var name = ""
    @FocusState private var writing: Bool
    @Environment(\.ink) private var ink
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: Space.half) {
                Text(KnowledgeCopy.pasteTitle(l)).font(.heading).accessibilityAddTraits(.isHeader)
                Text(KnowledgeCopy.pasteWhy(l)).font(.body13).foregroundStyle(ink.muted)
            }
            QuietField(label: KnowledgeCopy.pasteName(l), text: $name, placeholder: KnowledgeCopy.pasteNameHint(l))
            TextEditor(text: $text).font(.body13).scrollContentBackground(.hidden).tint(ink.accent).focused($writing).padding(6).frame(height: 176)
                .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(ink.surface))
                .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(writing ? ink.text : ink.edge, lineWidth: writing ? 2 : 1))
                .accessibilityLabel(KnowledgeCopy.pasteText(l))
            if !d.note.isEmpty { Text(d.note).font(.body13).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: Space.one) {
                Button(KnowledgeCopy.pasteSave(l)) { let n = name.trimmingCharacters(in: .whitespaces); if d.onText(text, n.isEmpty ? KnowledgeCopy.pasteNameHint(l) : n) { text = ""; d.part = .notes } }
                    .buttonStyle(QuietButton(main: true)).disabled(!text.contains { $0.isLetter } || d.isPrivate)
                Button(KnowledgeCopy.back(l)) { d.note = ""; d.part = .notes }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
            }
        }
    }
}

/// Six short answers, and as many single lines as the user likes. Each can be changed and deleted.
private struct AboutPage: View {
    let d: KnowledgeDesk, l: Language
    @Environment(\.ink) private var ink
    var body: some View {
        if !d.note.isEmpty { Text(d.note).font(.body13).fixedSize(horizontal: false, vertical: true).padding(.top, Space.one) }
        ScrollView {
            VStack(alignment: .leading, spacing: Space.one) {
                ForEach(AboutKind.allCases.filter(\.isSingle), id: \.self) { k in line(k) { AboutLine(d: d, l: l, kind: k, item: d.about.first { $0.kind == k }) } }
                ForEach(AboutKind.allCases.filter { !$0.isSingle }, id: \.self) { k in
                    line(k) { VStack(spacing: Space.one) {
                        ForEach(d.about.filter { $0.kind == k }) { AboutLine(d: d, l: l, kind: k, item: $0).id($0.id) }
                        AboutLine(d: d, l: l, kind: k, item: nil)
                    } }
                }
            }.padding(2).padding(.trailing, Space.one)
        }.padding(.top, 12).disabled(d.isPrivate)
    }
    private func line<V: View>(_ k: AboutKind, @ViewBuilder _ v: () -> V) -> some View {
        HStack(alignment: .top, spacing: Space.two) { Text(KnowledgeCopy.of(k)(l)).font(.strong13).frame(width: 112, height: 32, alignment: .leading).accessibilityHidden(true); v() }
    }
}
private struct AboutLine: View {
    let d: KnowledgeDesk, l: Language, kind: AboutKind, item: AboutItem?
    @State private var text = ""
    @Environment(\.ink) private var ink
    private var changed: Bool { text.trimmingCharacters(in: .whitespaces) != (item?.text ?? "") }
    var body: some View {
        let name = KnowledgeCopy.of(kind)(l)
        HStack(spacing: Space.half) {
            QuietField(label: name, text: $text, placeholder: KnowledgeCopy.hint(kind)?(l) ?? "", submit: keep)
            if changed { Button(item == nil ? KnowledgeCopy.addLine(l) : SensitiveCopy.save(l), action: keep).buttonStyle(QuietButton(small: true)).accessibilityLabel("\(SensitiveCopy.save(l)), \(name)") }
            else if let i = item { Button(KnowledgeCopy.delete(l)) { say(d.onAbout(kind, "", i.id)) }.buttonStyle(QuietButton(small: true)).accessibilityLabel("\(KnowledgeCopy.delete(l)), \(name), \(i.text)") }
        }.onAppear { text = item?.text ?? "" }.onChange(of: item) { text = item?.text ?? "" }
    }
    private func keep() { guard changed else { return }; let r = d.onAbout(kind, text, item?.id); say(r); if r == nil, item == nil, !kind.isSingle { text = "" } }
    private func say(_ r: AboutRefusal?) { d.note = r.map { KnowledgeCopy.of($0, l) } ?? "" }
}
