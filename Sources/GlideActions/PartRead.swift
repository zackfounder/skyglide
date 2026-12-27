import Accelerate
import CoreGraphics
import Foundation
import GlideKit

/// Reads again only the part of a window that has changed since the last picture.
enum PartRead {
    /// Above this share of the window reading everything is no slower.
    static let most = 0.5

    /// macOS draws one still window a little differently from picture to picture: a single one and a live one by up to 8 of 255 where measured, and an edge of a pixel or two can flicker. Nobody could read anything in that.
    static let grain: Float = 10, thin = 4

    /// The rows of two pictures that really differ, with a look at how much in every place of each. True at the end to stop.
    static func rows(_ x: UnsafeRawPointer, _ i: Int, _ y: UnsafeRawPointer, _ j: Int, _ w: Int, _ h: Int, _ f: (Int, [Float]) -> Bool) {
        let n = w * 4, l = vDSP_Length(n); var p = [Float](repeating: 0, count: n), q = p
        for r in 0..<h where memcmp(x + r * i, y + r * j, n) != 0 {
            vDSP_vfltu8((x + r * i).assumingMemoryBound(to: UInt8.self), 1, &p, 1, l); vDSP_vfltu8((y + r * j).assumingMemoryBound(to: UInt8.self), 1, &q, 1, l)
            var most: Float = 0; vDSP_vsub(p, 1, q, 1, &q, 1, l); vDSP_maxmgv(q, 1, &most, l)
            if most > grain, f(r, q) { return }
        }
    }
    /// The smallest box that holds every changed pixel, 0 to 1 from the top left. Empty when nothing changed, nil when the two cannot be compared.
    static func changed(_ a: WindowPicture, _ b: WindowPicture) -> CGRect? {
        guard a.window == b.window, a.frame.size == b.frame.size, a.image.width == b.image.width, a.image.height == b.image.height, a.image.bitsPerPixel == 32, b.image.bitsPerPixel == 32, a.image.bitmapInfo == b.image.bitmapInfo else { return nil }
        let w = a.image.width, h = a.image.height, i = a.image.bytesPerRow, j = b.image.bytesPerRow
        return a.withBytes { x, n in b.withBytes { y, m -> CGRect? in
            guard n >= (h - 1) * i + w * 4, m >= (h - 1) * j + w * 4 else { return nil }
            var top = -1, bottom = -1, across = [Float](repeating: 0, count: w * 4), next = across
            rows(x, i, y, j, w, h) { r, d in if top < 0 { top = r }; bottom = r; vDSP_vmaxmg(d, 1, across, 1, &next, 1, vDSP_Length(w * 4)); swap(&across, &next); return false }
            guard top >= 0, let left = across.firstIndex(where: { $0 > grain }).map({ $0 / 4 }), let right = across.lastIndex(where: { $0 > grain }).map({ $0 / 4 }), bottom - top + 1 >= thin, right - left + 1 >= thin else { return .zero }
            return CGRect(x: Double(left) / Double(w), y: Double(top) / Double(h), width: Double(right - left + 1) / Double(w), height: Double(bottom - top + 1) / Double(h))
        } ?? nil } ?? nil
    }
    /// What has to be read: the change with some room around it, and every old text that it touches, whole.
    static func box(_ change: CGRect, _ old: [PictureText], in p: WindowPicture, area: CGRect) -> CGRect? {
        let dx = 16 / p.frame.width, dy = 16 / p.frame.height
        var r = change.insetBy(dx: -dx, dy: -dy), before = CGRect.null
        while r != before { before = r; for t in old where t.box.insetBy(dx: -dx / 2, dy: -dy / 4).intersects(r) { r = r.union(t.box.insetBy(dx: -dx / 2, dy: -dy / 2)) } }
        r = r.intersection(area)
        return r.isNull || r.width * r.height > most * area.width * area.height ? nil : r
    }
    /// The texts of the whole window after such a change, and whether there was any to speak of. Nil when all of it has to be read.
    static func texts(_ p: WindowPicture, since old: (picture: WindowPicture, texts: [PictureText]), area: CGRect) async -> (all: [PictureText], isNew: Bool)? {
        guard let change = changed(old.picture, p) else { return nil }
        if change.isEmpty || !change.intersects(area) { return (old.texts, false) }
        guard let box = box(change, old.texts, in: p, area: area), let new = await PictureReader.read(p, area: box) else { return nil }
        return (ordered(old.texts.filter { !$0.box.intersects(box) } + new), true)
    }
    /// Line by line, then from left to right, as `PictureReader.lines` does.
    static func ordered(_ all: [PictureText]) -> [PictureText] {
        var rows: [[PictureText]] = []
        for t in all.sorted(by: { $0.box.midY < $1.box.midY }) {
            if let i = rows.lastIndex(where: { r in let b = r[0].box; return b.minY < t.box.midY && t.box.midY < b.maxY && t.box.minY < b.midY && b.midY < t.box.maxY }) { rows[i].append(t) } else { rows.append([t]) }
        }
        return rows.flatMap { $0.sorted { $0.box.minX < $1.box.minX } }
    }
}

extension PictureEyes: WakingEyes {
    /// How long one wait lasts at most in a window that is watched by picture. After it, the rules about pictures are asked again.
    static let glimpse = 200.0

    public func change(in app: AppRef, within ms: Double, naming: String?) async {
        guard let cam = camera as? any WarmCamera, let seen = lock.withLock({ drawn[app.pid] }) else {
            if let w = ax as? any WakingEyes { await w.change(in: app, within: ms, naming: naming) } else { await AXEyes.nap(ms) }
            return
        }
        let began = reflexNow(), end = began + min(ms, Self.glimpse)
        cam.warm(pid: app.pid, frame: seen.frame)
        // A window that moves all the time is not read all the time.
        await AXEyes.nap(min(end, seen.ended + min(150, seen.took)) - began)
        await withTaskGroup(of: Void.self) { g in
            g.addTask { [ax] in
                // Only a real announcement ends the wait early here: the picture tells the rest.
                if let w = ax as? any WakingEyes { await w.change(in: app, within: end - reflexNow(), naming: naming) } else { await AXEyes.nap(end - reflexNow()) }
            }
            g.addTask { while !Task.isCancelled, reflexNow() < end { if let c = cam.changedAt(app.pid), c > seen.at { return }; await AXEyes.nap(3) } }
            await g.next(); g.cancelAll()
        }
    }
}
