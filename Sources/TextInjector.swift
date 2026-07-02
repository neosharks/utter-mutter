import AppKit
import Carbon.HIToolbox

/// Delivers transcribed text to the focused app. Three strategies:
///   • `.paste`    — stash the clipboard, set our text, synthesize ⌘V, restore.
///   • `.type`     — synthesize the characters directly (for apps that block
///                   programmatic paste, e.g. some password/secure fields).
///   • `.copyOnly` — just put it on the clipboard; the user pastes manually.
///
/// `.paste` and `.type` require Accessibility permission to post keystrokes.
enum TextInjector {
    static func deliver(_ text: String, mode: OutputMode) {
        switch mode {
        case .paste:    paste(text)
        case .type:     typeOut(text)
        case .copyOnly: copyToClipboard(text)
        }
    }

    // MARK: Paste

    private static func paste(_ text: String) {
        let pb = NSPasteboard.general
        let saved = pb.string(forType: .string)

        pb.clearContents()
        pb.setString(text, forType: .string)

        pressCommandV()

        // Restore the previous clipboard after the paste has landed.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            pb.clearContents()
            if let saved { pb.setString(saved, forType: .string) }
        }
    }

    private static func pressCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let key = CGKeyCode(kVK_ANSI_V)
        let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true)
        down?.flags = .maskCommand
        let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }

    // MARK: Type

    private static func typeOut(_ text: String) {
        let source = CGEventSource(stateID: .combinedSessionState)
        for ch in text {
            var utf16 = Array(String(ch).utf16)
            let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true)
            down?.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: &utf16)
            down?.post(tap: .cghidEventTap)
            let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
            up?.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: &utf16)
            up?.post(tap: .cghidEventTap)
        }
    }

    // MARK: Copy only

    private static func copyToClipboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }
}
