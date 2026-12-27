import Foundation
import GlideKit

extension GlideAgent {
    /// Runs the model's steps in a game or a drawing. Returns what happened, in Skyglide's own words.
    func roam(_ job: Job, _ line: String) async -> String {
        job.reflexes += 1
        do { let p = try WorldPlan(line); return await roam(job, try Self.built(p)).line() } catch { return "These steps were not run. \((error as? WorldProblem)?.text ?? ""). Write the whole line again." }
    }
    /// `build` becomes the commands of a plan that Skyglide worked out itself.
    static func built(_ p: WorldPlan) throws -> WorldPlan {
        guard p.steps.contains(where: { if case .build = $0 { return true }; return false }) else { return p }
        guard p.steps.count == 1, case .build(let what) = p.steps[0] else { throw WorldProblem("build has to be the only step") }
        guard let b = Blueprint(what) else { throw WorldProblem("There are plans for a house, tower, wall, bridge, pyramid, pen and platform") }
        return WorldPlan(b.commands.map { .command($0) })
    }
    private func roam(_ job: Job, _ plan: WorldPlan) async -> WorldReport {
        guard let worlds, !job.request.origin.isChat, let app = job.app, let s = job.snapshot, !gate.isBlocked(app) else { return WorldReport(.refused("world cannot be used here. Do it another way.")) }
        let text = job.say("In \(app.name). Escape twice stops", "Dans \(app.name). Échap deux fois arrête"), of = plan.steps.count
        let r = await worlds.run(plan, app: app, snapshot: s, request: job.request, live: { [weak self] in self?.live(job) ?? false },
                                 show: { [weak self] n in guard let self, self.live(job) else { return false }; await self.show(job, .acting(text, step: max(1, n + 1), of: of)); return true })
        job.changedSince = true; job.tapped += r.steps; let told = r.line(); gate.log("world: " + told, request: job.id); job.notes.append(told)
        trace("world \(r.steps) of \(r.of) steps in \(String(format: "%.1f", r.seconds)) s, \(r.looks) looks")
        return r
    }
    /// "Build me a small house here", said in front of the user's own Minecraft world: no model is needed.
    func buildHere(_ job: Job) async -> AgentOutcome? {
        guard worlds != nil, job.showing == .no, !job.request.origin.isChat, let app = job.app, let s = job.snapshot, WorldPlace(app, window: s.window) == .own, let b = Blueprint.asked(job.request.text) else { return nil }
        job.asks = Prompts.ask(job.request.text); job.wants = [job.request.text]
        let r = await roam(job, WorldPlan(b.commands.map { .command($0) })), size = "\(b.wide) x \(b.deep)"
        switch r.end {
        case .done: return await finish(job, .done(job.say("Your \(b.name(false)) is there, \(size) blocks", "Votre construction est là : \(b.name(true)), \(size) blocs")))
        case .stopped: return await finish(job, .stopped)
        case .refused(let w) where r.steps == 0: return await finish(job, .cannot(w))
        default: return await finish(job, .cannot(r.line(job.l)))
        }
    }
}
