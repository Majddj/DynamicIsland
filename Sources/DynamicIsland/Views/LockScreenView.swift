import AppKit
import SwiftUI

private struct RoundedGlassBlurView: NSViewRepresentable {
    var cornerRadius: CGFloat = 24

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.layer?.cornerRadius = cornerRadius
    }
}

/// Compact notch pill on Lock Screen:
/// - Locked: padlock on the left wing
/// - Unlocked: animated green circle with checkmark
/// - Failed: shaking closed padlock + red circle with X on the left wing
struct LockScreenNotchView: View {
    let viewModel: IslandViewModel
    @State private var shakeOffset: CGFloat = 0
    @State private var checkScale: CGFloat = 0.4

    var body: some View {
        HStack(spacing: 0) {
            // Left wing: Lock / Green Checkmark / Red X
            HStack(spacing: 5) {
                switch viewModel.lockAuthState {
                case .locked:
                    Image(systemName: "lock.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .transition(.scale.combined(with: .opacity))

                case .unlocked:
                    ZStack {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 20, height: 20)
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .scaleEffect(checkScale)
                    .onAppear {
                        checkScale = 0.35
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) {
                            checkScale = 1.0
                        }
                    }
                    .transition(.scale.combined(with: .opacity))

                case .failed:
                    ZStack {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 20, height: 20)
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 8)

            // Physical notch gap
            Color.clear
                .frame(width: viewModel.geometry.notchWidth)

            // Right wing: shaking closed lock on failure, or Touch ID / audio waveform
            HStack(spacing: 5) {
                if viewModel.lockAuthState == .failed {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.red.opacity(0.95))
                        .offset(x: shakeOffset)
                        .onAppear {
                            triggerShake()
                        }
                } else if viewModel.nowPlaying.info.hasTrack && viewModel.nowPlaying.info.isPlaying {
                    AudioWaveformView(
                        isPlaying: true,
                        barCount: 4,
                        color: viewModel.nowPlaying.info.accentColor,
                        liveBands: viewModel.audioSpectrum.isLiveTapActive ? viewModel.audioSpectrum.bands : nil
                    )
                } else {
                    Image(systemName: "touchid")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.28, dampingFraction: 0.72), value: viewModel.lockAuthState)
    }

    private func triggerShake() {
        shakeOffset = 0
        withAnimation(.easeInOut(duration: 0.06)) { shakeOffset = -4 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            withAnimation(.easeInOut(duration: 0.06)) { shakeOffset = 4 }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            withAnimation(.easeInOut(duration: 0.06)) { shakeOffset = -3 }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            withAnimation(.easeInOut(duration: 0.06)) { shakeOffset = 3 }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
            withAnimation(.spring(response: 0.2, dampingFraction: 0.7)) { shakeOffset = 0 }
        }
    }
}

private struct TrackTintBackdrop: View {
    let color: Color
    let artwork: NSImage?

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                color
                if let artwork {
                    Image(nsImage: artwork)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .blur(radius: 55)
                        .overlay(color.opacity(0.62).blendMode(.color))
                }
                Color.black.opacity(0.18)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
    }
}

/// iPhone-style Lock Screen music player + Full-Screen Artwork Mode on tap.
struct LockScreenMusicCardView: View {
    let viewModel: IslandViewModel
    @State private var isArtworkExpanded = true
    @State private var isProgressHovered = false
    @State private var lastExpandedAt: Date = .distantPast

    init(viewModel: IslandViewModel) {
        self.viewModel = viewModel
    }

    var body: some View {
        let info = viewModel.nowPlaying.info
        let accent = info.accentColor

        ZStack {
            // Fully replace the wallpaper with a blurred, track-colored backdrop.
            if isArtworkExpanded {
                TrackTintBackdrop(color: accent, artwork: info.artwork)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .animation(.easeInOut(duration: 0.45), value: viewModel.nowPlaying.artworkGeneration)
            }

            VStack(spacing: 0) {
                ZStack {
                    NotchShape(topCornerRadius: 10, bottomCornerRadius: 14)
                        .fill(.black)
                    LockScreenNotchView(viewModel: viewModel)
                }
                .frame(
                    width: viewModel.geometry.notchWidth + 116,
                    height: max(viewModel.geometry.notchHeight, 34)
                )

                Spacer()

                if info.hasTrack {
                    if isArtworkExpanded {
                        expandedPlayer(info: info, accent: accent)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.top, 70)
                            .padding(.bottom, 90)
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    } else {
                        iOSLockMusicCard(info: info, accent: accent)
                            .padding(.bottom, 260)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.45, dampingFraction: 0.82), value: isArtworkExpanded)
    }

    @ViewBuilder
    private func expandedPlayer(info: NowPlayingInfo, accent: Color) -> some View {
        let artworkView = Group {
            if let art = info.artwork {
                Image(nsImage: art)
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.12)
                    Image(systemName: "music.note")
                        .font(.system(size: 52, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .frame(width: 280, height: 280)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.45), radius: 28, y: 14)
        .onTapGesture {
            Haptics.tap()
            lastExpandedAt = Date()
            withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                isArtworkExpanded = false
            }
        }

        let artworkWithTimeline = VStack(spacing: 10) {
            artworkView

            if info.duration > 0 {
                TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                    VStack(spacing: 5) {
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(.white.opacity(0.24))
                                    .frame(height: isProgressHovered ? 8 : 5.5)
                                Capsule()
                                    .fill(.white.opacity(0.95))
                                    .frame(
                                        width: max(4, geometry.size.width * CGFloat(info.progress)),
                                        height: isProgressHovered ? 8 : 5.5
                                    )
                            }
                            .frame(maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .onHover { isProgressHovered = $0 }
                            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: isProgressHovered)
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        guard info.duration > 0, geometry.size.width > 0 else { return }
                                        let ratio = min(max(value.location.x / geometry.size.width, 0), 1)
                                        viewModel.nowPlaying.previewSeek(to: Double(ratio) * info.duration)
                                    }
                                    .onEnded { value in
                                        guard info.duration > 0, geometry.size.width > 0 else { return }
                                        let ratio = min(max(value.location.x / geometry.size.width, 0), 1)
                                        viewModel.nowPlaying.seek(to: Double(ratio) * info.duration)
                                    }
                            )
                        }
                        .frame(height: 16)

                        HStack {
                            Text(formatTime(info.currentElapsed))
                            Spacer()
                            Text("-\(formatTime(max(info.duration - info.currentElapsed, 0)))")
                        }
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.72))
                    }
                }
            }
        }
        .frame(width: 280)

        if viewModel.lyrics.isEnabled {
            HStack(spacing: 34) {
                artworkWithTimeline
                LiveLyricsCaption(
                    viewModel: viewModel,
                    fontScale: 1.35,
                    rowSpacing: 58,
                    transitionDuration: 0.3
                )
                .frame(width: 380, height: 174)
            }
        } else {
            artworkWithTimeline
        }
    }

    @ViewBuilder
    private func iOSLockMusicCard(info: NowPlayingInfo, accent: Color) -> some View {
        let cardContent = VStack(spacing: 14) {
            // Header row: Larger Artwork + Bigger Title/Artist
            HStack(spacing: 14) {
                if !isArtworkExpanded {
                    Group {
                        if let art = info.artwork {
                            Image(nsImage: art)
                                .resizable()
                                .interpolation(.high)
                                .antialiased(true)
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 66, height: 66)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
                        } else {
                            ZStack {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(.white.opacity(0.14))
                                Image(systemName: "music.note")
                                    .font(.system(size: 24, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.7))
                            }
                            .frame(width: 66, height: 66)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        Haptics.tap()
                        lastExpandedAt = Date()
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                            isArtworkExpanded = true
                        }
                    }
                    .help("Expand Full-Screen Artwork")
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(info.hasTrack ? info.title : "Not Playing")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if info.isExplicit {
                            Text("18+")
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.82))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .stroke(.white.opacity(0.55), lineWidth: 1)
                                }
                                .fixedSize()
                                .accessibilityLabel("Explicit content, 18 plus")
                        }
                    }
                    Text(info.hasTrack ? info.artist : "Play music to control here")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                        isArtworkExpanded = true
                    }
                }

                Spacer()
            }

            // Interactive live progress bar with elapsed & remaining timestamps (iPhone style)
            if info.duration > 0 {
                TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                    VStack(spacing: 4) {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(.white.opacity(0.24))
                                    .frame(height: isProgressHovered ? 8 : 5.5)
                                Capsule()
                                    .fill(.white.opacity(0.95))
                                    .frame(
                                        width: max(4, geo.size.width * CGFloat(info.progress)),
                                        height: isProgressHovered ? 8 : 5.5
                                    )
                            }
                            .frame(maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .onHover { isProgressHovered = $0 }
                            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: isProgressHovered)
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        guard info.duration > 0 else { return }
                                        let ratio = min(max(value.location.x / geo.size.width, 0), 1)
                                        viewModel.nowPlaying.previewSeek(to: Double(ratio) * info.duration)
                                    }
                                    .onEnded { value in
                                        guard info.duration > 0 else { return }
                                        let ratio = min(max(value.location.x / geo.size.width, 0), 1)
                                        viewModel.nowPlaying.seek(to: Double(ratio) * info.duration)
                                    }
                            )
                        }
                        .frame(height: 16)

                        HStack {
                            Text(formatTime(info.currentElapsed))
                            Spacer()
                            Text("-\(formatTime(max(info.duration - info.currentElapsed, 0)))")
                        }
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.62))
                    }
                }
            }

            // Favorite and source-app actions stay at the edges; transport controls remain centered.
            HStack {
                Button {
                    Haptics.tap()
                    viewModel.nowPlaying.toggleFavoriteCurrentTrack(requestPermission: false)
                } label: {
                    Image(systemName: viewModel.nowPlaying.isCurrentTrackFavorite ? "heart.fill" : "heart")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(viewModel.nowPlaying.isCurrentTrackFavorite ? Color.pink : Color.white.opacity(0.85))
                        .frame(width: 34, height: 36)
                }
                .buttonStyle(.plain)
                .help(viewModel.nowPlaying.isCurrentTrackFavorite ? "Remove from Favorites" : "Add to Favorites")

                Spacer(minLength: 0)

                HStack(spacing: 24) {
                    Button {
                        Haptics.tap()
                        viewModel.nowPlaying.previousTrack()
                    } label: {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.95))
                            .frame(width: 34, height: 36)
                    }
                    .buttonStyle(.plain)

                    Button {
                        Haptics.tap()
                        viewModel.nowPlaying.togglePlayPause()
                    } label: {
                        Image(systemName: info.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 29, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 36)
                    }
                    .buttonStyle(.plain)

                    Button {
                        Haptics.tap()
                        viewModel.nowPlaying.nextTrack()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.95))
                            .frame(width: 34, height: 36)
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 0)

                Button {
                    Haptics.tap()
                    viewModel.nowPlaying.openSourceApp()
                } label: {
                    Image(systemName: "laptopcomputer")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 34, height: 36)
                }
                .buttonStyle(.plain)
                .help("Open Source App")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(width: 344)

        cardContent
            .background(
                RoundedGlassBlurView(cornerRadius: 26)
                    .overlay(
                        LinearGradient(
                            stops: [
                                .init(color: accent.opacity(0.42), location: 0),
                                .init(color: accent.opacity(0.26), location: 0.58),
                                .init(color: accent.opacity(0.18), location: 1)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            )
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
