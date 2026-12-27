import XCTest
import GlideKit
import GlideSafety
@testable import GlideVoice

private final class Never: ApprovalPresenter, @unchecked Sendable { func ask(_ c: ApprovalCard) async -> Bool { XCTFail("asked: \(c)"); return false } }

/// The instant lane only knows addresses the gate lets through without a question.
final class EarlyGateTests: XCTestCase {
    func testEverySiteAndSearchPassesWithoutAsking() async {
        let lane = FastInstantLane(apps: { [] })
        for name in Sites.hosts.keys.sorted() {
            let gate = Gate(presenter: Never(), eyes: nil, stop: StopSignal()), said = "open " + name
            guard let a = lane.match(said, language: .en, snapshot: nil) else { XCTFail(said); continue }
            let v = await Gate.$quiet.withValue(true) { await gate.review(a, app: nil, snapshot: nil, request: Request(text: said, origin: .voice, language: .en)) }
            guard case .allowed = v else { XCTFail("\(name): \(v)"); continue }
        }
        let gate = Gate(presenter: Never(), eyes: nil, stop: StopSignal())
        for said in ["search lo-fi beats on YouTube", "google best pasta recipe in", "Cherche recette de crêpes sur Google", "search iPhone 15 review on google"] {
            guard let a = lane.match(said, language: .en, snapshot: nil) else { if !said.hasSuffix(" in") { XCTFail(said) }; continue }
            guard case .allowed = await gate.review(a, app: nil, snapshot: nil, request: Request(text: said, origin: .voice, language: .en)) else { XCTFail(said); continue }
        }
    }
}
