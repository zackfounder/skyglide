import AppKit
import GlideKit
import IOKit.ps

/// The real Mac. Counters macOS gives to any program of the same user: no permission, no shell, never what a program was started with.
public struct ThisMac: MacReading {
    private let look: Duration, folder: URL?, patience: TimeInterval
    /// `look` is how long the work of the apps is watched. `patience` is the longest look through Downloads, in seconds.
    public init(look: Duration = .milliseconds(150), downloads: URL? = nil, patience: TimeInterval = 3) { self.look = look; folder = downloads; self.patience = patience }

    // MARK: Load
    private struct Counted { var cpu: UInt64, energy: UInt64, memory: Int64 }
    private static func counters() -> [pid_t: Counted] {
        var pids = [pid_t](repeating: 0, count: max(0, Int(proc_listallpids(nil, 0))) + 256)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))); var out: [pid_t: Counted] = [:]
        for p in pids.prefix(max(0, n)) where p > 0 {
            var r = rusage_info_v6()
            guard withUnsafeMutablePointer(to: &r, { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(p, RUSAGE_INFO_V6, $0) } }) == 0 else { continue }
            out[p] = Counted(cpu: r.ri_user_time &+ r.ri_system_time, energy: r.ri_energy_nj, memory: Int64(clamping: r.ri_phys_footprint))
        }
        return out
    }
    /// Busy and all ticks of every core since the Mac started.
    private static func ticks() -> (busy: UInt32, all: UInt32) {
        var i = host_cpu_load_info(), c = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size); let host = mach_host_self(); defer { mach_port_deallocate(mach_task_self_, host) }
        guard withUnsafeMutablePointer(to: &i, { $0.withMemoryRebound(to: integer_t.self, capacity: Int(c)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &c) } }) == KERN_SUCCESS else { return (0, 0) }
        let t = i.cpu_ticks, busy = t.0 &+ t.1 &+ t.3; return (busy, busy &+ t.2)       // user, system, idle, nice
    }
    private static func number<T: BitwiseCopyable>(_ name: String, _ v: T) -> T { var v = v, n = MemoryLayout<T>.size; let w = v; return sysctlbyname(name, &v, &n, nil, 0) == 0 ? v : w }

    public func load() async -> MacLoad {
        let t0 = Self.ticks(), a = Self.counters(), start = mach_absolute_time()
        try? await Task.sleep(for: look)
        let b = Self.counters(), passed = Double(max(1, mach_absolute_time() - start)), t1 = Self.ticks(), cores = Double(ProcessInfo.processInfo.activeProcessorCount)
        var sum: [String: (cpu: Double, memory: Int64, energy: Double, main: pid_t?)] = [:], path = [CChar](repeating: 0, count: 4096)
        for (p, z) in b {
            guard proc_pidpath(p, &path, UInt32(path.count)) > 0 else { continue }
            let (name, main) = Self.name(String(cString: path)), was = a[p].flatMap { $0.cpu <= z.cpu && $0.energy <= z.energy ? $0 : nil }
            // Not there a moment ago: all it did was done since.
            var s = sum[name] ?? (0, 0, 0, nil); s.cpu += Double(z.cpu - (was?.cpu ?? 0)) / passed / cores; s.energy += Double(z.energy - (was?.energy ?? 0)); s.memory += z.memory; if main { s.main = p }
            sum[name] = s
        }
        let spent = sum.values.reduce(0) { $0 + $1.energy }, seen = sum.values.reduce(0) { $0 + $1.cpu }, all = Double(t1.all &- t0.all)
        let busy = min(1, max(seen, all > 0 ? Double(t1.busy &- t0.busy) / all : 0))
        // Only the few that could be named are looked up: that is the slow part.
        let named = Set([sum.max { $0.value.cpu < $1.value.cpu }, sum.max { $0.value.memory < $1.value.memory }, sum.max { $0.value.energy < $1.value.energy }].compactMap { $0?.key })
        let apps = sum.map { k, v in MacApp(k, cpu: min(1, v.cpu), memory: v.memory, energy: spent > 0 ? v.energy / spent : 0, canQuit: named.contains(k) && Self.canQuit(v.main)) }.sorted { ($0.cpu, $0.memory) > ($1.cpu, $1.memory) }
        let heat = ProcessInfo.processInfo.thermalState
        return MacLoad(busy: busy, rest: max(0, busy - seen), apps: apps, pressure: .init(rawValue: Int(Self.number("kern.memorystatus_vm_pressure_level", Int32(1)))) ?? .normal, memoryUsed: Self.memoryUsed(),
                       memoryTotal: Int64(clamping: ProcessInfo.processInfo.physicalMemory), swap: Int64(clamping: Self.number("vm.swapusage", xsw_usage()).xsu_used), hot: heat == .serious || heat == .critical, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
    }
    private static func canQuit(_ p: pid_t?) -> Bool {
        guard let p, p != getpid(), let a = NSRunningApplication(processIdentifier: p) else { return false }
        return a.activationPolicy == .regular && a.bundleIdentifier != "com.apple.finder"
    }
    private static func memoryUsed() -> Int64 {
        var v = vm_statistics64(), c = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size); let host = mach_host_self(); defer { mach_port_deallocate(mach_task_self_, host) }
        guard withUnsafeMutablePointer(to: &v, { $0.withMemoryRebound(to: integer_t.self, capacity: Int(c)) { host_statistics64(host, HOST_VM_INFO64, $0, &c) } }) == KERN_SUCCESS else { return 0 }
        return (Int64(v.internal_page_count) - Int64(v.purgeable_count) + Int64(v.wire_count) + Int64(v.compressor_page_count)) * Int64(vm_kernel_page_size)
    }
    /// The app a program belongs to, from where it lies on the disk, and whether it is the app itself and not a helper.
    static func name(_ path: String) -> (String, main: Bool) {
        let parts = path.split(separator: "/").map(String.init); guard let last = parts.last else { return (path, false) }
        if let i = parts.firstIndex(where: { $0.hasSuffix(".app") }) {
            let app = String(parts[i].dropLast(4))
            // Compilers and the like live inside Xcode and run without it.
            if parts.count > i + 2, parts[i + 2] == "Developer" { return (app + tools, false) }
            return (app, parts.count == i + 4 && parts[i + 2] == "MacOS")
        }
        if let n = known[last] { return (n, false) }
        if last.hasPrefix("com.apple.WebKit") { return (web, false) }
        // Some programs are named after their version: the folder above says more.
        let plain = parts.reversed().prefix(4).first { !["versions", "bin", "libexec"].contains($0.lowercased()) && $0.contains(where: \.isLetter) }
        return (plain ?? last, false)
    }
    private static let known = ["mdworker_shared": "Spotlight", "mdworker": "Spotlight", "mds_stores": "Spotlight", "mds": "Spotlight", "corespotlightd": "Spotlight", "photoanalysisd": "Photos", "photolibraryd": "Photos", "mediaanalysisd": "Photos", "cloudd": "iCloud", "bird": "iCloud", "fileproviderd": "iCloud",
                                "com.apple.Virtualization.VirtualMachine": guest]
    static let tools = " tools", web = "Safari and web pages", guest = "Virtual machine"

    // MARK: Battery, disk, time
    public func battery() -> MacBattery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let all = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for s in all {
            guard let d = IOPSGetPowerSourceDescription(info, s)?.takeUnretainedValue() as? [String: Any], d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType, let now = d[kIOPSCurrentCapacityKey] as? Int, let top = d[kIOPSMaxCapacityKey] as? Int, top > 0 else { continue }
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false, minutes = d[charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int
            let one = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery")); defer { if one != 0 { IOObjectRelease(one) } }
            let cycles = one == 0 ? nil : IORegistryEntryCreateCFProperty(one, "CycleCount" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int
            return MacBattery(percent: now * 100 / top, plugged: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue, charging: charging, minutes: minutes.flatMap { $0 > 0 ? $0 : nil },
                              needsService: !(d[kIOPSBatteryHealthConditionKey] as? String ?? "").isEmpty, cycles: cycles, madeFor: (d["DesignCycleCount"] as? Int).flatMap { $0 > 0 ? $0 : nil })
        }
        return nil
    }
    public func disk() -> MacDisk? {
        guard let v = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeTotalCapacityKey]), let total = v.volumeTotalCapacity else { return nil }
        let free = v.volumeAvailableCapacityForImportantUsage ?? 0; return MacDisk(free: free > 0 ? free : Int64(v.volumeAvailableCapacity ?? 0), total: Int64(total))
    }
    /// Counts sleep too, and does not move when the clock is set.
    public func upFor() -> TimeInterval { TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9 }

    // MARK: Login
    public func login() -> MacLogin {
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents")
        return MacLogin(apps: (SessionItems() as LoginListing).names(), helpers: Self.helpers([home, URL(fileURLWithPath: "/Library/LaunchAgents")]))
    }
    /// Names of the files that say "start with the session". What they run, and with what, is not kept.
    static func helpers(_ folders: [URL]) -> [String] {
        folders.flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }.filter { f in
            guard f.pathExtension == "plist", let d = try? Data(contentsOf: f), let p = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any], p["Disabled"] as? Bool != true else { return false }
            return p["RunAtLoad"] as? Bool == true || p["KeepAlive"] as? Bool == true
        }.map { $0.deletingPathExtension().lastPathComponent }.sorted()
    }

    // MARK: Downloads. The one place macOS may ask about, so it is only touched when the user asks about it.
    public func downloads() -> MacFolder {
        guard let dir = folder ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return .missing }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .contentModificationDateKey, .addedToDirectoryDateKey], fm = FileManager.default
        let top: [URL]
        do { top = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles) }
        catch { return (error as? CocoaError)?.code == .fileReadNoSuchFile ? .missing : .denied }
        // Counted from here: macOS may have asked the user first, and that wait is not ours.
        let end = Date().addingTimeInterval(patience); var whole = true, out: [MacFile] = [], n = 0
        for u in top {
            guard let v = try? u.resourceValues(forKeys: keys), v.isSymbolicLink != true else { continue }
            var size = Int64(v.totalFileAllocatedSize ?? 0)
            if v.isDirectory == true, Date() > end { whole = false }
            else if v.isDirectory == true, let inside = fm.enumerator(at: u, includingPropertiesForKeys: [.totalFileAllocatedSizeKey], options: [], errorHandler: { _, _ in whole = false; return true }) {
                for case let f as URL in inside {
                    n += 1; if n % 64 == 0, Date() > end { whole = false; break }
                    size += Int64((try? f.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0)
                }
            }
            out.append(MacFile(name: u.lastPathComponent, size: size, touched: [v.contentModificationDate, v.addedToDirectoryDate].compactMap { $0 }.max()))
        }
        return .read(out, whole: whole)
    }
}

private protocol LoginListing { func names() -> [String] }
/// The apps under Login Items in System Settings. The call is old and marked so by Apple, but it reads the list without asking the user for anything.
private struct SessionItems: LoginListing {
    @available(macOS, deprecated: 10.11) func names() -> [String] {
        guard let list = LSSharedFileListCreate(nil, kLSSharedFileListSessionLoginItems.takeUnretainedValue(), nil)?.takeRetainedValue() else { return [] }
        var seed: UInt32 = 0; let all = LSSharedFileListCopySnapshot(list, &seed)?.takeRetainedValue() as? [LSSharedFileListItem] ?? []
        return all.map { let n = LSSharedFileListItemCopyDisplayName($0).takeRetainedValue() as String; return n.hasSuffix(".app") ? String(n.dropLast(4)) : n }
    }
}
