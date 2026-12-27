import Foundation
import GlideKit

/// Sensitive mode by voice or by typing: on, off, what is saved, and the window to save or delete one. A value is never taken from what was said or typed here.
public final class SensitiveSkill: LocalSkill, @unchecked Sendable {
    public enum Wish: Equatable { case on, off, list, add(name: String, tooMuch: Bool), manage }
    private let keeper: SecretKeeper, open: @Sendable (_ name: String?) -> Void
    /// `open`: shows Skyglide's own window. With a name it starts on the form, without one on the list.
    public init(_ keeper: SecretKeeper, open: @escaping @Sendable (String?) -> Void) { self.keeper = keeper; self.open = open }

    private static func regex(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let mode = "(?:the |le |la )?(?:sensitive mode|mode sensible)"
    private static let polite = "(?:please |hey |ok |skyglide |can you |could you |peux tu |pouvez vous |s il te plait |s il vous plait )*", end = "(?: please| now| maintenant| s il te plait| s il vous plait| for me| pour moi)?"
    private static let on = regex("^\(polite)(?:(?:turn|switch) on \(mode)|(?:turn|switch) \(mode) on|(?:start|enable|activate|enter|unlock) \(mode)|(?:active|activer|activez|allume|demarre|lance|passe en|passez en) \(mode)|\(mode)(?: on)?)\(end)$")
    private static let off = regex("^\(polite)(?:(?:turn|switch) off \(mode)|(?:turn|switch) \(mode) off|(?:stop|end|disable|deactivate|exit|leave|quit|lock) \(mode)|(?:desactive|desactiver|desactivez|coupe|arrete|quitte|termine) \(mode)|\(mode) off)\(end)$")
    /// "Open passwords" is the app of that name, and a vault is also a folder of notes in Obsidian. So both need a word that says whose they are.
    private static let list = regex("^\(polite)(?:(?:which|what) (?:passwords|keys|passwords and keys)(?: and keys)? (?:do you have|have you saved|are saved|did you save)|(?:show|list|open)(?: me)? (?:(?:my saved |my |saved )(?:passwords|keys|passwords and keys)|(?:the |my )?(?:skyglide|password) vault)|(?:quels|quelles) (?:mots de passe|cles) (?:as tu|avez vous|sont enregistres|sont enregistrees)(?: enregistres| enregistrees)?|(?:montre|affiche|liste|ouvre)(?: moi)? (?:mes (?:mots de passe|cles)(?: enregistres| enregistrees)?|(?:le |mon )?coffre (?:de |des )?(?:skyglide|mots de passe)))\(end)$")
    private static let manage = regex("^\(polite)(?:delete|remove|forget|supprime|supprimer|efface|oublie) (?:(?:all )?(?:my |the |saved |every |tous mes |mon |mes |le |les )*((?:[a-z0-9]+ ){0,4}?)(?:passwords?(?: and keys)?|(?:skyglide|password) vault|mots? de passe(?: [a-z0-9]+| et cles)?|coffre (?:de |des )?(?:skyglide|mots de passe))|(?:.{1,60} )?(?:key|keys|token|tokens|passwords?|cles?|jetons?|mots? de passe)(?: .{1,40})? (?:from|in|de|du|dans) (?:the vault|my vault|le coffre|mon coffre|coffre)|.{1,60} (?:from|in|de|dans) skyglide)\(end)$")
    /// What stands before the noun, the noun, what it is for, and the rest.
    private static let save = regex("^\(polite)(?:save|store|remember|keep|add|enregistre|enregistrer|garde|sauvegarde|stocke|retiens|ajoute) ((?:a |an |my |the |new |un |une |mon |ma |le |la |nouveau |nouvelle )*)((?:[a-z0-9]+ ){0,4}?)(password|api key|secret key|access key|key|access token|api token|token|mot de passe|cle api|cle|jeton)\\b((?: (?:for|of|pour|de|du) [a-z0-9]+(?: (?!(?:is|est|c|in|into|to|on|as|at|from|dans|sur|au|comme|depuis|please|s|now|maintenant)\\b)[a-z0-9]+)?)?)(.*)$")
    /// Without another word these are also keys on a keyboard, in music or in a table, and tokens of thanks.
    private static let bare: Set<String> = ["key", "token", "cle", "jeton"]
    /// Before the noun: words of a sentence, which no name has.
    private static let glue: Set<String> = ["it", "to", "with", "without", "the", "my", "a", "an", "of", "for", "from", "in", "on", "at", "by", "under", "about", "where", "when", "how", "what", "why", "who", "if", "not", "me", "is", "are", "your", "his", "her", "their", "our", "or", "no", "every", "all", "file", "document", "pdf", "note", "reminder", "column", "avec", "sans", "le", "la", "les", "l", "mon", "ma", "mes", "de", "du", "des", "d", "sur", "sous", "pour", "ou", "que", "qu", "un", "une", "en", "dans", "au", "aux", "est", "fichier", "colonne", "rappel"]
    private static let everyday: Set<String> = ["house", "car", "door", "front", "back", "room", "office", "bike", "home", "garage", "gate", "locker", "spare", "hotel", "answer", "answers", "map", "chart", "legend", "colour", "color", "foreign", "primary", "composite", "unique", "sort", "low", "minor", "major", "sharp", "flat", "piano", "arrow", "shift", "escape", "enter", "return", "control", "option", "command", "tab", "space", "function", "hot", "shortcut", "usb", "allen", "design", "game", "board", "poker", "arcade", "small", "little", "maison", "voiture", "mot"]
    /// After "for", "of", "de": things that have no password of their own to keep here, and ways to say something else.
    private static let ordinary: Set<String> = ["later", "thanks", "appreciation", "gratitude", "love", "affection", "success", "life", "happiness", "luck", "a", "b", "c", "d", "e", "f", "g", "the", "this", "that", "my", "file", "document", "pdf", "zip", "sheet", "page", "house", "car", "door", "map", "legend", "sol", "fa", "ut", "si", "re", "mi", "la", "le", "les", "l", "ma", "mon", "maison", "voiture", "voute", "succes", "bonheur", "reussite", "appartement", "bureau", "garage", "porte", "velo", "chambre", "musique", "contact", "mystere", "probleme", "bras", "plus", "tard", "remerciement", "presence", "fichier", "lecture"]
    /// After "is": where the key lies, or how things are with the password. Not the thing itself.
    private static let state: Set<String> = ["in", "on", "under", "at", "with", "behind", "near", "by", "for", "from", "to", "not", "no", "now", "still", "too", "very", "always", "also", "going", "wrong", "required", "expired", "old", "new", "weak", "strong", "missing", "lost", "important", "different", "the", "a", "an", "needed", "changed", "optional", "case", "written", "stored", "saved", "valid", "invalid", "hidden", "dans", "sur", "sous", "chez", "avec", "derriere", "pour", "pas", "trop", "tres", "toujours", "aussi", "le", "la", "l", "un", "une", "faux", "fausse", "expire", "expiree", "perdu", "perdue", "important", "importante", "obligatoire", "requis", "requise", "faible", "ancien", "ancienne", "nouveau", "nouvelle", "chiffre", "au"]
    /// The key is on a page, so this is work for the agent.
    private static let elsewhere: Set<String> = ["page", "screen", "ecran", "this", "that", "cette", "ce", "shown", "create", "cree", "creer", "generate", "genere", "here", "ici", "field", "champ", "env", "environment", "variable", "vercel's", "and", "et", "then", "puis"]

    static func wish(_ text: String) -> Wish? {
        let f = Fold(text), t = f.text, all = NSRange(t.startIndex..., in: t)
        guard !f.deceptive, f.tokens.count <= 24 else { return nil }
        if on.firstMatch(in: t, range: all) != nil { return .on }
        if off.firstMatch(in: t, range: all) != nil { return .off }
        if list.firstMatch(in: t, range: all) != nil { return .list }
        if let m = save.firstMatch(in: t, range: all) {
            func group(_ i: Int) -> String { Range(m.range(at: i), in: t).map { t[$0].trimmingCharacters(in: .whitespaces) } ?? "" }
            func words(_ i: Int) -> [String] { group(i).split(separator: " ").map(String.init) }
            let before = words(2), noun = group(3), link = words(4), rest = words(5), isBare = bare.contains(noun), mine = !Set(words(1)).isDisjoint(with: ["my", "mon", "ma"])
            guard Set(before).isDisjoint(with: glue), !(isBare && before.last.map(everyday.contains) == true) else { return nil }
            let coded = isCoded(text)
            // The value was said along: "is ...", ": ...", or a code right behind.
            var value = rest; if value.first == "c" { value.removeFirst() }
            let said = value.first == "is" || value.first == "est", what = said ? Array(value.dropFirst()) : rest
            if said || !rest.isEmpty && isMarked(text) { if !what.isEmpty, coded || !state.contains(what[0]) && (!isBare || mine || !before.isEmpty || !link.isEmpty) { return add(before, noun, link, tooMuch: true) } }
            else if coded { return add(before, noun, link, tooMuch: true) }
            guard Set(f.tokens).isDisjoint(with: elsewhere) else { return nil }
            if let k = link.first { if isBare && k == "of" || !Set(link.dropFirst()).isDisjoint(with: isBare ? ordinary.union(everyday) : ordinary) { return nil } }
            if own.contains(group(5)) { return add(before, noun, link, tooMuch: false) }
            // French puts the name behind: "enregistre mon mot de passe Netflix".
            if rest.count == 1, link.isEmpty, before.isEmpty, noun.hasPrefix("mot") || noun.hasPrefix("cle") || noun == "jeton", isName(rest[0], in: text) { return add([], noun + " " + rest[0], [], tooMuch: false) }
            return nil
        }
        guard Set(f.tokens).isDisjoint(with: elsewhere) else { return nil }
        if let m = manage.firstMatch(in: t, range: all) {
            if let r = Range(m.range(at: 1), in: t), !Set(t[r].split(separator: " ").map(String.init)).isDisjoint(with: glue) { return nil }
            return .manage
        }
        return nil
    }
    private static let own: Set<String> = ["in skyglide", "in the vault", "in my vault", "in sensitive mode", "dans skyglide", "dans le coffre", "please", "for me", "s il te plait", "s il vous plait", ""]
    private static func add(_ before: [String], _ noun: String, _ link: [String], tooMuch: Bool) -> Wish { let n = (before + [noun] + link).joined(separator: " "); return .add(name: n.prefix(1).uppercased() + n.dropFirst(), tooMuch: tooMuch) }

    // MARK: The sentence as it was written
    private static let nouns = "(?:password|key|token|mot de passe|cl[eé](?: api)?|jeton)", target = "(?:\\s+(?:for|of|pour|de|du)\\s+[^\\s:=]+)?"
    private static let marked = try! NSRegularExpression(pattern: "\\b\(nouns)\(target)\\s*[:=]\\s*\\S", options: .caseInsensitive)
    private static let next = try! NSRegularExpression(pattern: "\\b\(nouns)\(target)(?:\\s*[:=]\\s*|\\s+(?:is\\s+|est\\s+|c['’]est\\s+)?)[\"'“«]?\\s*(\\S+)", options: .caseInsensitive)
    private static func isMarked(_ t: String) -> Bool { marked.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil }
    /// What follows the noun has letters and digits mixed, or is a key by its look.
    private static func isCoded(_ t: String) -> Bool {
        next.matches(in: t, range: NSRange(t.startIndex..., in: t)).contains { m in
            guard let r = Range(m.range(at: 1), in: t) else { return false }
            let w = t[r].trimmingCharacters(in: CharacterSet(charactersIn: ".,;!?\"'”»")); return Shield.looksLikeKey(w) || w.count >= 6 && w.contains(where: \.isLetter) && w.contains(where: \.isNumber)
        }
    }
    /// Written like the name of a site, not like USB or a word of the sentence.
    private static func isName(_ w: String, in t: String) -> Bool {
        guard w.count > 2, let r = t.range(of: w, options: [.caseInsensitive, .diacriticInsensitive, .backwards]) else { return false }
        return t[r].first!.isUppercase && t[r].dropFirst().contains(where: \.isLowercase) && !t[r].contains(where: \.isNumber)
    }

    /// A password seems to have been said or typed along with the wish to save it, so these words are written down nowhere.
    public static func saysTooMuch(_ t: String) -> Bool { if case .add(_, true)? = wish(t) { true } else { false } }

    public func answer(_ r: Request) async -> LocalAnswer? {
        guard let w = Self.wish(r.text) else { return nil }
        let l = r.language
        func say(_ en: String, _ fr: String, ok: Bool = true) -> LocalAnswer { LocalAnswer(pick(l, en, fr), ok: ok) }
        if w == .off { let was = keeper.isOn; keeper.end(); return was ? say("Sensitive mode is off", "Le mode sensible est désactivé") : say("Sensitive mode was already off", "Le mode sensible était déjà désactivé") }
        guard SecretRules.isOwn(r) else { return LocalAnswer(SecretKeeper.notYou(l), ok: false) }
        switch w {
        case .on: return Self.said(await keeper.turnOn(r, language: l), l) { self.open(nil) }
        case .off: return nil
        case .list:
            guard keeper.isOn else { open(nil); return say("I opened your saved passwords and keys. Unlock them there.", "J’ai ouvert vos mots de passe et clés. Déverrouillez-les là.") }
            let n = keeper.items.map(\.name)
            return n.isEmpty ? say("Nothing is saved yet. Say “save a password” to begin.", "Rien n’est encore enregistré. Dites « enregistre un mot de passe » pour commencer.") : say("Saved: \(n.joined(separator: ", "))", "Enregistrés : \(n.joined(separator: ", "))")
        case .manage: open(nil); return say("I opened your saved passwords and keys. Delete them there.", "J’ai ouvert vos mots de passe et clés. Supprimez-les là.")
        case .add(let name, let tooMuch):
            guard keeper.canStore else { return LocalAnswer(SecretKeeper.noEnclave(l), ok: false) }
            open(name)
            return tooMuch ? say("Never say or type a password to me here. I opened a window for it. If you just did, change that password.", "Ne me dites et ne m’écrivez jamais un mot de passe ici. J’ai ouvert une fenêtre pour cela. Si vous venez de le faire, changez-le.", ok: false)
                : say("Type or paste it in the window I opened", "Écrivez-le ou collez-le dans la fenêtre que j’ai ouverte")
        }
    }
    /// How switching on went, in words. Shared with the menu.
    public static func said(_ t: SecretKeeper.Turned, _ l: Language, open: () -> Void = {}) -> LocalAnswer {
        switch t {
        case .on: return LocalAnswer(pick(l, "Sensitive mode is on. It ends after 10 minutes without use.", "Le mode sensible est activé. Il se termine après 10 minutes sans utilisation."))
        case .refused: return LocalAnswer(pick(l, "Sensitive mode stays off", "Le mode sensible reste désactivé"), ok: false)
        case .notYou: return LocalAnswer(SecretKeeper.notYou(l), ok: false)
        case .noEnclave: return LocalAnswer(SecretKeeper.noEnclave(l), ok: false)
        case .damaged: open(); return LocalAnswer(SecretKeeper.say(VaultError.damaged, l), ok: false)
        case .older: open(); return LocalAnswer(SecretKeeper.say(VaultError.older, l), ok: false)
        case .unknown: open(); return LocalAnswer(SecretKeeper.say(VaultError.unknown, l), ok: false)
        }
    }
}
