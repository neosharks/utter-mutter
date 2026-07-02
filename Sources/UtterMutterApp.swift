import SwiftUI
import AppKit

@main
struct UtterMutterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var state = AppState.shared
    @ObservedObject private var settings = SettingsStore.shared

    var body: some Scene {
        MenuBarExtra {
            MenuContentView()
        } label: {
            Image(systemName: "waveform")
                .symbolEffect(.variableColor.iterative.reversing, isActive: state.isListening)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(settings)
        }
    }
}

/// The app delegate runs launch setup and keeps us as a menu-bar-only agent
/// (no Dock icon) even when launched directly via `swift run`.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        AppState.shared.bootstrap()
    }
}
