import WebKit
import XCTest
@testable import GlideUI

/// The checklist of "do what Claude asks", in a page that is never shown.
@MainActor final class TodoTests: XCTestCase {
    func testTicksInPlaceAndShowsWordsAsWords() async throws {
        let p = PageWindow(); await p.load(); await p.call("glide.begin('Writing', false, 'What Claude asks')")
        func list(_ a: String, _ b: String) -> String { ##"{"t":"todo","items":[{"n":1,"title":"Add the A record","state":"\##(a)","note":"","text":"registrar","values":[{"name":"Value","value":"<img src=x onerror=window.hit=1>","seen":true}]},{"n":2,"title":"Second","state":"\##(b)","note":"working on it","values":[]}]}"## }
        for (a, b) in [("waiting", "waiting"), ("working", "waiting"), ("done", "working"), ("done", "refused\\\" x")] { let ok = await p.add(list(a, b)); XCTAssertTrue(ok) }
        await p.step(#"{"id":"todo","kind":"todo","label":"Second"}"#)
        let r = await p.call("return [document.querySelectorAll('.todo').length, document.querySelectorAll('.todo li').length, document.querySelectorAll('.todo li.done .check').length, document.querySelectorAll('img').length, String(window.hit), document.querySelector('.todo dd').textContent, document.querySelector('#wait .now').textContent]") as? [Any]
        XCTAssertEqual(r?[0] as? Int, 1); XCTAssertEqual(r?[1] as? Int, 2); XCTAssertEqual(r?[2] as? Int, 1); XCTAssertEqual(r?[3] as? Int, 0); XCTAssertEqual(r?[4] as? String, "undefined"); XCTAssertEqual(r?[5] as? String, "<img src=x onerror=window.hit=1>"); XCTAssertTrue((r?[6] as? String ?? "").contains("Doing what Claude asks"))
        await p.finish(note: nil)
    }
}
