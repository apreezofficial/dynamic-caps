import Foundation

public struct Trigger: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case claudeCoding, claudeOpen, appInFront, appRunning, microphone, camera, batteryLow, charging, cpuBusy, offline, schedule, signal
    }

    public var kind: Kind
    public var appID: String
    public var appName: String
    public var percent: Int
    /// Minutes after midnight.
    public var start: Int
    public var end: Int
    public var signal: String

    public init(_ kind: Kind, appID: String = "", appName: String = "", percent: Int = 20,
                start: Int = 22 * 60, end: Int = 7 * 60, signal: String = "busy") {
        self.kind = kind
        self.appID = appID
        self.appName = appName
        self.percent = percent
        self.start = start
        self.end = end
        self.signal = signal
    }

    public func isActive(in world: World) -> Bool {
        switch kind {
        case .claudeCoding: return world.claudeCoding
        case .claudeOpen: return world.claudeOpen
        case .appInFront: return !appID.isEmpty && world.frontApp == appID
        case .appRunning: return !appID.isEmpty && world.runningApps.contains(appID)
        case .microphone: return world.microphone
        case .camera: return world.camera
        case .batteryLow: return !world.charging && (world.battery.map { $0 <= percent } ?? false)
        case .charging: return world.charging
        case .cpuBusy: return world.cpu >= Double(percent)
        case .offline: return world.offline
        case .schedule:
            // An end before the start runs past midnight.
            return start <= end ? (start..<end).contains(world.minute) : world.minute >= start || world.minute < end
        case .signal: return world.signals.contains(SignalCommand.clean(signal) ?? "")
        }
    }
}

/// Everything the rules can react to, at one moment.
public struct World: Equatable, Sendable {
    public var claudeCoding = false
    public var claudeOpen = false
    public var frontApp: String?
    public var runningApps: Set<String> = []
    public var microphone = false
    public var camera = false
    public var battery: Int?
    public var charging = false
    public var cpu = 0.0
    public var offline = false
    public var minute = 0
    public var signals: Set<String> = []
    public init() {}
}

public struct Rule: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var enabled: Bool
    public var trigger: Trigger
    public var pattern: LightPattern
    /// Seconds the light runs after the trigger starts. 0 = as long as the trigger lasts.
    public var limit: Int

    public init(id: UUID = UUID(), enabled: Bool = true, trigger: Trigger, pattern: LightPattern, limit: Int = 0) {
        self.id = id
        self.enabled = enabled
        self.trigger = trigger
        self.pattern = pattern
        self.limit = limit
    }
}

/// Picks the rule that owns the light: the first active one in list order.
public struct RuleResolver: Sendable {
    private var activeSince: [UUID: Double] = [:]
    public init() {}

    public mutating func resolve(_ rules: [Rule], world: World, now: Double) -> Rule? {
        var since: [UUID: Double] = [:]
        var winner: Rule?
        for rule in rules where rule.enabled && rule.trigger.isActive(in: world) {
            let began = activeSince[rule.id] ?? now
            since[rule.id] = began
            if winner == nil, rule.limit <= 0 || now - began < Double(rule.limit) { winner = rule }
        }
        activeSince = since
        return winner
    }
}

public struct Config: Codable, Equatable, Sendable {
    public var enabled = true
    /// Show the normal Caps Lock light while Caps Lock is on, whatever the rules say.
    public var capsLockWins = true
    public var rules: [Rule]

    public init(rules: [Rule] = Config.starterRules) { self.rules = rules }

    public static let starterRules = [
        Rule(trigger: Trigger(.claudeCoding), pattern: LightPattern(.pulse)),
        Rule(trigger: Trigger(.signal, signal: "busy"), pattern: LightPattern(.pulse)),
        Rule(trigger: Trigger(.microphone), pattern: LightPattern(.solid)),
        Rule(trigger: Trigger(.batteryLow, percent: 20), pattern: LightPattern(.blink)),
    ]
}
