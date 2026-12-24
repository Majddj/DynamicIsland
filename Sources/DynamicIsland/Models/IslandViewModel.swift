import AppKit
import Foundation
import Observation
import SwiftUI

enum Haptics {
    static func hover() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    static func expand() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    static func tap() {
        // Kept silent to avoid excessive Taptic feedback on every button click
    }
}

enum LockAuthState: Equatable {
    case locked
    case unlocked
    case failed
}

@Observable
final class IslandViewModel {
    let settings = AppSettings.shared
    let nowPlaying = NowPlayingService()
    let lyrics = LyricsService()
    let audioSpectrum = AudioSpectrumService()
    let hudService = SystemHUDService()
    let calendar = CalendarService()
    let weather = WeatherService()
    let shelf = ShelfService()

    var geometry: NotchGeometry = NotchGeometry.current()
    var state: IslandDisplayState = .idle
    var lastExpandedTab: ExpandedTab = .dashboard
    var isHovering: Bool = false
    var isDraggingSlider: Bool = false
    var isDropTargeted: Bool = false
    var isScreenLocked: Bool = false
    var lockAuthState: LockAuthState = .locked
    var onEdgeHUD: ((HUDPayload) -> Void)?
    var onHideEdgeHUD: (() -> Void)?

    private var hudDismissTask: Task<Void, Never>?
    private var hoverExpandTask: Task<Void, Never>?
    private var hoverCollapseTask: Task<Void, Never>?
    private var volumeHUDStyleObserver: NSObjectProtocol?

    var hasActiveMedia: Bool {
        nowPlaying.info.hasTrack && nowPlaying.info.isPlaying
    }

    var shouldShowCompactMedia: Bool {
        nowPlaying.info.hasTrack
    }

    var hasDuoActivity: Bool {
        settings.enableDuoMode && shouldShowCompactMedia && calendar.nextEvent != nil
    }

    init() {
        nowPlaying.onTrackChanged = { [weak self] title, artist, duration in
            self?.lyrics.sync(title: title, artist: artist, duration: duration)
        }
        hudService.onHUD = { [weak self] payload in
            self?.presentHUD(payload)
        }
        volumeHUDStyleObserver = NotificationCenter.default.addObserver(
            forName: .volumeHUDStyleDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.volumeHUDStyleDidChange()
        }
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleScreenLocked),
            name: Notification.Name("com.apple.screenIsLocked"),
            object: nil
        )
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleScreenUnlocked),
            name: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil
        )
    }

    @objc private func handleScreenLocked() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                self.lockAuthState = .locked
                self.isScreenLocked = true
            }
            NotificationCenter.default.post(name: .screenLockStateDidChange, object: true)
        }
    }

    @objc private func handleScreenUnlocked() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            // Hide full-screen lock music card immediately so unlock feels instant
            NotificationCenter.default.post(name: .screenLockStateDidChange, object: false)
            withAnimation(.spring(response: 0.25, dampingFraction: 0.72)) {
                self.lockAuthState = .unlocked
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(450))
                withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                    self.isScreenLocked = false
                }
            }
        }
    }

    func triggerLockAuthFailed() {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.5)) {
            lockAuthState = .failed
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.4))
            guard self.isScreenLocked, self.lockAuthState == .failed else { return }
            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                self.lockAuthState = .locked
            }
        }
    }

    var effectiveState: IslandDisplayState {
        if isScreenLocked {
            return .lockScreen
        }
        switch state {
        case .expanded, .hud, .lockScreen:
            return state
        case .idle, .compact:
            if shouldShowCompactMedia || (settings.enableWeather && weather.weather != nil && !geometry.hasPhysicalNotch) {
                return .compact
            }
            return .idle
        }
    }

    func presentHUD(_ payload: HUDPayload) {
        if payload.kind == .volume {
            guard settings.enableVolumeHUD else { return }
            if settings.volumeHUDStyle == .separate {
                onEdgeHUD?(payload)
                return
            }
            onHideEdgeHUD?()
        } else if payload.kind == .brightness {
            onEdgeHUD?(payload)
            return
        } else {
            onEdgeHUD?(payload)
        }

        if payload.kind != .volume {
            switch settings.hudPlacement {
            case .left, .right:
                return
            case .bottom, .notch:
                break
            }
        }

        // Don't interrupt an open expanded panel unless it's a volume/brightness change
        if case .expanded = state { return }

        hudDismissTask?.cancel()
        withAnimation(.interpolatingSpring(stiffness: 380, damping: 24)) {
            state = .hud(payload)
        }

        hudDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            withAnimation(.interpolatingSpring(stiffness: 320, damping: 28)) {
                if case .hud = self.state {
                    self.state = self.hasActiveMedia ? .compact : .idle
                }
            }
        }
    }

    func volumeHUDStyleDidChange() {
        onHideEdgeHUD?()
        hudDismissTask?.cancel()
        if case .hud(let payload) = state, payload.kind == .volume {
            withAnimation(.interpolatingSpring(stiffness: 320, damping: 28)) {
                state = hasActiveMedia ? .compact : .idle
            }
        }
    }

    var playerPanelWidth: CGFloat {
        lyrics.isEnabled && nowPlaying.info.hasTrack ? 620 : 360
    }

    func setHovering(_ hovering: Bool) {
        let wasHovering = isHovering
        isHovering = hovering
        hoverExpandTask?.cancel()
        hoverCollapseTask?.cancel()

        if hovering {
            if !wasHovering {
                Haptics.hover()
            }
        } else {
            if case .expanded = state, !isDraggingSlider {
                hoverCollapseTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    guard !Task.isCancelled, !self.isHovering, !self.isDraggingSlider else { return }
                    self.collapse()
                }
            }
        }
    }

    func setDraggingSlider(_ dragging: Bool) {
        isDraggingSlider = dragging
        if dragging {
            hoverCollapseTask?.cancel()
        } else if !isHovering, case .expanded = state {
            hoverCollapseTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled, !self.isHovering, !self.isDraggingSlider else { return }
                self.collapse()
            }
        }
    }

    var pinnedTab: ExpandedTab? {
        switch settings.pinnedExpandedTab {
        case "dashboard": return .dashboard
        case "player": return .player
        case "calendar": return .calendar
        case "shelf": return .shelf
        default: return nil
        }
    }

    func expandIfCollapsed() {
        if case .expanded = state { return }
        expand(to: shouldShowCompactMedia ? .player : nil)
    }

    func expand(to tab: ExpandedTab? = nil) {
        let targetTab = tab ?? pinnedTab ?? lastExpandedTab
        lastExpandedTab = targetTab
        hudDismissTask?.cancel()
        Haptics.expand()
        withAnimation(.spring(response: 0.25, dampingFraction: 0.80)) {
            state = .expanded(targetTab)
        }
    }

    func collapse() {
        Haptics.hover()
        withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
            state = hasActiveMedia ? .compact : .idle
        }
    }

    func toggleExpanded() {
        if case .expanded = state {
            collapse()
        } else {
            expand(to: nil)
        }
    }

    func switchTab(direction: Int) {
        guard case .expanded(let current) = state else { return }
        let all = ExpandedTab.allCases
        guard let idx = all.firstIndex(of: current) else { return }
        let nextIdx = (idx + direction + all.count) % all.count
        let nextTab = all[nextIdx]
        lastExpandedTab = nextTab
        Haptics.tap()
        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
            state = .expanded(nextTab)
        }
    }
}
