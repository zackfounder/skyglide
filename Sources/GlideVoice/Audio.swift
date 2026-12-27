import AudioToolbox
import AVFoundation
import Foundation
import os

/// Mono Float32 audio on its way to the recogniser.
struct AudioChunk: Sendable { let samples: [Float], sampleRate: Double }

protocol AudioSource: AnyObject, Sendable {
    /// Get ready without capturing anything.
    func prewarm()
    /// Blocks until audio flows. `sink` is called on one serial queue.
    func start(_ sink: @escaping @Sendable (AudioChunk) -> Void) throws
    /// Delivers what is left. Nothing comes after it. Quick, because the recogniser waits for it.
    func drain()
    /// Turns the microphone off, which can take a while.
    func stop()
}
extension AudioSource { func drain() {} }

/// Carries samples from the realtime audio thread to a normal queue without allocating on the realtime side.
final class SampleRing: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(), storage: UnsafeMutablePointer<Float>, capacity: Int
    private var written = 0, read = 0
    init(capacity: Int) { self.capacity = capacity; storage = .allocate(capacity: capacity); storage.initialize(repeating: 0, count: capacity) }
    deinit { storage.deallocate() }

    func write(_ list: UnsafePointer<AudioBufferList>, frames: Int) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        guard !buffers.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        let gain = 1 / Float(buffers.count)
        for i in 0..<frames {
            var sum: Float = 0
            for b in buffers {
                guard let p = b.mData?.assumingMemoryBound(to: Float.self), i * Int(b.mNumberChannels) < Int(b.mDataByteSize) / 4 else { continue }
                sum += p[i * Int(b.mNumberChannels)]
            }
            storage[(written + i) % capacity] = sum * gain
        }
        written += frames
        if written - read > capacity { read = written - capacity }
    }
    func drain() -> [Float] {
        lock.lock(); defer { lock.unlock() }
        let n = written - read
        guard n > 0 else { return [] }
        let start = read % capacity, first = min(n, capacity - start)
        var out = [Float](UnsafeBufferPointer(start: storage + start, count: first))
        out.append(contentsOf: UnsafeBufferPointer(start: storage, count: n - first))
        read = written
        return out
    }
}

/// The live microphone. `prewarm` only calls AVAudioEngine.prepare(), which allocates but does not start the hardware.
/// All methods are called on one queue by LiveSpeech.
final class Microphone: AudioSource, @unchecked Sendable {
    private var engine: AVAudioEngine?, format: AVAudioFormat?, ring: SampleRing?
    private var timer: DispatchSourceTimer?, sink: (@Sendable (AudioChunk) -> Void)?
    private let queue: DispatchQueue, every: TimeInterval
    /// How often sound is handed on. A microphone that stays open for hours should wake this Mac less often.
    init(every: TimeInterval = 0.015) { self.every = every; queue = DispatchQueue(label: "glide.microphone", qos: every < 0.03 ? .userInteractive : .userInitiated) }

    static var authorized: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }

    func prewarm() {
        // Never touch the input before the user agreed: that is what would show the prompt.
        guard Self.authorized, engine == nil else { return }
        try? build()
    }
    private func build() throws {
        let e = AVAudioEngine(), input = e.inputNode, f = input.outputFormat(forBus: 0)
        guard f.sampleRate > 0, f.channelCount > 0 else { throw SpeechFailure.noMicrophone }
        let r = SampleRing(capacity: Int(f.sampleRate * 5))
        let node = AVAudioSinkNode { _, frames, list in r.write(list, frames: Int(frames)); return noErr }
        e.attach(node)
        e.connect(input, to: node, format: f)
        e.prepare()
        engine = e; format = f; ring = r
    }
    func start(_ sink: @escaping @Sendable (AudioChunk) -> Void) throws {
        guard Self.authorized else { throw SpeechFailure.noMicrophonePermission }
        // The input device may have changed since the prewarm (headphones plugged in).
        if let e = engine, e.inputNode.outputFormat(forBus: 0) != format { engine = nil }
        if engine == nil { try build() }
        do { try engine!.start() } catch { engine = nil; try build(); try engine!.start() }
        self.sink = sink
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + every, repeating: every, leeway: .milliseconds(Int(every * 1000 / 7)))
        t.setEventHandler { [weak self] in self?.flush() }
        timer = t
        t.resume()
    }
    private func flush() {
        guard let ring, let format, let sink else { return }
        let samples = ring.drain()
        if !samples.isEmpty { sink(AudioChunk(samples: samples, sampleRate: format.sampleRate)) }
    }
    func drain() {
        timer?.cancel(); timer = nil
        queue.sync { flush(); sink = nil }
    }
    func stop() { drain(); engine?.stop() }
}

/// The microphone for the listening that goes on all day. An audio queue, not AVAudioEngine: on 27 December 2026 the engine never came back
/// from `inputNode` while the sound devices changed, and "Hey Skyglide" stayed deaf until the app was opened again.
final class QueueMicrophone: AudioSource, @unchecked Sendable {
    static let rate = 48_000.0
    private let every: Double, lock = NSLock(), queue = DispatchQueue(label: "glide.microphone.queue", qos: .userInitiated)
    private var audio: AudioQueueRef?, sink: (@Sendable (AudioChunk) -> Void)?
    init(every: Double = 0.05) { self.every = every; queue.setSpecific(key: Self.mark, value: ObjectIdentifier(queue)) }
    func prewarm() {}
    func start(_ sink: @escaping @Sendable (AudioChunk) -> Void) throws {
        guard Microphone.authorized else { throw SpeechFailure.noMicrophonePermission }
        let device = AudioUse.defaultInput
        guard device != nil else { throw SpeechFailure.noMicrophone }
        var f = AudioStreamBasicDescription(mSampleRate: Self.rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagsNativeFloatPacked,
                                            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
        var q: AudioQueueRef?; var n = 0
        let made = AudioQueueNewInputWithDispatchQueue(&q, &f, 0, queue) { [weak self] q, buffer, _, _, _ in
            // Asked before the buffer is touched: after `stop` it is gone.
            guard let self, let sink = self.lock.withLock({ self.sink }) else { return }
            let count = Int(buffer.pointee.mAudioDataByteSize) / 4
            let samples = Array(UnsafeBufferPointer(start: buffer.pointee.mAudioData.assumingMemoryBound(to: Float.self), count: count))
            AudioQueueEnqueueBuffer(q, buffer, 0, nil)
            n += 1; if n % 40 == 0, AudioUse.defaultInput != device { self.lock.withLock { self.sink = nil }; return }      // another microphone was chosen: silence makes the listener open that one
            if count > 0 { sink(AudioChunk(samples: samples, sampleRate: Self.rate)) }
        }
        guard made == noErr, let q else { throw SpeechFailure.noMicrophone }
        lock.withLock { audio = q; self.sink = sink }
        for _ in 0..<4 { var b: AudioQueueBufferRef?; if AudioQueueAllocateBuffer(q, UInt32(Self.rate * every) * 4, &b) == noErr, let b { AudioQueueEnqueueBuffer(q, b, 0, nil) } }
        guard AudioQueueStart(q, nil) == noErr else { stop(); throw SpeechFailure.noMicrophone }
    }
    /// On the queue of the callbacks, so none is under way when it returns, and none that comes later goes on.
    func drain() { onQueue { self.lock.withLock { self.sink = nil } } }
    private static let mark = DispatchSpecificKey<ObjectIdentifier>()
    private func onQueue(_ f: () -> Void) { if DispatchQueue.getSpecific(key: Self.mark) == ObjectIdentifier(queue) { f() } else { queue.sync(execute: f) } }
    func stop() {
        let q = lock.withLock { let q = audio; audio = nil; sink = nil; return q }
        if let q { AudioQueueStop(q, true); onQueue {}; AudioQueueDispose(q, true) }
    }
    deinit { stop() }
}

/// Follows where the voice ends, from loudness only. It decides nothing about words, only that a stretch held none.
/// Every doubt counts as voice: then nothing starts early and the normal path decides.
struct VoiceTracker {
    static let frame = 0.01, floor: Float = 0.0018                    // -55 dB is silence on any microphone
    /// Within this time of the last voice, any sound belongs to it: the t of "notes" comes after a tiny silence.
    static let near = 0.15
    /// Later on, a sound must last this long to be voice. The click of the key itself is shorter.
    static let word = 4
    private var sum: Float = 0, count = 0, peak: Float = 0, quietest: Float = 1, run = 0
    /// Seconds since the last voice.
    private(set) var silence = 0.0
    /// Goes up with every new stretch of voice, so an answer about an older stretch can be thrown away.
    private(set) var stretch = 0
    private var inVoice = false
    var heardVoice: Bool { stretch > 0 }
    /// A sound that may turn out to be a word.
    var isUnsure: Bool { !inVoice && run > 0 }

    mutating func add(_ c: AudioChunk) {
        let step = max(1, Int(c.sampleRate * Self.frame))
        for s in c.samples { sum += s * s; count += 1; if count >= step { add(rms: (sum / Float(count)).squareRoot()); sum = 0; count = 0 } }
    }
    private mutating func add(rms: Float) {
        peak = max(rms, peak * 0.995); quietest = min(quietest, rms)
        // 30 dB under the voice, a little higher in a noisy room.
        let limit = max(Self.floor, min(max(peak * 0.03, quietest * 2), peak * 0.06))
        guard rms > limit else { run = 0; silence += Self.frame; if silence >= Self.frame * 3 { inVoice = false }; return }
        run += 1
        if inVoice || (heardVoice && silence < Self.near) || run >= Self.word {
            if !inVoice { stretch += 1; inVoice = true }
            silence = 0
        } else { silence += Self.frame }
    }
}

/// Turns chunks into about 30 loudness values per second, 0 to 1.
struct LevelMeter {
    private var sum: Float = 0, count = 0
    mutating func add(_ chunk: AudioChunk) -> [Double] {
        var out: [Double] = []
        let step = max(1, Int(chunk.sampleRate / 30))
        for s in chunk.samples {
            sum += s * s; count += 1
            if count >= step { out.append(Self.normalise(rms: (sum / Float(count)).squareRoot())); sum = 0; count = 0 }
        }
        return out
    }
    static func normalise(rms: Float) -> Double {
        guard rms > 0 else { return 0 }
        return Double(min(1, max(0, (20 * log10(rms) + 50) / 45)))   // -50 dB is silence, -5 dB is full
    }
}

/// Converts a stream of chunks to the format the recogniser wants.
final class ChunkConverter {
    private let output: AVAudioFormat
    private var converter: AVAudioConverter?
    init(to output: AVAudioFormat) { self.output = output }

    func convert(_ chunk: AudioChunk) -> AVAudioPCMBuffer? {
        guard let input = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: chunk.sampleRate, channels: 1, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: AVAudioFrameCount(chunk.samples.count)) else { return nil }
        buffer.frameLength = AVAudioFrameCount(chunk.samples.count)
        chunk.samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
        if input == output { return buffer }
        if converter?.inputFormat != input { converter = AVAudioConverter(from: input, to: output); converter?.primeMethod = .none }
        return run(buffer, frames: Double(chunk.samples.count) * output.sampleRate / chunk.sampleRate)
    }
    /// The last few samples held back by the resampler.
    func finish() -> AVAudioPCMBuffer? { converter == nil ? nil : run(nil, frames: 512) }

    private func run(_ input: AVAudioPCMBuffer?, frames: Double) -> AVAudioPCMBuffer? {
        guard let converter, let out = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: AVAudioFrameCount(frames) + 64) else { return nil }
        var used = false, error: NSError?
        let status = converter.convert(to: out, error: &error) { _, state in
            guard let input else { state.pointee = .endOfStream; return nil }
            if used { state.pointee = .noDataNow; return nil }
            used = true; state.pointee = .haveData
            return input
        }
        return status == .error || out.frameLength == 0 ? nil : out
    }
}
