import SwiftUI
import AppKit

/// Observable state for the floating recording overlay.
@MainActor
final class HUDModel: ObservableObject {
    enum Phase { case listening, transcribing }
    @Published var phase: Phase = .listening
    @Published var level: Float = 0
    @Published var showPreview = false
    @Published var previewText = ""
    /// Current mic name — shown subtly only when more than one input exists.
    @Published var micLabel = ""

    func push(_ v: Float) { level = v }
    func resetLevels() { level = 0 }
}

/// Panel/content size for the HUD given its current mode.
func hudSize(preview: Bool, hasMic: Bool) -> CGSize {
    let base = preview ? CGSize(width: 420, height: 176) : CGSize(width: 180, height: 60)
    return CGSize(width: base.width, height: base.height + (hasMic ? 20 : 0))
}

/// A small borderless, non-activating floating panel shown near the bottom of
/// the screen while dictating — "Listening…" with a live level meter, then
/// "Transcribing…". Purely visual feedback; ignores mouse input.
@MainActor
final class RecordingHUD {
    let model = HUDModel()
    private var panel: NSPanel?

    func showListening(livePreview: Bool = false, micLabel: String = "") {
        model.phase = .listening
        model.resetLevels()
        model.showPreview = livePreview
        model.previewText = ""
        model.micLabel = micLabel
        ensurePanel()
        resize(livePreview: livePreview, hasMic: !micLabel.isEmpty)
        position()
        panel?.alphaValue = 0
        panel?.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            panel?.animator().alphaValue = 1
        }
    }

    func showTranscribing() {
        model.phase = .transcribing
    }

    func update(level: Float) {
        model.push(level)
    }

    func updatePreview(_ text: String) {
        model.previewText = text
    }

    /// Small pill by default; a wider card when showing live text; taller when
    /// a mic caption is shown.
    private func resize(livePreview: Bool, hasMic: Bool) {
        let s = hudSize(preview: livePreview, hasMic: hasMic)
        panel?.setContentSize(NSSize(width: s.width, height: s.height))
    }

    func hide() {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            panel.animator().alphaValue = 0
        } completionHandler: {
            panel.orderOut(nil)
        }
    }

    private func ensurePanel() {
        guard panel == nil else { return }
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 180, height: 60),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        p.isFloatingPanel = true
        p.level = .statusBar
        p.hasShadow = true
        p.isOpaque = false
        p.backgroundColor = .clear
        p.ignoresMouseEvents = true
        // `.canJoinAllSpaces` shows it on every Space (incl. over full-screen apps
        // via `.fullScreenAuxiliary`). Do NOT add `.stationary`: it makes the
        // WindowServer treat the panel like the static desktop and composite it
        // from a snapshot on non-origin Spaces — the HUD would appear but its wave
        // animation would be frozen there.
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = NSHostingView(rootView: HUDView(model: model))
        panel = p
    }

    private func position() {
        guard let panel, let screen = NSScreen.main else { return }
        let frame = screen.visibleFrame
        let size = panel.frame.size
        let x = frame.midX - size.width / 2
        let y = frame.minY + 80
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

/// The SwiftUI content of the HUD.
private struct HUDView: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        let size = hudSize(preview: model.showPreview, hasMic: !model.micLabel.isEmpty)
        VStack(spacing: 4) {
            if model.showPreview { previewCard } else { pill }
            if !model.micLabel.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "mic.fill").font(.system(size: 8))
                    Text(model.micLabel).lineLimit(1)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private var statusRow: some View {
        HStack(spacing: 10) {
            switch model.phase {
            case .listening:
                Circle().fill(.red).frame(width: 8, height: 8).shadow(color: .red, radius: 3)
                SiriWave(level: CGFloat(model.level)).frame(maxWidth: .infinity)
            case .transcribing:
                ProgressView().controlSize(.small)
                Text("Transcribing…")
                    .font(.callout.weight(.medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
            }
        }
    }

    private var pill: some View {
        statusRow
            .padding(.horizontal, 14)
            .frame(height: 42)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.15)))
            .frame(width: 180, height: 60)
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: model.phase)
    }

    private var previewCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            statusRow.frame(height: 26)
            // Scrolls itself to the newest text (panel ignores mouse), so long
            // dictation never runs off the bottom of the box.
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    Text(model.previewText.isEmpty ? "Listening…" : model.previewText)
                        .font(.callout)
                        .foregroundStyle(model.previewText.isEmpty ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Color.clear.frame(height: 1).id("bottom")
                }
                .onChange(of: model.previewText) { _, _ in
                    withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo("bottom", anchor: .bottom) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(14)
        .frame(width: 420, height: 176)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.15)))
    }
}
