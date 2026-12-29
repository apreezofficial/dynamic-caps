#if DEBUG
import AppKit
import CapsCore
import SwiftUI

/// Debug builds only: `DynamicCaps --snapshot FOLDER` draws the screens to PNG files.
@MainActor
enum Snapshot {
    static func write(to folder: URL) {
        let model = AppModel(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        model.config.rules.insert(Rule(trigger: Trigger(.appInFront, appID: "com.apple.finder", appName: "Finder"),
                                       pattern: LightPattern(.rhythm)), at: 2)
        model.handle(URL(string: "dynamiccaps://on/busy")!)

        print("light accepted:", model.lightWorks, "| playing:", model.program != nil)
        let start = Date()
        print("claude:", ClaudeWatcher().readNow(), "in", Date().timeIntervalSince(start), "s")

        for dark in [false, true] {
            save(PanelView(model: model), "home", dark, folder)
            for (kind, trigger) in [(LightPattern.Kind.blink, Trigger(.appInFront, appID: "com.apple.finder", appName: "Finder")),
                                    (.morse, Trigger(.signal)), (.rhythm, Trigger(.schedule))] {
                let rule = Rule(trigger: trigger, pattern: LightPattern(kind))
                let editor = RuleEditor(model: model, rule: .constant(rule), onDone: {}, onDelete: {})
                save(editor.frame(width: 340, height: 520).tint(.lamp), "edit-\(kind.rawValue)", dark, folder)
            }
        }
        model.shutDown()
    }

    private static func save(_ view: some View, _ name: String, _ dark: Bool, _ folder: URL) {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 340, height: 520),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.2))
        if let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: image)
            try? image.representation(using: .png, properties: [:])?
                .write(to: folder.appending(path: "\(name)-\(dark ? "dark" : "light").png"))
        }
        window.close()
    }
}
#endif
