import AVFoundation
import Foundation
import GlideKit
import Speech

/// `text` is what the English ear wrote, whether the name was in it or not.
typealias Heard = (form: WakeName.Form?, end: Double, alone: Bool, text: String)

/// Reads one short clip at a time, on this Mac only. Tests put a fake here.
protocol ClipReading: AnyObject, Sendable {
    func problem(_ language: Language) async -> SpeechFailure?
    func prewarm(_ language: Language) async
    func text(_ clip: [AudioChunk], _ language: Language) async -> String?
    /// Where the name ends, in seconds, when an English ear hears it at the start. The name is English, and the French recogniser often
    /// writes other words for it. `form` is nil without the name, and when there is no English model on this Mac. `alone`: nothing was said after it.
    func english(_ clip: [AudioChunk]) async -> Heard
}

final class ClipReader: ClipReading, @unchecked Sendable {
    private let recogniser: any Recogniser
    init(_ r: any Recogniser = BestRecogniser()) { recogniser = r }
    func problem(_ language: Language) async -> SpeechFailure? { await recogniser.problem(language) }
    func prewarm(_ language: Language) async { await recogniser.prewarm(language) }
    func text(_ clip: [AudioChunk], _ language: Language) async -> String? {
        let (audio, feed) = AsyncStream.makeStream(of: AudioChunk.self)
        clip.forEach { feed.yield($0) }; feed.finish()
        defer { Task { await recogniser.prewarm(language) } }
        return try? await recogniser.transcribe(audio, language: language, partial: { _ in })
    }
    func english(_ clip: [AudioChunk]) async -> Heard {
        guard #available(macOS 26.0, *), await recogniser.problem(.en) == nil, let words = try? await Self.timed(clip) else { return (nil, 0, false, "") }
        guard let f = WakeName.find(words.text) else { return (nil, 0, false, words.text) }
        let at = words.text.distance(from: words.text.startIndex, to: f.end)
        return (f.form, words.ends.first { $0.offset >= at }?.time ?? 0, f.rest.isEmpty, words.text)
    }

    /// The text, and when each piece of it ended.
    @available(macOS 26.0, *)
    private static func timed(_ clip: [AudioChunk]) async throws -> (text: String, ends: [(offset: Int, time: Double)]) {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Language.en.locale) else { throw SpeechFailure.unavailable }
        let t = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
        let analyzer = SpeechAnalyzer(modules: [t], options: .init(priority: .userInitiated, modelRetention: .processLifetime))
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]) else { throw SpeechFailure.notInstalled }
        let (inputs, feed) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let reader = Task { () throws -> (String, [(Int, Double)]) in
            var text = "", ends: [(Int, Double)] = []
            for try await r in t.results where r.isFinal {
                for run in r.text.runs { text += String(r.text[run.range].characters); if let time = run.audioTimeRange { ends.append((text.count, time.end.seconds)) } }
            }
            return (text, ends)
        }
        do {
            try await analyzer.start(inputSequence: inputs)
            let c = ChunkConverter(to: format)
            for chunk in clip { if let b = c.convert(chunk) { feed.yield(AnalyzerInput(buffer: b)) } }
            if let b = c.finish() { feed.yield(AnalyzerInput(buffer: b)) }
            feed.finish()
            try await analyzer.finalizeAndFinishThroughEndOfInput()
            let (text, ends) = try await reader.value
            return (text, ends.map { (offset: $0.0, time: $0.1) })
        } catch { feed.finish(); reader.cancel(); await analyzer.cancelAndFinishNow(); throw error }
    }
}
