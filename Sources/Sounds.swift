import AVFoundation

/// Soft synthesized UI tones — pleasant two-note chimes instead of the stock
/// system beeps. Rendered to an in-memory WAV and played via `AVAudioPlayer`.
///
/// Important: we deliberately do NOT use a live `AVAudioEngine` for playback.
/// Running an output engine alongside the recording input engine silences mic
/// capture on macOS. `AVAudioPlayer` coexists with the capture engine cleanly.
enum Sounds {
    static func start() { SoundPlayer.shared.play([(784, 0.075), (1046.5, 0.13)], volume: 0.28) }
    static func done()  { SoundPlayer.shared.play([(1046.5, 0.07), (784, 0.13)], volume: 0.22) }
    static func error() { SoundPlayer.shared.play([(392, 0.12), (311.1, 0.2)], volume: 0.3) }
}

final class SoundPlayer {
    static let shared = SoundPlayer()
    private let sampleRate = 44_100
    private var players: [AVAudioPlayer] = []   // keep references alive while playing

    private init() {}

    /// Play a sequence of `(frequencyHz, seconds)` notes as one smooth chime.
    func play(_ notes: [(freq: Double, dur: Double)], volume: Float) {
        let samples = render(notes: notes, volume: volume)
        guard !samples.isEmpty, let player = try? AVAudioPlayer(data: wav(samples)) else { return }
        players.removeAll { !$0.isPlaying }
        players.append(player)
        player.play()
    }

    private func render(notes: [(freq: Double, dur: Double)], volume: Float) -> [Float] {
        let sr = Double(sampleRate)
        var out: [Float] = []
        for note in notes {
            let n = Int(sr * note.dur)
            let w = 2 * Double.pi * note.freq
            let attack = 0.006
            let decayK = 5.0 / note.dur
            out.reserveCapacity(out.count + n)
            for i in 0..<n {
                let t = Double(i) / sr
                let env = t < attack ? t / attack : exp(-(t - attack) * decayK)
                let s = (sin(w * t) * 0.82 + sin(2 * w * t) * 0.18) * env
                out.append(Float(s) * volume)
            }
        }
        return out
    }

    /// Wrap Float samples in a minimal 16-bit mono PCM WAV container.
    private func wav(_ samples: [Float]) -> Data {
        let dataSize = samples.count * 2
        var d = Data()
        d.ascii("RIFF"); d.leU32(UInt32(36 + dataSize)); d.ascii("WAVE")
        d.ascii("fmt "); d.leU32(16); d.leU16(1); d.leU16(1)
        d.leU32(UInt32(sampleRate)); d.leU32(UInt32(sampleRate * 2)); d.leU16(2); d.leU16(16)
        d.ascii("data"); d.leU32(UInt32(dataSize))
        for s in samples {
            let v = Int16(max(-1, min(1, s)) * 32_767)
            d.leI16(v)
        }
        return d
    }
}

private extension Data {
    mutating func ascii(_ s: String) { append(Data(s.utf8)) }
    mutating func leU32(_ v: UInt32) { var x = v.littleEndian; append(Data(bytes: &x, count: 4)) }
    mutating func leU16(_ v: UInt16) { var x = v.littleEndian; append(Data(bytes: &x, count: 2)) }
    mutating func leI16(_ v: Int16)  { var x = v.littleEndian; append(Data(bytes: &x, count: 2)) }
}
