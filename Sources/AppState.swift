import SwiftUI
import AppKit
import Combine
import AVFoundation
import ApplicationServices

/// Central coordinator. Owns the recorder, transcriber, hotkey monitor and
/// HUD, and drives the flow: key down → record, key up → transcribe → insert.
/// Everything runs on-device; nothing leaves the machine.
@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var status: String = "Starting…"
    @Published var lastText: String = ""
    @Published var isListening: Bool = false
    @Published var modelReady: Bool = false
    @Published var isTranscribing: Bool = false
    @Published var isDownloading: Bool = false
    @Published var downloadProgress: Double = 0
    /// Live partial transcript while speaking (only when live preview is on).
    @Published var previewText: String = ""
    /// Live mic level 0…1 while recording — drives the button + HUD animation.
    @Published var level: Float = 0

    /// Whether the speech model has been downloaded (mirrors settings).
    var modelDownloaded: Bool { settings.modelDownloaded }

    // Live permission status, surfaced in the popover.
    @Published var accessibilityTrusted: Bool = false
    @Published var micAuthorized: Bool = false

    private let recorder = AudioRecorder()
    private let transcriber = Transcriber()
    private let hotkey = HotKeyMonitor()
    private let hud = RecordingHUD()
    private let settings = SettingsStore.shared
    private var cancellables = Set<AnyCancellable>()
    private var wasTrusted = false
    private var peakLevel: Float = 0

    // Live-preview streaming plumbing (only used when the setting is on).
    private var bufferContinuation: AsyncStream<AVAudioPCMBuffer>.Continuation?
    private var liveTask: Task<Void, Never>?
    private var feedTask: Task<Void, Never>?

    private init() {}

    /// Called once at launch.
    func bootstrap() {
        // Accessibility is needed both to receive the global hotkey and to insert text.
        let trusted = Permissions.ensureAccessibility(prompt: true)
        wasTrusted = trusted
        Log.flow.info("bootstrap: accessibility trusted=\(trusted, privacy: .public)")
        if !trusted {
            status = "Grant Accessibility, then relaunch"
        }

        Task { _ = await Permissions.requestMicrophone() }
        refreshPermissions()

        // Poll permissions; if Accessibility flips on while running, re-arm the
        // global hotkey so the user doesn't have to relaunch.
        Timer.publish(every: 1.5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.permissionTick() }
            .store(in: &cancellables)

        recorder.onLevel = { [weak self] level in
            guard let self else { return }
            self.level = level
            self.peakLevel = max(self.peakLevel, level)
            self.hud.update(level: level)
        }

        hotkey.onPress = { [weak self] in self?.handlePress() }
        hotkey.onRelease = { [weak self] in self?.handleRelease() }
        hotkey.keyCode = UInt16(settings.hotKeyCode)
        hotkey.start()

        // After sleep/wake the global key monitor and audio engine can go stale.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleWake() }
        }

        observeSettings()

        // Never download at launch. Only load if the user already downloaded.
        if settings.modelDownloaded {
            warmUpModel()
        } else {
            status = "Tap Download to get the English model"
            Log.flow.info("model not downloaded — waiting for user")
        }
    }

    /// Load the (already-downloaded) model so the first dictation isn't slow.
    private func warmUpModel() {
        modelReady = false
        status = "Loading model…"
        Task {
            do {
                try await transcriber.load()
                self.modelReady = true
                self.status = "Ready"
                Log.flow.info("model loaded, ready")
            } catch {
                self.status = "Model load failed: \(error.localizedDescription)"
                Log.flow.error("model load failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// User-triggered one-time download of the English model, then load it.
    func downloadModel() {
        guard !isDownloading, !modelReady else { return }
        isDownloading = true
        downloadProgress = 0
        status = "Downloading model…"
        Log.flow.info("download started")
        Task {
            do {
                try await transcriber.download { fraction in
                    Task { @MainActor in self.downloadProgress = fraction }
                }
                self.settings.modelDownloaded = true
                self.isDownloading = false
                Log.flow.info("download complete")
                self.warmUpModel()
            } catch {
                self.isDownloading = false
                self.status = "Download failed: \(error.localizedDescription)"
                Log.flow.error("download failed: \(error.localizedDescription, privacy: .public)")
                if self.settings.playSounds { Sounds.error() }
            }
        }
    }

    /// Refresh cached permission flags for the UI.
    func refreshPermissions() {
        accessibilityTrusted = AXIsProcessTrusted()
        micAuthorized = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    /// Re-arm after the machine wakes: the global monitor can stop delivering
    /// events and the audio engine can wedge with a stale device.
    private func handleWake() {
        Log.flow.info("system woke — re-arming hotkey + resetting audio engine")
        if isListening { isListening = false; hud.hide(); stopLivePreview() }
        recorder.reset()
        hotkey.stop()
        hotkey.keyCode = UInt16(settings.hotKeyCode)
        hotkey.start()
        refreshPermissions()
        if modelReady { status = "Ready" }
    }

    private func permissionTick() {
        refreshPermissions()
        if accessibilityTrusted && !wasTrusted {
            // Trust just granted — restart the monitor so events flow now.
            Log.flow.info("accessibility became trusted — re-arming hotkey")
            hotkey.stop()
            hotkey.keyCode = UInt16(settings.hotKeyCode)
            hotkey.start()
            if status.hasPrefix("Grant Accessibility") { status = modelReady ? "Ready" : "Loading model…" }
        }
        wasTrusted = accessibilityTrusted
    }

    private func observeSettings() {
        // Re-arm the hotkey when the chosen key changes.
        settings.$hotKeyCode
            .sink { [weak self] code in self?.hotkey.keyCode = UInt16(code) }
            .store(in: &cancellables)
    }

    // MARK: Activation

    /// A key press means different things depending on the activation mode.
    private func handlePress() {
        Log.flow.info("hotkey PRESS (mode=\(self.settings.activationMode.rawValue, privacy: .public))")
        switch settings.activationMode {
        case .hold:
            startRecording()
        case .toggle:
            if isListening { stopAndTranscribe() } else { startRecording() }
        }
    }

    private func handleRelease() {
        Log.flow.info("hotkey RELEASE (mode=\(self.settings.activationMode.rawValue, privacy: .public))")
        // Only hold-to-talk cares about release.
        if settings.activationMode == .hold { stopAndTranscribe() }
    }

    // MARK: Record → transcribe → insert

    /// Manual start/stop toggle exposed to the menu, independent of the hotkey.
    func toggleFromMenu() {
        if isListening { stopAndTranscribe() } else { startRecording() }
    }

    // MARK: Live preview (opt-in)

    private func startLivePreview() {
        Log.flow.info("live preview: starting")
        let (stream, cont) = AsyncStream<AVAudioPCMBuffer>.makeStream()
        bufferContinuation = cont
        var fed = 0
        // Copy each tap buffer (only valid during the callback) and yield it in
        // order — the streaming consumer reads it asynchronously later.
        recorder.onBuffer = { buffer in
            if let copy = AppState.copyBuffer(buffer) { cont.yield(copy) }
        }
        // Feed serially into the streaming engine.
        feedTask = Task { [transcriber] in
            for await buffer in stream {
                await transcriber.feedLive(buffer)
                fed += 1
            }
            Log.flow.info("live preview: fed \(fed, privacy: .public) buffers total")
        }
        // Start streaming and pump partial transcripts into the HUD.
        liveTask = Task {
            do {
                try await transcriber.startLive()
                Log.flow.info("live preview: streaming started, awaiting updates")
                var updates = 0
                for await text in await transcriber.livePreviewStream() {
                    updates += 1
                    if updates <= 3 { Log.flow.info("live preview update #\(updates, privacy: .public): \"\(text, privacy: .public)\"") }
                    self.previewText = text
                    self.hud.updatePreview(text)
                }
                Log.flow.info("live preview: stream ended after \(updates, privacy: .public) updates")
            } catch {
                Log.flow.error("live preview failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Deep-copy a tap buffer (float PCM) so it stays valid after the callback.
    nonisolated static func copyBuffer(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: b.frameCapacity) else { return nil }
        copy.frameLength = b.frameLength
        let frames = Int(b.frameLength)
        if let src = b.floatChannelData, let dst = copy.floatChannelData {
            for ch in 0..<Int(b.format.channelCount) {
                memcpy(dst[ch], src[ch], frames * MemoryLayout<Float>.size)
            }
        }
        return copy
    }

    private func stopLivePreview() {
        recorder.onBuffer = nil
        bufferContinuation?.finish()
        bufferContinuation = nil
        feedTask?.cancel(); feedTask = nil
        liveTask?.cancel(); liveTask = nil
        previewText = ""
        Task { [transcriber] in await transcriber.stopLive() }
    }

    private func startRecording() {
        guard !isListening else { return }
        guard modelReady else {
            Log.flow.info("startRecording skipped — model not ready")
            status = "Model still loading…"
            return
        }
        // Don't record silence: if the mic isn't authorized, prompt instead.
        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        Log.flow.info("mic auth status at record = \(micStatus.rawValue, privacy: .public) (3=authorized)")
        guard micStatus == .authorized else {
            Log.flow.error("mic NOT authorized (\(micStatus.rawValue, privacy: .public)) — prompting, not recording")
            status = "Allow Microphone, then try again"
            Permissions.enableMicrophone()
            refreshPermissions()
            if settings.playSounds { Sounds.error() }
            return
        }
        do {
            peakLevel = 0
            try recorder.start(deviceUID: settings.micDeviceUID)
            isListening = true
            status = "Listening…"
            Log.flow.info("recording started")
            if settings.showHUD {
                // Only name the mic when there's a choice to be made.
                let inputs = AudioDevices.inputDevices()
                let label = inputs.count > 1
                    ? (AudioDevices.currentInputName(preferredUID: settings.micDeviceUID) ?? "")
                    : ""
                hud.showListening(livePreview: settings.livePreview, micLabel: label)
            }
            Log.flow.info("livePreview setting = \(self.settings.livePreview, privacy: .public)")
            if settings.livePreview { startLivePreview() }
            if settings.playSounds { Sounds.start() }
        } catch {
            Log.flow.error("mic start failed: \(error.localizedDescription, privacy: .public)")
            status = "Mic error: \(error.localizedDescription)"
            if settings.playSounds { Sounds.error() }
        }
    }

    private func stopAndTranscribe() {
        guard isListening else { return }
        isListening = false
        level = 0
        stopLivePreview()
        if settings.playSounds { Sounds.done() }

        guard let url = recorder.stop() else {
            Log.flow.error("recorder.stop returned nil URL")
            hud.hide()
            status = "Ready"
            return
        }
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let bytes = (attrs?[.size] as? Int) ?? 0
        Log.flow.info("recorded file size=\(bytes, privacy: .public) bytes, peak mic level=\(self.peakLevel, privacy: .public)")
        status = "Transcribing…"
        isTranscribing = true
        hud.showTranscribing()

        let capitalize = settings.capitalizeFirst
        let replacements = settings.replacements
        let outputMode = settings.outputMode

        Task {
            defer { try? FileManager.default.removeItem(at: url) }
            do {
                let raw = try await transcriber.transcribe(url: url)
                let text = TextFormatter.format(
                    raw, capitalizeFirst: capitalize, replacements: replacements)
                Log.flow.info("transcript raw=\"\(raw, privacy: .public)\" -> formatted len=\(text.count, privacy: .public)")

                self.hud.hide()
                self.status = "Ready"
                self.isTranscribing = false
                self.lastText = text

                if text.isEmpty {
                    Log.flow.error("empty transcript — nothing to insert (silent recording?)")
                } else {
                    Log.flow.info("inserting via \(outputMode.rawValue, privacy: .public), trusted=\(AXIsProcessTrusted(), privacy: .public)")
                    TextInjector.deliver(text, mode: outputMode)
                }
            } catch {
                Log.flow.error("transcribe failed: \(error.localizedDescription, privacy: .public)")
                self.hud.hide()
                self.isTranscribing = false
                self.status = "Error: \(error.localizedDescription)"
                if self.settings.playSounds { Sounds.error() }
            }
        }
    }
}
