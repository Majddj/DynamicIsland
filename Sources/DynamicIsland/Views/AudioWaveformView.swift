import SwiftUI

struct AudioWaveformView: View {
    let isPlaying: Bool
    var barCount: Int = 5
    var color: Color = Color(red: 0.58, green: 0.68, blue: 0.76)
    var liveBands: [CGFloat]? = nil

    var body: some View {
        if let liveBands, !liveBands.isEmpty, isPlaying, liveBands.max() ?? 0 > 0.03 {
            HStack(spacing: 2.5) {
                ForEach(0..<barCount, id: \.self) { index in
                    let bandIdx = min(index, liveBands.count - 1)
                    let level = min(max(liveBands[bandIdx], 0.08), 1.0)
                    let height = 3.5 + level * 14.5
                    Capsule()
                        .fill(color)
                        .frame(width: 2.5, height: height)
                        .animation(.interpolatingSpring(stiffness: 420, damping: 24), value: level)
                }
            }
            .frame(height: 18)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isPlaying)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                HStack(spacing: 2.5) {
                    ForEach(0..<barCount, id: \.self) { index in
                        let phase = Double(index) * 1.35
                        // Organic multi-harmonic beat fallback when live tap has no permission/signal
                        let pulse = pow(max(0, sin(t * 6.2 + phase * 0.4)), 2.0)
                        let detail = sin(t * 11.4 + phase) * 0.35 + 0.5
                        let wave = isPlaying ? min(1.0, pulse * 0.65 + detail * 0.35) : 0.12
                        let height = 3.5 + CGFloat(wave) * 14.0
                        Capsule()
                            .fill(color)
                            .frame(width: 2.5, height: height)
                            .animation(.easeInOut(duration: 0.12), value: isPlaying)
                    }
                }
                .frame(height: 18)
            }
        }
    }
}
