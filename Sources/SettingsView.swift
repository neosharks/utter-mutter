import SwiftUI

/// The Preferences window. Everything the user configures lives here — the
/// app "just works" once a model is loaded and these are set.
struct SettingsView: View {
    @EnvironmentObject var settings: SettingsStore

    var body: some View {
        TabView {
            GeneralTab().tabItem { Label("General", systemImage: "gearshape") }
            FormattingTab().tabItem { Label("Formatting", systemImage: "textformat") }
            WordsTab().tabItem { Label("Words", systemImage: "character.book.closed") }
            AboutTab().tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 480, height: 360)
    }
}

private struct GeneralTab: View {
    @EnvironmentObject var settings: SettingsStore
    @State private var inputDevices: [AudioInputDevice] = []

    var body: some View {
        Form {
            Picker(selection: $settings.micDeviceUID) {
                Text("System default").tag(String?.none)
                ForEach(inputDevices) { dev in
                    Text(dev.name).tag(String?.some(dev.uid))
                }
            } label: {
                Label("Microphone", systemImage: "mic")
            }
            .help("Which input device to record from.")

            Picker(selection: $settings.hotKeyCode) {
                ForEach(HotKeyOption.all) { opt in
                    Text(opt.name).tag(opt.keyCode)
                }
            } label: {
                Label("Push-to-talk key", systemImage: "keyboard")
            }

            Picker(selection: $settings.activationMode) {
                ForEach(ActivationMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            } label: {
                Label("Activation", systemImage: "hand.tap")
            }

            Divider()

            Picker(selection: $settings.outputMode) {
                ForEach(OutputMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            } label: {
                Label("Insert text by", systemImage: "arrow.right.doc.on.clipboard")
            }

            Toggle(isOn: $settings.showHUD) {
                Label("Show recording overlay", systemImage: "waveform")
            }
            Toggle(isOn: $settings.playSounds) {
                Label("Play start / stop sounds", systemImage: "speaker.wave.2.fill")
            }
            Toggle(isOn: $settings.livePreview) {
                Label("Live preview while speaking", systemImage: "text.viewfinder")
            }
            .help("Shows partial text as you talk. Uses more power (runs the model continuously). The inserted text is unchanged.")
        }
        .padding(20)
        .onAppear { inputDevices = AudioDevices.inputDevices() }
    }
}

private struct FormattingTab: View {
    @EnvironmentObject var settings: SettingsStore

    var body: some View {
        Form {
            Toggle(isOn: $settings.capitalizeFirst) {
                Label("Capitalize the first letter", systemImage: "textformat.abc")
            }
            Text("Transcripts are always trimmed and de-spaced. Add word fixes on the Words tab.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
    }
}

private struct WordsTab: View {
    @EnvironmentObject var settings: SettingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Replace spoken words with fixed spellings (e.g. \"gpt\" → \"GPT\"). Whole-word, case-insensitive.")
                .font(.caption)
                .foregroundStyle(.secondary)

            List {
                ForEach($settings.replacements) { $rule in
                    HStack {
                        TextField("heard", text: $rule.from)
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        TextField("written", text: $rule.to)
                        Button(role: .destructive) {
                            settings.replacements.removeAll { $0.id == rule.id }
                        } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                    }
                }
            }
            .frame(minHeight: 180)

            Button {
                settings.replacements.append(WordReplacement())
            } label: { Label("Add replacement", systemImage: "plus") }
        }
        .padding(20)
    }
}

private struct AboutTab: View {
    var body: some View {
        VStack(spacing: 10) {
            AnimatedWaveBars(
                amplitude: 0.7, speed: 3.5, barCount: 6, barWidth: 5, maxHeight: 44,
                gradient: [.indigo, .blue])
            .frame(height: 48)
            Text("UtterMutter").font(.title2.bold())
            Text("On-device push-to-talk dictation.\nParakeet TDT on the Apple Neural Engine — nothing leaves your Mac.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text("The model is downloaded once, then cached locally and used fully offline.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
