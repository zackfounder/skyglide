import AppKit
import GlideKit
import WebKit
import XCTest
@testable import GlideActions

/// Real WebKit pages at twice their size, drawn without a window. A page is told whole pixels only, so an answer counts when that very pixel is right.
@MainActor final class WebGeometryTests: XCTestCase {
    private final class Loaded: NSObject, WKNavigationDelegate { var on = false; func webView(_ w: WKWebView, didFinish n: WKNavigation!) { on = true } }
    private func picture(_ v: WKWebView, _ d: Loaded, _ svg: String) async throws -> Geometry {
        d.on = false; v.loadHTMLString("<!DOCTYPE html><body style='margin:0;background:#fff'><svg width=160 height=130 style='display:block'>\(svg)</svg></body>", baseURL: nil)
        for _ in 0..<500 where !d.on { try await Task.sleep(nanoseconds: 10_000_000) }
        let c = WKSnapshotConfiguration(); c.snapshotWidth = 640; let i = try await v.takeSnapshot(configuration: c), g = try XCTUnwrap(i.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let k = 1280, h = 1040, x = Geometry.context(k, h)!; x.interpolationQuality = .none; x.draw(g, in: CGRect(x: 0, y: 0, width: k, height: h))
        return Geometry(ReflexFrame(width: k, height: h, shown: 0) { memcpy($0, x.data!, k * h * 4) })
    }
    func testOnTheVeryPixel() async throws {
        let v = WKWebView(frame: CGRect(x: 0, y: 0, width: 320, height: 260)), d = Loaded(); v.navigationDelegate = d; v.pageZoom = 2
        var r = SystemRandomNumberGenerator(), mid = [0, 0], right = [0, 0], center = [0, 0], halve: [Double] = []
        func n(_ a: Int, _ b: Int) -> Int { Int.random(in: a...b, using: &r) }
        let k = 8.0       // pixels of the picture in one of the page
        func css(_ p: CGPoint?) -> CGPoint? { p.map { CGPoint(x: (($0.x / 4).rounded() / 2).rounded(.down), y: (($0.y / 4).rounded() / 2).rounded(.down)) } }      // a whole point of the screen, then what the page is told
        func off(_ x: Int, _ y: Int) -> CGPoint { CGPoint(x: Double(x) * k + Double(n(-16, 16)), y: Double(y) * k + Double(n(-16, 16))) }
        for _ in 0..<40 {
            let a = (n(8, 130), n(10, 118)); var b = a; while abs(a.0 - b.0) < 30 && abs(a.1 - b.1) < 30 { b = (n(8, 130), n(10, 118)) }
            let dots = "<circle cx=\(a.0) cy=\(a.1) r=3.5 fill=black /><circle cx=\(b.0) cy=\(b.1) r=3.5 fill=black />"
            var g = try await picture(v, d, dots)
            if (a.0 + b.0) % 2 == 0, (a.1 + b.1) % 2 == 0 { mid[1] += 1; if css(g.place(Figure(.mid, [off(a.0, a.1), off(b.0, b.1)])!)) == CGPoint(x: (a.0 + b.0) / 2, y: (a.1 + b.1) / 2) { mid[0] += 1 } }
            g = try await picture(v, d, dots + "<line x1=\(a.0) y1=\(a.1) x2=\(b.0) y2=\(b.1) stroke=black />"); var can = false
            for x in 4...156 { for y in 3...126 where (x, y) != a && (b.0 - a.0) * (x - a.0) + (b.1 - a.1) * (y - a.1) == 0 && hypot(Double(x - a.0), Double(y - a.1)) > 8 { can = true } }; if can { right[1] += 1 }
            if can, let p = css(g.place(Figure(.right, [off(a.0, a.1), off(b.0, b.1)])!, unit: 4)), (Double(b.0 - a.0)) * (p.x - Double(a.0)) + Double(b.1 - a.1) * (p.y - Double(a.1)) == 0 { right[0] += 1 }
            let rad = n(12, 45), c = (n(rad + 4, 155 - rad), n(rad + 4, 125 - min(rad, 58))); center[1] += 1
            g = try await picture(v, d, "<circle cx=\(c.0) cy=\(c.1) r=\(rad) fill=none stroke=black />"); if css(g.place(Figure(.center, [CGPoint(x: (Double(c.0) + 4) * k, y: (Double(c.1) - 3) * k)])!)) == CGPoint(x: c.0, y: c.1) { center[0] += 1 }
        }
        for _ in 0..<20 {
            let q = (n(20, 60), n(40, 90)), a = (n(100, 140), n(10, 50)), b = (n(100, 140), n(80, 118)), g = try await picture(v, d, "<line x1=\(q.0) y1=\(q.1) x2=\(a.0) y2=\(a.1) stroke=black /><line x1=\(q.0) y1=\(q.1) x2=\(b.0) y2=\(b.1) stroke=black /><circle cx=\(q.0) cy=\(q.1) r=3.5 fill=blue /><circle cx=\(a.0) cy=\(a.1) r=3.5 /><circle cx=\(b.0) cy=\(b.1) r=3.5 />")
            guard let p = css(g.place(Figure(.bisect, [off(q.0, q.1), off(a.0, a.1), off(b.0, b.1)])!)) else { halve.append(99); continue }
            func t(_ x: Double, _ y: Double) -> Double { atan2(y - Double(q.1), x - Double(q.0)) * 180 / .pi }
            halve.append(abs(t(p.x, p.y) - (t(Double(a.0), Double(a.1)) + t(Double(b.0), Double(b.1))) / 2))
        }
        print("WEB exact: halfway \(mid), right angle \(right), centre \(center); halving, degrees off: median \(halve.sorted()[10]), worst \(halve.max()!)")
        XCTAssertGreaterThanOrEqual(Double(mid[0]), Double(mid[1]) * 0.9); XCTAssertGreaterThanOrEqual(Double(right[0]), Double(right[1]) * 0.85); XCTAssertGreaterThanOrEqual(Double(center[0]), Double(center[1]) * 0.9); XCTAssertLessThan(halve.sorted()[10], 1)
    }
}
