import CoreGraphics
import Foundation
import Vision

/// One text found in a picture. Its box goes from 0 to 1 over the whole picture, from the top left corner.
struct PictureText: Sendable, Equatable { var label: String, box: CGRect, confidence: Float }

/// Reads the words in a picture with Apple's own text recognition, on this Mac.
enum PictureReader {
    static let least: Float = 0.3, most = 80
    private static let queue = DispatchQueue(label: "glide.picture", qos: .userInitiated)

    /// Every text, without a cap: a small "Password" must count even where it is too small to be listed.
    /// - Parameter area: the part to read, 0 to 1 from the top left corner.
    static func read(_ p: WindowPicture, area: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)) async -> [PictureText]? {
        await withCheckedContinuation { c in queue.async { c.resume(returning: readNow(p, area)) } }
    }
    private static func readNow(_ p: WindowPicture, _ area: CGRect) -> [PictureText]? {
        let part = p.pixels(area)
        guard part.width >= 8, part.height >= 8, let cut = p.image.cropping(to: part) else { return nil }
        // Small print on a plain screen is only a few pixels high. Twice the size it is read far better. Boxes are shares of the picture, so they stay right.
        let image = CGFloat(p.image.width) < 1.5 * p.frame.width ? larger(cut) ?? cut : cut
        let r = VNRecognizeTextRequest()
        r.recognitionLevel = .accurate; r.recognitionLanguages = ["en-US", "fr-FR"]
        r.usesLanguageCorrection = false                     // it guesses towards common words, and a button must say what it says
        guard (try? VNImageRequestHandler(cgImage: image, options: [:]).perform([r])) != nil else { return nil }
        let words = (r.results ?? []).enumerated().flatMap { i, o in split(o, i, CGSize(width: part.width, height: part.height)) }
        let w = CGFloat(p.image.width), h = CGFloat(p.image.height)
        return clean(lines(words)).map { t in
            var t = t; t.box = CGRect(x: (part.minX + t.box.minX) / w, y: (part.minY + t.box.minY) / h, width: t.box.width / w, height: t.box.height / h); return t
        }
    }

    private static func larger(_ i: CGImage) -> CGImage? {
        guard max(i.width, i.height) * 2 <= 4000, let c = CGContext(data: nil, width: i.width * 2, height: i.height * 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.interpolationQuality = .high; c.draw(i, in: CGRect(x: 0, y: 0, width: i.width * 2, height: i.height * 2)); return c.makeImage()
    }

    // MARK: Words to lines
    /// In pixels from the top left of what was read. `line` is the line Vision put it in.
    struct Word: Equatable { let text: String, box: CGRect, confidence: Float, line: Int }

    private static func split(_ o: VNRecognizedTextObservation, _ n: Int, _ size: CGSize) -> [Word] {
        guard let best = o.topCandidates(1).first, best.confidence >= least else { return [] }
        /// Vision counts from the bottom left.
        func pixels(_ b: CGRect) -> CGRect { CGRect(x: b.minX * size.width, y: (1 - b.maxY) * size.height, width: b.width * size.width, height: b.height * size.height) }
        let whole = pixels(o.boundingBox), s = best.string
        var out: [Word] = [], from = s.startIndex
        while let a = s[from...].firstIndex(where: { !$0.isWhitespace }) {
            let b = s[a...].firstIndex(where: \.isWhitespace) ?? s.endIndex; from = b
            guard let part = try? best.boundingBox(for: a..<b) else { return [Word(text: s, box: whole, confidence: best.confidence, line: n)] }
            let x = pixels(part.boundingBox)
            out.append(Word(text: String(s[a..<b]), box: CGRect(x: x.minX, y: whole.minY, width: x.width, height: whole.height), confidence: best.confidence, line: n))
        }
        return out
    }

    /// Words that belong together become one text: "New" and "game" one button, "Cancel" and "OK" two.
    /// The result is in reading order: line by line, then from left to right.
    static func lines(_ words: [Word]) -> [PictureText] {
        var rows: [[Word]] = []
        for w in words.sorted(by: { $0.box.midY < $1.box.midY }) {
            // On one line: the middle of each lies inside the other.
            if let i = rows.lastIndex(where: { r in let b = r[0].box; return b.minY < w.box.midY && w.box.midY < b.maxY && w.box.minY < b.midY && b.midY < w.box.maxY }) { rows[i].append(w) } else { rows.append([w]) }
        }
        var out: [PictureText] = []
        for r in rows {
            var last: Word?
            for w in r.sorted(by: { $0.box.minX < $1.box.minX }) {
                let h = min(last?.box.height ?? 0, w.box.height), alike = max(last?.box.height ?? 0, w.box.height) < 1.6 * h
                // Where Vision saw one line, a wider space is still a space. Texts it kept apart are joined only when they nearly touch.
                if let l = last, alike, w.box.minX - l.box.maxX < h * (w.line == l.line ? 0.8 : 0.35) {
                    out[out.count - 1].label += " " + w.text
                    out[out.count - 1].box = out[out.count - 1].box.union(w.box)
                    out[out.count - 1].confidence = min(out[out.count - 1].confidence, w.confidence)
                } else { out.append(PictureText(label: w.text, box: w.box, confidence: w.confidence)) }
                last = w
            }
        }
        return out
    }

    private static let signs: Set<String> = ["+", "-", "−", "×", "÷", "=", "%", "?", "<", ">", "‹", "›", "←", "→", "$", "€", "£", "✕", "x"]
    /// Drops specks and noise. Boxes are in pixels here.
    static func clean(_ all: [PictureText]) -> [PictureText] {
        all.compactMap { t -> PictureText? in
            var t = t; t.label = Clean.label(t.label)
            return t.confidence >= least && t.box.height >= 6 && (t.label.contains { $0.isLetter || $0.isNumber } || signs.contains(t.label)) ? t : nil
        }
    }
    /// Of too many texts keeps those the task is looking for, then the largest. The order stays.
    static func choose(_ clean: [PictureText], focus: Set<String>, most: Int = most) -> [PictureText] {
        guard clean.count > most else { return clean }
        let hits = clean.map { !focus.isDisjoint(with: AXEyes.words([$0.label])) }
        let kept = clean.indices.sorted { hits[$0] != hits[$1] ? hits[$0] : clean[$0].box.height != clean[$1].box.height ? clean[$0].box.height > clean[$1].box.height : $0 < $1 }.prefix(most)
        return kept.sorted().map { clean[$0] }
    }
}
