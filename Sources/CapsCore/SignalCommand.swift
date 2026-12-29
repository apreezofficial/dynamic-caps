import Foundation

/// A `dynamiccaps://` link: how scripts and Shortcuts talk to the app.
public enum SignalCommand: Equatable, Sendable {
    case on(String, seconds: Double?)
    case off(String)
    case flash(times: Int)

    public init?(url: URL) {
        guard url.scheme?.lowercased() == "dynamiccaps" else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        let name = SignalCommand.clean(url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")))

        switch url.host()?.lowercased() {
        case "on":
            guard let name else { return nil }
            let seconds = value("for").flatMap(Double.init).flatMap { $0.isFinite && $0 > 0 ? min($0, 86_400) : nil }
            self = .on(name, seconds: seconds)
        case "off":
            guard let name else { return nil }
            self = .off(name)
        case "flash":
            self = .flash(times: min(max(value("times").flatMap { Int($0) } ?? 2, 1), 10))
        default:
            return nil
        }
    }

    /// Signal names ignore case and outer spaces. Nil if there is nothing left, or it is too long.
    public static func clean(_ name: String) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return name.isEmpty || name.count > 40 ? nil : name
    }
}
