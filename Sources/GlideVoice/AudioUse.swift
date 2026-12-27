import AudioToolbox
import Foundation

/// Who else uses the sound hardware right now. Only yes or no comes out, nothing is heard here.
/// macOS tells which program it is from 14.2 on. Before that only the speakers can be checked.
public enum AudioUse {
    static var defaultInput: AudioDeviceID? { (read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice) as AudioDeviceID?).flatMap { $0 == 0 ? nil : $0 } }
    /// Switched to mute, or the built-in one: its own noise is never exactly zero, unless the lid is closed.
    static var inputIsBroken: Bool {
        guard let d = defaultInput else { return true }
        if (read(d, kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput) as UInt32? ?? 0) != 0 { return true }
        return (read(d, kAudioDevicePropertyTransportType) as UInt32?) == kAudioDeviceTransportTypeBuiltIn
    }
    /// This Mac plays sound that its own microphone could pick up. Headphones on the built-in jack do not count.
    public static var isPlaying: Bool {
        guard let out: AudioDeviceID = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice) else { return false }
        if let source: UInt32 = read(out, kAudioDevicePropertyDataSource, kAudioDevicePropertyScopeOutput), source == 0x6864_706E { return false }      // 'hdpn'
        if #available(macOS 14.2, *) { return others(kAudioProcessPropertyIsRunningOutput) { _ in true } }
        return (read(out, kAudioDevicePropertyDeviceIsRunningSomewhere) as UInt32? ?? 0) != 0
    }
    /// Another app records or is in a call. Siri and other parts of macOS that always listen do not count.
    public static var othersRecord: Bool {
        guard #available(macOS 14.2, *) else { return false }
        return others(kAudioProcessPropertyIsRunningInput, records)
    }
    /// Apple's own programs count only when a person uses them to speak.
    static func records(_ bundleID: String) -> Bool {
        let b = bundleID.lowercased()
        guard b.hasPrefix("com.apple.") else { return true }
        return ["facetime", "avconference", "voicememos", "quicktime", "webkit", "photobooth", "garageband", "logic", "finalcut", "imovie", "dictation"].contains { b.contains($0) }
    }

    @available(macOS 14.2, *)
    private static func others(_ running: AudioObjectPropertySelector, _ counts: (String) -> Bool) -> Bool {
        let system = AudioObjectID(kAudioObjectSystemObject), me = getpid()
        var at = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &at, 0, nil, &size) == noErr, size > 0 else { return false }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &at, 0, nil, &size, &ids) == noErr else { return false }
        return ids.contains { id in
            guard (read(id, running) as UInt32? ?? 0) != 0, (read(id, kAudioProcessPropertyPID) as pid_t? ?? me) != me else { return false }
            return counts(name(id))
        }
    }
    @available(macOS 14.2, *)
    private static func name(_ id: AudioObjectID) -> String {
        var at = address(kAudioProcessPropertyBundleID), size = UInt32(MemoryLayout<CFString?>.size), value: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(id, &at, 0, nil, &size, &value) == noErr else { return "" }
        return (value?.takeRetainedValue() as String?) ?? ""
    }
    private static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static func read<T: FixedWidthInteger>(_ id: AudioObjectID, _ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> T? {
        var at = address(s, scope), value = T.zero, size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(id, &at, 0, nil, &size, &value) == noErr ? value : nil
    }
}
