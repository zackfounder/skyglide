import CoreAudio
import Foundation

/// Tells when macOS uses another microphone. Tests put a fake here.
protocol WatchesInput: AnyObject, Sendable {
    /// `changed` comes on a private queue, at once, and only when the microphone really is another one or the sound service began again.
    func start(_ changed: @escaping @Sendable () -> Void)
}

/// AirPods that connect or leave, a microphone plugged in, another one chosen in the settings. macOS calls, nobody has to ask again and again.
final class InputWatch: WatchesInput, @unchecked Sendable {
    /// CoreAudio can take its time to answer, so nothing else waits on this queue.
    private let queue = DispatchQueue(label: "glide.input", qos: .userInitiated)
    private var known: AudioDeviceID?, changed: (@Sendable () -> Void)?, listeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []      // only on `queue`

    func start(_ changed: @escaping @Sendable () -> Void) {
        queue.async { [weak self] in
            guard let self, self.listeners.isEmpty else { return }
            self.changed = changed; self.known = AudioUse.defaultInput
            self.listen(kAudioHardwarePropertyDefaultInputDevice) { me in
                let new = AudioUse.defaultInput; guard new != me.known else { return }
                me.known = new; me.changed?()
            }
            self.listen(kAudioHardwarePropertyServiceRestarted) { me in me.known = AudioUse.defaultInput; me.changed?() }      // every open queue is dead now
        }
    }
    private func listen(_ s: AudioObjectPropertySelector, _ f: @escaping (InputWatch) -> Void) {
        var at = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in if let self { f(self) } }
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &at, queue, block) == noErr { listeners.append((at, block)) }
    }
    deinit { for (a, b) in listeners { var at = a; AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &at, queue, b) } }
}
