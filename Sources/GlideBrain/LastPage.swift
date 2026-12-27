import Foundation
import GlideKit

/// "Show me that table again", "the flights table", "la page sur les moteurs d'hier": a page Skyglide made comes back as it was. No model, no browser, no new work.
public final class LastPageSkill: LocalSkill, @unchecked Sendable {
    private weak var pages: PageShowing?
    private let shelf: PageShelf?, ask: @Sendable (ApprovalCard) async -> Bool
    /// Called after all pages were forgotten.
    public var onForgotten: @Sendable () -> Void = {}
    var clock: @Sendable () -> Date = { Date() }
    public init(_ p: PageShowing, shelf: PageShelf? = nil, ask: @escaping @Sendable (ApprovalCard) async -> Bool = { _ in false }) { pages = p; self.shelf = shelf; self.ask = ask }

    private static let forget = try! NSRegularExpression(pattern: "^(?:please )?(?:forget|delete|erase|clear|oublie|oubliez|supprime|supprimez|efface|effacez) (?:all |toutes )?(?:of )?(?:the |my |your |les |mes |tes |vos )?(?:saved |old |last |kept )?pages(?: you (?:made|kept|saved)| enregistrees| gardees| que tu as (?:faites|gardees))?(?: please| s il te plait)?$")
    public func answer(_ r: Request) async -> LocalAnswer? {
        if case .chat = r.origin { return nil }
        if let s = shelf, r.text.utf8.count < 90, r.text.range(of: "pages", options: .caseInsensitive) != nil {
            let t = PageFind.fold(r.text).joined(separator: " "); if Self.forget.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil { return await forgetAll(s, r.language) }
        }
        let again = PageAgain.read(r.text)
        if let ask = again {
            let fr = ask.french
            // A page about something else was not meant: that is a new request, and it goes on. An older page may be the one.
            var fits = true; if !ask.subject.isEmpty, let t = await pages?.lastTitleOnly() { fits = PageAgain.fits(ask.subject, t) }
            if fits, let t = await pages?.again() {
                let name = t.trimmingCharacters(in: .whitespacesAndNewlines)
                return LocalAnswer(fr ? "Voici la dernière page" + (name.isEmpty ? "" : "\u{00A0}: \(name)") : "Here is the last page" + (name.isEmpty ? "" : ": \(name)"), spoken: fr ? "La voici." : "Here it is.")
            }
        }
        if let s = shelf, let t = await found(r.text, again, s), let p = await s.page(t.id) {
            let fr = again?.french ?? (r.language == .fr)
            guard await pages?.bring(p) == true else { return LocalAnswer(fr ? "J’écris une autre page. Redemandez-la quand elle est finie." : "I am writing another page. Ask again when it is done.", ok: false) }
            let day = PageTime.said(t.at, fr ? .fr : .en, now: clock())
            return LocalAnswer(fr ? "Voici\u{00A0}: \(t.text) (\(day))" : "Here it is: \(t.text) (\(day))", spoken: fr ? "La voici." : "Here it is.")
        }
        // Without a page, "that table" may well be one on the screen. Only what the user calls Skyglide's own is answered here.
        guard let ask = again, ask.isOurs, ask.subject.isEmpty || shelf == nil else { return nil }
        if !ask.subject.isEmpty, await pages?.lastTitleOnly() != nil { return nil }
        return LocalAnswer(ask.french ? "Je n’ai plus cette page. Redemandez-la et je la refais." : "I no longer have that page. Ask for it again and I will make it anew.", ok: false)
    }
    private func found(_ text: String, _ again: PageAgain.Ask?, _ s: PageShelf) async -> PageShelf.Title? {
        let ask = PageFind.read(text, now: clock()); guard ask != nil || again != nil else { return nil }
        await s.settled(); let all = s.titles
        if let a = ask { return PageFind.find(a, in: all) }
        // "Show me that table again", after a restart.
        return again?.subject.isEmpty == true ? all.first : nil
    }
    public func forgetAll(_ s: PageShelf, _ l: Language) async -> LocalAnswer {
        let n = s.titles.count, en = l == .en
        guard n > 0 else { return LocalAnswer(en ? "I am not keeping any pages." : "Je ne garde aucune page.") }
        guard await ask(ApprovalCard(title: en ? "Forget all pages?" : "Oublier toutes les pages\u{202F}?", rows: [.init("Pages", "\(n)")], warning: en ? "This cannot be undone." : "C’est définitif.", confirm: en ? "Forget all" : "Tout oublier", refuse: en ? "Keep them" : "Garder")) else { return LocalAnswer(en ? "Left as it was." : "Rien n’a changé.") }
        s.forgetAll(); onForgotten(); return LocalAnswer(en ? "Done. All pages are forgotten." : "C’est fait. Toutes les pages sont oubliées.")
    }
}

/// The whole sentence must fit. A tab, a file, a site or a change to the page is another request.
enum PageAgain {
    struct Ask: Equatable { let french: Bool, isOurs: Bool; var subject: [String] = [] }

    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: "^" + p + "$") }
    /// Words of things that are not our page, and of work to be done on it.
    private static let foreign = Set("tab tabs window windows file files document documents doc folder app browser chrome safari firefox arc website site web link url email mail excel word sheet sheets spreadsheet numbers keynote notion google note notes wikipedia pdf photo image video code terminal contents and but without instead sort add remove change onglet onglets fenetre fichier fichiers dossier navigateur lien tableur feuille courriel message navigation mais sans trie ajoute enleve change plutot matieres bord".split(separator: " ").map(String.init))

    private static let start = "(?:(?:please|hey|ok|okay|so|now|can you|could you|would you|will you|i want you to|i d like you to|i want to|i d like to|skyglide|glide) )*"
    private static let noun = "(?:table|page|comparison|chart|graph|infographic|diagram|overview)"
    private static let mine = "(?: (?:that |which )?(?:you|u) (?:just |ve |have )?(?:did|made|drew|built|wrote|created|showed|gave|prepared|done)(?: (?:for )?me)?)"
    private static let about = "(?: (?:with|about|of|on|for)(?: [a-z0-9]+){1,8}?)"
    private static let the = "(?:the|that|this|your|my|our)"
    private static let backEN = "(?:re ?open|bring back|get back|put back|re ?show|show(?: me)?|open|see|display|pull up|bring up|give me|bring(?: me)?|get)"
    private static let tail = "(?: (?:again|back(?: up)?|please|now|once more|from before|from earlier|earlier|just now|to me))"
    private static let en = rx("\(start)(\(backEN)) (?:up )?(?:the (?:last|latest) (?:one|page) )?(\(the)(?: (?:last|latest|same))?(?: [a-z]+){0,2} \(noun))(\(mine)?)(\(about)?)(\(tail)*)")
    /// Said in full, "reopen the last one, the table you made": the first half alone could mean a tab.
    private static let lastOne = "the (?:last|latest) (?:one|page) the "

    private static let debut = "(?:(?:s il te plait|s il vous plait|stp|svp|ok|alors|maintenant|tu peux|peux tu|pouvez vous|vous pouvez|est ce que tu peux|je veux|je voudrais|j aimerais|skyglide|glide) )*"
    private static let nom = "(?:tableau|page|comparatif|comparaison|graphique|infographie|schema|diagramme)"
    private static let fait = "(?: que (?:tu|vous) (?:viens de |venez de )?(?:(?:m |me )?(?:as|avez|avais|aviez) )?(?:fait|faite|cree|creee|montre|montree|dessine|dessinee|prepare|preparee|donne|donnee|faire|montrer)(?: pour moi)?)"
    private static let sur = "(?: (?:avec|sur|de|des|du|d|pour)(?: [a-z0-9]+){1,8}?)"
    private static let backFR = "(?:(?:remets|remettez|remettre|rouvre|rouvrez|rouvrir|reouvre|reouvrir|remontre|remontrez|remontrer|reaffiche|reaffichez|reafficher|refais voir|fais revoir|fais moi revoir|revoir|montre|montrez|montrer|affiche|affichez|ouvre|ouvrez|ramene|rends)(?: moi)?(?: (?:encore|a nouveau|de nouveau))?)"
    private static let fin = "(?: (?:encore(?: une fois)?|a nouveau|de nouveau|stp|svp|s il te plait|s il vous plait|maintenant|de tout a l heure|d avant|de tantot))"
    private static let fr = rx("\(debut)(\(backFR)) (?:la derniere(?: page)? )?((?:le|la|l|ce|cet|cette|ton|ta|votre|mon|ma)(?: (?:dernier|derniere|meme))?(?: [a-z]+)? ?\(nom)(?: (?:comparatif|comparative|illustree|illustre))?)(\(fait)?)(\(sur)?)(\(fin)*)")

    /// Words that do not say what a page is about.
    private static let plain = Set("the a an all any some every of on for with about to from in at and or my your our me us this that these those it its is are last latest same new big small little nice whole full long short pretty comparative comparison illustrated table page chart graph infographic diagram overview price prices data figures info information details options results le la les l un une des de du d sur avec pour par dans et ou mon ma mes ton ta tes votre vos notre ce cet cette ces tous toutes tout toute dernier derniere meme grand grande petit petite beau belle joli jolie comparatif comparative comparaison illustre illustree tableau graphique infographie schema diagramme prix donnees chiffres infos informations resultats".split(separator: " ").map(String.init))
    private static func subject(_ s: String) -> [String] { s.split(separator: " ").map(String.init).filter { !plain.contains($0) } }
    /// Most of what was named is in the title. One word in common is not enough: "oil market" is not "housing market".
    static func fits(_ subject: [String], _ title: String) -> Bool {
        let t = fold(title); guard !t.isEmpty else { return true }
        func same(_ a: String, _ b: String) -> Bool { a == b || min(a.count, b.count) >= 4 && abs(a.count - b.count) <= 2 && a.prefix(max(4, min(a.count, b.count) - 1)) == b.prefix(max(4, min(a.count, b.count) - 1)) }
        // The page may have been made in the other language: "le comparatif des vols" is "Flights from Lyon to Porto".
        func either(_ w: String) -> [String] { [w] + pairs.filter { p in p.contains { $0 == w || $0 + "s" == w } }.flatMap { $0 } }
        return subject.filter { w in either(w).contains { x in t.contains { same(x, $0) || x + "s" == $0 } } }.count * 2 > subject.count
    }
    /// What people have compared, in English and French. The same word in both needs no entry.
    private static let pairs = WordPairs.all
    private static func fold(_ s: String) -> [String] { s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX")).split { !$0.isLetter && !$0.isNumber }.map(String.init) }

    static func read(_ text: String) -> Ask? {
        guard text.count < 160 else { return nil }
        let words = fold(text), t = words.joined(separator: " ")
        guard Set(words).isDisjoint(with: foreign) else { return nil }
        func parts(_ r: NSRegularExpression) -> [String]? {
            r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)).map { m in (1..<m.numberOfRanges).map { Range(m.range(at: $0), in: t).map { String(t[$0]) } ?? "" } }
        }
        func has(_ s: String, _ all: [String]) -> Bool { all.contains { (" " + s + " ").contains(" " + $0 + " ") } }
        if let p = parts(en) {
            let made = !p[2].isEmpty, topic = subject(p[1] + " " + p[3]), last = has(p[1], ["last", "latest"]), page = p[1].hasSuffix(" page")
            let verb = has(p[0], ["reopen", "re open", "bring back", "get back", "put back", "reshow", "re show"]), back = verb || has(p[4], ["again", "back", "once more", "from before", "from earlier"])
            // "Your chart" is the page. "Your chart of oil prices" and "your overview" are asked for anew, unless it is to come back.
            let ours = made || has(p[1], ["your"]) && (back || topic.isEmpty && p[3].isEmpty && !p[1].hasSuffix("overview"))
            // "Show me the table with the prices" is a search on the screen. "Reopen the last page" is the browser's.
            guard ours || (page ? last && !verb && has(p[0], ["show", "show me"]) : back || last && has(p[0], ["show", "show me"])) else { return nil }
            // What it is about may be said when the page is surely meant, or with everything: "with all the flights".
            guard p[3].isEmpty && topic.isEmpty || ours || back else { return nil }
            // "The last one" says which page it is, whatever its title.
            return Ask(french: false, isOurs: ours || last, subject: t.range(of: lastOne, options: .regularExpression) == nil ? topic : [])
        }
        if let p = parts(fr) {
            let made = !p[2].isEmpty, topic = subject(p[1] + " " + p[3]), last = has(p[1], ["dernier", "derniere"]), page = p[1].hasSuffix(" page")
            let verb = !has(p[0], ["montre", "montrez", "montrer", "affiche", "affichez", "ouvre", "ouvrez"]), back = verb || has(p[0] + " " + p[4], ["encore", "a nouveau", "de nouveau", "de tout a l heure", "d avant", "de tantot"])
            let ours = made || has(p[1], ["ton", "ta", "votre"]) && (back || topic.isEmpty && p[3].isEmpty)
            guard ours || (page ? last && !has(p[0], ["rouvre", "rouvrez", "rouvrir", "reouvre", "reouvrir", "ouvre", "ouvrez"]) : back || last) else { return nil }
            guard p[3].isEmpty && topic.isEmpty || ours || back else { return nil }
            return Ask(french: true, isOurs: ours || last, subject: t.range(of: "la derniere (?:page )?(?:le|la|l|ton|ta|votre) ", options: .regularExpression) == nil ? topic : [])
        }
        return nil
    }
}
