import Foundation
import GlideKit

/// Listens while the user reads the three sentences, then hands them to `VoiceMatch`. The sound lives in memory only, and is gone at the end.
/// Made for the moment the user switches the feature on: it opens the microphone, and closes it when done, cancelled, or left alone.
public final class VoiceLesson: @unchecked Sendable {
    /// `read`: show this sentence, 0 to 2. `again`: the lesson starts over at sentence 0 for this reason. `failed` and `done` end it.
    public enum Event: Sendable, Equatable { case read(Int), level(Double), again(String), done, failed(String) }

    struct Timing { var least = 2.0, end = 1.1, alone = 30.0, longest = 25.0 }
    private let voice: VoiceMatch, l: Language, make: () -> any AudioSource, time: Timing, tell: @Sendable (Event) -> Void
    private let queue = DispatchQueue(label: "glide.lesson", qos: .userInitiated)
    // Only touched on `queue`.
    private var source: (any AudioSource)?, over = false, ear = Ear(), meter = LevelMeter(), sentences: [[Float]] = [], now: [Float] = [], rate = 0.0, waited = 0.0, tries = 0

    /// `tell` is called on the main queue, in order.
    public convenience init(_ voice: VoiceMatch, language: Language, tell: @escaping @Sendable (Event) -> Void) { self.init(voice, language: language, make: { Microphone(every: 0.05) }, tell: tell) }
    init(_ voice: VoiceMatch, language: Language, make: @escaping () -> any AudioSource, time: Timing = Timing(), tell: @escaping @Sendable (Event) -> Void) {
        self.voice = voice; l = language; self.make = make; self.time = time; self.tell = tell
    }
    deinit { source?.stop() }

    public func start() {
        queue.async { [self] in
            guard source == nil, !over else { return }
            let s = make(); source = s
            do { try s.start { [weak self] c in self?.queue.async { self?.hear(c) } } } catch {
                source = nil; return finish(.failed(((error as? SpeechFailure) ?? .noMicrophone).message(l)))
            }
            say(.read(0))
        }
    }
    /// Nothing is kept, and an older voiceprint stays as it was.
    public func cancel() { queue.async { [self] in close() } }

    private func say(_ e: Event) { DispatchQueue.main.async { [tell] in tell(e) } }
    private func close() { over = true; sentences = []; now = []; source?.stop(); source = nil }
    private func finish(_ e: Event) { guard !over else { return }; close(); say(e) }
    private func next() { now = []; ear.forget(); say(.read(sentences.count)) }

    func hear(_ c: AudioChunk) {
        guard !over else { return }
        // Another microphone in the middle of a sentence: that sentence is read again.
        if rate != c.sampleRate { if rate != 0 { sentences = []; next() }; rate = c.sampleRate }
        ear.hear(c); now += c.samples; meter.add(c).forEach { say(.level($0)) }
        let long = Double(now.count) / rate
        if ear.voiced >= time.least, ear.silence >= time.end || long >= time.longest {
            sentences.append(now); return sentences.count < 3 ? next() : learn()
        }
        if ear.voiced < time.least, ear.silence >= time.end, ear.voiced > 0 { now = []; ear.forget() }      // a cough, a word to somebody
        else if ear.voiced == 0, long > 1 { now.removeFirst(Int((long - 0.5) * rate)); waited += long - 0.5 }
        if ear.voiced > 0 { waited = 0 } else if waited >= time.alone { finish(.failed(l == .fr ? "Je n’ai rien entendu. Réessayez quand vous voulez." : "I did not hear anything. Try again whenever you like.")) }
    }
    private func learn() {
        do { try voice.enrol(sentences, sampleRate: rate); finish(.done) } catch {
            let why = ((error as? VoiceMatch.Problem) ?? .notSaved)
            tries += 1; sentences = []
            guard tries < 3, why != .notSaved else { return finish(.failed(why.message(l))) }
            say(.again(why.message(l))); next()
        }
    }
}
