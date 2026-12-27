import Foundation
import GlideKit

/// The words in the sound of an app, by the same recogniser that reads the talk key. It runs on this Mac only, never downloads and never asks for anything.
public enum SoundWords {
    public static let reader: SoundReader = { sound, language, tell in
        let r = BestRecogniser(); guard await r.problem(language) == nil else { return }
        await read(r, sound, language, tell)
    }
    /// A recogniser that gives up begins again. What it had heard stays.
    static func read(_ r: any Recogniser, _ sound: AsyncStream<SoundPiece>, _ language: Language, _ tell: @escaping @Sendable (String) -> Void) async {
        let kept = Kept(); var tries = 0
        let relay = Relay(); let pump = Task { for await p in sound { relay.send(AudioChunk(samples: p.samples, sampleRate: p.rate)) }; relay.end() }
        while !Task.isCancelled, !relay.over, tries < 5 {
            let before = kept.text
            let last = try? await r.transcribe(relay.open(), language: language) { t in tell(kept.set(before, t)) }
            if let last, !last.isEmpty { tell(kept.set(before, last)) }
            tries += 1
        }
        pump.cancel()
    }
    private final class Kept: @unchecked Sendable {
        private let lock = NSLock(); private var all = ""
        var text: String { lock.withLock { all } }
        func set(_ before: String, _ t: String) -> String { lock.withLock { all = before.isEmpty ? t : before + " " + t; return all } }
    }
    /// One source, read by one recogniser after the other.
    private final class Relay: @unchecked Sendable {
        private let lock = NSLock(); private var to: AsyncStream<AudioChunk>.Continuation?, done = false
        var over: Bool { lock.withLock { done } }
        func open() -> AsyncStream<AudioChunk> { let (s, c) = AsyncStream.makeStream(of: AudioChunk.self); lock.withLock { if done { c.finish() } else { to = c } }; return s }
        func send(_ c: AudioChunk) { lock.withLock { to }?.yield(c) }
        func end() { lock.withLock { done = true; return to }?.finish() }
    }
}
