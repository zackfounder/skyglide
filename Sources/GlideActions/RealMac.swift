import AppKit
import AudioToolbox
import CoreAudio
import GlideKit
import IOKit.hidsystem
import IOKit.ps

/// The real effects of quick commands, through public interfaces only. Nothing here makes macOS ask for a permission.
/// There is no public way to set the brightness of a built in screen, and the Wi-Fi name needs Location, so neither is here.
public final class RealMac: MacTouch, @unchecked Sendable {
    private let own = getpid()
    public init() {}

    // MARK: Sound
    private static func at(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress { .init(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain) }
    private static let main = kAudioHardwareServiceDeviceProperty_VirtualMainVolume, out = kAudioObjectPropertyScopeOutput
    private func get<T>(_ o: AudioObjectID, _ a: AudioObjectPropertyAddress, _ start: T) -> T? {
        var a = a, v = start, n = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(o, &a, 0, nil, &n, &v) == noErr ? v : nil
    }
    private func set<T>(_ o: AudioObjectID, _ a: AudioObjectPropertyAddress, _ value: T) -> Bool {
        var a = a, v = value, can = DarwinBoolean(false)
        guard AudioObjectIsPropertySettable(o, &a, &can) == noErr, can.boolValue else { return false }
        return AudioObjectSetPropertyData(o, &a, 0, nil, UInt32(MemoryLayout<T>.size), &v) == noErr
    }
    private var output: AudioObjectID? { self.get(AudioObjectID(kAudioObjectSystemObject), Self.at(kAudioHardwarePropertyDefaultOutputDevice), AudioObjectID(0)).flatMap { $0 == kAudioObjectUnknown ? nil : $0 } }

    public func volume() -> (level: Double, muted: Bool)? {
        guard let d = output, let v = get(d, Self.at(Self.main, Self.out), Float32(0)) else { return nil }
        return (Double(v), get(d, Self.at(kAudioDevicePropertyMute, Self.out), UInt32(0)) == 1)
    }
    public func setVolume(_ level: Double) -> Bool { output.map { set($0, Self.at(Self.main, Self.out), Float32(min(max(level, 0), 1))) } ?? false }
    public func setMuted(_ on: Bool) -> Bool {
        guard let d = output else { return false }
        if get(d, Self.at(kAudioDevicePropertyMute, Self.out), UInt32(0)) == (on ? 1 : 0) { return true }
        return set(d, Self.at(kAudioDevicePropertyMute, Self.out), UInt32(on ? 1 : 0))
    }
    public func isPlaying() -> Bool? { anyone(kAudioProcessPropertyIsRunningOutput) }
    public func isListening() -> Bool? { anyone(kAudioProcessPropertyIsRunningInput) }
    /// Whether another app has sound going out or in. Only yes or no is read, never the sound, and no permission is needed for that.
    private func anyone(_ what: AudioObjectPropertySelector) -> Bool? {
        guard #available(macOS 14.2, *), let devices = list(kAudioHardwarePropertyDevices) else { return nil }
        let way = what == kAudioProcessPropertyIsRunningInput ? kAudioObjectPropertyScopeInput : Self.out
        // Asking every process takes a while, so first the few devices: when none of them runs that way, nobody does.
        guard devices.contains(where: { get($0, Self.at(kAudioDevicePropertyDeviceIsRunningSomewhere), UInt32(1)) != 0 && size($0, Self.at(kAudioDevicePropertyStreams, way)) != 0 }) else { return false }
        guard let all = list(kAudioHardwarePropertyProcessObjectList) else { return nil }
        return all.contains { p in
            guard get(p, Self.at(what), UInt32(0)) == 1, get(p, Self.at(kAudioProcessPropertyPID), pid_t(0)) != own else { return false }
            return !Self.system.contains(name(p))
        }
    }
    private func size(_ o: AudioObjectID, _ a: AudioObjectPropertyAddress) -> UInt32? { var a = a, n: UInt32 = 0; return AudioObjectGetPropertyDataSize(o, &a, 0, nil, &n) == noErr ? n : nil }
    private func list(_ what: AudioObjectPropertySelector) -> [AudioObjectID]? {
        let system = AudioObjectID(kAudioObjectSystemObject), size = MemoryLayout<AudioObjectID>.size; var a = Self.at(what), n: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &n) == noErr else { return nil }
        var all = [AudioObjectID](repeating: 0, count: Int(n) / size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &n, &all) == noErr else { return nil }
        return Array(all.prefix(Int(n) / size))
    }
    /// Parts of macOS that listen or make sound all the time.
    private static let system: Set<String> = ["com.apple.corespeechd", "com.apple.CoreSpeech", "com.apple.SiriNCService", "com.apple.siri", "com.apple.assistantd", "systemsoundserverd", "com.apple.audio.SystemSoundServer-OSX"]
    private func name(_ p: AudioObjectID) -> String {
        var a = Self.at(kAudioProcessPropertyBundleID), n = UInt32(MemoryLayout<CFString?>.size), s: Unmanaged<CFString>?
        return AudioObjectGetPropertyData(p, &a, 0, nil, &n, &s) == noErr ? s?.takeRetainedValue() as String? ?? "" : ""
    }

    // MARK: Keys. The media keys as the keyboard sends them, for whichever player macOS gives them to.
    @MainActor public func press(_ key: MediaKey) async -> Bool {
        guard CGPreflightPostEventAccess() else { return false }
        let code = switch key { case .play, .pause: NX_KEYTYPE_PLAY; case .next: NX_KEYTYPE_NEXT; case .previous: NX_KEYTYPE_PREVIOUS }
        let both = [true, false].compactMap { Self.event(code, down: $0) }
        guard both.count == 2 else { return false }
        both.forEach { $0.post(tap: .cghidEventTap) }
        return true
    }
    static func event(_ code: Int32, down: Bool) -> CGEvent? {
        let state = down ? NX_KEYDOWN : NX_KEYUP
        return NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(state) << 8), timestamp: 0, windowNumber: 0, context: nil,
                                  subtype: Int16(NX_SUBTYPE_AUX_CONTROL_BUTTONS), data1: Int(code) << 16 | Int(state) << 8, data2: -1)?.cgEvent
    }
    /// Control Command Q, the system's own shortcut. macOS has no public call for it.
    @MainActor public func lock() async -> Bool {
        guard CGPreflightPostEventAccess(), let k = try? KeyStroke.parse("ctrl+cmd+q") else { return false }
        let both = [true, false].compactMap { CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: k.code, keyDown: $0) }
        guard both.count == 2 else { return false }
        both.forEach { $0.flags = k.flags; $0.post(tap: .cghidEventTap) }
        return true
    }

    // MARK: Reading
    public func battery() -> Battery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let all = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for s in all {
            guard let d = IOPSGetPowerSourceDescription(info, s)?.takeUnretainedValue() as? [String: Any], d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = d[kIOPSCurrentCapacityKey] as? Int, let top = d[kIOPSMaxCapacityKey] as? Int, top > 0 else { continue }
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false, plugged = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let left = d[charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int
            return Battery(percent: Int((Double(now) / Double(top) * 100).rounded()), charging: charging, plugged: plugged, minutes: left.flatMap { $0 > 0 && (charging || !plugged) ? $0 : nil })
        }
        return nil
    }
    public func freeSpace() -> Int64? { (try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage }
    @MainActor public func openAppearance() async -> Bool {
        guard let id = Panes.id("appearance"), let u = URL(string: "x-apple.systempreferences:\(id)") else { return false }
        return NSWorkspace.shared.open(u)
    }
}
