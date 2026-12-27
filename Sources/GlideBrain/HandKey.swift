import Foundation
import GlideKit

/// A step that sets one named key on a web page, such as an environment variable in Vercel.
/// The name, the project and the environment come from the session. The value never does: no model sees, writes or is told about it.
/// A model only prepares the form. Then the user's saved key goes in through SecretKeeping, or the user types it, and the form is saved without a model.
enum HandKey {
    private static let shape = try! NSRegularExpression(pattern: "(?<![A-Za-z0-9_])[A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+(?![A-Za-z0-9_])")
    static func names(in s: String) -> [String] { shape.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Range($0.range, in: s).map { String(s[$0]) } } }
    static let valueNames: Set<String> = ["value", "valeur", "secret", "secret value", "key value", "variable value", "token", "valeur secrete"]
    /// Words for where the value comes from, not the value: "your key from the dashboard".
    static func isPlaceholder(_ v: String) -> Bool {
        let t = v.trimmingCharacters(in: .whitespaces)
        return t.range(of: "^[<\\[({].*[>\\])}]$", options: .regularExpression) != nil || t.range(of: "^(your|the|my|our|ton|ta|tes|votre|vos|la|le|les|paste|copy|colle|private|same|whatever)\\b.* ", options: [.regularExpression, .caseInsensitive]) != nil
            || t.range(of: "^(\\.{3,}|…|x{4,}|\\*{3,}|your[-_].*)$", options: [.regularExpression, .caseInsensitive]) != nil
    }
    /// What may be typed by the agent: everything but the value.
    static func open(_ s: HandStep) -> [HandStep.Value] {
        let n = HandWords.keyName(s)
        return s.values.filter { v in v.value == n || !v.value.contains(HandWords.mark) && !valueNames.contains(HandWords.fold(v.name)) && v.name != n && !isPlaceholder(v.value) }
    }
    static func name(_ s: HandStep) -> String { HandWords.keyName(s) ?? "" }
    /// Such a name is built into the page that every visitor gets.
    static func isPublic(_ n: String) -> Bool { ["NEXT_PUBLIC_", "VITE_", "REACT_APP_", "PUBLIC_", "NUXT_PUBLIC_", "EXPO_PUBLIC_", "GATSBY_"].contains { n.hasPrefix($0) } }

    static func words(_ s: HandStep, _ l: Language) -> String {
        let n = name(s), fr = l == .fr; var v = open(s); if !v.contains(where: { $0.value == n }) { v.insert(.init(fr ? "Nom" : "Name", n), at: 0) }
        let place = s.place.replacingOccurrences(of: HandWords.mark, with: ""), list = v.map { "\($0.name) = \($0.value)" }.joined(separator: " ; ")
        return fr ? "Prépare le formulaire pour une nouvelle variable, sans l’enregistrer.\n" + (place.isEmpty ? "" : "Où : \(place).\n") + "Valeurs exactes : \(list)\nRemplis le nom et choisis le reste. Laisse vide le champ de la valeur, l’utilisateur s’en occupe : n’y écris rien. N’appuie ni sur Enregistrer ni sur Ajouter. Termine quand le formulaire montre le nom. Si une variable de ce nom existe déjà, ne change rien et demande."
            : "Prepare the form for a new variable, without saving it.\n" + (place.isEmpty ? "" : "Where: \(place).\n") + "Exact values: \(list)\nFill in the name and choose the rest. Leave the field for the value empty, the user takes care of it: write nothing there. Do not press Save or Add. Finish when the form shows the name. If a variable with this name is already there, change nothing and ask."
    }
    static func asks(_ s: HandStep, _ l: Language) -> String {
        let n = name(s), fr = l == .fr
        return (fr ? "Le formulaire est prêt, il manque la valeur de \(n). Dites «\u{202F}utilise ma clé …\u{202F}» avec le nom d’une clé gardée dans Skyglide, ou tapez-la vous-même dans la page. Claude ne la voit pas."
                : "The form is ready, only the value of \(n) is missing. Say “use my … key” with the name of a key saved in Skyglide, or type it into the page yourself. Claude does not see it.")
            + (isPublic(n) ? (fr ? " Attention\u{202F}: une variable qui commence ainsi est visible par tous les visiteurs du site." : " Careful: a variable that starts like this can be read by every visitor of the site.") : "")
    }

    // MARK: The page
    private static func writes(_ e: ScreenElement) -> Bool { ["AXTextField", "AXTextArea", "AXSecureTextField"].contains(e.axRole) || ["field", "textarea"].contains(e.role) }
    /// The one field for the value: beside the name when there are several. Nil when that is not certain.
    static func field(_ s: Snapshot, name n: String) -> ScreenElement? {
        let all = s.elements.filter { writes($0) && HandWords.has($0.label, ["value", "valeur", "secret"]) != nil && $0.value != n }
        if all.count < 2 { return all.first }
        guard let at = s.elements.firstIndex(where: { writes($0) && $0.value == n }) else { return nil }
        let after = s.elements[at...].dropFirst().filter { e in all.contains { $0.id == e.id } }
        return after.first
    }
    static func save(_ s: Snapshot) -> ScreenElement? {
        let all = s.elements.filter { $0.axRole == "AXButton" && ["save", "add", "save variable", "add variable", "create variable", "add secret", "save secret", "create", "save changes", "enregistrer", "ajouter", "creer", "ajouter la variable", "ajouter le secret"].contains(HandWords.fold($0.label)) }
        if all.count < 2 { return all.first }
        let saves = all.filter { HandWords.fold($0.label).hasPrefix("save") || HandWords.fold($0.label).hasPrefix("enregistrer") }
        return saves.count == 1 ? saves[0] : nil
    }
    /// Dots or Skyglide's own mark, not the value itself.
    static func isCovered(_ v: String) -> Bool { let t = v.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty || t == Shield.gone || t.allSatisfy { "•●*·∙".contains($0) } }
}

extension HandWords {
    /// The name of the one variable a step sets, when everything about it says web settings and nothing says password, file, command or a new key to be made.
    static func keyName(_ s: HandStep) -> String? {
        guard s.command.isEmpty else { return nil }
        let told = s.values.filter { !$0.value.contains(mark) }.map(\.value).flatMap(HandKey.names) + s.values.map(\.name).flatMap(HandKey.names)
        let found = Set(told).isEmpty ? Set(HandKey.names(in: s.title + " . " + s.quote)) : Set(told)
        guard found.count == 1, let n = found.first else { return nil }
        // A value that stands there in the clear is no secret: the usual way does it.
        for v in s.values where v.value != n && (HandKey.valueNames.contains(fold(v.name)) || v.name == n) && !v.value.contains(mark) && !HandKey.isPlaceholder(v.value) { return nil }
        let all = [s.title, s.place, s.quote].joined(separator: " . ").replacingOccurrences(of: n, with: " ")
        guard has(all + " . " + s.values.map(\.name).joined(separator: " . "), ["environment variable", "environment variables", "env var", "env vars", "variable", "variables", "repository secret", "repository secrets", "actions secret", "vercel", "netlify", "supabase", "github", "gitlab", "render", "railway", "cloudflare", "heroku", "fly io"]) != nil else { return nil }
        guard has(all, deletes + ["buy", "purchase", "subscribe", "upgrade", "acheter", "achete", "achetez", "abonner", "file", "fichier", "env local", "env file", "fichier env", "terminal", "command line", "generate", "rotate", "regenerate", "genere", "generer", "password", "passcode", "passphrase", "mot de passe", "2fa", "one time", "recovery", "seed phrase", "card", "carte", "iban", "cvv", "touch id", "sign in", "log in"]) == nil else { return nil }
        return n
    }
}
