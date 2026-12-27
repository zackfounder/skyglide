import AppKit
import CoreGraphics
import Foundation
import GlideKit

/// Which session the user points at. Nil parts were not said.
enum Where: Equatable { case app, web, terminal, code }

/// The many ways to say "do what Claude just said". Plain word lists, no model. Nil for every doubt: the agent then has the sentence.
enum ClaudeWords {
    private static func has(_ p: String, _ t: String) -> Bool { t.range(of: p, options: .regularExpression) != nil }

    /// Folded, with spaces around, and every name of Claude's own programs as "claude".
    static func plain(_ said: String) -> String {
        var t = " " + HandWords.fold(said) + " "
        for p in [" (?:my|the|mon|the desktop) claude ", " claude (?:code|desktop|app|ai|chat) ", " (?:l app|l application|app) claude "] { t = t.replacingOccurrences(of: p, with: " claude ", options: .regularExpression) }
        return t
    }
    private static let polite = "^ (?:(?:ok|okay|hey|please|now|then|so|just|skyglide|can|could|would|you|go|ahead|and|yes|alright|alors|bon|maintenant|stp|s il te plait|s il vous plait|peux|pouvez|pourrais|tu|vous|vas y|oui|et|allez) )*"
    private static let doing = "(?:do|handle|finish|complete|carry out|follow|take care of|run|execute|perform|apply|get done|go do|deal with)"
    /// What Claude did with his words.
    private static let spoke = "(?:just |has |is |s |was |really |still |now |also |telling )*(?:asks?|asked|asking|wants?|wanted|needs?|needed|needing|says?|said|saying|tells?|told|telling|wrote|writes|listed|lists|mentioned|suggested|suggests|requested|requests|recommended|recommends|gave|gives|waiting|waits)\\b"
    private static let dit = "(?:(?:te|me|t|m|nous|vient de|vient d|a|est en train de) )*(?:demande|demander|demandee?s?|dit|dite?s?|dire|veut|voulait|voulu|attend|attendre|besoin|ecrit|ecrire|conseille|propose|recommande|liste|donne|donnee?s?|indique|indiquee?s?|explique)\\b"
    private static let things = "(?:steps?|part|things?|records?|dns|list|one|instructions?|orders?|request|requests|tasks?|todo|to do|changes?|manual work)"
    private static let choses = "(?:etapes?|partie|choses?|trucs?|enregistrements?|dns|liste|instructions?|consignes?|taches?|demandes?)"
    /// Setting something up, never taking something away or sending it.
    private static let setting = "(?:set up|set|add|put|configure|fill in|fill|enter|create|change|update|enable|switch on|turn on)", regler = "(?:mets|mettre|ajoute|ajouter|configure|configurer|regle|regler|remplis|remplir|cree|creer|change|changer|active|activer|entre|saisis|renseigne)"
    /// The sentence is a question or a thought about it, or tells something.
    private static let asking = "^ (?:(?:ok|so|and|hey|skyglide|et|alors|bon) )*(?:what|why|who|when|how|which|is|are|was|did|does|should|shall|do you|do i|must|have you|i|we|he|she|qu est|est ce|pourquoi|comment|quand|qui|quoi|faut il|dois je|je|j|on|as tu|ce que) "

    /// Whether the user wants Claude to hear about it. Nil: not a word about that.
    static func reports(_ said: String) -> Bool? {
        let t = plain(said)
        if has(" (don t|do not|without|no need to|sans|ne) (tell|telling|answer|answering|reply|replying|write|writing|send|sending|lui |le |rien )*(tell|telling|answer|answering|reply|replying|write|writing|send|sending|dire|dis|repondre|reponds|ecrire|ecris|envoyer|envoie|prevenir|previens)", t) { return false }
        return has(" (?:and|then|et|puis) (?:then |also |ensuite |puis )?(?:(?:tell|let|inform|update|notify|answer|report (?:back )?to|report back|write (?:back )?to) (?:claude|it|him|back)|tell claude|report back|dis le (?:lui|a claude)|dis lui|dis a claude|previens(?: le| claude)|informe claude|reponds lui|confirme (?:a claude|lui)) ", t.replacingOccurrences(of: "report back ", with: "report back it ")) ? true : nil
    }
    /// Only about telling Claude: "tell Claude it is done", "dis-le à Claude".
    static func onlyReports(_ said: String) -> Bool {
        has(polite + "(?:tell claude|let claude know|report back to claude|report (?:it |that |this )?to claude|send (?:it|the report) to claude|dis le a claude|dis a claude|previens claude|envoie le rapport a claude)(?: (?:that )?(?:it is|it s|i m|we are|we re|that s|everything is|all is|que c est|c est|que tout est)? ?(?:done|finished|ready|fait|fini|bon|termine))?(?: now| please| stp| maintenant)? $", plain(said))
    }
    static func asksForWork(_ said: String) -> Bool {
        let t = plain(said)
        guard t.contains(" claude ") || t.contains(" claude s "), !has(asking, t) else { return false }
        if has(" (do not|don t|never|ne|n) (ever |jamais )?(do|fais|fait|faites|follow|suis|set|add) ", t) { return false }
        let en = polite + doing + " (?:(?:exactly|only|just|again) )?(?:"
            + "(?:what|whatever|everything|all) (?:that )?(?:\\w+ ){0,3}?claude " + spoke
            + "|(?:what|whatever|everything) (?:it|he) (?:just )?(?:says|said|asks|asked) in claude "
            + "|(?:the |all the |all |that |this |these |those |claude s |only |every )?(?:\\w+ ){0,5}?" + things + "\\b (?:\\w+ ){0,3}?claude )"
        if has(en, t) || has(polite + doing + " (?:the )?claude s (?:\\w+ ){0,2}?" + things, t) { return true }
        // "Claude wants me to add a key, do it for me."
        if has(polite + "claude (?:just |now |has |is |still |s )*(?:asks?|asked|asking|wants?|needs?|told|tells?|telling|said|says) (?:for |that |me |us |to |you |i ).* (?:do it|do that|do this|do them|do so|handle it|handle that|take care of it|add it|add them|set it|set them|put it in|go ahead)(?: (?:for me|please|now|then))* $", t) { return true }
        if has(polite + setting + " .*(?:like|as|the way|just as|how|exactly as|that|which)? ?claude " + spoke + "(?: (?:for|to|me|it|in|on|with|so|please|do|and)\\b.*)? $", t), !has(" (?:what|whether|if) claude ", t) { return true }
        let fr = polite + "(?:fais|fait|faites|faire|suis|suivre|finis|termine|occupe toi de|occupe toi|execute|applique|realise|effectue) (?:(?:exactement|juste|seulement|de) )?(?:"
            + "(?:tout )?(?:de )?ce (?:que|qu|dont) (?:\\w+ ){0,3}?claude " + dit
            + "|(?:tout )?ce que (?:me |te )?(?:demande|dit|veut|attend) claude "
            + "|ce qu il (?:y a |est |a |me |te )*(?:d )?(?:ecrit|marque|demande|dit) dans claude "
            + "|(?:toutes? |tous )?(?:les |la |l |le |cette |ces |ce )?(?:\\w+ ){0,4}?" + choses + "\\b (?:\\w+ ){0,3}?claude )"
        if has(fr, t) { return true }
        if has(polite + "claude (?:me |m |a |vient de |veut |voudrait |t )*(?:demande|demander|dit|dire|veut|voudrait|que|besoin).* (?:fais (?:le|la|les|ca|cela)|ajoute (?:le|la|les)|mets (?:le|la|les)|regle (?:le|la|les|ca)|occupe t en|vas y)(?: (?:pour moi|stp|s il te plait|maintenant))* $", t) { return true }
        return has(polite + regler + " .*(?:comme|que|qu) (?:me l |te l |l |le )?(?:a dit |demande )?claude (?:" + dit + ")?.*$", t) && !has(" ce que claude ", t)
    }
    /// The place the user names: "in the terminal", "dans Chrome". Read from the words as they were said.
    static func place(_ said: String) -> Where? {
        let t = " " + HandWords.fold(said) + " "
        if has(" (?:in|on|from|dans|sur|du) (?:the |my |le |mon |ma |a )?(?:terminal|iterm|ghostty|warp|shell|console) ", t) { return .terminal }
        if has(" (?:in|on|from|dans|sur) (?:the |my |le |mon |a )?(?:browser|chrome|safari|firefox|arc|web|tab|onglet|navigateur|claude ai) ", t) { return .web }
        if has(" (?:claude desktop|claude app|app claude|application claude|desktop app|code tab|onglet code) ", t) { return .app }
        return t.contains(" claude code ") ? .code : nil
    }
    /// Claude's own text asks to hear when it is done. Only the end counts.
    static func wantsToHear(_ session: String) -> Bool {
        let t = " " + HandWords.fold(String(session.suffix(2500))) + " "
        return has(" (?:tell me|let me know|ping me|reply|write|say|come back|report back|send me a message|confirm here|dis moi|dites moi|previens moi|prevenez moi|reviens|revenez|fais moi signe|ecris|reponds) ", t)
    }
    /// The part of a sentence that names a saved key: "do what Claude just said, with my Stripe key". Nil: none is named.
    static func keyClause(_ said: String) -> String? {
        if givesKey(said) { return said }
        let t = " " + HandWords.fold(said) + " "
        guard !has(" (?:don t|not|never|pas|jamais|sans|without) (?:use|using|utiliser?) ", t), let r = t.range(of: " (?:use|using|with|utilise|utiliser|utilisant|avec) (?:my|the|ma|mon|la|le) (?:\\w+ ){0,4}?(?:key|token|secret|cle|jeton)(?: (?:\\w+ ){0,3})?", options: .regularExpression) else { return nil }
        return String(t[r])
    }
    /// The user names a saved key for the step that waits: "use my Stripe key".
    static func givesKey(_ said: String) -> Bool {
        let t = " " + HandWords.fold(said) + " "
        return said.count < 200 && !has(asking, t) && !has(" (?:don t|not|never|pas|jamais) ", t)
            && has(polite + "(?:use|put|fill|enter|insert|add|take|set|utilise|utilisez|mets|mettez|remplis|entre|ajoute|prends) ", t) && has(" (?:key|token|secret|password|credential|cle|jeton|mot de passe|value|valeur) ", t)
    }
}

/// The apps that can hold a Claude session, the one used last first. Only names and numbers of windows are asked for, never what they show.
public enum WindowOrder {
    static let browsers = ["com.apple.safari", "com.google.chrome", "org.mozilla", "com.microsoft.edgemac", "company.thebrowser", "com.brave.browser", "com.operasoftware", "com.vivaldi", "org.chromium", "com.kagi", "com.mirror-browser"]
    static func mayHold(_ bundle: String) -> Bool { let b = bundle.lowercased(); return b == "com.anthropic.claudefordesktop" || (ClaudeWindow.terminals + browsers).contains { b.hasPrefix($0) } }
    public static func now() -> [AppRef] {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var seen = Set<Int32>(), out: [AppRef] = []
        for w in all where (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 0 {
            guard let pid = (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, seen.insert(pid).inserted, let a = NSRunningApplication(processIdentifier: pid), let b = a.bundleIdentifier, mayHold(b) else { continue }
            out.append(AppRef(name: a.localizedName ?? b, bundleID: b, pid: pid))
        }
        return out
    }
}
