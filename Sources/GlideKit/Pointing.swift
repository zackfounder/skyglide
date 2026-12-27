import CoreGraphics
import Foundation

/// Something done with the real mouse at places in one window: for drawings, icons without a name, sliders, sorting and text to select.
/// What lies at each place was read by the eyes, not said by the model. `what` is the model's own word for it: it can add a question, and only where nothing was read it is also compared with the request.
public struct Pointing: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable { case tap, tap2, tap3, drag, hover }
    public struct Spot: Codable, Sendable, Equatable {
        /// In global screen points, origin at the top left, like every other place.
        public let at: CGPoint
        /// The named control this place was given by, if any.
        public let element: Int?
        /// The words at this very place, and those close around it.
        public let words: [String], near: [String]
        /// A password field lies here.
        public let secret: Bool
        public init(at: CGPoint, element: Int? = nil, words: [String] = [], near: [String] = [], secret: Bool = false) { self.at = at; self.element = element; self.words = words; self.near = near; self.secret = secret }
    }
    /// Under this number the eyes remember how the places looked, so the hands can check them again. Never the look itself.
    public let id: Int, kind: Kind, path: [Spot], what: String
    /// One of several places taken from a single look and used one after another. What stood there may be hidden by now, and nothing new may stand there.
    public let remembered: Bool?
    public init(id: Int = 0, _ kind: Kind, _ path: [Spot], what: String, remembered: Bool? = nil) { self.id = id; self.kind = kind; self.path = path; self.what = what; self.remembered = remembered }
    /// Where something is taken and where it is put down. A tap has one end.
    public var ends: [Spot] { path.count > 1 ? [path[0], path[path.count - 1]] : path }
}
/// How the model names a place: a pixel of the picture it was shown, a control of the latest screen, or a figure that is worked out here from things in the picture.
public enum Aim: Sendable, Equatable { case pixel(CGPoint), element(Int), made(Figure) }
/// The model only says which things it means, roughly. Their exact middles, and what follows from them, are measured in the picture and computed.
public struct Figure: Sendable, Equatable {
    public enum Kind: String, Sendable, CaseIterable { case center, mid, bisect, right }
    public let kind: Kind, points: [CGPoint]
    /// center(P), mid(P;Q), bisect(CORNER;P;Q), right(CORNER;P) or right(CORNER;P;SIDE).
    public init?(_ kind: Kind, _ points: [CGPoint]) {
        let n = switch kind { case .center: 1...1; case .mid: 2...2; case .bisect: 3...3; case .right: 2...3 }
        guard n.contains(points.count) else { return nil }; self.kind = kind; self.points = points
    }
}

/// One picture of one window, small enough to send. It lives in memory only and is never written or logged.
public struct Sight: Sendable {
    public let id: Int, jpeg: Data, width: Int, height: Int, app: AppRef
    /// The colour drawn at a pixel of this picture, such as 22C55E, read from the window itself and not from the smaller copy.
    public var ink: (@Sendable (CGPoint) -> String?)?
    public init(id: Int, jpeg: Data, width: Int, height: Int, app: AppRef) { self.id = id; self.jpeg = jpeg; self.width = width; self.height = height; self.app = app }
}
/// Eyes that can also show the window itself to the model.
public protocol SeeingEyes: Eyes {
    /// Throws, with the reason, for blocked places, in private mode, without the permission, and where a password is asked for.
    func see(_ app: AppRef) async throws -> Sight
    /// Turns what the model named into places on the screen, with what really lies there.
    func aim(_ kind: Pointing.Kind, _ path: [Aim], what: String, sight: Int?, in snapshot: Snapshot) async throws -> Pointing
    /// Drops the last picture.
    func forget()
}
