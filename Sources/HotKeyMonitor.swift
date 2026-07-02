import AppKit

/// Watches for a push-to-talk *modifier* key being pressed/released anywhere
/// on the system.
///
/// We use a modifier (default Right Option, keyCode 61) rather than a letter
/// key: modifiers don't type a character into the focused app, so we don't
/// have to intercept/swallow the event — a plain global monitor is enough.
/// The specific physical key is identified by `event.keyCode`, so Left vs
/// Right Option are distinguished even though they share the `.option` flag.
///
/// Receiving global key events requires Accessibility trust
/// (System Settings → Privacy & Security → Accessibility).
final class HotKeyMonitor {
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?

    /// The watched key. Changing it while running re-arms the monitor.
    var keyCode: UInt16 = 61 {
        didSet { if isRunning { restart() } }
    }

    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var isDown = false
    private var isRunning = false

    func start() {
        stop()
        isRunning = true

        let handler: (NSEvent) -> Void = { [weak self] event in
            guard let self else { return }
            Log.flow.info("flagsChanged keyCode=\(event.keyCode, privacy: .public) (watching \(self.keyCode, privacy: .public))")
            guard event.keyCode == self.keyCode else { return }
            // On flagsChanged, the key's modifier flag is present while held.
            let pressed = event.modifierFlags.contains(self.flag(for: self.keyCode))
            if pressed && !self.isDown {
                self.isDown = true
                DispatchQueue.main.async { self.onPress?() }
            } else if !pressed && self.isDown {
                self.isDown = false
                DispatchQueue.main.async { self.onRelease?() }
            }
        }

        // Global: events destined for *other* apps. Local: our own app.
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: handler)
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            handler(event)
            return event
        }
        Log.flow.info("hotkey monitor started (global=\(self.globalMonitor != nil, privacy: .public) local=\(self.localMonitor != nil, privacy: .public))")
    }

    func stop() {
        if let g = globalMonitor { NSEvent.removeMonitor(g) }
        if let l = localMonitor { NSEvent.removeMonitor(l) }
        globalMonitor = nil
        localMonitor = nil
        isDown = false
        isRunning = false
    }

    private func restart() { start() }

    /// Which modifier flag corresponds to a given physical key code.
    private func flag(for keyCode: UInt16) -> NSEvent.ModifierFlags {
        switch keyCode {
        case 58, 61: return .option      // Left / Right Option
        case 54, 55: return .command     // Right / Left Command
        case 59, 62: return .control     // Left / Right Control
        case 63:     return .function    // Fn (Globe)
        default:     return .option
        }
    }
}
