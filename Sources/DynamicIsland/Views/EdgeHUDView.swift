import SwiftUI

struct EdgeHUDView: View {
    let payload: HUDPayload

    var body: some View {
        let level = CGFloat(min(max(payload.value ?? 0, 0), 1))
        let fillHeight = level >= 0.999 ? 140 : 140 * level

        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(Color.black.opacity(0.65))

            Rectangle()
                .fill(.white)
                .frame(height: fillHeight)
                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: level)
        }
        .frame(width: 36, height: 140)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5)
        )
        .overlay(alignment: .bottom) {
            Image(systemName: payload.kind == .volume
                ? (payload.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                : payload.iconName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(level > 0.12 ? Color.black.opacity(0.82) : .white)
                .padding(.bottom, 12)
        }
        .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
        .allowsHitTesting(false)
    }
}
