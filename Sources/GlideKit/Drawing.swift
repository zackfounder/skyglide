import CoreGraphics

/// One free stroke of the pen over the user's screen, not tied to a control to press. Places are those of controls that were really read,
/// in the same space as `ScreenMark`. A presenter that cannot draw does nothing.
public struct ScreenStroke: Sendable, Equatable {
    public enum Shape: String, Sendable, CaseIterable { case ring, arrow, underline, aside }
    public let shape: Shape, label: String, rect: CGRect
    /// Where an arrow ends.
    public let to: CGRect?
    public init(_ shape: Shape, _ rect: CGRect, to: CGRect? = nil, label: String = "") { self.shape = shape; self.rect = rect; self.to = to; self.label = label }
}
/// A presenter that can draw free strokes. `clearMarks` takes them away too.
@MainActor public protocol Sketching: AnyObject { func draw(_ strokes: [ScreenStroke]) }
public extension StatePresenter { func sketch(_ strokes: [ScreenStroke]) { (self as? Sketching)?.draw(strokes) } }

/// A page that can also open small, beside the window it explains. The numbers of its steps are the numbers of the marks.
public protocol SheetShowing: PageShowing {
    /// Closes the small sheet. A full page stays: it is the user's to close.
    func putAway() async
    /// The app whose window is explained. Over any other app the sheet is not shown.
    func belongs(to pid: Int32) async
    /// False once the user has closed it, or when there was no room for it. Then nobody needs to write it.
    func wanted() async -> Bool
}
public extension SheetShowing {
    func belongs(to pid: Int32) async {}
    func wanted() async -> Bool { true }
}
