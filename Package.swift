// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "Glide",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "GlideTry", dependencies: ["GlideKit", "GlideVoice", "GlideActions", "GlideBrain", "GlideSafety"]),   // lead, developer tool
        .target(name: "GlideProofKit"),                              // what the test page shows and what really happened to it
        .executableTarget(name: "GlideProofPage", dependencies: ["GlideProofKit"]),   // the throwaway test page
        .executableTarget(name: "GlideProof", dependencies: ["GlideProofKit", "GlideKit", "GlideVoice", "GlideActions", "GlideBrain", "GlideSafety"]),   // scoreboard, developer tool
        .executableTarget(name: "GlideBench", dependencies: ["GlideKit", "GlideVoice", "GlideActions", "GlideBrain", "GlideSafety", "GlideUI"]),   // compares models on a simulated Mac, developer tool
        .target(name: "GlideKit"),                                   // shared, lead only
        .target(name: "GlideVoice", dependencies: ["GlideKit"]),     // A
        .target(name: "GlideActions", dependencies: ["GlideKit"]),   // B
        .target(name: "GlideBrain", dependencies: ["GlideKit"]),     // C
        .target(name: "GlideUI", dependencies: ["GlideKit"], resources: [.embedInCode("Page/page.js"), .embedInCode("Page/page.css"), .embedInCode("Page/math.js"), .embedInCode("Page/math.css")]),        // D
        .target(name: "GlideSafety", dependencies: ["GlideKit"]),    // E
        .executableTarget(name: "GlideMCP", dependencies: ["GlideKit"]), // C, stdio bridge for Claude chats
        .executableTarget(name: "Glide", dependencies: ["GlideKit", "GlideVoice", "GlideActions", "GlideBrain", "GlideUI", "GlideSafety"]), // lead
        .testTarget(name: "GlideAppTests", dependencies: ["Glide", "GlideKit", "GlideBrain", "GlideUI", "GlideSafety"]),   // first run and edition, no windows
        .testTarget(name: "GlideProofTests", dependencies: ["GlideProof", "GlideProofPage", "GlideProofKit"]),
        .testTarget(name: "GlideBenchTests", dependencies: ["GlideBench"]),
        .testTarget(name: "GlideVoiceTests", dependencies: ["GlideVoice"]),
        .testTarget(name: "GlideActionsTests", dependencies: ["GlideActions"]),
        .testTarget(name: "GlideBrainTests", dependencies: ["GlideBrain"]),
        .testTarget(name: "GlideUITests", dependencies: ["GlideUI"]),
        .testTarget(name: "GlideSpeedTests", dependencies: ["GlideVoice", "GlideActions", "GlideBrain", "GlideSafety"]),
        .testTarget(name: "GlideSafetyTests", dependencies: ["GlideSafety", "GlideActions"]),
    ],
    swiftLanguageModes: [.v5]
)
