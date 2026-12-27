import AppKit
import SwiftUI

extension Color {
    init(hex: UInt) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

/// Every colour in the app. The accent is only for the active state, `fill` only for the main button.
public struct Palette: Equatable, Sendable {
    var paper, surface, ink, muted, line, edge, accent, fill, onFill, shadow: UInt
    var shadowOpacity: Double

    /// `fill` is the clay slightly deeper in light mode, so button text passes 4.5:1.
    public static let light = Palette(paper: 0xF7F4EC, surface: 0xFFFDF8, ink: 0x24211D, muted: 0x756F65, line: 0xE4DED2, edge: 0x8A8377,
                                      accent: 0xB8613F, fill: 0xAD5836, onFill: 0xFFFDF8, shadow: 0, shadowOpacity: 0.10)
    public static let dark = Palette(paper: 0x1F1D1A, surface: 0x2A2723, ink: 0xF2EDE3, muted: 0xA69F93, line: 0x3B3731, edge: 0x8A8377,
                                     accent: 0xD98962, fill: 0xD98962, onFill: 0x1F1D1A, shadow: 0, shadowOpacity: 0.35)

    public static func current(dark: Bool, moreContrast: Bool) -> Palette {
        var p: Palette = dark ? .dark : .light
        if moreContrast { p.muted = dark ? 0xCFC8BC : 0x57514A; p.line = p.muted; p.edge = p.ink }
        return p
    }
    static func ratio(_ a: UInt, _ b: UInt) -> Double {
        func lum(_ h: UInt) -> Double {
            func f(_ v: UInt) -> Double { let c = Double(v & 255) / 255; return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return 0.2126 * f(h >> 16) + 0.7152 * f(h >> 8) + 0.0722 * f(h)
        }
        let (x, y) = (lum(a), lum(b)); return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}

/// Resolved colours, read from the environment as `ink`.
struct Ink {
    let p: Palette
    var paper: Color { .init(hex: p.paper) }
    var surface: Color { .init(hex: p.surface) }
    var text: Color { .init(hex: p.ink) }
    var muted: Color { .init(hex: p.muted) }
    var line: Color { .init(hex: p.line) }
    var edge: Color { .init(hex: p.edge) }
    var accent: Color { .init(hex: p.accent) }
    var fill: Color { .init(hex: p.fill) }
    var onFill: Color { .init(hex: p.onFill) }
    var shadow: Color { Color(hex: p.shadow).opacity(p.shadowOpacity) }
}
extension EnvironmentValues {
    var ink: Ink { Ink(p: .current(dark: colorScheme == .dark, moreContrast: colorSchemeContrast == .increased)) }
}

/// 8 pt grid. `half` is the only step below it.
enum Space {
    static let half: CGFloat = 4, one: CGFloat = 8, two: CGFloat = 16, three: CGFloat = 24, four: CGFloat = 32
}
enum Radius { static let card: CGFloat = 14, control: CGFloat = 8 }
enum Motion {
    static let quick = 0.15, normal = 0.22, slow = 0.25
    static func ease(_ d: Double = normal, still: Bool) -> Animation? { still ? nil : .easeInOut(duration: d) }
    @MainActor static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}
extension Font {
    static let body13 = Font.system(size: 13), strong13 = Font.system(size: 13, weight: .medium), hint11 = Font.system(size: 11)
    static let heading = Font.system(size: 17, weight: .medium, design: .serif), title = Font.system(size: 22, weight: .medium, design: .serif)
}
extension NSColor {
    convenience init(hex: UInt, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
}
