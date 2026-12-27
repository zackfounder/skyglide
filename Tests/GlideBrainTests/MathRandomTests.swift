import Foundation
import XCTest
import GlideKit
@testable import GlideBrain

/// Thousands of sums nobody thought of, in words and signs, English and French. Python works each one out by itself; what is shown at once must agree, or nothing may be shown.
final class MathRandomTests: XCTestCase {
    private struct Case: Decodable { let kind: String, q: String, l: String, want: Double }
    private static let script = #"""
    import sys, json, math, random
    from fractions import Fraction as F
    R = random.Random(int(sys.argv[1])); N = int(sys.argv[2])
    EN = "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen".split()
    ET = "x x twenty thirty forty fifty sixty seventy eighty ninety".split()
    FR = "zéro un deux trois quatre cinq six sept huit neuf dix onze douze treize quatorze quinze seize dix-sept dix-huit dix-neuf".split()
    FT = "x x vingt trente quarante cinquante soixante".split()
    def en(n):
        if n < 20: return EN[n]
        if n < 100: return ET[n // 10] + ("-" + EN[n % 10] if n % 10 else "")
        if n < 1000: return EN[n // 100] + " hundred" + ((" and " if R.random() < .5 else " ") + en(n % 100) if n % 100 else "")
        return en(n // 1000) + " thousand" + (" " + en(n % 1000) if n % 1000 else "")
    def fr(n):
        if n < 20: return FR[n]
        if n < 70: return FT[n // 10] + ("" if n % 10 == 0 else (R.choice([" et un", "-et-un"]) if n % 10 == 1 else "-" + FR[n % 10]))
        if n < 80: return "soixante " + ("et onze" if n == 71 else FR[n - 60])
        if n < 100: return "quatre-vingt" + ("s" if n == 80 else "-" + FR[n - 80])
        if n < 1000: return ("" if n < 200 else FR[n // 100] + " ") + ("cents" if n % 100 == 0 and n > 199 else "cent") + (" " + fr(n % 100) if n % 100 else "")
        return ("" if n < 2000 else fr(n // 1000).replace("cents", "cent").replace("vingts", "vingt") + " ") + "mille" + (" " + fr(n % 1000) if n % 1000 else "")
    def num(l, big=True):
        k = R.random()
        if k < .4: n = R.randint(0, 99)
        elif k < .6 and big: n = R.randint(1000, 2500000)
        elif k < .8: n = R.randint(100, 9999)
        else:
            d = R.randint(1, 3); v = F(R.randint(1, 99999), 10 ** d); s = f"{float(v):.{d}f}"
            return (s if l == "en" else s.replace(".", ",")), v
        if n < 100000 and R.random() < .25: return (en if l == "en" else fr)(n), F(n)
        s = str(n)
        if n > 999 and R.random() < .6: s = f"{n:,}".replace(",", R.choice([",", ",", " "]) if l == "en" else R.choice([" ", "\u00a0", "\u202f"]))
        return s, F(n)
    W = {"en": {"+": ["plus", "+", "+"], "-": ["minus", "-", "−", "–"], "*": ["times", "multiplied by", "*", "×", "x"], "/": ["divided by", "over", "/", "÷"]},
         "fr": {"+": ["plus", "+", "+"], "-": ["moins", "-", "−"], "*": ["fois", "multiplié par", "*", "×", "x"], "/": ["divisé par", "sur", "/", "÷"]}}
    def pc(l): return R.choice(["%", " %", " percent"] if l == "en" else ["%", " %", "\u202f%", " pour cent"])
    def expr(l, depth=0):
        """The text, and its value by the rules of school; a percent after plus or minus is taken of what stands before it, as a calculator does."""
        t, total, term, sign = "", F(0), None, 1
        n = R.randint(2, 4 if depth == 0 else 2)
        t, term = piece(l, depth)
        i = 1
        while i < n:
            op = R.choice("++--*/"); w = R.choice(W[l][op])
            if op in "+-" and depth == 0 and R.random() < .25:
                p = R.choice([5, 10, 15, 20, 25, 30, 50]); total = total + sign * term; total = total * (1 + F(p if op == "+" else -p, 100)); term, sign = F(0), 1
                t += f" {w} {p}{pc(l)}"; i += 1
                if i < n:
                    op = R.choice("+-"); s, v = piece(l, depth); t += f" {R.choice(W[l][op])} {s}"; term, sign = v, 1 if op == "+" else -1; i += 1
                continue
            s, v = piece(l, depth)
            if op == "/" and v == 0: continue
            tight = w in "+-*/" and R.random() < .3 and s[0].isdigit() and t[-1].isdigit()
            t += (w if tight else f" {w} ") + s
            if op in "+-": total += sign * term; term, sign = v, 1 if op == "+" else -1
            elif op == "*": term *= v
            else: term /= v
            i += 1
        return t, total + sign * term
    def piece(l, depth):
        k = R.random()
        if depth < 2 and k < .15: s, v = expr(l, depth + 1); return f"({s})", v
        if k < .22: n = R.randint(2, 30); return f"{n}" + R.choice(["²", "^2", " squared" if l == "en" else " au carré"]), F(n * n)
        if k < .28: n = R.randint(2, 30); return R.choice(["√", "sqrt "]) + str(n * n) if R.random() < .5 else f"sqrt({n * n})", F(n)
        return num(l)
    def ask(l): return R.choice(["", "", "what is ", "calculate ", "how much is "] if l == "en" else ["", "", "combien font ", "calcule ", "combien fait "])
    def end(l): return R.choice(["", "", "?", " ?", " =", "."])
    def func(l, d=0):
        k = R.random()
        if k < .3: return "x", "x"
        if k < .5: n = R.randint(2, 12); return str(n), str(n)
        if k < .6: n = R.randint(2, 9); return f"{n}x", f"({n}*x)"
        if k < .65: return "pi", "math.pi"
        if d > 2: return "x", "x"
        if k < .85:
            f = R.choice(["sin", "cos", "sqrt", "exp"]); a, b = func(l, d + 1); return f"{f}({a})", f"math.{f}({b})"
        a, b = func(l, d + 1); c, e = func(l, d + 1); o = R.choice("+-*"); return f"({a}{o}{c})", f"(({b}){o}({e}))"
    out = 0
    while out < N:
        l = R.choice(["en", "fr"]); k = R.random(); kind = "sum"
        try:
            if k < .55: t, v = expr(l); q = ask(l) + t + end(l)
            elif k < .63:
                p = R.choice([3, 5, 7.5, 12, 15, 20, 33, 40]); s, a = num(l); ps = str(p).replace(".", "," if l == "fr" else "."); v = a * F(p) / 100
                q = ask(l) + ps + pc(l) + (" of " if l == "en" else " de ") + s
            elif k < .69:
                p = R.choice([5, 12, 15, 20, 33]); s, a = num(l); up = R.random() < .5; v = a * (1 + F(p if up else -p, 100))
                q = (("increase " if up else "decrease ") + s + " by " if l == "en" else ("augmente " if up else "diminue ") + s + " de ") + str(p) + pc(l)
            elif k < .84:
                xs = [num(l) for _ in range(R.randint(2, 6))]; xs = [x for x in xs if x[0][0].isdigit()]
                if len(xs) < 2: continue
                v = sum(x[1] for x in xs) / len(xs); mid = R.random() < .3
                if mid: ys = sorted(x[1] for x in xs); m = len(ys) // 2; v = ys[m] if len(ys) % 2 else (ys[m - 1] + ys[m]) / 2
                a = " and " if l == "en" else " et "; sep = R.choice([", ", "; ", " ", a, ","]) if l == "en" else R.choice([", ", " ; ", " ", a])
                body = sep.join(x[0] for x in xs[:-1]) + (a if sep != " " or R.random() < .5 else sep) + xs[-1][0]
                if sep == " " or sep == ",":
                    if not all(len(x[0]) < 3 and x[0].isdigit() for x in xs): continue
                q = ("median of " if mid else R.choice(["average of ", "mean of ", "what is the average of "])) + body if l == "en" else ("médiane de " if mid else R.choice(["moyenne de ", "quelle est la moyenne de "])) + body
            elif k < .88:
                n = R.randint(15, 720); f = R.choice(["sin", "cos", "tan"]); r = math.radians(n)
                if f == "tan" and n % 180 == 90: continue
                v = {"sin": math.sin, "cos": math.cos, "tan": math.tan}[f](r); v = 0 if abs(v) < 1e-12 else v; q = ask(l) + R.choice([f"{f} {n}", f"{f}({n})", f"{f} {n}°"])
            elif k < .92:
                a, b, c = R.randint(2, 9), R.randint(1, 40), R.randint(1, 60); o = R.choice("+-"); v = F(c - b if o == "+" else c + b, a); g = R.choice([str(b), f"sqrt({b * b})", (en if l == "en" else fr)(b)])
                q = ("solve " if l == "en" else "résous ") + f"{a}x{R.choice(['', ' '])}{o}{R.choice(['', ' '])}{g} = {c}"
                if g[0].isalpha() and g[0] != "s" and f"x{o}{g}" in q: continue
            else:
                kind = "f"; a, b = func(l); c, e = func(l); o = R.choice("+-*-"); q = f"{a}{o}{c}"; x = 1.3; v = eval(f"({b}){o}({e})", {"math": math, "x": x})
            v = float(v)
            if not math.isfinite(v) or abs(v) > 1e14: continue
        except (ValueError, OverflowError, ZeroDivisionError): continue
        print(json.dumps({"kind": kind, "q": q, "l": l, "want": v})); out += 1
    """#
    private static func cases(_ seed: Int, _ n: Int) throws -> [Case] {
        let exe = "/usr/bin/python3"; guard FileManager.default.isExecutableFile(atPath: exe) else { throw XCTSkip("no python3") }
        let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: exe); p.arguments = ["-I", "-c", script, "\(seed)", "\(n)"]; p.standardOutput = out
        try p.run(); let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); XCTAssertEqual(p.terminationStatus, 0)
        return try d.split(separator: 10).map { try JSONDecoder().decode(Case.self, from: Data($0)) }
    }
    /// The last number that is shown, and how far it may be from the truth.
    private static func shown(_ t: String, _ l: Language) -> (Double, Double)? {
        let head = t.components(separatedBy: t.contains("(in ") ? " (in " : t.contains("(en ") ? " (en " : " (ang")[0]
        guard let i = head.lastIndex(where: { "=≈".contains($0) }) else { return nil }
        var s = head[head.index(after: i)...].filter { !$0.isWhitespace && $0 != "%" }.replacingOccurrences(of: "−", with: "-"); s = l == .fr ? s.replacingOccurrences(of: ",", with: ".") : s.replacingOccurrences(of: ",", with: "")
        let f = s.split(separator: "/").compactMap { Double($0) }; guard let v = f.count == 2 ? f[0] / f[1] : f.first else { return nil }
        return (v, head[i] == "≈" ? 5.1e-5 : 5.1e-7)
    }
    func testThousandsOfSums() throws {
        let env = ProcessInfo.processInfo.environment, seed = env["MATH_SEED"].flatMap(Int.init) ?? 9, all = try Self.cases(seed, env["MATH_CASES"].flatMap(Int.init) ?? 4000)
        var wrong: [String] = [], quiet: [String] = [], right = 0
        for c in all {
            let l: Language = c.l == "fr" ? .fr : .en
            if c.kind == "f" {
                guard let f = Formula.read(MathWords.signs(c.q, l)) else { quiet.append(c.q); continue }
                let v = f.value(["x": 1.3]); if abs(v - c.want) <= 1e-9 * max(1, abs(c.want)) { right += 1 } else { wrong.append("\(c.q) gives \(v), right \(c.want)") }; continue
            }
            guard let t = Arithmetic.parse(c.q, l)?.sentence(l) ?? MathQuick.answer(c.q, l)?.text else { quiet.append(c.q); continue }
            guard let (v, off) = Self.shown(t, l) else { wrong.append("\(c.q) gives \(t)"); continue }
            // A small number may be rounded, but not away.
            if abs(v - c.want) <= off + 1e-9 * abs(c.want), v != 0 || c.want == 0 || abs(c.want) < 1e-12 { right += 1 } else { wrong.append("\(c.q) gives \(t), right \(c.want)") }
        }
        print("random maths, seed \(seed): \(all.count) asked, \(right) right, \(wrong.count) wrong, \(quiet.count) left to the model"); for w in wrong.prefix(60) { print("  wrong: \(w)") }; for q in quiet.prefix(40) { print("  quiet: \(q)") }
        XCTAssertEqual(wrong.count, 0); XCTAssertGreaterThan(right, all.count * 7 / 10, "most of them are certain and need no model")
    }
}
