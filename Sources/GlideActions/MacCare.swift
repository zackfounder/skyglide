import Foundation
import GlideKit

// How this Mac is doing, in plain words. Reads only: quitting an app or moving a file stays with the agent and its gate, so here the user is only told what to say.

/// One app with all its helpers, by name only.
public struct MacApp: Sendable, Equatable {
    /// `cpu` is a share of the whole Mac, 0 to 1. `energy` is a share of what all readable apps used. `memory` is in bytes.
    public let name: String, cpu: Double, memory: Int64, energy: Double
    /// Open with windows of its own, so the user can quit it by name.
    public let canQuit: Bool
    public init(_ name: String, cpu: Double = 0, memory: Int64 = 0, energy: Double = 0, canQuit: Bool = false) { self.name = name; self.cpu = cpu; self.memory = memory; self.energy = energy; self.canQuit = canQuit }
}
public struct MacLoad: Sendable, Equatable {
    public enum Pressure: Int, Sendable { case normal = 1, tight = 2, critical = 4 }
    /// Share of the whole Mac that is working, and what no app that can be read accounts for: macOS itself, other users, programs that just ended.
    public var busy: Double, rest: Double, apps: [MacApp]
    public var pressure: Pressure, memoryUsed: Int64, memoryTotal: Int64, swap: Int64, hot: Bool, lowPower: Bool
    public init(busy: Double = 0, rest: Double = 0, apps: [MacApp] = [], pressure: Pressure = .normal, memoryUsed: Int64 = 0, memoryTotal: Int64 = 0, swap: Int64 = 0, hot: Bool = false, lowPower: Bool = false) {
        self.busy = busy; self.rest = rest; self.apps = apps; self.pressure = pressure; self.memoryUsed = memoryUsed; self.memoryTotal = memoryTotal; self.swap = swap; self.hot = hot; self.lowPower = lowPower
    }
}
public struct MacBattery: Sendable, Equatable {
    /// `minutes` until empty, or until full while charging. Nil while macOS is still working it out.
    public var percent: Int, plugged: Bool, charging: Bool, minutes: Int?, needsService: Bool, cycles: Int?, madeFor: Int?
    public init(percent: Int, plugged: Bool = false, charging: Bool = false, minutes: Int? = nil, needsService: Bool = false, cycles: Int? = nil, madeFor: Int? = nil) {
        self.percent = percent; self.plugged = plugged; self.charging = charging; self.minutes = minutes; self.needsService = needsService; self.cycles = cycles; self.madeFor = madeFor
    }
}
public struct MacDisk: Sendable, Equatable { public let free: Int64, total: Int64; public init(free: Int64, total: Int64) { self.free = free; self.total = total } }
public struct MacLogin: Sendable, Equatable { public let apps: [String], helpers: [String]; public init(apps: [String], helpers: [String]) { self.apps = apps; self.helpers = helpers } }
public struct MacFile: Sendable, Equatable { public let name: String, size: Int64, touched: Date?; public init(name: String, size: Int64, touched: Date?) { self.name = name; self.size = size; self.touched = touched } }
/// `whole` is false when time ran out, so the sizes are at least this much. `files` are the things lying directly in the folder.
public enum MacFolder: Sendable, Equatable { case read([MacFile], whole: Bool), denied, missing }

/// The Mac itself, behind a small door so tests can stand in for it. Nothing here may ask for a permission, except `downloads`.
public protocol MacReading: Sendable {
    func load() async -> MacLoad
    func battery() -> MacBattery?
    func disk() -> MacDisk?
    func upFor() -> TimeInterval
    func login() -> MacLogin
    func downloads() -> MacFolder
}

public final class MacCare: LocalSkill {
    enum Ask: CaseIterable { case health, slow, cpu, memory, battery, batteryHealth, space, login, downloads, uptime }
    private let mac: MacReading, now: @Sendable () -> Date
    public init(_ mac: MacReading = ThisMac(), now: @escaping @Sendable () -> Date = { Date() }) { self.mac = mac; self.now = now; Task.detached(priority: .utility) { _ = Self.table } }

    public func answer(_ request: Request) async -> LocalAnswer? {
        guard let (ask, l) = Self.match(request.text) else { return nil }
        switch ask {
        case .health, .slow:
            async let load = mac.load(); let disk = mac.disk(), battery = mac.battery()
            return Self.state(Self.local(await load, l), disk, battery, up: mac.upFor(), slow: ask == .slow, l)
        case .cpu: return Self.cpu(Self.local(await mac.load(), l), l)
        case .memory: return Self.memory(Self.local(await mac.load(), l), l)
        case .battery, .batteryHealth:
            guard let b = mac.battery() else { return LocalAnswer(l.say("This Mac has no battery.", "Ce Mac n’a pas de batterie.")) }
            return ask == .battery ? Self.battery(b, Self.local(await mac.load(), l), l) : Self.batteryHealth(b, l)
        case .space: return Self.space(mac.disk(), l)
        case .login: return Self.login(mac.login(), l)
        case .downloads: return Self.downloads(mac.downloads(), now(), l)
        case .uptime: let t = Self.span(mac.upFor(), l); return LocalAnswer(l.say("Your Mac has been on for \(t).", "Votre Mac est allumé depuis \(t)."))
        }
    }

    // MARK: What was asked. The whole sentence has to fit, so a second step or another subject is never swallowed.
    static func match(_ text: String) -> (Ask, Language)? {
        guard text.utf8.count < 160 else { return nil }
        var s = " " + text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
        guard subjects.contains(where: { s.contains($0) }) else { return nil }
        // A sentence that goes on after a comma or a full stop is more than one question.
        if text.trimmingCharacters(in: .init(charactersIn: " .?!…\n")).contains(where: { ".;?!\n&+".contains($0) }) { return nil }
        s = s.trimmingCharacters(in: .whitespaces); let n = NSRange(s.startIndex..., in: s)
        for (ask, l, r) in table where r.firstMatch(in: s, range: n) != nil { return (ask, l) }
        return nil
    }
    private static let subjects = [" mac", " imac", " ordi", " computer ", " laptop ", " machine ", " portable ", "batter", " space ", " espace ", " place ", "stockage", "storage", " dis", " drive ", " log", " startup ", " start", " demarrage ", " connexion ", " session ",
                                   "download", "telechargement", " cpu ", " ram ", "memoire", "memory", "process", " power ", " energ", " boot ", " sign in ", " lancement ", " ouverture ", " allumage "]
    private static let table: [(Ask, Language, NSRegularExpression)] = {
        let mac = "(?:(?:my|the|this) (?:mac(?:book)?(?: (?:air|pro|mini|studio))?|imac|computer|laptop|machine))", ordi = "(?:(?:mon|le|ce|cet|l) (?:mac(?:book)?(?: (?:air|pro|mini|studio))?|imac|ordinateur(?: portable)?|ordi)|(?:ma|la|cette) machine)"
        // Only what is surely this Mac: "the battery" or "this computer" may be one for sale on the screen.
        let mine = "my (?:mac(?:book)?(?: (?:air|pro|mini|studio))?|imac|computer|laptop|machine)", mien = "(?:mon (?:mac(?:book)?(?: (?:air|pro|mini|studio))?|imac|ordinateur(?: portable)?|ordi)|ma machine)"
        let first = "(?:(?:hey|ok|so|please|and) )?(?:(?:can|could) you )?(?:please )?(?:(?:tell me|show me|check|see|do you know) )?", last = "(?: (?:right now|now|today|at the moment|currently|please|thanks|thank you))*"
        let debut = "(?:(?:dis|alors|et|ok) )?(?:(?:tu peux|peux tu|pouvez vous|vous pouvez|est ce que tu peux) )?(?:(?:me )?(?:dire|montrer) |(?:dis|montre|dites|montrez) moi )?(?:ce qui |est ce que )?", fin = "(?: (?:en ce moment|maintenant|la|actuellement|aujourd hui|s il te plait|s il vous plait|stp|svp|merci))*"
        let sur = "sur (?:\(ordi)|(?:mon|le) disque(?: dur)?)"
        let downs = "(?:in|inside) (?:my |the )?downloads?(?: folder)?", tele = "(?:dans|de) (?:mes |les |le |mon )?(?:dossier )?(?:de |des )?(?:telechargements?|downloads)"
        let start = "(?:at|on|after) (?:login|log in|startup|start up|boot|sign in)|when (?:i (?:log ?in|sign in|(?:start|turn on|restart|boot) \(mac)|(?:start|turn|boot) \(mac) (?:up|on))|\(mac) (?:starts|boots|turns on)(?: up)?)"
        let boot = "(?:au (?:demarrage|lancement|login)|a la connexion|a l (?:ouverture|allumage)(?: de(?: la| ma)? session)?|quand (?:j (?:allume|ouvre)|je (?:demarre|redemarre|lance)) (?:\(ordi)|ma session)|quand \(ordi) (?:demarre|s allume))(?: (?:de|du) (?:\(ordi)|mac))?"
        let rows: [(Ask, Language, [String])] = [
            (.health, .en, ["how(?: is| s) \(mine)(?: doing| feeling| running| holding up)?", "how \(mine) is doing", "is \(mine) (?:ok|okay|healthy|doing ok(?:ay)?|doing well|all right|alright|in good shape)", "(?:what(?: is| s) the )?(?:state|health|status) of \(mine)", "(?:what(?: is| s) )?my mac(?: s)? (?:health|status)"]),
            (.health, .fr, ["comment (?:va|vas|se porte|se sent) \(mien)", "comment \(mien) (?:va|se porte)", "\(mien) (?:va|se porte)(?: t il)? bien", "(?:quel est )?l etat de \(mien)", "etat de \(mien)"]),
            (.slow, .en, ["why(?: is| s) \(mac) (?:(?:so|very|really|being|running|getting|this|that|still|all of a sudden) )*(?:slow|slower|laggy|lagging|sluggish)(?: than (?:before|usual))?", "why \(mac) is (?:so |very |really )?(?:slow|laggy|lagging)", "what(?: is| s) (?:slowing (?:down \(mac)|\(mac) down)|making \(mac) (?:so )?(?:slow|laggy|lag))", "\(mac) is (?:so |very |really |too )?(?:slow|laggy|lagging|sluggish)"]),
            (.slow, .fr, ["pourquoi (?:est ce que |c est que )?\(ordi) (?:est(?: il| elle)?|rame|lague|ralentit)(?: t il| t elle)?(?: (?:si|tres|aussi|tellement|autant|trop))*(?: (?:lent|lente|long|longue))?", "qu est ce qui (?:ralentit|fait ramer) \(ordi)", "(?:qui )?ralentit \(ordi)", "\(ordi) (?:est (?:tres |si |trop |vraiment )?lente?|rame|lague)(?: trop| beaucoup)?"]),
            (.cpu, .en, ["what(?: is| s) (?:using|eating|hogging|taking)(?: up)?(?: all| the most)?(?: of)? (?:my |the )?(?:cpu|processor)", "(?:what|which) (?:app|apps|program|programs) (?:is|are|use|uses) (?:using )?(?:the )?most (?:cpu|processor)"]),
            (.cpu, .fr, ["qu est ce qui (?:utilise|prend|consomme|mange)(?: tout| le plus)?(?: de| du)? ?(?:le |mon |du )?(?:cpu|processeur)", "quelles? (?:app|apps|appli|applis|application|applications) (?:utilise|prend|consomme|utilisent|prennent|consomment) le plus (?:de |le |mon )?(?:cpu|processeur)"]),
            (.memory, .en, ["what(?: is| s) (?:using|eating|hogging|taking|filling)(?: up)?(?: all| the most)?(?: of)? (?:my |the )?(?:memory|ram)", "(?:what|which) (?:app|apps|program|programs) (?:is|are|use|uses) (?:using )?(?:the )?most (?:memory|ram)"]),
            (.memory, .fr, ["qu est ce qui (?:utilise|prend|consomme|mange|remplit)(?: toute?| le plus)?(?: de)? ?(?:la |ma )?(?:memoire(?: vive)?|ram)", "quelles? (?:app|apps|appli|applis|application|applications) (?:utilise|prend|consomme|utilisent|prennent|consomment) le plus (?:de |la |ma )?(?:memoire(?: vive)?|ram)"]),
            (.battery, .en, ["what(?: is| s) (?:using|draining|eating|killing|consuming)(?: up)?(?: all| the most)?(?: of)? (?:my |the )?(?:mac(?: s)? )?battery(?: life| power)?(?: so (?:fast|quickly))?", "why(?: is| s) (?:my|the) battery (?:draining|dying|dropping|going down)(?: so| this)?(?: fast| quickly)?", "(?:what|which) (?:app|apps|program|programs) (?:is|are|use|uses) (?:using )?(?:the )?most (?:battery|power|energy)(?: life)?"]),
            (.battery, .fr, ["qu est ce qui (?:utilise|consomme|vide|mange|draine|pompe|bouffe|decharge)(?: toute?| le plus)?(?: de)? ?(?:ma |la )?batterie(?: (?:si|aussi) vite)?", "(?:utilise|consomme|vide) (?:ma|la) batterie", "quelles? (?:app|apps|appli|applis|application|applications) (?:utilise|consomme|vide|utilisent|consomment|vident) le plus (?:de |la |ma |d )?(?:batterie|energie)", "pourquoi (?:est ce que )?(?:ma|la) batterie se (?:vide|decharge)(?: t elle)?(?: (?:si|aussi|trop) vite)?"]),
            (.batteryHealth, .en, ["how(?: is| s) my battery(?: doing| health)?", "(?:what(?: is| s) )?(?:my )?battery health", "is my battery (?:ok|okay|healthy|good|still good|in good shape|worn out)", "how much battery (?:do i have(?: left)?|is left)"]),
            (.batteryHealth, .fr, ["comment va ma batterie", "ma batterie (?:va|est)(?: elle| t elle)?(?: encore)? (?:bien|bonne|en bon etat)", "(?:quel est |quelle est )?(?:l etat|la sante|etat|sante) de ma batterie", "combien (?:de batterie (?:il )?(?:me )?reste(?: t il)?|(?:il )?me reste t il de batterie)", "il (?:me )?reste combien de batterie", "combien de batterie (?:j ai|ai je)(?: encore)?"]),
            (.space, .en, ["how much (?:(?:free|disk|storage|more) )*(?:space|storage) (?:do i|have i) (?:still )?(?:have|got)(?: left| free| available)?(?: on (?:\(mac)|(?:my|the) (?:disk|hard drive|hard disk)))?", "how much (?:(?:free|disk|storage) )*(?:space|storage) is (?:there |still )?(?:left |free |available )?on (?:\(mac)|(?:my|the) (?:disk|hard drive|hard disk))", "how full is (?:\(mac)|(?:my|the) (?:disk|hard drive|hard disk|storage))", "is my (?:disk|hard drive|hard disk|storage) (?:nearly |almost )?full", "am i (?:running )?(?:low on|out of) (?:disk |storage )?(?:space|storage)"]),
            (.space, .fr, ["combien (?:d espace|de place|de stockage)(?: (?:disque|libre|disponible))* (?:j ai|ai je|il me reste|me reste|me reste t il|est ce qu il me reste)(?: (?:encore|de libre|libre|disponible))*(?: \(sur))?", "combien (?:d espace|de place|de stockage)(?: (?:disque|libre|disponible))* (?:il reste|reste t il)(?: (?:encore|de libre|libre|disponible))* \(sur)", "il me reste combien (?:d espace|de place|de stockage)(?: (?:disque|libre))*(?: \(sur))?", "il reste combien (?:d espace|de place|de stockage)(?: (?:disque|libre))* \(sur)", "j ai combien (?:d espace|de place|de stockage)(?: (?:disque|libre))*(?: sur (?:\(ordi)|(?:mon|le) disque(?: dur)?))?", "mon disque(?: dur)? est(?: il)? (?:presque )?plein"]),
            (.login, .en, ["(?:what|which)(?: (?:app|apps|programs?|things))? (?:opens?|starts?|launch(?:es)?|runs?)(?: up)?(?: automatically| by (?:itself|themselves))? (?:\(start))", "what are my (?:login|startup) (?:items|apps)", "what my (?:login|startup) (?:items|apps) are"]),
            (.login, .fr, ["(?:qu est ce qui )?(?:s ouvre|se lance|demarre)(?: (?:automatiquement|tout seul))? \(boot)", "quelles? (?:app|apps|appli|applis|application|applications|programmes?) (?:s ouvre(?:nt)?|se lance(?:nt)?|demarre(?:nt)?)(?: (?:automatiquement|toutes seules))? \(boot)"]),
            (.downloads, .en, ["what(?: is| s)? (?:takes?|taking|using|uses|eating)(?: up)?(?: all)?(?: (?:the|so much|most|the most|my))*(?: of the)? (?:space|room|storage) \(downs)", "what(?: are| is| s) (?:the |my )?(?:big|biggest|largest|large|old|oldest|heaviest)(?: (?:and|or) (?:big|biggest|largest|large|old|oldest))? (?:files?|things?|items?|stuff) \(downs)", "how (?:big|heavy|full) is (?:my |the )?downloads?(?: folder)?"]),
            (.downloads, .fr, ["(?:qu est ce qui )?(?:prend|occupe|prennent)(?: (?:toute|autant|tant|le plus))?(?: (?:de|d|la|l))* (?:place|espace) \(tele)", "quels sont (?:les |mes )?(?:plus )?(?:gros|vieux|grands|anciens|lourds)(?: et (?:vieux|gros|anciens))? fichiers(?: les plus (?:gros|lourds|anciens|vieux))? \(tele)", "quels sont (?:les |mes )?fichiers les plus (?:gros|lourds|anciens|vieux) \(tele)", "combien (?:pese|pesent) (?:mes |les |le dossier )(?:de |des )?telechargements"]),
            (.uptime, .en, ["how long has \(mac) been (?:on|running|up|awake)", "when did i last (?:restart|reboot) \(mac)"]),
            (.uptime, .fr, ["(?:depuis (?:combien de temps|quand)) (?:est ce que )?\(ordi) est(?: il)? allumee?", "\(ordi) est allumee? depuis (?:combien de temps|quand)", "quand (?:est ce que j ai|ai je|j ai) redemarre \(ordi)(?: pour la derniere fois)?"]),
        ]
        return rows.map { a, l, p in (a, l, try! NSRegularExpression(pattern: "^\(l == .en ? first : debut)(?:\(p.joined(separator: "|")))\(l == .en ? last : fin)$")) }
    }()

    // MARK: Answers
    /// What weighs on the Mac, worst first. `text` stands on its own, `more` adds the reason.
    struct Finding: Equatable { let text: String, app: MacApp? }
    static func findings(_ m: MacLoad, _ disk: MacDisk?, _ l: Language) -> [Finding] {
        var out: [Finding] = []; let worker = m.apps.max { $0.cpu < $1.cpu }, holder = m.apps.max { $0.memory < $1.memory }
        // Named only when it does more than the part that cannot be read.
        let top = worker.flatMap { $0.cpu >= 0.05 && $0.cpu >= m.rest ? $0 : nil }, most = top.map { $0.cpu > m.busy / 2 } ?? false
        if m.hot { out.append(.init(text: l.say("Your Mac is hot, so it slows itself down", "Votre Mac est chaud, alors il ralentit de lui-même") + (top.map { l.say(": \($0.name) works the hardest", " : \($0.name) travaille le plus") } ?? "") + ".", app: top)) }
        if m.pressure != .normal, let h = holder { out.append(.init(text: l.say("Your Mac is short of memory: \(h.name) holds the most, \(l.bytes(h.memory, memory: true)).", "Votre Mac manque de mémoire : \(h.name) en prend le plus, \(l.bytes(h.memory, memory: true))."), app: h)) }
        if m.busy >= 0.6 { out.append(.init(text: top.map { most ? l.say("Your Mac is busy: \($0.name) uses most of it.", "Votre Mac est très occupé : \($0.name) en prend la plus grande part.") : l.say("Your Mac is busy: \($0.name) uses the most, \(l.percent($0.cpu)).", "Votre Mac est très occupé : \($0.name) en prend le plus, \(l.percent($0.cpu)).") }
                                                      ?? l.say("Your Mac is busy, mostly with macOS and small programs.", "Votre Mac est très occupé, surtout par macOS et de petits programmes."), app: top)) }
        if let d = disk, tight(d) { out.append(.init(text: l.say("Your disk is nearly full: \(l.bytes(d.free)) left.", "Votre disque est presque plein : il reste \(l.bytes(d.free))."), app: nil)) }
        if m.lowPower { out.append(.init(text: l.say("Low Power Mode is on, which makes your Mac slower.", "Le mode économie d’énergie est activé, ce qui ralentit votre Mac."), app: nil)) }
        if m.pressure == .normal, m.memoryTotal > 0, m.swap > m.memoryTotal / 4 { out.append(.init(text: l.say("\(l.bytes(m.swap, memory: true)) of memory has moved to the disk, which is slower.", "\(l.bytes(m.swap, memory: true)) de mémoire sont passés sur le disque, qui est plus lent."), app: holder)) }
        return out
    }
    static func tight(_ d: MacDisk) -> Bool { d.free < max(10_000_000_000, min(d.total / 20, 50_000_000_000)) }

    static func state(_ m: MacLoad, _ disk: MacDisk?, _ battery: MacBattery?, up: TimeInterval, slow: Bool, _ l: Language) -> LocalAnswer {
        let all = findings(m, disk, l), long = up > 14 * 86_400, on = span(up, l)
        let text: String, sub: String
        if let f = all.first { text = f.text; sub = offer(f.app, l) ?? (all.count > 1 ? all[1].text : "") }
        else if slow { text = l.say("Nothing is slowing your Mac down right now.", "Rien ne ralentit votre Mac en ce moment."); sub = long ? l.say("It has been on for \(on), so a restart may help.", "Il est allumé depuis \(on), un redémarrage peut aider.") : l.say("Ask me again when it feels slow.", "Redemandez-moi quand il ralentit.") }
        else { text = l.say("Your Mac is doing well.", "Votre Mac va bien."); sub = [l.say("\(l.percent(m.busy)) busy", "Occupé à \(l.percent(m.busy))"), disk.map { l.say("\(l.bytes($0.free)) free", "\(l.bytes($0.free)) libres") }].compactMap { $0 }.joined(separator: l.say(", with ", ", avec ")) + "." }
        var facts = [fact(l.say("Processor", "Processeur"), l.percent(m.busy), l.say("of the whole Mac", "de tout le Mac")),
                     fact(l.say("Memory", "Mémoire"), l.bytes(m.memoryUsed, memory: true), [l.say("of \(l.bytes(m.memoryTotal, memory: true))", "sur \(l.bytes(m.memoryTotal, memory: true))"), m.pressure == .normal ? l.say("enough", "suffisante") : l.say("tight", "juste")].joined(separator: ", "))]
        if let d = disk { facts.append(fact(l.say("Disk", "Disque"), l.bytes(d.free), l.say("free of \(l.bytes(d.total))", "libres sur \(l.bytes(d.total))"))) }
        if let b = battery { facts.append(fact(l.say("Battery", "Batterie"), l.percent(b.percent), charge(b, l))) }
        else { facts.append(fact(l.say("On for", "Allumé depuis"), on, "")) }
        var notes = all.dropFirst().filter { $0.text != sub }.map { "- " + $0.text }
        if battery != nil || long { notes.append("- " + l.say("On for \(on).", "Allumé depuis \(on).")) }
        if long, all.isEmpty == false || !slow { notes.append("- " + l.say("A restart now and then keeps it quick.", "Un redémarrage de temps en temps le garde rapide.")) }
        return LocalAnswer([text, sub].filter { !$0.isEmpty }.joined(separator: " "), spoken: text, title: text,
                           blocks: [title(text, sub), json(["t": "facts", "items": facts]), work(m, l)].compactMap { $0 } + (notes.isEmpty ? [] : [json(["t": "text", "text": notes.joined(separator: "\n")])]))
    }
    static func cpu(_ m: MacLoad, _ l: Language) -> LocalAnswer {
        guard let a = m.apps.max(by: { $0.cpu < $1.cpu }), a.cpu >= 0.01 else { return LocalAnswer(l.say("Almost nothing: your Mac is resting.", "Presque rien : votre Mac se repose.")) }
        if m.rest > a.cpu {
            let text = l.say("Mostly macOS and small programs, \(l.percent(m.rest)) of your Mac.", "Surtout macOS et de petits programmes, \(l.percent(m.rest)) de votre Mac."), sub = l.say("Of your apps, \(a.name) uses the most, \(l.percent(a.cpu)).", "Parmi vos apps, \(a.name) en prend le plus, \(l.percent(a.cpu)).")
            return LocalAnswer(text + " " + sub, spoken: text, title: text, blocks: [title(text, sub), work(m, l)].compactMap { $0 })
        }
        let text = l.say("\(a.name) uses the most, \(l.percent(a.cpu)) of your Mac.", "\(a.name) en prend le plus, \(l.percent(a.cpu)) de votre Mac."), sub = offer(a, l) ?? ""
        return LocalAnswer([text, sub].filter { !$0.isEmpty }.joined(separator: " "), spoken: text, title: text, blocks: [title(text, sub), work(m, l)].compactMap { $0 })
    }
    static func memory(_ m: MacLoad, _ l: Language) -> LocalAnswer {
        let top = m.apps.filter { $0.memory >= 50_000_000 }.sorted { $0.memory > $1.memory }.prefix(8)
        guard let a = top.first else { return LocalAnswer(l.say("I can’t read what uses your memory.", "Je n’arrive pas à lire ce qui utilise votre mémoire."), ok: false) }
        let text = l.say("\(a.name) uses the most memory, \(l.bytes(a.memory, memory: true)).", "\(a.name) utilise le plus de mémoire, \(l.bytes(a.memory, memory: true)).")
        let sub = m.pressure == .normal ? l.say("Your Mac still has enough.", "Votre Mac en a encore assez.") : offer(a, l) ?? l.say("Your Mac is running short.", "Votre Mac commence à en manquer.")
        return LocalAnswer(text + " " + sub, spoken: text, title: text, blocks: [title(text, sub),
            bars(l.say("\(a.name) holds the most", "\(a.name) en garde le plus"), l.say("Memory of each app, helpers included", "Mémoire de chaque app, avec ses assistants"), l.say("GB", "Go"), top.map { ($0.name, Double($0.memory) / 1_073_741_824) }, l.say("\(l.bytes(m.memoryUsed, memory: true)) used of \(l.bytes(m.memoryTotal, memory: true)) in all.", "\(l.bytes(m.memoryUsed, memory: true)) utilisés sur \(l.bytes(m.memoryTotal, memory: true)) en tout."))])
    }
    static func battery(_ b: MacBattery, _ m: MacLoad, _ l: Language) -> LocalAnswer {
        // Where macOS does not measure energy, work done is the closest thing.
        let measured = m.apps.contains { $0.energy > 0 }, sum = m.apps.reduce(0) { $0 + $1.cpu }
        let share = m.apps.map { ($0, measured ? $0.energy : sum > 0 ? $0.cpu / sum : 0) }.filter { $0.1 >= 0.01 }.sorted { $0.1 > $1.1 }.prefix(8)
        let left = l.say("\(l.percent(b.percent)) left, \(charge(b, l)).", "Il reste \(l.percent(b.percent)), \(charge(b, l)).")
        guard let top = share.first, m.busy >= 0.03 else { return LocalAnswer(l.say("No app is using much power right now. ", "Aucune app ne consomme beaucoup en ce moment. ") + left) }
        let text = l.say("\(top.0.name) uses the most power right now.", "\(top.0.name) consomme le plus en ce moment.")
        return LocalAnswer(text + " " + left, title: text, blocks: [title(text, offer(top.0, l) ?? left), json(["t": "facts", "items": batteryFacts(b, l)]),
            bars(l.say("\(top.0.name) takes the largest share", "\(top.0.name) prend la plus grande part"), l.say("Share of the energy your apps used just now", "Part de l’énergie utilisée par vos apps à l’instant"), "%", share.map { ($0.0.name, $0.1 * 100) },
                 l.say("A quick look at this moment. The screen and macOS itself are not counted.", "Un coup d’œil à cet instant. L’écran et macOS lui-même ne sont pas comptés."))])
    }
    static func batteryHealth(_ b: MacBattery, _ l: Language) -> LocalAnswer {
        let state = b.needsService ? l.say("Your battery needs a check.", "Votre batterie a besoin d’un contrôle.") : l.say("Your battery is fine.", "Votre batterie va bien.")
        let cycles = b.cycles.map { c in b.madeFor.map { l.say(" It has done \(c) of the \($0) charge cycles it is made for.", " Elle a fait \(c) des \($0) cycles de charge prévus.") } ?? l.say(" It has done \(c) charge cycles.", " Elle a fait \(c) cycles de charge.") } ?? ""
        return LocalAnswer("\(l.percent(b.percent)), \(charge(b, l)). " + state + cycles)
    }
    private static func batteryFacts(_ b: MacBattery, _ l: Language) -> [[String: String]] {
        [fact(l.say("Charge", "Charge"), l.percent(b.percent), charge(b, l)), fact(l.say("Health", "Santé"), b.needsService ? l.say("To check", "À vérifier") : l.say("Normal", "Normale"), "")]
            + (b.cycles.map { [fact(l.say("Charge cycles", "Cycles de charge"), "\($0)", b.madeFor.map { l.say("made for \($0)", "prévue pour \($0)") } ?? "")] } ?? [])
    }
    static func charge(_ b: MacBattery, _ l: Language) -> String {
        let t = b.minutes.map { span(TimeInterval($0 * 60), l) }
        if b.charging { return t.map { l.say("full in about \($0)", "pleine dans environ \($0)") } ?? l.say("charging", "en charge") }
        if b.plugged { return l.say("plugged in", "sur secteur") }
        return t.map { l.say("about \($0) to go", "encore environ \($0)") } ?? l.say("on battery", "sur batterie")
    }
    static func space(_ d: MacDisk?, _ l: Language) -> LocalAnswer {
        guard let d, d.total > 0 else { return LocalAnswer(l.say("I can’t read your disk right now.", "Je n’arrive pas à lire votre disque pour le moment."), ok: false) }
        let text = l.say("You have \(l.bytes(d.free)) free out of \(l.bytes(d.total)).", "Il vous reste \(l.bytes(d.free)) sur \(l.bytes(d.total)).")
        return LocalAnswer(tight(d) ? text + l.say(" That is getting tight. Ask me “what takes up space in Downloads”.", " Ça devient juste. Demandez-moi « qu’est-ce qui prend de la place dans Téléchargements ».") : text, spoken: text)
    }
    static func login(_ o: MacLogin, _ l: Language) -> LocalAnswer {
        let n = o.apps.count, shown = o.apps.prefix(3).joined(separator: ", "), more = n - min(n, 3)
        let text = n == 0 ? l.say("I found no app that opens when you log in. System Settings may list others.", "Je n’ai trouvé aucune app qui s’ouvre à la connexion. Réglages Système peut en montrer d’autres.")
            : l.say(n == 1 ? "One app opens when you log in: \(shown)." : "\(n) apps open when you log in: \(shown)\(more > 0 ? " and \(more) more" : "").", n == 1 ? "Une app s’ouvre à la connexion : \(shown)." : "\(n) apps s’ouvrent à la connexion : \(shown)\(more > 0 ? " et \(more) de plus" : "").")
        guard n > 3 || !o.helpers.isEmpty else { return LocalAnswer(text) }
        let sub = l.say("To change this, say “open Login Items settings”.", "Pour changer cela, dites « ouvre les réglages Ouverture ».")
        var blocks = [title(text, sub)]
        if n > 0 { blocks += [heading(l.say("Apps", "Apps")), list(o.apps, 20, l)] }
        if !o.helpers.isEmpty { blocks += [heading(l.say("Small helpers in the background", "Petits assistants en arrière-plan")), json(["t": "text", "text": l.say("\(o.helpers.count) set to start with your session.", "\(o.helpers.count) prévus au début de votre session.")]), list(o.helpers, 12, l)] }
        return LocalAnswer(text, title: text, blocks: blocks)
    }
    static func downloads(_ f: MacFolder, _ now: Date, _ l: Language) -> LocalAnswer {
        switch f {
        case .denied: return LocalAnswer(l.say("I’m not allowed to look in Downloads. You can allow it in System Settings, Privacy & Security, Files & Folders.", "Je n’ai pas le droit de regarder dans Téléchargements. Vous pouvez l’autoriser dans Réglages Système, Confidentialité et sécurité, Fichiers et dossiers."), ok: false)
        case .missing: return LocalAnswer(l.say("I can’t find your Downloads folder.", "Je ne trouve pas votre dossier Téléchargements."), ok: false)
        case .read(let files, let whole):
            guard !files.isEmpty else { return LocalAnswer(l.say("Your Downloads folder is empty.", "Votre dossier Téléchargements est vide.")) }
            let sum = files.reduce(0) { $0 + $1.size }, big = files.sorted { $0.size > $1.size }.prefix(8), old = files.filter { $0.touched.map { now.timeIntervalSince($0) > 182 * 86_400 } ?? false }.sorted { $0.size > $1.size }
            let size = (whole ? "" : l.say("at least ", "au moins ")) + l.bytes(sum)
            let text = l.say("Downloads holds \(size). The biggest is \(clean(big[0].name)), \(l.bytes(big[0].size)).", "Téléchargements contient \(size). Le plus gros est \(clean(big[0].name)), \(l.bytes(big[0].size)).")
            // Never with a file name inside: a name comes from outside and must not become something the user is told to say.
            let sub = l.say("To tidy up, say for example “move the biggest file in Downloads to the Trash”.", "Pour faire du tri, dites par exemple « mets le plus gros fichier de Téléchargements à la corbeille ».")
            func rows(_ x: some Sequence<MacFile>) -> [[String]] { x.map { [clean($0.name), l.bytes($0.size), $0.touched.map { span(max(0, now.timeIntervalSince($0)), l) } ?? ""] } }
            let head = ["", l.say("Size", "Taille"), l.say("Unchanged for", "Inchangé depuis")]
            var blocks = [title(l.say("Downloads holds \(size)", "Téléchargements contient \(size)"), sub), json(["t": "table", "title": l.say("The biggest", "Les plus gros"), "head": head, "rows": rows(big)])]
            if !old.isEmpty { let t = l.bytes(old.reduce(0) { $0 + $1.size }); blocks.append(json(["t": "table", "title": l.say("Unchanged for six months: \(old.count), \(t)", "Inchangés depuis six mois : \(old.count), \(t)"), "head": head, "rows": rows(old.prefix(8))])) }
            return LocalAnswer(text, spoken: l.say("Downloads holds \(size).", "Téléchargements contient \(size)."), title: l.say("Downloads", "Téléchargements"), blocks: blocks)
        }
    }

    // MARK: Words and blocks
    /// The few names that are ours and not an app's, in the user's language.
    static func local(_ m: MacLoad, _ l: Language) -> MacLoad {
        guard l == .fr else { return m }
        var m = m; m.apps = m.apps.map { a in
            let n = a.name == ThisMac.web ? "Safari et pages web" : a.name == ThisMac.guest ? "Machine virtuelle" : a.name.hasSuffix(ThisMac.tools) ? "Outils " + a.name.dropLast(ThisMac.tools.count) : a.name
            return n == a.name ? a : MacApp(n, cpu: a.cpu, memory: a.memory, energy: a.energy, canQuit: a.canQuit)
        }
        return m
    }
    /// The sentence that quits it, for an app the user can quit and whose name is plain.
    static func offer(_ a: MacApp?, _ l: Language) -> String? {
        guard let a, a.canQuit, a.name.count <= 30, a.name.allSatisfy({ $0.isLetter || $0.isNumber || " .-+".contains($0) }) else { return nil }
        return l.say("To close it, say “quit \(a.name)”.", "Pour la fermer, dites « quitte \(a.name) ».")
    }
    static func span(_ s: TimeInterval, _ l: Language) -> String {
        let m = max(1, Int(s / 60)), h = Int((s / 3600).rounded()), d = Int(s / 86_400)
        func n(_ v: Int, _ en: String, _ fr: String) -> String { "\(v) \(l == .en ? en : fr)\(v > 1 && fr != "mois" || v > 1 && l == .en ? "s" : "")" }
        if m < 60 { return n(m, "minute", "minute") }
        if m < 600 { return n(m / 60, "hour", "heure") + (m % 60 >= 5 ? " \(m % 60) min" : "") }
        if d < 2 { return n(h, "hour", "heure") }
        if d < 61 { return n(d, "day", "jour") }
        return d < 730 ? n(d / 30, "month", "mois") : n(d / 365, "year", "an")
    }
    /// A file name on one line, without marks that turn text around, and never too long.
    static func clean(_ s: String) -> String {
        let t = String(String.UnicodeScalarView(s.unicodeScalars.map { [.control, .format, .lineSeparator, .paragraphSeparator].contains($0.properties.generalCategory) ? " " : $0 }))
        return t.count <= 48 ? t : "\(t.prefix(32))…\(t.suffix(14))"
    }
    private static func work(_ m: MacLoad, _ l: Language) -> String? {
        let top = m.apps.filter { $0.cpu >= 0.005 }.sorted { $0.cpu > $1.cpu }.prefix(7); guard let a = top.first else { return nil }
        return bars(m.rest > a.cpu ? l.say("macOS and small programs work the most", "macOS et de petits programmes travaillent le plus") : l.say("\(a.name) works the most", "\(a.name) travaille le plus"), l.say("Share of the whole Mac, just now", "Part de tout le Mac, à l’instant"), "%", top.map { ($0.name, $0.cpu * 100) } + (m.rest >= 0.005 ? [(l.say("macOS and the rest", "macOS et le reste"), m.rest * 100)] : []), "")
    }
    private static func bars(_ t: String, _ sub: String, _ unit: String, _ v: [(String, Double)], _ note: String) -> String {
        json(["t": "chart", "kind": "hbar", "title": t, "sub": sub, "unit": unit, "x": v.map(\.0), "series": [["name": sub, "y": v.map { ($0.1 * 10).rounded() / 10 }] as [String: Any]], "note": note])
    }
    private static func title(_ t: String, _ sub: String) -> String { json(["t": "title", "text": t.hasSuffix(".") ? String(t.dropLast()) : t, "sub": sub]) }
    private static func heading(_ t: String) -> String { json(["t": "heading", "text": t]) }
    private static func list(_ v: [String], _ most: Int, _ l: Language) -> String { json(["t": "text", "text": (v.prefix(most).map { "- " + clean($0) } + (v.count > most ? ["- " + l.say("and \(v.count - most) more", "et \(v.count - most) de plus")] : [])).joined(separator: "\n")]) }
    private static func fact(_ a: String, _ b: String, _ c: String) -> [String: String] { ["label": a, "value": b, "note": c] }
    private static func json(_ o: [String: Any]) -> String { (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])).map { String(decoding: $0, as: UTF8.self) } ?? "{}" }
}

extension Language {
    fileprivate func say(_ en: String, _ fr: String) -> String { self == .en ? en : fr }
    fileprivate func percent(_ v: Double) -> String { percent(Int((v * 100).rounded())) }
    fileprivate func percent(_ v: Int) -> String { self == .en ? "\(v)%" : "\(v)\u{00A0}%" }
    /// Files the way the Finder counts them, memory the way Activity Monitor does.
    func bytes(_ v: Int64, memory: Bool = false) -> String {
        let k = memory ? 1024.0 : 1000.0, x = Double(max(0, v)), units = self == .en ? ["KB", "MB", "GB", "TB"] : ["Ko", "Mo", "Go", "To"]
        var n = x / k, i = 0; while n >= k - 0.5, i < 3 { n /= k; i += 1 }
        let one = i >= 2 && n < 9.95, t = one ? String(format: "%.1f", n) : String(Int(n.rounded()))
        return (one && t.hasSuffix(".0") ? String(t.dropLast(2)) : self == .en ? t : t.replacingOccurrences(of: ".", with: ",")) + "\u{00A0}" + units[i]
    }
}
