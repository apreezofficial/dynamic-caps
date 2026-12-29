import AppKit
import CapsCore
import SwiftUI

extension LightPattern.Kind {
    var title: String { rawValue.capitalized }
}

extension Trigger.Kind {
    var title: String {
        switch self {
        case .claudeCoding: "Claude is coding"
        case .claudeOpen: "Claude is open"
        case .appInFront: "App in front"
        case .appRunning: "App is open"
        case .microphone: "Mic in use"
        case .camera: "Camera in use"
        case .batteryLow: "Battery low"
        case .charging: "Plugged in"
        case .cpuBusy: "Mac working hard"
        case .offline: "Offline"
        case .schedule: "Time of day"
        case .signal: "Signal from a script"
        }
    }

    var symbol: String {
        switch self {
        case .claudeCoding: "chevron.left.forwardslash.chevron.right"
        case .claudeOpen: "sparkle"
        case .appInFront: "macwindow"
        case .appRunning: "app.badge.checkmark"
        case .microphone: "mic.fill"
        case .camera: "video.fill"
        case .batteryLow: "battery.25percent"
        case .charging: "powerplug.fill"
        case .cpuBusy: "cpu"
        case .offline: "wifi.slash"
        case .schedule: "clock.fill"
        case .signal: "terminal.fill"
        }
    }
}

extension Trigger {
    static func starter(_ kind: Kind) -> Trigger {
        Trigger(kind, percent: kind == .cpuBusy ? 80 : 20)
    }

    var title: String {
        switch kind {
        case .appInFront where !appName.isEmpty: "\(appName) in front"
        case .appRunning where !appName.isEmpty: "\(appName) is open"
        case .batteryLow: "Battery at \(percent)% or less"
        case .cpuBusy: "CPU above \(percent)%"
        case .schedule: "\(Self.clock(start)) to \(Self.clock(end))"
        case .signal where SignalCommand.clean(signal) != nil: "Signal: \(signal)"
        default: kind.title
        }
    }

    private static func clock(_ minute: Int) -> String {
        let date = Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}

struct TriggerIcon: View {
    let trigger: Trigger

    var body: some View {
        if [.appInFront, .appRunning].contains(trigger.kind),
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: trigger.appID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().accessibilityHidden(true)
        } else {
            Image(systemName: trigger.kind.symbol).foregroundStyle(.secondary).accessibilityHidden(true)
        }
    }
}
