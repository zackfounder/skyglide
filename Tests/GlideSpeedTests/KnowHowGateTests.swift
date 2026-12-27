import GlideKit
import XCTest
@testable import GlideBrain
@testable import GlideSafety

private final class Counting: ApprovalPresenter, @unchecked Sendable { func ask(_ c: ApprovalCard) async -> Bool { false } }

/// Every step the know-how names is one the model can write and the real gate lets through without a card, in English and in French, for a request that asked for nothing special.
/// So it can neither cost the user a question nor teach a way around one.
final class KnowHowGateTests: XCTestCase {
    private func steps(_ t: String) -> [String] { t.components(separatedBy: "`").enumerated().filter { $0.offset % 2 == 1 }.map(\.element) }

    func testEveryStepPassesTheRealGateWithoutACard() async {
        var tried = 0, held: [String] = []
        for k in KnowHow.all {
            let places = (k.bundles.isEmpty ? [] : [(k.bundles[0], "")]) + k.sites.prefix(1).map { ("com.google.Chrome", $0) }
            for (bundle, site) in places { for l in [Language.en, .fr] {
                let app = AppRef(name: k.id, bundleID: bundle, pid: 1)
                var els = [ScreenElement(id: 1, role: "AXTextField", label: "Name", value: ""), ScreenElement(id: 2, role: "AXButton", label: "OK")]
                if !site.isEmpty { els.append(ScreenElement(id: 3, role: "AXTextField", label: "Address and search bar", value: site)) }
                var s = Snapshot(app: app, window: k.id, elements: els, text: ""); s.address = site
                for step in steps(([k.start] + k.lines).map { KnowHow.text($0, l) }.joined(separator: "\n")) {
                    guard case .act(let a)? = Step.parse(step) else { XCTFail("\(k.id): no step: \(step)"); continue }
                    let gate = Gate(presenter: Counting(), eyes: nil, stop: StopSignal())
                    let v = await Gate.$quiet.withValue(true) { await gate.review(a, app: app, snapshot: s, request: Request(text: "please do it with TITLE and NAME", origin: .voice, language: l)) }
                    tried += 1; if case .allowed = v {} else { held.append("\(k.id) \(l) \(step): \(v)") }
                }
            } }
        }
        print("KNOWHOW gate: \(tried) steps, \(held.count) held"); XCTAssertGreaterThan(tried, 150); XCTAssertEqual(held, [], held.joined(separator: "\n"))
    }
    /// The rules read the action and the user's words, never the know-how: what asked before still asks.
    func testWhatNeedsACardStillNeedsOne() async {
        let slack = AppRef(name: "Slack", bundleID: "com.tinyspeck.slackmacgap", pid: 1), s = Snapshot(app: slack, window: "w", elements: [ScreenElement(id: 1, role: "AXTextArea", label: "Message to general", value: "hello")], text: "")
        for a in [Action.key("return"), .key("cmd+shift+p")] {
            let v = await Gate.$quiet.withValue(true) { await Gate(presenter: Counting(), eyes: nil, stop: StopSignal()).review(a, app: slack, snapshot: s, request: Request(text: "go to the channel general", origin: .voice, language: .en)) }
            if case .allowed = v { XCTFail("\(a)") }
        }
    }
}
