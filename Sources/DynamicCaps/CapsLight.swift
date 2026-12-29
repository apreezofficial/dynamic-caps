import CapsCore
import CoreGraphics
import Foundation
import IOKit.hid

/// The physical light. macOS has no public call for this that works without Input Monitoring,
/// so it uses the IOKit HID service calls, looked up at run time: if a macOS update removes
/// them, `isAvailable` turns false instead of the app failing to launch.
final class CapsLight {
    private typealias CreateClient = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
    private typealias CopyServices = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
    private typealias ConformsTo = @convention(c) (CFTypeRef, UInt32, UInt32) -> Bool
    private typealias SetValue = @convention(c) (CFTypeRef, UInt32, UInt32, CFIndex) -> Int32

    private let copyServices: CopyServices?
    private let conformsTo: ConformsTo?
    private let setValue: SetValue?
    private let client: CFTypeRef?
    private var keyboards: [CFTypeRef] = []

    init() {
        let iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
        func find<T>(_ name: String, _ type: T.Type) -> T? {
            dlsym(iokit, name).map { unsafeBitCast($0, to: type) }
        }
        copyServices = find("IOHIDEventSystemClientCopyServices", CopyServices.self)
        conformsTo = find("IOHIDServiceClientConformsTo", ConformsTo.self)
        setValue = find("IOHIDServiceClientSetElementValue", SetValue.self)
        client = find("IOHIDEventSystemClientCreateSimpleClient", CreateClient.self)?(nil)?.takeRetainedValue()
        findKeyboards()
    }

    func findKeyboards() {
        guard let client, let copyServices, let conformsTo else { return }
        let services = copyServices(client)?.takeRetainedValue() as [CFTypeRef]? ?? []
        keyboards = services.filter { conformsTo($0, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Keyboard)) }
    }

    /// True if at least one keyboard took the change.
    @discardableResult
    func set(_ on: Bool) -> Bool {
        guard let setValue else { return false }
        var worked = false
        for keyboard in keyboards
        where setValue(keyboard, UInt32(kHIDPage_LEDs), UInt32(kHIDUsage_LED_CapsLock), on ? 1 : 0) == 0 {
            worked = true
        }
        return worked
    }

    static var capsLockIsOn: Bool {
        CGEventSource.flagsState(.combinedSessionState).contains(.maskAlphaShift)
    }
}

/// Plays a pattern on the light from its own thread. The light is only on or off, so
/// in-between brightness is made of flashes too short to see.
final class LightEngine: @unchecked Sendable {
    struct Program: Equatable {
        var pattern: CompiledPattern
        var start: Double
    }

    private static let frame = 0.012
    private let condition = NSCondition()
    private var program: Program?
    private var stopping = false
    private var stopped = false
    private var rescan = false
    private var works = true

    /// Seconds on a clock shared with the on-screen key.
    static var now: Double { ProcessInfo.processInfo.systemUptime }

    /// False when no keyboard accepts the light change.
    var isWorking: Bool { condition.withLock { works } }

    init() {
        let thread = Thread { [self] in run() }
        thread.name = "Caps Lock light"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// Nil hands the light back to Caps Lock.
    func play(_ program: Program?) {
        condition.withLock {
            guard self.program != program else { return }
            self.program = program
            condition.signal()
        }
    }

    func rescanKeyboards() {
        condition.withLock { rescan = true; condition.signal() }
    }

    /// Restores the normal light and waits (briefly) for that to happen.
    func stop() {
        condition.withLock {
            stopping = true
            condition.signal()
            let deadline = Date(timeIntervalSinceNow: 0.5)
            while !stopped, condition.wait(until: deadline) {}
        }
    }

    private func run() {
        let light = CapsLight()
        var lastScan = Self.now
        var ownsLight = false

        while true {
            condition.lock()
            let program = program, stopping = stopping
            if rescan || (program != nil && Self.now - lastScan > 5) {
                rescan = false
                lastScan = Self.now
                light.findKeyboards()
            }
            condition.unlock()

            if program == nil || stopping {
                if ownsLight || stopping { light.set(CapsLight.capsLockIsOn) }
                ownsLight = false
                condition.lock()
                if stopping {
                    stopped = true
                    condition.broadcast()
                    condition.unlock()
                    return
                }
                while self.program == nil && !self.stopping && !rescan { condition.wait() }
                condition.unlock()
                continue
            }

            ownsLight = true
            guard let program else { continue }
            let time = Self.now - program.start
            let level = program.pattern.level(at: time)
            let worked: Bool

            if level > 0.03 && level < 0.97 {
                let frameStart = Self.now
                worked = light.set(true)
                Self.sleep(until: frameStart + Self.frame * level)
                light.set(false)
                Self.sleep(until: frameStart + Self.frame)
            } else {
                worked = light.set(level >= 0.97)
                // Written again a few times a second, as macOS resets the light when Caps Lock is pressed.
                let next = min(max(program.pattern.timeToNextChange(at: time) ?? 0.25, Self.frame), 0.25)
                condition.lock()
                if self.program == program && !self.stopping { condition.wait(until: Date(timeIntervalSinceNow: next)) }
                condition.unlock()
            }
            condition.withLock { works = worked }
        }
    }

    private static let ticksPerSecond: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return 1e9 * Double(info.denom) / Double(info.numer)
    }()

    private static func sleep(until time: Double) {
        let wait = time - now
        if wait > 0 { mach_wait_until(mach_absolute_time() + UInt64(wait * ticksPerSecond)) }
    }
}
