import Foundation
import Testing
@testable import CapsCore

@Suite struct PatternTests {
    @Test func solidNeverChanges() {
        let p = CompiledPattern(LightPattern(.solid, brightness: 0.5))
        #expect(p.level(at: 0) == 0.5 && p.level(at: 999) == 0.5)
        #expect(p.timeToNextChange(at: 3) == nil)
    }

    @Test func pulseRisesAndFalls() {
        let p = CompiledPattern(LightPattern(.pulse))
        #expect(p.level(at: 0) == 0)
        #expect(abs(p.level(at: p.cycle / 2) - 1) < 0.001)
        #expect(p.level(at: p.cycle * 0.25) < p.level(at: p.cycle * 0.4))
        #expect(p.level(at: p.cycle * 5) < 0.001)
    }

    @Test(arguments: [1, 2, 5]) func blinkFlashesTheRightNumberOfTimes(count: Int) {
        let p = CompiledPattern(LightPattern(.blink, count: count))
        #expect(flashes(p) == count)
    }

    @Test func speedShortensTheLoop() {
        let slow = CompiledPattern(LightPattern(.blink)), fast = CompiledPattern(LightPattern(.blink, speed: 2))
        #expect(abs(slow.cycle / fast.cycle - 2) < 0.001)
    }

    @Test func nextChangeLandsOnTheEdge() throws {
        let p = CompiledPattern(LightPattern(.blink))
        let wait = try #require(p.timeToNextChange(at: 0.05))
        #expect(p.level(at: 0.05 + wait - 0.001) == 1)
        #expect(p.level(at: 0.05 + wait + 0.001) == 0)
    }

    @Test func morse() {
        #expect(Morse.code(for: "sos") == "... --- ...")
        #expect(Morse.code(for: "hi  yo~") == ".... .. / -.-- ---")
        #expect(flashes(CompiledPattern(LightPattern(.morse, text: "SOS"))) == 9)
    }

    @Test func morseGapsFollowTheStandard() {
        func longestInnerGap(_ text: String) -> Double {
            var gaps: [Double] = [], gap = 0.0
            for (on, length) in Morse.steps(for: text).dropLast() {
                if on { gaps.append(gap); gap = 0 } else { gap += length }
            }
            return (gaps.max() ?? 0) / Morse.unit
        }
        #expect(abs(longestInnerGap("EE") - 3) < 0.001)
        #expect(abs(longestInnerGap("E E") - 7) < 0.001)
    }

    @Test func emptyOrBrokenPatternsStayDark() {
        #expect(CompiledPattern(LightPattern(.morse, text: "~")).level(at: 1) == 0)
        #expect(CompiledPattern(LightPattern(.rhythm, taps: [])).level(at: 1) == 0)
        #expect(CompiledPattern(LightPattern(.rhythm, taps: [.nan, -1])).level(at: 1) == 0)
        #expect(CompiledPattern(LightPattern(.blink, speed: 0)).cycle.isFinite)
    }

    @Test func rhythmPlaysTheTaps() {
        let p = CompiledPattern(LightPattern(.rhythm, taps: [0.2, 0.1, 0.3]))
        #expect(p.level(at: 0.1) == 1 && p.level(at: 0.25) == 0 && p.level(at: 0.5) == 1 && p.level(at: 0.7) == 0)
    }

    private func flashes(_ p: CompiledPattern) -> Int {
        var count = 0, last = 0.0
        for t in stride(from: 0, to: p.cycle, by: 0.005) {
            let level = p.level(at: t)
            if level > 0 && last == 0 { count += 1 }
            last = level
        }
        return count
    }
}

@Suite struct RuleTests {
    @Test func firstActiveRuleWins() {
        let mic = Rule(trigger: Trigger(.microphone), pattern: LightPattern(.solid))
        let cam = Rule(trigger: Trigger(.camera), pattern: LightPattern(.pulse))
        var world = World(), resolver = RuleResolver()
        #expect(resolver.resolve([mic, cam], world: world, now: 0) == nil)
        world.camera = true
        #expect(resolver.resolve([mic, cam], world: world, now: 1) == cam)
        world.microphone = true
        #expect(resolver.resolve([mic, cam], world: world, now: 2) == mic)
        #expect(resolver.resolve([cam, mic], world: world, now: 3) == cam)
    }

    @Test func disabledRulesAreSkipped() {
        var world = World(), resolver = RuleResolver()
        world.camera = true
        let off = Rule(enabled: false, trigger: Trigger(.camera), pattern: LightPattern(.solid))
        #expect(resolver.resolve([off], world: world, now: 0) == nil)
    }

    @Test func limitEndsThenRearms() {
        let rule = Rule(trigger: Trigger(.offline), pattern: LightPattern(.solid), limit: 5)
        var world = World(), resolver = RuleResolver()
        world.offline = true
        #expect(resolver.resolve([rule], world: world, now: 0) == rule)
        #expect(resolver.resolve([rule], world: world, now: 4) == rule)
        #expect(resolver.resolve([rule], world: world, now: 5) == nil)
        world.offline = false
        #expect(resolver.resolve([rule], world: world, now: 6) == nil)
        world.offline = true
        #expect(resolver.resolve([rule], world: world, now: 7) == rule)
    }

    @Test func scheduleCanCrossMidnight() {
        var world = World()
        let night = Trigger(.schedule, start: 22 * 60, end: 7 * 60)
        for (minute, active) in [(23 * 60, true), (0, true), (7 * 60, false), (12 * 60, false), (22 * 60, true)] {
            world.minute = minute
            #expect(night.isActive(in: world) == active)
        }
        world.minute = 600
        #expect(Trigger(.schedule, start: 540, end: 1020).isActive(in: world))
    }

    @Test func batteryLowNeedsABatteryAndNoCharger() {
        var world = World()
        let low = Trigger(.batteryLow, percent: 20)
        #expect(!low.isActive(in: world))
        world.battery = 20
        #expect(low.isActive(in: world))
        world.charging = true
        #expect(!low.isActive(in: world))
    }

    @Test func signalNamesIgnoreCase() {
        var world = World()
        world.signals = ["build"]
        #expect(Trigger(.signal, signal: " Build ").isActive(in: world))
        #expect(!Trigger(.signal, signal: "").isActive(in: world))
    }

    @Test func configSurvivesSaving() throws {
        let config = Config()
        #expect(try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config)) == config)
    }
}

@Suite struct ClaudeSessionTests {
    private func working(_ lines: String...) -> Bool? {
        ClaudeSession.isWorking(tail: Data(lines.joined(separator: "\n").utf8))
    }
    private let prompt = #"{"type":"user","message":{"content":"fix the bug"}}"#
    private let tool = #"{"type":"assistant","message":{"stop_reason":"tool_use","content":[{"type":"tool_use","name":"Bash"}]}}"#
    private let result = #"{"type":"user","message":{"content":[{"type":"tool_result","content":"ok"}]}}"#
    private let done = #"{"type":"assistant","message":{"stop_reason":"end_turn","content":[{"type":"text","text":"Done"}]}}"#
    private let note = #"{"type":"last-prompt"}"#

    @Test func workingUntilTheTurnEnds() {
        #expect(working(prompt) == true)
        #expect(working(prompt, tool) == true)
        #expect(working(prompt, tool, result, note) == true)
        #expect(working(prompt, tool, result, done, note) == false)
        #expect(working(done, prompt) == true)
    }

    @Test func interruptionsAndLocalCommandsAreNotWork() {
        #expect(working(tool, #"{"type":"user","message":{"content":[{"type":"text","text":"[Request interrupted by user]"}]}}"#) == false)
        #expect(working(done, #"{"type":"user","message":{"content":"<command-name>/clear</command-name>"}}"#) == false)
        #expect(working(done, #"{"type":"user","isMeta":true,"message":{"content":"note"}}"#) == false)
    }

    @Test func cutOffOrMissingMessages() {
        #expect(working(#"ge":{"content":"half a line"}}"#, done) == false)
        #expect(working(note) == nil)
        #expect(working("") == nil)
    }
}

@Suite struct SignalTests {
    private func parse(_ text: String) -> SignalCommand? { URL(string: text).flatMap(SignalCommand.init(url:)) }

    @Test func commands() {
        #expect(parse("dynamiccaps://on/Build") == .on("build", seconds: nil))
        #expect(parse("dynamiccaps://on/build?for=10") == .on("build", seconds: 10))
        #expect(parse("dynamiccaps://on/my%20job") == .on("my job", seconds: nil))
        #expect(parse("dynamiccaps://off/build") == .off("build"))
        #expect(parse("dynamiccaps://flash") == .flash(times: 2))
        #expect(parse("dynamiccaps://flash?times=999") == .flash(times: 10))
    }

    @Test func rubbishIsRejected() {
        #expect(parse("dynamiccaps://on") == nil)
        #expect(parse("dynamiccaps://explode/now") == nil)
        #expect(parse("https://on/build") == nil)
        #expect(parse("dynamiccaps://on/" + String(repeating: "x", count: 41)) == nil)
        #expect(parse("dynamiccaps://on/build?for=-1") == .on("build", seconds: nil))
    }
}
