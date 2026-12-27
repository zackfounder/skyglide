import Foundation

/// Whether the user wants to be shown where to press, rather than have it done.
enum ShowMe {
    /// `only`: nothing may be pressed, typed or opened. `maybe`: a question that pointing can answer when it is about the screen.
    case no, maybe, only

    private static func has(_ p: String, _ s: String) -> Bool { s.range(of: p, options: .regularExpression) != nil }
    private static let ways: [String] = [
        "\\bshow (me |us )?(how (to|i|we|you|do i|can i)|where (to (press|click|tap|look)|i (can|should|have to|need to) (press|click|tap)|(do|should) i (press|click|tap))|(which|what) [a-z ]{1,24} to (press|click|tap|use))\\b",
        "\\bteach me (how )?to (use|add|change|make|open|set|turn|find|send|save|share|create|export|import)\\b", "\\b(walk|guide|talk) me through (how to|[a-z]+ing)\\b", "\\bguide me\\b(?! through)", "\\bpoint (at|to|out|me to) (the|my|where)\\b",
        "^(so |and |but |tell me )?(where|which button|what button|which menu) (do|should|can|must) (i|we) (press|click|tap|use|open)\\b",
        "^(so |and |but |tell me )?where('s| is| are) .*\\b(button|menu|settings?|option|tab|field|icon|toggle|switch|checkbox|sidebar|toolbar|search (bar|box))s?\\b",
        "\\bmontre[rz]?[ -]?(moi |nous )?(comment (faire|on|je|[a-z]+(er|ir|re))|ou (cliquer|appuyer|taper|aller|je|il faut|se trouve|est le|est la|est l'))\\b",
        "\\b(indique|explique)[rz]?[ -]moi ou (cliquer|appuyer|je)\\b", "\\bguide[rz]?[ -]moi\\b", // "où" and "ou" fold to the same letters, so only the start of a question counts, never "or click".
        "^(et |mais |alors |dis[ -]moi )?ou (est-ce que je |dois-je |faut-il |je dois |il faut |puis-je )?(clique[rz]?|cliquer|appu(ie|yer))\\b",
        "^(et |mais |alors |dis[ -]moi )?ou (est|sont|se trouve|se trouvent|se cache) .*\\b(bouton|menu|reglage|option|onglet|champ|icone|case|barre)s?\\b",
    ]
    private static let maybes = "^(where('s| is| are| do i| can i)|how (do|can|should|would) i|how to|(tell|show) me (how to|where)|ou (est|sont|se trouve|se trouvent|est-ce que)|comment (est-ce que |est-ce qu')?(j'|je|on|faire|puis-je|[a-z]+(er|ir|re))|(dis|montre)[ -]moi (ou|comment (faire|[a-z]+(er|ir|re))))\\b"
    /// "Just do it", "don't show me": the work itself is wanted.
    private static let does = "(?<!how to )(?<!how i )(?<!how do i )\\b(do it|do this|do that) (for me|yourself|now)\\b|\\bjust do (it|this|that)\\b|\\b(don't|do not|no need to|instead of) (show|guide|teach)|\\bne me montre[rz]? pas\\b|\\bfais-(le|la|ca)\\b|(?<!je )(?<!tu )(?<!on )\\bfais (le|la|ca)( pour moi| toi[- ]meme| maintenant)?[ .!]*$"

    static func declines(_ text: String) -> Bool { has(does, plain(text)) }
    static func wanted(_ text: String) -> ShowMe {
        let t = plain(text)
        if has(does, t) { return .no }
        if ways.contains(where: { has($0, t) }) { return .only }
        return has(maybes, t) ? .maybe : .no
    }
    static func plain(_ s: String) -> String { PageRequest.bare(s).folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil).lowercased() }

    /// Said to the model after the user's own words.
    var hint: String {
        switch self {
        case .no: return ""
        case .maybe: return "\nIf this is about a control on this screen, point at it with show|ID|LABEL and end with done|. Otherwise answer as usual."
        case .only: return """

            The user wants to be shown, on their own screen. Press nothing and type nothing: such lines are refused. Write one show|ID|LABEL for each control, in the order to press them, at most 5. LABEL is 2 to 5 words in the user's language. They are numbered 1, 2, 3 in the order you write them.
            Then done| with one short sentence that explains the order. When a later control is not on this screen yet, show only what to press now and end with wait|: you see the new screen once the user has pressed it, and show the next one. If the app it is about is not in front, your first and only line is open|APP: you are then shown that app and point there. Never explain in words what you can point at. For something in the menu bar write show|MENU > ITEM|LABEL with the names as that app shows them, such as show|File > New Folder|Make a new folder: one line for the whole path, it follows the user into the open menu. If it has nothing to do with this screen, answer in done or page.
            """
        }
    }
    /// A label is drawn as plain words: one line, no hidden characters, 40 at most.
    static func label(_ s: String) -> String {
        let one = String(String.UnicodeScalarView(s.unicodeScalars.compactMap { c in
            switch c.properties.generalCategory { case .format, .privateUse, .unassigned: return nil; case .control, .lineSeparator, .paragraphSeparator: return " "; default: return c }
        }))
        return String(one.split(separator: " ").joined(separator: " ").prefix(40)).trimmingCharacters(in: .whitespaces)
    }
}
