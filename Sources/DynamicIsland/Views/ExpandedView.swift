import AppKit
import SwiftUI

extension View {
    func pointingHandCursor() -> some View {
        self.onHover { inside in
            if inside {
                NSCursor.pointingHand.push()
            } else {
                NSCursor.pop()
            }
        }
    }
}

struct ExpandedView: View {
    let viewModel: IslandViewModel
    let tab: ExpandedTab

    @State private var showAudioPicker = false
    @State private var showTabMenu = false
    @State private var favoriteFeedbackDismissTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: tab == .player ? 8 : 12) {
            // Top tab bar: hidden when a single tab is pinned in Settings; otherwise compact `•••` that expands
            HStack(spacing: 5) {
                if viewModel.pinnedTab == nil {
                    if showTabMenu {
                        HStack(spacing: 4) {
                            tabPill("Overview", target: .dashboard, icon: "square.grid.2x2.fill")
                            tabPill("Player", target: .player, icon: "music.note")
                            tabPill("Calendar", target: .calendar, icon: "calendar")
                            tabPill(
                                viewModel.shelf.items.isEmpty ? "Shelf" : "Shelf (\(viewModel.shelf.items.count))",
                                target: .shelf,
                                icon: "tray.and.arrow.down.fill"
                            )
                        }
                        .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .leading)))
                    } else {
                        Button {
                            Haptics.tap()
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                                showTabMenu = true
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white.opacity(0.75))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(.white.opacity(0.10), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                        .help("Switch Tab")
                        .transition(.opacity.combined(with: .scale(scale: 0.88, anchor: .leading)))
                    }
                }

                Spacer(minLength: 4)

                if viewModel.pinnedTab == nil && showTabMenu {
                    Button {
                        Haptics.tap()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                            showTabMenu = false
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white.opacity(0.55))
                            .padding(5)
                            .background(.white.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .transition(.opacity)
                } else if let weather = viewModel.weather.weather, viewModel.settings.enableWeather {
                    HStack(spacing: 4) {
                        Image(systemName: weather.conditionSymbol)
                            .font(.system(size: 11))
                            .foregroundStyle(.yellow)
                        Text(weather.formattedTemp)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.white.opacity(0.08), in: Capsule())
                }
            }
            .animation(.spring(response: 0.30, dampingFraction: 0.82), value: showTabMenu)
            .padding(
                .top,
                viewModel.geometry.hasPhysicalNotch
                    ? viewModel.geometry.notchHeight + (tab == .player ? 7 : 12)
                    : (tab == .player ? 11 : 16)
            )

            // Active tab content
            Group {
                switch tab {
                case .dashboard:
                    dashboardContent
                case .player:
                    if viewModel.lyrics.isEnabled && viewModel.nowPlaying.info.hasTrack {
                        HStack(spacing: 16) {
                            fullPlayerContent
                                .frame(width: 304)
                            Divider().frame(height: 76)
                            LiveLyricsCaption(viewModel: viewModel)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    } else {
                        fullPlayerContent
                    }
                case .calendar:
                    calendarListContent
                case .shelf:
                    shelfContent
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.horizontal, tab == .player ? 28 : 30)
        .padding(.bottom, tab == .player ? 10 : 16)
        .overlay(alignment: .bottomTrailing) {
            if let permission = viewModel.nowPlaying.favoritePermission {
                favoriteFeedback(permission)
                    .padding(.trailing, 22)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.82), value: viewModel.nowPlaying.favoritePermission)
        .onChange(of: viewModel.nowPlaying.favoritePermission) { _, permission in
            favoriteFeedbackDismissTask?.cancel()
            guard permission != nil else { return }
            favoriteFeedbackDismissTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled else { return }
                viewModel.nowPlaying.favoritePermission = nil
            }
        }
    }

    private func favoriteFeedback(_ permission: FavoritePermission) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: permission == .accessibility ? "hand.raised.fill" : "heart.slash")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(permission == .accessibility ? .orange : .white.opacity(0.75))
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 5) {
                Text(permission.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                Text(permission.message)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.72))
                    .fixedSize(horizontal: false, vertical: true)

                if let url = permission.settingsURL {
                    Button("Open Settings") {
                        NSWorkspace.shared.open(url)
                        viewModel.nowPlaying.favoritePermission = nil
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
                    .padding(.top, 2)
                }
            }

            Button {
                viewModel.nowPlaying.favoritePermission = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(12)
        .frame(maxWidth: 310, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(.white.opacity(0.12), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.35), radius: 16, y: 6)
    }

    private func tabPill(_ title: String, target: ExpandedTab, icon: String) -> some View {
        let active = tab == target
        return Button {
            viewModel.expand(to: target)
            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                showTabMenu = false
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(active ? .white : .white.opacity(0.5))
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(active ? .white.opacity(0.16) : .clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
    }

    private var trackSlideTransition: AnyTransition {
        let forward = viewModel.nowPlaying.lastTransitionForward
        return .asymmetric(
            insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
        )
    }

    // MARK: - Reference 1: Dashboard (Media left + Calendar right)

    private var dashboardContent: some View {
        let trackID = viewModel.nowPlaying.trackChangeCount
        return HStack(spacing: 16) {
            // Left: Compact Player
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    HStack(spacing: 10) {
                        artworkView(size: 46, cornerRadius: 10)
                            .onTapGesture {
                                viewModel.nowPlaying.openSourceApp()
                            }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(viewModel.nowPlaying.info.hasTrack ? viewModel.nowPlaying.info.title : "Not Playing")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(viewModel.nowPlaying.info.hasTrack ? viewModel.nowPlaying.info.artist : "Play music to control here")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.55))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .id(trackID)
                    .transition(trackSlideTransition)
                }
                .animation(.spring(response: 0.36, dampingFraction: 0.80), value: trackID)

                HStack(spacing: 8) {
                    Button {
                        Haptics.tap()
                        viewModel.nowPlaying.previousTrack()
                    } label: {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .padding(8)
                            .contentShape(Rectangle())
                    }
                    Button {
                        Haptics.tap()
                        viewModel.nowPlaying.togglePlayPause()
                    } label: {
                        Image(systemName: viewModel.nowPlaying.info.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 18, weight: .bold))
                            .padding(8)
                            .contentShape(Rectangle())
                    }
                    Button {
                        Haptics.tap()
                        viewModel.nowPlaying.nextTrack()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .padding(8)
                            .contentShape(Rectangle())
                    }
                }
                .foregroundStyle(.white)
                .buttonStyle(.plain)
                .padding(.leading, -8)
                .padding(.top, -2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle()
                .fill(.white.opacity(0.1))
                .frame(width: 1)
                .padding(.vertical, 6)

            // Right: Date badge + Upcoming Calendar Events
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("UPCOMING")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.45))
                    Spacer()
                    dateBadge
                }

                if !viewModel.calendar.isAuthorized {
                    Button {
                        Task { _ = await viewModel.calendar.requestAccess() }
                    } label: {
                        Label("Connect Calendar", systemImage: "calendar.badge.plus")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                } else if viewModel.calendar.events.isEmpty {
                    Text("No events today")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                        .padding(.top, 4)
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(viewModel.calendar.events.prefix(2)) { event in
                            HStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(event.calendarColor)
                                    .frame(width: 3, height: 24)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(event.title)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Text(event.timeRangeString)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.55))
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Reference 2: Full Media Player

    private var fullPlayerContent: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let info = viewModel.nowPlaying.info
            let elapsed = info.currentElapsed
            let remaining = max(info.duration - elapsed, 0)

            let trackID = viewModel.nowPlaying.trackChangeCount

            VStack(spacing: 8) {
                ZStack {
                    HStack(spacing: 10) {
                        artworkView(size: 46, cornerRadius: 10)
                            .onTapGesture { viewModel.nowPlaying.openSourceApp() }

                        VStack(alignment: .leading, spacing: 2.5) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(info.hasTrack ? info.title : "Not Playing")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                            }
                            Text(info.hasTrack ? info.artist : "System Now Playing")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.62))
                                .lineLimit(1)
                        }

                        Spacer()

                        AudioWaveformView(
                            isPlaying: info.isPlaying,
                            barCount: 5,
                            color: info.accentColor,
                            liveBands: viewModel.audioSpectrum.isLiveTapActive ? viewModel.audioSpectrum.bands : nil
                        )
                    }
                    .id(trackID)
                    .transition(trackSlideTransition)
                }
                .animation(.spring(response: 0.36, dampingFraction: 0.80), value: trackID)

                // Interactive progress bar with elapsed & remaining time
                HStack(spacing: 8) {
                    Text(formatTime(elapsed))
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.55))
                        .monospacedDigit()
                        .frame(width: 32, alignment: .leading)

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(.white.opacity(0.18))
                                .frame(height: 4)
                            Capsule()
                                .fill(Color(red: 0.45, green: 0.62, blue: 0.72))
                                .frame(width: max(0, geo.size.width * CGFloat(info.progress)), height: 4)
                        }
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    viewModel.setDraggingSlider(true)
                                    guard info.duration > 0 else { return }
                                    let ratio = min(max(value.location.x / geo.size.width, 0), 1)
                                    viewModel.nowPlaying.previewSeek(to: Double(ratio) * info.duration)
                                }
                                .onEnded { value in
                                    if info.duration > 0 {
                                        let ratio = min(max(value.location.x / geo.size.width, 0), 1)
                                        viewModel.nowPlaying.seek(to: Double(ratio) * info.duration)
                                    }
                                    viewModel.setDraggingSlider(false)
                                }
                        )
                    }
                    .frame(height: 14)

                    Text("-\(formatTime(remaining))")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.55))
                        .monospacedDigit()
                        .frame(width: 36, alignment: .trailing)
                }

                // Bottom transport controls
                HStack {
                    HStack(spacing: 6) {
                        Button {
                            viewModel.nowPlaying.openSourceApp()
                        } label: {
                            Image(systemName: "arrow.up.forward.app")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.white.opacity(0.65))
                        }
                        .buttonStyle(.plain)
                        .help("Open Source App")

                        Button {
                            Haptics.tap()
                            viewModel.nowPlaying.toggleFavoriteCurrentTrack()
                        } label: {
                            let liked = viewModel.nowPlaying.isCurrentTrackFavorite
                            HStack(spacing: 5) {
                                Image(systemName: liked ? "heart.fill" : "heart")
                                    .font(.system(size: 15.5, weight: .semibold))
                                    .foregroundStyle(liked ? .pink : .white.opacity(0.65))
                                    .scaleEffect(liked ? 1.15 : 1.0)
                                    .animation(.spring(response: 0.25, dampingFraction: 0.6), value: liked)
                                Text(liked ? "Liked" : "Like")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.85))
                            }
                            .padding(5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(viewModel.nowPlaying.isCurrentTrackFavorite ? "Remove from Favorites" : "Like")
                        .help("Like or unlike this track")
                    }
                    .frame(width: 90, alignment: .leading)
                    .pointingHandCursor()

                    Spacer()

                    HStack(spacing: 12) {
                        Button {
                            Haptics.tap()
                            viewModel.nowPlaying.previousTrack()
                        } label: {
                            Image(systemName: "backward.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .padding(6)
                                .contentShape(Rectangle())
                        }
                        Button {
                            Haptics.tap()
                            viewModel.nowPlaying.togglePlayPause()
                        } label: {
                            Image(systemName: info.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 21, weight: .bold))
                                .padding(6)
                                .contentShape(Rectangle())
                        }
                        Button {
                            Haptics.tap()
                            viewModel.nowPlaying.nextTrack()
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .padding(6)
                                .contentShape(Rectangle())
                        }
                    }
                    .foregroundStyle(.white)
                    .pointingHandCursor()

                    Spacer()

                    HStack(spacing: 8) {
                        Button {
                            Haptics.tap()
                            viewModel.lyrics.toggle(title: info.title, artist: info.artist, duration: info.duration)
                        } label: {
                            Image(systemName: viewModel.lyrics.isEnabled ? "captions.bubble.fill" : "captions.bubble")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(viewModel.lyrics.isEnabled ? .green : .white.opacity(0.65))
                                .padding(4)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Toggle Captions")

                        Button {
                            viewModel.hudService.refreshAudioOutputDevices()
                            showAudioPicker.toggle()
                        } label: {
                            Image(systemName: viewModel.hudService.defaultOutputIcon)
                                .font(.system(size: 16, weight: .medium))
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(showAudioPicker ? .cyan : .white.opacity(0.9))
                                .frame(width: 20, height: 20)
                        }
                        .buttonStyle(.plain)
                        .popover(isPresented: $showAudioPicker, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Audio Output")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.secondary)
                                .padding(.bottom, 2)
                            ForEach(viewModel.hudService.outputDevices) { device in
                                Button {
                                    viewModel.hudService.selectOutputDevice(device)
                                    showAudioPicker = false
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: device.iconName)
                                            .frame(width: 16)
                                        Text(device.name)
                                            .lineLimit(1)
                                        Spacer()
                                        if device.isDefault {
                                            Image(systemName: "checkmark")
                                                .foregroundStyle(.blue)
                                        }
                                    }
                                    .font(.system(size: 12))
                                    .padding(.vertical, 3)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(12)
                        .frame(width: 220)
                        }
                    }
                    .frame(width: 52, alignment: .trailing)
                    .pointingHandCursor()
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Calendar Full Tab

    private var calendarListContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Today's Schedule")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                dateBadge
            }

            if !viewModel.calendar.isAuthorized {
                Spacer()
                HStack {
                    Spacer()
                    Button {
                        Task { _ = await viewModel.calendar.requestAccess() }
                    } label: {
                        Label("Grant Calendar Access", systemImage: "calendar.badge.plus")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.blue, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
                Spacer()
            } else if viewModel.calendar.events.isEmpty {
                Spacer()
                Text("You're all clear for today.")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(viewModel.calendar.events) { event in
                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(event.calendarColor)
                                    .frame(width: 3, height: 28)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(event.title)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    HStack(spacing: 6) {
                                        Text(event.timeRangeString)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(.white.opacity(0.55))
                                        if let cd = event.countdownString {
                                            Text("· \(cd)")
                                                .font(.system(size: 10, weight: .semibold))
                                                .foregroundStyle(event.isHappeningNow ? .green : .cyan)
                                        }
                                    }
                                }

                                Spacer()

                                if let url = event.meetingURL {
                                    Button {
                                        NSWorkspace.shared.open(url)
                                    } label: {
                                        Text("Join")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 4)
                                            .background(.blue, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
        }
    }

    // MARK: - Reference 4: Drop Zone / Quick Shelf & AirDrop

    private var shelfContent: some View {
        VStack(spacing: 10) {
            if viewModel.shelf.items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: viewModel.isDropTargeted ? "arrow.down.doc.fill" : "tray.and.arrow.down")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(viewModel.isDropTargeted ? .cyan : .white.opacity(0.65))
                    Text(viewModel.isDropTargeted ? "Release to add to Shelf" : "Drop files here for Quick Shelf & AirDrop")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                    Text("Drag files onto the island anytime to hold or AirDrop them")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(
                            viewModel.isDropTargeted ? Color.cyan.opacity(0.8) : Color.white.opacity(0.18),
                            style: StrokeStyle(lineWidth: 1.2, dash: [6, 4])
                        )
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(viewModel.isDropTargeted ? Color.cyan.opacity(0.12) : Color.white.opacity(0.04))
                        )
                )
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(viewModel.shelf.items) { item in
                            VStack(spacing: 5) {
                                ZStack(alignment: .topTrailing) {
                                    Image(nsImage: item.icon)
                                        .resizable()
                                        .aspectRatio(contentMode: .fit)
                                        .frame(width: 40, height: 40)
                                        .onTapGesture {
                                            viewModel.shelf.revealInFinder(item)
                                        }
                                        .onDrag {
                                            NSItemProvider(contentsOf: item.url) ?? NSItemProvider()
                                        }

                                    Button {
                                        Haptics.tap()
                                        viewModel.shelf.remove(item)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 13))
                                            .foregroundStyle(.white.opacity(0.7), .black.opacity(0.6))
                                    }
                                    .buttonStyle(.plain)
                                    .offset(x: 5, y: -4)
                                }

                                Text(item.name)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .lineLimit(1)
                                    .frame(width: 66)
                            }
                            .padding(.vertical, 6)
                            .padding(.horizontal, 6)
                            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
                .frame(maxHeight: .infinity)

                HStack(spacing: 8) {
                    Button {
                        Haptics.tap()
                        viewModel.shelf.shareViaAirDrop()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "airplayaudio")
                                .font(.system(size: 11, weight: .semibold))
                            Text("AirDrop (\(viewModel.shelf.items.count))")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Color.blue.opacity(0.85), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        Haptics.tap()
                        viewModel.shelf.clear()
                    } label: {
                        Text("Clear")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.65))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.white.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Helpers

    private func artworkView(size: CGFloat, cornerRadius: CGFloat) -> some View {
        let isPlaying = viewModel.nowPlaying.info.isPlaying
        let accent = viewModel.nowPlaying.info.accentColor
        return ZStack {
            if let img = viewModel.nowPlaying.info.artwork {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(.white.opacity(0.22), lineWidth: 0.8)
                    )
                    .shadow(color: accent.opacity(isPlaying ? 0.55 : 0.18), radius: 14, y: 3)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.06)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.4, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .frame(width: size, height: size)
            }
        }
        .scaleEffect(isPlaying ? 1.0 : 0.94)
        .animation(.spring(response: 0.28, dampingFraction: 0.72), value: isPlaying)
    }

    private var dateBadge: some View {
        let now = Date()
        let monthFmt = DateFormatter()
        monthFmt.dateFormat = "MMM"
        let dayFmt = DateFormatter()
        dayFmt.dateFormat = "d"
        return HStack(spacing: 4) {
            Text(monthFmt.string(from: now).uppercased())
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.red)
            Text(dayFmt.string(from: now))
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
        }
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
