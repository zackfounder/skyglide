import AppKit
import SwiftUI

/// The mark is the ink line itself: one stroke that ends just short of a small ring.
public enum GlideIcon {
    /// 18 pt template image for the menu bar.
    @MainActor public static func menuBar(active: Bool = false, hearing: Bool = false, sensitive: Bool = false) -> NSImage {
        let i = NSImage(size: CGSize(width: 18, height: 18), flipped: false) { r in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            mark(c, in: r.insetBy(dx: 1.25, dy: 1.25), width: 1.5, stroke: .black, dot: .black, filled: active)
            if hearing { c.setFillColor(.black); for i in 0..<3 { c.fillEllipse(in: CGRect(x: 10.6 + CGFloat(i) * 2.5, y: 1.5, width: 1.4, height: 1.4)) } }
            if sensitive { c.setFillColor(.black); c.fillEllipse(in: CGRect(x: 1.4, y: 13.2, width: 3.2, height: 3.2)); c.fill(CGRect(x: 2.4, y: 10.6, width: 1.2, height: 3.4)) }      // a keyhole, top left
            return true
        }
        i.isTemplate = true; i.accessibilityDescription = hearing ? "Skyglide, microphone on" : "Skyglide"; return i
    }

    /// Unit square, y up. The stroke is written once and scaled everywhere.
    private static func mark(_ c: CGContext, in r: CGRect, width: CGFloat, stroke: NSColor, dot: NSColor, filled: Bool = false) {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
        c.setLineCap(.round); c.setLineJoin(.round); c.setLineWidth(width)
        c.setStrokeColor(stroke.cgColor)
        c.move(to: p(0, 0.36))
        c.addCurve(to: p(0.32, 0.38), control1: p(0.09, 0.66), control2: p(0.20, 0.68))
        c.addCurve(to: p(0.70, 0.52), control1: p(0.44, 0.08), control2: p(0.57, 0.14))
        c.strokePath()
        let d: CGFloat = 0.23, box = CGRect(x: r.minX + 0.77 * r.width, y: r.minY + 0.68 * r.height, width: d * r.width, height: d * r.height)
        c.setStrokeColor(dot.cgColor); c.setFillColor(dot.cgColor); c.addEllipse(in: box); c.drawPath(using: filled ? .fillStroke : .stroke)
    }

    /// Paper tile, ink stroke, clay ring. Flat colour only.
    public static func app(pixels n: Int) -> CGImage {
        let s = CGFloat(n), c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let pal = Palette.light, tile = CGRect(x: s * 100 / 1024, y: s * 100 / 1024, width: s * 824 / 1024, height: s * 824 / 1024)
        let shape = RoundedRectangle(cornerRadius: s * 185 / 1024, style: .continuous).path(in: tile).cgPath
        c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -s * 10 / 1024), blur: s * 20 / 1024, color: NSColor.black.withAlphaComponent(0.22).cgColor)
        c.addPath(shape); c.setFillColor(NSColor(hex: pal.paper).cgColor); c.fillPath(); c.restoreGState()
        c.addPath(shape); c.setStrokeColor(NSColor(hex: pal.line).cgColor); c.setLineWidth(max(1, s * 4 / 1024)); c.strokePath()
        // Small sizes need a heavier stroke and less margin to stay readable.
        let small = n <= 32, inset = tile.width * (small ? 0.17 : 0.22)
        mark(c, in: tile.insetBy(dx: inset, dy: inset).offsetBy(dx: 0, dy: -tile.height * 0.02), width: s * (small ? 64 : n <= 64 ? 48 : 34) / 1024, stroke: NSColor(hex: pal.ink), dot: NSColor(hex: pal.accent))
        return c.makeImage()!
    }
    public static func png(pixels: Int) -> Data { NSBitmapImageRep(cgImage: app(pixels: pixels)).representation(using: .png, properties: [:])! }

    /// A complete .icns file, written by hand so no tool is needed.
    public static func icns() -> Data {
        func be(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(v).bigEndian) { Data($0) } }
        var body = Data()
        for (type, px) in [("icp4", 16), ("icp5", 32), ("ic11", 32), ("ic12", 64), ("ic07", 128), ("ic13", 256), ("ic08", 256), ("ic14", 512), ("ic09", 512), ("ic10", 1024)] {
            let d = png(pixels: px); body += Data(type.utf8) + be(d.count + 8) + d
        }
        return Data("icns".utf8) + be(body.count + 8) + body
    }
}
