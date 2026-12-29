import AppKit
import GlideKit
import SwiftUI

/// What is written in the window for big tasks. The text stays until it is sent, also when the window is closed.
@MainActor @Observable public final class BigTaskDesk {
    var text = "" { didSet { if let t = BigTask.afterReturn(oldValue, text) { text = t } } }
    var brain: BigTask.Brain { didSet { UserDefaults.standard.set(brain.rawValue, forKey: Self.key) } }
    var behind = false
    /// Goes up each time the window gets the keyboard: the cursor then goes into the text.
    var turned = 0
    /// False with an open model or without Claude: there is nothing to choose then.
    public var canChoose = true
    @ObservationIgnored public var onStart: (String, BigTask) -> Void = { _, _ in }
    private static let key = "bigTaskBrain"
    public init() { brain = BigTask.Brain(rawValue: UserDefaults.standard.string(forKey: Self.key) ?? "") ?? .auto }
    var ready: Bool { text.contains { $0.isLetter } }
    func start() -> Bool {
        guard ready else { return false }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines); text = ""
        onStart(t, BigTask(brain: canChoose ? brain : .auto, behind: behind)); return true
    }
}

struct BigTaskView: View {
    @Bindable var d: BigTaskDesk
    let settings: GlideSettings
    var close: () -> Void = {}
    @FocusState private var writing: Bool
    @Environment(\.ink) private var ink
    private func say(_ en: String, _ fr: String) -> String { settings.values.language == .fr ? fr : en }
    private var about: String {
        switch d.brain {
        case .auto: say("Skyglide picks for each step. The best start for most tasks.", "Skyglide choisit à chaque étape. Le bon choix pour la plupart des tâches.")
        case .quick: say("Claude Haiku. For simple, repeated work. Uses the least of your limit. Sonnet checks the result.", "Claude Haiku. Pour le travail simple et répété. Consomme le moins. Sonnet vérifie le résultat.")
        case .balanced: say("Claude Sonnet. Plans well and stays quick.", "Claude Sonnet. Planifie bien et reste rapide.")
        case .best: say("Claude Opus. For hard tasks. Slower, and uses the most of your limit.", "Claude Opus. Pour les tâches difficiles. Plus lent, et consomme le plus.")
        }
    }
    private func start() { if d.start() { close() } }
    var body: some View {
        Page(settings: settings) {
            VStack(alignment: .leading, spacing: 0) {
                Text(say("A big task", "Une grande tâche")).font(.title).accessibilityAddTraits(.isHeader)
                Text(say("Write everything it should know. Numbered steps are followed one by one, in your order.", "Écrivez tout ce qu’il doit savoir. Les étapes numérotées sont suivies une par une, dans votre ordre."))
                    .font(.body13).foregroundStyle(ink.muted).fixedSize(horizontal: false, vertical: true).padding(.top, Space.half).padding(.bottom, Space.two)
                TextEditor(text: $d.text).font(.system(size: 14)).lineSpacing(3).foregroundStyle(ink.text).tint(ink.accent).scrollContentBackground(.hidden).focused($writing).padding(8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .topLeading) {
                        if d.text.isEmpty {
                            Text(verbatim: say("1. Open Numbers and make a table of my five clients\n2. Look up the address of each one\n3. Save it as Clients on the desktop", "1. Ouvre Numbers et fais un tableau de mes cinq clients\n2. Cherche l’adresse de chacun\n3. Enregistre-le sous Clients sur le bureau"))
                                .font(.system(size: 14)).lineSpacing(3).foregroundStyle(ink.muted).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 13).padding(.top, 8).allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(ink.surface))
                    .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(writing ? ink.text : ink.edge, lineWidth: writing ? 2 : 1))
                    .accessibilityLabel(say("The task", "La tâche"))
                if d.canChoose {
                    HStack(spacing: Space.two) {
                        Text(say("Model", "Modèle")).font(.strong13).accessibilityHidden(true)
                        Choice(name: say("Model", "Modèle"), options: [(BigTask.Brain.auto, say("Automatic", "Automatique")), (.quick, "Haiku"), (.balanced, "Sonnet"), (.best, "Opus")], value: $d.brain)
                    }.padding(.top, Space.two)
                    Text(about).font(.body13).foregroundStyle(ink.muted).fixedSize(horizontal: false, vertical: true).padding(.top, Space.half)
                }
                let behind = say("Work in the background, so I can keep using my Mac", "Travailler en arrière-plan, pour que je garde mon Mac")
                HStack(spacing: Space.one + 2) {
                    Toggle(isOn: $d.behind) { Text(behind) }.toggleStyle(QuietToggle())
                    Text(behind).font(.body13).onTapGesture { d.behind.toggle() }.accessibilityHidden(true)
                }.padding(.top, Space.two)
                HStack(spacing: Space.one) {
                    Button(say("Start", "Commencer")) { start() }.buttonStyle(QuietButton(main: true)).keyboardShortcut(.return, modifiers: .command).disabled(!d.ready).help("⌘ Return")
                    Button(say("Number the steps", "Numéroter les étapes")) { d.text = BigTask.numbered(d.text); writing = true }.buttonStyle(QuietButton())
                    Spacer()
                    Text(say("⌘ Return starts", "⌘ Retour lance")).font(.body13).foregroundStyle(ink.muted).accessibilityHidden(true)
                }.padding(.top, Space.three)
            }.padding(.horizontal, Space.four).padding(.top, 28).padding(.bottom, Space.three).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }.frame(minWidth: 560, minHeight: 460).onAppear { writing = true }.onChange(of: d.turned) { writing = false; Task { writing = true } }.onExitCommand(perform: close)
    }
}

@MainActor public final class BigTaskWindow: NSObject, NSWindowDelegate {
    public let desk = BigTaskDesk(); let settings: GlideSettings; private var window: NSWindow?
    public init(settings: GlideSettings) { self.settings = settings; super.init() }
    public func show() {
        if window == nil {
            let w = plainWindow(BigTaskView(d: desk, settings: settings, close: { [weak self] in self?.window?.close() }), size: CGSize(width: 640, height: 560))
            w.styleMask.insert(.resizable); w.isRestorable = false; w.delegate = self; window = w
        }
        window?.title = settings.values.language == .fr ? "Une grande tâche" : "A big task"
        front(window)
    }
    public func windowDidBecomeKey(_ n: Notification) { desk.turned += 1 }
}
