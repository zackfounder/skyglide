import AppKit
import GlideKit
import SwiftUI

public enum Appearance: String, Codable, Sendable, CaseIterable {
    case system, light, dark
    var ns: NSAppearance? { self == .system ? nil : NSAppearance(named: self == .dark ? .darkAqua : .aqua) }
    var scheme: ColorScheme? { self == .system ? nil : self == .dark ? .dark : .light }
}
public enum TalkKey: String, Codable, Sendable, CaseIterable {
    case rightOption, rightCommand, fn
    var copy: Copy { switch self { case .rightOption: .keyRightOption; case .rightCommand: .keyRightCommand; case .fn: .keyFn } }
}
public enum AppRule: String, Codable, Sendable, CaseIterable { case allow, ask, block }
public struct AppSetting: Codable, Sendable, Equatable, Identifiable {
    public var id: String { bundleID }
    public var bundleID: String, name: String, rule: AppRule
    public init(bundleID: String, name: String, rule: AppRule) { self.bundleID = bundleID; self.name = name; self.rule = rule }
}
public struct Routine: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID, name: String, request: String
    /// Minutes after midnight, every day. Nil means only when asked.
    public var dailyAt: Int?
    public var isOn: Bool
    /// How many steps were kept with it. 0: worked out anew each time from its words.
    public var steps = 0
    private enum CodingKeys: String, CodingKey { case id, name, request, dailyAt, isOn }
    public init(id: UUID = UUID(), name: String, request: String, dailyAt: Int? = nil, isOn: Bool = true, steps: Int = 0) { self.id = id; self.name = name; self.request = request; self.dailyAt = dailyAt; self.isOn = isOn; self.steps = steps }
}

/// The lead persists `values` (Codable) from `onChange`, and fills in the live facts below it.
@MainActor @Observable public final class GlideSettings {
    /// The morning brief, the calendar and the learned voice work. Spoken answers are shown once they do.
    nonisolated static let dayReady = true, speaks = true
    public struct Values: Codable, Sendable, Equatable {
        public var language: Language = .en, spokenLanguage: Language = .en, appearance: Appearance = .system
        public var openAtLogin = false, showPointer = true, talkKey: TalkKey = .rightOption, privateMode = false, setupDone = false
        /// The microphone stays on and waits for the name. Only the user turns it on.
        public var listensForName = false
        /// What the user calls it.
        public var callName = "Glide"
        /// An open model on this Mac that thinks instead of Claude. Empty means Claude.
        public var openModel = ""
        /// Reads answers aloud. Off until the user wants it.
        public var speaksAnswers = false
        /// The name only answers the voice that was learned. A convenience, never a permission.
        public var onlyMyVoice = false
        public var usesCalendar = false, countsMail = false
        /// Switched off by hand, so it is never asked about again.
        public var calendarOff = false
        /// The morning brief comes by itself, at `briefAt` minutes after midnight.
        public var briefDaily = !Edition.current.isPublic, briefAt = 480
        public var otherApps: AppRule = .ask, apps: [AppSetting] = [], routines: [Routine] = []
        public init() {}
        /// Missing or unknown keys fall back to the default, so an older file always loads.
        public init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            func get<T: Decodable>(_ k: CodingKeys, _ v: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? v }
            language = get(.language, .en); spokenLanguage = get(.spokenLanguage, .en); appearance = get(.appearance, .system)
            openAtLogin = get(.openAtLogin, false); showPointer = get(.showPointer, true); talkKey = get(.talkKey, .rightOption)
            privateMode = get(.privateMode, false); setupDone = get(.setupDone, false); listensForName = get(.listensForName, false); callName = get(.callName, "Glide")
            openModel = get(.openModel, "")
            speaksAnswers = get(.speaksAnswers, false); onlyMyVoice = get(.onlyMyVoice, false); usesCalendar = get(.usesCalendar, false); countsMail = get(.countsMail, false); calendarOff = get(.calendarOff, false)
            briefDaily = get(.briefDaily, !Edition.current.isPublic); briefAt = min(max(get(.briefAt, 480), 0), 719)
            otherApps = get(.otherApps, .ask); apps = get(.apps, []); routines = get(.routines, [])
        }
    }
    /// One or two plain words, or the usual name.
    public static func name(_ raw: String) -> String {
        let w = raw.split { !$0.isLetter && !$0.isNumber && $0 != "-" && $0 != "'" }.prefix(2).joined(separator: " ").prefix(20)
        return w.filter(\.isLetter).count < 2 ? "Glide" : String(w)
    }
    public var values: Values { didSet { if values != oldValue { onChange?(values) } } }
    @ObservationIgnored public var onChange: ((Values) -> Void)?

    // Live facts, never saved.
    public var costTodayEUR = 0.0
    /// The person pays with an API key of their own. Set in the public copy only.
    public var ownKey = false
    @ObservationIgnored public var onAccount: (() -> Void)?
    public var log: [LogLine] = []
    /// Today's tasks that Skyglide still knows about, newest first.
    public var tasks: [LogLine] = []
    @ObservationIgnored public var onForgetTasks: (() -> Void)?
    /// Apps the safety module always blocks. Shown, not editable.
    public var alwaysBlocked: [String] = []
    @ObservationIgnored public var onShowLogFile: (() -> Void)?
    /// Opens the saved passwords and keys. Set before the window is shown.
    @ObservationIgnored public var onSecrets: (() -> Void)?
    /// The open models on this Mac. Nil when Ollama is not running.
    @ObservationIgnored public var openModels: (() async -> [String]?)?
    /// What the Knowledge page shows.
    public let knowledge = KnowledgeDesk()
    /// The window opens on that page, or goes to it.
    var asksForKnowledge = false
    @ObservationIgnored public var onRunRoutine: ((Routine) -> Void)?
    /// The voice was learned on this Mac. The lead fills it in.
    public var knowsMyVoice = false
    @ObservationIgnored public var onLearnVoice: (() -> Void)?
    @ObservationIgnored public var onBrief: (() -> Void)?
    @ObservationIgnored public var onCheckPermissions: (() -> Void)?

    public struct LogLine: Sendable, Equatable, Identifiable {
        public let id: UUID, at: Date, text: String
        public init(id: UUID = UUID(), at: Date, text: String) { self.id = id; self.at = at; self.text = text }
    }
    public init(_ v: Values = Values()) { values = v }
    public func rule(for bundleID: String) -> AppRule { values.apps.first { $0.bundleID == bundleID }?.rule ?? values.otherApps }
}
