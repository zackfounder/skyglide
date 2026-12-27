import GlideKit
import XCTest
@testable import GlideVoice

/// People stop to think in the middle of a request. Spoken into files with a pause of a known length, read by the real recogniser. GLIDE_CORPUS as in `WakeCorpusTests`.
final class ThinkingPauseTests: XCTestCase {
    /// The name with the first half, the second half, and words the whole must have. Every third is kept aside.
    static let en: [(String, String, String)] = [
        ("Glide, open Google", "and search for lamps", "lamp"), ("Hey Glide, write an email", "to my sister about dinner", "dinner"), ("Glide, find a flight to Rome", "for the second week of June", "june"), ("Hey Glide, open notes", "and write a poem", "poem"),
        ("Glide, remind me to", "call the dentist", "dentist"), ("Hey Glide, search for", "cheap running shoes", "shoes"), ("Glide, book a table", "for six people on Friday", "friday"), ("Hey Glide, open YouTube", "and play the last video", "video"),
        ("Glide, translate this page", "into Italian", "italian"), ("Hey Glide, make the title", "a little bigger", "bigger"), ("Glide, open Safari", "then go to Wikipedia", "wikipedia"), ("Hey Glide, set a timer", "for twenty minutes", "minutes"),
        ("Glide, show me the calendar", "for next week", "week"), ("Hey Glide, compare", "these two phones", "phones"), ("Glide, send the report", "to the whole team", "team"), ("Hey Glide, draw a logo", "with a blue whale", "whale"),
        ("Glide, open mail", "and find the invoice", "invoice"), ("Hey Glide, move the photos", "to the summer folder", "folder")]
    static let fr: [(String, String, String)] = [
        ("Glaïde, ouvre Google", "et cherche des lampes", "lampe"), ("Hé glaïde, écris un mail", "à ma sœur pour le dîner", "sœur"), ("Glaïde, trouve un vol pour Rome", "la deuxième semaine de juin", "juin"), ("Hé glaïde, ouvre Notes", "et écris un poème", "poème"),
        ("Glaïde, rappelle-moi de", "téléphoner au dentiste", "dentiste"), ("Hé glaïde, cherche", "des chaussures pas chères", "chaussure"), ("Glaïde, réserve une table", "pour six personnes vendredi", "vendredi"), ("Hé glaïde, ouvre YouTube", "et lance la dernière vidéo", "vidéo"),
        ("Glaïde, traduis cette page", "en italien", "italien"), ("Hé glaïde, mets le titre", "un peu plus grand", "grand"), ("Glaïde, ouvre Safari", "puis va sur Wikipédia", "wiki"), ("Hé glaïde, mets un minuteur", "de vingt minutes", "minute"),
        ("Glaïde, montre-moi le calendrier", "de la semaine prochaine", "semaine"), ("Hé glaïde, compare", "ces deux téléphones", "téléphone"), ("Glaïde, envoie le rapport", "à toute l'équipe", "équipe"), ("Hé glaïde, dessine un logo", "avec une baleine bleue", "baleine"),
        ("Glaïde, ouvre Mail", "et trouve la facture", "facture"), ("Hé glaïde, déplace les photos", "dans le dossier vacances", "dossier")]
    private static let lane = FastInstantLane(apps: { ["Notes", "Mail", "Safari", "Google Chrome", "Calendar", "Calendrier"] })

    func testPauses() async throws {
        guard let part = ProcessInfo.processInfo.environment["GLIDE_CORPUS"] else { throw XCTSkip("long") }
        let kept = part == "kept"
        for l in Language.allCases {
            let r = try await WakeCorpusTests.ready(l), names = kept ? WakeCorpusTests.voices[l]!.kept : WakeCorpusTests.voices[l]!.dev, all = (l == .en ? Self.en : Self.fr).enumerated().filter { ($0.offset % 3 == 2) == kept }
            for pause in [0.0, 0.6, 1.0, 1.4, 1.8, 2.2] {
                var whole = 0, inTwo = 0, lost: [String] = [], asleep = 0, early: [Double] = [], sure = 0, ends: [Double] = []
                for (i, x) in all {
                    let v = names[i % names.count], a = try WakeCorpusTests.speech(x.0, v), b = try WakeCorpusTests.speech(x.1, v), gap = Int(WakeCorpusTests.rate * max(0.05, pause))
                    let sound = try WakeCorpusTests.mixed(a + [Float](repeating: 0, count: gap) + b, .quiet, l, seed: i, after: 5), half = 1.5 + Double(a.count) / WakeCorpusTests.rate, end = half + Double(gap + b.count) / WakeCorpusTests.rate
                    let h = await Self.play(sound, l, r); _ = r.take()
                    if !h.woke { asleep += 1; continue }
                    let key = x.2.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil), said = h.requests.map { $0.text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) }
                    if said.first?.contains(key) == true { whole += 1; ends.append(h.requests[0].at - end) } else if said.dropFirst().contains(where: { $0.contains(key) }) { inTwo += 1 } else { lost.append("\(x.0) | \(x.1): \(h.requests.map(\.text))") }
                    if Self.lane.opening(of: WakeName.cut(x.0.replacingOccurrences(of: "aï", with: "i")), settled: true, long: true, language: l) != nil { sure += 1; if let t = h.began { early.append(t - half) } }
                }
                print("MEASURED pause \(part) \(l.rawValue) \(pause) s: whole \(whole), as two requests \(inTwo), rest lost \(lost.count), name not heard \(asleep) of \(all.count); sure part begun \(early.count) of \(sure), \(WakeCorpusTests.middle(early)) after its last sound; end \(WakeCorpusTests.middle(ends))"); lost.forEach { print("  LOST", $0) }
            }
        }
    }
    private struct Played { var woke = false, requests: [(text: String, at: Double)] = [], began: Double? }
    /// As the app does: each draft goes to the head start, which gives out what is certain.
    private static func play(_ sound: [Float], _ l: Language, _ reader: any ClipReading) async -> Played {
        let w = WakeListener(make: { NoSource() }, reader: reader), out = Events(), head = HeadStart(lane); w.language = l; w.onEvent = { out.add($0) }
        var h = Played(), seen = 0; let step = Int(WakeCorpusTests.rate * 0.05)
        for i in stride(from: 0, to: sound.count, by: step) {
            let t = ProcessInfo.processInfo.systemUptime; w.feed(AudioChunk(samples: Array(sound[i..<min(sound.count, i + step)]), sampleRate: WakeCorpusTests.rate)); await w.quiet()
            let now = Double(i + step) / WakeCorpusTests.rate + ProcessInfo.processInfo.systemUptime - t, all = out.all
            for e in all[seen...] {
                switch e {
                case .woke: h.woke = true
                case .request(let r): h.requests.append((r, now))
                case .draft(let d, let q): if head.next(WakeName.cut(d), settled: q != .talking, long: q == .pause, language: l) != nil { h.began = h.began ?? now }
                default: break
                }
            }
            seen = all.count
        }
        return h
    }
}
