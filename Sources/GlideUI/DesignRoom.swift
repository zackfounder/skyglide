import AppKit
import PDFKit
import UniformTypeIdentifiers
import WebKit

/// A design on its way out of the page, and the place where it is measured. It is drawn at its real size in a web view of its own:
/// no script of the design may run there, there is no network, and it goes nowhere.
@MainActor final class DesignRoom: NSObject, WKNavigationDelegate {
    let html: String, one: String?, title: String, width: CGFloat
    /// Several slides, one under the other, each a page of its own.
    let deck: Bool
    private(set) var height: CGFloat
    private var web: WKWebView?, waiting: CheckedContinuation<Void, Never>?

    /// `o` is what the page kept of it, cleaned already.
    init?(_ o: Any?) {
        guard let d = o as? [String: Any], let h = d["html"] as? String, let w = (d["w"] as? NSNumber)?.doubleValue, w >= 100, w <= 4000 else { return nil }
        html = h; one = d["one"] as? String; deck = d["deck"] as? Bool == true; title = d["title"] as? String ?? ""; width = w; height = min(4000, (d["h"] as? NSNumber)?.doubleValue ?? 0)
    }
    /// The whole design as one file. A page that grows with its content fills the window of whoever opens it.
    func document(saved: Bool = false) -> String {
        let size = height == 0 ? (saved && !deck ? "width:100%;min-height:100vh" : "width:\(Int(width))px") + ";container-type:inline-size" : "width:\(Int(width))px;height:\(Int(height))px"
        let slides = deck ? ".canvas{background:none!important}.slide{position:relative;overflow:hidden;width:\(Int(width))px!important;height:\(Int(slide.height))px!important;margin:0}.slide+.slide{margin-top:40px}@media print{@page{size:\(Int(width))px \(Int(slide.height))px;margin:0}.slide{break-after:page}.slide+.slide{margin-top:0}}" : ""
        return "<!doctype html>\n<html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width\"><meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; style-src 'unsafe-inline'\"><title>\(Sheet.xml(title))</title>\n<style>*{box-sizing:border-box;margin:0;padding:0}.canvas{position:relative;overflow:hidden;\(size);background:#fff;color:#111;font:20px/1.4 \"Helvetica Neue\",sans-serif;-webkit-font-smoothing:antialiased}.canvas>svg:only-child{display:block;width:100%;height:100%}a{color:inherit;text-decoration:none}button{font:inherit;border:0;background:none;color:inherit}</style></head>\n<body><div class=\"canvas\">\(html)</div>\(slides.isEmpty ? "" : "<style>\(slides)</style>")</body></html>\n"
    }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { waiting?.resume(); waiting = nil }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { waiting?.resume(); waiting = nil }
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy { a.navigationType == .other && a.request.url?.absoluteString == "about:blank" ? .allow : .cancel }

    private func ready() async -> WKWebView {
        if let web { return web }
        let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent(); c.defaultWebpagePreferences.allowsContentJavaScript = false; c.suppressesIncrementalRendering = true
        let w = WKWebView(frame: CGRect(x: 0, y: 0, width: width, height: height == 0 ? 900 : height), configuration: c); w.navigationDelegate = self; w.appearance = NSAppearance(named: .aqua); web = w
        await withCheckedContinuation { waiting = $0; w.loadHTMLString(document(), baseURL: nil) }
        if height == 0, let h = await js("return Math.ceil(document.querySelector('.canvas').getBoundingClientRect().height)") as? Double { tall = min(17_000, max(200, h)); w.frame.size.height = tall; try? await Task.sleep(for: .milliseconds(60)) }
        return w
    }
    private var tall: CGFloat = 0
    private var slide: CGSize { CGSize(width: width, height: (width * 9 / 16).rounded()) }
    /// The longer side of what is looked at in one piece. Nothing for a page that is read by scrolling.
    private var whole: CGFloat { deck ? width : height == 0 ? 0 : max(width, height) }
    private var size: CGSize { CGSize(width: width, height: height == 0 ? tall : height) }
    /// Skyglide's own script, in a world of its own. The design has none.
    private func js(_ s: String, _ a: [String: Any] = [:]) async -> Any? { try? await web?.callAsyncJavaScript(s, arguments: a, in: nil, contentWorld: .defaultClient) }

    // MARK: Out
    /// `pixels`: how wide the picture gets. Twice the design unless it would be larger than any use of it.
    func picture(scale: CGFloat? = nil) async -> NSBitmapImageRep? {
        let w = await ready(), c = WKSnapshotConfiguration(); c.rect = CGRect(origin: .zero, size: size); c.afterScreenUpdates = true
        let k = scale ?? (max(size.width, size.height) > 3000 ? 1 : 2), back = w.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        c.snapshotWidth = NSNumber(value: Double(size.width * k / back))
        guard let img = try? await w.takeSnapshot(configuration: c), let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let want = (Int(size.width * k), Int(size.height * k)); if cg.width == want.0, cg.height == want.1 { return NSBitmapImageRep(cgImage: cg) }
        guard let x = CGContext(data: nil, width: want.0, height: want.1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        x.interpolationQuality = .high; x.draw(cg, in: CGRect(x: 0, y: 0, width: want.0, height: want.1)); return x.makeImage().map(NSBitmapImageRep.init(cgImage:))
    }
    func png() async -> Data? { await picture()?.representation(using: .png, properties: [:]) }
    func pdf() async -> Data? {
        let w = await ready(), c = WKPDFConfiguration(); c.rect = CGRect(origin: .zero, size: size); guard deck else { return try? await w.pdf(configuration: c) }
        let tops = await js("return [...document.querySelectorAll('.slide')].map(s => s.getBoundingClientRect().top)") as? [Double] ?? [], all = PDFDocument()
        for y in tops { c.rect = CGRect(origin: CGPoint(x: 0, y: y), size: slide); guard let d = try? await w.pdf(configuration: c), let p = PDFDocument(data: d)?.page(at: 0) else { return nil }; all.insert(p, at: all.pageCount) }
        return all.pageCount == 0 ? nil : all.dataRepresentation()
    }
    func svg() -> Data? { one.map { Data(($0.contains("xmlns=") ? $0 : $0.replacingOccurrences(of: "<svg", with: "<svg xmlns=\"http://www.w3.org/2000/svg\"")).utf8) } }

    enum Kind: String { case png, pdf, svg, html; var type: UTType { switch self { case .png: .png; case .pdf: .pdf; case .svg: .svg; case .html: .html } } }
    func data(_ k: Kind) async -> Data? { switch k { case .png: await png(); case .pdf: await pdf(); case .svg: svg(); case .html: Data(document(saved: true).utf8) } }
    func fileName(_ k: Kind) -> String { let t = String(title.map { "/:\\?*\"<>|".contains($0) || $0.isNewline ? "-" : $0 }.prefix(80)); return (t.isEmpty ? "Skyglide" : t) + "." + k.rawValue }

    // MARK: Measured
    /// Every line of text that is meant to be read: where it stands, and how large it is.
    struct Line { let text: String, rect: CGRect, size: CGFloat, bold: Bool, block: Int }
    func lines() async -> [Line] {
        _ = await ready()
        let r = await js("""
        const out = [], ids = new Map(), walk = document.createTreeWalker(document.querySelector('.canvas'), NodeFilter.SHOW_TEXT);
        for (let n; n = walk.nextNode();) { const t = n.textContent.trim(), p = n.parentElement; if (!t || p.closest('style, title, desc, defs, [aria-hidden=true]')) continue;
          const c = getComputedStyle(p); if (c.visibility === 'hidden' || c.display === 'none') continue;
          let b = p.closest('text') || p; while (!b.closest('text') && getComputedStyle(b).display === 'inline' && b.parentElement) b = b.parentElement;
          if (!ids.has(b)) ids.set(b, ids.size); p.setAttribute('data-seen', '');
          const m = b.ownerSVGElement && b.getScreenCTM ? b.getScreenCTM() : null, k = m ? Math.hypot(m.a, m.b) : 1, g = document.createRange(); g.selectNodeContents(n);
          const rows = []; for (const q of g.getClientRects()) { if (q.width < 1) continue; const l = rows.at(-1); if (l && Math.abs(l.y - q.y) < 3) { l.w = Math.max(l.x + l.w, q.right) - Math.min(l.x, q.x); l.x = Math.min(l.x, q.x); } else rows.push({ x: q.x, y: q.y, w: q.width, h: q.height }); }
          let clip = null; for (let a = p; a && !a.classList?.contains('canvas'); a = a.parentElement) { if (a.namespaceURI.endsWith('svg') && a.localName !== 'svg') continue; if (getComputedStyle(a).overflowX !== 'visible') { const z = a.getBoundingClientRect(); clip = clip ? { l: Math.max(clip.l, z.left), t: Math.max(clip.t, z.top), r: Math.min(clip.r, z.right), b: Math.min(clip.b, z.bottom) } : { l: z.left, t: z.top, r: z.right, b: z.bottom }; } }
          rows.forEach(q => out.push({ t: t.slice(0, 60), ...q, s: parseFloat(c.fontSize) * k, b: +c.fontWeight >= 600, i: ids.get(b), c: clip && (q.x < clip.l - 2 || q.x + q.w > clip.r + 2 || q.y + q.h * .25 < clip.t - 2 || q.y + q.h * .78 > clip.b + 2) })); }
        return out
        """) as? [[String: Any]] ?? []
        clipped = []
        return r.enumerated().map { i, d in
            func n(_ k: String) -> CGFloat { CGFloat((d[k] as? NSNumber)?.doubleValue ?? 0) }
            if d["c"] as? Bool == true { clipped.insert(i) }
            return Line(text: d["t"] as? String ?? "", rect: CGRect(x: n("x"), y: n("y"), width: n("w"), height: n("h")), size: n("s"), bold: d["b"] as? Bool ?? false, block: Int(n("i")))
        }
    }
    private var clipped: Set<Int> = [], across: [Line] = []
    /// The letters without the room above and below them that every typeface keeps.
    private static func ink(_ l: Line) -> CGRect { let h = min(l.rect.height, l.size * 0.72); return CGRect(x: l.rect.minX, y: l.rect.midY - h / 2, width: l.rect.width, height: h) }

    /// What is wrong, in words that the writer can act on: text cut off, on top of other text, too small, or hard to see. Measured on the pixels, so a picture behind the text counts too.
    func faults() async -> [String] {
        let all = await lines(), area = CGRect(origin: .zero, size: size); var out: [String] = []
        func name(_ l: Line) -> String { "\u{201C}\(l.text)\u{201D}" }
        for (i, l) in all.enumerated() {
            let k = Self.ink(l), over = [("left", -k.minX), ("right", k.maxX - area.maxX), ("top", -k.minY), ("bottom", k.maxY - area.maxY)].filter { $0.1 > 1 }.max { $0.1 < $1.1 }
            if let over { out.append("\(name(l)) runs \(Int(over.1.rounded(.up))) px over the \(over.0) edge of the canvas and is cut off.") }
            else if clipped.contains(i) { out.append("\(name(l)) is larger than the box around it and is cut off there.") }
            else if height > 0, min(k.minX, area.maxX - k.maxX, k.minY, area.maxY - k.maxY) < min(width, height) * 0.02 { out.append("\(name(l)) stands too close to the edge of the canvas.") }
            // As small as it will be seen: the whole design on a screen or a sheet about 800 points wide.
            let least = whole == 0 ? 11.5 : whole * 0.0105; if l.size < least { out.append("\(name(l)) is only \(Int(l.size)) px high, too small to read at this size. Use at least \(Int((least * 1.15).rounded(.up))) px.") }
        }
        var pairs = Set<[Int]>()
        for i in all.indices { for j in all.indices where j > i && all[i].block != all[j].block {
            let a = Self.ink(all[i]), b = Self.ink(all[j]), x = a.intersection(b); guard !x.isNull, x.width > 3, x.height > min(a.height, b.height) * 0.15, pairs.insert([all[i].block, all[j].block]).inserted else { continue }
            out.append("\(name(all[i])) and \(name(all[j])) overlap.")
        } }
        out += await touching().map { "\u{201C}\($0.0)\u{201D} runs into \u{201C}\($0.1)\u{201D} on the line below: the letters touch. Give the lines more room." }
        if all.isEmpty, await blank() { return ["The canvas is empty: nothing can be seen on it."] }
        var told = Set<Int>(); out += await dim(all).filter { told.insert($0.0.block).inserted }.map { "\(name($0.0)) is hard to see against what lies behind it: contrast \(String(format: "%.1f", $0.1)) to 1, it needs \(String(format: "%.1f", $0.2)). Change the colour of the text or of what is behind it." }
        out += across.filter { told.insert($0.block).inserted }.map { "\(name($0)) lies across the edge of what is behind it, half on one ground and half on another. Move it wholly onto one of them." }
        return out
    }
    /// Letters of one line that run into letters of the next, such as the tail of a g into a capital: seen only in the shapes of the letters, not in the boxes of the lines.
    private func touching() async -> [(String, String)] {
        let r = await js("""
        const pen = document.createElement('canvas').getContext('2d'), all = [], walk = document.createTreeWalker(document.querySelector('.canvas'), NodeFilter.SHOW_TEXT);
        for (let n; n = walk.nextNode();) { const p = n.parentElement; if (!n.data.trim() || p.closest('style, title, desc, defs, [aria-hidden=true]')) continue;
          const c = getComputedStyle(p), m = p.ownerSVGElement && p.getScreenCTM ? p.getScreenCTM() : null, size = parseFloat(c.fontSize), k = m ? Math.hypot(m.a, m.b) : 1; if (c.visibility === 'hidden' || size * k < 24 || m && Math.abs(m.b) > .01) continue;
          pen.font = `${c.fontStyle} ${c.fontWeight} ${size}px ${c.fontFamily}`; const g = document.createRange();
          for (let i = 0; i < n.data.length && all.length < 600; i++) { let ch = n.data[i]; if (!ch.trim()) continue; if (c.textTransform === 'uppercase') ch = ch.toUpperCase(); g.setStart(n, i); g.setEnd(n, i + 1); const q = g.getBoundingClientRect(); if (q.width < 1) continue;
            const t = pen.measureText(ch); let x = q.x, y = q.y + t.fontBoundingBoxAscent * k;
            if (m) { const v = p.closest('text'); if (v.firstChild !== n || v.childNodes.length > 1 || i >= v.getNumberOfChars()) continue; const o = v.getStartPositionOfChar(i); x = m.a * o.x + m.e; y = m.d * o.y + m.f; }
            all.push({ ch, f: `${c.fontStyle} ${c.fontWeight} ${size * k}px ${c.fontFamily}`, x, y, l: x - t.actualBoundingBoxLeft * k, r: x + t.actualBoundingBoxRight * k, t: y - t.actualBoundingBoxAscent * k, b: y + t.actualBoundingBoxDescent * k, s: size * k, w: n.data.trim().slice(0, 40) }); } }
        // The boxes only say where to look. Whether two letters touch is seen in their own ink.
        const ink = (o, l, t, w, h) => { pen.canvas.width = w; pen.canvas.height = h; pen.font = o.f; pen.fillText(o.ch, o.x - l, o.y - t); return pen.getImageData(0, 0, w, h).data; };
        const meet = (a, b0) => { const up = Math.max(1, b0.s * .012), b = { ...b0, y: b0.y - up, t: b0.t - up },  l = Math.floor(Math.max(a.l, b.l)) - 2, t = Math.floor(b.t) - 2, w = Math.ceil(Math.min(a.r, b.r)) + 2 - l, h = Math.ceil(a.b) + 2 - t; if (w < 1 || h < 1) return false; const p = ink(a, l, t, w, h), q = ink(b, l, t, w, h); let n = 0; for (let i = 3; i < p.length; i += 4) if (p[i] > 100 && q[i] > 100) n++; return n > 3; };
        const out = [];
        for (const a of all) for (const b of all) { if (b.y - a.y < Math.min(a.s, b.s) * .4 || b.y - a.y > Math.max(a.s, b.s) * 1.6) continue; const x = Math.min(a.r, b.r) - Math.max(a.l, b.l); if (x > 1 && a.b > b.t - b.s * .012 && !out.some(o => o[0] === a.w && o[1] === b.w) && meet(a, b)) out.push([a.w, b.w]); }
        return out.slice(0, 4)
        """) as? [[String]] ?? []
        return r.compactMap { $0.count == 2 ? ($0[0], $0[1]) : nil }
    }
    private func blank() async -> Bool { guard let p = await pixels() else { return true }; let f = p.at(4, 4); return !stride(from: 0, to: p.h, by: 7).contains { y in stride(from: 0, to: p.w, by: 7).contains { p.at($0, y) != f } } }

    struct Pixels { let w: Int, h: Int, d: [UInt8]
        func at(_ x: Int, _ y: Int) -> SIMD3<UInt8> { let i = (y * w + x) * 4; return SIMD3(d[i], d[i + 1], d[i + 2]) }
        static func light(_ c: SIMD3<UInt8>) -> Double { func f(_ v: UInt8) -> Double { let x = Double(v) / 255; return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }; return 0.2126 * f(c.x) + 0.7152 * f(c.y) + 0.0722 * f(c.z) }
        static func contrast(_ a: SIMD3<UInt8>, _ b: SIMD3<UInt8>) -> Double { let x = light(a), y = light(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
    }
    private func pixels() async -> Pixels? {
        guard let cg = await picture(scale: 1)?.cgImage else { return nil }; let w = cg.width, h = cg.height; var d = [UInt8](repeating: 0, count: w * h * 4)
        guard let c = CGContext(data: &d, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h)); return Pixels(w: w, h: h, d: d)
    }
    /// The design is drawn once with its text and once without. Where the two differ is the ink, and the second picture says what lies behind it.
    private func dim(_ all: [Line]) async -> [(Line, Double, Double)] {
        across = []; guard !all.isEmpty, let with = await pixels() else { return [] }
        _ = await js("const s = document.createElement('style'); s.id = 'unseen'; s.textContent = '[data-seen]{color:transparent!important;-webkit-text-fill-color:transparent!important;-webkit-text-stroke-color:transparent!important;text-shadow:none!important;text-decoration-color:transparent!important}text[data-seen],text [data-seen]{fill:transparent!important;stroke:transparent!important}'; document.head.append(s)")
        let bare = await pixels(); _ = await js("document.getElementById('unseen')?.remove()")
        guard let bare, bare.w == with.w, bare.h == with.h else { return [] }
        var out: [(Line, Double, Double)] = []; across = all.filter { l in
            let k = Self.ink(l).insetBy(dx: 1, dy: 1), xs = stride(from: Int(k.minX), to: Int(k.maxX), by: max(1, Int(k.width / 24))).filter { $0 >= 0 && $0 < bare.w }; guard k.height > 4, k.minY >= 0, Int(k.maxY) < bare.h, xs.count > 6 else { return false }
            func edge(_ a: CGFloat, _ b: CGFloat) -> Bool { let y = [a, b].map { max(0, min(bare.h - 1, Int(k.minY + k.height * $0))) }; return xs.filter { Pixels.contrast(bare.at($0, y[0]), bare.at($0, y[1])) > 1.35 }.count * 10 > xs.count * 7 }
            // A huge word may lie over a picture on purpose, but not touch it with its feet or its head only.
            return l.size * 800 / max(width, 800) < 22 ? edge(0, 1) : edge(0.5, 1.08) && !edge(0.5, 0.7) || edge(0.5, -0.04) && !edge(0.5, 0.3)
        }
        for l in all {
            let r = l.rect.integral.intersection(CGRect(x: 0, y: 0, width: with.w, height: with.h)); guard r.width >= 2, r.height >= 2 else { continue }
            // As it is seen on a screen, the design is about 800 points wide.
            let seen = whole == 0 ? l.size : l.size * 800 / max(width, 800), need = seen >= 24 || l.bold && seen >= 18.5 ? 3.0 : 4.5
            let part = max(8, min(r.width, l.size * 2)); var worst = Double.infinity, inked = 0
            var x0 = r.minX
            while x0 < r.maxX - 2 {
                var best: [Double] = []
                for y in stride(from: Int(r.minY), to: Int(r.maxY), by: 1) { for x in Int(x0)..<Int(min(r.maxX, x0 + part)) { let a = with.at(x, y), b = bare.at(x, y); if a != b { best.append(Pixels.contrast(a, b)) } } }
                // The solid middle of the strokes, not their soft edges. A piece with next to nothing in it says nothing.
                if best.count > 12 { inked += best.count; best.sort(); worst = min(worst, best[Int(Double(best.count - 1) * 0.85)]) }
                x0 += part
            }
            if inked == 0 { out.append((l, 1, need)) } else if worst < need - 0.05 { out.append((l, worst, need)) }
        }
        return out
    }
}
/// For the bench: the same measuring without any window.
public enum DesignMeasure {
    @MainActor public static func faults(_ block: String) async -> [String] { let p = PageWindow(); await p.load(); return await p.add(block) ? await p.faults() : ["The design cannot be drawn."] }
}
