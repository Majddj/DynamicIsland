import SwiftUI

struct HUDView: View {
    let payload: HUDPayload
    var volume: Float = 0.5
    var isMuted: Bool = false
    var brightness: Float = 0.5
    @State private var spin3D = false
    @State private var ringProgress: CGFloat = 0

    var body: some View {
        if payload.kind == .bluetooth {
            bluetoothHUD
        } else if payload.kind == .volume || payload.kind == .brightness {
            levelHUD
        } else {
            standardHUD
        }
    }

    /// Volume on the left wing, brightness on the right wing, both as horizontal sliders.
    private var levelHUD: some View {
        HStack(spacing: 0) {
            levelSide(
                icon: isMuted ? "speaker.slash.fill"
                    : (volume < 0.33 ? "speaker.wave.1.fill" : (volume < 0.66 ? "speaker.wave.2.fill" : "speaker.wave.3.fill")),
                level: isMuted ? 0 : volume,
                active: payload.kind == .volume
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 22)

            Color.clear
                .frame(width: NotchGeometry.current().notchWidth)

            levelSide(
                icon: brightness < 0.35 ? "sun.min.fill" : "sun.max.fill",
                level: brightness,
                active: payload.kind == .brightness
            )
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 22)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func levelSide(icon: String, level: Float, active: Bool) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(active ? 1 : 0.7))
                .frame(width: 16)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.18))
                    Capsule()
                        .fill(.white.opacity(active ? 1 : 0.7))
                        .frame(width: max(5, geo.size.width * CGFloat(min(max(level, 0), 1))))
                }
            }
            .frame(height: 5)
            .animation(.interpolatingSpring(stiffness: 420, damping: 22), value: level)
        }
        .frame(maxWidth: 110)
    }

    private var standardSideVerticalHUD: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Color.white.opacity(0.16))

            if let value = payload.value {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(.white)
                    .frame(height: 28 * CGFloat(min(max(value, 0), 1)))
                    .animation(.interpolatingSpring(stiffness: 420, damping: 22), value: value)
            }
        }
        .frame(width: 5, height: 28)
    }

    private var bluetoothHUD: some View {
        let rawLevel = min(max(payload.value ?? 1.0, 0.01), 1.0)
        let level = CGFloat(rawLevel)
        let percent = Int(round(rawLevel * 100))
        let ringColor: Color = level < 0.2 ? .red : (level < 0.4 ? .yellow : Color(red: 0.38, green: 0.92, blue: 0.56))
        let is3D = AppSettings.shared.headphoneHUDStyle == .threeD

        return HStack(spacing: 14) {
            // Left: 3D rotating or 2D AirPods icon
            Group {
                if is3D {
                    Image(systemName: payload.iconName)
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.white, Color(white: 0.72), .white],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .shadow(color: .white.opacity(0.25), radius: 5, y: 1)
                        .rotation3DEffect(
                            .degrees(spin3D ? 360 : 0),
                            axis: (x: 0.08, y: 1, z: 0),
                            perspective: 0.55
                        )
                        .onAppear {
                            spin3D = false
                            withAnimation(.easeInOut(duration: 1.6)) {
                                spin3D = true
                            }
                        }
                } else {
                    Image(systemName: payload.iconName)
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 40, height: 36)

            // Middle: "Connected" + Device Name (iPhone Dynamic Island style)
            VStack(alignment: .leading, spacing: 2) {
                Text(payload.subtitle ?? "Connected")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                Text(payload.title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            // Right: circular battery ring with numeric percentage inside (iPhone AirPods style)
            ZStack {
                Circle()
                    .stroke(ringColor.opacity(0.22), lineWidth: 3.6)
                Circle()
                    .trim(from: 0, to: ringProgress)
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 3.6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(percent)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(ringColor)
                    .monospacedDigit()
            }
            .frame(width: 40, height: 40)
            .onAppear {
                ringProgress = 0
                withAnimation(.spring(response: 0.55, dampingFraction: 0.78)) {
                    ringProgress = level
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, NotchGeometry.current().hasPhysicalNotch ? 18 : 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var standardHUD: some View {
        HStack(spacing: 0) {
            // Left wing: icon near the left edge of the island
            HStack(spacing: 6) {
                Image(systemName: payload.iconName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(payload.isMuted ? .red : payload.accentColor)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 22)

            // Center space reserved for physical notch/camera
            Color.clear
                .frame(width: NotchGeometry.current().notchWidth)

            // Right wing: vertical white level marker from the iPhone-style reference
            HStack(spacing: 0) {
                if let value = payload.value {
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(.white.opacity(0.16))
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(.white)
                            .frame(height: max(3, 28 * CGFloat(min(max(value, 0), 1))))
                            .animation(.interpolatingSpring(stiffness: 420, damping: 22), value: value)
                    }
                    .frame(width: 5, height: 28)
                } else {
                    Text(payload.subtitle ?? payload.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
