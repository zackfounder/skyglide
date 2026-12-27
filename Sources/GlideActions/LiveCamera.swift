import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit

/// A camera that can stay on for a moment, so that the next picture is there at once and a change is noticed without asking.
protocol WarmCamera: Camera {
    /// Stays on for this window while it is used. Called again, it only goes on.
    func warm(pid: pid_t, frame: CGRect)
    /// When the window last looked different, by `reflexNow`. Nil while the camera is not on for that app.
    func changedAt(_ pid: pid_t) -> Double?
    func cool()
}

/// The ordinary camera, plus a live picture of one window while a task waits for something in it.
/// Nothing but the newest frame is kept, in memory. Without use it goes off by itself.
final class LiveCamera: NSObject, WarmCamera, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    /// Seconds it stays on after the last use.
    static let lease = 1.5
    private struct On { let pid: pid_t, place: WindowCamera.Place, id: UUID; var stream: SCStream?, frame: CVPixelBuffer?, seen = 0.0, changed = 0.0, used = reflexNow() }
    private let shots = WindowCamera(), lock = NSLock(), queue = DispatchQueue(label: "glide.live", qos: .userInteractive)
    private var on: On?

    var isAllowed: Bool { shots.isAllowed }
    var isWarm: Bool { lock.withLock { on != nil } }
    func changedAt(_ pid: pid_t) -> Double? { lock.withLock { on?.pid == pid && on?.frame != nil ? on?.changed : nil } }

    func warm(pid: pid_t, frame: CGRect) {
        guard isAllowed, let place = WindowCamera.windows(of: pid).first(where: { WindowCamera.isSame($0.bounds, frame) }) else { return cool() }
        if lock.withLock({ () -> Bool in guard on?.pid == pid, on?.place == place else { return false }; on?.used = reflexNow(); return true }) { return }
        cool()
        let id = UUID(); lock.withLock { on = On(pid: pid, place: place, id: id) }
        Task { await self.start(pid, place, id) }
        watch(id)
    }
    private func start(_ pid: pid_t, _ place: WindowCamera.Place, _ id: UUID) async {
        guard let (f, c) = await shots.setup(place, pid) else { return end(id) }
        c.pixelFormat = kCVPixelFormatType_32BGRA; c.colorSpaceName = CGColorSpace.sRGB; c.queueDepth = 4
        c.minimumFrameInterval = CMTime(value: 1, timescale: c.width * c.height > 4_000_000 ? 30 : 60)
        let s = SCStream(filter: f, configuration: c, delegate: self)
        // Off again while it was being set up.
        guard lock.withLock({ () -> Bool in guard on?.id == id else { return false }; on?.stream = s; return true }) else { return }
        do { try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue); try await s.startCapture() } catch { return end(id) }
        if lock.withLock({ on?.id != id }) { try? await s.stopCapture() }
    }
    private func watch(_ id: UUID) {
        queue.asyncAfter(deadline: .now() + Self.lease / 3) { [weak self] in
            guard let self, let used = self.lock.withLock({ self.on?.id == id ? self.on?.used : nil }) else { return }
            if reflexNow() - used > Self.lease * 1000 { self.end(id) } else { self.watch(id) }
        }
    }
    func cool() { if let id = lock.withLock({ on?.id }) { end(id) } }
    private func end(_ id: UUID) {
        guard let s = lock.withLock({ () -> SCStream?? in guard on?.id == id else { return nil }; defer { on = nil }; return .some(on?.stream) }) else { return }
        if let s { Task { try? await s.stopCapture() } }
    }
    func stream(_ s: SCStream, didStopWithError error: Error) { if let id = lock.withLock({ on?.stream === s ? on?.id : nil }) { end(id) } }

    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let info = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first, let status = (info[.status] as? Int).flatMap(SCFrameStatus.init) else { return }
        // When it was on the screen, not when it came: what is asked for later must not be answered with an older frame.
        let shown = (info[.displayTime] as? UInt64).map { Double($0) * Self.tick } ?? reflexNow()
        if status == .idle { return lock.withLock { if on?.stream === s, on?.frame != nil { on?.seen = shown } } }      // nothing has changed, so the last frame still holds
        guard status == .complete, let px = CMSampleBufferGetImageBuffer(b) else { return }
        guard let old = lock.withLock({ on?.stream === s ? .some(on?.frame) : nil }) else { return }
        // Frames come even while the window is still, so they are compared.
        let same = old.map { Self.isSame($0, px) } ?? false
        lock.withLock { guard on?.stream === s else { return }; on?.frame = px; on?.seen = shown; if !same { on?.changed = shown } }
    }
    private static let tick: Double = { var t = mach_timebase_info_data_t(); mach_timebase_info(&t); return Double(t.numer) / Double(t.denom) / 1e6 }()
    static func isSame(_ a: CVPixelBuffer, _ b: CVPixelBuffer) -> Bool {
        let w = CVPixelBufferGetWidth(a), h = CVPixelBufferGetHeight(a)
        guard w == CVPixelBufferGetWidth(b), h == CVPixelBufferGetHeight(b) else { return false }
        CVPixelBufferLockBaseAddress(a, .readOnly); CVPixelBufferLockBaseAddress(b, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(a, .readOnly); CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        guard let x = CVPixelBufferGetBaseAddress(a), let y = CVPixelBufferGetBaseAddress(b) else { return false }
        let i = CVPixelBufferGetBytesPerRow(a), j = CVPixelBufferGetBytesPerRow(b)
        var n = 0; PartRead.rows(x, i, y, j, w, h) { _, _ in n += 1; return n >= PartRead.thin }
        return n < PartRead.thin
    }
    static func image(_ px: CVPixelBuffer) -> CGImage? {
        CVPixelBufferLockBaseAddress(px, .readOnly); defer { CVPixelBufferUnlockBaseAddress(px, .readOnly) }
        let w = CVPixelBufferGetWidth(px), h = CVPixelBufferGetHeight(px)
        // makeImage copies, so the frame goes back to the stream.
        return CGContext(data: CVPixelBufferGetBaseAddress(px), width: w, height: h, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(px), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                         bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage()
    }

    /// A live frame counts only when it was on the screen after the question. When none comes in a few frames' time, an ordinary picture is taken.
    func take(pid: pid_t, frame: CGRect) async -> WindowPicture? {
        let asked = reflexNow()
        while let o = lock.withLock({ () -> On? in on?.used = asked; return on }), o.pid == pid, WindowCamera.isSame(o.place.bounds, frame), o.frame != nil, reflexNow() - asked < 60 {
            if o.seen >= asked, let px = o.frame, let i = Self.image(px) {
                // A window that moved or closed meanwhile would put every text in the wrong place.
                guard WindowCamera.windows(of: pid).contains(o.place) else { cool(); return nil }
                return WindowPicture(image: i, frame: o.place.bounds, window: o.place.id, live: true)
            }
            try? await Task.sleep(nanoseconds: 2_000_000)
        }
        return await shots.take(pid: pid, frame: frame)
    }
    func window(pid: pid_t, frame: CGRect) -> CGWindowID? { shots.window(pid: pid, frame: frame) }
}
