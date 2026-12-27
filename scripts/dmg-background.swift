// Draws Resources/dmg-background.tiff: paper, one line of ink and a few words. Run once: swift scripts/dmg-background.swift
import AppKit
let size = CGSize(width: 600, height: 400), ink = NSColor(srgbRed: 0x24 / 255, green: 0x21 / 255, blue: 0x1D / 255, alpha: 1), clay = NSColor(srgbRed: 0xB8 / 255, green: 0x61 / 255, blue: 0x3F / 255, alpha: 1)
func draw(_ scale: CGFloat) -> NSBitmapImageRep {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    r.size = size; NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    NSColor(srgbRed: 0xF7 / 255, green: 0xF4 / 255, blue: 0xEC / 255, alpha: 1).setFill(); CGRect(origin: .zero, size: size).fill()
    func words(_ t: String, _ f: NSFont, _ y: CGFloat, _ c: NSColor) { let s = NSAttributedString(string: t, attributes: [.font: f, .foregroundColor: c]), z = s.size(); s.draw(at: CGPoint(x: (size.width - z.width) / 2, y: y)) }
    let serif = NSFont(descriptor: NSFont.systemFont(ofSize: 24, weight: .semibold).fontDescriptor.withDesign(.serif)!, size: 24)!
    words("Skyglide", serif, 338, ink)
    words("Drag Skyglide to Applications, then open it there.", .systemFont(ofSize: 13), 312, ink.withAlphaComponent(0.7)); words("Glissez Skyglide dans Applications, puis ouvrez-le.", .systemFont(ofSize: 13), 293, ink.withAlphaComponent(0.7))
    // From the app to the folder, with the same line the app draws. Icons sit at y 190 from the top.
    let p = NSBezierPath(); p.lineWidth = 2; p.lineCapStyle = .round; p.lineJoinStyle = .round; clay.setStroke()
    p.move(to: CGPoint(x: 246, y: 206)); p.curve(to: CGPoint(x: 352, y: 210), controlPoint1: CGPoint(x: 278, y: 230), controlPoint2: CGPoint(x: 316, y: 188)); p.move(to: CGPoint(x: 341, y: 219)); p.line(to: CGPoint(x: 353, y: 210)); p.line(to: CGPoint(x: 340, y: 202)); p.stroke()
    NSGraphicsContext.restoreGraphicsState(); return r
}
let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/dmg-background.tiff")
try! NSBitmapImageRep.representationOfImageReps(in: [draw(1), draw(2)], using: .tiff, properties: [.compressionMethod: NSBitmapImageRep.TIFFCompression.lzw.rawValue])!.write(to: out)
