import CoreGraphics
import Foundation

// A reflex: the model plans once, in a few typed rules, and a loop on this Mac follows them frame by frame without asking a model again.
// The words are data all the way. Nothing here runs code, names an address or types text.

/// Why a rule set was not accepted, in words the model can use to write it again.
public struct ReflexProblem: Error, Sendable, Equatable { public let text: String; public init(_ t: String) { text = t } }

public struct ReflexPlan: Sendable, Equatable {
    public enum Colour: Sendable, Hashable { case named(Name), exact(UInt32) }
    public enum Name: String, Sendable, CaseIterable { case red, orange, yellow, green, cyan, blue, purple, pink, brown, white, grey, black }
    public enum Shape: String, Sendable, CaseIterable { case circle, square, rectangle, triangle }
    /// Something of one look. Nothing named means whatever stands out from the background.
    public struct Thing: Sendable, Hashable {
        public var colour: Colour?, shape: Shape?, moving = false
        /// The least width or height, as a share of the area's longer side, in percent.
        public var least = 0.0
        public init(_ c: Colour? = nil, _ s: Shape? = nil, moving: Bool = false, least: Double = 0) { colour = c; shape = s; self.moving = moving; self.least = least }
    }
    /// Shares are percent of the page, or of the window where there is no page: left, top, right, bottom.
    public enum Area: Sendable, Hashable { case page, element(Int), share(Part) }
    /// A place as shares from 0 to 1. CGRect itself can be a key only from macOS 15 on.
    public struct Part: Sendable, Hashable {
        public let left: Double, top: Double, right: Double, bottom: Double
        public init(_ r: CGRect) { left = r.minX; top = r.minY; right = r.maxX; bottom = r.maxY }
        public var rect: CGRect { CGRect(x: left, y: top, width: right - left, height: bottom - top) }
    }
    public enum What: Sendable, Hashable { case thing(Thing), change, text(String), like(Area), near(threat: Thing, me: Thing)
        /// Nothing of that look is there, such as the ground where a gap comes.
        case gone(Thing)
        /// These words were said, or nil: a sound began. Of the app in this window only.
        case heard(String?)
        /// Places that light up one after another, or signs that are shown one after another. It is over once nothing new has come for a moment.
        case order
        /// The one among several of the same look that was marked for a moment, once all of them stand still again.
        case marked(Thing)
        /// A moving thing, at the moment its middle is on the middle of that area.
        case reaches(Thing, Area)
    }
    public enum Do: Sendable, Hashable { case click, clickIn(Area), key(String), drag(to: Area), dodge(String, String)
        /// Go to where it will arrive, the opposite of dodge.
        case catching(String, String)
        /// Lead a snake to its food, with the four arrow keys.
        case steer
        /// The pointer rests on the thing and goes where it goes. Nothing is pressed.
        case follow
        /// The key stays down for as long as the thing is seen, while the other rules go on.
        case hold(String)
        /// Drags the thing onto another one in that area, nil: the one of its own colour.
        case bring(to: Thing?, Area)
        /// One line from the thing to the other one, round everything of that look, nil: round whatever stands out.
        case trace(to: Thing, Area, around: Thing?)
        /// Presses what lit up, or types the letters and digits that were shown, in the same order. Then it watches for the next one.
        case repeatOrder, typeOrder
        var name: String { switch self { case .click, .clickIn: "click"; case .key: "key"; case .drag, .bring: "drag"; case .dodge: "dodge"; case .catching: "catch"; case .steer: "steer"; case .follow: "follow"; case .hold: "hold"; case .trace: "draw"; case .repeatOrder: "repeat"; case .typeOrder: "type" } }
    }
    /// What must not be there at that moment, such as a red square while a sound asks for a press.
    public struct Guard: Sendable, Hashable { public let what: What, area: Area; public init(_ w: What, in a: Area = .page) { what = w; area = a } }
    public struct Rule: Sendable, Hashable {
        public let what: What, area: Area, act: Do
        /// The same spot gets another press only after it was gone, or after this many milliseconds.
        public var again = 400.0, unless: Guard?
        public init(_ w: What, in a: Area = .page, _ d: Do, again: Double = 400, unless: Guard? = nil) { what = w; area = a; act = d; self.again = again; self.unless = unless }
    }
    public struct Ending: Sendable, Hashable { public let what: What, area: Area; public init(_ w: What, in a: Area = .page) { what = w; area = a } }

    public var seconds: Double, presses: Int, rules: [Rule], endings: [Ending]
    public init(seconds: Double, presses: Int, rules: [Rule], endings: [Ending] = []) { self.seconds = seconds; self.presses = presses; self.rules = rules; self.endings = endings }

    public static let mostSeconds = 120.0, mostPresses = 1_800, mostRules = 6, mostEndings = 3
    /// What a rule set usually asks for as its most. A minute of targets needs more: up to `mostPresses`, which is what the gate lets through in two minutes.
    static let usualPresses = 300
    /// A snake is one long game with four arrow keys and nothing else. Cut off in the middle, it dies while nobody steers.
    public static let longestSteer = (seconds: 900.0, presses: 6_000)
    public var onlySteers: Bool { !rules.isEmpty && rules.allSatisfy { $0.act == .steer } }
    public var isWithinLimits: Bool { onlySteers ? seconds <= Self.longestSteer.seconds && presses <= Self.longestSteer.presses : seconds <= Self.mostSeconds && presses <= Self.mostPresses }
    /// Keys that move or pick something in a game. No shortcut, no Return, no Delete and no Escape: those send, submit, delete or stop.
    public static let keys: Set<String> = Set(["left", "right", "up", "down", "space"] + "abcdefghijklmnopqrstuvwxyz0123456789".map(String.init))
    /// Those that may stay down. Letters go by their place on a US keyboard, as games do.
    public static let held: Set<String> = ["space", "left", "right", "up", "down", "w", "a", "s", "d"]
    public static let signs = Set("abcdefghijklmnopqrstuvwxyz0123456789".map(String.init))
    static let arrows = ["left", "right", "up", "down"]
    static let opposite = ["left": "right", "right": "left", "up": "down", "down": "up"]

    public var keysUsed: Set<String> { Set(rules.flatMap { r -> [String] in switch r.act { case .key(let k): return [k]; case .dodge(let a, let b), .catching(let a, let b): return [a, b]; case .steer: return Self.arrows; case .hold(let k): return [k]; case .typeOrder: return Array(Self.signs); default: return [] } }) }
    /// Following needs the same leave as clicking, although it presses nothing: the pointer is used at places in that area.
    public var clicks: Bool { rules.contains { switch $0.act { case .click, .clickIn, .follow, .repeatOrder: return true; default: return false } } }
    /// Watching an order and giving it back fills the whole loop.
    public var repeats: Rule? { rules.first { $0.what == .order } }
    /// Some rule waits for a sound.
    public var listens: Bool { (rules.map(\.what) + rules.compactMap(\.unless?.what) + endings.map(\.what)).contains { if case .heard = $0 { return true }; return false } }
    public var follows: Bool { rules.contains { $0.act == .follow } }
    public var drags: Bool { rules.contains { switch $0.act { case .drag, .bring, .trace: return true; default: return false } } }
}

// MARK: Reading the line
extension ReflexPlan {
    private struct Words {
        var rest: ArraySlice<String>, where_: String
        func bad(_ s: String) -> ReflexProblem { ReflexProblem("\(where_): \(s)") }
        mutating func take(_ w: String) -> Bool { if rest.first?.lowercased() == w { rest.removeFirst(); return true }; return false }
        mutating func next(_ what: String) throws -> String { guard let w = rest.popFirst() else { throw bad("\(what) is missing") }; return w }
    }
    /// Splits at spaces, and at semicolons into parts. Words in quotes stay whole, and keep a quote in front so that they are never taken for a command.
    private static func parts(_ s: String) throws -> [[String]] {
        var out: [[String]] = [[]], word = "", quoted = false
        func end() { if !word.isEmpty { out[out.count - 1].append(word); word = "" } }
        for c in s {
            if "\"“”".contains(c) { if quoted { quoted = false; if word == "\"" { throw ReflexProblem("The quotes are empty") }; end() } else { end(); quoted = true; word = "\"" }; continue }
            if quoted { word.append(c); continue }
            if c == ";" { end(); out.append([]) } else if c.isWhitespace { end() } else { word.append(c) }
        }
        guard !quoted else { throw ReflexProblem("A quote is not closed") }
        end(); return out.filter { !$0.isEmpty }
    }

    /// `30s; 40 presses; when green square in e12 then click; stop when text "Game over"`
    public init(_ line: String) throws {
        guard line.count <= 1_000 else { throw ReflexProblem("This is too long. At most \(Self.mostRules) short rules") }
        var seconds: Double?, presses: Int?, rules: [Rule] = [], endings: [Ending] = []
        for p in try Self.parts(line) {
            let first = p[0].lowercased()
            if first == "when" {
                var w = Words(rest: p.dropFirst(), where_: "Rule \(rules.count + 1)"); rules.append(try Self.rule(&w))
            } else if first == "stop" {
                var w = Words(rest: p.dropFirst(), where_: "Stop \(endings.count + 1)")
                guard w.take("when") else { throw w.bad("write stop when, then what must be seen") }
                let what = try Self.what(&w), area = try Self.place(&w, "in") ?? .page
                switch what { case .near, .order, .marked, .reaches: throw w.bad("nears, order, marked and reaches work only in a rule"); default: break }
                guard w.rest.isEmpty else { throw w.bad("I do not know “\(w.rest.first!)” here") }
                endings.append(Ending(what, in: area))
            } else if let n = Self.amount(first, ["s", "sec", "seconds"], p) {
                guard seconds == nil else { throw ReflexProblem("The time is given twice") }
                guard n >= 1, n <= Self.longestSteer.seconds else { throw ReflexProblem("The time must be from 1 to \(Int(Self.mostSeconds)) seconds") }; seconds = n
            } else if let n = Self.amount(first, ["press", "presses"], p) {
                guard presses == nil else { throw ReflexProblem("The number of presses is given twice") }
                guard n >= 1, n <= Double(Self.longestSteer.presses), n == n.rounded() else { throw ReflexProblem("The presses must be a whole number from 1 to \(Self.mostPresses)") }; presses = Int(n)
            } else { throw ReflexProblem("I do not know “\(p[0].prefix(30))”. Each part is a time such as 30s, a limit such as 40 presses, a rule that starts with when, or stop when") }
        }
        guard let seconds else { throw ReflexProblem("The time limit is missing, such as 30s") }
        guard let presses else { throw ReflexProblem("The most presses is missing, such as 40 presses") }
        guard !rules.isEmpty else { throw ReflexProblem("There is no rule. Write when, what must be seen, then, and what to do") }
        guard rules.count <= Self.mostRules else { throw ReflexProblem("At most \(Self.mostRules) rules") }
        if rules.contains(where: { $0.what == .order }), rules.count > 1 { throw ReflexProblem("The rule with order has to stand alone") }
        guard endings.count <= Self.mostEndings else { throw ReflexProblem("At most \(Self.mostEndings) stop conditions") }
        self.init(seconds: seconds, presses: presses, rules: rules, endings: endings)
        guard self.seconds <= Self.mostSeconds || onlySteers else { throw ReflexProblem("The time must be from 1 to \(Int(Self.mostSeconds)) seconds") }
        guard self.presses <= Self.mostPresses || onlySteers else { throw ReflexProblem("The presses must be a whole number from 1 to \(Self.mostPresses)") }
        // The usual most means "as long as it goes".
        if onlySteers { if seconds >= Self.mostSeconds { self.seconds = Self.longestSteer.seconds }; if presses >= Self.usualPresses { self.presses = Self.longestSteer.presses } }
    }

    /// "30s", "30 seconds", "40 presses".
    private static func amount(_ first: String, _ units: [String], _ p: [String]) -> Double? {
        if p.count == 2, units.contains(p[1].lowercased()) { return Double(first) }
        guard p.count == 1, let u = units.sorted(by: { $0.count > $1.count }).first(where: { first.hasSuffix($0) }) else { return nil }
        return Double(first.dropLast(u.count))
    }

    private static func rule(_ w: inout Words) throws -> Rule {
        var what = try what(&w), unless: Guard?; let area = try place(&w, "in") ?? .page
        if w.take("reaches") { guard case .thing(let t) = what else { throw w.bad("reaches goes with a thing, such as when moving thing in 20,0,30,100 reaches 20,78,30,82 then key d") }; what = .reaches(t, try Self.area(&w)) }
        if w.take("unless") {
            let no = try Self.what(&w); switch no { case .thing, .text, .change: break; default: throw w.bad("after unless comes a thing, a text or change") }
            unless = Guard(no, in: try place(&w, "in") ?? .page)
        }
        guard w.take("then") else { throw w.bad(w.rest.isEmpty ? "then and what to do are missing" : "I do not know “\(w.rest.first!.prefix(30))” here. After what must be seen comes in AREA, reaches AREA or unless WHAT in AREA, then the word then") }
        let act: Do, verb = try w.next("what to do").lowercased()
        switch verb {
        case "click", "press", "tap":
            act = try place(&w, "in").map { .clickIn($0) } ?? .click
        case "key": act = .key(try key(&w))
        case "drag":
            guard w.take("to"), let n = w.rest.first?.lowercased() else { throw w.bad("drag needs to and an area") }
            if n == "same" { w.rest.removeFirst(); act = .bring(to: nil, try place(&w, "in") ?? .page) }
            else if n == "page" || n == "window" || n.contains(",") || n.first == "e" && Int(n.dropFirst()) != nil { act = .drag(to: try Self.area(&w)) }
            else { let t = try thing(&w); act = .bring(to: t, try place(&w, "in") ?? .page) }
        case "draw", "trace":
            guard w.take("to") else { throw w.bad("draw needs to and a thing, such as draw to red circle around grey") }
            let t = try thing(&w), a = try place(&w, "in") ?? .page; act = .trace(to: t, a, around: w.take("around") ? try thing(&w) : nil)
        case "hold":
            let k = try w.next("the key").lowercased(); guard held.contains(k) else { throw w.bad("only space, an arrow or w, a, s, d can be held") }; act = .hold(k)
        case "repeat": act = .repeatOrder
        case "type": act = .typeOrder
        case "follow":
            guard case .thing = what else { throw w.bad("follow goes with a thing, such as when red circle then follow") }; act = .follow
        case "dodge", "catch":
            let a = try key(&w), b = try key(&w)
            guard opposite[a] == b else { throw w.bad("\(verb) needs two opposite keys, left right or up down") }; act = verb == "catch" ? .catching(a, b) : .dodge(a, b)
        case "steer": act = .steer
        default: throw w.bad("“\(verb.prefix(30))” cannot be done here. There is click, key, hold, drag, draw, follow, dodge, catch, steer, repeat and type")
        }
        switch (what, act) {
        case (.order, .repeatOrder), (.order, .typeOrder): break
        case (.order, _), (_, .repeatOrder), (_, .typeOrder): throw w.bad("order goes with repeat, which presses what lit up, or type, which types what was shown: when order then repeat")
        case (.marked, .click): break
        case (.marked, _): throw w.bad("marked goes with click")
        case (.reaches, .key), (.reaches, .click), (.reaches, .clickIn): break
        case (.reaches, _): throw w.bad("reaches goes with key or click")
        case (.thing, .bring), (.thing, .trace), (.like, .bring), (.like, .trace), (.text, .bring): break
        case (_, .bring), (_, .trace): throw w.bad("\(act.name) needs a thing to begin at, such as when blue circle in 0,50,100,100 then \(act.name) to \(act.name == "drag" ? "same in 0,0,100,50" : "red circle")")
        case (.heard, .hold): throw w.bad("a sound cannot hold a key down. Use key")
        case (.near, .dodge), (.near, .catching), (.near, .key), (.near, .steer): break
        case (.near, _): throw w.bad("nears goes with dodge, catch, steer or key only")
        case (_, .dodge), (_, .catching), (_, .steer): throw w.bad("\(verb) needs to know who is who: when red nears blue then \(verb)\(verb == "steer" ? "" : " left right")")
        case (.heard, .click), (.heard, .drag): throw w.bad("a sound has no place. Say where to press: then click in AREA, or use a key")
        case (.gone, .click), (.gone, .drag): throw w.bad("what is not there has no place. Say where to press: then click in AREA, or use a key")
        case (.change, .click): throw w.bad("a change has no single place. Say where to press: then click in AREA")
        default: break
        }
        var r = Rule(what, in: area, act, unless: unless)
        if w.take("again") {
            let t = try w.next("the time after again").lowercased()
            guard let n = Double(t.hasSuffix("ms") ? String(t.dropLast(2)) : t), n >= 60, n <= 60_000 else { throw w.bad("after again comes a time from 60 to 60000 milliseconds, such as 500ms") }; r.again = n
        }
        guard w.rest.isEmpty else { throw w.bad("I do not know “\(w.rest.first!.prefix(30))” at the end") }
        return r
    }
    private static func key(_ w: inout Words) throws -> String {
        let k = try w.next("the key").lowercased()
        guard keys.contains(k) else { throw w.bad("the key “\(k.prefix(20))” is not allowed here. Only left, right, up, down, space, one letter or one digit") }
        return k
    }
    private static func what(_ w: inout Words) throws -> What {
        if w.take("change") || w.take("changes") { return .change }
        if w.take("sound") || w.take("sounds") { return .heard(nil) }
        if w.take("heard") {
            let t = try w.next("what is said"); guard t.hasPrefix("\"") else { throw w.bad("put the words that are said in quotes") }
            let s = t.dropFirst().trimmingCharacters(in: .whitespaces); guard !HeardLog.plain(s).isEmpty, s.count <= 40 else { throw w.bad("the words must have 1 to 40 characters") }
            return .heard(s)
        }
        if w.take("order") { return .order }
        if w.take("marked") { return .marked(try thing(&w)) }
        if w.take("text") {
            let t = try w.next("the text"); guard t.hasPrefix("\"") else { throw w.bad("put the text in quotes") }
            let s = t.dropFirst().trimmingCharacters(in: .whitespaces); guard !s.isEmpty, s.count <= 40 else { throw w.bad("the text must have 1 to 40 characters") }
            return .text(s)
        }
        if w.take("like") { return .like(try area(&w)) }
        if w.take("no") { return .gone(try thing(&w)) }
        let a = try thing(&w)
        guard w.take("nears") else { return .thing(a) }
        let b = try thing(&w)
        guard a.colour != nil, b.colour != nil, a.colour != b.colour else { throw w.bad("nears needs two different colours, such as red nears blue") }
        return .near(threat: a, me: b)
    }
    private static let same: [String: Name] = ["gray": .grey, "violet": .purple, "magenta": .pink, "turquoise": .cyan, "teal": .cyan]
    private static func thing(_ w: inout Words) throws -> Thing {
        var t = Thing(), any = false
        words: while let word = w.rest.first?.lowercased() {
            if word == "moving", !t.moving { t.moving = true }
            else if word == "thing" || word == "object" { any = true }
            else if let c = Name(rawValue: word) ?? same[word] { guard t.colour == nil else { throw w.bad("one colour at a time. Use a second rule for another") }; t.colour = .named(c) }
            else if word.hasPrefix("#") {
                guard t.colour == nil else { throw w.bad("one colour at a time. Use a second rule for another") }
                guard word.count == 7, let v = UInt32(word.dropFirst(), radix: 16) else { throw w.bad("a colour code looks like #22c55e") }; t.colour = .exact(v)
            }
            else if let s = Shape(rawValue: word) { guard t.shape == nil else { throw w.bad("one shape at a time") }; t.shape = s }
            else if word == "min" {
                w.rest.removeFirst(); let n = try w.next("the size after min")
                guard let v = Double(n.replacingOccurrences(of: "%", with: "")), v > 0, v <= 100 else { throw w.bad("min is a share of the area from 0 to 100, such as min 5") }; t.least = v; any = true; continue
            }
            else { break words }
            w.rest.removeFirst()
        }
        guard t.moving || any || t.colour != nil || t.shape != nil else {
            guard let word = w.rest.first else { throw w.bad("what must be seen is missing") }
            throw w.bad("I do not know “\(word.prefix(30))”. A thing is a colour (\(Name.allCases.map(\.rawValue).joined(separator: ", ")) or #22c55e), a shape (\(Shape.allCases.map(\.rawValue).joined(separator: ", "))), or moving. There is also change, like AREA and text \"WORDS\"")
        }
        return t
    }
    private static func place(_ w: inout Words, _ lead: String) throws -> Area? { w.take(lead) ? try area(&w) : nil }
    private static func area(_ w: inout Words) throws -> Area {
        let s = try w.next("the area").lowercased()
        if s == "page" || s == "window" { return .page }
        if s.first == "e", let n = Int(s.dropFirst()), n >= 0 { return .element(n) }
        let n = s.split(separator: ",", omittingEmptySubsequences: false).map { Double($0) }
        guard n.count == 4, !n.contains(where: { $0 == nil }) else { throw w.bad("“\(s.prefix(30))” is not an area. Write page, an ID such as e12, or four shares in percent without spaces: left,top,right,bottom such as 0,50,100,100") }
        let v = n.map { $0! }
        guard v.allSatisfy({ $0 >= 0 && $0 <= 100 }), v[2] - v[0] >= 1, v[3] - v[1] >= 1 else { throw w.bad("the shares go from 0 to 100, left before right and top before bottom") }
        return .share(Part(CGRect(x: v[0] / 100, y: v[1] / 100, width: (v[2] - v[0]) / 100, height: (v[3] - v[1]) / 100)))
    }
}

// MARK: Permission
/// Leave to act in one window for a short time. Every single press still goes back to the gate that gave it.
public struct ReflexPass: Sendable {
    public let id: UUID, app: AppRef, requestID: UUID, window: UInt32, areas: [CGRect], keys: Set<String>, clicks: Bool, drags: Bool, seconds: Double, presses: Int
    /// Making one allows nothing. The gate knows the one it gave out by its id and goes by its own copy.
    public init(id: UUID, app: AppRef, requestID: UUID, window: UInt32, areas: [CGRect], keys: Set<String>, clicks: Bool, drags: Bool, seconds: Double, presses: Int) {
        self.id = id; self.app = app; self.requestID = requestID; self.window = window; self.areas = areas; self.keys = keys; self.clicks = clicks; self.drags = drags; self.seconds = seconds; self.presses = presses
    }
}
/// One press, before it happens, with everything that could be found out about the place.
public struct ReflexTarget: Sendable {
    public enum Kind: Sendable, Equatable { case click(CGPoint), drag(CGPoint, CGPoint), key(String), line([CGPoint]) }
    public let kind: Kind, window: UInt32
    /// The controls the app itself names there, one for each end of a drag, or for a key the one that has the cursor. Empty when there is none, such as on a drawing.
    public var under: [ScreenElement] = [], isSecret = false
    /// Words drawn on it or touching it, read from the picture.
    public var words: [String] = []
    public init(_ k: Kind, window: UInt32, under: [ScreenElement] = [], isSecret: Bool = false, words: [String] = []) { kind = k; self.window = window; self.under = under; self.isSecret = isSecret; self.words = words }
}
public enum ReflexLeave: Sendable { case go(AuthorizedAction), wait
    /// Not this place, and the whole run ends with it.
    case never(String)
}
public protocol ReflexGate: AnyObject, Sendable {
    /// Why the sound of the app in this window may not be listened to, or nil. Asked before it starts and about once a second while it goes on.
    func mayListen(_ s: Snapshot, _ r: Request) -> String?
    /// Whether the rules may run in this window at all. Asks the user when their own words do not cover it.
    /// - Parameter areas: where presses may land, in global screen points.
    func begin(_ plan: ReflexPlan, app: AppRef, snapshot: Snapshot, window: UInt32, areas: [CGRect], request: Request) async -> Result<ReflexPass, ReflexProblem>
    /// Asked about once a second with a fresh look. Says why the run has to end, or nil.
    func still(_ s: Snapshot, _ pass: ReflexPass) -> String?
    /// Asked again before each press.
    func leave(for t: ReflexTarget, _ pass: ReflexPass) -> ReflexLeave
    func end(_ pass: ReflexPass, _ line: String)
}

extension ReflexGate { public func mayListen(_ s: Snapshot, _ r: Request) -> String? { "Sound may not be listened to here." } }

// MARK: Running
public struct ReflexReport: Sendable, Equatable {
    public enum End: Sendable, Equatable {
        case time, presses, seen(String), stopped
        /// The window moved, closed, changed its page or no longer looks as it did.
        case lost(String)
        /// Not allowed, or not possible here. Nothing more was pressed.
        case refused(String)
    }
    public var end: End, presses = 0, seconds = 0.0, frames = 0, fired: [Int] = []
    /// Milliseconds, one entry per press. `shown` is from the frame on the screen to its arrival here, `decided` from arrival to decision,
    /// `checked` from the decision to the leave of the gate, `sent` from there until the press has been handed to macOS. `sentAt` is when that began.
    public var shown: [Double] = [], decided: [Double] = [], checked: [Double] = [], sent: [Double] = [], sentAt: [Double] = [], way = ""
    public init(_ e: End) { end = e }

    public static func middle(_ v: [Double]) -> Double? { v.isEmpty ? nil : v.sorted()[v.count / 2] }
    /// For the model and the history. Numbers and Skyglide's own words only, except for a text the plan itself asked for.
    public func line(_ l: Language = .en) -> String {
        let fr = l == .fr, s = String(format: "%.1f", seconds)
        let why: String = switch end {
        case .time: fr ? "le temps prévu est écoulé" : "the time was over"
        case .presses: fr ? "le nombre d'appuis prévu est atteint" : "the most presses were reached"
        case .seen(let w): fr ? "la condition d'arrêt est apparue : \(w)" : "the stop condition was seen: \(w)"
        case .stopped: fr ? "arrêté" : "stopped"
        case .lost(let w), .refused(let w): w
        }
        return (fr ? "Surveillé la fenêtre \(s) s, \(presses) appuis" : "Watched the window for \(s) s, \(presses) press\(presses == 1 ? "" : "es")") + (fired.count > 1 ? " (" + fired.enumerated().map { "\(fr ? "règle" : "rule") \($0.offset + 1): \($0.element)" }.joined(separator: ", ") + ")" : "") + ". " + (fr ? "Fin : " : "Ended because ") + why
    }
}
/// Runs rules in one window. Set on the agent once, before it starts.
public protocol Reflexes: AnyObject, Sendable {
    /// - Parameters:
    ///   - live: false once the task was stopped or replaced.
    ///   - show: puts the sign on screen that a window is being watched, with the number of presses so far. False means it is not shown, and then nothing runs.
    func run(_ plan: ReflexPlan, app: AppRef, snapshot: Snapshot, request: Request, live: @escaping @Sendable () -> Bool, show: @escaping @Sendable (Int) async -> Bool) async -> ReflexReport
    /// What stands out in the window right now: colours, shapes and places as numbers. Never words from the screen, never a picture.
    func glance(app: AppRef, snapshot: Snapshot) async -> String?
    /// Watches until something has lit up and gone dark again, and gives the places in the order they lit up, as shares of the page. Nothing is pressed.
    /// - Parameter patience: seconds to wait for the first one. Empty when none came, or when the window may not be watched.
    func recall(app: AppRef, language: Language, patience: Double, live: @escaping @Sendable () -> Bool, show: @escaping @Sendable (Int) async -> Bool) async -> [CGPoint]
}
extension Reflexes { public func recall(app: AppRef, language: Language, patience: Double, live: @escaping @Sendable () -> Bool, show: @escaping @Sendable (Int) async -> Bool) async -> [CGPoint] { [] } }
