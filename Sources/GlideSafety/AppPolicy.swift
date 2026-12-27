import Foundation
import GlideKit

/// What the user decided for one app or one site.
public enum AppRule: String, Codable, Sendable, CaseIterable { case allow, ask, block }

enum Private {
    /// Owner only, atomically, never through a planted link.
    static func write(_ data: Data, to url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString)")
        guard fm.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        if rename(tmp.path, url.path) != 0 { try? fm.removeItem(at: tmp); throw CocoaError(.fileWriteUnknown) }
    }
}

public final class AppPolicy: @unchecked Sendable {
    private let lock = NSLock(), file: URL?
    private var rules: [String: AppRule] = [:]
    /// The saved rules could not be read. The user may have blocked something, so everything asks until they are set again.
    private var damaged = false
    /// The user's rule for every app without its own rule. `.ask` means once per app, through Gate.permit, then the normal checks.
    private var others = AppRule.allow
    public var otherApps: AppRule { get { lock.withLock { others } } set { lock.withLock { others = newValue } } }

    /// What the apps with a rule are called, by bundle identifier, since a request says "Slack" and not "com.tinyspeck.slackmacgap".
    private var titles: [String: String] = [:]
    public var names: [String: String] { get { lock.withLock { titles } } set { lock.withLock { titles = Dictionary(newValue.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { a, _ in a }) } } }

    public init(file: URL? = nil) {
        self.file = file
        guard let file, FileManager.default.fileExists(atPath: file.path) else { return }
        if let d = try? Data(contentsOf: file), let r = try? JSONDecoder().decode([String: AppRule].self, from: d) { rules = r } else { damaged = true }
    }
    /// `nil` goes back to the default. Key is a bundle identifier, or "site:example.com".
    public func set(_ rule: AppRule?, for key: String) throws {
        let d: Data = try lock.withLock { rules[key.lowercased()] = rule; damaged = false; return try JSONEncoder().encode(rules) }
        if let file { try Private.write(d, to: file) }
    }
    public func override(for key: String) -> AppRule? { lock.withLock { rules[key.lowercased()] } }
    public var all: [String: AppRule] { lock.withLock { rules } }

    /// True when the user has not yet said whether Skyglide may read and use this app.
    func needsPermission(_ app: AppRef) -> Bool {
        lock.withLock { others == .ask && rules[app.bundleID.lowercased()] == nil } && !AppPolicy.isProtected(app) && !AppPolicy.isVault(bundle: app.bundleID, name: app.name)
    }
    public func rule(for app: AppRef) -> AppRule {
        if AppPolicy.isProtected(app) { return .block }
        if let r = override(for: app.bundleID) { return r }
        // A user block by name also holds when only the name is known (openApp).
        if AppPolicy.isVault(bundle: app.bundleID, name: app.name) { return .block }
        return lock.withLock { damaged ? .ask : others == .block ? .block : .allow }
    }
    /// Never overridable: Skyglide's own windows (a task must not press its own Approve button) and macOS permission prompts.
    static func isProtected(_ app: AppRef) -> Bool {
        let b = app.bundleID.lowercased()
        if app.pid > 0 && app.pid == getpid() { return true }
        if let own = Bundle.main.bundleIdentifier, own.lowercased() == b { return true }
        if ["glide", "skyglide"].contains(Fold(app.name).text) { return true }
        return ["com.apple.securityagent", "com.apple.universalaccessauthwarn", "com.apple.coreservices.uiagent", "com.apple.localauthentication.uiagent", "com.apple.coreauthd", "com.apple.usernotificationcenter", "com.apple.tcc"].contains { b.hasPrefix($0) }
    }
    static let vaultBundles = ["com.1password", "com.agilebits", "com.apple.passwords", "com.apple.keychainaccess", "com.bitwarden", "com.lastpass", "com.dashlane", "org.keepassxc", "com.keepassium", "com.callpod.keepermac", "com.keepersecurity", "com.nordpass", "com.nordsec.nordpass", "me.proton.pass", "com.apple.wallet", "com.apple.passbook", "in.sinew.enpass", "com.siber.roboform", "com.markmcguill.strongbox", "com.stickypassword", "com.revolut", "com.paypal", "com.ledger", "io.trezor", "com.coinbase", "com.binance", "com.exodus", "com.kraken", "org.electrum", "com.wise", "com.transferwise", "de.number26", "com.n26", "com.qonto", "com.bnpparibas", "fr.boursorama", "fr.creditagricole", "com.yubico"]
    static let vaultNames: Set<String> = ["1password", "1password 7", "passwords", "mots de passe", "keychain access", "trousseaux d acces", "trousseau d acces", "acces au trousseau", "bitwarden", "lastpass", "dashlane", "keepassxc", "keepassium", "macpass", "keeper", "keeper password manager", "nordpass", "proton pass", "enpass", "roboform", "strongbox", "wallet", "cartes", "revolut", "paypal", "ledger live", "ledger wallet", "trezor suite", "coinbase", "binance", "exodus", "kraken", "electrum", "wise", "n26", "qonto", "boursobank", "boursorama", "bnp paribas", "mes comptes", "credit agricole", "ma banque", "societe generale", "la banque postale", "caisse d epargne", "credit mutuel", "lcl", "cic", "hello bank", "fortuneo", "monzo", "starling bank", "chase", "bank of america", "wells fargo", "yubico authenticator", "authy desktop"]
    static func isVault(bundle: String, name: String) -> Bool {
        let b = bundle.lowercased(), n = Fold(name).text, n2 = n.hasSuffix(" app") ? String(n.dropLast(4)) : n
        return vaultBundles.contains { b == $0 || b.hasPrefix($0 + ".") || b.hasPrefix($0 + "-") } || vaultNames.contains(n2)
    }

    // MARK: Browser windows
    static let vaultHosts = ["1password.com", "1password.eu", "1password.ca", "bitwarden.com", "bitwarden.eu", "lastpass.com", "dashlane.com", "passwords.google.com", "keepersecurity.com", "nordpass.com", "pass.proton.me", "enpass.io", "roboform.com", "paypal.com", "revolut.com", "wise.com", "n26.com", "boursobank.com", "boursorama.com", "credit-agricole.fr", "societegenerale.fr", "sg.fr", "labanquepostale.fr", "lcl.fr", "caisse-epargne.fr", "banquepopulaire.fr", "creditmutuel.fr", "cic.fr", "fortuneo.fr", "hellobank.fr", "monabanq.com", "qonto.com", "shine.fr", "lydia-app.com", "sumeria.eu", "chase.com", "bankofamerica.com", "wellsfargo.com", "citi.com", "capitalone.com", "monzo.com", "starlingbank.com", "coinbase.com", "binance.com", "kraken.com", "dashboard.stripe.com", "pay.google.com", "wallet.google.com"]
    static let vaultLabels: Set<String> = ["bnpparibas", "hsbc", "barclays", "lloydsbank", "natwest", "santander", "creditagricole"]
    static let vaultTitles: Set<String> = vaultNames.subtracting(["wise", "wallet", "chase", "keeper", "strongbox", "exodus", "cartes", "cic", "passwords", "mots de passe"]).union(["google password manager", "gestionnaire de mots de passe google", "1password web", "bitwarden web vault", "bitwarden web app", "lastpass vault", "my vault"])
    static let vaultPhrases = ["online banking", "internet banking", "banque en ligne", "espace client banque", "password vault", "coffre fort de mots de passe", "web vault"]

    static func isVaultHost(_ host: String) -> String? {
        let h = host.lowercased()
        if let m = vaultHosts.first(where: { h == $0 || h.hasSuffix("." + $0) }) { return m }
        return h.split(separator: ".").contains { vaultLabels.contains(String($0)) } ? h : nil
    }
    /// The reason a window must not be read or touched, or nil.
    public func blockedSite(in s: Snapshot) -> String? {
        guard Surface.isBrowser(s.app) || s.elements.contains(where: \.isWeb) else { return nil }
        if let own = Surface.ownAddress(s), BrowserPage.holdsPasswords(own) { return own }
        let host = Surface.host(of: s)
        if let host {
            if let r = siteRule(host) { return r == .block ? host : nil }
            if let v = isVaultHostName(host) { return v }
        }
        // A title is written by the page, so it can only add a block, never lift one. Whole segments only: "Revolut raises money" is news.
        let segments = s.window.components(separatedBy: CharacterSet(charactersIn: "|·•—–:")).flatMap { $0.components(separatedBy: " - ") }.map { Fold($0).text }
        if let hit = segments.first(where: { AppPolicy.vaultTitles.contains($0) }) { return hit }
        return Fold(s.window).hasAny(AppPolicy.vaultPhrases) ? s.window : nil
    }
    private func isVaultHostName(_ h: String) -> String? { AppPolicy.isVaultHost(h) }
    func siteRule(_ host: String) -> AppRule? {
        var parts = host.lowercased().split(separator: ".")
        while parts.count >= 2 { if let r = override(for: "site:" + parts.joined(separator: ".")) { return r }; parts.removeFirst() }
        return nil
    }
    func blocksHost(_ host: String) -> Bool { siteRule(host).map { $0 == .block } ?? (AppPolicy.isVaultHost(host) != nil) }
}
