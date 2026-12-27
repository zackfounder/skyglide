import Carbon.HIToolbox
import CoreGraphics
import Foundation
import GlideKit

/// Turns "cmd+shift+n" into a key code for the keyboard layout in use, so French keyboards work too.
struct KeyStroke: Equatable {
    let code: CGKeyCode, flags: CGEventFlags

    private static let modifiers: [String: CGEventFlags] = [
        "cmd": .maskCommand, "command": .maskCommand, "⌘": .maskCommand, "shift": .maskShift, "maj": .maskShift, "⇧": .maskShift,
        "opt": .maskAlternate, "option": .maskAlternate, "alt": .maskAlternate, "⌥": .maskAlternate,
        "ctrl": .maskControl, "control": .maskControl, "⌃": .maskControl, "fn": .maskSecondaryFn,
    ]
    private static let named: [String: Int] = [
        "return": kVK_Return, "enter": kVK_Return, "escape": kVK_Escape, "esc": kVK_Escape, "tab": kVK_Tab, "space": kVK_Space,
        "delete": kVK_Delete, "backspace": kVK_Delete, "forwarddelete": kVK_ForwardDelete, "up": kVK_UpArrow, "down": kVK_DownArrow,
        "left": kVK_LeftArrow, "right": kVK_RightArrow, "home": kVK_Home, "end": kVK_End, "pageup": kVK_PageUp, "pagedown": kVK_PageDown,
        "f1": kVK_F1, "f2": kVK_F2, "f3": kVK_F3, "f4": kVK_F4, "f5": kVK_F5, "f6": kVK_F6, "f7": kVK_F7, "f8": kVK_F8,
        "f9": kVK_F9, "f10": kVK_F10, "f11": kVK_F11, "f12": kVK_F12,
    ]
    private static let us: [Character: (Int, Bool)] = {
        let codes = [kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E, kVK_ANSI_F, kVK_ANSI_G, kVK_ANSI_H, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_M,
                     kVK_ANSI_N, kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q, kVK_ANSI_R, kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U, kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X, kVK_ANSI_Y, kVK_ANSI_Z,
                     kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
                     kVK_ANSI_Comma, kVK_ANSI_Period, kVK_ANSI_Slash, kVK_ANSI_Minus, kVK_ANSI_Equal, kVK_ANSI_LeftBracket, kVK_ANSI_RightBracket, kVK_ANSI_Semicolon]
        return Dictionary(uniqueKeysWithValues: zip("abcdefghijklmnopqrstuvwxyz0123456789,./-=[];", codes.map { ($0, false) }))
    }()

    static func parse(_ text: String, layout: [Character: (Int, Bool)]? = nil) throws -> KeyStroke {
        var parts = text.lowercased().replacingOccurrences(of: " ", with: "").components(separatedBy: "+")
        if parts.count >= 2, parts.suffix(2) == ["", ""] { parts.removeLast(2); parts.append("+") }      // "cmd++"
        guard let key = parts.popLast(), !key.isEmpty else { throw GlideError.unsupported("Key \(text)") }
        var flags: CGEventFlags = []
        for m in parts { guard let f = modifiers[m] else { throw GlideError.unsupported("Key \(text)") }; flags.insert(f) }
        if let c = named[key] {
            if [kVK_UpArrow, kVK_DownArrow, kVK_LeftArrow, kVK_RightArrow, kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown].contains(c) { flags.formUnion([.maskSecondaryFn, .maskNumericPad]) }
            return KeyStroke(code: CGKeyCode(c), flags: flags)
        }
        guard key.count == 1, let ch = key.first, let (code, shift) = (layout ?? current())[ch] ?? us[ch] else { throw GlideError.unsupported("Key \(text)") }
        // On a French keyboard a digit needs Shift, but Command 2 is still Command and the key with the 2 on it.
        if shift, !(ch.isNumber && !flags.intersection([.maskCommand, .maskControl]).isEmpty) { flags.insert(.maskShift) }
        return KeyStroke(code: CGKeyCode(code), flags: flags)
    }

    /// Text Input Sources must be called on the main thread. Falls back to the US table if main is busy.
    private static func current() -> [Character: (Int, Bool)] {
        if Thread.isMainThread { return read() }
        final class Box: @unchecked Sendable { var map: [Character: (Int, Bool)] = [:] }
        let box = Box(), done = DispatchSemaphore(value: 0)
        DispatchQueue.main.async { box.map = read(); done.signal() }
        return done.wait(timeout: .now() + 0.5) == .success ? box.map : [:]
    }
    private static func read() -> [Character: (Int, Bool)] {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return [:] }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var map: [Character: (Int, Bool)] = [:]
        data.withUnsafeBytes { b in
            guard let layout = b.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return }
            for shift in [false, true] {
                for code in 0..<51 {
                    var dead: UInt32 = 0, n = 0, out = [UniChar](repeating: 0, count: 4)
                    let r = UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDown), shift ? UInt32(shiftKey >> 8) & 0xFF : 0, UInt32(LMGetKbdType()),
                                           OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &n, &out)
                    guard r == noErr, n == 1, let c = String(utf16CodeUnits: out, count: 1).first, map[c] == nil else { continue }
                    map[c] = (code, shift)
                }
            }
        }
        return map
    }
}
