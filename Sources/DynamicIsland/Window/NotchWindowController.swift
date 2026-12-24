import AppKit
import Darwin
import SwiftUI

private final class SkyLightLockScreenBridge {
    typealias MainConnectionIDFn = @convention(c) () -> Int32
    typealias SpaceCreateFn = @convention(c) (Int32, Int32, Int32) -> UInt64
    typealias SpaceSetAbsoluteLevelFn = @convention(c) (Int32, UInt64, Int32) -> Int32
    typealias ShowSpacesFn = @convention(c) (Int32, CFArray) -> Int32
    typealias HideSpacesFn = @convention(c) (Int32, CFArray) -> Int32
    typealias AddWindowsToSpacesFn = @convention(c) (Int32, CFArray, CFArray) -> Int32
    typealias RemoveWindowsFromSpacesFn = @convention(c) (Int32, CFArray, CFArray) -> Int32

    private var cid: Int32 = 0
    private var spaceID: UInt64 = 0
    private var showSpaces: ShowSpacesFn?
    private var hideSpaces: HideSpacesFn?
    private var addWindows: AddWindowsToSpacesFn?
    private var removeWindows: RemoveWindowsFromSpacesFn?

    init(level: Int32 = 400) {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return }
        guard let mainConnSym = dlsym(handle, "SLSMainConnectionID"),
              let spaceCreateSym = dlsym(handle, "SLSSpaceCreate"),
              let setLevelSym = dlsym(handle, "SLSSpaceSetAbsoluteLevel"),
              let showSym = dlsym(handle, "SLSShowSpaces"),
              let hideSym = dlsym(handle, "SLSHideSpaces"),
              let addSym = dlsym(handle, "SLSAddWindowsToSpaces"),
              let removeSym = dlsym(handle, "SLSRemoveWindowsFromSpaces") else { return }

        let mainConn = unsafeBitCast(mainConnSym, to: MainConnectionIDFn.self)
        let spaceCreate = unsafeBitCast(spaceCreateSym, to: SpaceCreateFn.self)
        let setLevel = unsafeBitCast(setLevelSym, to: SpaceSetAbsoluteLevelFn.self)
        self.showSpaces = unsafeBitCast(showSym, to: ShowSpacesFn.self)
        self.hideSpaces = unsafeBitCast(hideSym, to: HideSpacesFn.self)
        self.addWindows = unsafeBitCast(addSym, to: AddWindowsToSpacesFn.self)
        self.removeWindows = unsafeBitCast(removeSym, to: RemoveWindowsFromSpacesFn.self)

        self.cid = mainConn()
        // Create a dedicated overlay space at the requested absolute level
        self.spaceID = spaceCreate(cid, 1, 0)
        _ = setLevel(cid, spaceID, level)
    }

    func attach(windowNumber: Int) {
        guard cid != 0, spaceID != 0, windowNumber > 0 else { return }
        let wins = [NSNumber(value: windowNumber)] as CFArray
        let spaces = [NSNumber(value: spaceID)] as CFArray
        _ = addWindows?(cid, wins, spaces)
        _ = showSpaces?(cid, spaces)
    }

    func detach(windowNumber: Int) {
        guard cid != 0, spaceID != 0, windowNumber > 0 else { return }
        let wins = [NSNumber(value: windowNumber)] as CFArray
        let spaces = [NSNumber(value: spaceID)] as CFArray
        _ = removeWindows?(cid, wins, spaces)
        _ = hideSpaces?(cid, spaces)
    }
}

struct NotchGeometry {
    let hasPhysicalNotch: Bool
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    let screenFrame: NSRect

    static func current(for screen: NSScreen? = NSScreen.main ?? NSScreen.screens.first) -> NotchGeometry {
        guard let screen else {
            return NotchGeometry(hasPhysicalNotch: false, notchWidth: 186, notchHeight: 32, screenFrame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        }

        let topInset = screen.safeAreaInsets.top
        if topInset > 0,
           let leftArea = screen.auxiliaryTopLeftArea,
           let rightArea = screen.auxiliaryTopRightArea {
            let gap = screen.frame.width - leftArea.width - rightArea.width
            return NotchGeometry(
                hasPhysicalNotch: true,
                notchWidth: max(gap, 160),
                notchHeight: topInset,
                screenFrame: screen.frame
            )
        }

        return NotchGeometry(
            hasPhysicalNotch: false,
            notchWidth: 186,
            notchHeight: 32,
            screenFrame: screen.frame
        )
    }
}

final class NonActivatingNotchPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 3)
        self.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.isMovable = false
        self.isReleasedWhenClosed = false
        self.hidesOnDeactivate = false
        self.canHide = false
        self.acceptsMouseMovedEvents = true
        self.animationBehavior = .none
    }
}

final class NotchWindowController {
    private var panel: NonActivatingNotchPanel?
    private var lockMusicPanel: NonActivatingNotchPanel?
    private var edgeHUDPanel: NonActivatingNotchPanel?
    private var edgeHUDDismissTask: Task<Void, Never>?
    private let viewModel: IslandViewModel
    private let overlaySpaceBridge = SkyLightLockScreenBridge(level: 100)
    private let lockScreenBridge = SkyLightLockScreenBridge(level: 400)
    private var lockScreenPresentationTask: Task<Void, Never>?
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var frameSyncTimer: Timer?
    private var outsideClickMonitor: Any?
    private var keyMonitor: Any?

    // Fixed overlay canvas at top-center of screen; SwiftUI animates the island inside it
    private let canvasWidth: CGFloat = 680
    private let canvasHeight: CGFloat = 295

    init(viewModel: IslandViewModel) {
        self.viewModel = viewModel
        setupPanel()
        setupMouseTracking()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged),
            name: .displayModeDidChange,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenLockStateChanged(_:)),
            name: .screenLockStateDidChange,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(activeSpaceChanged),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )
        frameSyncTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            self?.syncPanelFrameForCurrentState()
        }
    }

    deinit {
        edgeHUDDismissTask?.cancel()
        lockScreenPresentationTask?.cancel()
        frameSyncTimer?.invalidate()
        if let m = globalMouseMonitor { NSEvent.removeMonitor(m) }
        if let m = localMouseMonitor { NSEvent.removeMonitor(m) }
        if let m = outsideClickMonitor { NSEvent.removeMonitor(m) }
        if let m = keyMonitor { NSEvent.removeMonitor(m) }
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    private func setupMouseTracking() {
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            self?.updateHoverFromMouseLocation()
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            self?.updateHoverFromMouseLocation()
            return event
        }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self else { return }
            guard case .expanded = self.viewModel.effectiveState, !self.viewModel.isDraggingSlider else { return }
            let mouse = NSEvent.mouseLocation
            if !self.currentHitRect(withPadding: 8).contains(mouse) {
                DispatchQueue.main.async {
                    self.viewModel.collapse()
                }
            }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, let self, case .expanded = self.viewModel.effectiveState {
                self.viewModel.collapse()
                return nil
            }
            return event
        }
    }

    private func currentHitRect(withPadding padding: CGFloat) -> NSRect {
        let geom = viewModel.geometry
        let size: CGSize
        switch viewModel.effectiveState {
        case .idle:
            size = CGSize(width: geom.notchWidth, height: geom.notchHeight)
        case .compact:
            size = CGSize(width: geom.notchWidth + 116, height: max(geom.notchHeight, 34))
        case .hud:
            size = CGSize(width: max(geom.notchWidth + 228, 412), height: max(geom.notchHeight + 4, 38))
        case .expanded(let tab):
            switch tab {
            case .dashboard: size = CGSize(width: 444, height: 172)
            case .player: size = CGSize(width: viewModel.playerPanelWidth, height: 188)
            case .calendar: size = CGSize(width: 428, height: 204)
            case .shelf: size = CGSize(width: 428, height: 198)
            }
        case .lockScreen:
            size = CGSize(width: 396, height: 146)
        }

        let hitW = size.width + padding * 2
        let hitH = size.height + padding
        return NSRect(
            x: geom.screenFrame.midX - hitW / 2,
            y: geom.screenFrame.maxY - hitH,
            width: hitW,
            height: hitH + 40
        )
    }

    private func targetScreen(for mouseLocation: NSPoint? = nil) -> NSScreen? {
        switch viewModel.settings.displayMode {
        case .followCursor:
            let point = mouseLocation ?? NSEvent.mouseLocation
            if let hit = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
                return hit
            }
            return NSScreen.main ?? NSScreen.screens.first
        case .builtInNotch:
            if let notchScreen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) {
                return notchScreen
            }
            return NSScreen.main ?? NSScreen.screens.first
        case .mainDisplay:
            return NSScreen.main ?? NSScreen.screens.first
        }
    }

    private func repositionIfNeeded(for mouseLocation: NSPoint? = nil) {
        guard let screen = targetScreen(for: mouseLocation) else { return }
        let geom = NotchGeometry.current(for: screen)
        guard geom.screenFrame != viewModel.geometry.screenFrame || geom.hasPhysicalNotch != viewModel.geometry.hasPhysicalNotch else {
            return
        }
        viewModel.geometry = geom
        panel?.setFrame(panelFrame(for: geom), display: true)
    }

    private func updateHoverFromMouseLocation() {
        let mouse = NSEvent.mouseLocation
        if viewModel.settings.displayMode == .followCursor && !viewModel.isDraggingSlider {
            if !viewModel.geometry.screenFrame.contains(mouse) {
                DispatchQueue.main.async { [weak self] in
                    self?.repositionIfNeeded(for: mouse)
                }
            }
        }
        let inside = currentHitRect(withPadding: 14).contains(mouse)
        if inside != viewModel.isHovering {
            DispatchQueue.main.async { [weak self] in
                self?.viewModel.setHovering(inside)
            }
        }
    }

    private func setupPanel() {
        let geom = NotchGeometry.current(for: targetScreen())
        viewModel.geometry = geom

        let rect = panelFrame(for: geom)
        let panel = NonActivatingNotchPanel(contentRect: rect)

        let rootView = NotchContainerView(viewModel: viewModel)
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = NSRect(origin: .zero, size: rect.size)
        hostingView.autoresizingMask = [.width, .height]

        panel.contentView = hostingView
        panel.orderFrontRegardless()
        if panel.windowNumber > 0 {
            overlaySpaceBridge.attach(windowNumber: panel.windowNumber)
        }
        self.panel = panel
    }

    func showEdgeHUD(_ payload: HUDPayload) {
        guard payload.kind == .volume || payload.kind == .brightness else { return }

        let geom = viewModel.geometry
        let size: NSSize
        let rect: NSRect
        size = NSSize(width: 36, height: 140)
        switch viewModel.settings.hudPlacement {
        case .left:
            rect = NSRect(x: geom.screenFrame.minX + 18, y: geom.screenFrame.midY - size.height / 2, width: size.width, height: size.height)
        case .right, .bottom, .notch:
            rect = NSRect(x: geom.screenFrame.maxX - size.width - 18, y: geom.screenFrame.midY - size.height / 2, width: size.width, height: size.height)
        }

        if edgeHUDPanel == nil {
            let panel = NonActivatingNotchPanel(contentRect: rect)
            let host = NSHostingView(rootView: EdgeHUDView(payload: payload))
            host.frame = NSRect(origin: .zero, size: rect.size)
            host.autoresizingMask = [.width, .height]
            panel.contentView = host
            edgeHUDPanel = panel
        } else {
            edgeHUDPanel?.setFrame(rect, display: true)
            let host = edgeHUDPanel?.contentView as? NSHostingView<EdgeHUDView>
            host?.rootView = EdgeHUDView(payload: payload)
        }

        edgeHUDPanel?.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 6)
        let wasVisible = edgeHUDPanel?.isVisible == true && (edgeHUDPanel?.alphaValue ?? 0) > 0.01
        if !wasVisible {
            edgeHUDPanel?.alphaValue = 0
        }
        edgeHUDPanel?.orderFrontRegardless()
        if !wasVisible {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
                edgeHUDPanel?.animator().alphaValue = 1
            }
        } else {
            edgeHUDPanel?.alphaValue = 1
        }

        edgeHUDDismissTask?.cancel()
        edgeHUDDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let panel = self?.edgeHUDPanel else { return }
            await NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                panel.animator().alphaValue = 0
            }
            guard !Task.isCancelled else { return }
            panel.orderOut(nil)
        }
    }

    func hideEdgeHUD() {
        edgeHUDDismissTask?.cancel()
        edgeHUDPanel?.orderOut(nil)
    }

    private func syncPanelFrameForCurrentState() {
        guard let panel else { return }
        let geom = NotchGeometry.current(for: targetScreen())
        viewModel.geometry = geom
        let rect = panelFrame(for: geom)
        if panel.frame != rect {
            panel.animator().setFrame(rect, display: true)
        }
    }

    private func panelFrame(for geom: NotchGeometry) -> NSRect {
        let x = geom.screenFrame.midX - canvasWidth / 2
        let y = geom.screenFrame.maxY - canvasHeight
        return NSRect(x: x, y: y, width: canvasWidth, height: canvasHeight)
    }

    @objc private func screenParametersChanged() {
        repositionIfNeeded()
    }

    @objc private func activeSpaceChanged() {
        panel?.orderFrontRegardless()
    }

    @objc private func screenLockStateChanged(_ notification: Notification) {
        let locked = (notification.object as? Bool) ?? false
        lockScreenPresentationTask?.cancel()
        if locked {
            panel?.orderOut(nil)
            showLockScreenMusicCard()
        } else {
            hideLockScreenMusicCard()
            panel?.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 3)
            panel?.orderFrontRegardless()
        }
    }

    private func showLockScreenMusicCard() {
        let rect = viewModel.geometry.screenFrame

        if lockMusicPanel == nil {
            let p = NonActivatingNotchPanel(contentRect: rect)
            let host = NSHostingView(rootView: LockScreenMusicCardView(viewModel: viewModel))
            host.frame = NSRect(origin: .zero, size: rect.size)
            host.autoresizingMask = [.width, .height]
            p.contentView = host
            lockMusicPanel = p
        } else {
            lockMusicPanel?.setFrame(rect, display: true)
            (lockMusicPanel?.contentView as? NSHostingView<LockScreenMusicCardView>)?.rootView =
                LockScreenMusicCardView(viewModel: viewModel)
        }

        lockMusicPanel?.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) + 10)
        lockMusicPanel?.orderFrontRegardless()
        if let windowNumber = lockMusicPanel?.windowNumber {
            lockScreenBridge.attach(windowNumber: windowNumber)
        }
    }

    private func hideLockScreenMusicCard() {
        if let windowNumber = lockMusicPanel?.windowNumber {
            lockScreenBridge.detach(windowNumber: windowNumber)
        }
        lockMusicPanel?.orderOut(nil)
    }

    func show() {
        panel?.orderFrontRegardless()
    }
}
