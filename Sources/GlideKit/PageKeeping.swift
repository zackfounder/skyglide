import Foundation

/// A page as it was made: the same blocks of data the page draws, so bringing it back goes the same way as making it.
public struct KeptPage: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID, asked: String, language: Language, at: Date
    public var blocks: [String], note: String?
    /// The apps it was made from, by bundle ID. A page goes when one of them is blocked later.
    public var apps: [String]
    public init(id: UUID = UUID(), asked: String, language: Language, at: Date = Date(), blocks: [String] = [], note: String? = nil, apps: [String] = []) { self.id = id; self.asked = asked; self.language = language; self.at = at; self.blocks = blocks; self.note = note; self.apps = apps }
}
/// Is told what the page window draws, in order. It decides by itself what to keep.
public protocol PageKeeping: AnyObject, Sendable { func began(_ title: String, _ l: Language); func drew(_ block: String); func finished(_ note: String?) }
