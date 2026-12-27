import ApplicationServices
import Foundation
import GlideKit

/// A terminal shows its whole history as one text that nobody can set. A line is typed there, letter by letter, to that app only. It is never run: that is another step, with its own check.
extension AXHands {
    /// What may be typed: one line, without the Return some write behind it, and nothing a terminal would take as a key.
    static func shellLine(_ t: String) -> String? {
        let s = t.trimmingCharacters(in: .newlines)
        return s.isEmpty || s.count > 1000 || s.unicodeScalars.contains { [.control, .format, .lineSeparator, .paragraphSeparator, .surrogate, .privateUse].contains($0.properties.generalCategory) } ? nil : s
    }
    /// An event carries a few letters at most. Letters that are drawn as one stay together.
    static func shellPieces(_ s: String, units: Int = 16) -> [[UniChar]] {
        s.reduce(into: [[UniChar]]()) { out, c in
            let u = Array(String(c).utf16)
            if let l = out.last, l.count + u.count <= units { out[out.count - 1] += u } else { out.append(u) }
        }
    }
    static func shellEnd(_ v: String) -> String { v.split(whereSeparator: \.isWhitespace).suffix(400).joined(separator: " ") }
}
