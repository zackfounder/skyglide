import CoreGraphics
import CoreMedia
import Foundation
import GlideKit
import ScreenCaptureKit

/// Where frames of one window come from.
protocol ReflexSource: AnyObject, Sendable {
    var isAllowed: Bool { get }
    /// - Parameter onEnd: macOS or the user ended the picture.
    func start(pid: pid_t, window: CGWindowID, frame: CGRect, onFrame: @escaping @Sendable (ReflexFrame) -> Void, onEnd: @escaping @Sendable () -> Void) async -> Bool
    func stop() async
}

/// A live picture of one window by itself: nothing that lies over it, no other window, no pointer and no sound. macOS sends a frame only when the window has changed.
final class ReflexCamera: NSObject, ReflexSource, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    /// Longest side in pixels. Smaller frames are looked at sooner, and a target worth pressing is still many pixels wide.
    static let longest: CGFloat = 960
    private let queue = DispatchQueue(label: "glide.reflex.frames", qos: .userInteractive), lock = NSLock()
    private var stream: SCStream?, onFrame: (@Sendable (ReflexFrame) -> Void)?, onEnd: (@Sendable () -> Void)?
    var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

    func start(pid: pid_t, window: CGWindowID, frame: CGRect, onFrame: @escaping @Sendable (ReflexFrame) -> Void, onEnd: @escaping @Sendable () -> Void) async -> Bool {
        await stop()
        guard isAllowed, let all = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true), let w = all.windows.first(where: { $0.windowID == window }), w.owningApplication?.processID == pid else { return false }
        let c = SCStreamConfiguration(), k = min(1, Self.longest / max(1, frame.width, frame.height))
        c.width = Int((frame.width * k).rounded()); c.height = Int((frame.height * k).rounded()); c.scalesToFit = true
        c.pixelFormat = kCVPixelFormatType_32BGRA; c.colorSpaceName = CGColorSpace.sRGB
        c.minimumFrameInterval = CMTime(value: 1, timescale: 120); c.queueDepth = 3          // as fast as the screen, and nothing waits in line
        c.showsCursor = false; c.capturesAudio = false; c.ignoreShadowsSingleWindow = true; c.ignoreGlobalClipSingleWindow = true
        if #available(macOS 14.2, *) { c.includeChildWindows = false }
        let s = SCStream(filter: SCContentFilter(desktopIndependentWindow: w), configuration: c, delegate: self)
        lock.withLock { stream = s; self.onFrame = onFrame; self.onEnd = onEnd }
        do { try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue); try await s.startCapture(); return true } catch { await stop(); return false }
    }
    func stop() async {
        let s = lock.withLock { () -> SCStream? in defer { stream = nil; onFrame = nil; onEnd = nil }; return stream }
        try? await s?.stopCapture()
    }
    func stream(_ s: SCStream, didStopWithError error: Error) { lock.withLock { stream === s ? onEnd : nil }?() }

    private static let tick: Double = { var t = mach_timebase_info_data_t(); mach_timebase_info(&t); return Double(t.numer) / Double(t.denom) / 1e6 }()
    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType) {
        let arrived = reflexNow()
        guard type == .screen, let send = lock.withLock({ stream === s ? onFrame : nil }), let info = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              (info[.status] as? Int).flatMap(SCFrameStatus.init) == .complete, let px = CMSampleBufferGetImageBuffer(b) else { return }
        let shown = (info[.displayTime] as? UInt64).map { Double($0) * Self.tick } ?? arrived
        CVPixelBufferLockBaseAddress(px, .readOnly); defer { CVPixelBufferUnlockBaseAddress(px, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(px) else { return }
        let w = CVPixelBufferGetWidth(px), h = CVPixelBufferGetHeight(px), step = CVPixelBufferGetBytesPerRow(px)
        // Copied, so that the stream gets its buffer back at once.
        send(ReflexFrame(width: w, height: h, shown: shown, arrived: arrived) { d in for y in 0..<h { memcpy(d + y * w * 4, base + y * step, w * 4) } })
    }
}
