import AVFoundation
import AudioToolbox

/// Records the microphone to a temporary file while the push-to-talk key is
/// held, and reports a live input level (0…1) for the recording HUD.
///
/// We write in the input hardware's native format and let FluidAudio
/// down-convert to 16 kHz mono Float32 when we hand it the file URL — that
/// avoids the classic "empty transcript" bug from hand-rolling the resample.
final class AudioRecorder {
    /// Called on the main thread with a smoothed 0…1 mic level while recording.
    var onLevel: ((Float) -> Void)?
    /// Called on the audio thread with each captured buffer (for live preview).
    /// Left nil unless live preview is on.
    var onBuffer: ((AVAudioPCMBuffer) -> Void)?

    private let engine = AVAudioEngine()
    private var file: AVAudioFile?
    private(set) var fileURL: URL?
    private var smoothed: Float = 0

    func start(deviceUID: String? = nil) throws {
        do {
            try configureAndStart(deviceUID: deviceUID)
        } catch {
            // After sleep/wake or an audio-device change the engine can wedge
            // (bad input format, stale device). Reset and try once more.
            reset()
            try configureAndStart(deviceUID: deviceUID)
        }
    }

    private func configureAndStart(deviceUID: String?) throws {
        let input = engine.inputNode
        input.removeTap(onBus: 0)  // no-op if none; guards against a stale tap

        // Route capture to a specific input device if the user picked one.
        if let uid = deviceUID, let devID = AudioDevices.deviceID(forUID: uid), let au = input.audioUnit {
            var id = devID
            AudioUnitSetProperty(au, kAudioOutputUnitProperty_CurrentDevice,
                                 kAudioUnitScope_Global, 0, &id,
                                 UInt32(MemoryLayout<AudioDeviceID>.size))
        }

        let format = input.outputFormat(forBus: 0)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("uttermutter-\(UUID().uuidString).caf")
        fileURL = url
        file = try AVAudioFile(forWriting: url, settings: format.settings)
        smoothed = 0

        // Smaller buffer → more frequent level callbacks → smoother live wave.
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            try? self.file?.write(from: buffer)
            self.reportLevel(buffer)
            self.onBuffer?(buffer)
        }

        engine.prepare()
        try engine.start()
    }

    /// Stops recording and returns the URL of the captured audio.
    @discardableResult
    func stop() -> URL? {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        file = nil  // closing the AVAudioFile flushes it to disk
        DispatchQueue.main.async { self.onLevel?(0) }
        return fileURL
    }

    /// Tear the engine down to a clean state (e.g. after the machine wakes).
    func reset() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        engine.reset()
    }

    private func reportLevel(_ buffer: AVAudioPCMBuffer) {
        guard let ch = buffer.floatChannelData?[0] else { return }
        let n = Int(buffer.frameLength)
        guard n > 0 else { return }
        var sum: Float = 0
        for i in 0..<n { let s = ch[i]; sum += s * s }
        let rms = (sum / Float(n)).squareRoot()
        // Speech RMS is small; boost hard and apply a perceptual curve so quiet
        // speech still visibly moves the wave. Light smoothing keeps it snappy.
        let boosted = min(1, powf(rms * 22, 0.7))
        smoothed = smoothed * 0.55 + boosted * 0.45
        let out = smoothed
        DispatchQueue.main.async { self.onLevel?(out) }
    }
}
