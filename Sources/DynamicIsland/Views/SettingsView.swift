import SwiftUI

enum SettingsSection: String, CaseIterable, Identifiable {
    case appearance = "Appearance"
    case huds = "System HUDs"
    case widgets = "Widgets"
    case system = "System"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .appearance: return "sparkles"
        case .huds: return "slider.horizontal.3"
        case .widgets: return "square.grid.2x2.fill"
        case .system: return "gearshape.fill"
        }
    }

    var color: Color {
        switch self {
        case .appearance: return .blue
        case .huds: return .orange
        case .widgets: return .purple
        case .system: return .green
        }
    }
}

private struct DynamicIslandLogoView: View {
    var body: some View {
        ZStack {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)

            // Inner green glow
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 0.20, green: 0.95, blue: 0.52).opacity(0.42),
                            Color(red: 0.08, green: 0.75, blue: 0.38).opacity(0.18),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 1,
                        endRadius: 16
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color(red: 0.25, green: 0.98, blue: 0.55).opacity(0.75), lineWidth: 2)
                        .blur(radius: 2.5)
                )
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .padding(3)
                .blendMode(.plusLighter)
        }
    }
}

struct SettingsView: View {
    let viewModel: IslandViewModel
    @State private var selectedSection: SettingsSection = .appearance

    var body: some View {
        @Bindable var settings = viewModel.settings

        HStack(spacing: 0) {
            // Sidebar
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    DynamicIslandLogoView()
                        .frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Dynamic Island")
                            .font(.system(size: 13, weight: .bold))
                        Text("v1.0")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 14)
                .padding(.bottom, 12)

                ForEach(SettingsSection.allCases) { section in
                    let isSelected = selectedSection == section
                    Button {
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                            selectedSection = section
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: section.icon)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 24, height: 24)
                                .background(section.color.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                            Text(section.rawValue)
                                .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? .primary : .secondary)

                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
            }
            .padding(10)
            .frame(width: 190)
            .background(.ultraThinMaterial)

            Divider()

            // Detail Content
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    switch selectedSection {
                    case .appearance:
                        appearanceSection(settings: $settings)
                    case .huds:
                        hudsSection(settings: $settings)
                    case .widgets:
                        widgetsSection(settings: $settings)
                    case .system:
                        systemSection(settings: $settings)
                    }
                }
                .padding(22)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 640, height: 460)
    }

    // MARK: - Appearance

    private func appearanceSection(settings: Bindable<AppSettings>) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader(title: "Appearance & Behavior", subtitle: "Customize how Dynamic Island looks and reacts.")

            // Live miniature preview matching the real expanded Dynamic Island
            let isIPhoneTheme = viewModel.settings.islandTheme == .iphoneBlack
            let useGlass = !isIPhoneTheme && viewModel.settings.enableLiquidGlass
            let showOutline = useGlass || viewModel.settings.showNotchOutline
            let previewShape = RoundedRectangle(cornerRadius: 20, style: .continuous)

            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.14, green: 0.22, blue: 0.36), Color(red: 0.28, green: 0.16, blue: 0.32), Color(red: 0.36, green: 0.18, blue: 0.22)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .frame(height: 168)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                ZStack {
                    // Backdrop matching active theme
                    ZStack {
                        if useGlass {
                            Rectangle()
                                .fill(.ultraThinMaterial)
                                .overlay(
                                    LinearGradient(
                                        stops: [
                                            .init(color: .black.opacity(0.82), location: 0.0),
                                            .init(color: .black.opacity(0.32), location: 0.35),
                                            .init(color: .clear, location: 1.0)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .overlay(
                                    LinearGradient(
                                        colors: [.white.opacity(0.24), .white.opacity(0.04)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                    .blendMode(.plusLighter)
                                )
                        } else {
                            Color.black
                        }

                        if !isIPhoneTheme {
                            RadialGradient(
                                colors: [Color.orange.opacity(0.34), Color.orange.opacity(0.08), .clear],
                                center: UnitPoint(x: 0.26, y: 0.55),
                                startRadius: 8,
                                endRadius: 170
                            )
                            .blendMode(.plusLighter)
                        }
                    }
                    .clipShape(previewShape)
                    .overlay {
                        if showOutline {
                            previewShape
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [.white.opacity(useGlass ? 0.45 : 0.32), .white.opacity(0.14)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 1
                                )
                        }
                    }

                    // Sample track player UI ("The Night We Met — Amber Run")
                    VStack(spacing: 8) {
                        HStack(spacing: 10) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [Color(red: 0.16, green: 0.10, blue: 0.06), Color.black],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .strokeBorder(.white.opacity(0.2), lineWidth: 0.7)
                                    )
                                VStack(spacing: 1) {
                                    Text("THE POWER")
                                        .font(.system(size: 5, weight: .black))
                                    Text("OF LOVE")
                                        .font(.system(size: 5, weight: .black))
                                }
                                .foregroundStyle(.orange)
                            }
                            .frame(width: 40, height: 40)
                            .shadow(color: isIPhoneTheme ? .clear : .orange.opacity(0.45), radius: 8, y: 2)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("The Night We Met")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.white)
                                Text("Amber Run")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.62))
                            }

                            Spacer()

                            AudioWaveformView(isPlaying: true, barCount: 5, color: .orange)
                        }

                        // Progress bar
                        HStack(spacing: 8) {
                            Text("0:10")
                                .font(.system(size: 9, weight: .medium, design: .rounded))
                                .foregroundStyle(.white.opacity(0.55))
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.2)).frame(height: 3.5)
                                Capsule().fill(Color.cyan.opacity(0.85)).frame(width: 42, height: 3.5)
                            }
                            Text("-2:10")
                                .font(.system(size: 9, weight: .medium, design: .rounded))
                                .foregroundStyle(.white.opacity(0.55))
                        }

                        // Controls row
                        HStack {
                            HStack(spacing: 10) {
                                Image(systemName: "arrow.up.forward.app")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.6))
                                Image(systemName: "heart.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.pink)
                            }
                            .frame(width: 44, alignment: .leading)

                            Spacer()

                            HStack(spacing: 18) {
                                Image(systemName: "backward.fill").font(.system(size: 13))
                                Image(systemName: "pause.fill").font(.system(size: 17, weight: .bold))
                                Image(systemName: "forward.fill").font(.system(size: 13))
                            }
                            .foregroundStyle(.white)

                            Spacer()

                            Image(systemName: "airplayaudio")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.6))
                                .frame(width: 44, alignment: .trailing)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 14)
                    .padding(.bottom, 12)
                }
                .frame(width: 340, height: 142)
                .animation(.spring(response: 0.3, dampingFraction: 0.8), value: viewModel.settings.islandTheme)
                .animation(.spring(response: 0.3, dampingFraction: 0.8), value: viewModel.settings.enableLiquidGlass)
                .animation(.spring(response: 0.3, dampingFraction: 0.8), value: viewModel.settings.showNotchOutline)
            }

            settingsCard {
                HStack(spacing: 12) {
                    Image(systemName: "paintbrush.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Color.pink.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Island Theme")
                            .font(.system(size: 13, weight: .medium))
                        Text("Pure iPhone Black or Custom Aura with track glow")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Picker("", selection: settings.islandTheme) {
                        ForEach(IslandTheme.allCases, id: \.self) { theme in
                            Text(theme.rawValue).tag(theme)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 196)
                }

                Divider().padding(.leading, 40)

                HStack(spacing: 12) {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(.purple.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Expanded Tab")
                            .font(.system(size: 13, weight: .medium))
                        Text("Pin a single tab to hide the ••• switcher")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Picker("", selection: settings.pinnedExpandedTab) {
                        Text("Switcher (•••)").tag("auto")
                        Text("Overview").tag("dashboard")
                        Text("Player").tag("player")
                        Text("Calendar").tag("calendar")
                        Text("Shelf").tag("shelf")
                    }
                    .labelsHidden()
                    .frame(width: 150)
                }
                .padding(.vertical, 6)
                Divider().padding(.leading, 44)
                toggleRow(
                    icon: "drop.fill",
                    color: .cyan,
                    title: "Liquid Glass Style",
                    subtitle: "Translucent blurred glass with specular edge highlight",
                    isOn: settings.enableLiquidGlass
                )
                Divider().padding(.leading, 44)
                toggleRow(
                    icon: "circle.dashed",
                    color: .indigo,
                    title: "Notch Outline Glow",
                    subtitle: "Subtle rim highlight around the physical MacBook notch",
                    isOn: settings.showNotchOutline
                )
                Divider().padding(.leading, 44)
                toggleRow(
                    icon: "rectangle.split.2x1.fill",
                    color: .purple,
                    title: "Duo Mode",
                    subtitle: "Show a separate calendar bubble next to active music",
                    isOn: settings.enableDuoMode
                )
                Divider().padding(.leading, 44)
                toggleRow(
                    icon: "power",
                    color: .green,
                    title: "Launch at Login",
                    subtitle: "Start Dynamic Island automatically with macOS",
                    isOn: settings.launchAtLogin
                )
            }
        }
    }

    // MARK: - HUDs

    private func hudsSection(settings: Bindable<AppSettings>) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader(title: "System HUDs", subtitle: "Customize system overlays and volume display.")

            settingsCard {
                toggleRow(icon: "speaker.wave.3.fill", color: .blue, title: "Volume HUD", subtitle: "Custom volume indicator and native HUD suppression", isOn: settings.enableVolumeHUD)
                HStack(spacing: 12) {
                    Image(systemName: "rectangle.on.rectangle")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Color.blue.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Volume HUD Style")
                            .font(.system(size: 13, weight: .medium))
                        Text("Show it in the island or as a separate pill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("", selection: settings.volumeHUDStyle) {
                        Text("Island").tag(VolumeHUDStyle.dynamicIsland)
                        Text("Separate").tag(VolumeHUDStyle.separate)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 150)
                }
                .padding(.vertical, 6)
                Text(!viewModel.settings.enableVolumeHUD
                     ? "Volume HUD is off; macOS handles volume keys normally."
                     : viewModel.hudService.mediaKeyTapActive
                        ? "Hardware volume keys are intercepted; native macOS HUD suppression is active."
                        : "Allow Input Monitoring for Dynamic Island in System Settings to suppress the native macOS HUD.")
                    .font(.system(size: 11))
                    .foregroundStyle(viewModel.settings.enableVolumeHUD && viewModel.hudService.mediaKeyTapActive ? .green : .orange)
                if viewModel.settings.enableVolumeHUD && !viewModel.hudService.mediaKeyTapActive {
                    Button("Open Input Monitoring Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .font(.system(size: 11, weight: .medium))
                    .buttonStyle(.link)
                    .padding(.leading, 40)
                }
                Divider().padding(.leading, 44)
                toggleRow(icon: "sun.max.fill", color: .yellow, title: "Brightness HUD", subtitle: "Show when using the brightness keys", isOn: settings.enableBrightnessHUD)
                HStack(spacing: 12) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Color.yellow.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("HUD Placement")
                            .font(.system(size: 13, weight: .medium))
                        Text("Choose where volume, brightness, and system HUDs appear")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("", selection: settings.hudPlacement) {
                        ForEach(HUDPlacement.allCases, id: \.self) { placement in
                            Text(placement.rawValue).tag(placement)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 150)
                }
                .padding(.vertical, 6)
                Divider().padding(.leading, 44)
                toggleRow(icon: "bolt.batteryblock.fill", color: .green, title: "Battery & Charging", subtitle: "Charger connection and low battery alerts", isOn: settings.enableBatteryHUD)
                Divider().padding(.leading, 44)
                toggleRow(icon: "airpodspro", color: .cyan, title: "AirPods & Bluetooth", subtitle: "Connection animation with battery ring", isOn: settings.enableBluetoothHUD)
                Divider().padding(.leading, 44)
                HStack(spacing: 12) {
                    Image(systemName: "cube.transparent")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Color.teal.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Headphones Icon Style")
                            .font(.system(size: 13, weight: .medium))
                        Text("Choose 3D rotating or minimal 2D icon")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("", selection: settings.headphoneHUDStyle) {
                        Text("3D").tag(HeadphoneHUDStyle.threeD)
                        Text("2D").tag(HeadphoneHUDStyle.twoD)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 110)
                }
                .padding(.vertical, 6)
                Divider().padding(.leading, 44)
                toggleRow(icon: "moon.fill", color: .purple, title: "Focus Modes", subtitle: "Do Not Disturb & Focus status changes", isOn: settings.enableFocusHUD)
            }

            settingsCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Preview HUDs")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        previewButton("Volume", icon: "speaker.wave.2.fill") { viewModel.hudService.triggerDemoHUD(.volume) }
                        previewButton("Brightness", icon: "sun.max.fill") { viewModel.hudService.triggerDemoHUD(.brightness) }
                        previewButton("Battery", icon: "bolt.fill") { viewModel.hudService.triggerDemoHUD(.battery) }
                        previewButton("AirPods", icon: "airpodspro") { viewModel.hudService.triggerDemoHUD(.bluetooth) }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: - Widgets

    private func widgetsSection(settings: Bindable<AppSettings>) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader(title: "Widgets & Permissions", subtitle: "Only optional system permissions you choose to enable.")

            settingsCard {
                toggleRow(icon: "calendar", color: .red, title: "Calendar Meetings", subtitle: "Today's schedule, countdowns & Join Call buttons", isOn: settings.enableCalendar)
                Divider().padding(.leading, 44)
                toggleRow(icon: "cloud.sun.fill", color: .orange, title: "Local Weather", subtitle: "Temperature & precipitation via CoreLocation", isOn: settings.enableWeather)
            }
        }
    }

    @ViewBuilder
    private func systemSection(settings: Bindable<AppSettings>) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader(title: "System & Displays", subtitle: "Startup behavior, iCloud sync, and multi-monitor placement.")

            settingsCard {
                toggleRow(
                    icon: "power",
                    color: .green,
                    title: "Launch at Login",
                    subtitle: "Automatically start Dynamic Island when you log in",
                    isOn: settings.launchAtLogin
                )
                Divider().padding(.leading, 44)
                toggleRow(
                    icon: "icloud.fill",
                    color: .blue,
                    title: "iCloud Settings Sync",
                    subtitle: "Keep your preferences synced across Macs via iCloud",
                    isOn: settings.enableICloudSync
                )
                Divider().padding(.leading, 44)
                HStack(spacing: 12) {
                    Image(systemName: "display.2")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Color.indigo.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Multi-Monitor Mode")
                            .font(.system(size: 13, weight: .medium))
                        Text("Choose which display shows the island")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Picker("", selection: settings.displayMode) {
                        ForEach(DisplayMode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 140)
                }
                .padding(.vertical, 6)
            }
        }
    }

    // MARK: - Reusable Components

    private func sectionHeader(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 18, weight: .bold))
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }

    private func settingsCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(.primary.opacity(0.08), lineWidth: 0.8)
        )
    }

    private func toggleRow(icon: String, color: Color, title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.vertical, 6)
    }

    private func previewButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.quaternary.opacity(0.7), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
