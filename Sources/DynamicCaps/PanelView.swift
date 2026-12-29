import CapsCore
import SwiftUI

struct PanelView: View {
    static let size = CGSize(width: 340, height: 520)

    @Bindable var model: AppModel
    @State private var editing: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let id = editing, let rule = binding(for: id) {
                RuleEditor(model: model, rule: rule) { editing = nil } onDelete: {
                    editing = nil
                    model.deleteRule(id)
                }
                .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            } else {
                home.transition(reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
        .animation(.snappy(duration: 0.28), value: editing)
        .tint(.lamp)
    }

    private var home: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Dynamic Caps").font(.headline)
                Spacer()
                Toggle("Dynamic Caps", isOn: $model.config.enabled)
                    .toggleStyle(.switch).labelsHidden()
            }
            .padding([.horizontal, .top], 16)

            KeyView(model: model)
                .opacity(model.config.enabled ? 1 : 0.5)
                .padding(.vertical, 18)

            if let problem = model.lightWorks ? model.problem : "This keyboard's light can't be controlled." {
                HStack(alignment: .top) {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if model.lightWorks {
                        Button("Dismiss", systemImage: "xmark", action: model.dismissProblem)
                            .labelStyle(.iconOnly).buttonStyle(.plain)
                    }
                }
                .padding(10)
                .background(.orange.opacity(0.18), in: .rect(cornerRadius: 10))
                .padding(.horizontal, 16)
            }

            if model.config.rules.isEmpty {
                ContentUnavailableView("No rules yet", systemImage: "capslock")
                    .frame(maxHeight: .infinity)
            } else {
                List {
                    ForEach($model.config.rules) { $rule in
                        RuleRow(rule: $rule, active: model.activeRule == rule.id) { editing = rule.id }
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 2, leading: 6, bottom: 2, trailing: 6))
                            .contextMenu {
                                Button("Move to top") { moveToTop(rule.id) }
                                Button("Delete", role: .destructive) { model.deleteRule(rule.id) }
                            }
                    }
                    .onMove { model.config.rules.move(fromOffsets: $0, toOffset: $1) }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .opacity(model.config.enabled ? 1 : 0.5)
            }

            Divider()
            HStack {
                AddRuleMenu { editing = model.addRule($0) }
                Spacer()
                settings
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private var settings: some View {
        Menu {
            Toggle("Caps Lock comes first", isOn: $model.config.capsLockWins)
            Toggle("Open at login", isOn: Binding { model.opensAtLogin } set: { model.setOpensAtLogin($0) })
            Divider()
            Button("Quit Dynamic Caps") { NSApp.terminate(nil) }.keyboardShortcut("q")
        } label: {
            Label("Settings", systemImage: "gearshape").labelStyle(.iconOnly)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }

    private func moveToTop(_ id: UUID) {
        guard let index = model.config.rules.firstIndex(where: { $0.id == id }) else { return }
        withAnimation { model.config.rules.move(fromOffsets: [index], toOffset: 0) }
    }

    private func binding(for id: UUID) -> Binding<Rule>? {
        guard let rule = model.config.rules.first(where: { $0.id == id }) else { return nil }
        return Binding {
            model.config.rules.first { $0.id == id } ?? rule
        } set: { new in
            if let index = model.config.rules.firstIndex(where: { $0.id == id }) { model.config.rules[index] = new }
        }
    }
}

private struct RuleRow: View {
    @Binding var rule: Rule
    let active: Bool
    let onOpen: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onOpen) {
                HStack(spacing: 10) {
                    TriggerIcon(trigger: rule.trigger).frame(width: 26, height: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(rule.trigger.title).lineLimit(1)
                        Text(rule.pattern.kind.title).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if active {
                        Circle().fill(Color.lamp).frame(width: 7, height: 7)
                            .shadow(color: .lamp, radius: 4)
                            .accessibilityLabel("Using the light")
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Toggle(rule.trigger.title, isOn: $rule.enabled)
                .toggleStyle(.switch).controlSize(.mini).labelsHidden()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.primary.opacity(hovering ? 0.08 : 0.04), in: .rect(cornerRadius: 10))
        .onHover { hovering = $0 }
    }
}

struct AddRuleMenu: View {
    let onAdd: (Trigger) -> Void

    var body: some View {
        Menu {
            ForEach(Trigger.Kind.allCases, id: \.self) { kind in
                Button(kind.title, systemImage: kind.symbol) { onAdd(.starter(kind)) }
            }
        } label: {
            Label("Add rule", systemImage: "plus")
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }
}
