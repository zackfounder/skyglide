import CoreGraphics
import Foundation

// Acting in a game or a drawing that is one big picture. A plan is a short line of typed steps: data all the way, like a reflex.
// Between two answers of the model a loop on this Mac keeps moving, watches for danger and lets everything go the moment anything is wrong.

public struct WorldProblem: Error, Sendable, Equatable { public let text: String; public init(_ t: String) { text = t } }

/// A key by its place on the keyboard, named as on a US one. Games go by the place: "w" is the key above "s" on every layout, also where a Z is printed on it.
public struct WorldKey: Sendable, Hashable {
    public let name: String, code: UInt16
    private static let codes: [String: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
        "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "9": 25, "7": 26, "8": 28, "0": 29, "space": 49, "shift": 56, "ctrl": 59, "tab": 48, "left": 123, "right": 124, "down": 125, "up": 126, "f5": 96]
    /// No Return, Escape, Delete or Command: those send, stop, delete or quit. Only Skyglide's own code uses the first two.
    public init?(_ n: String) { let n = ["control": "ctrl", "jump": "space", "sneak": "shift"][n.lowercased()] ?? n.lowercased(); guard let c = Self.codes[n] else { return nil }; name = n; code = c }
    private init(own: String, _ c: UInt16) { name = own; code = c }
    public init?(code: UInt16) { guard let k = Self.codes.first(where: { $0.value == code })?.key ?? [36: "return", 53: "escape"][code] else { return nil }; name = k; self.code = code }
    public static let enter = WorldKey(own: "return", 36), escape = WorldKey(own: "escape", 53), chat = WorldKey("t")!, forward = WorldKey("w")!, back = WorldKey("s")!, jump = WorldKey("space")!
    public static func slot(_ n: Int) -> WorldKey { WorldKey(String(n))! }
}
public enum WorldButton: String, Sendable, Hashable { case left, right, middle }

public struct WorldPlan: Sendable, Equatable {
    public enum Step: Sendable, Equatable {
        case hold([WorldKey], Double), tap(WorldKey, Int), turn(Double), look(Double)      // degrees, to the right and up
        case press(WorldButton, Double), click(WorldButton, Int), slot(Int), wait(Double)
        /// The game's own command line, a message in its chat, one line of the pen in shares of the window, and walking up to something that is seen.
        case command(String), say(String), draw([CGPoint]), reach(String, Double), build(String)
        /// The middle of the view goes to a place of the picture the plan was made from. Then nothing, a right click, or the left button held.
        case aim(CGPoint), place(CGPoint), dig(CGPoint, Double)
    }
    public var steps: [Step]
    public init(_ s: [Step]) { steps = s }

    public static let mostSteps = 40, mostSeconds = 120.0, mostHold = 10.0, mostCommands = 90
    public var seconds: Double { steps.reduce(0) { $0 + { s in switch s { case .hold(_, let t), .press(_, let t), .wait(let t), .reach(_, let t): return t; case .tap(_, let n), .click(_, let n): return Double(n) * 0.15; case .command, .say: return 0.6; case .draw, .aim: return 1; case .place: return 1.4; case .dig(_, let t): return t + 1.3; default: return 0.4 } }($1) } }
    public var keys: Set<WorldKey> { Set(steps.flatMap { s -> [WorldKey] in switch s { case .hold(let k, _): return k; case .tap(let k, _): return [k]; case .slot(let n): return [.slot(n)]; case .reach: return [.forward, .jump]; default: return [] } }) }
    public var buttons: Set<WorldButton> { Set(steps.compactMap { switch $0 { case .press(let b, _), .click(let b, _): return b; case .place: return .right; case .dig: return .left; default: return nil } }) }
    public var commands: [String] { steps.compactMap { if case .command(let c) = $0 { return c }; return nil } }
    public var moves: Bool { steps.contains { switch $0 { case .draw, .wait, .say: return false; default: return true } } }
    /// Some step turns the view.
    public var turns: Bool { steps.contains { switch $0 { case .turn, .look, .aim, .place, .dig, .reach: return true; default: return false } } }
    public var draws: Bool { steps.contains { if case .draw = $0 { return true }; return false } }

    /// `hold w+space 1.5s; turn right 90; press left 2s; slot 3; command "/time set day"; reach "the nearest tree" 30s`
    public init(_ line: String) throws {
        guard line.count <= 6_000 else { throw WorldProblem("This is too long") }
        var out: [Step] = []
        for w in try Self.parts(line) {
            func bad(_ s: String) -> WorldProblem { WorldProblem("Step \(out.count + 1): \(s)") }
            func time(_ i: Int, _ most: Double = WorldPlan.mostHold) throws -> Double {
                guard i < w.count, let n = Double(w[i].lowercased().hasSuffix("ms") ? String(w[i].dropLast(2)) : w[i].lowercased().hasSuffix("s") ? String(w[i].dropLast()) : w[i]), n.isFinite else { throw bad("the time is missing, such as 1.5s") }
                let s = w[i].lowercased().hasSuffix("ms") ? n / 1000 : n; guard s >= 0.05, s <= most else { throw bad("the time goes from 0.05 to \(Int(most)) seconds") }; return s
            }
            func key(_ s: String) throws -> WorldKey { guard let k = WorldKey(s) else { throw bad("the key “\(s.prefix(20))” is not allowed here. Only letters, digits, space, shift, ctrl, tab and the arrows") }; return k }
            func quoted(_ i: Int, _ most: Int) throws -> String { guard i < w.count, w[i].hasPrefix("\""), w[i].count > 1, w[i].count <= most + 1 else { throw bad("words in quotes are missing, at most \(most) letters") }; return String(w[i].dropFirst()) }
            func count(_ i: Int) throws -> Int { guard i < w.count else { return 1 }; guard let n = Int(w[i].lowercased().replacingOccurrences(of: "x", with: "")), (1...50).contains(n) else { throw bad("the number goes from 1 to 50") }; return n }
            func place(_ s: String) throws -> CGPoint { let p = s.split(separator: ",").map { Double($0) }; guard p.count == 2, let x = p[0], let y = p[1], (0...100).contains(x), (0...100).contains(y) else { throw bad("“\(s.prefix(20))” is not a place. Write two shares in percent such as 20,35") }; return CGPoint(x: x / 100, y: y / 100) }
            let at = w.count > 1 ? w[1].lowercased() : ""
            switch w[0].lowercased() {
            case "hold":
                let k = try at.split(separator: "+").map { try key(String($0)) }; guard (1...4).contains(k.count) else { throw bad("one to four keys, joined with +") }
                out.append(.hold(k, try time(2)))
            case "tap": out.append(.tap(try key(at), try count(2)))
            case "turn", "look":
                guard w.count > 2, let d = Double(w[2]), d > 0, d <= 360, let sign = ["right": 1.0, "left": -1, "up": 1, "down": -1][at], (w[0].lowercased() == "turn") == ["left", "right"].contains(at) else { throw bad("write turn left 90 or look down 20, in degrees") }
                out.append(w[0].lowercased() == "turn" ? .turn(sign * d) : .look(sign * min(d, 180)))
            case "press", "click":
                guard let b = WorldButton(rawValue: at) else { throw bad("the mouse button is left, right or middle") }
                out.append(w[0].lowercased() == "press" ? .press(b, try time(2)) : .click(b, try count(2)))
            case "slot": guard let n = Int(at), (1...9).contains(n) else { throw bad("a slot is a number from 1 to 9") }; out.append(.slot(n))
            case "wait": out.append(.wait(try time(1)))
            case "command": out.append(.command(try quoted(1, 256)))
            case "say": out.append(.say(try quoted(1, 200)))
            case "build": out.append(.build(try quoted(1, 200)))
            case "aim": out.append(.aim(try place(at)))
            case "place": out.append(.place(try place(at)))
            case "break": out.append(.dig(try place(at), try time(2)))
            case "reach": out.append(.reach(try quoted(1, 80), try time(2, 60)))
            case "draw": let p = try w.dropFirst().map(place); guard (2...40).contains(p.count) else { throw bad("a line has 2 to 40 places") }; out.append(.draw(p))
            case "circle":
                guard w.count == 3, let r = Double(w[2]), r > 0, r <= 50 else { throw bad("write circle X,Y R, all in percent") }
                let c = try place(w[1]), p = (0...24).map { i in CGPoint(x: c.x + cos(Double(i) / 12 * .pi) * r / 100, y: c.y + sin(Double(i) / 12 * .pi) * r / 100) }
                guard p.allSatisfy({ (0...1).contains($0.x) && (0...1).contains($0.y) }) else { throw bad("the circle goes over the edge") }; out.append(.draw(p))
            case "box":
                guard w.count == 3 else { throw bad("write box X,Y X,Y") }
                let a = try place(w[1]), b = try place(w[2]); out.append(.draw([a, CGPoint(x: b.x, y: a.y), b, CGPoint(x: a.x, y: b.y), a]))
            default: throw bad("I do not know “\(w[0].prefix(20))”. There is hold, tap, turn, look, press, click, aim, place, break, slot, wait, command, build, reach, draw, circle and box")
            }
        }
        self.init(out); try check()
    }
    public func check() throws {
        guard !steps.isEmpty else { throw WorldProblem("There is no step") }
        guard steps.count <= Self.mostSteps || commands.count == steps.count && commands.count <= Self.mostCommands else { throw WorldProblem("At most \(Self.mostSteps) steps at a time") }
        guard seconds <= Self.mostSeconds else { throw WorldProblem("At most \(Int(Self.mostSeconds)) seconds at a time") }
    }
    /// Words in quotes stay whole and keep a quote in front.
    private static func parts(_ s: String) throws -> [[String]] {
        var out: [[String]] = [[]], word = "", quoted = false
        func end() { if !word.isEmpty { out[out.count - 1].append(word); word = "" } }
        for c in s {
            if "\"“”".contains(c) { if quoted { quoted = false; end() } else { end(); quoted = true; word = "\"" }; continue }
            if quoted { word.append(c) } else if c == ";" { end(); out.append([]) } else if c.isWhitespace { end() } else { word.append(c) }
        }
        guard !quoted else { throw WorldProblem("A quote is not closed") }
        end(); return out.filter { !$0.isEmpty }
    }
}

// MARK: Where it is
/// What kind of world a window shows, from what the game itself writes in its title.
public enum WorldPlace: Sendable, Equatable {
    /// Minecraft, in a world of the user's own that nobody else can be in.
    case own
    /// Minecraft with other people, or opened to the network.
    case shared
    /// Minecraft before a world is open, or a version that does not say which world it is.
    case menu
    /// An online game whose rules forbid that a program plays, or where it would be unfair to others.
    case forbidden(String)
    case other

    public static let forbiddenNames = ["world of warcraft", "wow classic", "battle.net", "league of legends", "teamfight tactics", "valorant", "fortnite", "roblox", "counter-strike", "counter strike", "dota 2", "overwatch", "hearthstone", "diablo iv", "diablo 4", "final fantasy xiv", "eve online", "runescape",
                                        "albion online", "genshin impact", "honkai", "apex legends", "pubg", "call of duty", "rocket league", "among us", "path of exile", "guild wars 2", "lost ark", "elder scrolls online", "destiny 2", "clash royale", "clash of clans", "brawl stars", "lunar client", "badlion", "hypixel", "geforce now"]
    private static let bundles = ["com.blizzard.", "com.riotgames.", "com.roblox.", "com.epicgames.fortnite", "com.moonsworth.lunar", "com.jagex.", "com.square-enix."]
    public init(_ a: AppRef, window: String) {
        let b = a.bundleID.lowercased(), n = a.name.lowercased(), w = window.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
        // A page about a game is not the game.
        let java = ["java", "javaw", "minecraft"].contains(n) || n.hasPrefix("minecraft") || ["java", "mojang", "minecraft"].contains { b.contains($0) }
        if Self.bundles.contains(where: b.hasPrefix) { self = .forbidden(a.name.isEmpty ? window : a.name); return }
        if let f = Self.forbiddenNames.first(where: { n.contains($0) || java && w.contains($0) }) { self = .forbidden(f == n || n.contains(f) ? a.name : f.capitalized); return }
        guard java, w.hasPrefix("minecraft") else { self = .other; return }
        // "Minecraft 26.1 - Singleplayer". Every other ending, also one of another language, is not a proof.
        let end = w.components(separatedBy: " - ").last?.trimmingCharacters(in: .whitespaces) ?? ""
        self = !w.contains(" - ") ? .menu : ["singleplayer", "solo"].contains(end) ? .own : .shared
    }
    public var isMinecraft: Bool { switch self { case .own, .shared, .menu: return true; default: return false } }

    /// Asked to play one of these for the user, wherever they are. Looking something up about it is fine.
    public static func forbidden(in request: String) -> String? {
        let t = " " + request.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased().map { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" ? String($0) : " " }.joined() + " "
        guard let f = (forbiddenNames.dropLast(2) + ["wow"]).first(where: { t.contains(" \($0) ") }) else { return nil }
        let plays = ["play", "farm", "grind", "fight", "win", "bot", "joue", "jouer", "farme", "farmer", "gagne", "xp"], about = ["guide", "how", "video", "videos", "search", "find", "look", "read", "download", "install", "music", "news", "what", "who", "when", "trailer", "song", "stream", "clip", "soundtrack", "qui", "quand", "chanson", "bande", "explain", "comment", "cherche", "trouve", "regarde", "lis", "musique", "telecharge", "explique", "quoi",
                                                                                                                                      // Words for somebody else, or for later, only name the game.
                                                                                                                                      "send", "tell", "text", "message", "email", "mail", "reply", "answer", "write", "invite", "remind", "reminder", "calendar", "event", "note", "add", "translate", "timer", "envoie", "envoyer", "dis", "reponds", "repondre", "ecris", "ecrire", "rappelle", "rappel", "calendrier", "agenda", "ajoute", "traduis", "minuteur"]
        let words = Set(t.split { " -".contains($0) }.map(String.init)); return !words.isDisjoint(with: plays) && words.isDisjoint(with: about) ? (f == "wow" ? "World of Warcraft" : f.capitalized) : nil
    }
    public static func kindNo(_ game: String, _ l: Language) -> String {
        l == .fr ? "Je ne joue pas à \(game) à votre place : les règles l’interdisent souvent, votre compte pourrait être banni, et ce serait injuste pour les autres. Je peux chercher un guide ou une quête pendant que vous jouez."
            : "I don’t play \(game) for you: the rules often forbid it, your account could be banned, and it would be unfair to others. I can look up a guide or a quest while you play."
    }
}

// MARK: Permission
/// Leave for one plan in one window. Every step still goes back to the gate.
public struct WorldPass: Sendable {
    /// In place of a step: the click that makes a web page follow the mouse.
    public static let pointing = -2
    /// The left button going down in the middle to pull the view round, in a page that turns only that way. Asked before every single pull.
    public static let pulling = -3
    public let id: UUID, app: AppRef, requestID: UUID, window: UInt32, place: WorldPlace, plan: WorldPlan
    public init(id: UUID = UUID(), app: AppRef, requestID: UUID, window: UInt32, place: WorldPlace, plan: WorldPlan) { self.id = id; self.app = app; self.requestID = requestID; self.window = window; self.place = place; self.plan = plan }
}
public protocol WorldGate: AnyObject, Sendable {
    func begin(_ plan: WorldPlan, app: AppRef, snapshot: Snapshot, window: UInt32, request: Request) async -> Result<WorldPass, WorldProblem>
    /// Asked about once a second with a fresh look. Says why the run has to end, or nil.
    func still(_ s: Snapshot, _ pass: WorldPass) -> String?
    /// Asked before each step, with what lies under both ends of a line.
    func leave(for i: Int, under: [ScreenElement], isSecret: Bool, _ pass: WorldPass) -> Result<AuthorizedAction, WorldProblem>
    func end(_ pass: WorldPass, _ line: String)
}

// MARK: The slow eye
/// What the picture model sees, as numbers. Nothing it says can press a key by itself: it only names a place, and how far it is.
public enum WorldAdvice: Sendable, Equatable {
    public enum Range: String, Sendable { case far, mid, near; public var seconds: Double { switch self { case .far: return 1.6; case .mid: return 0.7; case .near: return 0.25 } } }
    case at(CGPoint, Range), there, turn(Double), danger
    /// "412,230 far", "there", "turn left", "danger". Anything else is nil, and then nothing moves.
    public init?(_ raw: String, width: Int, height: Int) {
        let w = raw.lowercased().split(whereSeparator: { $0.isWhitespace || $0 == "|" }).map(String.init)
        guard let first = w.first, w.count <= 3 else { return nil }
        if w == ["there"] { self = .there; return }; if w == ["danger"] { self = .danger; return }
        if w == ["turn", "left"] { self = .turn(-45); return }; if w == ["turn", "right"] { self = .turn(45); return }
        let p = first.split(separator: ",").compactMap { Double($0) }
        guard w.count == 2, p.count == 2, first.filter({ $0 == "," }).count == 1, let r = Range(rawValue: w[1]), p[0] >= 0, p[1] >= 0, p[0] <= Double(width), p[1] <= Double(height), width > 0, height > 0 else { return nil }
        self = .at(CGPoint(x: p[0] / Double(width), y: p[1] / Double(height)), r)
    }
}
public protocol WorldScout: AnyObject, Sendable { func see(_ what: String, _ picture: Sight) async -> WorldAdvice? }

// MARK: Running
public struct WorldReport: Sendable, Equatable {
    public enum End: Sendable, Equatable { case done, stopped, hand, time
        case danger(String), lost(String), refused(String), notReached(String) }
    public var end: End, steps = 0, of = 0, seconds = 0.0, looks = 0
    /// Of the places a block was put or broken at: how many there were, and how many looked different afterwards.
    public var tried = 0, changed = 0
    /// Milliseconds. From the frame that showed danger to the last key let go, and each letting go by itself.
    public var reaction: [Double] = [], released = 0.0
    public init(_ e: End) { end = e }
    public func line(_ l: Language = .en) -> String {
        let fr = l == .fr, n = (fr ? "\(steps) étape\(steps < 2 ? "" : "s") sur \(of) faite\(steps < 2 ? "" : "s")" : "\(steps) of \(of) steps done") + (tried == 0 ? "" : fr ? ", \(changed) endroit\(changed < 2 ? "" : "s") sur \(tried) \(changed < 2 ? "a" : "ont") changé après le clic" : ", \(changed) of \(tried) places looked different after the click")
        switch end {
        case .done: return n
        case .stopped: return n + (fr ? ", puis arrêté" : ", then stopped")
        case .hand: return n + (fr ? ". Vous avez repris la main, tout est relâché" : ". You took over, so everything was let go")
        case .time: return n + (fr ? ". Le temps est écoulé" : ". The time was over")
        case .danger(let w), .lost(let w), .refused(let w), .notReached(let w): return n + ". " + w
        }
    }
}
public protocol Worlds: AnyObject, Sendable {
    /// - Parameter show: puts the sign on screen, with the number of steps so far. False means it is not shown, and then nothing runs.
    func run(_ plan: WorldPlan, app: AppRef, snapshot: Snapshot, request: Request, live: @escaping @Sendable () -> Bool, show: @escaping @Sendable (Int) async -> Bool) async -> WorldReport
}
