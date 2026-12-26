import AppKit
import SwiftUI
import UniformTypeIdentifiers

final class MaskedVisualEffectView: NSVisualEffectView {
    var topCornerRadius: CGFloat = 12
    var bottomCornerRadius: CGFloat = 24
    private var lastMaskedSize: CGSize = .zero

    override func layout() {
        super.layout()
        updateMaskIfNeeded()
    }

    func updateMaskIfNeeded(force: Bool = false) {
        let size = bounds.size
        guard size.width > 1, size.height > 1 else { return }
        guard force || size != lastMaskedSize else { return }
        lastMaskedSize = size

        let image = NSImage(size: size)
        image.lockFocus()
        if let ctx = NSGraphicsContext.current?.cgContext {
            ctx.translateBy(x: 0, y: size.height)
            ctx.scaleBy(x: 1, y: -1)
            let path = NotchShape(
                topCornerRadius: topCornerRadius,
                bottomCornerRadius: bottomCornerRadius
            ).path(in: CGRect(origin: .zero, size: size))
            ctx.addPath(path.cgPath)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()
        }
        image.unlockFocus()
        self.maskImage = image
    }
}

struct LiquidGlassBlurView: NSViewRepresentable {
    var topCornerRadius: CGFloat
    var bottomCornerRadius: CGFloat

    func makeNSView(context: Context) -> MaskedVisualEffectView {
        let view = MaskedVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        view.wantsLayer = true
        view.layer?.masksToBounds = true
        view.topCornerRadius = topCornerRadius
        view.bottomCornerRadius = bottomCornerRadius
        return view
    }

    func updateNSView(_ nsView: MaskedVisualEffectView, context: Context) {
        let radiiChanged = nsView.topCornerRadius != topCornerRadius || nsView.bottomCornerRadius != bottomCornerRadius
        nsView.topCornerRadius = topCornerRadius
        nsView.bottomCornerRadius = bottomCornerRadius
        nsView.updateMaskIfNeeded(force: radiiChanged)
    }
}

struct NotchContainerView: View {
    let viewModel: IslandViewModel

    private var currentState: IslandDisplayState {
        viewModel.effectiveState
    }

    private var islandSize: CGSize {
        let baseW = viewModel.geometry.notchWidth
        let baseH = viewModel.geometry.notchHeight
        let idleHoverBumpW: CGFloat = viewModel.isHovering ? 32 : 0
        let compactHoverBumpW: CGFloat = viewModel.isHovering ? 14 : 0
        let hoverBumpH: CGFloat = viewModel.isHovering ? 4 : 0

        switch currentState {
        case .idle:
            return CGSize(width: baseW + idleHoverBumpW, height: baseH + hoverBumpH)
        case .compact:
            return CGSize(width: baseW + 116 + compactHoverBumpW, height: max(baseH, 34) + hoverBumpH)
        case .hud(let payload):
            if payload.kind == .bluetooth {
                return CGSize(width: max(baseW + 230, 410), height: max(baseH + 46, 82))
            }
            return CGSize(width: max(baseW + 228, 412), height: max(baseH + 4, 38))
        case .expanded(let tab):
            switch tab {
            case .dashboard:
                return CGSize(width: 444, height: 172)
            case .player:
                return CGSize(width: viewModel.playerPanelWidth, height: 188)
            case .calendar:
                return CGSize(width: 428, height: 204)
            case .shelf:
                return CGSize(width: 428, height: 198)
            }
        case .lockScreen:
            return CGSize(width: baseW + 116, height: max(baseH, 34))
        }
    }

    private var topCornerRadius: CGFloat {
        switch currentState {
        case .idle, .compact, .hud, .lockScreen: return 10
        case .expanded: return 12
        }
    }

    private var bottomCornerRadius: CGFloat {
        switch currentState {
        case .idle: return 10
        case .compact, .lockScreen: return 14
        case .hud(let payload): return payload.kind == .bluetooth ? 26 : 14
        case .expanded: return 30
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ZStack {
                    // Pure black notch body (iPhone Black) or Custom Aura / Liquid Glass
                    let isIPhoneTheme = viewModel.settings.islandTheme == .iphoneBlack
                    let useGlass = !isIPhoneTheme && viewModel.settings.enableLiquidGlass && currentState != .idle && currentState != .lockScreen
                    let shape = NotchShape(
                        topCornerRadius: topCornerRadius,
                        bottomCornerRadius: bottomCornerRadius
                    )

                    ZStack {
                        if useGlass {
                            LiquidGlassDistortionView(strength: 10)
                                .overlay(
                                    LiquidGlassBlurView(
                                        topCornerRadius: topCornerRadius,
                                        bottomCornerRadius: bottomCornerRadius
                                    )
                                )
                            // Smooth dark blend from physical notch at top down to pure glass at bottom
                            .overlay(
                                LinearGradient(
                                    stops: [
                                        .init(color: Color.black.opacity(0.92), location: 0.0),
                                        .init(color: Color.black.opacity(0.55), location: 0.24),
                                        .init(color: Color.black.opacity(0.08), location: 0.58),
                                        .init(color: Color.clear, location: 1.0)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            // Inner specular bevel highlight (0.25 -> 0.05) for optical glass thickness
                            .overlay(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(0.25),
                                        Color.white.opacity(0.05)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                                .blendMode(.plusLighter)
                            )
                        } else {
                            Color.black
                        }

                        if !isIPhoneTheme,
                           let art = viewModel.nowPlaying.info.artwork,
                           case .expanded = currentState {
                            let isPlaying = viewModel.nowPlaying.info.isPlaying
                            let accent = viewModel.nowPlaying.info.accentColor
                            GeometryReader { geo in
                                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isPlaying)) { timeline in
                                    let t = timeline.date.timeIntervalSinceReferenceDate
                                    let dx = CGFloat(sin(t * 0.7)) * 32
                                    let dy = CGFloat(cos(t * 0.5)) * 16
                                    let angle = Angle.degrees(t * 14)

                                    ZStack {
                                        Image(nsImage: art)
                                            .resizable()
                                            .aspectRatio(contentMode: .fill)
                                            .frame(width: geo.size.width * 1.4, height: geo.size.height * 1.6)
                                            .rotationEffect(angle)
                                            .offset(x: dx, y: dy)
                                            .blur(radius: 44)
                                            .opacity(isPlaying ? 0.34 : 0.14)

                                        RadialGradient(
                                            colors: [
                                                accent.opacity(isPlaying ? 0.32 : 0.10),
                                                accent.opacity(0.08),
                                                .clear
                                            ],
                                            center: UnitPoint(
                                                x: 0.28 + 0.14 * sin(t * 0.9),
                                                y: 0.55 + 0.12 * cos(t * 0.7)
                                            ),
                                            startRadius: 10,
                                            endRadius: max(geo.size.width, geo.size.height) * 0.75
                                        )
                                        .blendMode(.plusLighter)
                                    }
                                    .frame(width: geo.size.width, height: geo.size.height)
                                }
                            }
                            .allowsHitTesting(false)
                        }
                    }
                    .clipShape(shape)
                    .overlay {
                        if useGlass || viewModel.settings.showNotchOutline {
                            NotchShape(
                                topCornerRadius: topCornerRadius,
                                bottomCornerRadius: bottomCornerRadius,
                                closeTop: false
                            )
                            .stroke(
                                useGlass
                                    ? AnyShapeStyle(
                                        LinearGradient(
                                            stops: [
                                                .init(color: Color.white.opacity(0.45), location: 0.0),
                                                .init(color: Color.white.opacity(0.22), location: 0.5),
                                                .init(color: Color.white.opacity(0.14), location: 1.0)
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    : AnyShapeStyle(
                                        LinearGradient(
                                            stops: [
                                                .init(color: Color.white.opacity(0.32), location: 0.0),
                                                .init(color: Color.white.opacity(0.16), location: 1.0)
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    ),
                                lineWidth: 1.0
                            )
                        }
                    }

                    // State content
                    Group {
                        switch currentState {
                        case .idle:
                            Color.clear
                        case .compact:
                            CompactView(viewModel: viewModel)
                                .transition(.opacity)
                        case .hud(let payload):
                            HUDView(
                                payload: payload,
                                volume: viewModel.hudService.currentVolume,
                                isMuted: viewModel.hudService.isMuted,
                                brightness: viewModel.hudService.brightnessLevel
                            )
                                .transition(.opacity)
                        case .expanded(let tab):
                            ExpandedView(viewModel: viewModel, tab: tab)
                                .transition(.opacity)
                        case .lockScreen:
                            LockScreenNotchView(viewModel: viewModel)
                                .transition(.opacity)
                        }
                    }
                    .clipShape(
                        NotchShape(
                            topCornerRadius: topCornerRadius,
                            bottomCornerRadius: bottomCornerRadius
                        )
                    )
                }
                .frame(width: islandSize.width, height: islandSize.height)
                .shadow(color: .black.opacity(0.46), radius: 11, x: 0, y: 7)
                .shadow(color: .black.opacity(0.18), radius: 3, x: 0, y: 2)
                .contentShape(Rectangle())
                .onTapGesture {
                    // Safe Click Area: clicking empty space inside an expanded card never closes it
                    viewModel.expandIfCollapsed()
                }
                .onDrop(of: [.fileURL], isTargeted: Binding(
                    get: { viewModel.isDropTargeted },
                    set: { targeted in
                        viewModel.isDropTargeted = targeted
                        if targeted {
                            viewModel.expand(to: .shelf)
                        }
                    }
                )) { providers in
                    handleFileDrop(providers)
                }
                .gesture(
                    DragGesture(minimumDistance: 20)
                        .onEnded { value in
                            let dx = value.translation.width
                            let dy = value.translation.height
                            if abs(dy) > abs(dx) {
                                if dy > 20 {
                                    viewModel.expand()
                                } else if dy < -20 {
                                    viewModel.collapse()
                                }
                            } else {
                                if case .expanded = currentState {
                                    viewModel.switchTab(direction: dx < 0 ? 1 : -1)
                                } else if viewModel.hasActiveMedia {
                                    if dx < -20 { viewModel.nowPlaying.nextTrack() }
                                    else if dx > 20 { viewModel.nowPlaying.previousTrack() }
                                }
                            }
                        }
                )

                // Duo Mode secondary bubble when music + calendar event are both active in compact mode
                if currentState == .compact,
                   viewModel.hasDuoActivity,
                   let nextEvent = viewModel.calendar.nextEvent {
                    DuoBubbleView(event: nextEvent) {
                        viewModel.expand(to: .calendar)
                    }
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.42, dampingFraction: 0.84, blendDuration: 0.15), value: currentState)
            .animation(.spring(response: 0.36, dampingFraction: 0.82, blendDuration: 0.12), value: viewModel.isHovering)
            .animation(.spring(response: 0.40, dampingFraction: 0.84, blendDuration: 0.15), value: viewModel.hasDuoActivity)
            .animation(.spring(response: 0.36, dampingFraction: 0.84, blendDuration: 0.12), value: viewModel.lyrics.isEnabled)

            if viewModel.lyrics.isEnabled, viewModel.nowPlaying.info.hasTrack,
               currentState != .lockScreen, currentState != .expanded(.player) {
                FloatingLyricsPill(viewModel: viewModel)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func handleFileDrop(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    var droppedURL: URL?
                    if let data = item as? Data {
                        droppedURL = URL(dataRepresentation: data, relativeTo: nil)
                    } else if let url = item as? URL {
                        droppedURL = url
                    }
                    if let url = droppedURL {
                        DispatchQueue.main.async {
                            Haptics.tap()
                            viewModel.shelf.add(urls: [url])
                            viewModel.expand(to: .shelf)
                        }
                    }
                }
            }
        }
        return accepted
    }
}

struct KaraokeLyricText: View {
    let text: String
    let progress: Double
    var font: Font = .system(size: 13, weight: .semibold)
    var lineLimit: Int = 1

    @State private var revealed = false

    var body: some View {
        Text(text)
            .font(font)
            .lineLimit(lineLimit)
            .foregroundStyle(.white.opacity(revealed ? 1.0 : 0.35))
            .onAppear {
                withAnimation(.easeOut(duration: 0.1)) {
                    revealed = true
                }
            }
    }
}

struct LyricsIndicatorView: View {
    let isActive: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(.white.opacity(isActive ? 1 : 0.65))
            Text("L")
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .foregroundStyle(.black)
        }
        .frame(width: 15, height: 15)
        .help(isActive ? "Live lyrics enabled" : "Lyrics available — captions are off")
    }
}

struct LiveLyricsCaption: View {
    let viewModel: IslandViewModel
    var fontScale: CGFloat = 1
    var rowSpacing: CGFloat = 42
    var transitionDuration: Double = 0.22
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct CaptionRow: Identifiable {
        let id: Int
        let text: String
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !viewModel.nowPlaying.info.isPlaying)) { _ in
            let info = viewModel.nowPlaying.info
            let lyrics = viewModel.lyrics
            if lyrics.isLoading {
                line("Loading captions…", active: false)
            } else if let lines = lyrics.sideLines(at: info.currentElapsed, duration: info.duration) {
                let rows = [lines.prev, lines.current, lines.next1].enumerated().compactMap { offset, text in
                    text.map { CaptionRow(id: lines.index + offset - 1, text: $0) }
                }
                ZStack {
                    ForEach(rows) { row in
                        let relativeIndex = row.id - lines.index
                        line(row.text, active: relativeIndex == 0, isFollowing: relativeIndex > 0)
                            .offset(y: CGFloat(relativeIndex) * rowSpacing)
                            .transition(reduceMotion ? .identity : .asymmetric(
                                insertion: .offset(y: rowSpacing).combined(with: .opacity),
                                removal: .offset(y: -rowSpacing).combined(with: .opacity)
                            ))
                    }
                }
                .frame(height: rowSpacing * 3)
                .clipped()
                .animation(reduceMotion ? nil : .easeInOut(duration: transitionDuration), value: lines.index)
            } else {
                line(lyrics.statusMessage ?? "No captions available", active: false)
            }
        }
    }

    private func line(_ text: String, active: Bool, isFollowing: Bool = false) -> some View {
        Text(text)
            .font(.system(size: (active ? 17 : 14) * fontScale, weight: active ? .bold : .semibold))
            .foregroundStyle(.white.opacity(active ? 1 : 0.38))
            .lineLimit(active ? 2 : 1)
            .minimumScaleFactor(active ? 1 : 0.8)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .frame(maxWidth: .infinity, alignment: .center)
            .frame(height: rowSpacing)
            .blur(radius: active ? 0 : (isFollowing ? 2.8 : 0.65))
    }
}

private struct FloatingLyricsPill: View {
    let viewModel: IslandViewModel

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !viewModel.nowPlaying.info.isPlaying)) { _ in
            let info = viewModel.nowPlaying.info
            let elapsed = info.currentElapsed

            VStack(spacing: 2) {
                if viewModel.lyrics.isLoading {
                    Text("Loading captions…")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                } else if let lines = viewModel.lyrics.activeLines(at: elapsed, duration: info.duration) {
                    KaraokeLyricText(
                        text: lines.current,
                        progress: lines.progress,
                        font: .system(size: 13, weight: .semibold),
                        lineLimit: 1
                    )
                    .id(lines.current)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: 4)),
                        removal: .opacity.combined(with: .offset(y: -4))
                    ))
                    if let next = lines.next {
                        Text(next)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.38))
                            .lineLimit(1)
                    }
                } else {
                    Text(viewModel.lyrics.statusMessage ?? "No captions available")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: viewModel.lyrics.activeLines(at: elapsed, duration: info.duration)?.current)
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .frame(maxWidth: 420)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.black.opacity(0.84))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8)
                    )
            )
            .shadow(color: .black.opacity(0.35), radius: 12, y: 5)
            .allowsHitTesting(false)
        }
    }
}
