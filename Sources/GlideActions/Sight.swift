import ApplicationServices
import CoreGraphics
import Foundation
import GlideKit
import ImageIO
import UniformTypeIdentifiers

/// What the app itself says about one point of its window.
enum Under {
    struct Found: Equatable { var words: [String] = [], isSecure = false, isControl = false }
    typealias Probe = @Sendable (pid_t, CGPoint) -> Found
    /// Words in the source of a page that give away what an icon without a name does. Other class names say too little.
    static let telling: Set<String> = ["trash", "delete", "remove", "bin", "send", "pay", "buy", "checkout", "purchase", "install", "download", "publish", "logout", "signout", "unsubscribe"]

    /// The thing at the point and up to three around it, while they are small enough to be one control.
    static func look(_ pid: pid_t, _ p: CGPoint) -> Found {
        var e: AXUIElement?, out = Found()
        guard AXUIElementCopyElementAtPosition(AX.app(pid), Float(p.x), Float(p.y), &e) == .success else { return out }
        for hop in 0..<4 {
            guard let x = e, let raw = RawElement(x) else { break }
            let label = raw.label()
            if raw.isSecure(label: label) { out.isSecure = true; return out }
            if ["AXButton", "AXLink", "AXMenuItem", "AXCheckBox", "AXRadioButton", "AXPopUpButton"].contains(raw.role) { out.isControl = true }
            guard let f = raw.frame, f.contains(p), f.width <= 420, f.height <= 160, raw.role != "AXWindow", raw.role != "AXWebArea" else { break }
            let said = [label, raw.role == "AXStaticText" ? Clean.label(AX.text(raw.value) ?? "") : "", Clean.label(AX.string(x, kAXHelpAttribute) ?? "")].filter { !$0.isEmpty }
            out.words += said.filter { !out.words.contains($0) }
            if out.words.isEmpty, hop < 2 {
                let names = ((AX.value(x, "AXDOMClassList") as? [String]) ?? []) + [AX.string(x, "AXDOMIdentifier") ?? ""]
                let told = Set(names.flatMap { $0.lowercased().split { !$0.isLetter }.map(String.init) }).intersection(telling)
                if !told.isEmpty { out.words.append(told.sorted().joined(separator: " ")) }
            }
            if out.isControl { break }
            e = AX.element(x, kAXParentAttribute)
        }
        return out
    }
}

/// Showing the window to the model, and finding the places it names.
extension PictureEyes {
    /// The last picture that was sent, with what was read in it. Only ever one.
    struct Held { let id: Int, picture: WindowPicture, area: CGRect, width: Int, height: Int, texts: [PictureText], snapshot: Snapshot }
    /// How the places of one Pointing looked. Boxes are shares of the whole window, so a window that moved is no problem.
    struct Aimed { let window: CGWindowID, size: CGSize, places: [Place] }
    struct Place { let middle: CGPoint, element: Int?, words: Set<String>, print: Data?, look: [UInt8]? }

    /// Longest side of what is sent. Every model takes this size as it is, so its pixels are our pixels.
    static let longest: CGFloat = 1100
    private static let whole = CGRect(x: 0, y: 0, width: 1, height: 1)

    public func see(_ app: AppRef) async throws -> Sight {
        func no(_ why: String) -> GlideError { .unsupported("No picture can be taken of this window" + why) }
        let (before, v) = try await ax.surveyed(at: app)
        guard let v else { throw GlideError.notFound("\(app.name) window") }
        if let why = refusal(before, v) { throw no(why) }
        // A window that is just coming back from another Space, or a Mac under load, gives none for a moment. The task would go on without any picture, so it is asked once more.
        var shot = await camera.take(pid: app.pid, frame: v.window)
        if shot == nil { try? await Task.sleep(nanoseconds: 400_000_000); shot = await camera.take(pid: app.pid, frame: v.window) }
        guard let p = shot else { throw no(camera.window(pid: app.pid, frame: v.window) == nil ? ". It is not on the screen now" : "") }
        lock.withLock { taken += 1 }
        // The second look begins once the picture is taken, and goes on while the words in it are read.
        async let again = ax.surveyed(at: app)
        guard let all = await texts(p, v, app.pid)?.all else { throw no("") }
        if Self.asksForSecret(all) { throw no(Self.secret) }
        // Between the look and the picture the page may have become a bank, or asked for a password.
        let (s, now) = try await again
        guard let now, WindowCamera.isSame(now.window, v.window), s.address == before.address else { throw no(". It changed at that moment") }
        if let why = refusal(s, now) { throw no(why) }
        // Of a browser only the page itself, not its tabs and bookmarks. When the page cannot be told from them, nothing.
        let area = v.area.map(p.inPicture) ?? Self.whole
        guard !area.isNull, area.width >= 0.1, area.height >= 0.1, v.area != nil || s.address.isEmpty else { throw no(". The page in it cannot be told apart") }
        guard let (jpeg, w, h) = Self.jpeg(p, area) else { throw no("") }
        let id = ax.freshID()
        lock.withLock { held = Held(id: id, picture: p, area: area, width: w, height: h, texts: all, snapshot: s) }
        var g = Sight(id: id, jpeg: jpeg, width: w, height: h, app: app)
        g.ink = { q in Geometry(p, area).flatMap { m in m.ink(CGPoint(x: q.x / CGFloat(w) * m.size.width, y: q.y / CGFloat(h) * m.size.height)) } }
        return g
    }
    public func forget() { lock.withLock { held = nil; aimed = [:]; drawn = [:] }; cool(); (ax as? AXEyes)?.letGo() }

    static func jpeg(_ p: WindowPicture, _ area: CGRect) -> (Data, Int, Int)? {
        let part = p.pixels(area)
        guard part.width >= 8, part.height >= 8, let cut = p.image.cropping(to: part) else { return nil }
        let k = min(1, longest / max(part.width, part.height)), w = max(1, Int((part.width * k).rounded())), h = max(1, Int((part.height * k).rounded()))
        guard let c = context(w, h) else { return nil }
        c.interpolationQuality = .high; c.draw(cut, in: CGRect(x: 0, y: 0, width: w, height: h))
        let out = NSMutableData()
        guard let small = c.makeImage(), let to = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(to, small, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(to) ? (out as Data, w, h) : nil
    }
    private static func context(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }

    // MARK: From the picture to the screen
    public func aim(_ kind: Pointing.Kind, _ path: [Aim], what: String, sight: Int?, in s: Snapshot) async throws -> Pointing {
        guard path.count >= (kind == .drag ? 2 : 1), path.count <= 12, kind == .drag || path.count == 1 else { throw GlideError.unsupported("a tap has one place, a drag has 2 to 12") }
        let h = lock.withLock { held }, usesPicture = path.contains { if case .element = $0 { return false }; return true }
        if usesPicture { guard let h, h.id == sight, h.snapshot.app == s.app else { throw GlideError.notFound("the picture these places are from") } }
        var seen = h?.id == sight ? h?.picture.frame : nil; if seen == nil { seen = try await ax.surveyed(at: s.app).1?.window }
        guard let frame = seen else { throw GlideError.notFound("\(s.app.name) window") }
        guard let window = usesPicture ? h?.picture.window : camera.window(pid: s.app.pid, frame: frame) else { throw GlideError.notFound("\(s.app.name) window") }
        var spots: [Pointing.Spot] = [], places: [Place] = []
        for a in try path.map({ try Self.worked(out: $0, h) }) {
            switch a {
            case .made: continue      // became a pixel above
            case .element(let id):
                guard let e = s.elements.first(where: { $0.id == id }), let f = e.frame, f.width > 0, f.height > 0, frame.contains(CGPoint(x: f.midX, y: f.midY)) else { throw GlideError.notFound("e\(id)") }
                let at = Self.drop(f, from: kind == .drag ? spots.last?.at : nil), words = [e.label, e.role == "text" ? e.value ?? "" : ""].filter { !$0.isEmpty }
                spots.append(.init(at: at, element: id, words: words, near: Self.words(at, texts: [], elements: s.elements, window: frame).near))
                places.append(Place(middle: Self.share(at, frame), element: id, words: Set(words), print: nil, look: nil))
            case .pixel(let q):
                guard let h, q.x >= 0, q.y >= 0, q.x <= CGFloat(h.width), q.y <= CGFloat(h.height) else { throw GlideError.unsupported("\(Int(q.x)),\(Int(q.y)) lies outside the picture, which is \(h?.width ?? 0) x \(h?.height ?? 0) pixels") }
                let middle = CGPoint(x: h.area.minX + q.x / CGFloat(h.width) * h.area.width, y: h.area.minY + q.y / CGFloat(h.height) * h.area.height)
                let at = h.picture.onScreen(CGRect(origin: middle, size: .zero)).origin
                let found = under(s.app.pid, at), (on, near) = Self.words(at, texts: h.texts.map { ($0.label, h.picture.onScreen($0.box)) }, elements: h.snapshot.elements, window: frame), box = Self.around(middle, h.picture)
                let words = on + found.words.filter { !on.contains($0) }
                spots.append(.init(at: at, words: words, near: near, secret: found.isSecure))
                places.append(Place(middle: middle, element: nil, words: Set(words), print: h.picture.print(box), look: Self.look(h.picture, box)))
            }
        }
        if kind == .drag, let last = spots.popLast() {      // "Slide to pay" stands on the way, not at either end
            let texts = usesPicture ? h!.texts.map { ($0.label, h!.picture.onScreen($0.box)) } : [], on = Self.crossed(path: spots.map(\.at) + [last.at], texts: texts, elements: s.elements, window: frame), known = Set(last.words + last.near + spots.flatMap(\.words))
            spots.append(.init(at: last.at, element: last.element, words: last.words, near: last.near + on.filter { !known.contains($0) }, secret: last.secret))
        }
        let id = ax.freshID()
        lock.withLock { if aimed.count > 24 { aimed = [:] }; aimed[id] = Aimed(window: window, size: frame.size, places: places) }
        return Pointing(id: id, kind, spots, what: String(what.prefix(80)))
    }
    /// A figure becomes the pixel it leads to: measured at full size, then put on a whole point of the screen, where a mouse can stand.
    private static func worked(out a: Aim, _ h: Held?) throws -> Aim {
        guard case .made(let g) = a else { return a }
        guard let h, let m = Geometry(h.picture, h.area) else { throw GlideError.notFound("the picture these places are from") }
        let kx = m.size.width / CGFloat(h.width), ky = m.size.height / CGFloat(h.height)
        guard let big = Figure(g.kind, g.points.map { CGPoint(x: $0.x * kx, y: $0.y * ky) }), let p = m.place(big, unit: m.size.width / max(1, h.area.width * h.picture.frame.width), controls: controls(h, m.size)) else { throw GlideError.notFound("something drawn at every place named for \(g.kind.rawValue)") }
        let share = CGPoint(x: h.area.minX + p.x / m.size.width * h.area.width, y: h.area.minY + p.y / m.size.height * h.area.height), at = h.picture.onScreen(CGRect(origin: share, size: .zero)).origin
        let back = Self.share(CGPoint(x: at.x.rounded(), y: at.y.rounded()), h.picture.frame)
        return .pixel(CGPoint(x: (back.x - h.area.minX) / h.area.width * CGFloat(h.width), y: (back.y - h.area.minY) / h.area.height * CGFloat(h.height)))
    }
    /// The buttons, links and fields of that look, in pixels of the picture at its full size. A large one is what is drawn in, not something in the way.
    private static func controls(_ h: Held, _ size: CGSize) -> [CGRect] {
        h.snapshot.elements.compactMap { e in
            guard !Role.containers.contains(e.role), !["text", "image", "heading"].contains(e.role), !e.isFromPicture, let f = e.frame, f.width > 0, f.height > 0, Survey.share(f, of: h.picture.frame) < 0.2 else { return nil }
            let r = h.picture.inPicture(f); guard !r.isNull else { return nil }
            return CGRect(x: (r.minX - h.area.minX) / h.area.width * size.width, y: (r.minY - h.area.minY) / h.area.height * size.height, width: r.width / h.area.width * size.width, height: r.height / h.area.height * size.height)
        }
    }
    private static func named(_ elements: [ScreenElement], _ window: CGRect) -> [(String, CGRect)] {
        elements.compactMap { e in
            let t = e.label.isEmpty && e.role == "text" ? e.value ?? "" : e.label
            guard !t.isEmpty, let f = e.frame, f.width > 0, f.height > 0, Survey.share(f, of: window) < 0.2, !Role.containers.contains(e.role) else { return nil }; return (t, f)
        }
    }
    /// The words a drag passes over.
    static func crossed(path: [CGPoint], texts: [(String, CGRect)], elements: [ScreenElement], window: CGRect) -> [String] {
        var on: [String] = []
        for (a, b) in zip(path, path.dropFirst()) {
            let n = max(1, Int(hypot(b.x - a.x, b.y - a.y) / 8))
            for (t, f) in texts + named(elements, window) where !on.contains(t) && (0...n).contains(where: { i in let k = CGFloat(i) / CGFloat(n); return f.insetBy(dx: -4, dy: -4).contains(CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)) }) { on.append(t) }
        }
        return Array(on.prefix(12))
    }
    /// The words that lie on a point, and those beside it, from both pairs of eyes. A large area says nothing about one point in it.
    static func words(_ p: CGPoint, texts: [(String, CGRect)], elements: [ScreenElement], window: CGRect) -> (on: [String], near: [String]) {
        var on: [String] = [], near: [String] = []
        for (t, f) in texts + named(elements, window) {
            if f.insetBy(dx: -4, dy: -4).contains(p) { if !on.contains(t) { on.append(t) } }
            else if f.insetBy(dx: -40, dy: -26).contains(p), !near.contains(t) { near.append(t) }
        }
        return (Array(on.prefix(6)), Array(near.filter { !on.contains($0) }.prefix(6)))
    }
    private static func share(_ p: CGPoint, _ f: CGRect) -> CGPoint { CGPoint(x: (p.x - f.minX) / f.width, y: (p.y - f.minY) / f.height) }
    /// The middle of an item. Where something is put down on it, a little further on: a list changes its order once the middle is passed.
    static func drop(_ f: CGRect, from a: CGPoint?) -> CGPoint {
        guard let a, !f.contains(a) else { return CGPoint(x: f.midX, y: f.midY) }
        let dx = f.midX - a.x, dy = f.midY - a.y
        return abs(dy) >= abs(dx) ? CGPoint(x: f.midX, y: f.midY + (dy < 0 ? -1 : 1) * min(20, f.height / 4)) : CGPoint(x: f.midX + (dx < 0 ? -1 : 1) * min(20, f.width / 4), y: f.midY)
    }
    /// 40 points each way around a place.
    private static func around(_ m: CGPoint, _ p: WindowPicture) -> CGRect {
        CGRect(x: m.x, y: m.y, width: 0, height: 0).insetBy(dx: -20 / p.frame.width, dy: -20 / p.frame.height).intersection(whole)
    }
    /// That part of a picture in 16 by 16 dots: enough to tell a shape and its colour, too coarse for an edge that is drawn a little softer.
    static func look(_ p: WindowPicture, _ box: CGRect) -> [UInt8]? {
        guard let cut = p.image.cropping(to: p.pixels(box)), let c = context(16, 16) else { return nil }
        c.interpolationQuality = .high; c.draw(cut, in: CGRect(x: 0, y: 0, width: 16, height: 16))
        guard let d = c.data else { return nil }
        return Array(UnsafeRawBufferPointer(start: d, count: 16 * 16 * 4))
    }
    static func isAlike(_ a: [UInt8]?, _ b: [UInt8]?) -> Bool {
        guard let a, let b, a.count == b.count else { return false }
        let off = zip(a, b).map { abs(Int($0) - Int($1)) }
        guard off.reduce(0, +) <= a.count * 8 else { return false }       // out of 255, on average
        // A thin icon that became another one changes few dots, but those a lot.
        return stride(from: 0, to: off.count, by: 4).filter { i in off[i..<min(i + 4, off.count)].contains { $0 > 56 } }.count <= 8
    }

    // MARK: Right before the mouse is used
    /// The places as they are on the screen now, in the window they belong to. Throws when something else lies there, or when the window may not be looked at any more.
    func confirm(_ t: Pointing, in s: Snapshot) async throws -> (path: [CGPoint], window: CGWindowID, picture: WindowPicture?) {
        let gone = GlideError.notFound("“\(t.what)”, the window has changed there")
        guard let was = lock.withLock({ aimed[t.id] }), was.places.count == t.path.count else { throw gone }
        if t.remembered == true { return try await recall(t, was, in: s) }
        let (now, v) = try await ax.surveyed(at: s.app)
        guard let v, abs(v.window.width - was.size.width) <= 2, abs(v.window.height - was.size.height) <= 2, now.address == s.address else { throw gone }
        let why = refusal(now, v), drawn = was.places.contains { $0.element == nil }
        if drawn, let why { throw GlideError.unsupported("Skyglide cannot use the mouse here" + why) }
        if v.holdsSecret { throw GlideError.unsupported("Skyglide cannot use the mouse here" + Self.secret) }
        let p = why == nil ? await camera.take(pid: s.app.pid, frame: v.window) : nil
        if p != nil { lock.withLock { taken += 1 } }
        if drawn { guard let p, p.window == was.window else { throw gone } }
        guard let window = p?.window ?? camera.window(pid: s.app.pid, frame: v.window), window == was.window else { throw gone }
        var out: [CGPoint] = [], fresh: [PictureText]?
        for (i, (spot, old)) in zip(t.path, was.places).enumerated() {
            if let id = old.element {
                guard let e = s.elements.first(where: { $0.id == id }) else { throw gone }
                if e.isFromPicture { let f = try await find(e, in: s).spot; out.append(Self.drop(f, from: t.kind == .drag ? out.last : nil)); continue }
                guard let n = now.elements.first(where: { $0.id == id }), n.role == e.role, n.label == e.label, let f = n.frame, v.window.contains(CGPoint(x: f.midX, y: f.midY)) else { throw gone }
                out.append(Self.drop(f, from: t.kind == .drag ? out.last : nil)); continue
            }
            guard let p else { throw gone }
            let at = p.onScreen(CGRect(origin: old.middle, size: .zero)).origin, box = Self.around(old.middle, p); out.append(at)
            // On the way of a drag nothing is pressed.
            if t.kind == .drag, i > 0, i < t.path.count - 1 { continue }
            let hit = under(s.app.pid, at); if hit.isSecure || spot.secret { throw GlideError.unsupported("Skyglide does not touch password fields") }
            if t.kind == .hover { continue }        // resting there presses nothing, and what moves about is often just what is pointed at
            if old.print != nil, p.print(box) == old.print, hit.words.allSatisfy(old.words.contains) { continue }
            guard Self.isAlike(old.look, Self.look(p, box)) else { throw gone }
            // It looks alike, but one other letter would mean something else.
            if fresh == nil { fresh = await texts(p, v, s.app.pid)?.all }
            guard let fresh else { throw gone }
            if Self.asksForSecret(fresh) { throw GlideError.unsupported("Skyglide cannot use the mouse here" + Self.secret) }
            let words = Self.words(at, texts: fresh.map { ($0.label, p.onScreen($0.box)) }, elements: now.elements, window: v.window).on
            guard Set(words + hit.words) == old.words else { throw gone }
        }
        return (out, window, p)
    }
    /// The same for places remembered from one look: the first click may have hidden what stood at the others, which is why they were remembered.
    /// Gone or covered by something without words is fine. A new word, a dialog, another page or a password field is not.
    private func recall(_ t: Pointing, _ was: Aimed, in s: Snapshot) async throws -> (path: [CGPoint], window: CGWindowID, picture: WindowPicture?) {
        let gone = GlideError.notFound("“\(t.what)”, something else is there now"), (now, v) = try await ax.surveyed(at: s.app)
        func dialogs(_ s: Snapshot) -> Int { s.elements.filter { ["AXSheet", "AXDialog"].contains($0.axRole) }.count }
        guard let v, abs(v.window.width - was.size.width) <= 2, abs(v.window.height - was.size.height) <= 2, now.address == s.address, dialogs(now) <= dialogs(s) else { throw gone }
        if let why = v.holdsSecret ? Self.secret : refusal(now, v) { throw GlideError.unsupported("Skyglide cannot use the mouse here" + why) }
        guard let p = await camera.take(pid: s.app.pid, frame: v.window), p.window == was.window, let fresh = await texts(p, v, s.app.pid)?.all else { throw gone }
        lock.withLock { taken += 1 }
        if Self.asksForSecret(fresh) { throw GlideError.unsupported("Skyglide cannot use the mouse here" + Self.secret) }
        let path = try zip(t.path, was.places).map { spot, old in
            let at = p.onScreen(CGRect(origin: old.middle, size: .zero)).origin, hit = under(s.app.pid, at)
            if hit.isSecure || spot.secret { throw GlideError.unsupported("Skyglide does not touch password fields") }
            let known = Set((Array(old.words) + spot.words).map(AXEyes.fold)), words = Self.words(at, texts: fresh.map { ($0.label, p.onScreen($0.box)) }, elements: now.elements, window: v.window).on + hit.words
            guard words.map(AXEyes.fold).allSatisfy({ known.contains($0) || $0.isEmpty }) else { throw gone }
            return at
        }
        return (path, p.window, p)
    }
    /// Whether a click at this point meets that very element. A button inside a row is another thing than the row, and was never judged.
    func isOnly(_ e: ScreenElement, at p: CGPoint, _ app: AppRef) -> Bool {
        func fold(_ s: String) -> String { AXEyes.fold(s) }
        let hit = under(app.pid, p), own = fold(e.label + " " + (e.value ?? "")).trimmingCharacters(in: .whitespaces)
        // The label of a row holds the words of its buttons too, so those cannot tell the two apart.
        if e.role == "row", hit.isControl { return false }
        return !hit.isSecure && hit.words.allSatisfy { let w = fold($0); return own.contains(w) || !own.isEmpty && w.contains(own) }
    }
    /// The window that a look at this app reads.
    func window(of app: AppRef) async throws -> CGWindowID? { try await ax.surveyed(at: app).1.flatMap { camera.window(pid: app.pid, frame: $0.window) } }
    /// True once the window looks different. Nil when it cannot be seen any more, which is a change too.
    func hasChanged(since p: WindowPicture, anywhere app: AppRef) async -> Bool? {
        guard let (s, v) = try? await ax.surveyed(at: app), let v, refusal(s, v) == nil, let now = await camera.take(pid: app.pid, frame: p.frame), now.window == p.window else { return nil }
        lock.withLock { taken += 1 }
        return now.print() != p.print()
    }
}
