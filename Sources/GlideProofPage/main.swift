import AppKit
import GlideProofKit

// The throwaway test page. GlideProof starts it once per task and quits it again. It opens no files but its own two and no network.
// Usage: GlideProofPage scene.json state.json, or for a public web task: GlideProofPage web TASK SEED state.json (this one loads the task from its official site)
if CommandLine.arguments.count == 5, CommandLine.arguments[1] == "web" { WebPage.run(task: CommandLine.arguments[2], seed: CommandLine.arguments[3], state: URL(fileURLWithPath: CommandLine.arguments[4])) }
// One of our own small games: GlideProofPage play NAME SEED state.json
if CommandLine.arguments.count == 5, CommandLine.arguments[1] == "play" { PlayPage.run(CommandLine.arguments[2], seed: CommandLine.arguments[3], state: URL(fileURLWithPath: CommandLine.arguments[4])) }
// A public test on its own site, shown and never touched from here: GlideProofPage site ADDRESS WIDTH HEIGHT state.json
if CommandLine.arguments.count == 6, CommandLine.arguments[1] == "site" { SitePage.run(CommandLine.arguments[2], CommandLine.arguments[3], CommandLine.arguments[4], state: URL(fileURLWithPath: CommandLine.arguments[5])) }
let args = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
guard args.count == 2, let d = try? Data(contentsOf: args[0]), let scene = try? JSONDecoder().decode(Scene.self, from: d) else {
    print("GlideProof starts this page. It does nothing on its own."); exit(2)
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let page = MainActor.assumeIsolated { PageWindow(scene, store: PageStore(scene, file: args[1])) }
// When GlideProof ends, however it ends, the page goes too.
let parent = getppid()
Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in if getppid() != parent { exit(0) } }
DispatchQueue.main.async { MainActor.assumeIsolated { page.open() } }
app.run()
