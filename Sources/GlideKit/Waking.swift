import Foundation

/// Eyes that notice by themselves when a window changes, so that nobody has to look again and again.
public protocol WakingEyes: Eyes {
    /// Comes back as soon as the window probably differs from the last look, and after that many milliseconds at the latest. It says nothing about what is new: look again.
    /// - Parameter naming: the name that is waited for. On a web page changes without it are then left alone until the time is over.
    func change(in app: AppRef, within ms: Double, naming: String?) async
}
