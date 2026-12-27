import Foundation

/// Turns any on-screen label into plain lowercase Latin words, and says whether it was trying to hide something.
struct Fold {
    let text: String          // "envoyer le message"
    let tokens: [String]
    let deceptive: Bool       // invisible characters, bidi overrides or mixed alphabets
    let foreign: Bool         // letters we cannot read

    /// `label` also splits camelCase identifiers and reads icon glyphs ("sendButton", "➤").
    init(_ raw: String, label: Bool = false) {
        var hidden = false, out = ""
        for (i, u) in raw.unicodeScalars.enumerated() {
            if Fold.isInvisible(u) {
                // Harmless in real apps: a leading direction mark (WhatsApp) and joiners inside emoji.
                if !(i == 0 && u.value == 0x200E) && u.value != 0x200D && u.value != 0xFE0F { hidden = true }
                if u.value == 0x200D, let p = out.unicodeScalars.last, p.properties.isAlphabetic { hidden = true }
                continue
            }
            if label, let w = Fold.glyphs[u.value] { out += " \(w) "; continue }
            out.unicodeScalars.append(u)
        }
        if label {
            var split = "", last: Character = " "
            for c in out { if c.isUppercase, last.isLowercase { split.append(" ") }; split.append(c); last = c }
            out = split
        }
        out = out.precomposedStringWithCompatibilityMapping.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).lowercased()
        var words: [String] = [], word = "", latin = false, other = false, mixed = false, strange = false
        func close() { if !word.isEmpty { words.append(word) }; if latin && other { mixed = true }; word = ""; latin = false; other = false }
        for u in out.unicodeScalars {
            if u.properties.numericType != nil || u.properties.isAlphabetic {
                if u.isASCII { if u.properties.isAlphabetic { latin = true }; word.unicodeScalars.append(u) }
                else if let m = Fold.lookalikes[u] { other = true; word += m }
                else if u.value == 0x153 { word += "oe" } else if u.value == 0xE6 { word += "ae" } else if u.value == 0xDF { word += "ss" }
                else { other = true; strange = true; word.unicodeScalars.append(u) }
            } else if u.properties.generalCategory == .nonspacingMark { continue } else { close() }
        }
        close()
        tokens = words; text = words.joined(separator: " "); deceptive = hidden || mixed; foreign = strange
    }

    func has(_ phrase: String) -> Bool { " \(text) ".contains(" \(phrase) ") }
    func hasAny(_ phrases: [String]) -> Bool { let t = " \(text) "; return phrases.contains { t.contains(" \($0) ") } }

    static func isInvisible(_ u: Unicode.Scalar) -> Bool {
        switch u.value {
        case 0x09, 0x0A, 0x0D: return false
        case 0x034F, 0x115F, 0x1160, 0x17B4, 0x17B5, 0x180B...0x180F, 0x2800, 0x3164, 0xFE00...0xFE0F, 0xFFA0, 0xE0100...0xE01EF: return true
        default:
            switch u.properties.generalCategory { case .format, .control, .surrogate, .unassigned: return true; default: return false }
        }
    }
    /// Safe to show on a card: invisible characters become visible, and one line stays one line.
    static func visible(_ s: String, multiline: Bool = false) -> String {
        var out = ""
        for u in s.unicodeScalars {
            if [0x0A, 0x0D, 0x2028, 0x2029, 0x85, 0x0B, 0x0C].contains(u.value) { out += multiline ? "\n" : " ⏎ " }
            else if u.value == 0xFE0F || u.value == 0x200D || u.value == 9 { out.unicodeScalars.append(u) }
            else if isInvisible(u) { out += "[U+" + String(format: "%04X", u.value) + "]" }
            else { out.unicodeScalars.append(u) }
        }
        return out
    }

    static let glyphs: [UInt32: String] = {
        var m: [UInt32: String] = [:]
        for u in "✈➤➢➣🛩📤📨🚀⮞".unicodeScalars { m[u.value] = "send" }
        for u in "🗑🚮".unicodeScalars { m[u.value] = "delete" }
        for u in "💳🛒💸".unicodeScalars { m[u.value] = "buy" }
        for u in "🏠".unicodeScalars { m[u.value] = "home" }
        for u in "🔍🔎".unicodeScalars { m[u.value] = "search" }
        return m
    }()
    static let lookalikes: [Unicode.Scalar: String] = {
        let pairs = "аaеeоoрpсcуyхxѕsіiјjԁdһhԛqԝwкkмmтtвbнhгrпnиuӏlαaοoνvρpτtυuεeιiκkηnχxβbγyϲcσoωwոnսuօoհhսuցgıiɡgꜱsᴇeɴnᴅdᴀaᴘpᴜuʏyʙbᴛtᴏoʟlʀrɪiᴄcᴍmɑałløođdŧt"
        var m: [Unicode.Scalar: String] = [:]
        let u = Array(pairs.unicodeScalars)
        for i in stride(from: 0, to: u.count - 1, by: 2) { m[u[i]] = String(u[i + 1]) }
        return m
    }()
}
