import AVFoundation
import Foundation
import GlideKit
import Speech

enum SpeechFailure: Error, Equatable {
    case noMicrophone, silentMicrophone, noMicrophonePermission, noSpeechPermission, notInstalled, unavailable

    func message(_ l: Language) -> String {
        switch (self, l) {
        case (.noMicrophone, .en): "No microphone found."
        case (.noMicrophone, .fr): "Aucun micro détecté."
        case (.silentMicrophone, .en): "The microphone gives no sound. Choose another one in System Settings, under Sound."
        case (.silentMicrophone, .fr): "Le micro ne donne aucun son. Choisissez-en un autre dans Réglages Système, sous Son."
        case (.noMicrophonePermission, .en): "Skyglide needs access to the microphone."
        case (.noMicrophonePermission, .fr): "Skyglide a besoin d'accéder au micro."
        case (.noSpeechPermission, .en): "Skyglide needs the Speech Recognition permission."
        case (.noSpeechPermission, .fr): "Skyglide a besoin de l'autorisation Reconnaissance vocale."
        case (.notInstalled, .en): "The English speech model is not installed on this Mac yet."
        case (.notInstalled, .fr): "Le modèle vocal français n'est pas encore installé sur ce Mac."
        case (.unavailable, .en): "Speech recognition is not available right now."
        case (.unavailable, .fr): "La reconnaissance vocale n'est pas disponible pour le moment."
        }
    }
}

extension Language { var locale: Locale { Locale(identifier: self == .en ? "en-US" : "fr-FR") } }

/// Audio in, text out. The end of `audio` means the key was released. Everything here runs on the device.
protocol Recogniser: AnyObject, Sendable {
    /// Nil when ready, else why not. Never prompts and never downloads.
    func problem(_ language: Language) async -> SpeechFailure?
    func prewarm(_ language: Language) async
    func transcribe(_ audio: AsyncStream<AudioChunk>, language: Language, partial: @escaping @Sendable (String) -> Void) async throws -> String
    /// True when a second `transcribe` may run beside the first.
    func canDraft(_ language: Language) async -> Bool
}
extension Recogniser { func canDraft(_ language: Language) async -> Bool { false } }

/// macOS 26: SpeechAnalyzer. Apple runs it on the device only.
@available(macOS 26.0, *)
actor AnalyzerRecogniser: Recogniser {
    private struct Ready { let transcriber: SpeechTranscriber, analyzer: SpeechAnalyzer, format: AVAudioFormat }
    private var warm: [Language: [Task<Ready, Error>]] = [:]
    /// One for the hold itself, one for a draft of it. They share one loaded model.
    private static let spares = 2

    private static func transcriber(_ language: Language) async -> SpeechTranscriber? {
        guard SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocale(equivalentTo: language.locale) else { return nil }
        // Not .fastResults: on the same recordings it misheard more ("little big", "descends aussi") and the final came no sooner.
        return SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [])
    }
    static func install(_ language: Language) async throws {
        guard let t = await transcriber(language) else { throw SpeechFailure.unavailable }
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [t]) { try await request.downloadAndInstall() }
    }

    func problem(_ language: Language) async -> SpeechFailure? {
        if warm[language]?.isEmpty == false { return nil }
        guard let t = await Self.transcriber(language) else { return .unavailable }
        if await AssetInventory.status(forModules: [t]) == .installed { return nil }
        // The model is often on the Mac already, but reads as "supported" until this app reserves the locale. Reserving does not
        // download. When the files really are missing we stop here and leave the download to `install`.
        guard let locale = t.selectedLocales.first,
              await SpeechTranscriber.installedLocales.contains(where: { $0.identifier(.bcp47) == locale.identifier(.bcp47) }) else { return .notInstalled }
        _ = try? await AssetInventory.reserve(locale: locale)
        return await AssetInventory.status(forModules: [t]) == .installed ? nil : .notInstalled
    }
    func prewarm(_ language: Language) async {
        while (warm[language]?.count ?? 0) < Self.spares, await problem(language) == nil, (warm[language]?.count ?? 0) < Self.spares {
            let task = Task { try await Self.make(language) }
            warm[language, default: []].append(task)
            if (try? await task.value) == nil { warm[language]?.removeAll { $0 == task }; return }
        }
    }
    func canDraft(_ language: Language) async -> Bool { warm[language]?.isEmpty == false }
    private static func make(_ language: Language) async throws -> Ready {
        guard let t = await transcriber(language) else { throw SpeechFailure.unavailable }
        let options = SpeechAnalyzer.Options(priority: .userInitiated, modelRetention: .processLifetime)
        let analyzer = SpeechAnalyzer(modules: [t], options: options)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]) else { throw SpeechFailure.notInstalled }
        try await analyzer.prepareToAnalyze(in: format)
        return Ready(transcriber: t, analyzer: analyzer, format: format)
    }
    private func take(_ language: Language) async throws -> Ready {
        if warm[language]?.isEmpty == false, let task = warm[language]?.removeFirst(), let ready = try? await task.value { return ready }
        return try await Self.make(language)
    }

    func transcribe(_ audio: AsyncStream<AudioChunk>, language: Language, partial: @escaping @Sendable (String) -> Void) async throws -> String {
        let ready = try await take(language)
        let (inputs, feed) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let reader = Task { () throws -> String in
            var settled = "", open = ""
            for try await r in ready.transcriber.results {
                let text = String(r.text.characters)
                if r.isFinal { settled += text; open = "" } else { open = text }
                partial((settled + open).trimmingCharacters(in: .whitespacesAndNewlines))
            }
            return (settled + open).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        do {
            try await ready.analyzer.start(inputSequence: inputs)
            let converter = ChunkConverter(to: ready.format)
            var heard = false
            for await chunk in audio { if let b = converter.convert(chunk) { heard = true; feed.yield(AnalyzerInput(buffer: b)) } }
            if let b = converter.finish() { feed.yield(AnalyzerInput(buffer: b)) }
            feed.finish()
            try Task.checkCancellation()
            guard heard else { reader.cancel(); await ready.analyzer.cancelAndFinishNow(); return "" }
            try await ready.analyzer.finalizeAndFinishThroughEndOfInput()
            return try await reader.value
        } catch {
            feed.finish(); reader.cancel()
            await ready.analyzer.cancelAndFinishNow()
            throw error
        }
    }
}

/// macOS 14 and 15: SFSpeechRecognizer, always with requiresOnDeviceRecognition, so audio never leaves the Mac.
final class LegacyRecogniser: Recogniser, @unchecked Sendable {
    private let recognisers: [Language: SFSpeechRecognizer] =
        Dictionary(uniqueKeysWithValues: Language.allCases.compactMap { l in SFSpeechRecognizer(locale: l.locale).map { (l, $0) } })

    func problem(_ language: Language) async -> SpeechFailure? {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { return .noSpeechPermission }
        guard let r = recognisers[language], r.isAvailable else { return .unavailable }
        // Without this, requiresOnDeviceRecognition is ignored and audio could go to Apple. Refuse instead.
        return r.supportsOnDeviceRecognition ? nil : .notInstalled
    }
    func prewarm(_ language: Language) async {}

    func transcribe(_ audio: AsyncStream<AudioChunk>, language: Language, partial: @escaping @Sendable (String) -> Void) async throws -> String {
        if let p = await problem(language) { throw p }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        let (results, out) = AsyncThrowingStream.makeStream(of: (String, Bool, Bool).self)
        let task = recognisers[language]!.recognitionTask(with: request) { result, error in
            if let result {
                out.yield((result.bestTranscription.formattedString, result.speechRecognitionMetadata != nil, result.isFinal))
                if result.isFinal { out.finish() }
            }
            if let error { out.finish(throwing: error) }
        }
        let reader = Task { () -> String in
            var joiner = UtteranceJoiner()
            do {
                for try await (text, ended, _) in results { partial(joiner.add(text, utteranceEnded: ended)) }
            } catch {
                let e = error as NSError
                let silence = e.domain == "kAFAssistantErrorDomain" && e.code == 1110      // "No speech detected"
                if joiner.text.isEmpty, !silence { throw error }
            }
            return joiner.text
        }
        let format = request.nativeAudioFormat
        let converter = ChunkConverter(to: format)
        for await chunk in audio { if let b = converter.convert(chunk) { request.append(b) } }
        if let b = converter.finish() { request.append(b) }
        if Task.isCancelled { task.cancel(); reader.cancel(); throw CancellationError() }
        request.endAudio()
        return try await reader.value
    }
}

/// SFSpeechRecognizer may start its text again after a pause. Keep what was already said.
struct UtteranceJoiner {
    private var kept = "", current = ""
    var text: String { kept.isEmpty ? current : current.isEmpty || current == kept ? kept : current.hasPrefix(kept) ? current : kept + " " + current }
    mutating func add(_ new: String, utteranceEnded: Bool) -> String {
        if !new.isEmpty { current = new }
        if utteranceEnded { kept = text; current = "" }
        return text
    }
}

/// Uses SpeechAnalyzer when its model is installed, else the older recogniser.
final class BestRecogniser: Recogniser, @unchecked Sendable {
    private let modern: (any Recogniser)?, legacy: any Recogniser
    init() {
        legacy = LegacyRecogniser()
        if #available(macOS 26.0, *) { modern = AnalyzerRecogniser() } else { modern = nil }
    }
    func problem(_ language: Language) async -> SpeechFailure? {
        if let modern { guard let p = await modern.problem(language) else { return nil }; return await legacy.problem(language) == nil ? nil : p }
        return await legacy.problem(language)
    }
    func prewarm(_ language: Language) async { await modern?.prewarm(language) }
    func canDraft(_ language: Language) async -> Bool { await modern?.canDraft(language) ?? false }
    func transcribe(_ audio: AsyncStream<AudioChunk>, language: Language, partial: @escaping @Sendable (String) -> Void) async throws -> String {
        if let modern {
            let p = await modern.problem(language)
            if p == nil { return try await modern.transcribe(audio, language: language, partial: partial) }
            if await legacy.problem(language) != nil { throw p! }
        }
        return try await legacy.transcribe(audio, language: language, partial: partial)
    }
}
