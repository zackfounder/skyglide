import Foundation
import GlideKit

/// What the user wrote about themselves on the Knowledge page. On this Mac, for this user only, in no backup. Every line can be seen, changed and deleted.
public final class AboutMe: @unchecked Sendable {
    public static let most = 60, longest = 300
    private let folder: URL, lock = NSLock(), looksSecret: @Sendable (String) -> Bool
    private var file: URL { folder.appendingPathComponent("about.json") }
    private var all: [AboutItem] = []
    init(folder: URL, looksSecret: @escaping @Sendable (String) -> Bool) {
        self.folder = folder; self.looksSecret = looksSecret
        guard let d = try? Data(contentsOf: file) else { return }
        if let i = try? JSONDecoder().decode([AboutItem].self, from: d) { all = i.filter { refusal($0.text) == nil } }
        else { try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("damaged-\(Int(Date().timeIntervalSince1970))")) }
    }
    public var items: [AboutItem] { lock.withLock { all.sorted { AboutKind.allCases.firstIndex(of: $0.kind)! < AboutKind.allCases.firstIndex(of: $1.kind)! } } }

    /// The same rules as for "remember that".
    func refusal(_ s: String) -> AboutRefusal? {
        if looksSecret(s) || MemoryRules.isSecret(s) { return .secret }
        if MemoryRules.isOrder(s) || KnowledgeRules.isPlanted(s) { return .order }
        return s.count > Self.longest ? .long : nil
    }
    static func tidy(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    /// One answer replaces the one before it, where there can only be one. Empty text takes it away.
    @discardableResult public func set(_ kind: AboutKind, _ raw: String, id: UUID? = nil) -> Result<Void, AboutRefusal> {
        let t = Self.tidy(raw); if let no = refusal(t) { return .failure(no) }
        return change { all in
            if let i = all.firstIndex(where: { id != nil ? $0.id == id : kind.isSingle && $0.kind == kind }) { if t.isEmpty { all.remove(at: i) } else { all[i].text = t } }
            else if !t.isEmpty, !all.contains(where: { $0.kind == kind && $0.text == t }), all.count < Self.most { all.append(AboutItem(kind: kind, text: t)) }
        }
    }
    @discardableResult public func remove(_ id: UUID) -> Result<Void, AboutRefusal> { change { $0.removeAll { $0.id == id } } }
    func removeAll() {
        lock.withLock { let fm = FileManager.default; for n in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] where n.contains("about.json") { try? fm.removeItem(at: folder.appendingPathComponent(n)) }; all = [] }
    }
    private func change(_ f: (inout [AboutItem]) -> Void) -> Result<Void, AboutRefusal> {
        lock.withLock {
            var next = all; f(&next); guard next != all else { return .success(()) }
            guard KnowledgeIndex.privateFolder(folder), let d = try? JSONEncoder().encode(next) else { return .failure(.disk) }
            let fm = FileManager.default, tmp = folder.appendingPathComponent(".about.json.\(UUID().uuidString)")
            guard fm.createFile(atPath: tmp.path, contents: d, attributes: [.posixPermissions: 0o600]) else { return .failure(.disk) }
            if rename(tmp.path, file.path) != 0 { try? fm.removeItem(at: tmp); return .failure(.disk) }
            all = next; return .success(())
        }
    }

    // MARK: Using it
    static let labels: [AboutKind: (String, String)] = [.name: ("Name", "Nom"), .email: ("Email", "Adresse mail"), .phone: ("Phone", "Téléphone"), .address: ("Address", "Adresse"), .languages: ("Languages", "Langues"), .work: ("School or work", "École ou travail"), .people: ("Person", "Personne"), .preferences: ("Preference", "Préférence"), .other: ("Also", "Aussi")]
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let asks: [(AboutKind, NSRegularExpression)] = [
        (.name, rx("\\bmy (?:full |first |last )?name\\b|\\bmon (?:pre)?nom\\b|who am i|qui suis je")), (.email, rx("\\b(?:my|mon|ma) (?:e ?mail|mail|courriel|adresse (?:e ?)?mail)\\b")),
        (.phone, rx("\\b(?:my|mon) (?:phone|mobile|telephone|numero)\\b")), (.address, rx("\\b(?:my|mon) (?:home )?(?:address|adresse)\\b|\\bwhere (?:do )?i live\\b|\\bou j'habite\\b|\\bmy (?:home|place)\\b|\\bchez moi\\b|\\bdeliver\\w*|\\blivr\\w+")),
        (.languages, rx("\\b(?:languages? i speak|my languages?|mes langues|langues? que je parle)\\b")), (.work, rx("\\b(?:my (?:job|work|school|company|office)|mon (?:travail|ecole|entreprise|bureau)|ma (?:societe|classe)|where i work)\\b")),
    ]
    /// The kinds a request plainly asks for.
    static func asked(_ request: String) -> Set<AboutKind> { let f = KnowledgeWords.fold(request); return Set(asks.filter { KnowledgeWords.has($0.1, f) }.map(\.0)) }
    static let forForms: Set<AboutKind> = [.name, .email, .phone, .address, .languages], forWriting: Set<AboutKind> = [.name, .languages, .preferences]
    /// The few lines a request can use, most telling first.
    func fitting(_ request: String) -> [AboutItem] {
        let all = items; guard !all.isEmpty else { return [] }
        var kinds = Self.asked(request); if KnowledgeWords.isForm(request) { kinds.formUnion(Self.forForms) }; if KnowledgeWords.isWriting(request) { kinds.formUnion(Self.forWriting) }
        let want = MemoryTopic.words(request), topics = MemoryTopic.about(request), more = Set(KnowledgeWords.wanted(request))
        return all.filter { i in
            if kinds.contains(i.kind) { return true }
            guard !i.kind.isSingle else { return false }
            return !want.isDisjoint(with: MemoryTopic.words(i.text)) || !topics.isDisjoint(with: MemoryTopic.about(i.text)) || !more.isDisjoint(with: KnowledgeWords.tokens(i.text))
        }
    }
    /// What "my address" or "forget my phone number" means.
    func meant(by s: String) -> [AboutItem] {
        let kinds = Self.asked(s), all = items; let by = all.filter { kinds.contains($0.kind) }; if !by.isEmpty { return by }
        let want = Set(KnowledgeWords.wanted(s)); return want.isEmpty ? [] : all.filter { want.isSubset(of: Set(KnowledgeWords.tokens($0.text))) }
    }
}
