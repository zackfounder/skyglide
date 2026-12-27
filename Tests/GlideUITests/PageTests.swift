import WebKit
import XCTest
import GlideKit
@testable import GlideUI

@MainActor final class PageTests: XCTestCase {
    static let sample = [
        #"{"t":"title","text":"Why interest makes money grow faster and faster","sub":"Each year you earn interest on the interest of the years before."}"#,
        #"{"t":"facts","items":[{"label":"Put in","value":"€1,000"},{"label":"After 30 years","value":"€7,612","note":"at 7% a year"},{"label":"Without compounding","value":"€3,100"}]}"#,
        #"{"t":"heading","text":"The gap opens late"}"#,
        #"{"t":"text","text":"For ten years the two lines look **almost the same**. Then they part.\n\n- Time matters more than the amount\n- Small rates add up"}"#,
        #"{"t":"chart","kind":"line","title":"Compounding pulls away after year ten","sub":"Value of €1,000 at 7%","unit":"€","x":[0,5,10,15,20,25,30],"series":[{"name":"Compound","y":[1000,1403,1967,2759,3870,5427,7612]},{"name":"Simple","y":[1000,1350,1700,2050,2400,2750,3100]}],"note":"Exact, no fees or tax."}"#,
        #"{"t":"chart","kind":"bar","title":"Growth in each decade","unit":"€","x":["First","Second","Third"],"series":[{"name":"Gain","y":[967,1903,3742]}]}"#,
        #"{"t":"chart","kind":"bar","title":"Grouped, with a limit","unit":"%","x":["Mon","Tue","Wed","Thu"],"series":[{"name":"A","y":[12,18,-6,9]},{"name":"B","y":[8,11,4,15]},{"name":"C","y":[5,3,9,7]}],"mark":{"value":14,"label":"Limit"}}"#,
        #"{"t":"chart","kind":"stacked","title":"Stacked","unit":"TWh","x":["2020","2021","2022"],"series":[{"name":"Wind","y":[12,18,26]},{"name":"Solar","y":[8,11,14]}]}"#,
        #"{"t":"chart","kind":"hbar","title":"Long names go sideways","unit":"km/h","x":["Peregrine falcon in a dive","Cheetah","Sailfish","Usain Bolt"],"series":[{"name":"Speed","y":[389,104,110,44.7]}]}"#,
        #"{"t":"chart","kind":"scatter","title":"Scatter","unit":"kg","xunit":"cm","x":[150,162,171,180,191],"series":[{"name":"People","y":[50,61,68,79,90]}]}"#,
        #"{"t":"explore","title":"Try your own numbers","vars":[{"name":"p","label":"Start amount","min":100,"max":10000,"step":100,"value":1000,"unit":"€"},{"name":"r","label":"Yearly rate","min":0,"max":15,"step":0.5,"value":7,"unit":"%"}],"x":{"name":"t","label":"year","min":0,"max":40},"expr":"p*(1+r/100)^t","unit":"€"}"#,
        #"{"t":"scene","title":"A water molecule","camera":[20,15],"objects":[{"shape":"sphere","at":[0,0.4,0],"r":0.95,"color":1,"label":"Oxygen"},{"shape":"sphere","at":[-1.5,-0.8,0],"r":0.6,"color":"muted","label":"Hydrogen"},{"shape":"sphere","at":[1.5,-0.8,0],"r":0.6,"color":"muted","label":"Hydrogen"},{"shape":"tube","from":[0,0.4,0],"to":[-1.5,-0.8,0],"r":0.15,"color":"line"},{"shape":"tube","from":[0,0.4,0],"to":[1.5,-0.8,0],"r":0.15,"color":"line"},{"shape":"torus","at":[0,0,0],"r":2.6,"tube":0.02,"color":2,"alpha":0.5}],"note":"The bend is what makes water stick to itself."}"#,
        #"{"t":"scene","title":"Short forms","camera":[20,30],"objects":[{"shape":"cylinder","r":0.8,"h":0.6,"color":"muted","label":"Hub"},{"shape":"box","at":[2,0,0],"size":[2.6,0.1,0.7],"rot":[25,0,0],"color":2,"copies":{"n":9,"axis":"y"},"label":"Blade"},{"shape":"path","points":[[-4,2,0],[-1,1.8,0],[1,1,0],[4,-1,0]],"r":0.06,"color":1,"arrow":true,"label":"Air"},{"shape":"arrow","from":[0,0.5,0],"to":[0,2.5,0],"r":0.08,"color":3},{"shape":"path","points":[[3.6,0,0],[0,0,3.6],[-3.6,0,0],[0,0,-3.6]],"closed":true,"r":0.05,"color":5}]}"#,
        #"{"t":"flow","title":"Where the money goes","nodes":[{"id":"a","label":"You save","note":"€1,000"},{"id":"b","label":"The bank lends it"},{"id":"c","label":"Interest is paid"},{"id":"d","label":"It joins your savings"}],"links":[["a","b"],["b","c","7%"],["a","d"],["c","d"],["d","b","again"]]}"#,
        #"{"t":"steps","title":"How to use it","items":[{"title":"Start early","text":"Ten more years doubles the result."},{"title":"Leave it alone"}]}"#,
        #"{"t":"example","title":"Léa and Tom","text":"Léa saves €50 a month from 20 to 30, then stops. Tom starts at 30 and saves until 60."}"#,
        #"{"t":"table","title":"Side by side","head":["","Compound","Simple"],"rows":[["10 years","€1,967","€1,700"],["30 years","€7,612","€3,100"]]}"#,
        #"{"t":"sources","items":[{"title":"Compound interest","url":"https://en.wikipedia.org/wiki/Compound_interest"},{"title":"No link","url":"javascript:alert(1)"}]}"#]

    /// Study cards keep their answer closed until it is pressed, letters keep their lines, and one press takes all of it.
    func testATextOfItsOwn() async throws {
        let p = PageWindow(); await p.load(); await js(p, "glide.begin('Writing', false)")
        for b in [#"{"t":"title","text":"Cells","copy":true}"#, #"{"t":"words","text":"Dear Lea,\nsee **these**:\n1. one\n2. two\n<img src=x>"}"#, #"{"t":"cards","items":[{"q":"Where is the DNA?","a":"In the nucleus"}]}"#, #"{"t":"cards","items":[{"q":"What builds proteins?","a":"Ribosomes"}]}"#, #"{"t":"code","text":"a = 1\n  b = 2","copy":true}"#] { let ok = await p.add(b); XCTAssertTrue(ok, b) }
        let bad = await p.add(#"{"t":"cards","items":[]}"#); XCTAssertFalse(bad)
        let r = await js(p, "return [document.querySelectorAll('.card').length, document.querySelectorAll('.card[open]').length, document.querySelectorAll('[data-t=cards]').length, document.querySelectorAll('.words br').length, document.querySelectorAll('.words ol li').length, document.querySelectorAll('img').length].join()") as? String
        XCTAssertEqual(r, "2,0,1,1,2,0")
        let open = await js(p, "document.querySelector('.cards + .btn').click(); return document.querySelectorAll('.card[open]').length") as? Int; XCTAssertEqual(open, 2)
        let t = await js(p, "return glide.words()") as? String; XCTAssertEqual(t, "Dear Lea,\nsee these:\n1. one\n2. two\n<img src=x>\n\nWhere is the DNA?\nIn the nucleus\n\nWhat builds proteins?\nRibosomes\n\na = 1\n  b = 2")
        await js(p, "glide.begin('Again', false)"); let none = await js(p, "return glide.words()") as? String; XCTAssertEqual(none, "")
    }
    func testDrawsEveryBlockAndNothingElse() async throws {
        let p = PageWindow(); await p.load(); await js(p, "glide.begin('Writing', false)")
        for b in Self.sample { let ok = await p.add(b); XCTAssertTrue(ok, String(b.prefix(60))) }
        for bad in [#"{"t":"nope"}"#, #"{"t":"constructor"}"#, "[]", "null", #"{"t":"chart","kind":"line","x":[],"series":[]}"#, #"{"t":"explore","expr":"fetch(1)","vars":[]}"#, #"{"t":"explore","expr":"constructor(1)","vars":[]}"#] { let ok = await p.add(bad); XCTAssertFalse(ok, bad) }
        // Words are words: markup is shown, never run, and only web links are links.
        _ = await p.add(##"{"t":"text","text":"<img src=x onerror=\"window.hit=1\"><script>window.hit=1</script>"}"##)
        let r = await js(p, "return [document.querySelectorAll('img').length, String(window.hit), document.querySelectorAll('a').length, document.querySelectorAll('.block').length]") as? [Any]
        XCTAssertEqual(r?[0] as? Int, 0); XCTAssertEqual(r?[1] as? String, "undefined"); XCTAssertEqual(r?[2] as? Int, 1); XCTAssertEqual(r?[3] as? Int, Self.sample.count + 1)
        // No way out: no network, no other page.
        let net = await js(p, "try { await fetch('https://example.com'); return 'open' } catch (e) { return 'closed' }") as? String; XCTAssertEqual(net, "closed")
        await js(p, "location.href = 'https://example.com'"); try await Task.sleep(for: .milliseconds(300)); XCTAssertEqual(p.web?.url?.absoluteString ?? "about:blank", "about:blank")
    }
    func testOnlyShortAddressesAreLinksAndTheyShowWhereTheyGo() async throws {
        let p = PageWindow(); await p.load(); await js(p, "glide.begin('Writing', false)")
        let long = String(repeating: "a", count: 200), q = String(repeating: "b", count: 40)
        let urls = ["https://www.nasa.gov/black-holes?page=2", "https://evil.example/\(long)", "https://evil.example/?q=\(q)", "https://words:here@evil.example/", "javascript:alert(1)"]
        let ok = await p.add(#"{"t":"sources","items":["# + urls.map { "{\"title\":\"S\",\"url\":\"\($0)\"}" }.joined(separator: ",") + "]}"); XCTAssertTrue(ok)
        let r = await js(p, "return [[...document.querySelectorAll('a')].map(a => a.href).join(' '), document.querySelector('.sources li').textContent, document.querySelectorAll('.sources li').length]") as? [Any]
        XCTAssertEqual(r?[0] as? String, urls[0]); XCTAssertEqual(r?[1] as? String, "S nasa.gov/black-holes"); XCTAssertEqual(r?[2] as? Int, 5)
    }
    /// GLIDE_PAGE=file.jsonl[,file...] and GLIDE_SHOTS=folder render pages in light and dark.
    func testShots() async throws {
        let env = ProcessInfo.processInfo.environment; guard let folder = env["GLIDE_PAGE_SHOTS"] else { throw XCTSkip("GLIDE_PAGE_SHOTS=folder") }
        let files = env["GLIDE_PAGE"]?.split(separator: ",").map(String.init) ?? [], width = Double(env["GLIDE_PAGE_WIDTH"] ?? "880")!
        var pages = files.map { (($0 as NSString).lastPathComponent, (try? String(contentsOfFile: $0, encoding: .utf8))?.components(separatedBy: "\n") ?? []) }; if pages.isEmpty { pages = [("sample", Self.sample)] }
        for (name, blocks) in pages { for dark in [false, true] {
            let p = PageWindow(); await p.load(); let w = p.web!; w.setValue(false, forKey: "windowOcclusionDetectionEnabled"); w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let win = NSWindow(contentRect: CGRect(x: -20000, y: 0, width: width, height: 800), styleMask: .borderless, backing: .buffered, defer: false); win.isReleasedWhenClosed = false; win.contentView = w; win.orderBack(nil)
            await js(p, "window.said = []; console.log = (...a) => said.push(a.join(' ')); glide.begin('Writing', \(name.hasPrefix("fr")))"); for b in blocks where !b.isEmpty { let ok = await p.add(b); if !ok { print("NOT DRAWN", b.prefix(100), await js(p, "return said.splice(0).join()") ?? "") } }; await js(p, "glide.done('')"); if env["GLIDE_PAGE_OPEN"] != nil { await js(p, "document.querySelectorAll('.deeper').forEach(d => d.open = true)") }
            let h = await js(p, "return document.documentElement.scrollHeight") as? Double ?? 800
            win.setContentSize(CGSize(width: width, height: h)); try await Task.sleep(for: .milliseconds(Int(env["GLIDE_PAGE_WAIT"] ?? "900")!))
            let img = try await w.takeSnapshot(configuration: nil), rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
            try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/\(name)-\(dark ? "dark" : "light").png")); win.orderOut(nil)
        } }
    }
    /// The steps shown while a page is written, and the model that is built part by part. GLIDE_LIVE_SHOTS=folder also saves pictures of it.
    func testStepsAndAModelBuiltLive() async throws {
        let env = ProcessInfo.processInfo.environment, folder = env["GLIDE_LIVE_SHOTS"], p = PageWindow(); await p.load(); let w = p.web!; w.setValue(false, forKey: "windowOcclusionDetectionEnabled")
        w.appearance = NSAppearance(named: env["GLIDE_LIVE_DARK"] == nil ? .aqua : .darkAqua)
        let win = NSWindow(contentRect: CGRect(x: -20000, y: 0, width: 880, height: 800), styleMask: .borderless, backing: .buffered, defer: false); win.isReleasedWhenClosed = false; win.contentView = w; win.orderBack(nil); defer { win.orderOut(nil) }
        var n = 0
        func shot() async throws { n += 1; guard let folder else { return }; let i = try await w.takeSnapshot(configuration: nil); try NSBitmapImageRep(data: i.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/live\(n).png")) }
        func wait(_ ms: Int) async throws { try await Task.sleep(for: .milliseconds(ms)) }
        let blocks = env["GLIDE_PAGE"].flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }?.components(separatedBy: "\n") ?? Self.sample, scene = try XCTUnwrap(blocks.first { $0.contains("\"t\":\"scene\"") })
        let d = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(scene.utf8)) as? [String: Any]), parts = try XCTUnwrap(d["objects"] as? [[String: Any]])
        func text(_ o: Any) throws -> String { String(decoding: try JSONSerialization.data(withJSONObject: o), as: UTF8.self) }
        await js(p, "window.faults = []; addEventListener('error', e => faults.push(e.message)); glide.begin('Writing your page', false)")
        await p.step(#"{"id":"story","kind":"title","n":0}"#); await p.step(#"{"id":"numbers","kind":"search","label":"jet engine turbine temperature 2026"}"#); try await wait(500); try await shot()
        for b in blocks where b.contains("\"t\":\"title\"") { _ = await p.add(b) }
        await p.step(#"{"id":"story","kind":"steps","n":2,"label":"The compressor packs it tight"}"#)
        for (i, o) in parts.enumerated() {
            await p.step(try text(["id": "picture", "kind": "scene", "n": i + 1, "label": o["label"] ?? "", "head": ["title": d["title"] ?? "", "camera": d["camera"] ?? [25, 20]], "parts": [o]] as [String: Any])); try await wait(110)
            if i == parts.count / 3 { try await shot() }
        }
        try await wait(300); try await shot()
        let live = await js(p, "return document.querySelectorAll('canvas').length + ',' + document.querySelectorAll('.desk li').length") as? String; XCTAssertEqual(live, "1,1")
        for b in blocks where !b.isEmpty && !b.contains("\"t\":\"title\"") { let ok = await p.add(b); XCTAssertTrue(ok) }
        await p.step(#"{"id":"story","end":true}"#); await p.step(#"{"id":"picture","end":true}"#); await p.step(#"{"id":"numbers","end":true}"#); await js(p, "glide.done('')"); try await wait(400); try await shot(); try await wait(1500)
        let end = await js(p, "return [document.querySelectorAll('canvas').length, document.querySelectorAll('.desk').length, document.querySelectorAll('.made li').length, document.querySelectorAll('.scene').length, faults.join()].join()") as? String
        let n3 = blocks.filter { $0.contains("\"t\":\"scene\"") }.count; XCTAssertEqual(end, "\(n3),0,4,\(n3),", "each model once, no panel left, four steps told, no errors")
    }
    /// A second function of the same name silently replaces the first: that is how the 3D models once broke.
    func testNoNameIsUsedTwiceInThePage() throws {
        // The page's own text, as the window gets it.
        var names: [String] = []
        for line in PageWindow.html().components(separatedBy: "\n") {
            guard let r = line.range(of: "^(function|const|let) [A-Za-z0-9]+", options: .regularExpression) else { continue }
            names.append(String(line[r].split(separator: " ")[1]))
        }
        XCTAssertGreaterThan(names.count, 10); XCTAssertEqual(names.count, Set(names).count, "a name is used twice")
    }
    /// A page on a window off the screen, really laid out. `still` is Reduce Motion.
    private func page(width: Double = 880, still: Bool = false, dark: Bool = false) async -> (PageWindow, NSWindow) {
        let p = PageWindow(); await p.load(); let w = p.web!; w.setValue(false, forKey: "windowOcclusionDetectionEnabled"); w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        if still {
            w.configuration.userContentController.addUserScript(.init(source: "const m = window.matchMedia.bind(window); window.matchMedia = q => q.includes('reduced-motion') ? { matches: true, addEventListener() {} } : m(q)", injectionTime: .atDocumentStart, forMainFrameOnly: true))
            p.webViewWebContentProcessDidTerminate(w); await p.load()
        }
        let win = NSWindow(contentRect: CGRect(x: -20000, y: 0, width: width, height: 800), styleMask: .borderless, backing: .buffered, defer: false); win.isReleasedWhenClosed = false; win.contentView = w; win.orderBack(nil); return (p, win)
    }
    private func save(_ p: PageWindow, _ name: String) async throws {
        guard let folder = ProcessInfo.processInfo.environment["GLIDE_PAGE_SHOTS"] else { return }
        let img = try await p.web!.takeSnapshot(configuration: nil); try NSBitmapImageRep(data: img.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
    }
    private static let model = PageTests.sample.first { $0.contains("A water molecule") }!

    /// Two seconds turn the model by the same angle, whatever the screen's rate.
    func testAModelTurnsByTheClockNotByTheFrame() async throws {
        let (p, win) = await page(); defer { win.orderOut(nil) }
        func turned(_ rate: Int) async -> Double {
            await js(p, "window.requestAnimationFrame = () => 0; glide.begin('W', false)"); _ = await p.add(Self.model)
            return await js(p, "const f = document.querySelector('.model'); f.frame(1e7); const a = f.view().yaw; for (let i = 1; i <= 2 * \(rate); i++) f.frame(1e7 + i * 1000 / \(rate)); return f.view().yaw - a") as? Double ?? 0
        }
        let slow = await turned(60), fast = await turned(120); XCTAssertEqual(slow, 0.32, accuracy: 0.002); XCTAssertEqual(slow, fast, accuracy: 0.001)
    }
    func testZoomKeepsItsLimitsAndKeysTurn() async throws {
        let (p, win) = await page(); defer { win.orderOut(nil) }; await js(p, "glide.begin('W', false)"); _ = await p.add(Self.model)
        let r = await js(p, """
        const f = document.querySelector('.model'), c = f.querySelector('canvas'), out = [], key = k => c.dispatchEvent(new KeyboardEvent('keydown', { key: k, bubbles: true })), pinch = d => c.dispatchEvent(new WheelEvent('wheel', { deltaY: d, ctrlKey: true, cancelable: true }));
        c.dispatchEvent(new WheelEvent('wheel', { deltaY: -500, cancelable: true })); out.push(f.view().zoom); pinch(-500); out.push(f.view().zoom); pinch(5000); out.push(f.view().zoom); key('0'); out.push(f.view().zoom);
        const y = f.view().yaw; key('ArrowRight'); out.push(+(f.view().yaw - y).toFixed(2)); return out
        """) as? [Double]
        XCTAssertEqual(r, [1, 2.5, 0.6, 1, 0.12], "plain scrolling never zooms, a pinch stays within its limits, 0 goes back, an arrow turns")
    }
    /// Every name has a line that ends on its part. Pointing at one fades the others, a click keeps it so, Escape brings all back.
    func testANameIsJoinedToItsPartAndFadesTheRest() async throws {
        let (p, win) = await page(still: true); defer { win.orderOut(nil) }; await js(p, "glide.begin('W', false)"); _ = await p.add(Self.model); try await Task.sleep(for: .milliseconds(500))
        let strong = "const c = document.querySelector('canvas'), g = c.getContext('webgl'), a = new Uint8Array(c.width * c.height * 4); g.readPixels(0, 0, c.width, c.height, g.RGBA, g.UNSIGNED_BYTE, a); let n = 0; for (let i = 3; i < a.length; i += 4) if (a[i] > 250) n++; return n / (a.length / 4)"
        let all = await js(p, strong) as? Double ?? 0; try await save(p, "names")
        let ends = await js(p, "const c = document.querySelector('canvas'), r = c.getBoundingClientRect(); return [...document.querySelectorAll('.end')].map(e => +e.getAttribute('cx') > 0 && +e.getAttribute('cx') < r.width && +e.getAttribute('cy') > 0 && +e.getAttribute('cy') < r.height)") as? [Bool]
        XCTAssertEqual(ends, [true, true, true])
        await js(p, "document.querySelectorAll('.tag')[1].dispatchEvent(new PointerEvent('pointerenter'))"); try await Task.sleep(for: .milliseconds(400)); let some = await js(p, strong) as? Double ?? 0; try await save(p, "one-name")
        XCTAssertGreaterThan(all, 0.05); XCTAssertGreaterThan(some, 0.005, "its own part stays"); XCTAssertLessThan(some, all * 0.6, "the others fade")
        await js(p, "const t = document.querySelectorAll('.tag')[1]; t.click(); t.dispatchEvent(new PointerEvent('pointerleave'))"); try await Task.sleep(for: .milliseconds(300)); let kept = await js(p, strong) as? Double ?? 0; XCTAssertEqual(kept, some, accuracy: 0.002)
        await js(p, "document.querySelector('.tag').dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))"); try await Task.sleep(for: .milliseconds(300)); let back = await js(p, strong) as? Double ?? 0; XCTAssertEqual(back, all, accuracy: 0.002)
    }
    /// A block waits until it is scrolled into view, but printing and Reduce Motion never leave one out.
    func testBlocksWaitForTheReaderButNeverForPrintOrReduceMotion() async throws {
        let waiting = "return document.querySelectorAll('.later').length"
        for still in [false, true] {
            let (p, win) = await page(still: still); defer { win.orderOut(nil) }; await js(p, "glide.begin('W', false)"); for b in Self.sample { _ = await p.add(b) }; await js(p, "glide.done('')"); try await Task.sleep(for: .milliseconds(500))
            let late = await js(p, waiting) as? Int ?? -1, sweeps = await js(p, "return document.querySelectorAll('[data-sweep]').length") as? Int
            XCTAssertEqual(sweeps, 1, "the title only, because this page opens with figures")
            if still {
                XCTAssertEqual(late, 0); let moving = await js(p, "const f = document.querySelector('.model'), a = f.view().yaw; await new Promise(r => setTimeout(r, 300)); return document.getAnimations().length + Math.abs(f.view().yaw - a)") as? Double; XCTAssertEqual(moving, 0, "nothing moves by itself")
            } else {
                XCTAssertGreaterThan(late, 5); await js(p, "scrollTo(0, 1200)"); try await Task.sleep(for: .milliseconds(400)); let after = await js(p, waiting) as? Int ?? -1; XCTAssertLessThan(after, late)
                await js(p, "dispatchEvent(new Event('beforeprint'))"); let print = await js(p, waiting) as? Int; XCTAssertEqual(print, 0)
            }
        }
    }
    func testTheRequestStandsAsTheTitleUntilThePageHasItsOwn() async throws {
        let p = PageWindow(); await p.load(); p.web?.setValue(false, forKey: "windowOcclusionDetectionEnabled"); await p.begin(title: "How does a jet engine work", language: .fr); defer { p.window?.close() }
        let look = "return [[...document.querySelectorAll('h1')].map(h => h.textContent).join('|'), document.querySelector('.desk').previousElementSibling.className, document.querySelector('.now b').textContent].join()"
        let first = await js(p, look) as? String; XCTAssertEqual(first, "How does a jet engine work,ask,Je prépare la page"); try await Task.sleep(for: .milliseconds(400)); try await save(p, "waiting")
        await p.quick("L’air entre, brûle et pousse."); await p.step(#"{"id":"a","kind":"search","label":"jet engine"}"#); try await Task.sleep(for: .milliseconds(400)); try await save(p, "waiting-quick")
        _ = await p.add(#"{"t":"title","text":"Suck, squeeze, bang, blow"}"#); let then = await js(p, "return [...document.querySelectorAll('h1')].map(h => h.textContent).join('|')") as? String; XCTAssertEqual(then, "Suck, squeeze, bang, blow")
    }
    func testThePageFollowsTheChosenLook() async throws {
        let s = GlideSettings(), p = PageWindow(); s.values.appearance = .dark; p.settings = s; await p.begin(title: "T", language: .en); defer { p.window?.close() }
        let paper = "return getComputedStyle(document.documentElement).getPropertyValue('--paper').trim()"
        XCTAssertEqual(p.window?.appearance?.name, .darkAqua); let night = await js(p, paper) as? String; XCTAssertEqual(night, "#1F1D1A")
        s.values.appearance = .light; try await Task.sleep(for: .milliseconds(200)); XCTAssertEqual(p.window?.appearance?.name, .aqua); let day = await js(p, paper) as? String; XCTAssertEqual(day, "#F7F4EC")
        s.values.appearance = .system; try await Task.sleep(for: .milliseconds(200)); XCTAssertNil(p.window?.appearance)
    }
    /// Bars grow from zero, also below it, and only the one the title speaks of keeps the clay.
    func testBarsGrowFromTheZeroLineAndTheStoryStandsOut() async throws {
        let (p, win) = await page(width: 480); defer { win.orderOut(nil) }; await js(p, "glide.begin('W', false)")
        _ = await p.add(#"{"t":"chart","kind":"bar","title":"Lisbon lost more than Rome (again)","unit":"€","x":["Rome","Lisbon","C++ (x"],"series":[{"name":"Gain","y":[5,-8,3]}]}"#)
        let r = await js(p, "const z = +document.querySelector('svg .axis').getAttribute('y1'), m = [...document.querySelectorAll('.mark')]; return [m.map(x => x.style.fill).join(), m.every(x => Math.abs(parseFloat(x.style.transformOrigin.split(' ')[1]) - z) < .5), m.map(x => { const b = x.getBBox(); return Math.abs(b.y + b.height - z) < .5 ? 'up' : Math.abs(b.y - z) < .5 ? 'down' : 'off'; }).join(), +document.querySelector('.plot svg').getAttribute('viewBox').split(' ')[2]]") as? [Any]
        XCTAssertEqual(r?[0] as? String, "var(--rest),var(--c1),var(--rest)"); XCTAssertEqual(r?[1] as? Bool, true); XCTAssertEqual(r?[2] as? String, "up,down,up"); XCTAssertEqual(r?[3] as? Int, 432, "drawn for the room it has, so its words keep their size")
    }
    /// Losses only: the zero line stays inside the drawing, so no bar climbs over the title.
    func testBarsThatAllLoseHangInsideTheDrawing() async throws {
        let (p, win) = await page(); defer { win.orderOut(nil) }; await js(p, "glide.begin('W', false)")
        for (kind, series) in [("bar", #"{"name":"A","y":[-5,-8,-3]}"#), ("bar", #"{"name":"A","y":[-5,-8,-3]},{"name":"B","y":[-2,-4,-6]}"#), ("area", #"{"name":"A","y":[-5,-8,-3]}"#)] {
            _ = await p.add(#"{"t":"chart","kind":"\#(kind)","title":"T","x":["A1","B1","C1"],"series":[\#(series)]}"#)
            let r = await js(p, "const s = [...document.querySelectorAll('.plot svg')].at(-1), h = +s.getAttribute('viewBox').split(' ')[3], b = [...s.querySelectorAll('.mark, .wash')].map(m => m.getBBox()); return b.length > 0 && b.every(m => m.y >= 0 && m.y + m.height <= h)") as? Bool
            XCTAssertEqual(r, true, kind + series)
        }
    }
    func testTheClayGoesToTheNameTheTitleReallySays() async throws {
        let (p, win) = await page(); defer { win.orderOut(nil) }; await js(p, "glide.begin('W', false)")
        for (title, x, want) in [("Paris Nord beats Paris", #"["Paris","Paris Nord"]"#, 1), ("Prices from 2010 to 2020", #"["2010","2020"]"#, -1), ("2020 was the peak", #"["2010","2020"]"#, 1)] {
            _ = await p.add(#"{"t":"chart","kind":"bar","title":"\#(title)","x":\#(x),"series":[{"name":"A","y":[5,8]}]}"#)
            let r = await js(p, "const m = [...[...document.querySelectorAll('.plot svg')].at(-1).querySelectorAll('.mark')].map(m => m.style.fill); return m.includes('var(--rest)') ? m.indexOf('var(--c1)') : -1") as? Int; XCTAssertEqual(r, want, title)
        }
    }
    /// In a narrow window every bar still has its name, and a long word in a key figure wraps instead of being cut.
    func testNothingIsLeftOutInANarrowWindow() async throws {
        let (p, win) = await page(width: 480); defer { win.orderOut(nil) }; await js(p, "glide.begin('W', true)")
        _ = await p.add(#"{"t":"chart","kind":"bar","title":"T","unit":"%","x":["Consommation","Industrie","Transports","Agriculture","Bâtiment"],"series":[{"name":"2010","y":[12,18,6,9,14]},{"name":"2020","y":[8,11,4,15,9]}]}"#)
        _ = await p.add(#"{"t":"facts","items":[{"label":"Mot","value":"Anticonstitutionnellement"},{"label":"Loyer","value":"1 250 000 €"}]}"#)
        let r = await js(p, "const t = [...document.querySelectorAll('.plot svg text')].map(x => x.textContent); return [['Consommation','Industrie','Transports','Agriculture','Bâtiment'].every(x => t.includes(x)), [...document.querySelectorAll('.facts dd')].every(d => d.scrollWidth <= d.clientWidth)]") as? [Bool]; XCTAssertEqual(r, [true, true])
    }
    /// A model far down the page, or folded away, prints complete and with its names. Afterwards it sleeps again and only wakes when it is seen.
    func testAModelTheReaderNeverReachedPrintsWhole() async throws {
        let (p, win) = await page(); defer { win.orderOut(nil) }; await js(p, "glide.begin('W', false)"); for b in Self.sample where !b.contains(#""t":"scene""#) { _ = await p.add(b) }
        _ = await p.add(Self.model); _ = await p.add(Self.model.replacingOccurrences(of: #""t":"scene""#, with: #""t":"scene","more":1"#)); await js(p, "glide.done('')"); try await Task.sleep(for: .milliseconds(1200))
        let lit = "[...document.querySelectorAll('canvas')].map(c => { const g = c.getContext('webgl'), a = new Uint8Array(c.width * c.height * 4); g.readPixels(0, 0, c.width, c.height, g.RGBA, g.UNSIGNED_BYTE, a); let n = 0; for (let i = 3; i < a.length; i += 4) if (a[i] > 250) n++; return n / (a.length / 4); })"
        let r = await js(p, "dispatchEvent(new Event('beforeprint')); const n = \(lit), t = [...document.querySelectorAll('.tag')].map(t => t.style.opacity + t.style.transform); dispatchEvent(new Event('afterprint')); return [n.every(x => x > .05), t.length === 6 && t.every(x => x === '1none'), !document.querySelector('.deeper').open]") as? [Bool]
        XCTAssertEqual(r, [true, true, true], "whole, named, folded again")
        // The shadow is the whole model's too: soft, dark and see through.
        let soft = "(() => { const c = document.querySelector('canvas'), g = c.getContext('webgl'), a = new Uint8Array(c.width * c.height * 4); g.readPixels(0, 0, c.width, c.height, g.RGBA, g.UNSIGNED_BYTE, a); let n = 0; for (let i = 3; i < a.length; i += 4) if (a[i] > 12 && a[i] < 130 && a[i - 3] < 25) n++; return n / (a.length / 4); })()"
        let shadow = await js(p, "dispatchEvent(new Event('beforeprint')); const n = \(soft); dispatchEvent(new Event('afterprint')); return n") as? Double ?? 0; XCTAssertGreaterThan(shadow, 0.03)
        let turned = await js(p, "const f = document.querySelector('.model'), a = f.view().yaw; await new Promise(r => setTimeout(r, 400)); return f.view().yaw - a") as? Double; XCTAssertEqual(turned, 0, "out of sight, nothing is drawn")
        await js(p, "document.querySelector('.model').scrollIntoView()"); try await Task.sleep(for: .milliseconds(500)); let awake = await js(p, "const f = document.querySelector('.model'), a = f.view().yaw; await new Promise(r => setTimeout(r, 400)); return f.view().yaw - a") as? Double ?? 0; XCTAssertGreaterThan(awake, 0.01)
    }
    /// Let go while moving and the model glides on, then rests. Hold still first and it stays. With Reduce Motion it never glides.
    func testAModelGlidesAfterADragAndComesToRest() async throws {
        let drag = "const f = document.querySelector('.model'), c = f.querySelector('canvas'), wait = ms => new Promise(r => setTimeout(r, ms)), at = (t, x) => c.dispatchEvent(new PointerEvent(t, { clientX: x, clientY: 200, pointerId: 1, bubbles: true })); c.setPointerCapture = () => {}; at('pointerdown', 300); for (let i = 1; i < 7; i++) { await wait(16); at('pointermove', 300 + i * 12); } if (hold) await wait(120); at('pointerup', 372); const a = f.view().yaw; await wait(1600); const b = f.view().yaw; await wait(1000); return [b - a, f.view().yaw - b]"
        for (still, hold) in [(false, false), (false, true), (true, false)] {
            let (p, win) = await page(still: still); defer { win.orderOut(nil) }; await js(p, "glide.begin('W', false)"); _ = await p.add(Self.model); try await Task.sleep(for: .milliseconds(200))
            let r = await js(p, "const hold = \(hold); " + drag) as? [Double] ?? []; XCTAssertEqual(r.count, 2); guard r.count == 2 else { continue }
            if still || hold { XCTAssertEqual(r[0], 0, accuracy: 0.0001) } else { XCTAssertGreaterThan(r[0], 0.1); XCTAssertLessThan(r[0], 2.1) }; XCTAssertEqual(r[1], 0, accuracy: 0.02, "at rest")
        }
    }
    /// The hint only speaks of names when the model has some.
    func testTheHintSpeaksOfNamesOnlyWhenThereAreSome() async throws {
        let (p, win) = await page(); defer { win.orderOut(nil) }; await js(p, "glide.begin('W', false)"); _ = await p.add(#"{"t":"scene","title":"M","objects":[{"shape":"sphere"}]}"#); _ = await p.add(Self.model)
        let r = await js(p, "return [...document.querySelectorAll('.hint')].map(h => h.textContent.includes('name'))") as? [Bool]; XCTAssertEqual(r, [false, true])
    }
    /// GLIDE_PRINT=file.pdf saves the page the way it prints.
    func testPrintShot() async throws {
        guard let out = ProcessInfo.processInfo.environment["GLIDE_PRINT"] else { throw XCTSkip("GLIDE_PRINT=file.pdf") }
        let (p, win) = await page(dark: true); defer { win.orderOut(nil) }; let file = ProcessInfo.processInfo.environment["GLIDE_PAGE"].flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }?.components(separatedBy: "\n") ?? Self.sample
        await js(p, "glide.begin('W', false)"); for b in file where !b.isEmpty { _ = await p.add(b) }; await js(p, "glide.done('')"); try await Task.sleep(for: .milliseconds(1800))
        let info = NSPrintInfo(dictionary: [.jobDisposition: NSPrintInfo.JobDisposition.save, .jobSavingURL: URL(fileURLWithPath: out)]), op = p.web!.printOperation(with: info); op.showsPrintPanel = false; op.showsProgressPanel = false; op.view?.frame = CGRect(x: 0, y: 0, width: 595, height: 842)
        op.runModal(for: win, delegate: nil, didRun: nil, contextInfo: nil); try await Task.sleep(for: .seconds(4)); XCTAssertTrue(FileManager.default.fileExists(atPath: out))
    }
    /// The model itself must be visible, not only its frame. Drawn the way real pages are: with a line still being written below it, right after a table.
    func testA3DModelIsReallyDrawn() async throws {
        let p = PageWindow(); await p.load(); let w = p.web!; w.setValue(false, forKey: "windowOcclusionDetectionEnabled")
        let win = NSWindow(contentRect: CGRect(x: -20000, y: 0, width: 880, height: 800), styleMask: .borderless, backing: .buffered, defer: false); win.isReleasedWhenClosed = false; win.contentView = w; win.orderBack(nil); defer { win.orderOut(nil) }
        await js(p, "window.faults = []; addEventListener('error', e => faults.push(e.message + ' line ' + e.lineno + ':' + e.colno))")
        for (i, o) in [#"{"shape":"sphere","at":[0,0,0],"r":2,"color":1,"label":"Core"}"#, #"{"shape":"path","points":[[0,0,0],[1,2,0],[3,1,0]],"arrow":true,"color":2,"label":"Ray"}"#, #"{"shape":"torus","at":[0,0,0],"r":3,"tube":0.3,"color":5,"orbit":{"r":1,"speed":20}}"#, #"{"shape":"box","at":[2,0,0],"size":[1,2,0.2],"copies":{"n":8,"axis":"z"},"color":3,"alpha":0.4}"#, #"{"shape":"tube","from":[0,0,0],"to":[4,0,0],"r":0.2,"label":"Shaft"}"#].enumerated() {
            await js(p, "glide.begin('Grid', false)"); _ = await p.add(#"{"t":"grid","title":"T","cols":[{"name":"A","kind":"text"},{"name":"B","kind":"price"}]}"#); await js(p, "glide.begin('Writing', false)")
            let ok = await p.add(#"{"t":"scene","title":"M","camera":[25,20],"objects":["# + o + "]}"); XCTAssertTrue(ok); try await Task.sleep(for: .milliseconds(900))
            let lit = await js(p, "const c = document.querySelector('canvas'), g = c.getContext('webgl'), a = new Uint8Array(c.width * c.height * 4); g.readPixels(0, 0, c.width, c.height, g.RGBA, g.UNSIGNED_BYTE, a); let n = 0; for (let i = 3; i < a.length; i += 4) if (a[i] > 20 && a[i - 1] + a[i - 2] + a[i - 3] > 90) n++; return n / (a.length / 4)") as? Double ?? 0
            let faults = await js(p, "return faults.splice(0, 9).filter((x, i, a) => a.indexOf(x) === i).join('; ')") as? String ?? ""
            XCTAssertGreaterThan(lit, 0.002, "object \(i) is invisible"); XCTAssertEqual(faults, "", "object \(i)")
        }
    }
    @discardableResult private func js(_ p: PageWindow, _ s: String) async -> Any? { try? await p.web?.callAsyncJavaScript(s, arguments: [:], in: nil, contentWorld: .page) }
}

final class CursorTests: XCTestCase {
    /// GLIDE_CURSOR_SHOTS=folder: the moving circle and line at a few moments, drawn off the screen.
    @MainActor func testCursorShots() async throws {
        let v = OverlayView(frame: .init(x: 0, y: 0, width: 900, height: 560)), r = CGRect(x: 640, y: 330, width: 130, height: 36), a = CGPoint(x: 120, y: 60)
        let w = NSWindow(contentRect: v.frame, styleMask: .borderless, backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.isOpaque = false; w.backgroundColor = .clear; w.ignoresMouseEvents = true; w.alphaValue = 0.01; w.contentView = v
        let path = PointerGeometry.reading(in: v.frame, from: nil); XCTAssertTrue(v.frame.contains(path.boundingBoxOfPath), "it stays inside the window")
        guard let dir = ProcessInfo.processInfo.environment["GLIDE_CURSOR_SHOTS"] else { throw XCTSkip("set GLIDE_CURSOR_SHOTS") }
        w.setFrameOrigin(NSScreen.main!.frame.origin); w.orderFrontRegardless(); defer { w.close() }
        func shot(_ n: String) throws {
            let c = CGContext(data: nil, width: 900, height: 560, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.setFillColor(CGColor(gray: 0.93, alpha: 1)); c.fill(v.frame); (v.layer!.presentation() ?? v.layer!).render(in: c)
            try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: dir + "/\(n).png"))
        }
        v.draw(ring: r, line: PointerGeometry.line(from: a, to: PointerGeometry.entry(from: a, into: r)!), origin: .zero, scale: 2)
        for i in 1...4 { try await Task.sleep(nanoseconds: 130_000_000); try shot("aim\(i)") }
        v.wander(path, origin: .zero, scale: 2)
        for i in 1...4 { try await Task.sleep(nanoseconds: 900_000_000); try shot("read\(i)") }
    }
}

final class SheetTests: XCTestCase {
    private func sheet(_ rows: [[Any]]) -> Sheet { Sheet(["title": "Paris/Rome: flights", "cols": [["name": "Airline", "kind": "text"], ["name": "Price", "kind": "price"], ["name": "Stops", "kind": "stops"]], "rows": rows.map { $0.map { c in (c as? [Any]).map { ["s": $0[0], "v": $0[1]] } ?? ["s": c, "v": NSNull()] } }])! }
    /// From the page itself: sorted by price, empty columns gone, only what the filter leaves, numbers as numbers.
    @MainActor func testTheTableOnThePageBecomesASheet() async throws {
        let w = PageWindow(); await w.begin(title: "T", language: .en)
        for b in [#"{"t":"grid","title":"Flights","cols":[{"name":"Airline","kind":"text"},{"name":"Price","kind":"price"},{"name":"Time","kind":"duration"},{"name":"Rating","kind":"rating"}]}"#,
                  #"{"t":"row","c":["Air B","€1,382","11 hr 45 min",""]}"#, #"{"t":"row","c":["Jet","€1,046.50","22 hr",""]}"#, #"{"t":"row","c":["Bee","€865","11 hr 30 min",""]}"#] { let ok = await w.add(b); XCTAssertTrue(ok) }
        await w.finish(note: nil)
        let out = await w.call("return glide.sheet()"), s = try XCTUnwrap(Sheet(out))
        XCTAssertEqual(s.cols.map(\.name), ["Airline", "Price", "Time"]); XCTAssertEqual(s.rows.map { $0[0].text }, ["Bee", "Jet", "Air B"]); XCTAssertEqual(s.rows.map { $0[1].number }, [865, 1046.5, 1382])
        _ = await w.call("const f = document.querySelector('.bar input'); f.value = 'jet'; f.dispatchEvent(new Event('input')); return 1")
        let one = await w.call("return glide.sheet()"); XCTAssertEqual(Sheet(one)?.rows.count, 1); w.window?.close()
    }
    func testPastedCellsCannotBeFormulas() {
        XCTAssertEqual(Sheet.inert("=HYPERLINK(1)"), "'=HYPERLINK(1)"); XCTAssertEqual(Sheet.inert("@x"), "'@x"); XCTAssertEqual(Sheet.inert("-12"), "-12"); XCTAssertEqual(Sheet.inert("a\tb\nc"), "a b c")
        XCTAssertEqual(sheet([["=1+1", ["€865", 865.0], "x"]]).tabbed, "Airline\tPrice\tStops\n'=1+1\t€865\tx")
        XCTAssertEqual(sheet([]).fileName, "Paris-Rome- flights.xlsx")
    }
    func testExcelFileOpens() throws {
        let s = sheet([["Air <France> & co", ["€1,046", 1046.0], ["1 stop", 1.0]], ["=cmd()", ["€865", 865.0], ["Nonstop", 0.0]]]), u = FileManager.default.temporaryDirectory.appendingPathComponent("glide-\(UUID().uuidString).xlsx")
        defer { try? FileManager.default.removeItem(at: u) }
        try s.xlsx().write(to: u)
        func unzip(_ a: [String]) throws -> (Int32, String) { let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip"); p.arguments = a; p.standardOutput = o; try p.run(); let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return (p.terminationStatus, String(decoding: d, as: UTF8.self)) }
        XCTAssertEqual(try unzip(["-t", u.path]).0, 0, "checksums and sizes are right")
        let x = try unzip(["-p", u.path, "xl/worksheets/sheet1.xml"]).1
        XCTAssertTrue(x.contains("<v>1046.0</v>")); XCTAssertTrue(x.contains("Air &lt;France&gt; &amp; co")); XCTAssertTrue(x.contains("1 stop")); XCTAssertFalse(x.contains("<f>"))
        for f in ["xl/worksheets/sheet1.xml", "xl/styles.xml", "xl/workbook.xml", "[[]Content_Types].xml"] { XCTAssertNoThrow(try XMLDocument(xmlString: unzip(["-p", u.path, f]).1), f) }
        XCTAssertEqual(Sheet.column(0), "A"); XCTAssertEqual(Sheet.column(27), "AB")
    }
}
