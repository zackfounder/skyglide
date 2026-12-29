import AppKit
import GlideKit
import SwiftUI
import XCTest
@testable import GlideUI

/// GLIDE_SHOTS=1 swift test --filter Screenshots. Draws into windows that are never shown.
@MainActor final class Screenshots: XCTestCase {
    let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("screenshots/phase1")

    func snap<V: View>(_ name: String, _ v: V, dark: Bool) async throws {
        let host = NSHostingView(rootView: v), w = NSWindow(contentRect: .init(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); w.contentView = host; w.setContentSize(host.fittingSize)
        host.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(120)); host.layoutSubtreeIfNeeded()
        let z = host.bounds.size, rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(z.width * 2), pixelsHigh: Int(z.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = z; host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name + ".png"))
    }
    func pill(_ s: GlideState?, _ l: Language, keyboard: Bool = false, esc: Bool = false) -> Pill {
        let m = PillModel(); m.language = l; m.content = s.map { PillContent($0, l) } ?? .typing; m.focus = m.content.firstFocus; m.hasKeyboard = keyboard; m.escapeOnce = esc; m.opened = true
        if case .listening(_, let v)? = s { // a short phrase as a microphone hears it: three words with gaps
            for i in 0..<96 { let x = Double(i) / 96, word = abs(sin(x * 19)) * (0.55 + 0.45 * abs(sin(x * 47))); m.trail.hear(v * word); m.trail.roll(to: Double(i) / VoiceTrail.rate) }
        }
        return Pill(model: m, frozen: true)
    }
    func states(_ l: Language) -> [(String, GlideState?)] {
        func t(_ en: String, _ fr: String) -> String { l == .en ? en : fr }
        let long = Array(repeating: t("Here are the invoices for December. Please check the totals before Friday, because the accountant closes the books that day.", "Voici les factures de décembre. Merci de vérifier les totaux avant vendredi, car la comptable clôture les comptes ce jour-là."), count: 6).joined(separator: "\n\n")
        func mail(_ body: String) -> ApprovalCard {
            .init(title: t("Send this email?", "Envoyer cet e-mail\u{202F}?"), rows: [.init(t("To", "À"), "Lea Martin, lea@example.com"), .init(t("Subject", "Objet"), t("Invoices for December", "Factures de décembre")), .init("Message", body), .init(t("File", "Fichier"), t("invoices.pdf, 240 KB", "invoices.pdf, 240 Ko"))],
                  warning: t("You can’t unsend it.", "L’envoi est définitif."), confirm: t("Send email", "Envoyer"), refuse: t("Don’t send", "Ne pas envoyer"))
        }
        return [
            ("listening-empty", .listening(transcript: "", level: 0.05)),
            ("listening", .listening(transcript: t("Move the invoices on my desktop", "Déplace les factures du bureau"), level: 0.9)),
            ("listening-long", .listening(transcript: t("Find the three emails from Lea about the December invoices, save the files and put them in Invoices", "Trouve les trois e-mails de Lea sur les factures de décembre, enregistre les fichiers et range-les"), level: 0.6)),
            ("typing", nil),
            ("thinking", .thinking(t("Move 12 files to Invoices", "Déplacer 12 fichiers vers Invoices"))),
            ("acting", .acting(t("Selecting 12 files in Finder", "Sélection de 12 fichiers"), step: 2, of: 3)),
            ("done", .done(t("Moved 12 files to Invoices", "12 fichiers déplacés vers Invoices"), canUndo: true, costUSD: 0.01)),
            ("done-long", .done(t("The latest temperature in Lyon is 8 °C with a light wind. Rain is unlikely before Sunday evening, and it stays mild until Tuesday.", "Il fait 8 °C à Lyon avec un vent léger. La pluie est peu probable avant dimanche soir, et il fait doux jusqu’à mardi."), canUndo: false, costUSD: 0)),
            ("done-plain", .done(t("Opened Notes", "Notes est ouverte"), canUndo: false, costUSD: 0)),
            ("stopped", .done(t("Stopped. Nothing was changed.", "Arrêté. Rien n’a été modifié."), canUndo: false, costUSD: 0)),
            ("approval", .approval(mail(t("Hi Lea, here are the invoices for December. Sam", "Bonjour Lea, voici les factures de décembre. Sam")))),
            ("approval-long", .approval(mail(long))),
            ("help", .needsHelp(title: t("I can’t find a folder called Invoices", "Je ne trouve pas de dossier Invoices"), detail: t("I looked twice. No files moved.", "J’ai cherché deux fois. Aucun fichier déplacé."), options: [t("Create Invoices", "Créer Invoices"), t("Tell me what to do", "Dites-moi quoi faire")])),
            ("help-many", .needsHelp(title: t("Which Invoices folder?", "Quel dossier Invoices\u{202F}?"), detail: "", options: [t("Documents, Work, Invoices", "Documents, Travail, Invoices"), t("Desktop, Invoices", "Bureau, Invoices"), t("Create a new one on the desktop", "En créer un nouveau sur le bureau")])),
        ]
    }

    /// The window is sized from this measure, so it must fit the words and nothing more.
    func testPillFitsItsWords() {
        func size(_ n: String) -> CGSize { NSHostingController(rootView: pill(states(.en).first { $0.0 == n }!.1, .en)).sizeThatFits(in: CGSize(width: Pill.width, height: 10_000)) }
        XCTAssertLessThan(size("done-plain").width, 320); XCTAssertEqual(size("done-plain").height, Pill.compact, accuracy: 6)
        XCTAssertGreaterThan(size("done-long").height, 60); XCTAssertLessThan(size("done-long").height, 110)
        for n in ["approval", "approval-long", "help", "help-many"] { XCTAssertLessThan(size(n).height, 460, n); XCTAssertGreaterThan(size(n).height, 100, n) }
    }
    /// The row is cut at Pill.width, so a state that must fit has to stay below it. The sentence may shorten, nothing else may.
    func testNothingIsClippedInEitherLanguage() {
        func width(_ s: GlideState?, _ l: Language, esc: Bool = false) -> CGFloat { NSHostingController(rootView: pill(s, l, esc: esc)).sizeThatFits(in: CGSize(width: Pill.width, height: 10_000)).width }
        for l in Language.allCases {
            XCTAssertLessThan(width(nil, l), Pill.width, "typing \(l)")
            for (n, s) in states(l) where s != nil && !n.hasSuffix("long") { XCTAssertLessThan(width(s, l), Pill.width, "\(n) \(l)") }
            for (n, s) in states(l) { XCTAssertLessThanOrEqual(width(s, l), Pill.width, "\(n) \(l)") }
            let s = GlideState.thinking("Move 12 files"); XCTAssertEqual(width(s, l), width(s, l, esc: true), "Escape must not move the words")
        }
    }
    /// Every state of the pill, in both languages and both looks.
    func testRenderPill() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["GLIDE_SHOTS"] == "1")
        NSApplication.shared.setActivationPolicy(.prohibited)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for dark in [false, true] { for l in Language.allCases {
            let tag = "\(dark ? "dark" : "light")-\(l.rawValue)", all = states(l), paper = Color(hex: (dark ? Palette.dark : .light).paper)
            for (n, group) in [("compact", all.filter { !$0.0.hasPrefix("approval") && !$0.0.hasPrefix("help") }), ("open", all.filter { $0.0.hasPrefix("approval") || $0.0.hasPrefix("help") })] {
                try await snap("pill-\(n)-\(tag)", VStack(spacing: 32) {
                    ForEach(group, id: \.0) { self.pill($0.1, l) }
                    if n == "compact" { self.pill(all[4].1, l, esc: true) } else { self.pill(all.first { $0.0 == "approval" }!.1, l, keyboard: true) }
                }.padding(48).background(paper), dark: dark)
            }
        } }
        for dark in [false, true] { try await snap("pill-line-\(dark ? "dark" : "light")", LineShot(), dark: dark) }
    }
    func testRender() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["GLIDE_SHOTS"] == "1")
        NSApplication.shared.setActivationPolicy(.prohibited)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for dark in [false, true] { for l in Language.allCases {
            let tag = "\(dark ? "dark" : "light")-\(l.rawValue)"
            let s = GlideSettings(); s.values.language = l; s.values.spokenLanguage = l; s.values.appearance = dark ? .dark : .light
            s.costTodayEUR = 0.42; s.onShowLogFile = {}; s.alwaysBlocked = [l == .en ? "Passwords" : "Mots de passe", "1Password"]
            s.values.apps = [.init(bundleID: "f", name: "Finder", rule: .allow), .init(bundleID: "m", name: "Mail", rule: .ask), .init(bundleID: "w", name: "WhatsApp", rule: .block)]
            s.values.routines = [.init(name: l == .en ? "Morning mail" : "Courrier du matin", request: l == .en ? Copy.routineTextPlaceholder.pair.en : Copy.routineTextPlaceholder.pair.fr, dailyAt: 480, steps: 4), .init(name: l == .en ? "Tidy the desktop" : "Ranger le bureau", request: "x", isOn: false)]
            let day = Calendar.current.startOfDay(for: .now)
            s.log = (l == .en ? ["You said: move the invoices on my desktop", "Moved 12 files to Invoices", "Asked before sending an email to Lea Martin", "Email not sent, you said no", "Blocked: 1Password is always off limits"] : ["Vous avez dit\u{00A0}: déplace les factures du bureau", "12 fichiers déplacés vers Invoices", "Accord demandé avant un e-mail à Lea Martin", "E-mail non envoyé, vous avez refusé", "Bloqué\u{00A0}: 1Password est toujours exclu"]).enumerated().map { .init(at: day.addingTimeInterval(Double(34000 + $0.offset * 700)), text: $0.element) }
            s.tasks = (l == .en ? ["find a train from Paris to Lyon on Friday evening: TGV at 18:04 for 45 euros", "message Sam that the meeting moved: Message sent to Sam"] : ["trouve un train Paris Lyon vendredi soir\u{202F}: TGV à 18:04, 45 euros", "écris à Sam que la réunion est déplacée\u{202F}: Message envoyé à Sam"]).map { .init(at: day.addingTimeInterval(52_000), text: $0) }
            for t in SettingsTab.allCases { try await snap("settings-\(t.rawValue)-\(tag)", SettingsView(settings: s, tab: t), dark: dark) }
            try await snap("settings-privacy-tasks-\(tag)", PrivacyPage(s: s, showsTasks: true).padding(Space.three).frame(width: 520, height: 480), dark: dark)
            try await snap("settings-routine-edit-\(tag)", SettingsView(settings: s, tab: .routines, editing: s.values.routines[0]), dark: dark)
            for (n, set) in [("connect", { $0.canSignIn = true; $0.program = .missing }), ("connected", { $0.canSignIn = true; $0.program = .works("2.1.358"); $0.sign = .works; $0.passed = true }), ("start", { $0.program = .missing }), ("key", { $0.program = .works("2.1.211"); $0.keyNote = .typed(.notAKey) }), ("cost", { $0.program = .works("2.1.211"); $0.hasKey = true; $0.link = .failed(.noCredit) }), ("ready", { $0.program = .works("2.1.211"); $0.hasKey = true; $0.link = .works })] as [(String, (WelcomeModel) -> Void)] {
                let m = SetupModel(checker: FakePermissions()), w = WelcomeModel(mac: .fine("Apple silicon, macOS 26.5")); set(w); m.welcome = w
                try await snap("welcome-\(n)-\(tag)", SetupView(model: m, settings: s), dark: dark)
            }
            let own = GlideSettings(s.values); own.ownKey = true; own.costTodayEUR = 0.0312
            try await snap("settings-privacy-own-key-\(tag)", SettingsView(settings: own, tab: .privacy), dark: dark)
            let f = FakePermissions(); f.all = [.accessibility: .allowed, .microphone: .denied]
            try await snap("setup-start-\(tag)", SetupView(model: SetupModel(checker: f), settings: s), dark: dark)
            f.all = [.accessibility: .allowed, .microphone: .allowed, .speech: .allowed]
            try await snap("setup-ready-\(tag)", SetupView(model: SetupModel(checker: f), settings: s), dark: dark)
            let done = SetupModel(checker: f); done.tested = true
            try await snap("setup-tested-\(tag)", SetupView(model: done, settings: s), dark: dark)
        } }
        for dark in [false, true] {
            try await snap("pointer-\(dark ? "dark" : "light")", OverlayShot(dark: dark).frame(width: 720, height: 420), dark: dark)
            let fg = dark ? Color.white : .black
            try await snap("menubar-\(dark ? "dark" : "light")", HStack(spacing: 24) {
                ForEach([false, true, nil], id: \.self) { a in ForEach([18.0, 72.0], id: \.self) { z in Image(nsImage: GlideIcon.menuBar(active: a ?? false, hearing: a == nil)).resizable().renderingMode(.template).foregroundStyle(fg).frame(width: z, height: z) } }
            }.padding(24).background(dark ? Color(hex: 0x2A2723) : Color(hex: 0xEDEBE6)), dark: dark)
        }
        try GlideIcon.png(pixels: 1024).write(to: dir.appendingPathComponent("AppIcon-1024.png")); try GlideIcon.icns().write(to: dir.appendingPathComponent("AppIcon.icns"))
        try await snap("AppIcon-sizes", HStack(spacing: 24) { ForEach([256, 128, 64, 32, 16], id: \.self) { n in Image(decorative: GlideIcon.app(pixels: n * (n > 32 ? 2 : 1)), scale: n > 32 ? 2 : 1) } }.padding(24).background(Color(hex: 0xD9D9D9)), dark: false)
    }
}
/// The moving moments as still pictures: opening, a new step, and the line that bends into the tick.
private struct LineShot: View {
    @Environment(\.ink) private var ink
    var body: some View {
        let rows: [(String, InkHand.Key, InkHand.Key, [Double])] = [
            ("Opening", .init(), .init(kind: .listening), [0, 0.06, 0.1, 0.17, 0.3, 0.6]),
            ("New step", .init(kind: .acting, step: 1), .init(kind: .acting, step: 2), [0, 0.06, 0.14, 0.28, 0.37, 0.5]),
            ("Done", .init(kind: .acting, step: 2), .init(kind: .done, ticks: true), [0, 0.1, 0.2, 0.3, 0.45, 0.65]),
        ]
        Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 24) {
            ForEach(rows, id: \.0) { r in GridRow {
                Text(r.0).font(.hint11).foregroundStyle(ink.muted)
                ForEach(r.3, id: \.self) { t in Canvas { g, _ in InkView.draw(pose(r.1, r.2, t), ink, in: g) }.frame(width: 76, height: 34) }
            } }
        }.padding(32).background(ink.surface)
    }
    private func pose(_ a: InkHand.Key, _ b: InkHand.Key, _ t: Double) -> InkPose {
        let hand = InkHand(), trail = VoiceTrail()
        _ = hand.pose(a, level: 0, trail: trail, now: 0, still: false); _ = hand.pose(a, level: 0, trail: trail, now: 5, still: false)
        for i in 0...Int(t * 30) { trail.hear(0.5 + 0.4 * sin(Double(i))) ; _ = hand.pose(b, level: 0, trail: trail, now: 10 + Double(i) / 30, still: false) }
        return hand.pose(b, level: 0, trail: trail, now: 10 + t, still: false)
    }
}
private struct OverlayShot: NSViewRepresentable {
    let dark: Bool
    func makeNSView(context: Context) -> NSView {
        let v = OverlayView(frame: .init(x: 0, y: 0, width: 720, height: 420)); v.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        v.layer?.backgroundColor = NSColor(hex: dark ? 0x3A3A3C : 0xFFFFFF).cgColor
        let r = PointerGeometry.ring(around: PointerGeometry.cocoa(fromAX: .init(x: 520, y: 70, width: 96, height: 28), mainHeight: 420)), a = CGPoint(x: 360, y: 20)
        v.draw(ring: r, line: PointerGeometry.line(from: a, to: PointerGeometry.entry(from: a, into: r)!), origin: .zero, scale: 2, animated: false); return v
    }
    func updateNSView(_ v: NSView, context: Context) {}
}
