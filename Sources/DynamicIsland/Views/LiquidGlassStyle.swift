import AppKit
import SwiftUI

struct LiquidGlassDistortionView: View {
    var strength: Float = 10

    var body: some View {
        GeometryReader { proxy in
            MacGlassBlurView()
                .distortionEffect(
                    ShaderLibrary.glassRefraction(
                        .float2(Float(proxy.size.width), Float(proxy.size.height)),
                        .float(strength)
                    ),
                    maxSampleOffset: CGSize(width: 28, height: 28)
                )
        }
    }
}

struct MacGlassBlurView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
