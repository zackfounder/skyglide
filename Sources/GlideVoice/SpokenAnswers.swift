import AVFoundation
import Foundation
import GlideKit

/// Whatever turns words into sound. Tests put a silent one here. Both calls return at once, and `ended` comes later from another queue.
protocol Mouth: AnyObject, Sendable {
    func speak(_ text: String, _ language: Language, ended: @escaping @Sendable () -> Void)
    func stop()
    /// Loads a voice, silently.
    func warm(_ language: Language)
}

/// Reads answers aloud, on this Mac only. Off until the user switches it on.
///
/// It never talks over the user: while the talk key is held or a request is being heard, what comes is left out, not kept for later.
public final class SpokenAnswers: Speaking, @unchecked Sendable {
    /// Every reason to say nothing. `key`: the talk key is held. `name`: a request that began with the name is being heard.
    public enum Quiet: Sendable, Hashable { case key, name }
    struct Last: Sendable, Equatable { let text: String, language: Language, at: Double }

    /// The room still rings, and the microphone hands over what it heard a moment ago.
    static let tail = 0.4
    private let lock = NSLock(), mouth: any Mouth, now: @Sendable () -> Double
    private var on = false, quiet: Set<Quiet> = [], turn = 0, talking = false, until = -Double.infinity, last: Last?

    public convenience init() { self.init(mouth: SystemMouth()) }
    init(mouth: any Mouth, now: @escaping @Sendable () -> Double = { ProcessInfo.processInfo.systemUptime }) { self.mouth = mouth; self.now = now }

    public var isOn: Bool { lock.withLock { on } }
    /// Switching on loads the voice, so that the first answer does not wait for it.
    public func set(on new: Bool, language: Language) {
        let was = lock.withLock { () -> Bool in defer { on = new }; return on }
        if new, !was { mouth.warm(language) } else if !new, was { hush() }
    }

    /// Call it for every answer. When it is off this only remembers the words, in memory, for "read that again".
    public func say(_ text: String, language: Language) {
        guard text.contains(where: { !$0.isWhitespace }) else { return }
        // Again, whatever language it was asked in.
        let l = lock.withLock { () -> Language? in
            let l = last?.text == text ? last!.language : language
            last = Last(text: text, language: l, at: now()); return on && quiet.isEmpty ? l : nil
        }
        guard let l, case let words = SpokenText.clean(text, l), !words.isEmpty else { return }
        lock.withLock {
            guard on, quiet.isEmpty else { return }
            if talking { mouth.stop() }
            turn += 1; let mine = turn
            // Never deaf for ever, should the end not be told: nobody needs a second for a word and half of one for a digit.
            talking = true; until = now() + 4 + Double(words.split(separator: " ").count) + Double(words.filter(\.isNumber).count) / 2
            mouth.speak(words, l) { [weak self] in self?.ended(mine) }
        }
    }
    public func hush() { lock.withLock { stopNow() } }
    private func stopNow() { guard talking else { return }; turn += 1; talking = false; until = now() + Self.tail; mouth.stop() }
    private func ended(_ t: Int) { lock.withLock { guard t == turn, talking else { return }; talking = false; until = now() + Self.tail } }

    /// The user talks: silence at once, and until `release`.
    public func hold(_ q: Quiet) { lock.withLock { quiet.insert(q); stopNow() } }
    public func release(_ q: Quiet) { lock.withLock { _ = quiet.remove(q) } }

    /// The Mac's own voice can be in the room right now, so nothing the microphone hears is the user for sure.
    public var isHeard: Bool { lock.withLock { now() < until } }
    var isTalking: Bool { lock.withLock { talking && now() < until } }
    /// Forget the last answer, when private mode begins.
    public func forget() { lock.withLock { last = nil } }
    /// The last answer and how many seconds ago it came.
    var latest: (last: Last, ago: Double)? { lock.withLock { last.map { ($0, now() - $0.at) } } }
}

/// "Stop talking" and "read that again". The answer is only words: whoever shows it also says it, so nothing is said twice.
public final class SpeakingSkill: LocalSkill {
    private let voice: SpokenAnswers
    public init(_ voice: SpokenAnswers) { self.voice = voice }

    private static let stop: Set<String> = ["stop talking", "stop speaking", "stop reading", "stop reading aloud", "stop reading out loud", "be quiet", "tais toi", "taisez vous", "arrete de parler", "arretez de parler", "arrete de lire", "arretez de lire"]
    private static let again: Set<String> = ["read that again", "read it again", "read this again", "say that again", "say it again", "repeat that", "repeat your answer", "repeat what you said", "what did you say", "repete ca", "repete cela", "repetez ca", "redis le", "redis ca", "redis moi ca", "relis ca", "relis le", "relis moi ca", "qu est ce que tu as dit"]
    /// These mean something else as often: "repeat" is also a button in Music. Only believed right after an answer.
    private static let shortStop: Set<String> = ["quiet", "hush", "silence", "chut", "shut up", "shush"], shortAgain: Set<String> = ["repeat", "again", "repete", "repetez", "encore une fois", "pardon"]
    static let recent = 60.0
    /// One of these is in every phrase above, which makes a no cheap.
    private static let hints = ["talk", "speak", "read", "again", "quiet", "repeat", "say", "hush", "silence", "shu", "chut", "tai", "parle", "lire", "rép", "rep", "redi", "reli", "encore", "pardon", "dit"]

    public func answer(_ request: Request) async -> LocalAnswer? {
        switch request.origin { case .voice, .typed: break; case .routine, .chat: return nil }
        guard request.text.count < 60, case let low = request.text.lowercased(), Self.hints.contains(where: low.contains), let s = Phrase.clean(request.text) else { return nil }
        let isStop = Self.stop.contains(s), isAgain = Self.again.contains(s), shortStop = Self.shortStop.contains(s), shortAgain = Self.shortAgain.contains(s)
        guard isStop || isAgain || shortStop || shortAgain else { return nil }
        let en = request.language == .en, latest = voice.latest, justNow = latest.map { $0.ago < Self.recent } ?? false
        if isStop || shortStop {
            guard isStop || justNow && voice.isOn else { return nil }
            voice.hush()
            return LocalAnswer(voice.isOn ? (en ? "Okay, quiet." : "D’accord, silence.") : (en ? "Spoken answers are off already." : "Les réponses parlées sont déjà coupées."), spoken: "")
        }
        guard isAgain || justNow else { return nil }
        guard let last = latest?.last else { return LocalAnswer(en ? "There is no answer to repeat yet." : "Il n’y a pas encore de réponse à répéter.") }
        return LocalAnswer(last.text)
    }
}

/// macOS's own voices, through AVSpeechSynthesizer, played by Skyglide itself.
/// The synthesizer alone is too slow to fall silent: told to stop at once, it handed over sound for up to 0.4 seconds more on a busy M1.
final class SystemMouth: Mouth, @unchecked Sendable {
    /// Only for the choice, so that it can be tested without the voices of one Mac.
    struct Voice: Equatable { let id: String, language: String, quality: Int, odd: Bool }

    private let queue = DispatchQueue(label: "glide.voice", qos: .userInitiated), lock = NSLock(), player: VoicePlayer
    private var turn = 0                                                // under `lock`
    private var chosen: [Language: AVSpeechSynthesisVoice] = [:], synth: AVSpeechSynthesizer?, observer: (any NSObjectProtocol)?      // on `queue`

    init(player: VoicePlayer = VoicePlayer()) { self.player = player }
    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    func speak(_ text: String, _ language: Language, ended: @escaping @Sendable () -> Void) {
        let mine = lock.withLock { turn += 1; return turn }, current: @Sendable () -> Bool = { [weak self] in self.map { me in me.lock.withLock { me.turn == mine } } ?? false }
        queue.async { [self] in
            guard current() else { return }                             // stopped before it began
            let u = AVSpeechUtterance(string: text); u.voice = voice(language); u.rate = AVSpeechUtteranceDefaultSpeechRate
            ready().write(u) { [player] b in
                guard current(), let b = b as? AVAudioPCMBuffer else { return }
                // An empty one is the last.
                if b.frameLength > 0 { player.add(b, while: current) } else { player.end(while: current, then: ended) }
            }
        }
    }
    func stop() {
        lock.withLock { turn += 1 }
        player.stop()
        queue.async { [self] in _ = synth?.stopSpeaking(at: .immediate) }
    }
    /// One sound rendered into nothing. The voice stays loaded.
    func warm(_ language: Language) { queue.async { [self] in let u = AVSpeechUtterance(string: "a"); u.voice = voice(language); ready().write(u) { _ in } } }

    private func ready() -> AVSpeechSynthesizer {
        if let synth { return synth }
        let s = AVSpeechSynthesizer(); synth = s
        observer = NotificationCenter.default.addObserver(forName: AVSpeechSynthesizer.availableVoicesDidChangeNotification, object: nil, queue: nil) { [weak self] _ in self?.queue.async { self?.chosen = [:] } }
        return s
    }
    private func voice(_ l: Language) -> AVSpeechSynthesisVoice? {
        if let v = chosen[l] { return v }
        let all = AVSpeechSynthesisVoice.speechVoices(), id = Self.best(all.map { Voice(id: $0.identifier, language: $0.language, quality: $0.quality.rawValue, odd: !$0.voiceTraits.isEmpty) }, l)
        chosen[l] = all.first { $0.identifier == id } ?? AVSpeechSynthesisVoice(language: l == .en ? "en-US" : "fr-FR")
        return chosen[l]
    }
    /// Premium, then enhanced, then standard. Among equals the natural sounding family, then the accent most people expect.
    static func best(_ voices: [Voice], _ l: Language) -> String? {
        func rank(_ v: Voice) -> [Int] {
            let family = v.id.contains(".eloquence.") || v.id.contains("speech.synthesis") ? 0 : v.id.contains("super-compact") ? 1 : 2
            return [v.quality, family, v.language == (l == .en ? "en-US" : "fr-FR") ? 2 : v.language == "en-GB" ? 1 : 0]
        }
        return voices.filter { !$0.odd && $0.language.lowercased().hasPrefix(l.rawValue + "-") }
            .max { rank($0) == rank($1) ? $0.id > $1.id : rank($0).lexicographicallyPrecedes(rank($1)) }?.id
    }
}

/// Plays what the voice makes. A new engine for each answer, so that headphones plugged in meanwhile are used, and none is open in between.
final class VoicePlayer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "glide.voice.sound", qos: .userInteractive), byHand: Bool
    private var engine: AVAudioEngine?, node: AVAudioPlayerNode?, format: AVAudioFormat?
    /// `byHand`: no speakers are opened, and a test takes the sound with `render`.
    init(byHand: Bool = false) { self.byHand = byHand }

    func add(_ b: AVAudioPCMBuffer, while wanted: @escaping @Sendable () -> Bool) {
        guard let c = Self.plain(b) else { return }
        queue.async { [self] in
            guard wanted(), node != nil || open(c.format) else { return }
            node?.scheduleBuffer(c)
        }
    }
    /// `then` comes when the last sound has really been played.
    func end(while wanted: @escaping @Sendable () -> Bool, then: @escaping @Sendable () -> Void) {
        queue.async { [self] in
            guard wanted() else { return }
            guard let node, let format, let last = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 64) else { return then() }
            last.frameLength = 64
            // "Played back" is only ever told by real speakers. By hand it never came, and a test waited for each answer until `SpokenAnswers` gave up on it.
            node.scheduleBuffer(last, completionCallbackType: byHand ? .dataRendered : .dataPlayedBack) { [weak self] _ in
                self?.queue.async { if wanted() { self?.close() }; then() }
            }
        }
    }
    func stop() { queue.async { [self] in close() } }

    private func open(_ f: AVAudioFormat) -> Bool {
        let e = AVAudioEngine(), n = AVAudioPlayerNode()
        if byHand, (try? e.enableManualRenderingMode(.offline, format: f, maximumFrameCount: 4096)) == nil { return false }
        e.attach(n); e.connect(n, to: e.mainMixerNode, format: f)
        guard (try? e.start()) != nil, e.isRunning else { return false }
        n.play(); engine = e; node = n; format = f; return true
    }
    private func close() { node?.stop(); engine?.stop(); node = nil; engine = nil; format = nil }

    /// Some voices give whole numbers, which a player node does not take.
    private static func plain(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let f = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: b.format.sampleRate, channels: 1, interleaved: false), let c = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: b.frameLength), let out = c.floatChannelData?[0] else { return nil }
        let step = b.stride; c.frameLength = b.frameLength
        if let p = b.floatChannelData?[0] { for i in 0..<Int(b.frameLength) { out[i] = p[i * step] } }
        else if let p = b.int16ChannelData?[0] { for i in 0..<Int(b.frameLength) { out[i] = Float(p[i * step]) / 32768 } }
        else { return nil }
        return c
    }

    // MARK: Tests
    /// What the speakers would have got. Nil while nothing is open.
    func render(_ seconds: Double) -> [Float]? {
        queue.sync {
            guard let engine, let format, let b = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096) else { return nil }
            guard (try? engine.renderOffline(AVAudioFrameCount(min(4096, seconds * format.sampleRate)), to: b)) == .success else { return nil }
            return Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)))
        }
    }
}
