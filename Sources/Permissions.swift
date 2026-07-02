import AVFoundation
import AppKit

enum Permissions {
    /// Prompts for microphone access on first call; returns whether granted.
    static func requestMicrophone() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        default:
            return false
        }
    }

    /// Returns whether the app is trusted for Accessibility.
    /// Pass prompt: true to open the system prompt when it isn't.
    @discardableResult
    static func ensureAccessibility(prompt: Bool) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Prompt for mic if undecided; otherwise open the Microphone settings pane.
    static func enableMicrophone() {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .notDetermined:
            Task { _ = await AVCaptureDevice.requestAccess(for: .audio) }
        case .authorized:
            break
        default:
            openSettings(pane: "Privacy_Microphone")
        }
    }

    static func openAccessibilitySettings() { openSettings(pane: "Privacy_Accessibility") }

    private static func openSettings(pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}
