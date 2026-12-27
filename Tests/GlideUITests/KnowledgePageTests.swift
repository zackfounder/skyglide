import AppKit
import GlideKit
import SwiftUI
import XCTest
@testable import GlideUI

@MainActor final class KnowledgePageTests: XCTestCase {
    func testWords() {
        for c in KnowledgeCopy.allCases {
            for t in [c.pair.en, c.pair.fr] { XCTAssertFalse(t.isEmpty); XCTAssertFalse(t.contains("\u{2014}") || t.contains("\u{2013}") || t.contains("'") || t.contains("!") || t.contains("Anthropic"), t) }
            XCTAssertEqual(c.pair.en.contains("%@"), c.pair.fr.contains("%@")); XCTAssertNil(c.pair.fr.range(of: "[^\u{202F}][?;]", options: .regularExpression), c.pair.fr)
        }
        for r in [AboutRefusal.secret, .order, .long, .disk, .privateMode] { XCTAssertFalse(KnowledgeCopy.of(r, .fr).isEmpty) }
        XCTAssertTrue(KnowledgeCopy.why.pair.en.contains("sent to Claude")); XCTAssertTrue(KnowledgeCopy.why.pair.fr.contains("envoyés à Claude"))
    }
    func testOneAndMany() {
        func line(_ k: KnowledgeSource.Kind, _ notes: Int, _ skipped: Int = 0, _ l: Language = .fr) -> String { var x = KnowledgeSource(id: 1, kind: k, name: "n", path: "/x"); x.notes = notes; x.skipped = skipped; x.state = .ready; return SourceRow.line(x, l) }
        XCTAssertEqual(line(.text, 1), "1 note, collée"); XCTAssertEqual(line(.text, 12), "12 notes, collées"); XCTAssertEqual(line(.claude, 1), "1 note, lue une fois"); XCTAssertEqual(line(.claude, 12), "12 notes, lues une fois")
        XCTAssertEqual(line(.claude, 12, 1), "12 notes, lues une fois, 1 fichier non lu"); XCTAssertEqual(line(.claude, 1, 1, .en), "1 note, read once, 1 file not read"); XCTAssertEqual(line(.claude, 2, 3, .en), "2 notes, read once, 3 files not read")
    }
    /// Made-up sources only. GLIDE_SHOTS=1 writes the pictures to results/know9.
    func testRender() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["GLIDE_SHOTS"] == "1")
        NSApplication.shared.setActivationPolicy(.prohibited)
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("results/know9"); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for dark in [false, true] { for l in Language.allCases {
            let s = GlideSettings(), d = s.knowledge, fr = l == .fr; s.values.language = l; s.values.appearance = dark ? .dark : .light; s.onSecrets = {}
            func shot(_ n: String) async throws { try await snap(dir.appendingPathComponent("knowledge-\(n)-\(dark ? "dark" : "light")-\(l.rawValue).png"), SettingsView(settings: s, tab: .knowledge), dark: dark) }
            try await shot("empty")
            var a = KnowledgeSource(id: 1, kind: .folder, name: fr ? "Carnet de Nora" : "Nora’s notebook", path: "/x"), b = KnowledgeSource(id: 2, kind: .claude, name: "data-2026-12-20", path: "/y"), c = KnowledgeSource(id: 3, kind: .text, name: fr ? "Mémoire de Claude" : "Memory from Claude", path: "")
            a.notes = 1_312; a.leftOut = 12; a.skipped = 4; b.state = .reading(done: 140, total: 612); c.notes = 1; c.leftOut = 2; d.sources = [a, b, c]
            try await shot("sources"); d.note = fr ? "C’est trop d’un coup. Choisissez le dossier qui contient vos notes." : "That is too much at once. Pick the one folder with your notes."; b.state = .stopped(done: 140, total: 612); a.state = .missing; d.sources = [a, b, c]; try await shot("trouble"); d.note = ""
            d.part = .claude; try await shot("claude"); d.part = .paste; try await shot("paste"); d.part = .about; try await shot("about-empty")
            d.about = [.init(kind: .name, text: "Nora Lindqvist"), .init(kind: .email, text: "nora@example.com"), .init(kind: .address, text: fr ? "4 rue du Test, Brixholm" : "4 Test Lane, Brixholm"), .init(kind: .languages, text: fr ? "Français, anglais" : "English, French"), .init(kind: .people, text: fr ? "Ferran est mon frère" : "Ferran is my brother")]; try await shot("about")
            d.part = .notes; d.isPrivate = true; try await shot("private")
        } }
    }
    private func snap<V: View>(_ url: URL, _ v: V, dark: Bool) async throws {
        let host = NSHostingView(rootView: v), w = NSWindow(contentRect: .init(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); w.contentView = host; w.setContentSize(host.fittingSize)
        host.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(150)); host.layoutSubtreeIfNeeded()
        let z = host.bounds.size, rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(z.width * 2), pixelsHigh: Int(z.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = z; host.cacheDisplay(in: host.bounds, to: rep); try rep.representation(using: .png, properties: [:])!.write(to: url)
    }
}
