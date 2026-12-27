import AppKit
import GlideKit
import SwiftUI

enum PillKind: String, CaseIterable, Sendable {
    case hidden, listening, thinking, acting, approval, done, help, typing
    var running: Bool { self == .listening || self == .thinking || self == .acting }
    var open: Bool { self == .approval || self == .help }
    /// Only for the open cards. Everywhere else the line itself says what is going on.
    var icon: String? { self == .approval ? "hand.raised" : self == .help ? "exclamationmark.triangle" : nil }
    var word: Copy {
        switch self {
        case .listening: .listening; case .thinking: .thinking; case .acting: .acting; case .approval: .approval
        case .done, .hidden: .done; case .help: .help; case .typing: .typing
        }
    }
}

/// What the pill shows, already worked out from a GlideState.
struct PillContent: Equatable {
    var kind: PillKind = .hidden, line = "", detail: String?, rows: [ApprovalCard.Row] = [], confirm = "", refuse = "", options: [String] = []
    var canUndo = false, cost: String?, level: Double = 0, step = 0, hearing = true

    init() {}
    init(_ s: GlideState, _ l: Language, hearing h: Bool = true) {
        switch s {
        case .hidden: break
        case .listening(let t, let v): kind = .listening; line = t.isEmpty ? (h ? Copy.listeningEmpty : .oneMoment)(l) : t; level = v; hearing = h || !t.isEmpty
        case .thinking(let t): kind = .thinking; line = t
        case .acting(let t, let n, let of): kind = .acting; line = t; step = n; detail = Say.step(n, of: of, l)
        case .approval(let c): kind = .approval; line = c.title; detail = c.warning; rows = c.rows; confirm = c.confirm; refuse = c.refuse
        case .done(let t, let u, let usd): kind = .done; line = t; canUndo = u; cost = usd > 0 ? Say.cost(usd, l) : nil
        case .needsHelp(let t, let d, let o): kind = .help; line = t; detail = d.isEmpty ? nil : d; options = o
        }
    }
    static var typing: PillContent { var c = PillContent(); c.kind = .typing; return c }
    /// The tick is only for work that was done. A stopped task and a practice run also arrive as `.done`, with these first words from the agent.
    var ticks: Bool { kind == .done && !Self.unfinished.contains(where: line.hasPrefix) }
    static let unfinished = ["Stopped.", "Arrêté.", "Practice run,", "Essai, rien n"]
    /// Nil when the sentence already says it.
    var word: Copy? { kind == .done && !ticks ? nil : hearing ? kind.word : .gettingReady }
    /// Buttons in reading order. The keyboard walks this list.
    var buttons: [PillButton] {
        switch kind {
        case .approval: [.confirm, .refuse]
        case .help: options.indices.map { .option($0) } + [.close]
        case .listening, .thinking, .acting: [.stop]
        case .done: canUndo ? [.undo] : []
        case .hidden, .typing: []
        }
    }
    /// Approval starts on the safe answer.
    var firstFocus: PillButton? { kind == .approval ? .refuse : kind == .help ? buttons.first : nil }
}
enum PillButton: Hashable { case confirm, refuse, option(Int), close, stop, undo }

@MainActor @Observable final class PillModel {
    var content = PillContent() {
        didSet {
            if oldValue.kind == .hidden, content.kind != .hidden { opened = content.kind.open; openings += 1 }     // a card is there at once, or it would open as a tall thin strip
            guard content.kind == .listening else { return }
            if oldValue.kind != .listening { trail.clear() }
            if oldValue.kind != .listening || oldValue.level != content.level { trail.hear(content.level) }
        }
    }
    var opened = true             // false for one moment when the pill appears, so it can open from a dot
    private(set) var openings = 0  // a pill that was away may never have drawn its empty state, so the line is told to start anew
    @ObservationIgnored let trail = VoiceTrail()
    var language = Language.en
    var focus: PillButton?
    var hasKeyboard = false       // the ring only shows when keys really go to the pill
    var escapeOnce = false
    var draft = ""
    var typingToken = 0           // bumping it puts the cursor in the field
    @ObservationIgnored var press: (PillButton) -> Void = { _ in }
    @ObservationIgnored var submit: (String) -> Void = { _ in }
    @ObservationIgnored var hover: (Bool) -> Void = { _ in }

    func moveFocus(_ step: Int) {
        let all = content.buttons; guard !all.isEmpty else { return }
        let i = focus.flatMap { all.firstIndex(of: $0) } ?? (step > 0 ? -1 : 0)
        focus = all[(i + step + all.count) % all.count]
    }
}

struct Pill: View {
    let model: PillModel
    var frozen = false
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.ink) private var ink
    static let width: CGFloat = 560, card: CGFloat = 440, compact: CGFloat = 52, maxRows: CGFloat = 240
    static let opening = 0.26

    private var c: PillContent { model.content }
    private var l: Language { model.language }
    /// Answers are read, so they get up to four lines. Everything that changes while it shows stays on one.
    private var wraps: Bool { c.kind == .done }
    private var open: Bool { model.opened || still || frozen }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                InkView(content: c, trail: model.trail, opening: model.openings, frozen: frozen)
                Group {
                    if let icon = c.kind.icon {
                        HStack(spacing: 6) {
                            Image(systemName: icon).font(.system(size: 12, weight: .medium)).accessibilityHidden(true)
                            Text(c.kind.word(l)).font(.strong13).fixedSize()
                        }.frame(height: Pill.row).accessibilityElement(children: .combine)
                    } else {
                        words.contentTransition(.identity).id(c.kind.running ? .thinking : c.kind).transition(still ? .identity : .asymmetric(insertion: .opacity.animation(.easeOut(duration: Motion.quick).delay(c.ticks ? 0.15 : 0)), removal: .identity)) // never two sentences on top of each other
                            .frame(maxWidth: .infinity, minHeight: Pill.row, alignment: .leading)
                        trailing.frame(height: Pill.row)
                    }
                }.opacity(open ? 1 : 0).animation(open && !still ? .easeOut(duration: 0.1).delay(Pill.opening - 0.1) : nil, value: open)
            }
            .padding(.vertical, (Pill.compact - Pill.row) / 2)
            if c.kind.open { PillCard(model: model).transition(.opacity) }
        }
        .foregroundStyle(ink.text)
        .padding(.leading, Space.two).padding(.trailing, c.kind.running ? Space.one : Space.two)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(Hug(limit: c.kind.open ? Pill.card : Pill.width, least: c.kind == .approval ? Pill.card : 0, step: c.kind == .listening ? 24 : 1, open: open ? 1 : 0))
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(ink.surface).shadow(color: ink.shadow, radius: 12, y: 4))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).stroke(ink.line, lineWidth: 1))
        .animation(open && !still ? .easeInOut(duration: Pill.opening) : nil, value: open)
        .animation(Motion.ease(still: still || frozen || !open), value: c.kind)
        .onChange(of: model.openings, initial: true) { DispatchQueue.main.async { model.opened = true } }     // the dot is drawn first and alone, so the start of listening never waits for the rest
        .onHover { model.hover($0) }
        .accessibilityElement(children: .contain).accessibilityLabel("Skyglide")
    }
    private static let row = InkPose.box.height

    /// A small quiet word for the state, and under it the sentence that matters.
    private var words: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let w = c.word {
                HStack(spacing: 6) {
                    Text(w(l))
                    if let d = c.detail { Text(verbatim: d).monospacedDigit() }
                }.font(.hint11).foregroundStyle(ink.muted).fixedSize().accessibilityElement(children: .combine)
            }
            if c.kind == .typing { TypingField(model: model) } else {
                Text(verbatim: c.line).font(.said15).foregroundStyle(ink.text)
                    .lineLimit(wraps ? 4 : 1).truncationMode(c.kind == .listening ? .head : .tail)
                    .help(c.kind == .listening ? "" : [c.line, c.cost].compactMap { $0 }.joined(separator: "\n"))
            }
        }
    }

    @ViewBuilder private var trailing: some View {
        if c.kind.running {
            Button { model.press(.stop) } label: {
                HStack(spacing: Space.half) {
                    ZStack(alignment: .trailing) { // both words keep their place, so the sentence never moves
                        Text(Copy.stop(l)).opacity(model.escapeOnce ? 0 : 1); Text(Copy.stopAgain(l)).opacity(model.escapeOnce ? 1 : 0)
                    }.padding(.trailing, 2)
                    KeyCap("esc", down: model.escapeOnce); KeyCap("esc")
                }.fixedSize()
            }.buttonStyle(QuietButton(small: true, ring: false)).accessibilityLabel(Copy.stop(l))
        } else if c.kind == .done, c.canUndo {
            Button { model.press(.undo) } label: { Text(Copy.undo(l)).underline(color: ink.muted) }
                .buttonStyle(QuietButton(small: true, ring: false)).padding(.trailing, -Space.one)
        } else if c.kind == .typing {
            KeyCap(symbol: "return")
        }
    }
}

/// As wide as the words need, and never wider than allowed.
/// While someone speaks it widens in small steps, so it does not tremble with every letter.
/// `open` goes from a small square to the full width. The words inside never move for it.
private struct Hug: ViewModifier, Animatable {
    let limit: CGFloat, least: CGFloat, step: CGFloat
    var open: CGFloat
    var animatableData: CGFloat { get { open } set { open = newValue } }
    func body(content: Content) -> some View { HugLayout(limit: limit, least: least, step: step, open: open) { content } }
}
private struct HugLayout: Layout {
    let limit: CGFloat, least: CGFloat, step: CGFloat, open: CGFloat
    private func full(_ p: ProposedViewSize, _ s: Subviews) -> CGSize {
        let words = (s[0].sizeThatFits(.unspecified).width / step).rounded(.up) * step, w = min(max(words, least), limit, p.width ?? .infinity)
        return CGSize(width: w, height: s[0].sizeThatFits(.init(width: w, height: nil)).height)
    }
    func sizeThatFits(proposal p: ProposedViewSize, subviews: Subviews, cache: inout CGSize) -> CGSize {
        cache = full(p, subviews)
        return CGSize(width: Pill.compact + (cache.width - Pill.compact) * open, height: cache.height)
    }
    func makeCache(subviews: Subviews) -> CGSize { .zero }
    func placeSubviews(in b: CGRect, proposal p: ProposedViewSize, subviews: Subviews, cache: inout CGSize) {
        subviews[0].place(at: b.origin, proposal: .init(open == 1 ? b.size : cache))
    }
}

extension Font { static let said15 = Font.system(size: 15) }

/// One key, drawn small. Filled when it was pressed.
struct KeyCap: View {
    var text = "", symbol: String?, down = false
    @Environment(\.ink) private var ink
    init(_ t: String, down: Bool = false) { text = t; self.down = down }
    init(symbol: String) { self.symbol = symbol }
    var body: some View {
        let r = RoundedRectangle(cornerRadius: 5, style: .continuous)
        Group { if let symbol { Image(systemName: symbol) } else { Text(text) } }
            .font(.hint11).foregroundStyle(down ? ink.surface : ink.muted).padding(.horizontal, 5).frame(minWidth: 24, minHeight: 18)
            .background(r.fill(down ? ink.text : .clear)).overlay(r.strokeBorder(down ? ink.text : ink.line, lineWidth: 1))
            .fixedSize().accessibilityHidden(true)
    }
}

struct KeyHint: View {
    let text: String
    @Environment(\.ink) private var ink
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.hint11).foregroundStyle(ink.muted).accessibilityHidden(true) }
}

private struct TypingField: View {
    @Bindable var model: PillModel
    @FocusState private var focused: Bool
    @Environment(\.ink) private var ink
    var body: some View {
        TextField(Copy.typeHere(model.language), text: $model.draft, prompt: Text(Copy.typeHere(model.language)).foregroundStyle(ink.muted))
            .textFieldStyle(.plain).font(.said15).tint(ink.accent).focused($focused).frame(minWidth: 160, idealWidth: 340, maxWidth: .infinity)
            .onSubmit { model.submit(model.draft) }
            .onChange(of: model.typingToken, initial: true) { _, _ in focused = true }
            .accessibilityLabel(Copy.typeHere(model.language)).accessibilityHint(Copy.typeSend(model.language))
    }
}

/// The opened part of the pill: an approval, or a question.
private struct PillCard: View {
    let model: PillModel
    @Environment(\.ink) private var ink
    @State private var full: CGFloat = 0
    @State private var offset: CGFloat = 0
    private var c: PillContent { model.content }
    private var long: Bool { full > Pill.maxRows + 1 }
    private var below: Bool { long && offset + Pill.maxRows < full - 2 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: c.line).font(.heading).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if !c.rows.isEmpty { rows.padding(.top, 12) }
            if let d = c.detail {
                Text(verbatim: d).font(.body13).foregroundStyle(c.kind == .approval ? ink.text : ink.muted)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, c.kind == .approval ? 12 : Space.half)
            }
            HStack(alignment: .center, spacing: Space.two) {
                Flow { ForEach(c.buttons, id: \.self) { button($0) } }.layoutPriority(1)
                if below { Spacer(minLength: 0); KeyHint(Copy.scrollHint(model.language)).fixedSize() }
            }.padding(.top, Space.two)
        }.padding(.top, Space.half).padding(.bottom, Space.two)
    }

    /// Read from the real target. Always complete: when long it scrolls, and says so.
    private var rows: some View {
        Capped(height: Pill.maxRows) {
            ScrollView {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Space.two, verticalSpacing: 6) {
                    ForEach(Array(c.rows.enumerated()), id: \.offset) { _, r in
                        GridRow {
                            Text(verbatim: revealed(r.label)).foregroundStyle(ink.muted).fixedSize(horizontal: r.label.count <= 20, vertical: true)
                            Text(verbatim: revealed(r.value)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                        }.font(.body13).accessibilityElement(children: .combine)
                    }
                }
                .padding(.trailing, long ? Space.two : 0)
                .background(GeometryReader { g in
                    Color.clear.onChange(of: g.size.height, initial: true) { _, h in full = h }
                        .onChange(of: g.frame(in: .named("rows")).minY, initial: true) { _, y in offset = -y }
                })
            }
            .coordinateSpace(name: "rows").scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
        }
        .overlay(alignment: .topTrailing) {
            if long { // always visible, unlike the system scroller
                let h = max(24, Pill.maxRows * Pill.maxRows / full)
                Capsule().fill(ink.edge).frame(width: 3, height: h)
                    .offset(y: min(max(0, offset / (full - Pill.maxRows)), 1) * (Pill.maxRows - h)).accessibilityHidden(true)
            }
        }
        .overlay(alignment: .bottom) { if below { Rule() } }
    }

    @ViewBuilder private func button(_ b: PillButton) -> some View {
        let l = model.language, ring = model.hasKeyboard && model.focus == b
        switch b {
        case .confirm: Button(c.confirm) { model.press(b) }.buttonStyle(QuietButton(main: true, ring: ring))
        case .refuse: Button { model.press(b) } label: { HStack(spacing: Space.one) { Text(verbatim: c.refuse); KeyHint("esc") } }.buttonStyle(QuietButton(ring: ring)).accessibilityLabel(c.refuse)
        case .option(let i): Button(c.options[i]) { model.press(b) }.buttonStyle(QuietButton(main: i == 0, ring: ring))
        case .close: Button { model.press(b) } label: { HStack(spacing: Space.one) { Text(Copy.close(l)); KeyHint("esc") } }.buttonStyle(QuietButton(ring: ring)).accessibilityLabel(Copy.close(l))
        case .stop, .undo: EmptyView()
        }
    }
}
