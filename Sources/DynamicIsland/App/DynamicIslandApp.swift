import AppKit
import SwiftUI

@main
struct DynamicIslandApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let viewModel = IslandViewModel()
    private var notchController: NotchWindowController?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        viewModel.hudService.requestMediaKeyAccess()
        NSApp.setActivationPolicy(.accessory)

        notchController = NotchWindowController(viewModel: viewModel)
        viewModel.onEdgeHUD = { [weak notchController] payload in
            notchController?.showEdgeHUD(payload)
        }
        viewModel.onHideEdgeHUD = { [weak notchController] in
            notchController?.hideEdgeHUD()
        }
        setupMenuBar()

        if !viewModel.settings.hasCompletedOnboarding {
            openOnboarding()
        }
    }

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Dynamic Island")
        }

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Toggle Expanded Island", action: #selector(toggleIsland), keyEquivalent: "i"))
        menu.addItem(NSMenuItem(title: "Toggle Notch Outline", action: #selector(toggleOutline), keyEquivalent: "o"))
        menu.addItem(.separator())

        let demoMenu = NSMenu()
        demoMenu.addItem(NSMenuItem(title: "Volume HUD", action: #selector(demoVolume), keyEquivalent: ""))
        demoMenu.addItem(NSMenuItem(title: "Brightness HUD", action: #selector(demoBrightness), keyEquivalent: ""))
        demoMenu.addItem(NSMenuItem(title: "Battery HUD", action: #selector(demoBattery), keyEquivalent: ""))
        demoMenu.addItem(NSMenuItem(title: "AirPods HUD", action: #selector(demoBluetooth), keyEquivalent: ""))
        demoMenu.addItem(NSMenuItem(title: "Focus HUD", action: #selector(demoFocus), keyEquivalent: ""))
        let demoItem = NSMenuItem(title: "Preview HUDs", action: nil, keyEquivalent: "")
        demoItem.submenu = demoMenu
        menu.addItem(demoItem)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Settings...", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: "Onboarding...", action: #selector(openOnboarding), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Dynamic Island", action: #selector(quitApp), keyEquivalent: "q"))

        for mItem in menu.items {
            mItem.target = self
        }
        for dItem in demoMenu.items {
            dItem.target = self
        }

        item.menu = menu
        statusItem = item
    }

    @objc private func toggleIsland() {
        viewModel.toggleExpanded()
    }

    @objc private func toggleOutline() {
        viewModel.settings.showNotchOutline.toggle()
    }

    @objc private func demoVolume() { viewModel.hudService.triggerDemoHUD(.volume) }
    @objc private func demoBrightness() { viewModel.hudService.triggerDemoHUD(.brightness) }
    @objc private func demoBattery() { viewModel.hudService.triggerDemoHUD(.battery) }
    @objc private func demoBluetooth() { viewModel.hudService.triggerDemoHUD(.bluetooth) }
    @objc private func demoFocus() { viewModel.hudService.triggerDemoHUD(.focus) }

    @objc private func openSettings() {
        if let win = settingsWindow {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 460),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = "Dynamic Island Settings"
        win.titlebarAppearsTransparent = true
        win.center()
        win.isReleasedWhenClosed = false
        win.contentView = NSHostingView(rootView: SettingsView(viewModel: viewModel))
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow = win
    }

    @objc private func openOnboarding() {
        if let win = onboardingWindow {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 420),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = "Welcome to Dynamic Island"
        win.center()
        win.isReleasedWhenClosed = false
        win.contentView = NSHostingView(rootView: OnboardingView(viewModel: viewModel) { [weak win] in
            win?.close()
        })
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        onboardingWindow = win
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
