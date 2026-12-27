import AppKit
import GlideKit
import SwiftUI

/// "Skyglide 9.2" and, smaller, the commit it was built from. Nothing in a copy that was not made into an app.
struct VersionLine: View {
    let edition: Edition
    @Environment(\.ink) private var ink
    static func name(_ e: Edition) -> String? { e.version == "0" ? nil : "Skyglide " + e.version }
    var body: some View {
        if let n = Self.name(edition) {
            VStack(alignment: .leading, spacing: 0) {
                Text(n).font(.system(size: 12))
                if !edition.commit.isEmpty { Text(edition.commit).font(.system(size: 10, design: .monospaced)) }
            }
            .foregroundStyle(ink.muted).textSelection(.enabled).padding(.horizontal, 12).padding(.bottom, 14).accessibilityElement(children: .combine)
        }
    }
    static func menu(_ e: Edition) -> NSAttributedString? {
        guard let n = name(e) else { return nil }
        let out = NSMutableAttributedString(string: n, attributes: [.font: NSFont.menuFont(ofSize: 0)])
        if !e.commit.isEmpty { out.append(NSAttributedString(string: "  " + e.commit, attributes: [.font: NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize - 1, weight: .regular)])) }
        return out
    }
}
