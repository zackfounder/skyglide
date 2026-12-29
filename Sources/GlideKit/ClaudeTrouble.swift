import Foundation

/// Why Claude cannot be reached with the person's own API key, in words anyone can act on. Read from the program's own error text, which is never shown as it is.
public enum ClaudeTrouble: String, Sendable, CaseIterable {
    case noProgram, brokenProgram, strangeProgram, notSignedIn, noKey, notAgreed, badKey, noCredit, notAllowed, busy, offline, unknown

    public init(error: String) {
        let t = error.lowercased(); func has(_ w: String...) -> Bool { w.contains { t.contains($0) } }
        self = has("credit balance", "billing") ? .noCredit
            : has("invalid api key", "invalid x-api-key", "authentication_error", "invalid authentication", "api error: 401", "not logged in") ? .badKey
            : has("disabled api key", "permission_error", "api error: 403", "organization has been disabled", "not have access", "unsupported country", "not available in your") ? .notAllowed
            : has("rate_limit", "rate limit", "overloaded", "api error: 429", "api error: 529", "api error: 500", "api error: 503") ? .busy
            : has("connection", "network", "internet", "enotfound", "econnre", "timed out", "in time") ? .offline : .unknown
    }
    public func title(_ l: Language) -> String { l == .en ? words.0 : words.1 }
    public func next(_ l: Language) -> String { l == .en ? words.2 : words.3 }
    private var words: (String, String, String, String) { switch self {
        case .noProgram: ("Claude Code is not on this Mac", "Claude Code n’est pas sur ce Mac", "Install it from Anthropic’s page, then come back here.", "Installez-le depuis la page d’Anthropic, puis revenez ici.")
        case .brokenProgram: ("Claude Code does not start", "Claude Code ne démarre pas", "Install it again from Anthropic’s page, then check again.", "Réinstallez-le depuis la page d’Anthropic, puis vérifiez à nouveau.")
        case .strangeProgram: ("This copy of Claude Code is not signed by Anthropic", "Cette copie de Claude Code n’est pas signée par Anthropic", "Your key is not given to it. Install Claude Code from Anthropic’s page.", "Votre clé ne lui est pas donnée. Installez Claude Code depuis la page d’Anthropic.")
        case .notSignedIn: ("Claude is not connected yet", "Claude n’est pas encore connecté", "Finish the sign in on Anthropic’s page in your browser, then try again.", "Terminez la connexion sur la page d’Anthropic dans votre navigateur, puis réessayez.")
        case .noKey: ("Connect your Claude first", "Connectez d’abord votre Claude", "Open Settings, then Privacy, and press Connect. An API key works too.", "Ouvrez Réglages, puis Confidentialité, et appuyez sur Connecter. Une clé API marche aussi.")
        case .notAgreed: ("Nothing is paid for yet", "Rien n’est encore payant", "Open Settings, then Privacy, read what it costs and agree first.", "Ouvrez Réglages, puis Confidentialité, lisez le coût et donnez d’abord votre accord.")
        case .badKey: ("Anthropic refused this API key", "Anthropic a refusé cette clé API", "Check it in the Claude Console, or make a new one and enter it again.", "Vérifiez-la dans la Claude Console, ou créez-en une autre et saisissez-la.")
        case .noCredit: ("Your Anthropic account has no credit left", "Votre compte Anthropic n’a plus de crédit", "Add credit in the Claude Console, under Billing, then try again.", "Ajoutez du crédit dans la Claude Console, page Billing, puis réessayez.")
        case .notAllowed: ("Your Anthropic account does not allow this", "Votre compte Anthropic ne le permet pas", "Look at your account in the Claude Console, or ask whoever runs it.", "Regardez votre compte dans la Claude Console, ou demandez à la personne qui le gère.")
        case .busy: ("Claude is very busy", "Claude est très sollicité", "Wait a minute, then try again.", "Attendez une minute, puis réessayez.")
        case .offline: ("I can’t reach Claude", "Je n’arrive pas à joindre Claude", "Check your internet connection, then try again.", "Vérifiez votre connexion internet, puis réessayez.")
        case .unknown: ("Claude did not answer", "Claude n’a pas répondu", "Try again. If it stays, check the Claude Console and your internet connection.", "Réessayez. Si cela continue, vérifiez la Claude Console et votre connexion internet.")
    } }
}

/// What a typed key looks like, before it is kept. Only plain mistakes are caught here: whether a key works is for Anthropic to say.
public enum KeyCheck: Sendable, Equatable {
    case fine(String), empty, notAKey, signInToken, adminKey
    public init(_ typed: String) {
        let k = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        self = k.isEmpty ? .empty : k.hasPrefix("sk-ant-oat") ? .signInToken : k.hasPrefix("sk-ant-admin") ? .adminKey
            : k.hasPrefix("sk-ant-") && (20...400).contains(k.count) && k.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") } ? .fine(k) : .notAKey
    }
}
