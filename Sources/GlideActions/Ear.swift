import AVFoundation
import CoreMedia
import Foundation
import GlideKit
import ScreenCaptureKit

/// Where the sound of one app comes from.
protocol SoundSource: AnyObject, Sendable {
    func start(pid: pid_t, window: CGWindowID, onSound: @escaping @Sendable (SoundPiece) -> Void, onEnd: @escaping @Sendable () -> Void) async -> Bool
    func stop() async
}

/// The sound one app plays, through ScreenCaptureKit, under the Screen Recording permission that watching a window needs already. No microphone.
/// macOS hands sound out for a whole app, never for one window: in a browser that is every tab that plays.
final class AppSound: NSObject, SoundSource, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "glide.ear", qos: .userInteractive), lock = NSLock()
    private var stream: SCStream?, onSound: (@Sendable (SoundPiece) -> Void)?, onEnd: (@Sendable () -> Void)?

    func start(pid: pid_t, window: CGWindowID, onSound: @escaping @Sendable (SoundPiece) -> Void, onEnd: @escaping @Sendable () -> Void) async -> Bool {
        await stop()
        guard CGPreflightScreenCaptureAccess(), let all = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true), let w = all.windows.first(where: { $0.windowID == window }), w.owningApplication?.processID == pid else { return false }
        let c = SCStreamConfiguration()
        c.capturesAudio = true; c.excludesCurrentProcessAudio = true; c.sampleRate = 48_000; c.channelCount = 1
        // A picture always comes along. As small and as rare as it can be, and nobody takes it.
        c.width = 2; c.height = 2; c.minimumFrameInterval = CMTime(value: 1, timescale: 1); c.showsCursor = false
        let s = SCStream(filter: SCContentFilter(desktopIndependentWindow: w), configuration: c, delegate: self)
        lock.withLock { stream = s; self.onSound = onSound; self.onEnd = onEnd }
        do { try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue); try await s.startCapture(); return true } catch { await stop(); return false }
    }
    func stop() async {
        let s = lock.withLock { () -> SCStream? in defer { stream = nil; onSound = nil; onEnd = nil }; return stream }
        try? await s?.stopCapture()
    }
    func stream(_ s: SCStream, didStopWithError error: Error) { lock.withLock { stream === s ? onEnd : nil }?() }
    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType) {
        let now = reflexNow()
        guard type == .audio, let send = lock.withLock({ stream === s ? onSound : nil }), let (v, rate) = Self.samples(b), !v.isEmpty else { return }
        send(SoundPiece(samples: v, rate: rate, at: now - Double(v.count) / rate * 1000))
    }
    /// One channel, whichever way macOS packed it.
    static func samples(_ b: CMSampleBuffer) -> ([Float], Double)? {
        guard let d = b.formatDescription, let a = d.audioStreamBasicDescription, a.mFormatFlags & kAudioFormatFlagIsFloat != 0, a.mBitsPerChannel == 32, a.mSampleRate > 0 else { return nil }
        let out = try? b.withAudioBufferList { list, _ -> [Float] in
            guard let first = list.first else { return [] }
            let each = max(1, Int(first.mNumberChannels)), n = Int(first.mDataByteSize) / 4 / each; var out = [Float](repeating: 0, count: n)
            for l in list { guard let p = l.mData?.assumingMemoryBound(to: Float.self), Int(l.mDataByteSize) / 4 / each >= n else { continue }; for i in 0..<n { for k in 0..<each { out[i] += p[i * each + k] } } }
            let all = Float(each * list.count); return out.map { $0 / all }
        }
        return out.map { ($0, a.mSampleRate) }
    }
}

/// Listens to one app while a game or a test is played. Everything stays in memory and goes when it closes.
public final class Ear: @unchecked Sendable {
    private let source: any SoundSource, reader: SoundReader, isBusy: @Sendable () -> Bool, lock = NSLock()
    private var _log: HeardLog?, feed: AsyncStream<SoundPiece>.Continuation?, tasks: [Task<Void, Never>] = [], _pid: pid_t = 0, turn = 0
    var checkEvery = 1.0
    public var log: HeardLog? { lock.withLock { _log } }
    var pid: pid_t { lock.withLock { _pid } }

    /// - Parameter isBusy: another app uses the microphone. That may be a call, and other people are never listened to.
    public convenience init(reader: @escaping SoundReader, isBusy: @escaping @Sendable () -> Bool) { self.init(source: AppSound(), reader: reader, isBusy: isBusy) }
    init(source: any SoundSource, reader: @escaping SoundReader, isBusy: @escaping @Sendable () -> Bool) { self.source = source; self.reader = reader; self.isBusy = isBusy }

    static let call = "Another app uses the microphone, which may be a call, so the sound is not listened to."
    /// - Parameter still: asked about once a second. Any reason closes it.
    func open(pid: pid_t, window: CGWindowID, language: Language, still: @escaping @Sendable () async -> String?) async -> String? {
        if isBusy() { return Self.call }
        await close()
        let log = HeardLog(), (pieces, feed) = AsyncStream.makeStream(of: SoundPiece.self, bufferingPolicy: .bufferingNewest(400))
        let mine = lock.withLock { turn += 1; return turn }
        guard await source.start(pid: pid, window: window, onSound: { log.listen($0); feed.yield($0) }, onEnd: { [weak self] in Task { await self?.close(mine) } }) else { feed.finish(); return "The sound of this app cannot be listened to." }
        let isMine = lock.withLock { () -> Bool in guard turn == mine else { return false }; _log = log; self.feed = feed; _pid = pid; return true }
        guard isMine else { feed.finish(); await source.stop(); return "Stopped." }
        let words = Task { [reader] in await reader(pieces, language) { log.hear($0, at: reflexNow()) } }
        let watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64((self?.checkEvery ?? 1) * 1e9))
                guard !Task.isCancelled, let self else { return }
                if self.isBusy() { return await self.close(mine) }
                if await still() != nil { return await self.close(mine) }
            }
        }
        lock.withLock { if turn == mine { tasks = [words, watch] } else { words.cancel(); watch.cancel() } }
        return nil
    }
    public func close() async { await close(nil) }
    private func close(_ only: Int?) async {
        let (t, had) = lock.withLock { () -> ([Task<Void, Never>], Bool) in
            guard only == nil || only == turn else { return ([], false) }
            defer { tasks = []; feed = nil; _log = nil; _pid = 0; turn += 1 }; feed?.finish(); return (tasks, true)
        }
        guard had else { return }
        t.forEach { $0.cancel() }; await source.stop()
    }
}

/// The ordinary eyes with the web page taken out: its controls and words are left to the picture, as for a page drawn on a canvas.
/// For tests whose rules allow only what a person sees. A page that asks for a password still counts as one, and what lies under a click is still asked before it.
public final class BareEyes: Surveying, @unchecked Sendable {
    private let ax: any Surveying, mayPicture: @Sendable (Snapshot) -> Bool
    public convenience init(_ eyes: AXEyes, mayPicture: @escaping @Sendable (Snapshot) -> Bool) { self.init(ax: eyes, mayPicture: mayPicture) }
    init(ax: any Surveying, mayPicture: @escaping @Sendable (Snapshot) -> Bool) { self.ax = ax; self.mayPicture = mayPicture }
    public func frontApp() async -> AppRef? { await ax.frontApp() }
    public func app(named: String) async -> AppRef? { await ax.app(named: named) }
    public func look(at app: AppRef) async throws -> Snapshot { try await surveyed(at: app).0 }
    func freshID() -> Int { ax.freshID() }
    func surveyed(at app: AppRef) async throws -> (Snapshot, Survey?) {
        let (s, v) = try await ax.surveyed(at: app), kept = s.elements.filter { !$0.isWeb }
        var out = Snapshot(app: s.app, window: s.window, elements: kept, text: "app \(s.app.name), window \"\(s.window)\"" + kept.map { "\ne\($0.id) \($0.role) \"\($0.label)\"" }.joined(), takenAt: s.takenAt)
        out.address = s.address
        guard var w = v else { return (out, nil) }
        w.useful = 0; w.hole = 1; w.explained = false; w.unnamed = 0; w.cutShort = false; w.loading = false
        if !mayPicture(s) { w.holdsSecret = true }        // judged by everything that is known, not by what is left
        return (out, w)
    }
}
extension PictureEyes {
    /// Looks at web pages only through pictures.
    public convenience init(bare eyes: AXEyes, mayPicture: @escaping @Sendable (Snapshot) -> Bool) { self.init(ax: BareEyes(eyes, mayPicture: mayPicture), camera: WindowCamera(), mayPicture: mayPicture) }
}
