import SwiftUI

/// A continuously animated row of wave bars — a traveling sine, so it reads as
/// living "sound waves". `amplitude` (0…~1.4) scales the swing (feed it the mic
/// level while recording); `speed` sets the motion; `active` freezes it flat
/// when false. Driven by `TimelineView(.animation)` for buttery per-frame
/// motion without any animation bookkeeping.
struct AnimatedWaveBars: View {
    var amplitude: CGFloat = 0.5
    var speed: Double = 6
    var barCount: Int = 5
    var barWidth: CGFloat = 5
    var maxHeight: CGFloat = 40
    var gradient: [Color] = [.white, .white]

    var active: Bool = true

    var body: some View {
        TimelineView(.animation(paused: !active)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: barWidth * 0.85) {
                ForEach(0..<barCount, id: \.self) { i in
                    Capsule()
                        .fill(LinearGradient(colors: gradient, startPoint: .top, endPoint: .bottom))
                        .frame(width: barWidth, height: height(index: i, t: t))
                }
            }
            .frame(height: maxHeight, alignment: .center)
        }
    }

    private func height(index i: Int, t: Double) -> CGFloat {
        guard active else { return max(barWidth, maxHeight * 0.18) }
        // Two summed sines at different rates → organic, non-repetitive motion.
        let phase = Double(i) * 0.55
        let s1 = sin(t * speed + phase)
        let s2 = sin(t * speed * 0.5 + phase * 1.7)
        let s = (s1 * 0.68 + s2 * 0.32 + 1) / 2                 // 0…1
        let frac = 0.16 + Double(min(amplitude, 1.4)) * s
        return max(barWidth, maxHeight * CGFloat(frac))
    }
}

/// A Siri-style waveform: several colorful sine lines that flow, overlap, and
/// bulge in the middle. Amplitude tracks the live mic `level` (0…1), so the
/// lines visibly rise as you speak and settle to a faint idle ripple in
/// silence. Additive blending makes the overlaps glow.
struct SiriWave: View {
    /// Live mic level 0…1.
    var level: CGFloat

    // (color, spatial frequency, flow speed, amplitude factor)
    private let lines: [(color: Color, freq: Double, speed: Double, amp: Double)] = [
        (Color(red: 0.20, green: 0.85, blue: 1.00), 1.4,  1.1, 1.00),  // cyan
        (Color(red: 0.30, green: 0.50, blue: 1.00), 2.0, -0.9, 0.85),  // blue
        (Color(red: 0.65, green: 0.35, blue: 1.00), 1.1,  1.5, 0.90),  // purple
        (Color(red: 1.00, green: 0.35, blue: 0.75), 2.6, -1.3, 0.65),  // pink
    ]

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                ctx.blendMode = .plusLighter
                let w = size.width
                let h = size.height
                let mid = h / 2
                // Faint idle ripple in silence; rises sharply with the voice.
                let lv = max(0.04, min(1, level))

                for (i, line) in lines.enumerated() {
                    var path = Path()
                    let phase = t * line.speed + Double(i) * 1.3
                    var x: CGFloat = 0
                    let step: CGFloat = 2
                    while x <= w {
                        let rel = Double(x / max(w, 1))
                        let envelope = sin(Double.pi * rel)             // 0 at edges, 1 center
                        let wave = sin(rel * .pi * 2 * line.freq + phase)
                        let y = mid + CGFloat(wave * envelope) * (h * 0.46) * lv * CGFloat(line.amp)
                        if x == 0 { path.move(to: CGPoint(x: x, y: y)) }
                        else { path.addLine(to: CGPoint(x: x, y: y)) }
                        x += step
                    }
                    ctx.stroke(
                        path,
                        with: .color(line.color.opacity(0.9)),
                        style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }
}

/// A smooth flowing sine curve — used as a subtle "processing" motif.
struct FlowingWave: Shape {
    var phase: CGFloat
    var amplitude: CGFloat = 0.35
    var wavelengths: CGFloat = 1.6

    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let midY = rect.midY
        let amp = rect.height / 2 * amplitude
        let step: CGFloat = 2
        var x: CGFloat = 0
        p.move(to: CGPoint(x: 0, y: midY))
        while x <= rect.width {
            let rel = x / rect.width
            let y = midY + sin(rel * .pi * 2 * wavelengths + phase) * amp
            p.addLine(to: CGPoint(x: x, y: y))
            x += step
        }
        return p
    }
}
