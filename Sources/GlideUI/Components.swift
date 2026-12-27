import AppKit
import SwiftUI

struct QuietButton: ButtonStyle {
    var main = false, small = false
    /// Set by the pill, which moves focus itself so it works even when macOS keyboard navigation is off.
    var ring: Bool? = nil
    func makeBody(configuration c: Configuration) -> some View { Face(c: c, main: main, small: small, ring: ring) }
    private struct Face: View {
        let c: Configuration, main: Bool, small: Bool, ring: Bool?
        @Environment(\.isFocused) private var focused
        @Environment(\.isEnabled) private var enabled
        @Environment(\.ink) private var ink
        @State private var hover = false
        var body: some View {
            let r = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
            c.label.font(main ? .strong13 : .body13).foregroundStyle(main ? ink.onFill : ink.text)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, small ? Space.one : Space.two).padding(.vertical, 6).frame(minHeight: small ? 28 : 32)
                .background(r.fill(main ? ink.fill : ink.line.opacity(hover ? 0.6 : 0)))
                .overlay(r.strokeBorder(main || small ? .clear : ink.edge, lineWidth: 1))
                .overlay(RoundedRectangle(cornerRadius: Radius.control + 3, style: .continuous).stroke(ink.text, lineWidth: 2).padding(-3).opacity(ring ?? focused ? 1 : 0))
                .opacity(!enabled ? 0.45 : c.isPressed ? 0.75 : 1).contentShape(Rectangle()).onHover { hover = $0 }
                .animation(.easeOut(duration: Motion.quick), value: hover)
        }
    }
}

struct QuietToggle: ToggleStyle {
    func makeBody(configuration c: Configuration) -> some View { Face(on: c.$isOn).accessibilityRepresentation { Toggle(isOn: c.$isOn) { c.label } } }
    private struct Face: View {
        @Binding var on: Bool
        @Environment(\.ink) private var ink
        @Environment(\.accessibilityReduceMotion) private var still
        var body: some View {
            Button { on.toggle() } label: {
                Capsule().fill(on ? ink.accent : ink.edge).overlay(Capsule().fill(on ? ink.accent : ink.paper).padding(1))
                    .overlay(alignment: on ? .trailing : .leading) { Circle().fill(on ? ink.surface : ink.edge).frame(width: 14, height: 14).padding(3) }
                    .frame(width: 36, height: 20).contentShape(Capsule())
            }
            .buttonStyle(Bare(radius: 10)).animation(Motion.ease(Motion.quick, still: still), value: on)
        }
    }
}

/// Bare button with only a visible focus ring.
struct Bare: ButtonStyle {
    var radius: CGFloat = Radius.control
    func makeBody(configuration c: Configuration) -> some View { Face(c: c, radius: radius) }
    private struct Face: View {
        let c: Configuration, radius: CGFloat
        @Environment(\.isFocused) private var focused
        @Environment(\.ink) private var ink
        var body: some View {
            c.label.opacity(c.isPressed ? 0.75 : 1)
                .overlay(RoundedRectangle(cornerRadius: radius + 2, style: .continuous).stroke(ink.text, lineWidth: 2).padding(-2).opacity(focused ? 1 : 0))
        }
    }
}

/// Two to four words side by side, one chosen.
struct Choice<T: Hashable>: View {
    let name: String, options: [(T, String)]
    @Binding var value: T
    @Environment(\.ink) private var ink
    /// The width of the chosen style, so choosing never moves the others.
    private static func width(_ s: String) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium)]).width) }
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { v, label in
                Button { value = v } label: {
                    Text(label).font(v == value ? .strong13 : .body13).foregroundStyle(v == value ? ink.text : ink.muted)
                        .frame(minWidth: Self.width(label)).padding(.horizontal, 10).frame(height: 24)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(v == value ? ink.line : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(Bare(radius: 6)).accessibilityAddTraits(v == value ? .isSelected : [])
            }
        }
        .fixedSize().accessibilityElement(children: .contain).accessibilityLabel(name)
    }
}

struct QuietField: View {
    let label: String
    @Binding var text: String
    var placeholder = ""
    var submit: () -> Void = {}
    @FocusState private var focused: Bool
    @Environment(\.ink) private var ink
    var body: some View {
        TextField(label, text: $text, prompt: Text(placeholder).foregroundStyle(ink.muted)).labelsHidden()
            .textFieldStyle(.plain).font(.body13).foregroundStyle(ink.text).tint(ink.accent)
            .padding(.horizontal, 10).frame(height: 32).focused($focused).onSubmit(submit)
            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(ink.surface))
            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(focused ? ink.text : ink.edge, lineWidth: focused ? 2 : 1))
            .accessibilityLabel(label)
    }
}

struct Rule: View {
    @Environment(\.ink) private var ink
    var body: some View { Rectangle().fill(ink.line).frame(height: 1).accessibilityHidden(true) }
}

/// Lays buttons out on as many lines as they need, so a long label is never cut.
struct Flow: Layout {
    var spacing = Space.one
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(proposal.width ?? .infinity, subviews).size }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (s, f) in zip(subviews, place(b.width, subviews).frames) {
            s.place(at: CGPoint(x: b.minX + f.minX, y: b.minY + f.minY), proposal: .init(f.size))
        }
    }
    private func place(_ width: CGFloat, _ subs: Subviews) -> (size: CGSize, frames: [CGRect]) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, w: CGFloat = 0, out: [CGRect] = []
        for s in subs {
            var z = s.sizeThatFits(.unspecified)
            if z.width > width { z = s.sizeThatFits(.init(width: width, height: nil)) }
            if x > 0, x + z.width > width { x = 0; y += row + spacing; row = 0 }
            out.append(CGRect(origin: .init(x: x, y: y), size: z)); w = max(w, x + z.width); x += z.width + spacing; row = max(row, z.height)
        }
        return (CGSize(width: w, height: y + row), out)
    }
}

/// Natural height up to a limit. Used around a ScrollView, whose ideal height is its content.
struct Capped: Layout {
    let height: CGFloat
    func sizeThatFits(proposal p: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let z = subviews[0].sizeThatFits(.init(width: p.width, height: nil)); return CGSize(width: p.width ?? z.width, height: min(z.height, height))
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { subviews[0].place(at: b.origin, proposal: .init(b.size)) }
}

/// A quiet frame for every window: paper, one language, one appearance.
struct Page<Content: View>: View {
    let settings: GlideSettings
    @ViewBuilder var content: () -> Content
    var body: some View { Sheet(content: content).preferredColorScheme(settings.values.appearance.scheme) }
    private struct Sheet: View {
        @ViewBuilder var content: () -> Content
        @Environment(\.ink) private var ink
        var body: some View { content().foregroundStyle(ink.text).background(ink.paper.ignoresSafeArea()) }
    }
}
