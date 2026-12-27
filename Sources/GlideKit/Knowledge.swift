import Foundation

// What the user gave Skyglide to know: their notes, an export of their Claude chats, and a few things about themselves. Shared by the brain, the settings page and the app.

/// One thing the user added. Nothing is ever added by itself.
public struct KnowledgeSource: Sendable, Equatable, Identifiable {
    /// Folders and files stay where they are and are read again when they change. An export, an archive and pasted text are read once.
    public enum Kind: String, Sendable, Codable { case folder, file, claude, archive, text
        public var isLinked: Bool { self == .folder || self == .file }
    }
    public enum State: Sendable, Equatable {
        case reading(done: Int, total: Int), ready
        /// The user stopped it, or private mode came on. What was read so far can be used.
        case stopped(done: Int, total: Int)
        /// It is no longer where it was, such as a disk that is not connected. What was read stays.
        case missing
        case failed
    }
    public let id: Int64, kind: Kind, name: String, path: String
    public var notes = 0, state = State.ready, readAt: Date?
    /// Lines that look like a password, a key, a card or an ID number. They are in no index.
    public var leftOut = 0
    /// Files that could not be read, or are of no use here.
    public var skipped = 0
    public init(id: Int64, kind: Kind, name: String, path: String) { self.id = id; self.kind = kind; self.name = name; self.path = path }
}

/// What a short form asks about its user. The order is the order of the page.
public enum AboutKind: String, Codable, Sendable, CaseIterable { case name, email, phone, address, languages, work, people, preferences, other
    /// One answer, or as many as the user likes.
    public var isSingle: Bool { switch self { case .people, .preferences, .other: false; default: true } }
}
public struct AboutItem: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID, kind: AboutKind
    public var text: String
    public init(id: UUID = UUID(), kind: AboutKind, text: String) { self.id = id; self.kind = kind; self.text = text }
}

/// Why something was not added, in words for the user where they are needed.
public enum KnowledgeRefusal: String, Error, Sendable, CaseIterable {
    case privateMode, home, system, hidden, mail, browser, secrets, missing, already, inside, kind, empty, manifest, tooBig, disk
}
public enum AboutRefusal: String, Error, Sendable, CaseIterable { case secret, order, long, disk, privateMode }
