import SwiftUI

struct EdgeHUDView: View {
    let payload: HUDPayload
    @State private var displayedLevel: CGFloat = 0
    @State private var isPresented = false

    var body: some View {
        let targetLevel = CGFloat(min(max(payload.value ?? 0, 0), 1))

        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(Color.black.opacity(0.65))
            Rectangle()
                .fill(.white)
                .fill(.white)
                .frame(height: 140 * displayedLevel)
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
                .foregroundStyle(displayedLevel > 0.12 ? Color.black.opacity(0.82) : .white)
                .padding(.bottom, 12)
        }
        .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
        .scaleEffect(isPresented ? 1 : 0.88)
        .opacity(isPresented ? 1 : 0)
        .offset(x: isPresented ? 0 : 14)
        .onAppear {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                displayedLevel = targetLevel
                isPresented = true
            }
        }
        .onChange(of: targetLevel) { _, newValue in
            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                displayedLevel = newValue
            }
        }
        .allowsHitTesting(false)
    }
}
