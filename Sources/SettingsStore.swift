import Foundation

/// How the push-to-talk key behaves.
enum ActivationMode: String, CaseIterable, Identifiable {
    case hold      // record while held, transcribe on release (push-to-talk)
    case toggle    // tap to start, tap again to stop

    var id: String { rawValue }
    var label: String {
        switch self {
        case .hold:   return "Hold to talk (push-to-talk)"
        case .toggle: return "Toggle (tap to start / stop)"
        }
    }
}

/// What we do with the transcribed text.
enum OutputMode: String, CaseIterable, Identifiable {
    case paste     // stash clipboard, set text, synthesize ⌘V, restore
    case type      // synthesize the characters one by one (for paste-blocking apps)
    case copyOnly  // just put it on the clipboard, don't insert

    var id: String { rawValue }
    var label: String {
        switch self {
        case .paste:    return "Paste with ⌘V (fast, works in most apps)"
        case .type:     return "Type it out (for apps that block paste)"
        case .copyOnly: return "Copy to clipboard only (don't insert)"
        }
    }
}

/// A push-to-talk key choice. Only modifier keys are offered: they never emit
/// a character into the focused app, so we don't have to intercept the event.
struct HotKeyOption: Identifiable, Hashable {
    let keyCode: Int
    let name: String
    var id: Int { keyCode }

    static let all: [HotKeyOption] = [
        .init(keyCode: 61, name: "Right ⌥ Option"),
        .init(keyCode: 58, name: "Left ⌥ Option"),
        .init(keyCode: 62, name: "Right ⌃ Control"),
        .init(keyCode: 54, name: "Right ⌘ Command"),
        .init(keyCode: 63, name: "Fn (Globe)"),
    ]

    static func name(for keyCode: Int) -> String {
        all.first { $0.keyCode == keyCode }?.name ?? "Key \(keyCode)"
    }
}

/// A user-defined text substitution applied after transcription
/// (e.g. "gpt" → "GPT", "clawd" → "Claude").
struct WordReplacement: Codable, Identifiable, Hashable {
    var id = UUID()
    var from: String = ""
    var to: String = ""
}

/// Persistent user settings, backed by `UserDefaults`. `@MainActor` because it
/// drives SwiftUI and is read from the main-actor `AppState`.
@MainActor
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    private let d = UserDefaults.standard

    /// keyCode of the push-to-talk modifier (default Right Option, 61).
    @Published var hotKeyCode: Int { didSet { d.set(hotKeyCode, forKey: K.hotKeyCode) } }

    @Published var activationMode: ActivationMode {
        didSet { d.set(activationMode.rawValue, forKey: K.activationMode) }
    }

    @Published var outputMode: OutputMode {
        didSet { d.set(outputMode.rawValue, forKey: K.outputMode) }
    }

    /// Whether the user has downloaded the speech model (gates auto-load so we
    /// never fetch on launch).
    @Published var modelDownloaded: Bool { didSet { d.set(modelDownloaded, forKey: K.modelDownloaded) } }

    @Published var capitalizeFirst: Bool { didSet { d.set(capitalizeFirst, forKey: K.capitalizeFirst) } }
    @Published var playSounds: Bool { didSet { d.set(playSounds, forKey: K.playSounds) } }
    @Published var showHUD: Bool { didSet { d.set(showHUD, forKey: K.showHUD) } }

    /// Live partial transcription while speaking. Off by default — uses more
    /// power (runs the model continuously); the inserted text is unchanged.
    @Published var livePreview: Bool { didSet { d.set(livePreview, forKey: K.livePreview) } }

    /// Chosen microphone device UID; `nil` = system default input.
    @Published var micDeviceUID: String? { didSet { d.set(micDeviceUID, forKey: K.micDeviceUID) } }

    @Published var replacements: [WordReplacement] { didSet { saveReplacements() } }

    private init() {
        hotKeyCode      = d.object(forKey: K.hotKeyCode) as? Int ?? 61
        activationMode  = ActivationMode(rawValue: d.string(forKey: K.activationMode) ?? "") ?? .hold
        outputMode      = OutputMode(rawValue: d.string(forKey: K.outputMode) ?? "") ?? .paste
        modelDownloaded = d.object(forKey: K.modelDownloaded) as? Bool ?? false
        capitalizeFirst = d.object(forKey: K.capitalizeFirst) as? Bool ?? true
        playSounds      = d.object(forKey: K.playSounds) as? Bool ?? true
        showHUD         = d.object(forKey: K.showHUD) as? Bool ?? true
        livePreview     = d.object(forKey: K.livePreview) as? Bool ?? false
        micDeviceUID    = d.string(forKey: K.micDeviceUID)
        replacements    = SettingsStore.loadReplacements(d)
    }

    private func saveReplacements() {
        if let data = try? JSONEncoder().encode(replacements) {
            d.set(data, forKey: K.replacements)
        }
    }

    private static func loadReplacements(_ d: UserDefaults) -> [WordReplacement] {
        guard let data = d.data(forKey: K.replacements),
              let list = try? JSONDecoder().decode([WordReplacement].self, from: data)
        else { return [] }
        return list
    }

    private enum K {
        static let hotKeyCode      = "hotKeyCode"
        static let activationMode  = "activationMode"
        static let outputMode      = "outputMode"
        static let modelDownloaded = "modelDownloaded"
        static let capitalizeFirst = "capitalizeFirst"
        static let playSounds      = "playSounds"
        static let showHUD         = "showHUD"
        static let livePreview     = "livePreview"
        static let micDeviceUID    = "micDeviceUID"
        static let replacements    = "replacements"
    }
}
