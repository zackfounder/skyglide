import Foundation
import GlideKit

/// What the user says about their knowledge. Like the memory's words: anything uncertain is no command at all.
enum KnowledgeCommand: Equatable {
    /// `path`: said or typed in full. Nil: the user picks it.
    case add(path: String?), open, which, sources, remove(String)

    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let polite = "^(?:(?:please|hey|ok|okay|so|and|can you|could you|will you|alors|et|bon|stp|peux tu|tu peux|pouvez vous),? )*"
    private static let knownEN = "(?:what you know|the things you know|your knowledge|my knowledge|the knowledge|knowledge|your second brain|my second brain)", knownFR = "(?:ce que tu sais|ce que vous savez|tes connaissances|mes connaissances|vos connaissances|la connaissance|connaissances|mon second cerveau|mon deuxieme cerveau)"
    private static let kindEN = "(?:folders?|files?|notes?|vault|documents?|pdf|export|claude export|chats?|claude chats?|memory|claude memory|second brain|obsidian(?: vault| notes| folder)?|notion(?: export| notes)?|personal information|information|info)", kindFR = "(?:dossiers?|fichiers?|notes?|coffre|documents?|pdf|export|export (?:de )?claude|conversations?|conversations claude|memoire|second cerveau|deuxieme cerveau|coffre obsidian|notes obsidian|export notion|informations?|informations personnelles|infos?)"
    private static let addEN = rx(polite + "(?:add|upload|import|put|save|connect|link) (?:(?:this|that|a|an|my|these|the|some|another) (?:new )?" + kindEN + "|this|something|.{1,200}?) (?:to|into|in|with) " + knownEN + "$"), addFR = rx(polite + "(?:ajoute[rz]?|importe[rz]?|mets|mettre|connecte[rz]?|relie[rz]?) (?:(?:ce|cette|ces|un|une|mon|ma|mes|le|la|les|l'|cet|des) ?(?:nouveau |nouvelle )?" + kindFR + "|ca|ceci|quelque chose|.{1,200}?) (?:a|dans|avec) " + knownFR + "$")
    private static let learnEN = rx(polite + "(?:learn|read and remember|know) (?:from )?(?:this|these|my) " + kindEN + "$"), learnFR = rx(polite + "(?:apprends|apprenez|retiens) (?:ce|cette|ces|mon|ma|mes|cet) " + kindFR + "$")
    private static let opening = rx(polite + "(?:(?:open|show|see)(?: me)? (?:the |your |my )?(?:knowledge(?: page| settings)?|second brain)|(?:ouvre|montre|affiche)(?:z)?(?: moi)? (?:la page |les |tes |mes |la )?(?:connaissances?|second cerveau))$")
    private static let whichEN = rx(polite + "(?:(?:in )?which (?:of my )?(?:notes?|files?|documents?|chats?) (?:says?|said|is|was|did you (?:use|read)|does)(?: (?:that|this|it|that in|say that|say this|it from|that from))?|where (?:did|do) you (?:get|read|see|find|have) (?:that|this|it)(?: from)?|where (?:is|was) that (?:written|from)|where does that come from|what(?:'s| is) (?:your|the) source(?: for that)?|says who|open that note)$")
    private static let whichFR = rx(polite + "(?:(?:dans )?quelle? (?:note|fichier|document|conversation) (?:dit|disait|as tu (?:lu|utilise)|c'est|parle de)(?: (?:ca|cela|ceci))?|quelle? (?:note|fichier|document) (?:dit|a dit) (?:ca|cela)|d'ou (?:vient|tiens tu|sors tu|tu tiens|tu sors)(?: (?:ca|cela|cette info(?:rmation)?))?|ou (?:as tu|tu as) (?:lu|vu|trouve) (?:ca|cela)|(?:c'est )?ou (?:est ce )?(?:que )?c'est ecrit|quelle est (?:ta|la|votre) source|c'est ecrit ou)$")
    private static let listing = rx(polite + "(?:what(?:'s| is) in (?:your|my) knowledge|which (?:folders|sources|files|notes) (?:do you know|can you (?:see|read|use))|what (?:folders|sources|files|notes) do you (?:know|have|use)|(?:quels?|quelles?) (?:dossiers|sources|fichiers|notes) (?:connais tu|tu connais|as tu|utilises tu)|qu'y a t il dans (?:tes|mes) connaissances)$")
    private static let removeEN = rx(polite + "(?:remove|delete|take|forget|disconnect|unlink) (?:the |my )?(?:folder |file |source |export |notes? )?(.{1,120}?)(?: folder| file| source| export)? (?:from|out of) " + knownEN + "$"), removeFR = rx(polite + "(?:retire[rz]?|enleve[rz]?|supprime[rz]?|oublie[rz]?|deconnecte[rz]?) (?:le |la |les |l'|mon |ma |mes )?(?:dossier |fichier |source |export |notes? )?(.{1,120}?) (?:de|des) " + knownFR + "$")
    private static let starts: Set<String> = Set("please hey ok okay so and can could will alors et bon stp peux tu pouvez add upload import put save connect link learn read know ajoute ajouter ajoutez importe importer importez mets mettre connecte connecter connectez relie relier reliez apprends apprenez retiens open show see ouvre ouvrez montre montrez affiche affichez in which where what what's says dans quel quelle quels quelles d'ou ou c'est qu'y remove delete take forget disconnect unlink retire retirer retirez enleve enlever enlevez supprime supprimer supprimez oublie oublier oubliez deconnecte".split(separator: " ").map(String.init))

    static func parse(_ text: String) -> KnowledgeCommand? {
        guard text.count < 600, let w = text.prefix(40).split(whereSeparator: { $0.isWhitespace || $0 == "-" || $0 == "," }).first, starts.contains(MemoryCommand.fold(MemoryCommand.tidy(String(w)))) else { return nil }
        var said = MemoryCommand.tidy(text); while said.hasSuffix("?") || said.hasSuffix(" ") { said.removeLast() }
        let f = MemoryCommand.fold(said).replacingOccurrences(of: "\"", with: ""); func has(_ r: NSRegularExpression) -> Bool { KnowledgeWords.has(r, f) }
        // Two things at once are for the agent.
        if has(rx("\\b(?:and then|then|puis|et ensuite)\\b")) { return nil }
        if has(whichEN) || has(whichFR) { return .which }
        if has(listing) { return .sources }
        if has(opening) { return .open }
        for r in [removeEN, removeFR] { if let m = r.firstMatch(in: f, range: NSRange(f.startIndex..., in: f)), let x = Range(m.range(at: 1), in: f) { let n = String(f[x]).trimmingCharacters(in: .whitespaces); return ["that", "this", "ca", "cela", "it", "everything", "tout"].contains(n) ? .open : .remove(n) } }
        if has(addEN) || has(addFR) || has(learnEN) || has(learnFR) { return .add(path: path(in: text)) }
        return nil
    }
    /// A place typed in full, such as ~/Documents/Notes.
    private static func path(in s: String) -> String? {
        guard let r = s.range(of: "(?:(?<=[\"'\u{201C}\u{AB}])\\s?(?:~|/)[^\"\u{201D}\u{BB}]+|(?<=\\s)(?:~/|/)(?:\\\\ |[^\\s\"])+)", options: .regularExpression) else { return nil }
        return s[r].trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\\ ", with: " ")
    }
}

/// Knowledge by voice or by typing, answered on this Mac. It stands in front of the memory, which goes on answering everything of its own.
public final class KnowledgeSkill: LocalSkill, @unchecked Sendable {
    private let memory: MemorySkill, facts: MemoryStore, knowledge: Knowledge, isPrivate: @Sendable () -> Bool, isBusy: @Sendable () -> Bool, ask: @Sendable (ApprovalCard) async -> Bool
    /// Opens the Knowledge page. True: with the window that picks a folder or a file.
    public var openPage: @Sendable (_ picking: Bool) -> Void = { _ in }
    /// Open model sessions may still hold what was forgotten.
    public var onForgotten: @Sendable () -> Void = {}
    public init(memory: MemorySkill, facts: MemoryStore, knowledge: Knowledge, isPrivate: @escaping @Sendable () -> Bool, isBusy: @escaping @Sendable () -> Bool, ask: @escaping @Sendable (ApprovalCard) async -> Bool) {
        self.memory = memory; self.facts = facts; self.knowledge = knowledge; self.isPrivate = isPrivate; self.isBusy = isBusy; self.ask = ask
    }

    public func answer(_ r: Request) async -> LocalAnswer? {
        // Only the user's own words: never a page, a note, a chat client, a routine or the model.
        switch r.origin { case .voice, .typed: break; case .routine, .chat: return nil }
        func say(_ en: String, _ fr: String) -> String { r.language == .en ? en : fr }
        let hidden = LocalAnswer(say("Private mode is on, so I am not using or adding any knowledge.", "Le mode privé est activé, donc je n'utilise et n'ajoute aucune connaissance."), ok: false), left = LocalAnswer(say("Left as it was.", "Rien n'a changé."))
        if let c = KnowledgeCommand.parse(r.text) {
            switch c {
            case .open: openPage(false); return LocalAnswer(say("Here is what I know.", "Voici ce que je sais."))
            case .add(let path):
                if isPrivate() { return hidden }
                guard let path else { openPage(true); return LocalAnswer(say("Choose the folder or the file. I only add what you pick.", "Choisissez le dossier ou le fichier. Je n'ajoute que ce que vous choisissez.")) }
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                switch knowledge.check(url) {
                case .failure(let e): return LocalAnswer(Self.why(e, r.language), ok: false)
                case .success(let real):
                    guard await ask(ApprovalCard(title: say("Add this to what I know?", "Ajouter ceci à ce que je sais\u{202F}?"), rows: [.init(say("Place", "Emplacement"), real.path)], warning: say("Passages that fit your requests are sent to Claude.", "Les passages utiles à vos demandes sont envoyés à Claude."), confirm: say("Add", "Ajouter"), refuse: say("No", "Non"))) else { return left }
                    switch knowledge.add(real) {
                    case .failure(let e): return LocalAnswer(Self.why(e, r.language), ok: false)
                    case .success(let s): return LocalAnswer(say("I am reading \(s.name) now. You can go on.", "Je lis \(s.name). Vous pouvez continuer."))
                    }
                }
            case .which:
                if isPrivate() { return hidden }
                let hits = knowledge.lastUsed(); guard let h = hits.first else { return nil }            // it is about something else
                let from = knowledge.name(of: h), more = hits.dropFirst().map(\.title).filter { $0 != h.title }
                var t = say("I looked at \u{201C}\(h.title)\u{201D}", "J'ai regardé «\u{202F}\(h.title)\u{202F}»"); if !from.isEmpty, from != h.title { t += say(", in \(from)", ", dans \(from)") }
                if let m = more.first { t += say(", and also at \u{201C}\(m)\u{201D}", ", et aussi «\u{202F}\(m)\u{202F}»") }
                return LocalAnswer(t + ".")
            case .sources:
                if isPrivate() { return hidden }
                return LocalAnswer(knowledge.isEmpty ? say("Nothing yet. Say \u{201C}add a folder to what you know\u{201D}.", "Rien pour l'instant. Dites «\u{202F}ajoute un dossier à ce que tu sais\u{202F}».") : counts(r.language))
            case .remove(let what):
                let want = KnowledgeWords.fold(what), all = knowledge.sources, hits = all.filter { KnowledgeWords.fold($0.name) == want }, near = hits.isEmpty ? all.filter { KnowledgeWords.fold($0.name).contains(want) || want.contains(KnowledgeWords.fold($0.name)) } : hits
                guard near.count == 1, let s = near.first else { openPage(false); return LocalAnswer(say("I am not sure which one. You can remove it on this page.", "Je ne sais pas lequel. Vous pouvez le retirer sur cette page.")) }
                guard await ask(ApprovalCard(title: say("Remove this from what I know?", "Retirer ceci de ce que je sais\u{202F}?"), rows: [.init(say("Source", "Source"), s.name), .init("Notes", "\(s.notes)")], warning: say("Your own files stay as they are.", "Vos fichiers restent intacts."), confirm: say("Remove", "Retirer"), refuse: say("Keep it", "Garder"))) else { return left }
                knowledge.remove(s.id); onForgotten(); return LocalAnswer(say("I no longer know \(s.name). Your files are untouched.", "Je ne connais plus \(s.name). Vos fichiers sont intacts."))
            }
        }
        guard let c = MemoryCommand.parse(r.text), !knowledge.isEmpty else { return await memory.answer(r) }
        switch c {
        case .list:
            if isPrivate() { return await memory.answer(r) }
            let me = knowledge.about.items, told = facts.facts.reversed()
            var text = me.map { "- \(Self.name($0.kind, r.language)): \($0.text)" }
            if !told.isEmpty { text += [say("You also told me:", "Vous m'avez aussi dit\u{202F}:")] + told.map { "- " + $0.text } }
            if !knowledge.sources.isEmpty { text += [counts(r.language)] }
            let n = me.count + told.count, title = say("What I know about you", "Ce que je sais de vous"), sub = say("All of it is on this Mac. You can change it in Settings, Knowledge.", "Tout est sur ce Mac. Vous pouvez le modifier dans Réglages, Connaissances.")
            if n == 0 { return LocalAnswer(counts(r.language)) }
            let first = say("I know \(n == 1 ? "1 thing" : "\(n) things") about you", "Je sais \(n == 1 ? "1 chose" : "\(n) choses") sur vous")
            return LocalAnswer(knowledge.sources.isEmpty ? first + "." : first + say(", and I can look in your notes.", ", et je peux regarder dans vos notes."), title: title, blocks: [Self.block(["t": "title", "text": title, "sub": sub]), Self.block(["t": "text", "text": text.map { $0.replacingOccurrences(of: "**", with: "") }.joined(separator: "\n")])].compactMap { $0 })
        case .forgetEverything:
            var rows: [ApprovalCard.Row] = []; let told = facts.facts.count, me = knowledge.about.items.count, s = knowledge.sources
            if told > 0 { rows.append(.init(say("What you told me", "Ce que vous m'avez dit"), "\(told)")) }
            if me > 0 { rows.append(.init(say("About you", "Sur vous"), "\(me)")) }
            if !s.isEmpty { rows.append(.init(say("Added sources", "Sources ajoutées"), s.prefix(3).map(\.name).joined(separator: ", ") + (s.count > 3 ? " +\(s.count - 3)" : ""))) }
            guard await ask(ApprovalCard(title: say("Forget everything?", "Tout oublier\u{202F}?"), rows: rows, warning: say("This cannot be undone. Your own files stay as they are.", "C'est définitif. Vos fichiers restent intacts."), confirm: say("Forget everything", "Tout oublier"), refuse: say("Keep it", "Garder"))) else { return left }
            knowledge.removeEverything(); let ok = (try? facts.removeAll()) != nil; onForgotten()
            return ok ? LocalAnswer(say("Done. I have forgotten everything about you. Your files are untouched.", "C'est fait. J'ai tout oublié sur vous. Vos fichiers sont intacts.")) : LocalAnswer(say("I could not change my memory just now. Please try again.", "Je n'ai pas pu modifier ma mémoire. Réessayez."), ok: false)
        case .forgetLast:
            if let a = await memory.answer(r) { return a }
            guard !isBusy(), !isPrivate(), let h = knowledge.lastUsed().first else { return nil }
            guard await ask(ApprovalCard(title: say("Leave this note out from now on?", "Ne plus utiliser cette note\u{202F}?"), rows: [.init("Note", h.title), .init(say("Source", "Source"), knowledge.name(of: h))], warning: say("The note itself stays as it is.", "La note elle-même reste intacte."), confirm: say("Leave out", "Ne plus utiliser"), refuse: say("Keep it", "Garder"))) else { return left }
            knowledge.leaveOut(h); onForgotten(); return LocalAnswer(say("I will not use \u{201C}\(h.title)\u{201D} any more.", "Je n'utiliserai plus «\u{202F}\(h.title)\u{202F}»."))
        case .forget(let what, let sure):
            guard facts.matching(what).isEmpty, sure || !isBusy() else { return await memory.answer(r) }
            let hits = knowledge.about.meant(by: what); guard let i = hits.first, hits.count == 1 else { return await memory.answer(r) }
            if r.handsFree { guard await ask(ApprovalCard(title: say("Forget this?", "Oublier ceci\u{202F}?"), rows: [.init(Self.name(i.kind, r.language), i.text)], warning: nil, confirm: say("Forget", "Oublier"), refuse: say("No", "Non"))) else { return left } }
            guard case .success = knowledge.about.remove(i.id) else { return LocalAnswer(say("I could not change that just now. Please try again.", "Je n'ai pas pu le modifier. Réessayez."), ok: false) }
            onForgotten(); return LocalAnswer(say("Forgotten: ", "Oublié\u{202F}: ") + i.text + ".", spoken: say("Forgotten.", "C'est oublié."))
        case .recall:
            if let a = await memory.answer(r) { return a }
            guard !isPrivate() else { return nil }
            let kinds = AboutMe.asked(r.text), hits = knowledge.about.items.filter { kinds.contains($0.kind) && $0.kind.isSingle }
            guard kinds.count == 1, hits.count == 1, let i = hits.first else { return nil }
            return LocalAnswer(say("You wrote: ", "Vous avez écrit\u{202F}: ") + i.text + ".")
        case .remember: return await memory.answer(r)
        }
    }

    private func counts(_ l: Language) -> String {
        let s = knowledge.sources, n = s.reduce(0) { $0 + $1.notes }, names = s.prefix(3).map(\.name).joined(separator: ", ") + (s.count > 3 ? "\u{2026}" : "")
        if s.isEmpty { return l == .en ? "I know what you wrote about yourself. No notes were added." : "Je sais ce que vous avez écrit sur vous. Aucune note n'a été ajoutée." }
        return l == .en ? "I can look in \(n == 1 ? "1 note" : "\(n) notes") from \(names)." : "Je peux regarder dans \(n == 1 ? "1 note" : "\(n) notes") de \(names)."
    }
    static func name(_ k: AboutKind, _ l: Language) -> String { let p = AboutMe.labels[k]!; return l == .en ? p.0 : p.1 }
    private static func block(_ o: [String: String]) -> String? { (try? JSONSerialization.data(withJSONObject: o, options: .sortedKeys)).map { String(decoding: $0, as: UTF8.self) } }

    /// Why something cannot be added, and what to do instead.
    public static func why(_ e: KnowledgeRefusal, _ l: Language) -> String {
        let t: (String, String) = switch e {
        case .privateMode: ("Private mode is on, so nothing is added.", "Le mode privé est activé, donc rien n\u{2019}est ajouté.")
        case .home: ("That is too much at once. Pick the one folder with your notes.", "C\u{2019}est trop d\u{2019}un coup. Choisissez le dossier qui contient vos notes.")
        case .system: ("Folders of the system and of other apps are never read. Pick a folder of your own.", "Les dossiers du système et des autres apps ne sont jamais lus. Choisissez un dossier à vous.")
        case .hidden: ("Hidden folders are never read. Pick a folder you can see in the Finder.", "Les dossiers cachés ne sont jamais lus. Choisissez un dossier visible dans le Finder.")
        case .mail: ("Mail and messages are never read in. Pick a folder with notes.", "Les mails et les messages ne sont jamais lus. Choisissez un dossier de notes.")
        case .browser: ("This is where a browser keeps its passwords, so it is never read.", "C\u{2019}est là qu\u{2019}un navigateur garde ses mots de passe, donc ce n\u{2019}est jamais lu.")
        case .secrets: ("This looks like keys or passwords, so it is not added. Sensitive mode is the place for those.", "Cela ressemble à des clés ou des mots de passe, donc ce n\u{2019}est pas ajouté. Le mode sensible est fait pour cela.")
        case .missing: ("I could not find that. Pick it in the window instead.", "Je ne l\u{2019}ai pas trouvé. Choisissez-le plutôt dans la fenêtre.")
        case .already: ("You already added this one. It is read again when it changes.", "Vous l\u{2019}avez déjà ajouté. Il est relu quand il change.")
        case .inside: ("This is inside a folder you already added.", "Ceci est dans un dossier déjà ajouté.")
        case .kind: ("I can\u{2019}t read this kind of file. Markdown, text, PDF, Word, web pages and CSV work.", "Je ne peux pas lire ce type de fichier. Markdown, texte, PDF, Word, pages web et CSV fonctionnent.")
        case .empty: ("There is nothing to read in it.", "Il n\u{2019}y a rien à lire dedans.")
        case .manifest: ("This is only the list of downloads. Open manifest.json, download the files it names, then add those.", "Ce n\u{2019}est que la liste des téléchargements. Ouvrez manifest.json, téléchargez les fichiers indiqués, puis ajoutez-les.")
        case .tooBig: ("This is too long to paste. Save it as a file and add the file.", "C\u{2019}est trop long à coller. Enregistrez-le dans un fichier et ajoutez le fichier.")
        case .disk: ("I could not save that on this Mac. Check that there is room, then try again.", "Je n\u{2019}ai pas pu l\u{2019}enregistrer sur ce Mac. Vérifiez qu\u{2019}il reste de la place, puis réessayez.")
        }
        return l == .en ? t.0 : t.1
    }
}
