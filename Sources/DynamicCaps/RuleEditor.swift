import AppKit
import CapsCore
import SwiftUI
import UniformTypeIdentifiers

struct RuleEditor: View {
    let model: AppModel
    @Binding var rule: Rule
    let onDone: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Back", systemImage: "chevron.left", action: onDone)
                    .labelStyle(.iconOnly).keyboardShortcut(.cancelAction)
                Spacer()
                Text(rule.trigger.title).font(.headline).lineLimit(1)
                Spacer()
                Button("Delete rule", systemImage: "trash", action: onDelete).labelStyle(.iconOnly)
            }
            .buttonStyle(.plain)
            .padding([.horizontal, .top], 16)

            Group {
                if rule.pattern.kind == .rhythm {
                    VStack(spacing: 8) {
                        RhythmRecorder(model: model, taps: $rule.pattern.taps)
                        Text("Tap your rhythm on the key").font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    KeyView(model: model)
                }
            }
            .padding(.vertical, 18)

            Picker("Light", selection: $rule.pattern.kind) {
                ForEach(LightPattern.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()
            .padding(.horizontal, 16)

            Form {
                Section { triggerFields }
                Section {
                    patternFields
                    LabeledContent("Brightness") { Slider(value: $rule.pattern.brightness, in: 0.05...1) }
                    Picker("Light up for", selection: $rule.limit) {
                        Text("As long as it lasts").tag(0)
                        ForEach([5, 15, 60, 300], id: \.self) { seconds in
                            Text(Duration.seconds(seconds), format: .units(width: .wide)).tag(seconds)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
        .onAppear { model.preview = rule.pattern }
        .onChange(of: rule.pattern) { model.preview = rule.pattern }
        .onDisappear { model.preview = nil }
    }

    @ViewBuilder private var triggerFields: some View {
        Picker("When", selection: $rule.trigger.kind) {
            ForEach(Trigger.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .onChange(of: rule.trigger.kind) { _, kind in
            rule.trigger.percent = Trigger.starter(kind).percent
        }
        switch rule.trigger.kind {
        case .appInFront, .appRunning:
            LabeledContent("App") { appMenu }
        case .batteryLow, .cpuBusy:
            Stepper("\(rule.trigger.percent)%", value: $rule.trigger.percent, in: 5...95, step: 5)
        case .schedule:
            DatePicker("From", selection: time($rule.trigger.start), displayedComponents: .hourAndMinute)
            DatePicker("To", selection: time($rule.trigger.end), displayedComponents: .hourAndMinute)
        case .signal:
            TextField("Name", text: $rule.trigger.signal)
            LabeledContent("Link") {
                Button("Copy", systemImage: "doc.on.doc") { copyLink() }
                    .disabled(SignalCommand.clean(rule.trigger.signal) == nil)
            }
        case .claudeCoding, .claudeOpen, .microphone, .camera, .charging, .offline:
            EmptyView()
        }
    }

    @ViewBuilder private var patternFields: some View {
        if rule.pattern.kind == .morse { TextField("Text", text: $rule.pattern.text) }
        if rule.pattern.kind == .blink {
            Stepper("Blinks: \(rule.pattern.count)", value: $rule.pattern.count, in: 1...10)
        }
        if rule.pattern.kind != .solid {
            LabeledContent("Speed") { Slider(value: $rule.pattern.speed, in: 0.25...3) }
        }
    }

    private var appMenu: some View {
        Menu(rule.trigger.appName.isEmpty ? "Choose" : rule.trigger.appName) {
            ForEach(runningApps, id: \.processIdentifier) { app in
                Button(app.localizedName ?? "") {
                    rule.trigger.appID = app.bundleIdentifier ?? ""
                    rule.trigger.appName = app.localizedName ?? ""
                }
            }
            Divider()
            Button("Other…", action: chooseApp)
        }
        .fixedSize()
    }

    private var runningApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil }
            .sorted { ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }
    }

    private func chooseApp() {
        // Captured first: the panel may close while the file picker is up.
        let rule = $rule
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.application]
        picker.directoryURL = URL(filePath: "/Applications")
        guard picker.runModal() == .OK, let url = picker.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
        rule.wrappedValue.trigger.appID = id
        rule.wrappedValue.trigger.appName = url.deletingPathExtension().lastPathComponent
    }

    private func copyLink() {
        guard let name = SignalCommand.clean(rule.trigger.signal),
              let path = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("dynamiccaps://on/\(path)", forType: .string)
    }

    private func time(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60,
                                  second: 0, of: Date()) ?? Date()
        } set: {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
            minutes.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
    }
}
