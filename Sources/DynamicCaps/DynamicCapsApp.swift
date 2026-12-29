import AppKit
import Observation
import SwiftUI

@main
enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        #if DEBUG
        if let index = CommandLine.arguments.firstIndex(of: "--snapshot"), index + 1 < CommandLine.arguments.count {
            Snapshot.write(to: URL(filePath: CommandLine.arguments[index + 1], directoryHint: .isDirectory))
            return
        }
        #endif
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private lazy var model = AppModel()
    private let popover = NSPopover()
    private var statusItem: NSStatusItem?
    private var signalSources: [DispatchSourceSignal] = []
    private var anchor: NSPanel?
    private var openedByLink = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A second copy would fight this one for the light.
        if let id = Bundle.main.bundleIdentifier,
           let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != .current }) {
            other.activate()
            exit(0)
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        statusItem = item
        popover.behavior = .transient
        popover.delegate = self
        updateIcon()

        // Also hand the light back when stopped from a terminal or by a shutdown.
        for number in [SIGTERM, SIGINT] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            signalSources.append(source)
        }

        if !UserDefaults.standard.bool(forKey: "hasLaunched") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
                if !openedByLink { showPanel() }
            }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        openedByLink = true
        urls.forEach(model.handle)
    }

    /// Opening the app again shows the panel, in case the menu bar icon is hidden by the notch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showPanel()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { model.shutDown() }

    @objc private func togglePanel() {
        if popover.isShown { popover.performClose(nil) } else { showPanel(from: statusItem?.button) }
    }

    /// Without a clicked icon, uses the menu bar icon if it can be seen, else the corner of the screen.
    private func showPanel(from clicked: NSView? = nil) {
        guard !popover.isShown, let source = clicked ?? visibleIcon ?? cornerAnchor() else { return }
        UserDefaults.standard.set(true, forKey: "hasLaunched")
        // Sized up front: a popover that grows after opening slides off the top of the screen.
        let host = NSHostingController(rootView: PanelView(model: model))
        host.sizingOptions = []
        popover.contentViewController = host
        popover.contentSize = PanelView.size
        NSApp.activate()
        popover.show(relativeTo: source.bounds, of: source, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    /// Nil when a full-screen app, the notch or a crowded menu bar is hiding the icon.
    private var visibleIcon: NSView? {
        guard let button = statusItem?.button, let window = button.window, window.occlusionState.contains(.visible),
              NSScreen.screens.contains(where: { $0.frame.contains(window.frame) }) else { return nil }
        return button
    }

    private func cornerAnchor() -> NSView? {
        guard let area = NSScreen.main?.visibleFrame else { return nil }
        let panel = NSPanel(contentRect: NSRect(x: area.maxX - 200, y: area.maxY - 2, width: 2, height: 2),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.orderFrontRegardless()
        anchor = panel
        return panel.contentView
    }

    func popoverDidClose(_ notification: Notification) {
        anchor?.close()
        anchor = nil
        // Dropping the view stops its animation, so a closed panel costs nothing.
        popover.contentViewController = nil
        model.pressing = nil
        model.preview = nil
    }

    private func updateIcon() {
        let (on, lit) = withObservationTracking {
            (model.config.enabled, model.activeRule != nil)
        } onChange: { [weak self] in
            Task { @MainActor in self?.updateIcon() }
        }
        let image = NSImage(systemSymbolName: lit ? "capslock.fill" : "capslock", accessibilityDescription: "Dynamic Caps")
        image?.isTemplate = true
        statusItem?.button?.image = image
        statusItem?.button?.appearsDisabled = !on
    }
}
