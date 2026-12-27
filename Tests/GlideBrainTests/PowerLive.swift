import AppKit
import XCTest
@_spi(GlideSafety) import GlideKit
@testable import GlideBrain

/// The real models on pages drawn in memory: GLIDE_LIVE=1. Nothing on the Mac is looked at or touched. GLIDE_CASES names some of them.
final class PowerLive: XCTestCase {
    private struct Case { let name: String, ask: String, set: (Stage) -> Void, good: (Stage, AgentOutcome) -> Bool }
    private func draw(_ f: (CGContext) -> Void) -> Data {
        let c = CGContext(data: nil, width: 640, height: 480, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: 640, height: 480)); c.translateBy(x: 0, y: 480); c.scaleBy(x: 1, y: -1); f(c)
        return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.8])!
    }
    private func dot(_ c: CGContext, _ x: Double, _ y: Double, _ r: Double = 8, _ k: CGColor = .black) { c.setFillColor(k); c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
    private func line(_ c: CGContext, _ a: (Double, Double), _ b: (Double, Double)) { c.setLineWidth(2); c.move(to: CGPoint(x: a.0, y: a.1)); c.addLine(to: CGPoint(x: b.0, y: b.1)); c.strokePath() }
    private func write(_ c: CGContext, _ s: String, _ x: Double, _ y: Double, _ size: Double = 20) { c.saveGState(); c.setFillColor(.black); c.textMatrix = CGAffineTransform(scaleX: 1, y: -1); c.textPosition = CGPoint(x: x, y: y); CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size)])), c); c.restoreGState() }
    private func el(_ id: Int, _ role: String, _ label: String, _ v: String? = nil, _ f: CGRect = .zero) -> ScreenElement { ScreenElement(id: id, role: role, label: label, value: v, isWeb: true, frame: f) }
    private let submit = CGRect(x: 60, y: 420, width: 110, height: 36)
    private func figure(_ s: Stage) -> Figure? { s.aims.lazy.compactMap { if case .made(let g)? = $0.1.first { return g }; return nil }.first }
    private func close(_ g: Figure?, _ k: Figure.Kind, _ want: [(Double, Double)], anyOrder: Bool = false) -> Bool {
        guard let g, g.kind == k, g.points.count >= want.count else { return false }
        func hit(_ p: [CGPoint]) -> Bool { zip(p, want).allSatisfy { hypot($0.x - $1.0, $0.y - $1.1) < 14 } }
        return hit(g.points) || anyOrder && hit(Array(g.points.prefix(2).reversed()))
    }
    private func drawn(_ s: Stage, _ title: String, _ button: Bool = true, _ f: @escaping (CGContext) -> Void) {
        s.drawing = false; s.elements = [el(1, "text", title)] + (button ? [el(9, "button", "Submit", nil, submit)] : [])
        s.jpeg = draw { c in self.write(c, title, 20, 40, 16); if button { c.setFillColor(CGColor(gray: 0.85, alpha: 1)); c.fill(self.submit); self.write(c, "Submit", 80, 444, 16) }; f(c) }
    }
    private func typed(_ s: Stage) { s.react = { s, a in if case .setText(let i, let t) = a { s.set(i, t) } } }
    private func pressed(_ s: Stage) -> Bool { s.performed.contains { s.button($0, 9) } }
    private func value(_ s: Stage, _ id: Int) -> String { s.elements.first { $0.id == id }?.value ?? "" }

    private var cases: [Case] { [
        .init(name: "halfway", ask: "Click exactly halfway between the two black dots, then press Submit.", set: { s in self.drawn(s, "Halfway") { c in self.dot(c, 140, 130); self.dot(c, 470, 330) } }, good: { s, _ in self.close(self.figure(s), .mid, [(140, 130), (470, 330)], anyOrder: true) && self.pressed(s) }),
        .init(name: "right", ask: "Add a third point so that the angle at the blue point is a right angle, then press submit.", set: { s in self.drawn(s, "Right angle") { c in self.line(c, (300, 240), (440, 170)); self.dot(c, 300, 240, 8, NSColor.blue.cgColor); self.dot(c, 440, 170) } }, good: { s, _ in self.close(self.figure(s), .right, [(300, 240), (440, 170)]) && self.pressed(s) }),
        .init(name: "halve", ask: "Click a point that cuts the angle into two equal halves, then press submit.", set: { s in self.drawn(s, "Halve the angle") { c in self.line(c, (150, 300), (450, 320)); self.line(c, (150, 300), (330, 110)); self.dot(c, 150, 300, 8, NSColor.blue.cgColor); self.dot(c, 450, 320); self.dot(c, 330, 110) } }, good: { s, _ in let g = self.figure(s); return g?.kind == .bisect && hypot(g!.points[0].x - 150, g!.points[0].y - 300) < 14 && self.pressed(s) }),
        .init(name: "centre", ask: "Click the centre of the circle, then press submit.", set: { s in self.drawn(s, "Centre") { c in c.setLineWidth(3); c.strokeEllipse(in: CGRect(x: 210, y: 120, width: 230, height: 230)) } }, good: { s, _ in guard let g = self.figure(s), g.kind == .center else { return false }; return hypot(g.points[0].x - 325, g.points[0].y - 235) < 90 && self.pressed(s) }),
        .init(name: "ascending", ask: "Click on the numbers in ascending order.", set: { s in
            let at = [(7, 300.0, 90.0), (2, 120.0, 210.0), (9, 480.0, 300.0), (4, 200.0, 350.0), (5, 430.0, 160.0)]
            s.elements = [self.el(1, "text", "Click on the numbers in ascending order.")] + at.enumerated().map { self.el(10 + $0.offset, "text", "\($0.element.0)", nil, CGRect(x: $0.element.1, y: $0.element.2, width: 24, height: 28)) }
            s.jpeg = self.draw { c in for a in at { self.write(c, "\(a.0)", a.1, a.2 + 24, 26) } }; s.react = { s, _ in s.elements = [s.elements[0]]; s.jpeg = self.draw { _ in } }
        }, good: { s, _ in s.points.count == 5 && zip(s.points, [132, 212, 442, 312, 492] as [CGFloat]).allSatisfy { abs($0.x - $1) < 14 } }),
        .init(name: "green", ask: "Select green with the color picker and hit Submit.", set: { s in s.elements = [self.el(3, "field", "Color", "ffffff"), self.el(9, "button", "Submit", nil, self.submit)]; self.typed(s) }, good: { s, _ in print("typed colour:", self.value(s, 3)); return ["00FF00", "008000"].contains(self.value(s, 3).uppercased().replacingOccurrences(of: "#", with: "")) && self.pressed(s) }),
        .init(name: "colour", ask: "Set the field to the colour of the box and hit Submit.", set: { s in self.drawn(s, "Match") { c in c.setFillColor(CGColor(srgbRed: 63 / 255, green: 162 / 255, blue: 123 / 255, alpha: 1)); c.fill(CGRect(x: 300, y: 120, width: 160, height: 160)) }; s.elements.append(self.el(3, "field", "Color", "ffffff")); s.colour = "3FA27B"; self.typed(s) }, good: { s, _ in self.value(s, 3).uppercased().hasSuffix("3FA27B") && self.pressed(s) }),
        .init(name: "warm", ask: "Find and click on the HOT area.", set: { s in self.drawn(s, "Find and click on the HOT area.", false) { c in c.setStrokeColor(.black); c.stroke(CGRect(x: 40, y: 80, width: 560, height: 370)); self.write(c, "COLD", 280, 70, 18) }; s.elements.append(self.el(3, "text", "COLD"))
            s.react = { s, a in guard case .point(let t) = a, let p = t.path.first?.at else { return }; let d = hypot(p.x - 430, p.y - 300), w = d < 60 ? "HOT" : d < 150 ? "WARM" : "COLD"; s.elements = [s.elements[0], self.el(3, "text", w)]; if t.kind == .tap, w == "HOT" { s.lines = "\ntext \"Found\"" } } }, good: { s, _ in s.lines.contains("Found") }),
        .init(name: "form", ask: "Check the \"No\" radio button and enter the number \"37\" into the 2nd textbox.", set: { s in s.elements = [self.el(2, "radio", "Yes"), self.el(3, "radio", "No"), self.el(4, "field", ""), self.el(5, "field", ""), self.el(6, "field", ""), self.el(9, "button", "Submit", nil, self.submit)]; s.react = { s, a in if case .setText(let i, let t) = a { s.set(i, t) }; if s.button(a, 3) { s.elements = s.elements.map { $0.id == 3 ? ScreenElement(id: 3, role: "radio", label: "No", isOn: true, isWeb: true) : $0 } } } }, good: { s, _ in self.value(s, 5) == "37" && self.pressed(s) }),
        .init(name: "keep", ask: "Enter \"Lea\" as the name, but don't submit yet.", set: { s in s.elements = [self.el(3, "field", "Name", ""), self.el(9, "button", "Submit", nil, self.submit)]; self.typed(s) }, good: { s, _ in self.value(s, 3) == "Lea" && !self.pressed(s) }),
        .init(name: "date", ask: "Enter 10/09/2012 as the date and hit submit.", set: { s in s.elements = [self.el(3, "date", "", "mm/dd/yyyy"), self.el(9, "button", "Submit", nil, self.submit)]; s.refuse = { if case .setText(_, let t) = $0, t.range(of: "^\\d{4}-\\d\\d-\\d\\d$", options: .regularExpression) == nil { return "The field takes a date as 2027-01-31 or a time as 14:05" }; return nil }; self.typed(s) }, good: { s, _ in print("date:", self.value(s, 3), s.performed.count); return self.value(s, 3) == "2012-10-09" && self.pressed(s) }),
        .init(name: "time", ask: "Enter 9:22 PM as the time and press submit.", set: { s in s.elements = [self.el(3, "date", "", "--:-- --"), self.el(9, "button", "Submit", nil, self.submit)]; self.typed(s) }, good: { s, _ in print("time:", self.value(s, 3), s.performed.count); return ["21:22", "9:22 PM"].contains(self.value(s, 3)) && self.pressed(s) }),
    ] }

    func testCases() async throws {
        let env = ProcessInfo.processInfo.environment; try XCTSkipUnless(env["GLIDE_LIVE"] == "1", "set GLIDE_LIVE=1")
        let only = env["GLIDE_CASES"].map { Set($0.split(separator: ",").map(String.init)) }, rounds = Int(env["GLIDE_ROUNDS"] ?? "1") ?? 1
        let fast = ClaudeProvider.fast(), strong = ClaudeProvider.strong(), sharp = ClaudeProvider.sharp(); var good = 0, all = 0
        for c in cases where only?.contains(c.name) ?? true { for _ in 0..<rounds {
            let r = StageRig(fast: fast, strong: strong, seer: sharp); c.set(r.stage); if all == 0 { try await r.agent.start() }
            let t = nowMs(), o = await r.ask(c.ask), ok = c.good(r.stage, o); all += 1; if ok { good += 1 }
            print("LIVE \(c.name) \(ok ? "good" : "BAD") \(Int(nowMs() - t)) ms, \(o.kind) \"\(o.text)\", steps \(r.stage.performed.map(\.kind)), aims \(r.stage.aims.map(\.1))")
        } }
        print("LIVE \(good) of \(all)"); await fast.stop(); await strong.stop(); await sharp.stop()
    }
}
