import GlideKit
import WebKit
import XCTest
@testable import GlideActions
@testable import GlideUI

/// The pages about this Mac are really drawn, off screen, in both languages.
@MainActor final class MacCarePageTests: XCTestCase {
    private struct Mac: MacReading {
        func load() async -> MacLoad { MacLoad(busy: 0.9, rest: 0.1, apps: [MacApp("Xcode", cpu: 0.7, memory: 6 << 30, energy: 0.8, canQuit: true), MacApp("Safari", cpu: 0.1, memory: 1 << 30, energy: 0.2)], memoryUsed: 12 << 30, memoryTotal: 16 << 30) }
        func battery() -> MacBattery? { MacBattery(percent: 69, minutes: 200, cycles: 301, madeFor: 1000) }
        func disk() -> MacDisk? { MacDisk(free: 509_000_000_000, total: 995_000_000_000) }
        func upFor() -> TimeInterval { 66 * 86_400 }
        func login() -> MacLogin { MacLogin(apps: ["A", "B", "C", "D"], helpers: ["com.example.sync"]) }
        func downloads() -> MacFolder { .read([MacFile(name: "<img src=x>.dmg", size: 3_000_000_000, touched: .distantPast)], whole: true) }
    }
    func testEveryBlockIsDrawn() async throws {
        let care = MacCare(Mac()), all: [(String, Language)] = [("how is my mac", .en), ("why is my mac slow", .en), ("what is using my battery", .en), ("what is using my memory", .en), ("what opens at login", .en), ("what takes up space in downloads", .en),
                                                               ("comment va mon mac", .fr), ("qu'est-ce qui utilise ma batterie", .fr), ("qu'est-ce qui prend de la place dans mes téléchargements", .fr)]
        for (q, l) in all {
            let answer = await care.answer(Request(text: q, origin: .typed, language: l)), a = try XCTUnwrap(answer); XCTAssertFalse(a.blocks.isEmpty, q)
            let p = PageWindow(); await p.load(); _ = try await p.web?.callAsyncJavaScript("glide.begin('x', \(l == .fr))", arguments: [:], in: nil, contentWorld: .page)
            for b in a.blocks { let ok = await p.add(b); XCTAssertTrue(ok, "\(q): \(b.prefix(80))") }
            let r = try await p.web?.callAsyncJavaScript("return [document.querySelectorAll('.block').length, document.querySelectorAll('img').length, document.querySelectorAll('h1').length]", arguments: [:], in: nil, contentWorld: .page) as? [Int]
            XCTAssertEqual(r, [a.blocks.count, 0, 1], q)
        }
    }
}
