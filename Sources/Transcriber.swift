import Foundation
import AVFoundation
import FluidAudio

/// Thin wrapper around FluidAudio's Parakeet ASR (verified against v0.15.4).
///
/// One model only: **Parakeet TDT 0.6b v2** — the English-only sibling of the
/// multilingual v3 model. Same 0.6B-param architecture and accuracy, English
/// only. Runs on the Apple Neural Engine. Nothing is fetched until the user
/// explicitly downloads it; after that it's cached locally and runs fully
/// offline.
///
/// v0.15.x API notes: `loadModels(_:)` replaces `initialize(models:)`, and
/// `transcribe(_:decoderState:language:)` needs an `inout TdtDecoderState`
/// (the old `source:` arg is gone).
actor Transcriber {
    /// The single model this app uses (English-only Parakeet v2).
    static let version: AsrModelVersion = .v2
    /// TDT decoder layers for the 0.6B models.
    private static let decoderLayers = 2

    private var asr: AsrManager?
    private var models: AsrModels?

    // Optional live-preview streaming engine (opt-in), reusing the same model.
    private var live: SlidingWindowAsrManager?

    var isLoaded: Bool { asr != nil }

    /// Download the model bundle, reporting 0…1 progress. No-op if already
    /// cached. Does NOT load it into memory.
    func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        _ = try await AsrModels.download(version: Self.version) { p in
            progress(p.fractionCompleted)
        }
    }

    /// Load the model into memory. Uses the local cache; only fetches if the
    /// files are missing (they won't be once the user has downloaded).
    func load() async throws {
        guard asr == nil else { return }
        let m = try await AsrModels.downloadAndLoad(version: Self.version)
        let manager = AsrManager()
        try await manager.loadModels(m)
        asr = manager
        models = m
    }

    /// Transcribe a recorded audio file to text.
    func transcribe(url: URL) async throws -> String {
        try await load()
        guard let asr else { return "" }
        var state = try TdtDecoderState(decoderLayers: Self.decoderLayers)
        let result = try await asr.transcribe(url, decoderState: &state, language: nil)
        return result.text
    }

    // MARK: - Live preview (opt-in)

    /// Start a sliding-window streaming session reusing the loaded model.
    ///
    /// The default config (11s chunk + 2s right context) only emits a partial
    /// after ~13s of speech — useless for short dictations. Use a small chunk
    /// so partials appear every ~1.5s while you talk. Preview quality is a bit
    /// lower than batch, which is fine: the *inserted* text is still batch.
    func startLive() async throws {
        try await load()
        guard let models else { return }
        let cfg = SlidingWindowAsrConfig(
            chunkSeconds: 1.5,
            hypothesisChunkSeconds: 1.0,
            leftContextSeconds: 2.0,
            rightContextSeconds: 1.0,
            minContextForConfirmation: 3.0,
            confirmationThreshold: 0.85)
        let mgr = SlidingWindowAsrManager(config: cfg)
        try await mgr.loadModels(models)
        try await mgr.startStreaming()
        live = mgr
    }

    /// Feed one mic buffer into the live session (ordered; call serially).
    func feedLive(_ buffer: AVAudioPCMBuffer) async {
        await live?.streamAudio(buffer)
    }

    /// A stream of combined (confirmed + volatile) partial transcripts.
    func livePreviewStream() -> AsyncStream<String> {
        AsyncStream { continuation in
            guard let live else { continuation.finish(); return }
            Task {
                for await _ in await live.transcriptionUpdates {
                    let c = await live.confirmedTranscript
                    let v = await live.volatileTranscript
                    continuation.yield([c, v].filter { !$0.isEmpty }.joined(separator: " "))
                }
                continuation.finish()
            }
        }
    }

    /// Tear down the live session.
    func stopLive() async {
        if let live {
            await live.cancel()
            await live.cleanup()
        }
        live = nil
    }
}
