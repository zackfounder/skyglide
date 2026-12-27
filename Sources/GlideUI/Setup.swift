import AppKit
import ApplicationServices
import AVFoundation
import GlideKit
import Speech
import SwiftUI

public enum Permission: String, CaseIterable, Sendable, Identifiable {
    case accessibility, microphone, speech, screenRecording
    public var id: String { rawValue }
    var required: Bool { self != .screenRecording }
    var title: Copy { switch self { case .accessibility: .access; case .microphone: .mic; case .speech: .speech; case .screenRecording: .screen } }
    var why: Copy { switch self { case .accessibility: .accessWhy; case .microphone: .micWhy; case .speech: .speechWhy; case .screenRecording: .screenWhy } }
    /// The matching page in System Settings.
    var pane: URL {
        let k = switch self { case .accessibility: "Accessibility"; case .microphone: "Microphone"; case .speech: "SpeechRecognition"; case .screenRecording: "ScreenCapture" }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(k)")!
    }
}
public enum PermissionStatus: Sendable, Equatable { case allowed, notAsked, denied }
@MainActor public protocol PermissionChecking: AnyObject {
    func status(_ p: Permission) -> PermissionStatus
    /// Shows the system question, or opens System Settings when macOS will not ask again.
    func request(_ p: Permission)
}

@MainActor public final class SystemPermissions: PermissionChecking {
    private var asked: Set<Permission> = []
    public init() {}
    public func status(_ p: Permission) -> PermissionStatus {
        switch p {
        case .accessibility: AXIsProcessTrusted() ? .allowed : asked.contains(p) ? .denied : .notAsked
        case .screenRecording: CGPreflightScreenCaptureAccess() ? .allowed : asked.contains(p) ? .denied : .notAsked
        case .microphone: switch AVCaptureDevice.authorizationStatus(for: .audio) { case .authorized: .allowed; case .notDetermined: .notAsked; default: .denied }
        case .speech: switch SFSpeechRecognizer.authorizationStatus() { case .authorized: .allowed; case .notDetermined: .notAsked; default: .denied }
        }
    }
    public func request(_ p: Permission) {
        guard status(p) == .notAsked else { NSWorkspace.shared.open(p.pane); return }
        asked.insert(p)
        func explained(_ key: String) -> Bool { Bundle.main.object(forInfoDictionaryKey: key) != nil } // macOS ends an app that asks without a reason
        switch p {
        case .accessibility: _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        case .screenRecording: CGRequestScreenCaptureAccess()
        case .microphone: if explained("NSMicrophoneUsageDescription") { AVCaptureDevice.requestAccess(for: .audio) { _ in } }
        case .speech: if explained("NSSpeechRecognitionUsageDescription") { SFSpeechRecognizer.requestAuthorization { _ in } }
        }
    }
}

@MainActor @Observable public final class SetupModel {
    public private(set) var status: [Permission: PermissionStatus] = [:]
    /// Set by the app when the first command has worked.
    public var tested = false
    @ObservationIgnored let checker: PermissionChecking
    @ObservationIgnored public var onTest: (String) -> Void = { _ in }
    @ObservationIgnored public var onFinish: () -> Void = {}
    /// Set in the public copy only: the page before this one.
    public var welcome: WelcomeModel?
    public init(checker: PermissionChecking) { self.checker = checker; refresh() }
    public func refresh() { for p in Permission.allCases { let s = checker.status(p); if status[p] != s { status[p] = s } } }
    public var ready: Bool { Permission.allCases.allSatisfy { !$0.required || status[$0] == .allowed } }
    /// The one row that gets the main button.
    var next: Permission? { Permission.allCases.first { $0.required && status[$0] != .allowed } }
}

struct SetupView: View {
    let model: SetupModel, settings: GlideSettings
    @Environment(\.ink) private var ink
    var body: some View {
        let l = settings.values.language
        if let w = model.welcome, !w.passed {
            Page(settings: settings) { ScrollView { WelcomeView(m: w, settings: settings).padding(.horizontal, Space.four).padding(.top, 28).padding(.bottom, Space.three) }.scrollBounceBehavior(.basedOnSize) }
                .frame(width: 600, height: 712).task { w.onCheck() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in if !w.done(.program) { w.onCheck() } }     // back from installing it
        } else { permissions(l) }
    }
    private func permissions(_ l: Language) -> some View {
        Page(settings: settings) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Copy.setupTitle(l)).font(.title).accessibilityAddTraits(.isHeader)
                Text(Copy.setupIntro(l)).font(.body13).foregroundStyle(ink.muted).fixedSize(horizontal: false, vertical: true).padding(.top, Space.half).padding(.bottom, Space.one)
                SettingRow(Copy.callName(l), Copy.callNameWhy(l)) { NameField(s: settings) }
                ForEach(Permission.allCases) { p in
                    PermissionRow(p: p, status: model.status[p] ?? .notAsked, main: model.next == p, l: l) { model.checker.request(p); model.refresh() }
                }
                TryIt(model: model, key: settings.values.talkKey, l: l).padding(.top, Space.three)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.four).padding(.top, 28).padding(.bottom, Space.three)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: 600, height: 592)
        .task { while !Task.isCancelled { model.refresh(); try? await Task.sleep(for: .seconds(1)) } } // live while the window is open
    }
}

private struct PermissionRow: View {
    let p: Permission, status: PermissionStatus, main: Bool, l: Language, ask: () -> Void
    @Environment(\.ink) private var ink
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.two) {
                StatusRing(status: status)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Space.one) {
                        Text(p.title(l)).font(.strong13)
                        if !p.required { Text(Copy.optional(l)).font(.body13).foregroundStyle(ink.muted) }
                    }
                    Text(p.why(l)).font(.body13).foregroundStyle(ink.muted).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine).accessibilityValue((status == .allowed ? Copy.allowed : status == .denied ? .turnedOff : .notYet)(l))
                if status == .allowed { Text(Copy.allowed(l)).font(.body13).foregroundStyle(ink.muted).accessibilityHidden(true) } else {
                    Button((status == .denied ? Copy.openSettings : .allow)(l), action: ask).buttonStyle(QuietButton(main: main)).fixedSize()
                        .accessibilityLabel("\((status == .denied ? Copy.openSettings : .allow)(l)), \(p.title(l))")
                }
            }.frame(minHeight: 40).padding(.vertical, 12)
            Rule()
        }
    }
}

/// The ring from the ink line: open until allowed, then closed with a check.
struct StatusRing: View {
    let status: PermissionStatus
    @Environment(\.ink) private var ink
    var body: some View {
        ZStack {
            Circle().stroke(status == .allowed ? ink.text : ink.edge, style: StrokeStyle(lineWidth: 1.5, dash: status == .denied ? [3, 3] : []))
            if status == .allowed { Image(systemName: "checkmark").font(.system(size: 9, weight: .medium)) }
        }.frame(width: 18, height: 18).accessibilityHidden(true)
    }
}

private struct TryIt: View {
    let model: SetupModel, key: TalkKey, l: Language
    @Environment(\.ink) private var ink
    var body: some View {
        VStack(alignment: .leading, spacing: Space.half) {
            Text(Copy.tryTitle(l)).font(.heading).accessibilityAddTraits(.isHeader)
            Text(!model.ready ? Copy.tryLocked(l) : model.tested ? Copy.tryHeard(l) : String(format: Copy.trySay(l), key.phrase(l)))
                .font(.body13).foregroundStyle(model.ready ? ink.text : ink.muted)
            if model.ready {
                HStack(spacing: Space.one) {
                    if !model.tested { Button(Copy.tryType(l)) { model.onTest(Copy.tryPhrase(l)) }.buttonStyle(QuietButton(main: true)) }
                    Button(Copy.finish(l)) { model.onFinish() }.buttonStyle(QuietButton(main: model.tested))
                }.padding(.top, 12)
            }
        }
    }
}
extension TalkKey {
    /// Inside a sentence.
    func phrase(_ l: Language) -> String {
        guard l == .fr else { return self == .fn ? "the Globe key" : copy(l) }
        return switch self { case .rightOption: "la touche Option droite"; case .rightCommand: "la touche Commande droite"; case .fn: "la touche Globe" }
    }
}
