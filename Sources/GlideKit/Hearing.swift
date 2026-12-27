import Foundation

// What one app plays, for a game or a test the user asked to be played: words turned into text on this Mac, and the moment a sound begins.
// Sound is looked at and forgotten. It is never saved and never sent. The words are data, like the text on a screen.

/// A short stretch of one app's sound, one channel. `at` is when its first sample was here, on the clock of the loop, in milliseconds.
public struct SoundPiece: Sendable { public let samples: [Float], rate: Double, at: Double
    public init(samples: [Float], rate: Double, at: Double) { self.samples = samples; self.rate = rate; self.at = at } }
/// Turns sound into words on this Mac. The second function gets the whole text so far, again and again, and may still correct its last words.
public typealias SoundReader = @Sendable (AsyncStream<SoundPiece>, Language, @escaping @Sendable (String) -> Void) async -> Void

/// Remembers what was heard and when.
public final class HeardLog: @unchecked Sendable {
    public struct Said: Sendable, Equatable { public let at: Double, text: String }
    public struct Event: Sendable, Equatable { public let id: Int, at: Double }
    private let lock = NSLock(); private var words: [(raw: String, plain: String, at: Double)] = [], beats: [Event] = [], level = 0.0, quiet = 0, loud = false, rest: [Float] = [], n = 0
    /// An older event is no reason to act any more.
    public static let fresh = 1_200.0
    static let frame = 0.01, floor = 0.004, calm = 6
    public init() {}

    public static func plain(_ s: String) -> [String] {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased().replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "\u{2019}", with: "").split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
    /// The whole text so far. A word that stood there before keeps its moment, also when it is spelled better now.
    public func hear(_ text: String, at now: Double) {
        let new = text.split(whereSeparator: \.isWhitespace).map(String.init).filter { !Self.plain($0).isEmpty }
        lock.withLock { words = new.enumerated().map { i, w in (w, Self.plain(w).joined(), i < words.count ? words[i].at : now) } }
    }
    /// Loudness in steps of 10 ms. A sound begins when it is clearly louder than what went on just before, so a steady hum is one sound and a beat in music is another.
    public func listen(_ p: SoundPiece) {
        let step = max(1, Int(p.rate * Self.frame))
        lock.withLock {
            let before = rest.count, all = rest + p.samples; var i = 0
            while i + step <= all.count {
                var sum = 0.0; for s in all[i..<i + step] { sum += Double(s * s) }
                let now = (sum / Double(step)).squareRoot(), at = p.at + Double(i - before) / p.rate * 1000
                if now > max(Self.floor, level * 2.2), !loud || quiet >= Self.calm { n += 1; beats.append(Event(id: n, at: at)); if beats.count > 200 { beats.removeFirst(100) }; loud = true; quiet = 0 }
                else { quiet += 1; if now < max(Self.floor, level * 0.5) { loud = false } }
                // Up at once, down within about a tenth of a second.
                level = max(now, level * 0.8 + now * 0.2); i += step
            }
            rest = Array(all[i...])
        }
    }
    /// The sounds, or the places where these words were said, that began after `id` and are still fresh.
    public func events(_ phrase: String?, after id: Int, now: Double) -> [Event] {
        lock.withLock {
            guard let phrase else { return beats.filter { $0.id > id && now - $0.at < Self.fresh } }
            let want = Self.plain(phrase); guard !want.isEmpty, words.count >= want.count else { return [] }
            return (max(0, words.count - 60)...(words.count - want.count)).compactMap { i in
                let last = i + want.count - 1; guard last + 1 > id, now - words[last].at < Self.fresh, zip(want, words[i...last]).allSatisfy({ $0 == $1.plain }) else { return nil }
                return Event(id: last + 1, at: words[last].at)
            }
        }
    }
    /// The newest number there is, so that only what comes later counts.
    public func newest(_ phrase: String?) -> Int { lock.withLock { phrase == nil ? n : words.count } }
    public var count: Int { lock.withLock { words.count } }
    /// What was said in the last so many milliseconds, parted where nobody spoke for a moment.
    public func said(within ms: Double, now: Double) -> [Said] {
        lock.withLock {
            var out: [(at: Double, end: Double, text: String)] = []
            for w in words where now - w.at < ms { if let l = out.last, w.at - l.end < 900 { out[out.count - 1] = (l.at, w.at, l.text + " " + w.raw) } else { out.append((w.at, w.at, w.raw)) } }
            return out.map { Said(at: $0.at, text: $0.text) }
        }
    }
}
/// Listening to the app in front while a game or a test runs. ReflexRunner does it.
public protocol Listening: AnyObject, Sendable {
    /// Nil when it listens now, else why not.
    func listen(app: AppRef, snapshot: Snapshot, request: Request) async -> String?
    var heard: HeardLog? { get }
    func stopListening() async
}
