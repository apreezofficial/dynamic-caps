import Foundation

/// What the light does. Flat on purpose: switching kind in the editor keeps the other settings.
public struct LightPattern: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case solid, pulse, blink, morse, rhythm
    }

    public var kind: Kind
    public var speed: Double
    public var brightness: Double
    public var count: Int
    public var text: String
    /// Alternating on/off durations in seconds, starting with on.
    public var taps: [Double]

    public init(_ kind: Kind, speed: Double = 1, brightness: Double = 1, count: Int = 2,
                text: String = "SOS", taps: [Double] = [0.12, 0.12, 0.12, 0.12, 0.4]) {
        self.kind = kind
        self.speed = speed
        self.brightness = brightness
        self.count = count
        self.text = text
        self.taps = taps
    }
}

/// A pattern turned into a timeline, so asking for the level allocates nothing.
public struct CompiledPattern: Equatable, Sendable {
    public struct Segment: Equatable, Sendable {
        public let on: Bool
        public let end: Double
    }

    public let segments: [Segment]
    /// Length of one loop in seconds. 0 means it never changes.
    public let cycle: Double
    public let isPulse: Bool
    public let brightness: Double

    public init(_ pattern: LightPattern) {
        let speed = pattern.speed.isFinite ? min(max(pattern.speed, 0.25), 4) : 1
        brightness = pattern.brightness.isFinite ? min(max(pattern.brightness, 0.05), 1) : 1
        isPulse = pattern.kind == .pulse

        var steps: [(Bool, Double)] = []
        switch pattern.kind {
        case .solid:
            break
        case .pulse:
            steps = [(true, 2.4)]
        case .blink:
            for _ in 0..<min(max(pattern.count, 1), 10) { steps += [(true, 0.14), (false, 0.18)] }
            steps.append((false, 0.8))
        case .morse:
            steps = Morse.steps(for: pattern.text)
        case .rhythm:
            for (index, tap) in pattern.taps.prefix(64).enumerated() where tap.isFinite && tap > 0 {
                steps.append((index.isMultiple(of: 2), min(tap, 5)))
            }
            if !steps.isEmpty { steps.append((false, 0.7)) }
        }

        var end = 0.0
        segments = steps.map { step in
            end += step.1 / speed
            return Segment(on: step.0, end: end)
        }
        cycle = end
        isEmpty = pattern.kind != .solid && steps.isEmpty
    }

    private let isEmpty: Bool

    /// Brightness from 0 to 1, `time` seconds after the pattern began.
    public func level(at time: Double) -> Double {
        if isEmpty { return 0 }
        guard cycle > 0 else { return brightness }
        let position = phase(time)
        if isPulse {
            // Squared, because eyes read a linear fade as a sudden jump at the dark end.
            let wave = (1 - cos(2 * .pi * position / cycle)) / 2
            return wave * wave * brightness
        }
        return (segments.first { position < $0.end } ?? segments[segments.count - 1]).on ? brightness : 0
    }

    /// Seconds until the level can next change; nil if it never does.
    public func timeToNextChange(at time: Double) -> Double? {
        guard cycle > 0 else { return nil }
        if isPulse { return 0 }
        let position = phase(time)
        return (segments.first { position < $0.end }?.end ?? cycle) - position
    }

    private func phase(_ time: Double) -> Double {
        max(time, 0).truncatingRemainder(dividingBy: cycle)
    }
}

public enum Morse {
    static let unit = 0.13
    static let codes: [Character: String] = [
        "A": ".-", "B": "-...", "C": "-.-.", "D": "-..", "E": ".", "F": "..-.", "G": "--.",
        "H": "....", "I": "..", "J": ".---", "K": "-.-", "L": ".-..", "M": "--", "N": "-.",
        "O": "---", "P": ".--.", "Q": "--.-", "R": ".-.", "S": "...", "T": "-", "U": "..-",
        "V": "...-", "W": ".--", "X": "-..-", "Y": "-.--", "Z": "--..",
        "0": "-----", "1": ".----", "2": "..---", "3": "...--", "4": "....-", "5": ".....",
        "6": "-....", "7": "--...", "8": "---..", "9": "----.",
        ".": ".-.-.-", ",": "--..--", "?": "..--..", "!": "-.-.--", "/": "-..-.", "-": "-....-",
        "@": ".--.-.",
    ]

    /// Dots and dashes for the text, with "/" between words. Unknown characters are skipped.
    public static func code(for text: String) -> String {
        text.uppercased().prefix(40).split(separator: " ")
            .map { word in word.compactMap { codes[$0] }.joined(separator: " ") }
            .filter { !$0.isEmpty }
            .joined(separator: " / ")
    }

    static func steps(for text: String) -> [(Bool, Double)] {
        var steps: [(Bool, Double)] = []
        for symbol in code(for: text) {
            switch symbol {
            case ".": steps += [(true, unit), (false, unit)]
            case "-": steps += [(true, unit * 3), (false, unit)]
            case " ": steps.append((false, unit * 2)) // plus the trailing 1 = letter gap of 3
            default: break // "/" sits between two spaces: 1 + 2 + 2, topped up below
            }
            if symbol == "/" { steps.append((false, unit * 2)) } // word gap of 7
        }
        if !steps.isEmpty { steps.append((false, unit * 8)) }
        return steps
    }
}
