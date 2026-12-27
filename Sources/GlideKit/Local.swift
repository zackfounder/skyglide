import Foundation

// Shared contract for what Skyglide answers by itself, with no AI and without touching another app. Only the lead edits this file.

/// What a local skill gives back. `text` is one or two short sentences for the pill.
public struct LocalAnswer: Sendable, Equatable {
    public var text: String
    /// Said aloud instead of `text` when spoken answers are on. Nil: the same words.
    public var spoken: String?
    /// Blocks for an illustrated page, in the same JSON the page writer uses. Empty: no page.
    public var title = "", blocks: [String] = []
    /// False when it could not be done. The text then says why.
    public var ok = true
    public init(_ text: String, spoken: String? = nil, title: String = "", blocks: [String] = [], ok: Bool = true) {
        self.text = text; self.spoken = spoken; self.title = title; self.blocks = blocks; self.ok = ok
    }
}
/// Takes a whole request only when it is certain what is meant. Nil costs nothing and lets the agent have it, so every doubt is a nil.
/// Never asked for requests that come from a Claude chat. Saying no must take under a millisecond.
public protocol LocalSkill: AnyObject, Sendable { func answer(_ request: Request) async -> LocalAnswer? }

/// One entry of the user's day.
public struct DayEvent: Sendable, Equatable {
    public let title: String, start: Date, end: Date, allDay: Bool, place: String
    public init(title: String, start: Date, end: Date, allDay: Bool = false, place: String = "") { self.title = title; self.start = start; self.end = end; self.allDay = allDay; self.place = place }
}
/// The calendar and the mail of this Mac, read only. Nil means switched off or no permission, which is not the same as nothing there.
public protocol DaySource: Sendable {
    func events(from: Date, to: Date) async -> [DayEvent]?
    func unreadMail() async -> Int?
}
public struct NoDay: DaySource { public init() {}; public func events(from: Date, to: Date) async -> [DayEvent]? { nil }; public func unreadMail() async -> Int? { nil } }

/// Reads answers aloud. Off unless the user switches it on.
public protocol Speaking: AnyObject, Sendable { func say(_ text: String, language: Language); func hush() }

/// A skill whose last deed can be taken back, such as an event it added or a volume it changed.
public protocol UndoableSkill: LocalSkill {
    var canUndo: Bool { get }
    func undoLast(_ l: Language) async -> LocalAnswer?
}
