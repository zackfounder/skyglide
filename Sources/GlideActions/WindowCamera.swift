import CoreGraphics
import CryptoKit
import Foundation
import ScreenCaptureKit

/// One picture of one window. It lives in memory while it is being read and is never written or logged. Only `PictureEyes.see` makes a small copy that is sent.
struct WindowPicture: @unchecked Sendable {
    let image: CGImage
    /// What the picture covers, in global screen points with the origin at the top left. Any scale and any screen: the picture always fills it exactly.
    let frame: CGRect
    let window: CGWindowID
    /// From the camera that stays on while a task waits. macOS draws those a little differently.
    let live: Bool
    private let bytes: CFData?

    init(image: CGImage, frame: CGRect, window: CGWindowID, live: Bool = false) { self.image = image; self.frame = frame; self.window = window; self.live = live; bytes = image.dataProvider?.data }

    /// From a place in the picture, 0 to 1 from its top left corner, to the screen.
    func onScreen(_ box: CGRect) -> CGRect {
        CGRect(x: frame.minX + box.minX * frame.width, y: frame.minY + box.minY * frame.height, width: box.width * frame.width, height: box.height * frame.height)
    }
    /// From the screen to a place in the picture.
    func inPicture(_ r: CGRect) -> CGRect {
        CGRect(x: (r.minX - frame.minX) / frame.width, y: (r.minY - frame.minY) / frame.height, width: r.width / frame.width, height: r.height / frame.height).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }
    func withBytes<T>(_ f: (UnsafePointer<UInt8>, Int) -> T) -> T? { bytes.flatMap { b in CFDataGetBytePtr(b).map { f($0, CFDataGetLength(b)) } } }
    func pixels(_ box: CGRect) -> CGRect {
        CGRect(x: box.minX * CGFloat(image.width), y: box.minY * CGFloat(image.height), width: box.width * CGFloat(image.width), height: box.height * CGFloat(image.height))
            .integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
    /// The same only when every pixel of that part is the same. All pixels count, so one changed digit is never overlooked. Nil when they cannot be read.
    func print(_ box: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)) -> Data? {
        guard let bytes, let p = CFDataGetBytePtr(bytes) else { return nil }
        let r = pixels(box), size = image.bitsPerPixel / 8, step = image.bytesPerRow
        guard !r.isEmpty, size > 0, CFDataGetLength(bytes) >= (Int(r.maxY) - 1) * step + Int(r.maxX) * size else { return nil }
        var h = SHA256()
        withUnsafeBytes(of: (image.width, image.height)) { h.update(bufferPointer: $0) }
        for y in Int(r.minY)..<Int(r.maxY) { h.update(bufferPointer: UnsafeRawBufferPointer(start: p + y * step + Int(r.minX) * size, count: Int(r.width) * size)) }
        return Data(h.finalize())
    }
}

protocol Camera: AnyObject, Sendable {
    /// Whether macOS already allows it. Asking for the permission is not done here, ever.
    var isAllowed: Bool { get }
    /// The window of that app with exactly this frame, by itself: whatever lies over it is not in the picture.
    func take(pid: pid_t, frame: CGRect) async -> WindowPicture?
    /// The number of that window. Needs no permission.
    func window(pid: pid_t, frame: CGRect) -> CGWindowID?
}
extension Camera { func window(pid: pid_t, frame: CGRect) -> CGWindowID? { WindowCamera.windows(of: pid, all: true).first { WindowCamera.isSame($0.bounds, frame) }?.id } }

final class WindowCamera: Camera, @unchecked Sendable {
    private struct Lens { let pid: pid_t, size: CGSize, filter: SCContentFilter }
    private let lock = NSLock()
    private var lenses: [CGWindowID: Lens] = [:]
    /// Longest side of a picture in pixels. More only costs time.
    static let longest: CGFloat = 3200

    var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

    struct Place: Equatable { let id: CGWindowID, bounds: CGRect }
    /// Windows of one app on the current Space, front to back. Reads owner, number, place and whether the app lets others see it.
    /// - Parameter all: also those the app keeps out of pictures. They still catch a click.
    static func windows(of pid: pid_t, all everything: Bool = false) -> [Place] {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return all.compactMap { w in
            guard (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid, let n = (w[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  (w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 > (everything ? 0 : 0.05), everything || (w[kCGWindowSharingState as String] as? NSNumber)?.intValue != 0,
                  let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return nil }
            return Place(id: n, bounds: r)
        }
    }
    static func isSame(_ a: CGRect, _ b: CGRect) -> Bool { abs(a.minX - b.minX) <= 2 && abs(a.minY - b.minY) <= 2 && abs(a.width - b.width) <= 2 && abs(a.height - b.height) <= 2 }

    func take(pid: pid_t, frame: CGRect) async -> WindowPicture? {
        guard isAllowed, let place = Self.windows(of: pid).first(where: { Self.isSame($0.bounds, frame) }) else { return nil }
        let shot = await within(2) { () -> WindowPicture? in
            guard let (f, c) = await self.setup(place, pid) else { return nil }
            guard let image = try? await SCScreenshotManager.captureImage(contentFilter: f, configuration: c) else { self.forget(place.id); return nil }
            return WindowPicture(image: image, frame: place.bounds, window: place.id)
        }
        // A window that moved or closed meanwhile would put every text in the wrong place.
        guard let shot, Self.windows(of: pid).contains(place) else { return nil }
        return shot
    }
    /// One window by itself, the same for one picture and for a live one.
    func setup(_ place: Place, _ pid: pid_t) async -> (SCContentFilter, SCStreamConfiguration)? {
        guard let lens = await self.lens(place, pid) else { return nil }
        let c = SCStreamConfiguration(), f = lens.filter, scale = CGFloat(f.pointPixelScale), k = min(1, Self.longest / max(1, max(place.bounds.width, place.bounds.height) * scale))
        c.width = Int((place.bounds.width * scale * k).rounded()); c.height = Int((place.bounds.height * scale * k).rounded())
        c.scalesToFit = true; c.showsCursor = false; c.capturesAudio = false; c.captureResolution = .best
        c.ignoreShadowsSingleWindow = true; c.ignoreGlobalClipSingleWindow = true          // the window and nothing around it, also where it hangs over the edge of the screen
        if #available(macOS 14.2, *) { c.includeChildWindows = false }          // on by default: a panel of the app would be in the picture, and could stretch it
        return (f, c)
    }
    private func forget(_ id: CGWindowID) { lock.withLock { lenses[id] = nil } }
    /// Finding the window is the slow half, so it is remembered while the window keeps its owner and its size.
    private func lens(_ p: Place, _ pid: pid_t) async -> Lens? {
        if let l = lock.withLock({ lenses[p.id] }), l.pid == pid, l.size == p.bounds.size { return l }
        guard let all = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true),
              let w = all.windows.first(where: { $0.windowID == p.id }), w.owningApplication?.processID == pid else { return nil }
        let l = Lens(pid: pid, size: p.bounds.size, filter: SCContentFilter(desktopIndependentWindow: w))
        lock.withLock { if lenses.count > 8 { lenses = [:] }; lenses[p.id] = l }
        return l
    }
}

private final class Once<T>: @unchecked Sendable {
    let lock = NSLock(); var c: CheckedContinuation<T?, Never>?
    init(_ c: CheckedContinuation<T?, Never>) { self.c = c }
    func give(_ v: T?) { lock.withLock { defer { c = nil }; return c }?.resume(returning: v) }
}
/// Nil when the time is over. The work may still end later, its answer is then dropped.
private func within<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async -> T?) async -> T? {
    return await withCheckedContinuation { c in
        let once = Once(c)
        Task { once.give(await work()) }
        Task { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)); once.give(nil) }
    }
}
