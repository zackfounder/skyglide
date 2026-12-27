/// Words that were read from a picture of a window, because the app does not say what it shows.
/// Nobody knows whether such a text is a button, a title or an advert, so no rule may treat it as a known kind of control.
extension ScreenElement {
    public static let pictureRole = "picturetext"
    public var isFromPicture: Bool { role == Self.pictureRole }
}
