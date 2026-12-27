import AppKit
import GlideActions
import GlideBrain
import GlideKit
import GlideSafety
import GlideUI
import GlideVoice

if KeyKeeper.serve() { exit(0) }      // the helper that lets game keys go when Skyglide is gone
let app = NSApplication.shared
let controller = MainActor.assumeIsolated { Controller() }
app.delegate = controller
app.setActivationPolicy(.accessory)
app.run()
