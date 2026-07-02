import Foundation
import AVFoundation
import FluidAudio

// Headless ASR verifier.
//   swift run UtterMutterVerify <audio-file>            # batch transcribe
//   swift run UtterMutterVerify <audio-file> --stream    # sliding-window streaming

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write(Data((msg + "\n").utf8))
    exit(1)
}

let args = CommandLine.arguments
guard args.count > 1 else { fail("usage: UtterMutterVerify <audio-file> [--stream]") }
let url = URL(fileURLWithPath: args[1])
guard FileManager.default.fileExists(atPath: url.path) else { fail("no such file: \(url.path)") }
let streaming = args.contains("--stream")

do {
    print("→ Loading Parakeet v2 (English, int8)…")
    let models = try await AsrModels.downloadAndLoad(version: .v2)

    if streaming {
        // Same small-chunk config the app uses for live preview.
        let cfg = SlidingWindowAsrConfig(
            chunkSeconds: 1.5, hypothesisChunkSeconds: 1.0,
            leftContextSeconds: 2.0, rightContextSeconds: 1.0,
            minContextForConfirmation: 3.0, confirmationThreshold: 0.85)
        let mgr = SlidingWindowAsrManager(config: cfg)
        try await mgr.loadModels(models)
        try await mgr.startStreaming()

        // Count mid-stream updates (before finish) — this is what the app relies on.
        actor Counter { var n = 0; func inc() { n += 1 } }
        let counter = Counter()
        let printer = Task {
            for await _ in await mgr.transcriptionUpdates {
                await counter.inc()
                let c = await mgr.confirmedTranscript
                let v = await mgr.volatileTranscript
                print("   partial: [\(c)] (\(v))")
            }
        }

        // Feed in 2048-frame chunks, like the app's mic tap.
        let file = try AVAudioFile(forReading: url)
        let fmt = file.processingFormat
        let chunk: AVAudioFrameCount = 2048
        while file.framePosition < file.length {
            guard let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: chunk) else { break }
            try file.read(into: buf, frameCount: chunk)
            if buf.frameLength == 0 { break }
            mgr.streamAudio(buf)
            try await Task.sleep(nanoseconds: 40_000_000)
        }

        let midCount = await counter.n
        print(">>> updates DURING streaming (before finish): \(midCount)")
        let final = try await mgr.finish()
        printer.cancel()
        print("──────────────────────────────────────────")
        print("STREAMING FINAL: \(final)")
        print("──────────────────────────────────────────")
        if midCount == 0 { fail("no mid-stream updates — live preview would stay blank") }
        print("✓ Streaming emits live partials with v2.")
    } else {
        let asr = AsrManager()
        try await asr.loadModels(models)
        var state = try TdtDecoderState(decoderLayers: 2)
        let result = try await asr.transcribe(url, decoderState: &state, language: nil)
        print("TRANSCRIPT: \(result.text)  (conf \(result.confidence))")
        if result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { fail("empty transcript") }
        print("✓ Batch ASR works.")
    }
} catch {
    fail("ERROR: \(error)")
}
