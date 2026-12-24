import AppKit
import ApplicationServices
import CoreAudio
import Foundation
import IOBluetooth
import IOKit.ps
import Observation
import SwiftUI

@Observable
final class SystemHUDService {
    var onHUD: ((HUDPayload) -> Void)?
    var outputDevices: [AudioOutputDevice] = []
    var currentVolume: Float = 0.5
    var isMuted: Bool = false
    var batteryLevel: Int = 100
    var isCharging: Bool = false
    var isFocusActive: Bool = false

    private var defaultDeviceID: AudioDeviceID = kAudioObjectUnknown
    private var volumeListenerBlock: AudioObjectPropertyListenerBlock?
    private var muteListenerBlock: AudioObjectPropertyListenerBlock?
    private var defaultDeviceListenerBlock: AudioObjectPropertyListenerBlock?

    private var dsHandle: UnsafeMutableRawPointer?
    private typealias DSGetBrightnessFunc = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias DSSetBrightnessFunc = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private var dsGetBrightness: DSGetBrightnessFunc?
    private var dsSetBrightness: DSSetBrightnessFunc?
    private var lastBrightness: Float = -1
    private var brightnessTimer: Timer?

    private var mediaKeyTap: CFMachPort?
    private var mediaKeyRunLoopSource: CFRunLoopSource?
    private var tapRetryTimer: Timer?

    private var powerRunLoopSource: CFRunLoopSource?
    private var lastChargingState: Bool?
    private var lastLowBatteryAlertLevel: Int?

    private var btNotification: IOBluetoothUserNotification?

    init() {
        setupCoreAudio()
        setupBrightnessObserver()
        setupMediaKeyInterceptor()
        setupBatteryObserver()
        setupBluetoothObserver()
        setupFocusObserver()
        refreshAudioOutputDevices()
    }

    deinit {
        brightnessTimer?.invalidate()
        tapRetryTimer?.invalidate()
        if let src = mediaKeyRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
        }
        if let tap = mediaKeyTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        btNotification?.unregister()
        if let src = powerRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), src, .defaultMode)
        }
        if let handle = dsHandle {
            dlclose(handle)
        }
        DistributedNotificationCenter.default().removeObserver(self)
    }

    // MARK: - CoreAudio (Volume + Output Devices)

    private func setupCoreAudio() {
        defaultDeviceID = getDefaultOutputDeviceID()
        readCurrentVolume(notify: false)
        attachDeviceListeners(for: defaultDeviceID)

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                let newID = self.getDefaultOutputDeviceID()
                if newID != self.defaultDeviceID {
                    self.defaultDeviceID = newID
                    self.attachDeviceListeners(for: newID)
                    self.readCurrentVolume(notify: false)
                    self.refreshAudioOutputDevices()
                }
            }
        }
        defaultDeviceListenerBlock = block
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            DispatchQueue.main,
            block
        )
    }

    private func attachDeviceListeners(for deviceID: AudioDeviceID) {
        guard deviceID != kAudioObjectUnknown else { return }

        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if !AudioObjectHasProperty(deviceID, &volAddr) {
            volAddr.mElement = 1
        }
        let vBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.readCurrentVolume(notify: true)
            }
        }
        volumeListenerBlock = vBlock
        AudioObjectAddPropertyListenerBlock(deviceID, &volAddr, DispatchQueue.main, vBlock)

        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let mBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.readCurrentVolume(notify: true)
            }
        }
        muteListenerBlock = mBlock
        AudioObjectAddPropertyListenerBlock(deviceID, &muteAddr, DispatchQueue.main, mBlock)
    }

    private func getDefaultOutputDeviceID() -> AudioDeviceID {
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID)
        return deviceID
    }

    private func readCurrentVolume(notify: Bool) {
        guard defaultDeviceID != kAudioObjectUnknown else { return }

        var vol: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if !AudioObjectHasProperty(defaultDeviceID, &volAddr) {
            volAddr.mElement = 1
        }
        AudioObjectGetPropertyData(defaultDeviceID, &volAddr, 0, nil, &size, &vol)

        var muteVal: UInt32 = 0
        var muteSize = UInt32(MemoryLayout<UInt32>.size)
        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectGetPropertyData(defaultDeviceID, &muteAddr, 0, nil, &muteSize, &muteVal)

        let muted = muteVal != 0 || vol <= 0.001
        let changed = abs(vol - currentVolume) > 0.005 || muted != isMuted
        currentVolume = vol
        isMuted = muted

        if notify && changed && AppSettings.shared.enableVolumeHUD {
            let icon: String
            if muted {
                icon = "speaker.slash.fill"
            } else if vol < 0.33 {
                icon = "speaker.wave.1.fill"
            } else if vol < 0.66 {
                icon = "speaker.wave.2.fill"
            } else {
                icon = "speaker.wave.3.fill"
            }
            onHUD?(HUDPayload(
                kind: .volume,
                title: "Volume",
                value: muted ? 0 : Double(vol),
                isMuted: muted,
                iconName: icon,
                accentColor: .white
            ))
        }
    }

    func refreshAudioOutputDevices() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize) == noErr else {
            return
        }
        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize, &deviceIDs) == noErr else {
            return
        }

        let currentDefault = getDefaultOutputDeviceID()
        var results: [AudioOutputDevice] = []

        for id in deviceIDs {
            var streamAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            var streamSize: UInt32 = 0
            AudioObjectGetPropertyDataSize(id, &streamAddr, 0, nil, &streamSize)
            guard streamSize > 0 else { continue }

            var nameAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceNameCFString,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var unmanagedName: Unmanaged<CFString>?
            var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            AudioObjectGetPropertyData(id, &nameAddr, 0, nil, &nameSize, &unmanagedName)
            let nameStr = (unmanagedName?.takeRetainedValue() as String?) ?? "Audio Device"

            let icon: String
            let lower = nameStr.lowercased()
            if lower.contains("airpods") {
                icon = "airpodspro"
            } else if lower.contains("headphone") || lower.contains("buds") || lower.contains("beats") {
                icon = "headphones"
            } else if lower.contains("display") || lower.contains("hdmi") {
                icon = "display"
            } else {
                icon = "laptopcomputer"
            }

            results.append(AudioOutputDevice(
                id: id,
                name: nameStr,
                isDefault: id == currentDefault,
                iconName: icon
            ))
        }
        outputDevices = results
    }

    func selectOutputDevice(_ device: AudioOutputDevice) {
        var deviceID = AudioDeviceID(device.id)
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, size, &deviceID)
        refreshAudioOutputDevices()
    }

    // MARK: - Media Key Interceptor (Suppresses native macOS Volume & Brightness HUD)

    private func setupMediaKeyInterceptor() {
        if !AXIsProcessTrusted() {
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }
        if !installMediaKeyTap() {
            tapRetryTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] timer in
                guard let self else {
                    timer.invalidate()
                    return
                }
                if self.installMediaKeyTap() {
                    timer.invalidate()
                    self.tapRetryTimer = nil
                }
            }
        }
    }

    @discardableResult
    private func installMediaKeyTap() -> Bool {
        guard mediaKeyTap == nil else { return true }
        let systemDefinedMask: CGEventMask = 1 << 14 // NX_SYSDEFINED
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: systemDefinedMask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let service = Unmanaged<SystemHUDService>.fromOpaque(userInfo).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = service.mediaKeyTap {
                        CGEvent.tapEnable(tap: tap, enable: true)
                    }
                    return Unmanaged.passUnretained(event)
                }
                if service.handleSystemDefinedEvent(event) {
                    return nil // Swallow event so native macOS HUD does not appear
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: refcon
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        mediaKeyTap = tap
        mediaKeyRunLoopSource = source
        return true
    }

    private func handleSystemDefinedEvent(_ cgEvent: CGEvent) -> Bool {
        guard let nsEvent = NSEvent(cgEvent: cgEvent),
              nsEvent.type == .systemDefined,
              nsEvent.subtype.rawValue == 8 else {
            return false
        }

        let data1 = nsEvent.data1
        let keyCode = (data1 & 0xFFFF0000) >> 16
        let keyFlags = data1 & 0x0000FFFF
        let keyState = (keyFlags & 0xFF00) >> 8
        let isKeyDown = (keyState == 0x0A)
        let isKeyUp = (keyState == 0x0B)
        guard isKeyDown || isKeyUp else { return false }

        let fineStep = nsEvent.modifierFlags.contains([.option, .shift])
        let step: Float = fineStep ? (1.0 / 64.0) : (1.0 / 16.0)

        switch keyCode {
        case 0: // NX_KEYTYPE_SOUND_UP
            guard AppSettings.shared.enableVolumeHUD else { return false }
            if isKeyDown { adjustVolume(delta: step) }
            return true
        case 1: // NX_KEYTYPE_SOUND_DOWN
            guard AppSettings.shared.enableVolumeHUD else { return false }
            if isKeyDown { adjustVolume(delta: -step) }
            return true
        case 7: // NX_KEYTYPE_MUTE
            guard AppSettings.shared.enableVolumeHUD else { return false }
            if isKeyDown { toggleMute() }
            return true
        case 2: // NX_KEYTYPE_BRIGHTNESS_UP
            guard AppSettings.shared.enableBrightnessHUD, dsSetBrightness != nil else { return false }
            if isKeyDown { adjustBrightness(delta: step) }
            return true
        case 3: // NX_KEYTYPE_BRIGHTNESS_DOWN
            guard AppSettings.shared.enableBrightnessHUD, dsSetBrightness != nil else { return false }
            if isKeyDown { adjustBrightness(delta: -step) }
            return true
        default:
            return false
        }
    }

    private func adjustVolume(delta: Float) {
        guard defaultDeviceID != kAudioObjectUnknown else { return }
        var newVol = min(max((isMuted && delta > 0 ? 0 : currentVolume) + delta, 0), 1)
        var muteVal: UInt32 = newVol <= 0.001 ? 1 : 0

        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(defaultDeviceID, &muteAddr) {
            AudioObjectSetPropertyData(defaultDeviceID, &muteAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &muteVal)
        }

        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(defaultDeviceID, &volAddr) {
            AudioObjectSetPropertyData(defaultDeviceID, &volAddr, 0, nil, UInt32(MemoryLayout<Float32>.size), &newVol)
        } else {
            for ch: UInt32 in 1...2 {
                volAddr.mElement = ch
                if AudioObjectHasProperty(defaultDeviceID, &volAddr) {
                    AudioObjectSetPropertyData(defaultDeviceID, &volAddr, 0, nil, UInt32(MemoryLayout<Float32>.size), &newVol)
                }
            }
        }
        DispatchQueue.main.async {
            self.readCurrentVolume(notify: true)
        }
    }

    private func toggleMute() {
        guard defaultDeviceID != kAudioObjectUnknown else { return }
        var muteVal: UInt32 = isMuted ? 0 : 1
        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(defaultDeviceID, &muteAddr) {
            AudioObjectSetPropertyData(defaultDeviceID, &muteAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &muteVal)
        }
        DispatchQueue.main.async {
            self.readCurrentVolume(notify: true)
        }
    }

    private func adjustBrightness(delta: Float) {
        guard let getFn = dsGetBrightness, let setFn = dsSetBrightness else { return }
        let display = CGMainDisplayID()
        var current: Float = lastBrightness >= 0 ? lastBrightness : 0.5
        _ = getFn(display, &current)
        let target = min(max(current + delta, 0), 1)
        _ = setFn(display, target)
        lastBrightness = target
        DispatchQueue.main.async {
            self.onHUD?(HUDPayload(
                kind: .brightness,
                title: "Brightness",
                value: Double(target),
                isMuted: false,
                iconName: target < 0.35 ? "sun.min.fill" : "sun.max.fill",
                accentColor: .yellow
            ))
        }
    }

    // MARK: - DisplayServices (Brightness with ambient auto-brightness filter)

    private func setupBrightnessObserver() {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        guard let handle = dlopen(path, RTLD_NOW) else { return }
        dsHandle = handle
        if let sym = dlsym(handle, "DisplayServicesGetBrightness") {
            dsGetBrightness = unsafeBitCast(sym, to: DSGetBrightnessFunc.self)
        }
        if let sym = dlsym(handle, "DisplayServicesSetBrightness") {
            dsSetBrightness = unsafeBitCast(sym, to: DSSetBrightnessFunc.self)
        }

        var initial: Float = 0
        if let fn = dsGetBrightness, fn(CGMainDisplayID(), &initial) == 0 {
            lastBrightness = initial
        }

        brightnessTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            self?.checkBrightness()
        }
    }

    private func checkBrightness() {
        guard let fn = dsGetBrightness, AppSettings.shared.enableBrightnessHUD else { return }
        var current: Float = 0
        guard fn(CGMainDisplayID(), &current) == 0 else { return }
        if lastBrightness < 0 {
            lastBrightness = current
            return
        }
        let delta = abs(current - lastBrightness)
        // Filter out tiny ambient light sensor micro-adjustments (< 1.5%)
        if delta >= 0.015 {
            lastBrightness = current
            let icon = current < 0.45 ? "sun.min.fill" : "sun.max.fill"
            onHUD?(HUDPayload(
                kind: .brightness,
                title: "Brightness",
                value: Double(current),
                iconName: icon,
                accentColor: .yellow
            ))
        }
    }

    // MARK: - IOKit Battery

    private func setupBatteryObserver() {
        readBattery(notify: false)

        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let service = Unmanaged<SystemHUDService>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async {
                service.readBattery(notify: true)
            }
        }, context)?.takeRetainedValue() {
            powerRunLoopSource = source
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .defaultMode)
        }
    }

    private func readBattery(notify: Bool) {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return
        }
        for source in sources {
            guard let desc = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            let capacity = desc[kIOPSCurrentCapacityKey] as? Int ?? 100
            let charging = (desc[kIOPSIsChargingKey] as? Bool ?? false) ||
                           (desc[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)

            batteryLevel = capacity
            isCharging = charging

            if notify && AppSettings.shared.enableBatteryHUD {
                if let prev = lastChargingState, prev != charging {
                    onHUD?(HUDPayload(
                        kind: .battery,
                        title: charging ? "Charging" : "On Battery",
                        subtitle: "\(capacity)%",
                        value: Double(capacity) / 100.0,
                        iconName: charging ? "bolt.batteryblock.fill" : "battery.75percent",
                        accentColor: charging ? .green : .white
                    ))
                } else if !charging && capacity <= 15 && lastLowBatteryAlertLevel != capacity {
                    lastLowBatteryAlertLevel = capacity
                    onHUD?(HUDPayload(
                        kind: .battery,
                        title: "Low Battery",
                        subtitle: "\(capacity)%",
                        value: Double(capacity) / 100.0,
                        iconName: "battery.25percent",
                        accentColor: .red
                    ))
                }
            }
            lastChargingState = charging
            break
        }
    }

    // MARK: - Bluetooth (AirPods & Headphones)

    private func setupBluetoothObserver() {
        btNotification = IOBluetoothDevice.register(
            forConnectNotifications: self,
            selector: #selector(handleBluetoothConnect(_:device:))
        )
    }

    @objc private func handleBluetoothConnect(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        guard AppSettings.shared.enableBluetoothHUD else { return }
        let name = device.name ?? "Bluetooth Device"
        let lower = name.lowercased()
        let icon: String
        if lower.contains("airpods") {
            icon = "airpodspro"
        } else if lower.contains("mouse") {
            icon = "magicmouse.fill"
        } else if lower.contains("keyboard") {
            icon = "keyboard.fill"
        } else {
            icon = "headphones"
        }
        // Read battery level from IOBluetoothDevice if exposed
        let batteryPct = readBluetoothBattery(device)
        DispatchQueue.main.async { [weak self] in
            self?.refreshAudioOutputDevices()
            self?.onHUD?(HUDPayload(
                kind: .bluetooth,
                title: name,
                subtitle: batteryPct.map { "\($0)%" } ?? "Connected",
                value: batteryPct.map { Double($0) / 100.0 } ?? 1.0,
                iconName: icon,
                accentColor: .green
            ))
        }
    }

    private func readBluetoothBattery(_ device: IOBluetoothDevice) -> Int? {
        let keys = ["batteryPercentCombined", "batteryPercentSingle", "batteryPercentLeft", "batteryPercentRight"]
        for key in keys {
            if device.responds(to: NSSelectorFromString(key)),
               let val = device.value(forKey: key) as? Int,
               val > 0 && val <= 100 {
                return val
            }
        }
        return nil
    }

    // MARK: - Focus Mode

    private func setupFocusObserver() {
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleFocusChanged(_:)),
            name: Notification.Name("com.apple.controlcenter.focus.changed"),
            object: nil
        )
    }

    @objc private func handleFocusChanged(_ notification: Notification) {
        guard AppSettings.shared.enableFocusHUD else { return }
        isFocusActive.toggle()
        onHUD?(HUDPayload(
            kind: .focus,
            title: isFocusActive ? "Focus On" : "Focus Off",
            iconName: isFocusActive ? "moon.fill" : "moon",
            accentColor: .purple
        ))
    }

    // MARK: - Demo trigger for testing from Menu Bar

    func triggerDemoHUD(_ kind: HUDKind) {
        switch kind {
        case .volume:
            onHUD?(HUDPayload(kind: .volume, title: "Volume", value: 0.72, iconName: "speaker.wave.3.fill", accentColor: .white))
        case .brightness:
            onHUD?(HUDPayload(kind: .brightness, title: "Brightness", value: 0.85, iconName: "sun.max.fill", accentColor: .yellow))
        case .battery:
            onHUD?(HUDPayload(kind: .battery, title: "Charging", subtitle: "\(batteryLevel)%", value: Double(batteryLevel) / 100.0, iconName: "bolt.batteryblock.fill", accentColor: .green))
        case .bluetooth:
            onHUD?(HUDPayload(kind: .bluetooth, title: "AirPods Pro", subtitle: "78%", value: 0.78, iconName: "airpodspro", accentColor: .green))
        case .focus:
            onHUD?(HUDPayload(kind: .focus, title: "Do Not Disturb", subtitle: "On", iconName: "moon.fill", accentColor: .purple))
        }
    }
}
