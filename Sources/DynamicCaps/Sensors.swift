import AppKit
import CapsCore
import CoreAudio
import CoreMediaIO
import IOKit.ps
import Network

/// Reads what the Mac is doing. None of this needs a permission: it asks whether the
/// mic or camera is running, and never opens either one.
@MainActor
final class Sensors {
    private var frontApp: String?
    private var lastCPU: (busy: Double, total: Double)?
    private var cpu = 0.0
    private var offline = false
    private let claude = ClaudeWatcher()
    private let network = NWPathMonitor()

    init() {
        noteFrontApp(NSWorkspace.shared.frontmostApplication)
        network.pathUpdateHandler = { [weak self] path in
            let offline = path.status != .satisfied
            Task { @MainActor in self?.offline = offline }
        }
        network.start(queue: .global(qos: .utility))
    }

    /// Reads only what the given triggers need.
    func read(for kinds: Set<Trigger.Kind>) -> World {
        var world = World()
        if kinds.contains(.claudeCoding) || kinds.contains(.claudeOpen) {
            (world.claudeOpen, world.claudeCoding) = claude.read()
        }
        if kinds.contains(.appInFront) {
            noteFrontApp(NSWorkspace.shared.frontmostApplication)
            world.frontApp = frontApp
        }
        if kinds.contains(.appRunning) {
            world.runningApps = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        }
        if kinds.contains(.microphone) { world.microphone = Self.microphoneInUse() }
        if kinds.contains(.camera) { world.camera = Self.cameraInUse() }
        if kinds.contains(.batteryLow) || kinds.contains(.charging) {
            (world.battery, world.charging) = Self.battery()
        }
        if kinds.contains(.cpuBusy) { world.cpu = readCPU() } else { lastCPU = nil }
        world.offline = offline
        let time = Calendar.current.dateComponents([.hour, .minute], from: Date())
        world.minute = (time.hour ?? 0) * 60 + (time.minute ?? 0)
        return world
    }

    /// Our own panel coming forward should not end an "app in front" rule.
    private func noteFrontApp(_ app: NSRunningApplication?) {
        if let id = app?.bundleIdentifier, id != Bundle.main.bundleIdentifier { frontApp = id }
    }

    private static func microphoneInUse() -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == 0, size > 0 else { return false }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes) == 0 else { return false }

        address.mSelector = kAudioProcessPropertyIsRunningInput
        return processes.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).contains { process in
            var running: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            return AudioObjectGetPropertyData(process, &address, 0, nil, &size, &running) == 0 && running != 0
                && !isAlwaysListening(process)
        }
    }

    /// "Hey Siri" keeps the mic open all day, which is not what anyone means by "mic in use".
    private static func isAlwaysListening(_ process: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var id: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &id) == 0,
              let id = id?.takeRetainedValue() as String? else { return false }
        return id.lowercased().hasPrefix("com.apple.corespeech")
    }

    private static func cameraInUse() -> Bool {
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size: UInt32 = 0, used: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &address, 0, nil, &size) == 0, size > 0 else { return false }
        var cameras = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        guard CMIOObjectGetPropertyData(system, &address, 0, nil, size, &used, &cameras) == 0 else { return false }

        address.mSelector = CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere)
        return cameras.contains { camera in
            var running: UInt32 = 0
            return CMIOObjectGetPropertyData(camera, &address, 0, nil, 4, &used, &running) == 0 && running != 0
        }
    }

    private static func battery() -> (Int?, Bool) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as [CFTypeRef]? else { return (nil, false) }
        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let level = details[kIOPSCurrentCapacityKey] as? Int else { continue }
            return (level, details[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }
        return (nil, false)
    }

    private func readCPU() -> Double {
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &load) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        let (user, system, idle, nice) = load.cpu_ticks
        let busy = Double(user) + Double(system) + Double(nice), total = busy + Double(idle)
        defer { lastCPU = (busy, total) }
        guard let last = lastCPU, total > last.total, busy >= last.busy else { return cpu }
        // Smoothed, so a one-second spike does not set the light off.
        cpu = cpu * 0.7 + (busy - last.busy) / (total - last.total) * 100 * 0.3
        return cpu
    }
}
