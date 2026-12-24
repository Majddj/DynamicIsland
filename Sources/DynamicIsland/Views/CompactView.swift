import SwiftUI

struct CompactView: View {
    let viewModel: IslandViewModel
    @State private var flipAngle: Double = 0

    var body: some View {
        HStack(spacing: 0) {
            // Left wing
            HStack(spacing: 6) {
                if viewModel.shouldShowCompactMedia {
                    if let art = viewModel.nowPlaying.info.artwork {
                        let loading = viewModel.nowPlaying.isLoadingArtwork
                        Image(nsImage: art)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 20, height: 20)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .rotation3DEffect(
                                .degrees(flipAngle),
                                axis: (x: 1, y: 0, z: 0),
                                anchor: .center,
                                perspective: 0.5
                            )
                            .onChange(of: loading) { _, nowLoading in
                                if nowLoading {
                                    withAnimation(.spring(response: 0.55, dampingFraction: 0.75)) {
                                        flipAngle += 360
                                    }
                                }
                            }
                            .onChange(of: viewModel.nowPlaying.artworkGeneration) { _, _ in
                                withAnimation(.spring(response: 0.5, dampingFraction: 0.75)) {
                                    flipAngle += 360
                                }
                            }
                    } else {
                        Image(systemName: "music.note")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(width: 20, height: 20)
                    }
                } else if let weather = viewModel.weather.weather, viewModel.settings.enableWeather {
                    Image(systemName: weather.conditionSymbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.yellow)
                    Text(weather.formattedTemp)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 4)

            Color.clear
                .frame(width: viewModel.geometry.notchWidth)

            // Right wing
            HStack(spacing: 6) {
                if viewModel.shouldShowCompactMedia {
                    let accent = viewModel.nowPlaying.info.accentColor
                    Button {
                        Haptics.tap()
                        viewModel.nowPlaying.togglePlayPause()
                    } label: {
                        Group {
                            if viewModel.nowPlaying.info.isPlaying {
                                AudioWaveformView(
                                    isPlaying: true,
                                    barCount: 4,
                                    color: accent,
                                    liveBands: viewModel.audioSpectrum.isLiveTapActive ? viewModel.audioSpectrum.bands : nil
                                )
                            } else {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(accent)
                                    .frame(width: 18, height: 18)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                        .animation(.spring(response: 0.24, dampingFraction: 0.8), value: viewModel.nowPlaying.info.isPlaying)
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .help(viewModel.nowPlaying.info.isPlaying ? "Pause" : "Play")
                } else if viewModel.hudService.isFocusActive {
                    Image(systemName: "moon.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.purple)
                } else {
                    Text("\(viewModel.hudService.batteryLevel)%")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(viewModel.hudService.isCharging ? .green : .white.opacity(0.85))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct DuoBubbleView: View {
    let event: CalendarEventItem
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            ZStack {
                Circle()
                    .fill(.black)
                    .overlay(
                        Circle()
                            .strokeBorder(.white.opacity(0.14), lineWidth: 1)
                    )
                VStack(spacing: 0) {
                    Circle()
                        .fill(event.calendarColor)
                        .frame(width: 5, height: 5)
                    Image(systemName: "calendar")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 32, height: 32)
            .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .help("\(event.title) (\(event.countdownString ?? event.timeRangeString))")
    }
}
