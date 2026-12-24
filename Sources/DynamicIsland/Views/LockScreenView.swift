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

private struct LockScreenFloatingLyricsView: View {
    let viewModel: IslandViewModel

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !viewModel.nowPlaying.info.isPlaying)) { _ in
            let info = viewModel.nowPlaying.info
            let elapsed = info.currentElapsed

            VStack(spacing: 6) {
                if viewModel.lyrics.isLoading {
                    Text("Loading captions…")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                } else if let lines = viewModel.lyrics.sideLines(at: elapsed, duration: info.duration) {
                    if let prev = lines.prev {
                        Text(prev)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.30))
                            .lineLimit(1)
                            .blur(radius: 0.65)
                    }
                    KaraokeLyricText(
                        text: lines.current,
                        progress: lines.progress,
                        font: .system(size: 20, weight: .bold),
                        lineLimit: 2
                    )
                    .multilineTextAlignment(.center)
                    .shadow(color: .black.opacity(0.55), radius: 10, y: 2)
                    .id(lines.index)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: 6)),
                        removal: .opacity.combined(with: .offset(y: -6))
                    ))
                    if let next1 = lines.next1 {
                        Text(next1)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.42))
                            .lineLimit(1)
                            .blur(radius: 0.65)
                    }
                } else {
                    Text(viewModel.lyrics.statusMessage ?? "No captions available")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 18)
            .frame(maxWidth: 500)
            .multilineTextAlignment(.center)
            .background(
                EllipticalGradient(
                    stops: [
                        .init(color: Color.black.opacity(0.55), location: 0.0),
                        .init(color: Color.black.opacity(0.32), location: 0.55),
                        .init(color: Color.clear, location: 1.0)
                    ],
                    center: .center
                )
                .blur(radius: 18)
            )
            .animation(.easeOut(duration: 0.25), value: viewModel.lyrics.sideLines(at: elapsed, duration: info.duration)?.index)
        }
    }
}

private struct SubtleBlurBackdrop: NSViewRepresentable {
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

/// iPhone-style Lock Screen music player + Full-Screen Artwork Mode on tap.
struct LockScreenMusicCardView: View {
    let viewModel: IslandViewModel
    @State private var isArtworkExpanded = false
    @State private var lastExpandedAt: Date = .distantPast

    var body: some View {
        let info = viewModel.nowPlaying.info
        let accent = info.accentColor

        ZStack {
            // Subtle blur + shimmering track-colored tint backdrop
            if isArtworkExpanded {
                ZStack {
                    SubtleBlurBackdrop()
                        .opacity(0.45)

                    TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { timeline in
                        let t = timeline.date.timeIntervalSinceReferenceDate
                        let cx = 0.5 + 0.14 * sin(t * 0.45)
                        let cy = 0.42 + 0.10 * cos(t * 0.35)
                        RadialGradient(
                            colors: [
                                accent.opacity(0.22),
                                accent.opacity(0.08),
                                Color.clear
                            ],
                            center: UnitPoint(x: cx, y: cy),
                            startRadius: 30,
                            endRadius: 560
                        )
                    }
                }
                .ignoresSafeArea()
                .transition(.opacity)
                .onTapGesture {
                    guard Date().timeIntervalSince(lastExpandedAt) > 0.5 else { return }
                    Haptics.tap()
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                        isArtworkExpanded = false
                    }
                }
            }

            VStack(spacing: 0) {
                // Top Dynamic Island lock pill pinned to the physical notch on Lock Screen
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
                        HStack(alignment: .center, spacing: 56) {
                            VStack(spacing: 18) {
                                Group {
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
                                .frame(width: 220, height: 220)
                                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .strokeBorder(.white.opacity(0.22), lineWidth: 0.8)
                                )
                                .shadow(color: .black.opacity(0.45), radius: 28, y: 14)
                                .onTapGesture {
                                    Haptics.tap()
                                    withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                                        isArtworkExpanded = false
                                    }
                                }

                                iOSLockMusicCard(info: info, accent: accent)
                            }
                            .frame(width: 344)

                            if viewModel.lyrics.isEnabled {
                                LockScreenFloatingLyricsView(viewModel: viewModel)
                                    .frame(width: 480)
                                    .transition(.opacity)
                            }
                        }
                        .frame(maxWidth: 960, maxHeight: .infinity)
                        .padding(.bottom, 150)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    } else {
                        if viewModel.lyrics.isEnabled {
                            LockScreenFloatingLyricsView(viewModel: viewModel)
                                .padding(.bottom, 16)
                                .allowsHitTesting(false)
                                .transition(.opacity)
                        }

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
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(.white.opacity(0.24), lineWidth: 0.7)
                                )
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
                        if viewModel.lyrics.hasLyrics {
                            LyricsIndicatorView(isActive: viewModel.lyrics.isEnabled)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    Haptics.tap()
                                    if !viewModel.lyrics.isEnabled {
                                        viewModel.lyrics.toggle(title: info.title, artist: info.artist, duration: info.duration)
                                    }
                                    lastExpandedAt = Date()
                                    withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                                        isArtworkExpanded = true
                                    }
                                }
                                .help("Show captions beside the player")
                        }
                    }
                    Text(info.hasTrack ? info.artist : "Play music to control here")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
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
                                    .frame(height: 5.5)
                                Capsule()
                                    .fill(.white.opacity(0.95))
                                    .frame(width: max(4, geo.size.width * CGFloat(info.progress)), height: 5.5)
                            }
                            .frame(maxHeight: .infinity)
                            .contentShape(Rectangle())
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

            // Apple SF Symbol playback controls: ❤️ — ⏮️ ▶️ ⏭️ — AirPlay
            HStack(spacing: 0) {
                Button {
                    Haptics.tap()
                    viewModel.nowPlaying.toggleFavoriteCurrentTrack()
                } label: {
                    let liked = viewModel.nowPlaying.isCurrentTrackFavorite
                    Image(systemName: liked ? "heart.fill" : "heart")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(liked ? .pink : .white.opacity(0.8))
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)

                Spacer()

                HStack(spacing: 30) {
                    Button {
                        Haptics.tap()
                        viewModel.nowPlaying.previousTrack()
                    } label: {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 23, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.95))
                    }
                    .buttonStyle(.plain)

                    Button {
                        Haptics.tap()
                        viewModel.nowPlaying.togglePlayPause()
                    } label: {
                        Image(systemName: info.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 32, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 36)
                    }
                    .buttonStyle(.plain)

                    Button {
                        Haptics.tap()
                        viewModel.nowPlaying.nextTrack()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 23, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.95))
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Image(systemName: "airplayaudio")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 36, height: 36)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(width: 344)

        if #available(macOS 26.0, *) {
            cardContent
                .glassEffect(.regular, in: .rect(cornerRadius: 26))
        } else {
            cardContent
                .background(
                    RoundedGlassBlurView(cornerRadius: 26)
                        .overlay(
                            LinearGradient(
                                colors: [Color.white.opacity(0.24), Color.white.opacity(0.04)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .blendMode(.plusLighter)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 26, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        stops: [
                                            .init(color: .white.opacity(0.55), location: 0.0),
                                            .init(color: .white.opacity(0.22), location: 0.5),
                                            .init(color: .white.opacity(0.14), location: 1.0)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 1.0
                                )
                        )
                )
        }
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
