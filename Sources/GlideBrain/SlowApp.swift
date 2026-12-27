import Foundation
import GlideKit

/// An app that does not answer for a moment: it is waited for, and the user is told. Nothing was sent to it yet, so the same step can be tried again safely.
extension GlideAgent {
    /// How long one app is waited for in one task, in milliseconds and all together. Notes and Mail can take this long after the Mac wakes up.
    static let slowFor = 15_000.0

    func tellSlow(_ app: String, _ job: Job) async { await show(job, .thinking(job.say("\(app) is slow, I am waiting for it", "\(app) est lente, je l’attends"))) }
    /// Takes the time since `t` from what this app may still have. False when nothing is left.
    func waits(_ name: String, since t: Double, _ job: Job) -> Bool {
        job.slow[name, default: 0] += nowMs() - t
        return job.slow[name]! < Self.slowFor
    }
    /// True once it answers, false when it still does not after the wait or the task was stopped.
    func answers(_ name: String, _ job: Job) async -> Bool {
        var t = nowMs()
        guard waits(name, since: t - 500, job) else { return false }      // each new try costs a little, so an app that comes and goes ends too
        await tellSlow(name, job)
        while true {
            guard live(job) else { return false }
            guard let a = await eyes.app(named: name), !gate.isBlocked(a) else { return true }      // closed meanwhile or shut off: the step itself says so
            do { _ = try await see(a, job); return true } catch GlideError.frozen { } catch { return true }
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard waits(name, since: t, job) else { return false }
            t = nowMs()
        }
    }
    /// The app the user asked for by name. Writing the note somewhere else instead is not what was wanted.
    static func isNamed(_ app: String, in job: Job) -> Bool {
        func f(_ s: String) -> String { " " + Named.fold(s) + " " }
        return !app.isEmpty && ([job.request.text] + job.wants).contains { f($0).contains(f(app)) }
    }

    // MARK: The rest of the task
    /// What to tell the model when an app stays frozen and the request has other parts. Nil ends the task: nothing else was asked, or this was said before.
    func without(_ name: String, _ job: Job) -> String? {
        guard !job.shut.contains(name), !Self.isNamed(name, in: job) || Self.hasOtherParts(job.wants.isEmpty ? job.request.text : job.wants.joined(separator: "\n")) else { return nil }
        job.shut.append(name); job.askedTwice = true
        job.app = nil; job.snapshot = nil; job.pendingApp = ""; job.loading = false
        return "\(ScreenText.neutral(name, limit: 60)) does not answer and was waited for long enough. Leave its part out, and do not do it in another app instead. Do the parts of the request that do not need it now. Then say with done| what was done, or with cannot| when nothing else can be done."
    }
    /// "Write a note and make a folder": at least two pieces that each begin with something to do.
    static func hasOtherParts(_ text: String) -> Bool {
        let t = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")).replacingOccurrences(of: "\\b(?:and|then|also|et|puis|ensuite|aussi)\\b|[,;.\n]", with: "|", options: .regularExpression)
        return t.split(separator: "|").filter { !Set($0.split { !$0.isLetter }.prefix(4).map(String.init)).isDisjoint(with: verbs) }.count > 1
    }
    private static let verbs = Set("open find search look play pause write add make create save put send tell show set turn close read check remind start go compare move rename download ouvre cherche trouve mets mettre ecris ajoute cree fais note enregistre envoie dis montre regle ferme lis verifie rappelle lance va compare joue deplace renomme telecharge".split(separator: " ").map(String.init))
    /// Another place to write, opened because the one that was asked for does not answer.
    static func standsIn(_ a: Action, _ job: Job) -> Bool {
        guard job.shut.contains(where: { isNamed($0, in: job) }) else { return false }
        switch a { case .openApp(let n), .switchTo(let n): return ["textedit", "stickies", "notes", "pages", "word", "microsoft word", "reminders", "mail"].contains(n.lowercased()) && !isNamed(n, in: job) && !job.shut.contains(n); default: return false }
    }
    /// The end never says that all is done while the part of a frozen app is not.
    static func leftOut(_ said: String, _ job: Job) -> String? {
        job.shut.first { isNamed($0, in: job) }.map { said + (said.isEmpty || said.hasSuffix(".") ? " " : ". ") + job.say("\($0) is frozen, so its part is not done.", "\($0) ne répond plus, sa partie n’est donc pas faite.") }
    }
}
