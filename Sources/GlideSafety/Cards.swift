import CryptoKit
import Foundation
import GlideKit

/// Builds the question from what is really on screen. Nothing here comes from the model except the action itself.
struct CardBuilder {
    let files: FilePolicy

    static func label(_ e: ScreenElement, fr: Bool) -> String {
        let t = Fold.visible(e.label).trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? (fr ? "Champ sans nom" : "Unnamed field") : String(t.prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: ": "))
    }
    /// Verbatim. Long text keeps its start and its end, and says how much is between.
    static func body(_ v: String, fr: Bool) -> (String, Bool) {
        let s = v          // `row` makes hidden characters visible, and warns about them
        guard s.count > 1200 else { return (s, false) }
        return ("\(s.prefix(800))\n[\(s.count - 1100) \(fr ? "caractères non affichés" : "characters not shown")]\n\(s.suffix(300))", true)
    }
    static let recipients = ["to", "a", "cc", "bcc", "cci", "destinataire", "destinataires", "recipients", "to recipients"]
    static let attachment = Secrets.regex("[^\\n/]{1,120}\\.(pdf|docx?|xlsx?|pptx?|csv|zip|png|jpe?g|heic|mov|mp4|key|pages|numbers|txt|md|json|dmg|pkg|p12|pem|sqlite|env)\\b", .caseInsensitive)

    func build(_ action: Action, app: AppRef?, snap: Snapshot?, category: RiskCategory, warnings: [String], request: Request) -> ApprovalCard {
        let fr = request.language == .fr
        func say(_ en: String, _ f: String) -> String { fr ? f : en }
        var rows: [ApprovalCard.Row] = [], why = warnings.map { fr ? French.warnings[$0] ?? Commands.words[$0] ?? $0 : $0 }
        func row(_ l: String, _ v: String, multi: Bool = false) {
            rows.append(.init(l, Fold.visible(v, multiline: multi)))
            if Fold(v).deceptive { why.append(say("Hidden or look-alike characters in: \(l).", "Caractères cachés ou trompeurs dans : \(l).")) }
        }
        let target: ScreenElement? = action.element.flatMap { id in snap?.elements.first { $0.id == id } }
        if let app { row("App", app.name) }
        if let snap {
            let s = Surface(app: snap.app, snap: snap)
            if let h = s.host { row("Site", h) }
            row(say("Window", "Fenêtre"), snap.window)
            if [.send, .post, .pay, .submit, .unknown, .account].contains(category) {
                let fields = snap.elements.filter { Surface.editable.contains($0.axRole) && !Surface.isAddressBar($0) && !Surface.isSearch($0) }
                var people = 0
                for e in fields.prefix(14) {
                    let v = e.value ?? "", name = Fold(e.label).text, isTo = CardBuilder.recipients.contains(name)
                    if v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                    if Secrets.isSecureField(role: e.axRole, label: e.label) || !PublicRecord.isPublic(v) && Secrets.find(in: v) != nil {
                        rows.append(.init(CardBuilder.label(e, fr: fr), say("Hidden: looks like a password, card or key", "Masqué : ressemble à un mot de passe, une carte ou une clé")))
                        why.append(say("This includes something that looks like a password, card or key.", "Ceci contient quelque chose qui ressemble à un mot de passe, une carte ou une clé.")); continue
                    }
                    let (t, cut) = CardBuilder.body(v, fr: fr)
                    row(CardBuilder.label(e, fr: fr), t, multi: true)
                    if cut { why.append(say("The text is long. Only part is shown.", "Le texte est long. Seule une partie est affichée.")) }
                    if isTo {
                        people += max(1, v.filter { $0 == "@" }.count)
                        if ["bcc", "cci"].contains(name) { why.append(say("Someone is in blind copy.", "Quelqu'un est en copie cachée.")) }
                    }
                }
                if fields.count > 14 { why.append(say("\(fields.count - 14) more fields are not shown.", "\(fields.count - 14) autres champs ne sont pas affichés.")) }
                if people > 3 { why.append(say("This goes to \(people) people.", "Ceci part à \(people) personnes.")) }
                if category == .send, s.mail, people == 0 { why.append(say("Skyglide could not read who this goes to.", "Skyglide n'a pas pu lire à qui ceci est envoyé.")) }
            }
            if [.send, .post, .submit].contains(category) {
                let names = CardBuilder.attachments(snap)
                if !names.isEmpty { row(say("Files", "Fichiers"), names.prefix(8).joined(separator: ", ") + (names.count > 8 ? " (+\(names.count - 8))" : "")) }
                if names.contains(where: { n in [".env", ".pem", ".p12", ".sqlite", ".key"].contains { n.lowercased().hasSuffix($0) } }) { why.append(say("A file here may contain private keys or data.", "Un fichier peut contenir des clés ou des données privées.")) }
            }
            if category == .pay {
                let p = CardBuilder.prices(snap)
                if p.isEmpty { why.append(say("Skyglide could not read a price.", "Skyglide n'a pas pu lire de prix.")) }
                for (l, v) in p.prefix(6) { row(l.isEmpty ? say("Price", "Prix") : l, v) }
                if p.count > 6 { why.append(say("There are more prices on this page.", "Il y a d'autres prix sur cette page.")) }
            }
            if [.delete, .install, .account, .settings, .unknown].contains(category), let target {
                let around = Surface.near(target, in: snap).filter { !Surface.editable.contains($0.axRole) }.map { $0.label.isEmpty ? $0.value ?? "" : $0.label }.filter { !$0.isEmpty && $0.count < 300 }
                if !around.isEmpty { row(say("Around it", "Autour"), around.prefix(4).joined(separator: " / ")) }
                if let on = target.isOn { row(say("Now", "Actuellement"), on ? say("On", "Activé") : say("Off", "Désactivé")) }
            }
        }
        let shell = category == .command && snap.map({ Commands.isShell($0.app) }) ?? false ? Commands.title(action, fr: fr) : nil
        if let t = target {
            if category == .command, snap.map({ Commands.isShell($0.app) }) ?? false { let l = Commands.last(snap); if !l.isEmpty { row(say("On the line", "Sur la ligne"), String(l.suffix(200))) } }
            else { row(say(Surface.editable.contains(t.axRole) ? "Field" : "Button", Surface.editable.contains(t.axRole) ? "Champ" : "Bouton"), t.said.isEmpty ? say("No label", "Sans nom") : t.said) }
        }
        switch action {
        case .setText(_, let t), .appendText(_, let t): row(shell == nil ? say("Text to write", "Texte à écrire") : say("Command", "Commande"), CardBuilder.body(t, fr: fr).0, multi: true)
        case .replaceText(_, let a, let b): row(say("Replace", "Remplacer"), a, multi: true); row(say("With", "Par"), b, multi: true)
        case .key(let k): if shell != nil { row(say("On the line", "Sur la ligne"), String(Commands.last(snap).suffix(600))) }; row(say("Shortcut", "Raccourci"), k)
        case .menu(let p): row("Menu", p.joined(separator: " > "))
        case .point(let t):
            func read(_ s: Pointing.Spot) -> String { s.words.isEmpty ? say("No words there", "Aucun mot à cet endroit") : s.words.prefix(3).map { String($0.prefix(120)) }.joined(separator: " / ") }
            if t.kind == .drag, let a = t.ends.first, let b = t.ends.last { row(say("From", "De"), read(a)); row(say("To", "Vers"), read(b)) }
            else if let s = t.ends.first { row(say("Place", "Endroit"), read(s)); if !s.near.isEmpty { row(say("Around it", "Autour"), s.near.prefix(4).joined(separator: " / ")) } }
            if !t.what.isEmpty { row(say("Skyglide's guess", "Supposition de Skyglide"), t.what) }
        case .openLink(let u, let app): row(say("Address", "Adresse"), u); if let h = URLComponents(string: u)?.host { row("Site", h) }; row("App", app)
        case .openURL(let u): row(say("Address", "Adresse"), u); if let h = URLComponents(string: u)?.host { row("Site", h) }
        case .openApp(let n), .switchTo(let n), .openSettings(let n): row("App", n)
        case .moveFiles(let p, let a, let b):
            let n = files.resolve(a).map { files.matches(p, in: $0.path) } ?? []
            row(say("Files", "Fichiers"), n.isEmpty ? p : n.prefix(8).joined(separator: ", ") + (n.count > 8 ? " (+\(n.count - 8))" : ""))
            row(say("From", "De"), files.resolve(a)?.path ?? a); row(say("To", "Vers"), files.resolve(b)?.path ?? b)
        case .newFolder(let p): row(say("Folder", "Dossier"), files.resolve(p)?.path ?? p)
        case .trash(let p): row(say("File", "Fichier"), files.resolve(p, item: true)?.path ?? p)
        default: break
        }
        if case .routine(let n) = request.origin { row("Routine", n) }
        if case .chat(let c) = request.origin { row(say("Asked by", "Demandé par"), c); why.append(say("This was asked by a chat, not by your voice.", "Ceci vient d'un chat, pas de votre voix.")) }
        let (title, yes) = shell ?? CardBuilder.words(category, fr: fr)
        var seen = Set<String>(); let unique = why.filter { seen.insert($0).inserted }
        return ApprovalCard(title: title, rows: rows, warning: unique.isEmpty ? nil : unique.joined(separator: " "), confirm: yes, refuse: say("Do not do it", "Ne pas le faire"))
    }

    /// An attachment is shown as its name, perhaps with its size. A sentence that mentions a file is not one.
    static func fileNames(_ label: String) -> [String] {
        Secrets.hits(attachment, label).filter { hit in
            let name = hit.trimmingCharacters(in: .whitespaces)
            let rest = label.replacingOccurrences(of: hit, with: " ").split { !$0.isLetter && !$0.isNumber }
            return !name.contains(where: { "`\"“”«»(){}<>=".contains($0) }) && name.split(separator: " ").count <= 12 && rest.count <= 8
        }
    }
    static func attachments(_ s: Snapshot) -> [String] {
        var seen = Set<String>()
        return s.elements.filter { !Surface.editable.contains($0.axRole) }.flatMap { fileNames($0.label) }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { seen.insert($0).inserted }
    }
    /// Totals first.
    static func prices(_ s: Snapshot) -> [(String, String)] {
        var out: [(String, String)] = [], seen = Set<String>()
        func add(_ label: String, _ line: String) {
            for p in Secrets.hits(Surface.price, line) { let v = p.trimmingCharacters(in: .whitespaces); if seen.insert(label + v).inserted { out.append((label, v)) } }
        }
        for e in s.elements where !Surface.editable.contains(e.axRole) {
            let line = e.label + " " + (e.value ?? ""); let name = line.replacingOccurrences(of: Secrets.hits(Surface.price, line).first ?? "\u{0}", with: "").trimmingCharacters(in: CharacterSet(charactersIn: " :"))
            add(String(Fold.visible(name).prefix(40)), line)
        }
        for l in s.text.split(separator: "\n") where out.count < 40 {
            let found = Secrets.hits(Surface.price, String(l)); if found.isEmpty || found.allSatisfy({ f in out.contains { $0.1 == f.trimmingCharacters(in: .whitespaces) } }) { continue }
            add(String(Fold.visible(l.replacingOccurrences(of: found[0], with: "")).trimmingCharacters(in: CharacterSet(charactersIn: " :")).prefix(40)), String(l))
        }
        return out.filter { Fold($0.0).has("total") } + out.filter { !Fold($0.0).has("total") }
    }
    static func words(_ c: RiskCategory, fr: Bool) -> (String, String) {
        switch c {
        case .send: return fr ? ("Envoyer ceci ?", "Envoyer") : ("Send this?", "Send")
        case .post: return fr ? ("Publier ceci ?", "Publier") : ("Publish this?", "Publish")
        case .pay: return fr ? ("Payer ou commander ?", "Payer") : ("Pay or order this?", "Pay")
        case .delete: return fr ? ("Supprimer ceci ?", "Supprimer") : ("Delete this?", "Delete")
        case .install: return fr ? ("Installer ou télécharger ?", "Installer") : ("Install or download this?", "Install")
        case .submit: return fr ? ("Valider ceci ?", "Valider") : ("Submit this?", "Submit")
        case .account: return fr ? ("Changer votre compte ou votre session ?", "Changer") : ("Change your account or session?", "Change it")
        case .settings: return fr ? ("Changer ce réglage ?", "Changer") : ("Change this setting?", "Change it")
        case .files: return fr ? ("Déplacer ces fichiers ?", "Déplacer") : ("Change these files?", "Do it")
        case .link: return fr ? ("Ouvrir ce lien ?", "Ouvrir") : ("Open this link?", "Open")
        case .command: return fr ? ("Agir dans cette app de commandes ?", "Autoriser") : ("Act in this command app?", "Allow")
        case .unknown: return fr ? ("Skyglide n'est pas sûr. Continuer ?", "Continuer") : ("Skyglide is not sure. Go ahead?", "Go ahead")
        }
    }

    /// Everything the user's yes is about. Element numbers are left out: they change when a list moves.
    func fingerprint(_ action: Action, app: AppRef?, snap: Snapshot?, card: ApprovalCard) -> String {
        var parts: [String] = [action.shape, app.map { "\($0.bundleID)|\($0.pid)" } ?? "-", card.title, card.warning ?? ""]
        // An unread counter in the title may move while the card is open.
        for r in card.rows { parts.append(r.label + "=" + (r.value == Fold.visible(snap?.window ?? "\u{0}") ? r.value.replacingOccurrences(of: "\\(\\d+\\+?\\)", with: "", options: .regularExpression) : r.value)) }
        if let snap {
            if let id = action.element, let t = snap.elements.first(where: { $0.id == id }) {
                parts.append(CardBuilder.identity(t) + "|" + (t.value ?? "") + "|\(String(describing: t.isOn))")
                if snap.elements.filter({ CardBuilder.identity($0) == CardBuilder.identity(t) }).count > 1 { parts += Surface.near(t, in: snap).map(CardBuilder.identity) }
            }
            for e in snap.elements where Surface.editable.contains(e.axRole) { parts.append(CardBuilder.identity(e) + "=" + (e.value ?? "")) }
            parts += CardBuilder.attachments(snap)
            parts += CardBuilder.prices(snap).map { $0.0 + $0.1 }
        }
        switch action {
        case .trash(let p): parts.append(files.facts(p, item: true))
        case .newFolder(let p): parts.append(files.facts(p))
        case .moveFiles(let p, let a, let b):
            parts += [files.facts(a), files.facts(b)]
            if let d = files.resolve(a)?.path { parts += files.matches(p, in: d).map { files.facts(d + "/" + $0, item: true) } }
        default: break
        }
        var h = SHA256(); for p in parts { h.update(data: Data("\(p.utf8.count):".utf8)); h.update(data: Data(p.utf8)) }
        return h.finalize().map { String(format: "%02x", $0) }.joined()
    }
    static func identity(_ e: ScreenElement) -> String { "\(e.axRole)|\(e.label)|\(e.isWeb)" }
}

extension Action {
    var element: Int? {
        switch self {
        case .press(let i), .setText(let i, _), .appendText(let i, _), .replaceText(let i, _, _): return i
        case .scroll(let i, _): return i
        default: return nil
        }
    }
    func moved(to i: Int) -> Action {
        switch self {
        case .press: return .press(element: i)
        case .setText(_, let t): return .setText(element: i, t)
        case .appendText(_, let t): return .appendText(element: i, t)
        case .replaceText(_, let a, let b): return .replaceText(element: i, old: a, new: b)
        case .scroll(_, let l): return .scroll(element: i, lines: l)
        default: return self
        }
    }
    var kind: String { String(describing: self).split(separator: "(").first.map(String.init) ?? "action" }
    /// The action without its element number.
    var shape: String { String(reflecting: element == nil ? self : moved(to: 0)) }
}

enum French {
    static let warnings: [String: String] = [
        RiskAssessor.guess: "Skyglide l'a reconnu seulement à son apparence.",
        RiskAssessor.beside: "C'est juste à côté de quelque chose qui demande votre accord.",
        RiskAssessor.hidden: "Ce libellé contient des caractères cachés ou trompeurs.",
        "This button has no label. Skyglide cannot tell what it does.": "Ce bouton n'a pas de nom. Skyglide ne sait pas ce qu'il fait.",
        "This text contains hidden or look-alike characters.": "Ce texte contient des caractères cachés ou trompeurs.",
        "This contains details Skyglide read in another app.": "Ceci contient des informations lues dans une autre app.",
        "This link opens another app.": "Ce lien ouvre une autre app.",
        "This site is not encrypted.": "Ce site n'est pas chiffré.",
        "This address points to a device, not a website.": "Cette adresse mène à un appareil, pas à un site.",
        "Unusual port.": "Port inhabituel.",
        "The site name uses look-alike letters.": "Le nom du site utilise des lettres trompeuses.",
        "The site name may carry information from your screen.": "Le nom du site peut transporter des informations de votre écran.",
        "The address may carry information from your screen.": "L'adresse peut transporter des informations de votre écran.",
        "The address uses look-alike letters.": "L'adresse utilise des lettres trompeuses.",
        "This downloads a file.": "Ceci télécharge un fichier.",
        "This address may do something, not only open a page.": "Cette adresse peut faire une action, pas seulement ouvrir une page.",
        "This is outside your usual folders.": "C'est en dehors de vos dossiers habituels.",
        "A file name contains hidden characters.": "Un nom de fichier contient des caractères cachés.",
        "This file name contains hidden characters.": "Ce nom de fichier contient des caractères cachés.",
        "A file with the same name is already there.": "Un fichier du même nom existe déjà.",
    ]
}
