import AppKit
import CapsCore
import Observation
import ServiceManagement

@MainActor @Observable
final class AppModel {
    var config: Config {
        didSet {
            guard config != oldValue else { return }
            saveSoon()
            refresh()
        }
    }
    /// A pattern being edited; it plays on the light until the editor closes.
    var preview: LightPattern? { didSet { if preview != oldValue { refresh() } } }
    /// The user is holding the on-screen key to tap a rhythm.
    var pressing: Bool? { didSet { if pressing != oldValue { refresh() } } }

    private(set) var activeRule: UUID?
    private(set) var program: LightEngine.Program?
    private(set) var lightWorks = true
    private(set) var problem: String?

    @ObservationIgnored private let engine = LightEngine()
    @ObservationIgnored private let sensors = Sensors()
    @ObservationIgnored private var resolver = RuleResolver()
    @ObservationIgnored private var signals: [String: Double] = [:]
    @ObservationIgnored private var flash: (pattern: LightPattern, end: Double)?
    @ObservationIgnored private var playing: (key: String, program: LightEngine.Program)?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let file: URL

    nonisolated static let defaultFolder = URL.applicationSupportDirectory.appending(path: "Dynamic Caps", directoryHint: .isDirectory)

    init(folder: URL = AppModel.defaultFolder) {
        file = folder.appending(path: "config.json")
        config = Config()
        if let data = try? Data(contentsOf: file) {
            if let saved = try? JSONDecoder().decode(Config.self, from: data) {
                config = saved
            } else {
                // Keep the unreadable file so nothing is lost, then start fresh.
                let backup = folder.appending(path: "config-unreadable-\(Int(Date().timeIntervalSince1970)).json")
                try? FileManager.default.moveItem(at: file, to: backup)
                problem = "Your saved rules could not be read. A copy was kept."
            }
        }

        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.engine.rescanKeyboards() }
        }
        center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    // MARK: Light

    func refresh() {
        let now = LightEngine.now
        signals = signals.filter { $0.value > now }
        if let flash, flash.end <= now { self.flash = nil }

        let rules = config.rules
        var world = sensors.read(for: Set(rules.lazy.filter(\.enabled).map(\.trigger.kind)))
        world.signals = Set(signals.keys)
        let winner = resolver.resolve(rules, world: world, now: now)
        let capsHasLight = config.capsLockWins && CapsLight.capsLockIsOn

        if let pressing {
            play(LightPattern(.solid, brightness: pressing ? 1 : 0.05), key: "press-\(pressing)", dark: !pressing)
        } else if let preview {
            play(preview, key: "preview")
        } else if !config.enabled {
            play(nil, key: "off")
        } else if capsHasLight {
            play(nil, key: "caps")
        } else if let flash {
            play(flash.pattern, key: "flash-\(flash.end)")
        } else {
            play(winner?.pattern, key: winner?.id.uuidString ?? "idle")
        }

        let active = config.enabled && !capsHasLight ? winner?.id : nil
        if activeRule != active { activeRule = active }
        let works = engine.isWorking
        if lightWorks != works { lightWorks = works }
    }

    private func play(_ pattern: LightPattern?, key: String, dark: Bool = false) {
        guard let pattern else {
            playing = nil
            if program != nil { program = nil }
            engine.play(nil)
            return
        }
        // An empty rhythm compiles to "always dark".
        let compiled = CompiledPattern(dark ? LightPattern(.rhythm, taps: []) : pattern)
        if let playing, playing.key == key, playing.program.pattern == compiled { return }
        let next = LightEngine.Program(pattern: compiled, start: LightEngine.now)
        playing = (key, next)
        program = next
        engine.play(next)
    }

    /// Brightness right now, for the on-screen key.
    func level() -> Double {
        guard let program else { return CapsLight.capsLockIsOn ? 1 : 0 }
        return program.pattern.level(at: LightEngine.now - program.start)
    }

    // MARK: Signals

    func handle(_ url: URL) {
        switch SignalCommand(url: url) {
        case let .on(name, seconds): signals[name] = LightEngine.now + (seconds ?? 86_400)
        case let .off(name): signals[name] = nil
        case let .flash(times):
            let pattern = LightPattern(.blink, count: times)
            flash = (pattern, LightEngine.now + CompiledPattern(pattern).cycle)
        case nil: return
        }
        refresh()
    }

    // MARK: Rules

    func addRule(_ trigger: Trigger) -> UUID {
        let rule = Rule(trigger: trigger, pattern: LightPattern(.pulse))
        config.rules.insert(rule, at: 0)
        return rule.id
    }

    func deleteRule(_ id: UUID) { config.rules.removeAll { $0.id == id } }

    // MARK: Launch at login

    var opensAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            problem = nil
            if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch {
            problem = "macOS would not change the login setting. Move the app to Applications and try again."
        }
    }

    func dismissProblem() { problem = nil }

    // MARK: Saving and quitting

    private func saveSoon() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { self?.save() }
        }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(config).write(to: file, options: .atomic)
        } catch {
            problem = "Your rules could not be saved: \(error.localizedDescription)"
        }
    }

    func shutDown() {
        timer?.invalidate()
        if saveTask != nil { saveTask?.cancel(); save() }
        engine.stop()
    }
}
