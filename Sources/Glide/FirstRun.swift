import Foundation
import GlideBrain
import GlideKit
import GlideUI

/// Decides whether Claude may be started at all, and fills the first page for a new person.
/// The maker's own copy passes straight through: signed in Claude Code, no key, no page.
@MainActor final class FirstRun {
    /// Raise it when the notice about cost changes, and everybody is asked again.
    static let notice = 1
    struct Saved: Codable, Equatable { var agreed = 0, program: String?, chats: Bool?, signedIn: Bool? }
    let isPublic: Bool, welcome: WelcomeModel?
    private let file: URL, store: KeyStore, access: ClaudeAccess, places: @Sendable () -> [String], trusted: @Sendable (String) -> Bool
    private(set) var saved = Saved()
    private var key: String?, checking = false
    /// Opens the connection. Nil when Claude answered.
    var connect: () async -> ClaudeTrouble? = { .unknown }
    /// The key is gone or new: whatever runs with the old one has to end.
    var disconnect: () async -> Void = {}

    init(edition: Edition = .current, folder: URL, store: KeyStore? = nil, access: ClaudeAccess = .shared, mac: WelcomeModel.Mac = Machine.now,
         places: @escaping @Sendable () -> [String] = { ClaudeProgram.places() }, trusted: @escaping @Sendable (String) -> Bool = { ClaudeProgram.isAnthropics($0) }) {
        isPublic = edition.isPublic; file = folder.appendingPathComponent("first-run.json"); self.store = store ?? KeychainKeyStore(); self.access = access; self.places = places; self.trusted = trusted
        welcome = isPublic ? WelcomeModel(mac: mac) : nil
        guard let w = welcome else { return }
        if let d = try? Data(contentsOf: file), let s = try? JSONDecoder().decode(Saved.self, from: d) { saved = s }
        canSignIn = edition.canSignIn; signIn = ClaudeSignIn(find: { ClaudeProgram.find(places: places()) }, trusted: trusted)
        key = self.store.read(); w.hasKey = key != nil; w.fromChats = saved.chats == true; w.canSignIn = canSignIn; if signedIn { w.sign = .works }; w.passed = agreed || w.fromChats || signedIn; push()
        w.onSignIn = { [weak self] in Task { await self?.connectOwn() } }; w.onSignOut = { [weak self] in Task { await self?.leaveOwn() } }
        w.onFromChats = { [weak self] on in guard let self else { return }; self.saved.chats = on ? true : nil; self.keep() }
        w.onCheck = { [weak self] in Task { await self?.check() } }
        w.onChoose = { [weak self] u in guard let self else { return }; self.saved.program = u.path; self.keep(); self.push(); Task { await self.check() } }
        w.onKey = { [weak self] k in Task { await self?.take(k) } }
        w.onForget = { [weak self] in Task { await self?.forget() } }
        w.onAgree = { [weak self] in Task { await self?.agree() } }
    }
    /// An open model on this Mac was chosen. It costs nothing and sends nothing, so there is nothing to agree to.
    var open: () -> Bool = { LocalModels.shared.model != nil }
    /// The person's own Claude, connected by Anthropic's sign in. Never in a copy that may not offer it, whatever an old file says.
    private var signedIn: Bool { canSignIn && saved.signedIn == true }
    private var canSignIn = false
    var signIn = ClaudeSignIn(find: { nil }, trusted: { _ in false })
    func connectOwn() async {
        guard let w = welcome, canSignIn, case .fine = w.mac, !w.sign.isBusy else { return }
        w.sign = .checking
        if let bad = await signIn.connect({ s in Task { @MainActor in if w.sign.isBusy { w.sign = s == .installing ? .installing : .browser } } }) { w.sign = .failed(bad == .stranger ? .strangeProgram : bad == .notInstalled ? .noProgram : .notSignedIn); return }
        await disconnect(); saved.signedIn = true; keep(); push()
        let bad = await connect(); if let bad { saved.signedIn = nil; keep(); push(); w.sign = .failed(bad) } else { w.sign = .works; w.link = .works }
    }
    /// Skyglide stops using it. Claude Code stays signed in, for that is the person's own.
    func leaveOwn() async { guard let w = welcome else { return }; saved.signedIn = nil; keep(); push(); w.sign = .idle; w.link = .idle; w.passed = false; await disconnect() }
    private var agreed: Bool { key != nil && saved.agreed == Self.notice }
    /// Nothing that could cost money starts before this is true.
    var mayStart: Bool { !isPublic || agreed || signedIn || open() }
    /// The person's own Claude chats do the thinking. Skyglide itself then asks no model anything.
    var onlyChats: Bool { isPublic && saved.chats == true }
    /// Why nothing runs yet.
    var trouble: ClaudeTrouble? { !isPublic || signedIn || open() ? nil : key == nil ? .noKey : agreed ? nil : .notAgreed }

    func check() async {
        guard let w = welcome, !checking else { return }
        checking = true; defer { checking = false }
        let path = ClaudeProgram.find(chosen: saved.program, places: places())
        let now: WelcomeModel.Program = switch await ClaudeProgram.check(path, trusted: trusted) { case .missing: .missing; case .broken: .broken; case .stranger: .stranger; case .works(let v): .works(v) }
        if w.program != now { w.program = now }
    }
    func take(_ typed: String) async {
        guard let w = welcome else { return }
        guard case .fine(let k) = KeyCheck(typed) else { w.keyNote = .typed(KeyCheck(typed)); return }
        do { try store.save(k) } catch { w.keyNote = .notStored; return }
        // A new key is a new account to bill, so the question about cost comes again.
        key = k; saved.agreed = 0; keep(); push(); w.keyNote = nil; w.hasKey = true; w.link = .idle; w.passed = false
        await disconnect()
    }
    func forget() async {
        guard let w = welcome else { return }
        do { try store.remove() } catch { w.keyNote = .notStored; return }
        key = nil; saved.agreed = 0; keep(); push(); w.keyNote = nil; w.hasKey = false; w.link = .idle; w.passed = false
        await disconnect()
    }
    /// The button under the prices. The first paid call is made here, and only here for the first time.
    func agree() async {
        guard let w = welcome, key != nil, case .fine = w.mac, case .works = w.program, w.link != .trying else { return }
        saved.agreed = Self.notice; keep(); push(); w.link = .trying
        let bad = await connect()
        if w.link == .trying { w.link = bad.map { .failed($0) } ?? .works }
    }
    private func push() { access.set(key: key, agreed: agreed, program: saved.program, signedIn: signedIn) }
    private func keep() { if let d = try? JSONEncoder().encode(saved) { try? d.write(to: file, options: .atomic) } }
}

enum Machine {
    static var now: WelcomeModel.Mac {
        var chip: Int32 = 0, n = MemoryLayout<Int32>.size
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return judge(apple: sysctlbyname("hw.optional.arm64", &chip, &n, nil, 0) == 0 && chip == 1, major: v.majorVersion, minor: v.minorVersion)
    }
    static func judge(apple: Bool, major: Int, minor: Int) -> WelcomeModel.Mac { !apple ? .intel : major < 14 ? .old("macOS \(major).\(minor)") : .fine("Apple silicon, macOS \(major).\(minor)") }
}
