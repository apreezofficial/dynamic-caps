import CapsCore
import SwiftUI

extension Color {
    static let lamp = Color(red: 0.2, green: 0.84, blue: 0.36)
}

/// The Caps Lock key, with its light doing exactly what the real one is doing.
struct KeyView: View {
    let model: AppModel
    var pressed = false

    var body: some View {
        TimelineView(.animation) { _ in
            let level = model.level()
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.2), Color(white: 0.11)], startPoint: .top, endPoint: .bottom))
                    .strokeBorder(.white.opacity(0.12), lineWidth: 1)
                    .shadow(color: .black.opacity(0.35), radius: pressed ? 2 : 7, y: pressed ? 1 : 5)
                RadialGradient(colors: [.lamp.opacity(0.5 * level), .clear],
                               center: UnitPoint(x: 0.13, y: 0.24), startRadius: 0, endRadius: 90)
                    .clipShape(.rect(cornerRadius: 14, style: .continuous))
                Circle()
                    .fill(Color(white: 0.3).mix(with: .lamp, by: level))
                    .frame(width: 9, height: 9)
                    .shadow(color: .lamp.opacity(level), radius: 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(17)
                Text("caps lock")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(14)
            }
        }
        .frame(width: 168, height: 92)
        .scaleEffect(pressed ? 0.97 : 1)
        .animation(.snappy(duration: 0.1), value: pressed)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Caps Lock key")
    }
}

/// The key as something to press: records how long it is held and released.
struct RhythmRecorder: View {
    let model: AppModel
    @Binding var taps: [Double]
    @State private var recording: [Double] = []
    @State private var lastChange: Double?
    @State private var finish: Task<Void, Never>?

    private var pressed: Bool { model.pressing == true }

    var body: some View {
        KeyView(model: model, pressed: pressed)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if !pressed { change(to: true) } }
                .onEnded { _ in change(to: false) })
            .accessibilityHint("Tap a rhythm here")
            .onDisappear {
                finish?.cancel()
                model.pressing = nil
            }
    }

    private func change(to down: Bool) {
        let now = LightEngine.now
        if let lastChange { recording.append(now - lastChange) }
        lastChange = now
        model.pressing = down
        finish?.cancel()
        guard !down else { return }
        // A pause this long means the rhythm is done.
        finish = Task {
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            taps = Array(recording.prefix(63))
            recording = []
            lastChange = nil
            model.pressing = nil
        }
    }
}
