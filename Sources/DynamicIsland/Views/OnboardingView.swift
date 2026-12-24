import SwiftUI

struct OnboardingView: View {
    let viewModel: IslandViewModel
    let onFinish: () -> Void

    @State private var calendarGranted = false

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(.black)
                        .frame(width: 140, height: 34)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(.white.opacity(0.25), lineWidth: 1)
                        )
                    HStack {
                        Image(systemName: "music.note")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                        Spacer()
                        AudioWaveformView(isPlaying: true, barCount: 4)
                    }
                    .padding(.horizontal, 14)
                    .frame(width: 140)
                }

                Text("Welcome to Dynamic Island")
                    .font(.system(size: 22, weight: .bold))
                Text("No Input Monitoring. No Screen Recording. Only optional permissions you choose to enable.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
            }

            VStack(spacing: 10) {
                permissionRow(
                    icon: "calendar",
                    color: .red,
                    title: "Calendar (Optional)",
                    subtitle: "Show today's meetings, countdowns & Join Call buttons.",
                    isEnabled: viewModel.calendar.isAuthorized || calendarGranted
                ) {
                    Task {
                        calendarGranted = await viewModel.calendar.requestAccess()
                    }
                }

                permissionRow(
                    icon: "location.fill",
                    color: .blue,
                    title: "Location for Weather (Optional)",
                    subtitle: "Display local temperature and precipitation in the notch.",
                    isEnabled: viewModel.weather.isAuthorized
                ) {
                    viewModel.weather.requestAccess()
                }

                HStack(spacing: 12) {
                    Image(systemName: "power")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.green)
                        .frame(width: 34, height: 34)
                        .background(.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 9))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Launch at Login")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Start Dynamic Island automatically when you log in.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { viewModel.settings.launchAtLogin },
                        set: { viewModel.settings.launchAtLogin = $0 }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
                .padding(12)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
            }

            Button {
                viewModel.settings.hasCompletedOnboarding = true
                onFinish()
            } label: {
                Text("Get Started")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(.blue, in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
        }
        .padding(26)
        .frame(width: 440)
    }

    private func permissionRow(
        icon: String,
        color: Color,
        title: String,
        subtitle: String,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 9))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isEnabled {
                Label("Enabled", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.green)
            } else {
                Button("Allow", action: action)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }
}
