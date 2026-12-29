import AppKit
import GlideKit
import SwiftUI

/// What a new person has to have before Skyglide can work: the right Mac, Claude Code, an API key of their own, and a yes to what it costs.
/// Only the public copy shows it. The facts are filled in by the app, this file decides nothing.
@MainActor @Observable public final class WelcomeModel {
    public enum Mac: Sendable, Equatable { case fine(String), intel, old(String) }
    public enum Program: Sendable, Equatable { case checking, missing, broken, stranger, works(String) }
    public enum Link: Sendable, Equatable { case idle, trying, works, failed(ClaudeTrouble) }
    public var mac: Mac
    public var program: Program = .checking
    public var hasKey = false
    public var link: Link = .idle
    /// The person's own Claude plan, connected with one button. Only in a copy that may offer it.
    public enum Sign: Sendable, Equatable { case idle, checking, installing, browser, works, failed(ClaudeTrouble); public var isBusy: Bool { [.checking, .installing, .browser].contains(self) } }
    public var canSignIn = false
    public var sign: Sign = .idle
    @ObservationIgnored public var onSignIn: () -> Void = {}
    @ObservationIgnored public var onSignOut: () -> Void = {}
    /// An open model on this Mac instead of Claude. Then no Claude Code, no key and no cost are needed.
    public var openModel = ""
    public var openModels: [String]?
    @ObservationIgnored public var onOpenModel: (String) -> Void = { _ in }
    @ObservationIgnored public var findModels: (() async -> [String]?)?
    /// Only used from the person's own Claude chats, which do the thinking. Then nothing here needs a key either.
    public var fromChats = false
    @ObservationIgnored public var onFromChats: (Bool) -> Void = { _ in }
    /// Why the last typed key was not kept.
    public var keyNote: KeyNote?
    public enum KeyNote: Sendable, Equatable { case typed(KeyCheck), notStored }
    /// True once the person has gone on to the permissions.
    public var passed = false
    @ObservationIgnored public var onCheck: () -> Void = {}
    @ObservationIgnored public var onChoose: (URL) -> Void = { _ in }
    @ObservationIgnored public var onKey: (String) -> Void = { _ in }
    @ObservationIgnored public var onForget: () -> Void = {}
    @ObservationIgnored public var onAgree: () -> Void = {}
    public init(mac: Mac) { self.mac = mac }

    enum Step: CaseIterable { case mac, program, key, cost }
    func done(_ s: Step) -> Bool { switch s {
        case .mac: if case .fine = mac { true } else { false }
        case .program: if case .works = program { true } else { needsNoKey }
        case .key: hasKey || needsNoKey
        case .cost: link == .works || needsNoKey
    } }
    private var needsNoKey: Bool { !openModel.isEmpty || fromChats || sign == .works }
    /// The one row that gets the main button.
    var next: Step? { Step.allCases.first { !done($0) } }
}

enum WelcomeLink {
    static let chats = URL(string: "https://github.com/zackfounder/skyglide#use-it-from-claude")!
    static let ollama = URL(string: "https://ollama.com/download")!
    static let program = URL(string: "https://code.claude.com/docs/en/setup")!, keys = URL(string: "https://platform.claude.com/keys/api-keys")!
    static let prices = URL(string: "https://platform.claude.com/docs/en/about-claude/pricing")!, limit = URL(string: "https://platform.claude.com/spending/spend-limits")!
}

/// Fixed sentences of the first page. Unlike the rest of the app, they have to name Claude and Anthropic.
enum WelcomeCopy: CaseIterable {
    case own, ownWhy, ownConnect, ownStop, ownChecking, ownInstalling, ownBrowser, ownWorks, chats, chatsWhy, chatsUse, chatsStop, chatsHow, open, openWhy, openNone, openGet, openUse, title, intro, mac, macFine, macIntel, macOld, program, programChecking, programMissing, programBroken, programStranger, programFine, get, choose, again
    case key, keyWhy, keyKept, keyField, keyGet, keySave, keyForget, keyEmpty, keyWrong, keyToken, keyAdmin, keyNotStored
    case cost, costOwn, costWhat, costPrices, prices, limit, agree, retry, trying, works, go, waiting, spentWhy, account, accountWhy, change
    var pair: (en: String, fr: String) { switch self {
        case .own: ("Connect your Claude", "Connecter votre Claude")
        case .ownWhy: ("One button. Anthropic’s page opens in your browser, you sign in there, and that is all. It uses your own Claude plan and its limits, without a key. If Claude Code is not on this Mac yet, Anthropic’s installer puts it there first. Skyglide never sees your password.",
                       "Un seul bouton. La page d’Anthropic s’ouvre dans votre navigateur, vous vous y connectez, et c’est tout. Skyglide utilise votre propre abonnement Claude et ses limites, sans clé. Si Claude Code n’est pas encore sur ce Mac, l’installateur d’Anthropic l’ajoute d’abord. Skyglide ne voit jamais votre mot de passe.")
        case .ownConnect: ("Connect", "Connecter")
        case .ownStop: ("Stop using it", "Ne plus l’utiliser")
        case .ownChecking: ("One moment.", "Un instant.")
        case .ownInstalling: ("Installing Claude Code from Anthropic. This can take a few minutes.", "Installation de Claude Code depuis Anthropic. Cela peut prendre quelques minutes.")
        case .ownBrowser: ("Sign in on the page that opened in your browser.", "Connectez-vous sur la page ouverte dans votre navigateur.")
        case .ownWorks: ("Connected. Claude answered.", "Connecté. Claude a répondu.")
        case .chats: ("Use it from Claude, without a key", "Depuis Claude, sans clé")
        case .chatsWhy: ("Ask in the Claude app or Claude Code, on your own Claude plan. Claude thinks, Skyglide looks, clicks and types. To talk to Skyglide itself, connect your Claude or use a key or an open model.",
                         "Demandez dans l’app Claude ou Claude Code, avec votre propre abonnement. Claude réfléchit, Skyglide regarde, clique et écrit. Pour parler à Skyglide lui-même, connectez votre Claude ou utilisez une clé ou un modèle ouvert.")
        case .chatsUse: ("Use it this way", "L’utiliser ainsi")
        case .chatsStop: ("Set up a key instead", "Plutôt utiliser une clé")
        case .chatsHow: ("Get the extension", "Obtenir l’extension")
        case .open: ("Or an open model", "Ou un modèle ouvert")
        case .openWhy: ("Runs on this Mac with Ollama. It is free and nothing is sent to Claude, but it is slower and makes more mistakes.", "Fonctionne sur ce Mac avec Ollama. C’est gratuit et rien n’est envoyé à Claude, mais c’est plus lent et il se trompe plus souvent.")
        case .openNone: ("No open model was found. Install Ollama, get a model in it, then check again.", "Aucun modèle ouvert trouvé. Installez Ollama, ajoutez-y un modèle, puis vérifiez.")
        case .openGet: ("Get Ollama", "Obtenir Ollama")
        case .openUse: ("Use Claude", "Utiliser Claude")
        case .title: ("Before you start", "Avant de commencer")
        case .intro: ("Skyglide thinks with Claude, an AI made by Anthropic. It uses your own Anthropic account. Skyglide is an independent app, not made or endorsed by Anthropic.",
                      "Skyglide réfléchit avec Claude, une IA d’Anthropic. Il utilise votre propre compte Anthropic. Skyglide est une app indépendante, ni créée ni approuvée par Anthropic.")
        case .mac: ("This Mac", "Ce Mac")
        case .macFine: ("%@. That works.", "%@. C’est bon.")
        case .macIntel: ("Skyglide needs a Mac with Apple silicon, such as M1 or later. This one has an Intel chip.", "Skyglide demande un Mac avec une puce Apple, M1 ou plus récente. Celui-ci a une puce Intel.")
        case .macOld: ("Skyglide needs macOS 14 or later. This Mac has %@. Open System Settings, General, Software Update.", "Skyglide demande macOS 14 ou plus récent. Ce Mac a %@. Ouvrez Réglages Système, Général, Mise à jour de logiciels.")
        case .program: ("Claude Code", "Claude Code")
        case .programChecking: ("Looking for it on this Mac.", "Recherche sur ce Mac.")
        case .programMissing: ("Anthropic’s free program that Skyglide talks to Claude with. It is not on this Mac yet. Install it from their page, then come back here.",
                               "Le programme gratuit d’Anthropic avec lequel Skyglide parle à Claude. Il n’est pas encore sur ce Mac. Installez-le depuis leur page, puis revenez ici.")
        case .programBroken: ("It is on this Mac but does not start. Install it again from Anthropic’s page.", "Il est sur ce Mac mais ne démarre pas. Réinstallez-le depuis la page d’Anthropic.")
        case .programStranger: ("The copy on this Mac is not signed by Anthropic, so Skyglide will not give it your key. Install it from Anthropic’s page.",
                                "La copie de ce Mac n’est pas signée par Anthropic, donc Skyglide ne lui donnera pas votre clé. Installez-le depuis la page d’Anthropic.")
        case .programFine: ("Version %@, signed by Anthropic.", "Version %@, signée par Anthropic.")
        case .get: ("Get Claude Code", "Obtenir Claude Code")
        case .choose: ("Choose the file", "Choisir le fichier")
        case .again: ("Check again", "Vérifier")
        case .key: ("Or an API key", "Ou une clé API")
        case .keyWhy: ("From your account in the Claude Console. It is billed by use, apart from a Claude plan. The key is kept in the Keychain of this Mac and used only to reach Claude.",
                       "Depuis votre compte dans la Claude Console. Elle est facturée à l’usage, à part d’un abonnement Claude. La clé reste dans le trousseau de ce Mac et sert seulement à joindre Claude.")
        case .keyKept: ("Kept in the Keychain of this Mac.", "Gardée dans le trousseau de ce Mac.")
        case .keyField: ("Paste your key", "Collez votre clé")
        case .keyGet: ("Get a key", "Obtenir une clé")
        case .keySave: ("Keep it", "Garder")
        case .keyForget: ("Remove", "Retirer")
        case .keyEmpty: ("Paste your key first.", "Collez d’abord votre clé.")
        case .keyWrong: ("This does not look like an API key. It starts with sk-ant- and has no spaces.", "Cela ne ressemble pas à une clé API. Elle commence par sk-ant- et n’a pas d’espace.")
        case .keyToken: ("This is a sign in token of a subscription, not an API key. Make a key in the Claude Console.", "C’est un jeton de connexion d’abonnement, pas une clé API. Créez une clé dans la Claude Console.")
        case .keyAdmin: ("This is an admin key, which can do too much. Make an ordinary API key.", "C’est une clé d’administration, trop puissante. Créez une clé API ordinaire.")
        case .keyNotStored: ("The Keychain did not accept the key. Unlock your Mac’s Keychain, then try again.", "Le trousseau n’a pas accepté la clé. Déverrouillez le trousseau de votre Mac, puis réessayez.")
        case .cost: ("What it costs", "Ce que cela coûte")
        case .costOwn: ("Anthropic bills your account for what Skyglide uses. Nothing is paid to Skyglide, and it sets no limit itself.", "Anthropic facture à votre compte ce que Skyglide utilise. Rien n’est payé à Skyglide, et il ne fixe pas de limite.")
        case .costWhat: ("It sends your request and the text of the window you use. It also makes small paid calls by itself: when it opens, to stay ready, while you speak, and to check risky steps.",
                         "Il envoie votre demande et le texte de la fenêtre utilisée. Il fait aussi de petits appels payants tout seul\u{202F}: à l’ouverture, pour rester prêt, pendant que vous parlez et pour vérifier les étapes à risque.")
        case .costPrices: ("In our test of 32 small tasks, one cost under 1 US cent on average. Pages and long tasks cost more. Anthropic’s prices on 26 December 2026, per million tokens in and out: quick steps $0.10 and $0.50, hard steps and pages $4 and $20. A web search is $0.01.",
                           "Dans notre test de 32 petites tâches, une tâche coûtait moins de 1 cent américain en moyenne. Les pages et les longues tâches coûtent plus. Prix d’Anthropic au 26 décembre 2026, par million de jetons lus et écrits\u{202F}: étapes rapides 0,10\u{00A0}$ et 0,50\u{00A0}$, étapes difficiles et pages 4\u{00A0}$ et 20\u{00A0}$. Une recherche web coûte 0,01\u{00A0}$.")
        case .prices: ("Today’s prices", "Prix du jour")
        case .limit: ("Set a limit", "Fixer une limite")
        case .agree: ("I agree, connect", "D’accord, connecter")
        case .retry: ("Try again", "Réessayer")
        case .trying: ("Asking Claude one short question. This is the first paid call.", "Une courte question à Claude. C’est le premier appel payant.")
        case .works: ("Connected. Claude answered.", "Connecté. Claude a répondu.")
        case .go: ("Continue", "Continuer")
        case .waiting: ("Finish the steps above first.", "Terminez d’abord les étapes ci-dessus.")
        case .spentWhy: ("An estimate at API prices. With a Claude plan nothing extra is billed, it counts toward your plan’s limit. With an API key, the Claude Console has the real amount.", "Une estimation aux prix de l’API. Avec un abonnement Claude, rien de plus n’est facturé, cela compte dans sa limite. Avec une clé API, le montant réel est dans la Claude Console.")
        case .account: ("Your Anthropic account", "Votre compte Anthropic")
        case .accountWhy: ("Your Claude plan or API key, and what it costs.", "Votre abonnement Claude ou clé API, et ce que cela coûte.")
        case .change: ("Open", "Ouvrir")
    } }
    func callAsFunction(_ l: Language) -> String { l == .en ? pair.en : pair.fr }
}

struct WelcomeView: View {
    let m: WelcomeModel, settings: GlideSettings
    /// Kept only until it is handed on.
    @State private var typed = ""
    @Environment(\.ink) private var ink
    var body: some View {
        let l = settings.values.language
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(WelcomeCopy.title(l)).font(.title).accessibilityAddTraits(.isHeader); Spacer()
                Choice(name: Copy.language(l), options: [(.en, "English"), (.fr, "Français")], value: Binding(get: { settings.values.language }, set: { settings.values.language = $0; settings.values.spokenLanguage = $0 }))
            }
            quiet(WelcomeCopy.intro(l)).padding(.top, Space.half).padding(.bottom, Space.one)
            row(.mac, WelcomeCopy.mac(l), macLine(l)) {}
            if m.canSignIn {
                row(.mac, WelcomeCopy.own(l), WelcomeCopy.ownWhy(l), note: signNote(l), good: m.sign.isBusy || m.sign == .works, lit: m.sign == .works) {
                    if m.sign == .works { Button(WelcomeCopy.ownStop(l)) { m.onSignOut() }.buttonStyle(QuietButton()) }
                    else { Button(WelcomeCopy.ownConnect(l)) { m.onSignIn() }.buttonStyle(QuietButton(main: true)).disabled(m.sign.isBusy || !m.done(.mac)) }
                }
            }
            row(.mac, WelcomeCopy.chats(l), WelcomeCopy.chatsWhy(l), lit: m.fromChats) {
                Button((m.fromChats ? WelcomeCopy.chatsStop : .chatsUse)(l)) { m.fromChats.toggle(); m.onFromChats(m.fromChats) }.buttonStyle(QuietButton())
                Button(WelcomeCopy.chatsHow(l)) { NSWorkspace.shared.open(WelcomeLink.chats) }.buttonStyle(QuietButton())
            }
            if !m.fromChats, m.sign != .works { openRow(l); if m.openModel.isEmpty { claudeRows(l) } }
            HStack(spacing: Space.two) {
                Button(WelcomeCopy.go(l)) { m.passed = true }.buttonStyle(QuietButton(main: m.next == nil)).disabled(m.next != nil)
                if m.next != nil { quiet(WelcomeCopy.waiting(l)) }
            }.padding(.top, Space.two)
        }
        .onDisappear { typed = "" }
        .task { m.openModels = await m.findModels?() }
    }
    private func openRow(_ l: Language) -> some View {
        let all = m.openModels ?? []
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: Space.two) {
                StatusRing(status: m.openModel.isEmpty ? .notAsked : .allowed)
                VStack(alignment: .leading, spacing: Space.one) {
                    VStack(alignment: .leading, spacing: 2) { Text(WelcomeCopy.open(l)).font(.strong13); quiet(WelcomeCopy.openWhy(l)) }.accessibilityElement(children: .combine)
                    if all.isEmpty {
                        quiet(WelcomeCopy.openNone(l))
                        Flow {
                            Button(WelcomeCopy.openGet(l)) { NSWorkspace.shared.open(WelcomeLink.ollama) }.buttonStyle(QuietButton())
                            Button(WelcomeCopy.again(l)) { Task { m.openModels = await m.findModels?() } }.buttonStyle(QuietButton())
                        }
                    } else {
                        Picker(WelcomeCopy.open(l), selection: Binding(get: { m.openModel }, set: { m.openModel = $0; m.onOpenModel($0) })) {
                            Text(WelcomeCopy.openUse(l)).tag("")
                            ForEach(all, id: \.self) { Text($0).tag($0) }
                        }.labelsHidden().pickerStyle(.menu).frame(width: 232).accessibilityLabel(WelcomeCopy.open(l))
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.vertical, 12)
            Rule()
        }
    }
    @ViewBuilder private func claudeRows(_ l: Language) -> some View {
            row(.program, WelcomeCopy.program(l), programLine(l)) {
                if m.program != .checking, !m.done(.program) {
                    Button(WelcomeCopy.get(l)) { NSWorkspace.shared.open(WelcomeLink.program) }.buttonStyle(QuietButton(main: m.next == .program && !m.canSignIn))
                    Button(WelcomeCopy.again(l)) { m.onCheck() }.buttonStyle(QuietButton())
                    Button(WelcomeCopy.choose(l)) { choose(l) }.buttonStyle(QuietButton())
                }
            }
            row(.key, WelcomeCopy.key(l), m.hasKey ? WelcomeCopy.keyKept(l) : WelcomeCopy.keyWhy(l), note: keyNote(l)) {
                if m.hasKey { Button(WelcomeCopy.keyForget(l)) { m.onForget() }.buttonStyle(QuietButton()).accessibilityLabel("\(WelcomeCopy.keyForget(l)), \(WelcomeCopy.key(l))") } else {
                    SecretField(label: WelcomeCopy.keyField(l), text: $typed, submit: keep).frame(width: 232)
                    Button(WelcomeCopy.keySave(l), action: keep).buttonStyle(QuietButton(main: m.next == .key && !m.canSignIn)).disabled(typed.isEmpty)
                    Button(WelcomeCopy.keyGet(l)) { NSWorkspace.shared.open(WelcomeLink.keys) }.buttonStyle(QuietButton())
                }
            }
            row(.cost, WelcomeCopy.cost(l), [WelcomeCopy.costOwn, .costWhat, .costPrices].map { $0(l) }.joined(separator: "\n"), note: linkNote(l), good: m.link == .works || m.link == .trying) {
                if m.link != .works { Button((m.link == .idle || m.link == .trying ? WelcomeCopy.agree : .retry)(l)) { m.onAgree() }.buttonStyle(QuietButton(main: m.next == .cost)).disabled(m.next != .cost || m.link == .trying) }
                Button(WelcomeCopy.prices(l)) { NSWorkspace.shared.open(WelcomeLink.prices) }.buttonStyle(QuietButton())
                Button(WelcomeCopy.limit(l)) { NSWorkspace.shared.open(WelcomeLink.limit) }.buttonStyle(QuietButton())
            }
    }
    private func signNote(_ l: Language) -> String? { switch m.sign {
        case .idle: nil; case .checking: WelcomeCopy.ownChecking(l); case .installing: WelcomeCopy.ownInstalling(l); case .browser: WelcomeCopy.ownBrowser(l); case .works: WelcomeCopy.ownWorks(l)
        case .failed(let t): t.title(l) + ". " + t.next(l)
    } }
    private func keep() { let k = typed; typed = ""; m.onKey(k) }
    private func quiet(_ t: String) -> some View { Text(t).font(.body13).foregroundStyle(ink.muted).fixedSize(horizontal: false, vertical: true) }
    private func row<B: View>(_ s: WelcomeModel.Step, _ title: String, _ why: String, note: String? = nil, good: Bool = false, lit: Bool? = nil, @ViewBuilder _ buttons: () -> B) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: Space.two) {
                StatusRing(status: lit ?? m.done(s) ? .allowed : .notAsked)
                VStack(alignment: .leading, spacing: Space.one) {
                    VStack(alignment: .leading, spacing: 2) { Text(title).font(.strong13); quiet(why) }
                        .accessibilityElement(children: .combine).accessibilityValue((lit ?? m.done(s) ? Copy.done : .notYet)(settings.values.language))
                    if let note { Text(note).font(good ? .body13 : .strong13).fixedSize(horizontal: false, vertical: true) }
                    Flow { buttons() }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.vertical, 12)
            Rule()
        }
    }
    private func macLine(_ l: Language) -> String { switch m.mac { case .fine(let s): String(format: WelcomeCopy.macFine(l), s); case .intel: WelcomeCopy.macIntel(l); case .old(let v): String(format: WelcomeCopy.macOld(l), v) } }
    private func programLine(_ l: Language) -> String { switch m.program {
        case .checking: WelcomeCopy.programChecking(l); case .missing: WelcomeCopy.programMissing(l); case .broken: WelcomeCopy.programBroken(l)
        case .stranger: WelcomeCopy.programStranger(l); case .works(let v): String(format: WelcomeCopy.programFine(l), v) } }
    private func keyNote(_ l: Language) -> String? { switch m.keyNote {
        case nil, .typed(.fine): nil
        case .notStored: WelcomeCopy.keyNotStored(l); case .typed(.empty): WelcomeCopy.keyEmpty(l); case .typed(.notAKey): WelcomeCopy.keyWrong(l)
        case .typed(.signInToken): WelcomeCopy.keyToken(l); case .typed(.adminKey): WelcomeCopy.keyAdmin(l) } }
    private func linkNote(_ l: Language) -> String? { switch m.link { case .idle: nil; case .trying: WelcomeCopy.trying(l); case .works: WelcomeCopy.works(l); case .failed(let t): t.title(l) + ". " + t.next(l) } }
    private func choose(_ l: Language) {
        let p = NSOpenPanel(); p.canChooseFiles = true; p.showsHiddenFiles = true; p.resolvesAliases = false; p.directoryURL = URL(fileURLWithPath: NSHomeDirectory()); p.prompt = WelcomeCopy.choose(l)
        if p.runModal() == .OK, let u = p.url { m.onChoose(u) }
    }
}

/// Dots only. macOS keeps other apps from reading the keys while it is in use.
private struct SecretField: View {
    let label: String
    @Binding var text: String
    let submit: () -> Void
    @FocusState private var focused: Bool
    @Environment(\.ink) private var ink
    var body: some View {
        SecureField(label, text: $text, prompt: Text(label).foregroundStyle(ink.muted)).labelsHidden()
            .textFieldStyle(.plain).font(.body13).foregroundStyle(ink.text).tint(ink.accent).padding(.horizontal, 10).frame(height: 32).focused($focused).onSubmit(submit)
            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(ink.surface))
            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(focused ? ink.text : ink.edge, lineWidth: focused ? 2 : 1))
            .accessibilityLabel(label)
    }
}
