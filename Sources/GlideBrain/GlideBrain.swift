import Foundation
import GlideKit

// GlideBrain: warm Claude sessions, the agent loop, context, routines and the chat bridge.
// Wiring: see GlideAgent.init, ClaudeProvider.fast(), ClaudeProvider.strong(), ContextOSSource, RoutineStore, ChatBridge.

func nowMs() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }
