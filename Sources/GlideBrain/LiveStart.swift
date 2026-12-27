import Foundation
import GlideKit

/// Whole sentences about something that moves or lights up right now. A model answers after seconds, and by then it is over, so these start at once on this Mac.
/// Only a sentence that says nothing else counts. Any other word leaves it to the model.
enum LiveStart: Equatable {
    /// Rules for the fast loop.
    case reflex(String)
    /// Watch what lights up, then press it in the same order.
    case order

    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: "^(?:please |can you |could you |s'il te plaît |peux-tu |tu peux )?" + p + "(?: please| s'il te plaît)?[ .!?]*$", options: .caseInsensitive) }
    private static let colour = "red|orange|yellow|green|cyan|blue|purple|pink|brown|white|gr[ae]y|black|rouges?|oranges?|jaunes?|vert(?:e?s?)|bleue?s?|violet(?:te)?s?|roses?|marrons?|blanc(?:he)?s?|gris(?:es?)?|noire?s?"
    private static let thing = "circles?|discs?|dots?|balls?|bubbles?|squares?|box(?:es)?|rectangles?|triangles?|targets?|shapes?|things?|items?|cercles?|ronds?|points?|balles?|bulles?|carrés?|boîtes?|triangles?|cibles?|formes?|choses?|objets?"
    private static let hit = rx("(?:click|tap|hit|pop|catch|press|clique[rz]?|touche[rz]?|attrape[rz]?|appuie[rz]?)(?: on| sur)?(?: as many| all| every| each| le plus de| le plus possible de| tous| toutes| chaque)?(?: of| de)?(?: the| les?| la| des)?(?: (\(colour)))? (?:moving |flying |falling |bouncing )(?:(\(colour)) )?(\(thing))(?: as (?:possible|you can)| as (?:fast|quickly) as (?:possible|you can)| until (?:it|they|the time) .{2,30})?")
    private static let hitFR = rx("(?:clique[rz]?|touche[rz]?|attrape[rz]?|appuie[rz]?)(?: sur)?(?: le plus de| le plus possible de| tous| toutes| chaque)?(?: les?| la| des)? (\(thing))(?: (\(colour)))? (?:qui bougent?|mobiles?|en mouvement|qui tombent?|qui volent?)(?: possible| que tu peux)?")
    private static let pointer = "(?:the |your |my |le |la |ma |ton |ta )?(?:mouse(?: pointer| cursor)?|pointer|cursor|souris|pointeur|curseur)"
    private static let place = "(?:inside|on(?: top of)?|over|above|in|within|dans|sur|au-dessus d[eu]|à l'intérieur d[eu])(?: of)?"
    private static let look = "(?: the| a| le| la| un| une| du)? ?(?:(\(colour)|colou?red) )?(\(thing))(?: (\(colour)|coloré[es]*|de couleur))?"
    private static let going = "(?: as it moves(?: around| about)?| while it moves(?: around)?| wherever it goes| when it moves| pendant qu'(?:il|elle) bouge| quand (?:il|elle) bouge)?"
    private static let stay = rx("(?:keep|hold|leave|hover|garde[rz]?|laisse[rz]?|maintien[st]?) \(pointer)(?: hovered| hovering| resting| staying| toujours)? \(place)\(look)\(going)")
    private static let goWith = rx("(?:follow|track|chase|suis|suivre|poursuis)\(look)\(going) (?:with|avec) \(pointer)")
    private static let sequence = rx("(?:push|press|click|tap|repeat|play|copy|hit|appuie[rz]?|clique[rz]?|répète[rz]?|refai[st]|presse[rz]?)(?: on| sur)?(?: back)?(?: the| les?| la)? (?:buttons?|squares?|colou?rs?|tiles?|pads?|lights?|keys?|sequence|pattern|boutons?|carrés?|couleurs?|cases?|touches?|lumières?|séquence|suite)(?: back)?(?: in the(?: same| right)? (?:order|sequence)| dans (?:le même ordre|l'ordre))? ?(?:(?:that |in which |où |que )?(?:they|it|ils|elles)? ?(?:is |are |was |were )?(?:displayed|shown|light(?:s)? up|lit up|flash(?:e[sd])?|affichée?s?|montrée?s?|s'allument?))")

    private static func groups(_ r: NSRegularExpression, _ s: String) -> [String]? {
        guard let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (1..<max(1, m.numberOfRanges)).map { Range(m.range(at: $0), in: s).map { String(s[$0]).lowercased() } ?? "" }
    }
    static func of(_ text: String) -> LiveStart? {
        guard text.count < 140 else { return nil }
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\u{2019}", with: "'").precomposedStringWithCanonicalMapping
        if let g = groups(hit, s) { return .reflex("30s; 450 presses; when moving \(words([g[0], g[1], g[2]])) then click again 250ms") }
        if let g = groups(hitFR, s) { return .reflex("30s; 450 presses; when moving \(words([g[1], g[0]])) then click again 250ms") }
        if let g = groups(stay, s) ?? groups(goWith, s) { return .reflex("90s; 300 presses; when \(words([g[0], g[2], g[1]])) min 3 then follow") }
        return groups(sequence, s) != nil && s.range(of: "order|sequence|pattern|ordre|séquence|suite", options: [.regularExpression, .caseInsensitive]) != nil ? .order : nil
    }
    private static let named: [(String, ReflexPlan.Name)] = [("red", .red), ("roug", .red), ("orang", .orange), ("yell", .yellow), ("jaun", .yellow), ("gree", .green), ("vert", .green), ("cyan", .cyan), ("blue", .blue), ("bleu", .blue), ("purp", .purple), ("viol", .purple), ("pink", .pink), ("rose", .pink), ("brow", .brown), ("marr", .brown), ("whit", .white), ("blan", .white), ("grey", .grey), ("gray", .grey), ("gris", .grey), ("blac", .black), ("noir", .black)]
    private static let round = ["circ", "disc", "dot", "ball", "bubb", "cerc", "rond", "poin", "bull"], angled = ["squa", "box", "carr", "boît"]
    /// In the words of the rules. A thing without a name of its own, such as a target, is whatever stands out.
    private static func words(_ w: [String]) -> String {
        let c = w.lazy.compactMap { w in named.first { w.hasPrefix($0.0) }?.1.rawValue }.first
        let s = w.lazy.compactMap { w -> String? in round.contains(where: w.hasPrefix) ? "circle" : angled.contains(where: w.hasPrefix) ? "square" : w.hasPrefix("rect") ? "rectangle" : w.hasPrefix("tria") ? "triangle" : nil }.first
        let all = [c, s].compactMap { $0 }; return all.isEmpty ? "thing" : all.joined(separator: " ")
    }
}

/// A form that is filled in but not handed in.
enum Forms {
    private static let hand: Set<String> = ["submit", "ok", "done", "soumettre", "valider", "termine"]
    private static let filled: Set<String> = ["field", "textarea", "radio", "checkbox", "combobox", "popup", "slider", "stepper", "option", "date"]
    private static let less = "\\b(don't|do not|without|only|just|before|not yet|draft|leave|let me|stop|ne|sans|seulement|juste|avant|pas encore|brouillon|laisse|laisse-moi)\\b"
    /// The name of the one button of a small page, when this task has filled something in there and never pressed it. Never one that sends, posts or pays, and never when the user's words hold anything back.
    static func waiting(_ s: Snapshot?, _ did: [(action: Action, snapshot: Snapshot?)], request: String) -> String? {
        guard let s, request.replacingOccurrences(of: "\u{2019}", with: "'").range(of: less, options: [.regularExpression, .caseInsensitive]) == nil, !FollowUp.isQuestion(request) else { return nil }
        let web = s.elements.filter(\.isWeb), buttons = web.filter { $0.role == "button" }
        guard web.count <= 40, buttons.count == 1, let b = buttons.first, hand.contains(Named.fold(b.label)) else { return nil }
        // Things dragged to another place on a page are an answer too, just like a filled field.
        func sorts(_ d: (action: Action, snapshot: Snapshot?)) -> Bool { if case .point(let t) = d.action, t.kind == .drag { return d.snapshot?.elements.contains(where: \.isWeb) == true }; return false }
        func at(_ d: (action: Action, snapshot: Snapshot?)) -> ScreenElement? { d.action.element.flatMap { id in d.snapshot?.elements.first { $0.id == id } } }
        guard !did.contains(where: { at($0).map { $0.role == "button" && $0.label == b.label } ?? false }), did.contains(where: { at($0).map { $0.isWeb && filled.contains($0.role) } ?? false || sorts($0) }) else { return nil }
        return b.label
    }
}
