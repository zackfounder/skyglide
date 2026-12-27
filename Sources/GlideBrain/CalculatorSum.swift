import Foundation
import GlideKit

/// A sum the pill has answered already, typed into Calculator as well: when the user named it, or when it is open. It stays behind the other windows.
/// Every key goes through the gate like any other step. When something is not as expected it stops, since the answer has been given.
public struct CalculatorSum: Sendable {
    let eyes: Eyes, hands: Hands, gate: SafetyGate
    var patience = 3.0
    init(eyes: Eyes, hands: Hands, gate: SafetyGate) { self.eyes = eyes; self.hands = hands; self.gate = gate }
    public static func isNamed(_ t: String) -> Bool { CalculatorWords.isNamed(t) }

    /// True when Calculator shows the result.
    @discardableResult public func show(_ r: Request) async -> Bool {
        guard r.origin == .voice || r.origin == .typed, let sum = Arithmetic.parse(CalculatorWords.cut(r.text), r.language) else { return false }
        return await WorkingFor.$origin.withValue(r.origin) { await enter(sum, r) }
    }
    private func enter(_ sum: Arithmetic, _ r: Request) async -> Bool {
        var app = await eyes.app(named: "Calculator")
        if app == nil {
            guard Self.isNamed(r.text), await act(.openApp("Calculator"), nil, r) else { return false }
            let until = Date().addingTimeInterval(patience)
            while app == nil, Date() < until, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(40)); app = await eyes.app(named: "Calculator") }
        }
        // Whatever else answers to that name is not touched.
        guard let app, app.bundleID.lowercased() == "com.apple.calculator" else { return false }
        var s: Snapshot?; let until = Date().addingTimeInterval(patience)
        repeat {
            s = try? await eyes.look(at: app)
            if let s, sum.keys.allSatisfy({ key($0, s) != nil }), key(Arithmetic.equals, s) != nil { break }
            s = nil; try? await Task.sleep(for: .milliseconds(80))
        } while Date() < until && !Task.isCancelled
        guard var s else { return false }
        // Not named, only open: somebody may be in the middle of a sum of their own. It is never cleared, and used only while it shows nothing but 0.
        if !Self.isNamed(r.text) { guard Self.isEmpty(s) else { return false } }
        else { for _ in 0..<2 {                                                 // "Clear" first, then "All Clear"
            let whole = key(Arithmetic.allClear, s); guard let c = whole ?? key(Arithmetic.clear, s) else { break }
            guard await act(.press(element: c), s, r) else { return false }
            guard let next = try? await eyes.look(at: app) else { return false }
            s = next; if whole != nil { break }
        } }
        for k in sum.keys + [Arithmetic.equals] { guard let id = key(k, s), await act(.press(element: id), s, r) else { return false } }
        for _ in 0..<8 where !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(40))
            guard let s = try? await eyes.look(at: app) else { return false }
            if (s.elements.flatMap { [$0.label, $0.value ?? ""] } + s.text.components(separatedBy: .newlines)).contains(where: sum.matches) { return true }
        }
        return false
    }
    /// Every number outside the keys is 0, and there is one: a sum of before, in the display or in the list, counts as in use.
    static func isEmpty(_ s: Snapshot) -> Bool {
        let marks: Set<Character> = ["\u{200E}", "\u{200F}"]
        let words: [String] = s.elements.filter { $0.role != "button" }.flatMap { [$0.label, $0.value ?? ""] }
        let bare: [String] = words.map { w in String(w.filter { c in !c.isWhitespace && !marks.contains(c) }) }
        let shown = bare.filter { w in w.contains { c in c.isNumber } }
        return !shown.isEmpty && shown.allSatisfy { $0 == "0" }
    }
    private func key(_ names: [String], _ s: Snapshot) -> Int? { let b = s.elements.filter { $0.role == "button" && names.contains($0.label.lowercased()) }; return b.count == 1 ? b[0].id : nil }
    private func act(_ a: Action, _ s: Snapshot?, _ r: Request) async -> Bool {
        guard !Task.isCancelled, case .allowed(let ok) = await gate.review(a, app: s?.app, snapshot: s, request: r), !Task.isCancelled else { return false }
        return (try? await hands.perform(ok))?.ok ?? false
    }
}
