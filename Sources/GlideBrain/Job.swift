import Foundation
import GlideKit

public struct AgentOutcome: Sendable, Equatable {
    public enum Kind: String, Sendable { case done, needsHelp, stopped, redirected, refused, busy }
    public let kind: Kind, text: String, detail: String, options: [String], steps: [String], costUSD: Double, canUndo: Bool
    public init(_ k: Kind, _ text: String, detail: String = "", options: [String] = [], steps: [String] = [], cost: Double = 0, canUndo: Bool = false) {
        kind = k; self.text = text; self.detail = detail; self.options = options; self.steps = steps; costUSD = cost; self.canUndo = canUndo
    }
}

/// How one model turn, or one step, ended.
enum End { case frozen(String), look(String), see, wait(Double), failed(String), done(String), ask(String), cannot(String), page(String), wrote(String), list(String, String), reflex(String), listen, world(String), sweep(String), files([String]), deferred, refused(String), stuck(String, String), again(String), slip(String), nothing, stopped, model(String), dailyLimit, tooLong }

final class Job: @unchecked Sendable {
    struct Did { let action: Action, saved: Routine.Step; var seen: Snapshot? = nil; let line: String, canUndo: Bool }
    private(set) var request: Request, id: UUID
    var l: Language { request.language }
    /// The user's words for this task, trusted. Older ones first when this continues or corrects a task.
    var asks = "" { didSet { if !asks.isEmpty, case let o = request.origin, o == .voice || o == .typed { reins.opens() } } }
    /// What the user says while this runs, and what they added so far.
    let reins = Reins()
    var more: [String] = []
    /// Milliseconds the last step was held back by the user.
    var stoodFor = 0.0
    /// What is known about the user, and the sessions that have been told it. Another model that takes over is told as well.
    var facts = "", briefed: Set<String> = []
    var actedAt = 0.0       // when the last step began
    var earlier = ""
    /// The user's own requests this task grew out of, oldest first, this one last.
    var wants: [String] = [] { didSet {
        // "Try again" is not in the list, so the last one is then the request it goes on with: it must not be lost.
        let said = request.text.trimmingCharacters(in: .whitespacesAndNewlines)
        request.before = handed ? [] : wants.last == said ? Array(wants.dropLast()) : wants; request.borrowed = borrowed
    } }
    /// Started by another routine, which goes no deeper.
    var isNested = false
    /// The task before that it leans on, and whether private or sensitive mode was on when it began.
    var from: UUID?, isUnkept = false
    var isRoutine: Bool { if case .routine = request.origin { true } else { false } }
    /// Words of a routine among those above, also of one some tasks ago.
    var borrowed: [String] = [] { didSet { request.borrowed = borrowed } }
    /// The requests of this task that the keeper of passwords was told about. A corrected one is a new one.
    var hinted: Set<UUID> = []
    /// A step that a Claude asked for. Its words never pass for the user's, not in this task and not in the next, and the user's earlier words do not cover it.
    let handed = Handed.now != nil
    /// A button that a model wrote changed this task on the way, so no saved password or key is used in it any more.
    var steeredByButton = false
    /// A saved password or key was part of it, so it cannot become a routine: that step would be missing.
    var usedSecret = false, filled: [String] = []
    var snapshot: Snapshot? { didSet { changedSince = false; watch = nil } }
    /// Something was done since that look, so a difference may be the task's own typing.
    var changedSince = false
    /// Set by a step the screen may answer a moment later. The next look waits for that answer, not for a fixed time.
    var watch: Watch?
    /// The last step or wait changed nothing that can be seen. The model is told.
    var quiet = false
    /// The screen the model saw when it wrote its last steps.
    var before: Snapshot?
    var app: AppRef?, pendingApp = "", front: AppRef?
    var touched: [AppRef] = [], opened: [String] = []
    var did: [Did] = [] { didSet { reins.steps = (did.count, did.last?.line ?? "") } }
    var dry: [String] = [], cost = 0.0
    var failsInARow = 0, failures: [String: Int] = [:]
    /// What missed lately, for the strong model's one recovery turn. `recover` asks for that turn, `recovered` says it has been given and nothing has worked since.
    var tried: [String] = [], recover = false, recovered = false, recoveries = 0, strongOK = true
    /// Steps in a row the screen moved away from, lines in a row that were badly written, and pauses for the limit per minute.
    var agains = 0, slips = 0, rests = 0
    /// How long each app that does not answer was waited for, and the ones that were given up.
    var slow: [String: Double] = [:], shut: [String] = []
    /// Confirmed on a fresh screen. `began` is when the user asked.
    var checked = false, began = nowMs()
    var notes: [String] = [], badLinks = 0, formTold = false, orderTold = false, reaimed = false, askedTwice = false, chessOver = false, games: Set<String> = [], gameTries = 0, gameAt = "", firstAt: String?, newGames = 0, triedKeys = false, unreadAt = "", game: GamePlayer?, unreadGame: String?, heldUpNew: String?, unreadActs = 0, blindKeys = 0, playing = false, heldUp = "", reflexes = 0, tapped = 0, leftBlind = false, lastMove = 0.0      // when the last arrow key went out
    /// Whether the user wants to be shown, what is pointed out right now, and how often the user has moved on to the next screen.
    var showing = ShowMe.no, marks: [ScreenMark] = [], guided = 0, menus: [Int: [String]] = [:]      // marks that point into the menu bar, by number
    /// From here on nothing is pressed or opened: the user wants to be shown, or has been.
    var pointing: Bool { showing == .only || !marks.isEmpty || guided > 0 }
    /// The sheet beside the window: whether one is wanted, the work on it, and how many steps it holds from the screens before this one. Free strokes go with the marks.
    var beside = Beside.no, sheet: Task<Void, Never>?, sheeting = Flag(false), base = 0, strokes: [ScreenStroke] = []
    /// Lines the model wrote under its done| line. They belong to the answer.
    var under: [String] = []
    /// The start of a text that went to a page, for a request that changes it. Kept in memory only, and not in the history.
    var wrote = ""
    var paged = false, choseEngine = false, timed = false, unmoved = 0, ticks = 0, complex = false, reviewing = false, loading = false, pressedLink = false, leaving: Snapshot?, reading: String?
    var isWeb: Bool { did.contains { switch $0.action { case .openURL, .openLink: return true; default: return false } } }
    var onlyOpenedPages: Bool { isWeb && did.allSatisfy { switch $0.action { case .openURL, .openLink: return true; default: return false } } }
    var leadDone: [Action] = []
    /// Steps the quick model prepared while the user was still talking.
    var guess: Guess?
    /// The same guess once its quick half is taken, while the planner's half still waits.
    var plan: Guess?
    /// Pictures of the window: asked for by the model, still useful in this app because places in it were just used, and why none can be had there.
    var wantsPicture = false, seeing: AppRef?, blind: (app: AppRef, why: String)?
    /// Values on their way from one page to another, and whether the user was told of a page that is about another domain.
    let carried = Carried(); var misplaced = 0
    /// Date and time fields whose value was typed but could not be read back, with what they should hold. Nothing is submitted on their page while one is left.
    var unread: [Unread.Entry] = []
    /// The plan, the record and the exact texts of a long task. Nil for everything else.
    var course: Course?
    /// How many steps are written down in the progress file.
    var noted = 0
    /// Private or sensitive mode was on at some time in it, or in the one it goes on from. It never becomes false again.
    var offRecord = false
    let mutex = AsyncMutex()

    private let lock = NSLock()
    private var _cancelled = false, _finished = false
    var cancelled: Bool { lock.withLock { _cancelled } }
    var finished: Bool { lock.withLock { _finished } }
    func cancel() { lock.withLock { _cancelled = true }; reins.dropCard() }
    func finish() { lock.withLock { _finished = true } }

    init(_ r: Request) { request = r; id = r.id }
    /// Some of the words this task follows were said with no key held, so the risky steps ask, whoever goes on with it.
    func careful() { request.handsFree = true; request.ownVoice = false }      // part of it was said by nobody knows whom
    /// The same task with new words. What was allowed less stays allowed less.
    /// Corrected words are a new order to the safety check: a no to the old step is not a no to the new one.
    func hear(_ text: String, _ all: [String], handsFree: Bool, corrected: Bool = false) {
        var r = Request(id: corrected ? UUID() : request.id, text: text, origin: request.origin, language: request.language, at: request.at); r.handsFree = request.handsFree || handsFree
        request = r; wants = all
    }
    /// A step worked, so what missed before it no longer counts against the task.
    func worked(_ key: String) {
        failsInARow = 0; unmoved = 0; ticks = 0; agains = 0; slips = 0; failures[key] = nil; failures["no progress"] = nil; failures["grammar"] = nil
        if recovered { recovered = false; failures = [:]; tried = [] }
    }
    /// True once per dead end, and at most three times in a task: the strong model gets one turn with everything that was tried.
    func canRecover() -> Bool {
        guard strongOK, !recovered, recoveries < 3 else { return false }
        recoveries += 1; recovered = true; recover = true; return true
    }
    /// What the task is looking for, so that a window with too many controls lists the fitting ones first.
    var focus: Set<String> { Self.focus((wants.isEmpty ? [request.text] : wants) + [reading ?? "", lookedFor]) }
    var lookedFor = ""
    private static let filler = Set("the and for with that this from les des une est sont pour avec dans sur".split(separator: " ").map(String.init))
    static func focus(_ said: [String]) -> Set<String> {
        let words: [String] = said.flatMap { Named.fold($0).lowercased().components(separatedBy: " ") }
        return Set(words.filter { w in w.count > 2 || (w.count == 2 && w.allSatisfy(\.isNumber)) }).subtracting(filler)
    }
    func say(_ en: String, _ fr: String) -> String { l == .fr ? fr : en }
    var acts: Int { did.count }
    var lines: [String] { did.map(\.line) + filled + dry }
}

/// What was in front right before a step, and when the step was done.
struct Watch { let at: Double, before: Snapshot; var mixed: Bool }

/// How often a task has been in the same place.
struct Circles {
    private var same: [String: Int] = [:], bare: [String: Int] = [:]
    var idle: [String: Int] = [:] { didSet { if idle.isEmpty { turns = 0 } } }
    private var turns = 0
    /// The same steps on exactly the same screen, and on one that differs in its numbers only.
    mutating func acted(_ steps: String, on screen: String, bare b: String) -> (same: Int, bare: Int) {
        idle = [:]; same[steps + screen, default: 0] += 1; bare[steps + b, default: 0] += 1
        return (same[steps + screen]!, bare[steps + b]!)
    }
    /// A turn without a step. True once the same screens have come back too often.
    mutating func idled(on screen: String) -> Bool { idle[screen, default: 0] += 1; turns += 1; guard idle[screen]! > 5 || turns > 60 else { return false }; idle = [:]; return true }
}

/// What a screen says, line by line, with its digits, so that a new score or price counts. The time of day never does.
enum Lines {
    private static let clock = try! NSRegularExpression(pattern: "\\b\\d{1,2}:\\d{2}(:\\d{2})?\\b")
    static func of(_ s: Snapshot) -> [String] {
        let t = [s.window, s.address, s.text, s.page].joined(separator: "\n")
            .replacingOccurrences(of: "(?m) focused(?=( offscreen)?$)", with: "", options: .regularExpression)      // where the cursor went is no answer
        return clock.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: ":").components(separatedBy: "\n")
    }
    /// The lines that are new and the ones that are gone, without IDs. A window title counts, a new order does not.
    static func changes(from a: Snapshot, to b: Snapshot) -> [String] {
        func lines(_ s: Snapshot, _ t: String) -> [String] { let c = Snapshot(app: s.app, window: "", elements: [], text: t, takenAt: s.takenAt); return of(c).map { $0.replacingOccurrences(of: "^e\\d+ ", with: "", options: .regularExpression) }.filter { !$0.isEmpty } }
        func diff(_ x: [String], _ y: [String]) -> [String] {
            var left = x.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
            let new = y.filter { if left[$0, default: 0] > 0 { left[$0]! -= 1; return false }; return true }
            return new.map { "+ " + $0 } + x.reversed().filter { if left[$0, default: 0] > 0 { left[$0]! -= 1; return true }; return false }.reversed().map { "- " + $0 }
        }
        let d = diff(lines(a, ScreenText.render(a)), lines(b, ScreenText.render(b)))
        return d.isEmpty ? diff(lines(a, a.page), lines(b, b.page)) : d
    }
    /// A window, a form or a menu has opened: what was asked for has only begun. A page named after what was pressed is where the user wanted to go.
    static func opened(_ now: Snapshot, from old: Snapshot, pressed: String) -> Bool {
        func n(_ s: Snapshot, _ r: Set<String>) -> Int { s.elements.filter { r.contains($0.axRole) }.count }
        for r in [["AXSheet", "AXDialog"], ["AXMenuItem"], fields] as [Set<String>] where n(now, r) > n(old, r) { return true }
        // "Delete this record?" with buttons that were not there before: a question of the page's own, and nothing is deleted yet.
        func said(_ s: Snapshot, _ r: Set<String>) -> Set<String> { Set(s.elements.filter { r.contains($0.axRole) }.map(\.said)) }
        let words: Set<String> = ["AXStaticText", "AXHeading"], buttons: Set<String> = ["AXButton", "AXLink"]
        if said(now, words).subtracting(said(old, words)).contains(where: { $0.contains("?") }), !said(now, buttons).isSubset(of: said(old, buttons)) { return true }
        func title(_ s: String) -> String { Named.fold(s.replacingOccurrences(of: "^\\(\\d+\\+?\\) | [—–-] (Edited|Modifié)\\.?$", with: "", options: .regularExpression)) }
        let t = title(now.window), p = Named.fold(pressed)
        return t != title(old.window) && !(p.count > 1 && t.contains(p))
    }
    /// A number that runs to an end: "44%", "3 of 12", "2 min left". Not a count of visitors.
    static func isProgress(_ s: String) -> Bool { s.range(of: "\\d\\s?%|\\d+[.,]?\\d*( ?[kmg]?[bo])? (of|sur) \\d|\\d+ ?/ ?\\d|\\d[^\\d\\n]{0,20}\\b(left|remaining|restante?s?)\\b", options: [.regularExpression, .caseInsensitive]) != nil }
    static let fields: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXDateTimeArea"]
    /// The controls and words alone, without what fields hold and which boxes are ticked: the task's own typing is no answer from the page.
    static func bones(_ s: Snapshot) -> [String] { [s.window, s.address] + s.elements.map { $0.role + "|" + $0.label } }
}

/// The one control a request names, and whether an answer says that it is not there.
enum Named {
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
    /// True for "File" and "Export" in "choose File > Export > PDF", not for the last one.
    static func opensLevel(_ name: String, in request: String) -> Bool {
        guard name.count > 1 else { return false }
        return request.range(of: "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: name) + "[\"\u{201D}»']?\\s*[>›→]\\s*[\\p{L}\\p{N}\"\u{201C}«']", options: [.regularExpression, .caseInsensitive]) != nil
    }
    static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") }
    private static let order = rx("\\b(?:press|click|tap|hit|push|choose|select|clique[rz]?|appuie[rz]?|appuyer|presse[rz]?|choisi[srt]?|sélectionne[rz]?)(?: on| sur)?(?: the| le| la| les)? (?:(?:button|bouton|link|lien|option|tab|onglet)(?: called| named| appelé| nommé)? )?(.+?)(?: (?:button|link|tab|option))?(?=[,.;:?!]|$| then\\b| and\\b| puis\\b| et\\b| in the\\b| on the\\b| dans\\b)")
    private static let quoted = rx("[\"\u{201C}«']([^\"\u{201D}»']{2,60})[\"\u{201D}»']")
    /// Every control the request says to press, in its order. A name in quotes counts as it is written.
    static func controls(in request: String) -> [String] {
        let s = request.replacingOccurrences(of: "\u{2019}", with: "'"), found = order.matches(in: s, range: NSRange(s.startIndex..., in: s))
        return found.indices.compactMap { i in
            guard let r = Range(found[i].range(at: 1), in: s) else { return nil }
            let from = found[i].range.location, to = i + 1 < found.count ? found[i + 1].range.location : (s as NSString).length
            let q = quoted.firstMatch(in: s, range: NSRange(location: from, length: to - from)).flatMap { Range($0.range(at: 1), in: s) }.map { String(s[$0]) }, n = fold(q ?? String(s[r]))
            return n.count > 1 && n.split(separator: " ").count <= 6 ? n : nil
        }
    }
    private static let what = "(button|link|menu|option|tab|field|checkbox|icon|control|item|bouton|lien|onglet|champ|case|icône|élément|choix)s?"
    private static let denied = rx("(\\b(no|pas|aucune?)|(\\bnot|n't|\\bcannot) (an?|any|see|find|have|called))\\b[^.?!]{0,50}\\b\(what)\\b|\\b\(what)\\b[^.?!]{0,60}(\\b(does not|do not|is not|are not|not found|missing|n'existe|n'est|n'apparaît|introuvable|absent)\\b|n't\\b)")
    /// The name itself is said to be missing, as in "I can't find Archive all".
    private static let gone = rx("(\\b(no|pas trouvé|ne trouve pas|ne vois pas|pas de|aucune?)|(\\bnot|n't|\\bcannot) (see|find|have))\\b[^.?!\u{1}]{0,25}\u{1}|\u{1}[^.?!]{0,25}\\b(does not exist|doesn't exist|is not (there|here|on|shown|visible|available)|isn't (there|here|on|shown|visible|available)|not found|is missing|n'existe|n'est pas (là|à l'écran|sur|visible|disponible)|introuvable)\\b")
    static func isDenied(_ answer: String, _ name: String) -> Bool {
        let s = answer.replacingOccurrences(of: "\u{2019}", with: "'"); func has(_ r: NSRegularExpression, _ t: String) -> Bool { r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil }
        guard (" " + fold(s) + " ").contains(" " + name + " ") else { return false }
        return has(denied, s) || has(gone, s.replacingOccurrences(of: name.replacingOccurrences(of: " ", with: "\\W+"), with: "\u{1}", options: [.regularExpression, .caseInsensitive, .diacriticInsensitive]))
    }
    static func isShown(_ name: String, _ s: Snapshot) -> Bool {
        s.elements.contains { e in let l = fold(e.label); return ["AXStaticText", "AXHeading", "AXImage"].contains(e.axRole) ? l == name || fold(e.value ?? "") == name : l == name || l.hasPrefix(name + " ") && l.dropFirst(name.count).allSatisfy { $0 == " " || $0.isNumber } }      // "Inbox 12", but "Archive all mail" is another button than "Archive all"
    }
}

/// Keeps the two models from acting at the same moment.
final class AsyncMutex: @unchecked Sendable {
    private let lock = NSLock(); private var busy = false, queue: [CheckedContinuation<Void, Never>] = []
    func run<T>(_ f: () async -> T) async -> T {
        await withCheckedContinuation { k in
            let go: Bool = lock.withLock { if busy { queue.append(k); return false }; busy = true; return true }
            if go { k.resume() }
        }
        let r = await f()
        let next: CheckedContinuation<Void, Never>? = lock.withLock { if queue.isEmpty { busy = false; return nil }; return queue.removeFirst() }
        next?.resume()
        return r
    }
}

final class Flag: @unchecked Sendable {
    private let lock = NSLock(); private var v: Bool
    init(_ v: Bool) { self.v = v }
    var isOn: Bool { lock.withLock { v } }
    /// True only for the call that changed it.
    @discardableResult func set(_ n: Bool) -> Bool { lock.withLock { defer { v = n }; return v != n } }
}

/// Short replies that are about the task before, not a new one.
enum FollowUp {
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
    private static let goOn = "(?:(?:try|do it|try it|try that|try this) again|retry|continue|go on|carry on|keep (?:going|playing|trying|working)|réessaie[rz]?|réessaye[rz]?|recommence[rz]?|continue[rz]|vas[- ]y|allez[- ]y)"
    private static let kind = "(?:[, ]+(?:please|now|then|thanks|working|playing|to play|à jouer|de jouer|(?:with )?(?:the|this|my) game|(?:avec )?(?:la|ma) partie|(?:avec )?le jeu|with (?:it|that|this|the (?:task|rest|job|request))|the (?:task|rest|job|request)|from there|(?:from )?where you (?:stopped|left off)|stp|svp|s'il (?:te|vous) pla[iî]t|merci|maintenant|alors|comme ça|avec ça|la tâche|la demande|où tu t'es arrêtée?|où vous vous êtes arrêtée?))*"
    private static let before = "^(?:(?:ok(?:ay)?|yes|yeah|oui|please|and|then|et|alors)[, ]+)*"
    /// Nothing else is asked for. "Go on Google and search shoes" is a request of its own.
    private static let again = rx(before + goOn + kind + "(?:[, ]+(?:and )?" + goOn + kind + ")*[ .!?…]*$|^(?:i|i'll|je|j'ai)\\b.*[, ](?:then|puis) continue[rz]?[ .!]*$")
    /// The same with how or how long: "try again with Safari", "continue until the end".
    private static let againBut = rx(before + goOn + kind + "[, ]+(?:but|with|using|until|and (?!(?:open|go|search|play)\\b)|mais|avec|jusqu|et (?!(?:ouvre|va|cherche|joue)\\b))")
    private static let onward = rx("^(ok(ay)?[, ]+|and |so |d'accord[, ]+|et )*((what('s| is) |show me )?(the )?next( step| one| thing)?|then( what)?|now what|what now|done|i did( it)?|(montre(-| )moi )?(la suite|l'étape suivante|la prochaine( étape)?)|ensuite|après|maintenant|suivante?|c'est fait|fait)[ .!?]*$")
    private static let drop = rx("^(leave it( there| here)?|stop( here| there)?|cancel|never ?mind|laisse(-le| ça)?( là)?|arrête( là)?|annule tout|laisse tomber)[ .!]*$")
    private static let undoing = rx("^(undo|undo (that|it|this)|annule|annule (ça|cela))[ .!]*$")
    private static let question = rx("^(what|who|whose|when|where|which|how|why|is|are|was|does|did|do i|can you tell|tell me|read|quel|quelle|quels|qui|que|qu'|quand|où|combien|est-ce|pourquoi|comment|dis-moi|lis)\\b|\\?\\s*$")
    private static let fact = rx("^(what|what's|who|who's|when|where|which|how (many|much|old|tall|long|far|big|high)|quel|quelle|quels|quelles|qui|quand|où|combien)\\b")
    private static let more = rx("\\b(and|then|also|et|puis|ensuite|aussi)\\b")
    private static func has(_ r: NSRegularExpression, _ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\u{2019}", with: "'")
        return r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil
    }
    static func isContinue(_ s: String) -> Bool { s.count < 80 && has(again, s) }
    /// Goes on with the task before, and says something more about it. These words count too.
    static func continuesWith(_ s: String) -> Bool { s.count < 160 && !isContinue(s) && has(againBut, s) }
    /// After something was pointed out: the user did it and wants the next one.
    static func isNext(_ s: String) -> Bool { s.count < 60 && has(onward, s) }
    static func isDrop(_ s: String) -> Bool { has(drop, s) }
    static func isUndo(_ s: String) -> Bool { has(undoing, s) }
    /// One plain question about a fact, with nothing else to do.
    static func asksForFact(_ s: String) -> Bool { has(fact, s) && !has(more, s) }
    static func isQuestion(_ s: String) -> Bool { has(question, s) && !has(politeOrder, s) }
    /// "Can you add lunch to my calendar?" is an order. "Can you tell me the time?" and "Could you find a flight?" want an answer.
    private static let politeOrder = rx("^(?:(?:hey|ok(?:ay)?|so|please|and|alors|dis|s'il (?:te|vous) plaît)[, ]+)*(?:(?:can|could|would|will) you(?: please| just| also)? (?!(?:please |just |also )?(?:tell|say|explain|read|describe|see|hear|find|check|look|search|show|compare|summari[sz]e|translate|help|give|recommend|suggest|confirm|remember|know|understand|think|be|have|like|do)\\b)"
        + "|(?:est-ce que )?(?:(?:tu|vous) (?:peux|pourrais|pouvez|pourriez|veux|voulez)(?: bien)?|(?:peux|pourrais|pouvez|pourriez|veux|voulez)[- ](?:tu|vous)(?: bien)?) (?:(?:me|nous|le|la|les|lui|leur) |m'|l')*(?!(?:me |nous |m'|l')*(?:dire|expliquer|lire|décrire|voir|entendre|trouver|vérifier|regarder|chercher|montrer|comparer|résumer|traduire|aider|donner|recommander|conseiller|suggérer|confirmer|savoir|comprendre|être|avoir|faire)\\b))\\p{L}")
}

/// Whether an answer can be found again on the screen it was read from. Strict: any doubt means the normal check.
enum Grounded {
    private static func tokens(_ s: String) -> [String] {
        s.split { !$0.isLetter && !$0.isNumber && $0 != "." && $0 != "," }.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,")) }.filter { !$0.isEmpty }
    }
    private static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil) }
    static func holds(_ answer: String, on s: Snapshot, request: String) -> Bool {
        guard s.elements.contains(where: \.isWeb), PageState.of(s) == .loaded else { return false }
        let page = Set(tokens(fold(s.text + "\n" + s.page))), asked = Set(tokens(fold(request)))
        var found = 0
        for (i, t) in tokens(answer).enumerated() {
            let number = t.contains(where: \.isNumber), name = i > 0 && t.first!.isUppercase
            guard number || name else { continue }
            let f = fold(t)
            if page.contains(f) { if !asked.contains(f) { found += 1 }; continue }
            if !number, asked.contains(f) { continue }          // the user's own words may be repeated, numbers may not
            return false
        }
        return found > 0                                         // something new was read, not only the question said back
    }
}

/// "Undo", "annule": the same words for what Skyglide does by itself.
public enum UndoWords { public static func match(_ s: String) -> Bool { FollowUp.isUndo(s) } }
