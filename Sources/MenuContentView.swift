import SwiftUI

/// The menu-bar popover. Centerpiece is an animated circular dictation button
/// (pulse rings + live mic-level reactivity + press spring). Everything else
/// is a compact status card with icon controls.
struct MenuContentView: View {
    @ObservedObject var state = AppState.shared

    var body: some View {
        VStack(spacing: 14) {
            header

            if state.modelReady {
                DictationButton(state: state)
                if state.isListening {
                    SiriWave(level: CGFloat(state.level))
                        .frame(height: 34)
                        .transition(.opacity)
                }
            } else {
                modelCard
            }

            statusLabel

            if !state.lastText.isEmpty {
                lastTextCard
            }

            if state.modelReady {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            permissions

            Divider()
            footer
        }
        .padding(16)
        .frame(width: 300)
        .onAppear { state.refreshPermissions() }
    }

    /// Shown until the model is downloaded + loaded: a one-time download
    /// control (no model is fetched at launch).
    private var modelCard: some View {
        VStack(spacing: 12) {
            AnimatedWaveBars(
                amplitude: state.isDownloading ? 0.9 : 0.28,
                speed: state.isDownloading ? 7 : 2.6,
                barCount: 6, barWidth: 5, maxHeight: 40,
                gradient: [.indigo, .blue])
            .frame(height: 44)

            if state.isDownloading {
                ProgressView(value: state.downloadProgress)
                    .frame(width: 190)
                Text("Downloading… \(Int(state.downloadProgress * 100))%")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Button {
                    state.downloadModel()
                } label: {
                    Label("Download English model", systemImage: "arrow.down.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Text("One-time download. Runs fully offline after — nothing leaves your Mac.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
    }

    private var permissions: some View {
        VStack(spacing: 6) {
            permRow(ok: state.accessibilityTrusted, label: "Accessibility (hotkey + insert)") {
                Permissions.openAccessibilitySettings()
                _ = Permissions.ensureAccessibility(prompt: true)
            }
            permRow(ok: state.micAuthorized, label: "Microphone (recording)") {
                Permissions.enableMicrophone()
            }
            if !state.accessibilityTrusted || !state.micAuthorized {
                Text("Tap a ⚠️ row to grant. Recording needs Microphone; the hotkey + insert need Accessibility.")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    }

    private func permRow(ok: Bool, label: String, fix: @escaping () -> Void) -> some View {
        Button(action: { if !ok { fix() } }) {
            HStack(spacing: 6) {
                Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(ok ? .green : .orange)
                Text(label).font(.caption)
                Spacer()
                if !ok {
                    Text("Grant").font(.caption2.weight(.semibold)).foregroundStyle(.blue)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(ok)
    }

    private var header: some View {
        HStack(spacing: 8) {
            StatusDot(color: dotColor, pulsing: state.isListening)
            Text("UtterMutter")
                .font(.headline)
            Spacer()
            Image(systemName: "lock.shield.fill")
                .foregroundStyle(.green)
                .help("Runs fully on-device — nothing leaves your Mac.")
        }
    }

    private var statusLabel: some View {
        Text(state.status)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(state.isListening ? .red : .secondary)
            .contentTransition(.opacity)
            .animation(.easeInOut, value: state.status)
    }

    private var lastTextCard: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "text.quote")
                .foregroundStyle(.secondary)
            Text(state.lastText)
                .font(.caption)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(state.lastText, forType: .string)
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.borderless)
            .help("Copy")
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private var footer: some View {
        HStack(spacing: 18) {
            SettingsLink {
                Label("Settings", systemImage: "gearshape.fill")
            }
            .buttonStyle(.borderless)
            .keyboardShortcut(",", modifiers: .command)

            Button {
                _ = Permissions.ensureAccessibility(prompt: true)
            } label: {
                Label("Access", systemImage: "hand.raised.fill")
            }
            .buttonStyle(.borderless)
            .help("Grant Accessibility (needed for the hotkey + inserting text)")

            Spacer()

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Label("Quit", systemImage: "power")
            }
            .buttonStyle(.borderless)
            .keyboardShortcut("q", modifiers: .command)
        }
        .font(.caption)
        .labelStyle(.titleAndIcon)
        .imageScale(.medium)
    }

    private var dotColor: Color {
        if state.isListening { return .red }
        if state.isTranscribing { return .blue }
        return state.modelReady ? .green : .orange
    }

    private var hint: String {
        let key = HotKeyOption.name(for: SettingsStore.shared.hotKeyCode)
        switch SettingsStore.shared.activationMode {
        case .hold:   return "Hold \(key) to dictate, release to insert."
        case .toggle: return "Tap \(key) to start, tap again to insert."
        }
    }
}

// MARK: - Dictation button

/// Big circular dictation button with layered animation: a spinning gradient
/// halo + expanding pulse rings while recording, an idle "breathing" pulse,
/// live level swell/glow, and a springy press.
private struct DictationButton: View {
    @ObservedObject var state: AppState
    @State private var pulse = false
    @State private var spin = false
    @State private var breathe = false

    private var recording: Bool { state.isListening }

    var body: some View {
        Button {
            state.toggleFromMenu()
        } label: {
            ZStack {
                // Spinning multicolor halo while recording.
                Circle()
                    .strokeBorder(
                        AngularGradient(
                            gradient: Gradient(colors: [.red, .orange, .pink, .red]),
                            center: .center),
                        lineWidth: 3)
                    .frame(width: 100, height: 100)
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    .opacity(recording ? 0.9 : 0)
                    .animation(.linear(duration: 2.6).repeatForever(autoreverses: false), value: spin)
                    .animation(.easeInOut(duration: 0.3), value: recording)

                // Expanding pulse rings while recording.
                if recording {
                    ForEach(0..<2, id: \.self) { i in
                        Circle()
                            .stroke(Color.red.opacity(0.4), lineWidth: 3)
                            .frame(width: 82, height: 82)
                            .scaleEffect(pulse ? 2.0 : 1.0)
                            .opacity(pulse ? 0 : 0.7)
                            .animation(
                                .easeOut(duration: 1.4)
                                    .repeatForever(autoreverses: false)
                                    .delay(Double(i) * 0.7),
                                value: pulse)
                    }
                }

                Circle()
                    .fill(fillStyle)
                    .frame(width: 82, height: 82)
                    .scaleEffect(scale)
                    .shadow(color: shadowColor, radius: recording ? 7 + CGFloat(state.level) * 7 : 5)
                    .animation(.easeOut(duration: 0.12), value: state.level)
                    .animation(.easeInOut(duration: 1.7).repeatForever(autoreverses: true), value: breathe)
                    .animation(.spring(response: 0.35, dampingFraction: 0.6), value: recording)

                icon
            }
            .frame(width: 120, height: 120)
            .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
        .disabled(!state.modelReady && !state.isListening)
        .onAppear { spin = true; breathe = true }
        .onChange(of: state.isListening) { _, listening in
            pulse = false
            if listening { pulse = true }
        }
    }

    /// Level-reactive when recording; a gentle breathing pulse when idle.
    private var scale: CGFloat {
        if recording { return 1 + CGFloat(state.level) * 0.18 }
        return breathe ? 1.04 : 0.98
    }

    @ViewBuilder private var icon: some View {
        if state.isTranscribing {
            ProgressView()
                .controlSize(.large)
                .tint(.white)
        } else {
            // Living sound-wave bars: calm when idle, energetic + level-reactive
            // while recording.
            AnimatedWaveBars(
                amplitude: recording ? 0.55 + CGFloat(state.level) * 1.1 : 0.30,
                speed: recording ? 9 : 3.0,
                barCount: 5,
                barWidth: 5,
                maxHeight: 40,
                gradient: [.white, .white.opacity(0.8)])
        }
    }

    private var fillStyle: AnyShapeStyle {
        if recording {
            return AnyShapeStyle(
                RadialGradient(colors: [.red, .pink], center: .center, startRadius: 2, endRadius: 60))
        }
        return AnyShapeStyle(
            LinearGradient(colors: [.accentColor, .accentColor.opacity(0.65)],
                           startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private var shadowColor: Color {
        recording ? .red.opacity(0.55) : .accentColor.opacity(0.35)
    }
}

/// Springy scale-down + brief brightness lift on press.
private struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .brightness(configuration.isPressed ? 0.08 : 0)
            .animation(.spring(response: 0.26, dampingFraction: 0.5), value: configuration.isPressed)
    }
}

/// Small colored status dot that pulses when active.
private struct StatusDot: View {
    let color: Color
    var pulsing: Bool
    @State private var on = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 9, height: 9)
            .shadow(color: color.opacity(0.7), radius: pulsing && on ? 5 : 0)
            .scaleEffect(pulsing && on ? 1.25 : 1)
            .animation(pulsing ? .easeInOut(duration: 0.7).repeatForever(autoreverses: true) : .default, value: on)
            .onAppear { on = true }
            .onChange(of: pulsing) { _, _ in on = true }
    }
}
