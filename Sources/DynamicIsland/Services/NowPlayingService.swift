import AppKit
import ApplicationServices
import Foundation
import Observation
import SwiftUI

enum PlaybackRepeatMode: Int {
    case off = 0
    case one = 1
    case all = 2

    var next: PlaybackRepeatMode {
        switch self {
        case .off: .all
        case .all: .one
        case .one: .off
        }
    }

    /// MediaRemote uses 1 = off, 2 = one, 3 = all (0 = unknown). Our rawValues differ, so map explicitly.
    var mediaRemoteValue: Int {
        switch self {
        case .off: 1
        case .one: 2
        case .all: 3
        }
    }

    static func fromMediaRemote(_ value: Int) -> PlaybackRepeatMode? {
        switch value {
        case 1: .off
        case 2: .one
        case 3: .all
        default: nil
        }
    }
}

enum FavoritePermission: String, Identifiable {
    case accessibility
    case automation
    case playerUnavailable

    var title: String {
        switch self {
        case .accessibility: "Accessibility Access Not Detected"
        case .automation: "Automation Access Required"
        case .playerUnavailable: "Player Control Unavailable"
        }
    }

    var id: String { rawValue }

    var message: String {
        switch self {
        case .accessibility:
            "macOS doesn't recognize Accessibility access for this copy of Dynamic Island. Remove its old entry in Privacy & Security → Accessibility, add the current app, enable it, then reopen Dynamic Island."
        case .automation:
            "Allow Dynamic Island to control Music in System Settings → Privacy & Security → Automation, then try again."
        case .playerUnavailable:
            "Dynamic Island couldn't find a Like button in the current music player."
        }
    }

    var settingsURL: URL? {
        switch self {
        case .accessibility:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        case .automation:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
        case .playerUnavailable:
            nil
        }
    }
}

@Observable
final class NowPlayingService {
    var onTrackChanged: ((String, String, TimeInterval) -> Void)?
    var info = NowPlayingInfo()
    var favoritePermission: FavoritePermission?
    private(set) var nowPlayingProcessIdentifier: pid_t?
    private(set) var isShuffleEnabled = false
    private(set) var repeatMode: PlaybackRepeatMode = .off
    /// Mode we asked the player for and have not yet seen confirmed in its reported state.
    private var pendingRepeatMode: PlaybackRepeatMode?
    var lastTransitionForward: Bool = true
    var isLoadingArtwork: Bool = false
    var artworkGeneration: Int = 0
    var trackChangeCount: Int = 0
    private var lastNonEmptyTitle: String = ""
    private var lastNotifiedTrackKey: String = ""
    private var artworkLookupTask: Task<Void, Never>?
    var favoriteTracks: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "favoriteTracks") ?? [])

    private var currentTrackKey: String {
        "\(info.title)—\(info.artist)"
    }

    var isCurrentTrackFavorite: Bool {
        info.hasTrack && favoriteTracks.contains(currentTrackKey)
    }

    func toggleFavoriteCurrentTrack(requestPermission: Bool = true) {
        guard info.hasTrack else { return }
        let key = currentTrackKey
        let shouldLike = !favoriteTracks.contains(key)
        let bundleID = resolvedPlayerBundleID()
        favoritePermission = nil

        guard !bundleID.isEmpty else {
            if requestPermission {
                favoritePermission = .playerUnavailable
            }
            return
        }
        if bundleID != "com.apple.Music", !AXIsProcessTrusted() {
            guard requestPermission else { return }
            favoritePermission = .accessibility
            return
        }

        sendLikeToActivePlayer(liked: shouldLike, bundleID: bundleID) { [weak self] result in
            guard let self, self.currentTrackKey == key else { return }
            switch result {
            case .success:
                if shouldLike {
                    self.favoriteTracks.insert(key)
                } else {
                    self.favoriteTracks.remove(key)
                }
                UserDefaults.standard.set(Array(self.favoriteTracks), forKey: "favoriteTracks")
            case .accessibility:
                if requestPermission {
                    self.favoritePermission = .accessibility
                }
            case .automation:
                if requestPermission {
                    self.favoritePermission = .automation
                }
            case .failed:
                if requestPermission {
                    self.favoritePermission = .playerUnavailable
                }
            }
        }
    }

    private enum FavoriteActionResult {
        case success
        case accessibility
        case automation
        case failed
    }

    private func resolvedPlayerBundleID() -> String {
        let running = NSWorkspace.shared.runningApplications
        if let bundleID = info.bundleIdentifier, !bundleID.isEmpty,
           bundleID != Bundle.main.bundleIdentifier,
           bundleID != "com.apple.finder" {
            return bundleID
        }
        if let processID = nowPlayingProcessIdentifier,
           let app = running.first(where: { $0.processIdentifier == processID }),
           let bundleID = app.bundleIdentifier,
           bundleID != Bundle.main.bundleIdentifier {
            return bundleID
        }
        if let app = running.first(where: {
            ($0.bundleIdentifier ?? "").lowercased().contains("yandex")
                && ($0.bundleIdentifier ?? "").lowercased().contains("music")
        }), let bundleID = app.bundleIdentifier {
            return bundleID
        }
        if running.contains(where: { $0.bundleIdentifier == "com.spotify.client" }) {
            return "com.spotify.client"
        }
        if running.contains(where: { $0.bundleIdentifier == "com.apple.Music" }) {
            return "com.apple.Music"
        }
        return ""
    }

    private func sendLikeToActivePlayer(
        liked: Bool,
        bundleID: String,
        completion: @escaping (FavoriteActionResult) -> Void
    ) {
        guard !bundleID.isEmpty else {
            completion(.failed)
            return
        }

        let bid = bundleID
        DispatchQueue.global(qos: .userInitiated).async {
            let result: FavoriteActionResult
            if bid == "com.apple.Music" {
                let val = liked ? "true" : "false"
                let scriptSource = """
                tell application "Music"
                    if player state is playing or player state is paused then
                        set currentTrack to current track
                        try
                            set favorited of currentTrack to \(val)
                        on error
                            set loved of currentTrack to \(val)
                        end try
                    end if
                end tell
                """
                var error: NSDictionary?
                if let script = NSAppleScript(source: scriptSource) {
                    script.executeAndReturnError(&error)
                    result = error == nil ? .success : .automation
                } else {
                    result = .failed
                }
            } else if bid.lowercased().contains("yandex") {
                let pressed = Self.pressLikeButtonViaAX(bundleIDSubstring: bid)
                result = pressed || Self.clickYandexLikeButton()
                    ? .success
                    : (AXIsProcessTrusted() ? .failed : .accessibility)
            } else if bid == "com.spotify.client" {
                let pressed = Self.pressLikeButtonViaAX(bundleIDSubstring: bid)
                result = pressed || Self.sendKeyToApp(bundleIDSubstring: bid, keyCode: 11, flags: [.maskAlternate, .maskShift])
                    ? .success
                    : (AXIsProcessTrusted() ? .failed : .accessibility)
            } else if Self.pressLikeButtonViaAX(bundleIDSubstring: bid) {
                result = .success
            } else {
                result = .failed
            }
            DispatchQueue.main.async {
                completion(result)
            }
        }
    }

    /// Searches the target app's Accessibility tree for the player-bar Like / Favorite button (bottom-most match) and presses it.
    private static func pressLikeButtonViaAX(bundleIDSubstring: String) -> Bool {
        pressPlayerButtonViaAX(bundleIDSubstring: bundleIDSubstring)
    }

    private static func pressPlayerButtonViaAX(bundleIDSubstring: String, matching: [String]? = nil) -> Bool {
        guard let button = findPlayerLikeButton(bundleIDSubstring: bundleIDSubstring, matching: matching) else {
            return false
        }
        return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
    }

    private static func clickYandexLikeButton() -> Bool {
        let previousApp = NSWorkspace.shared.frontmostApplication
        guard let target = NSWorkspace.shared.runningApplications.first(where: {
            ($0.bundleIdentifier ?? "").lowercased().contains("yandex")
                && ($0.bundleIdentifier ?? "").lowercased().contains("music")
        }) else { return false }

        let appElement = AXUIElementCreateApplication(target.processIdentifier)
        AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement],
              let window = windows.first else {
            return false
        }

        var positionRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let positionValue = positionRef,
              let sizeValue = sizeRef,
              CFGetTypeID(positionValue) == AXValueGetTypeID(),
              CFGetTypeID(sizeValue) == AXValueGetTypeID() else {
            return false
        }

        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &origin),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size),
              size.width > 500,
              size.height > 300 else {
            return false
        }

        // Yandex Music's desktop player bar places the track heart near 74% of the
        // content width and 93% of the window height.
        let clickPoint = CGPoint(
            x: origin.x + size.width * 0.74,
            y: origin.y + size.height * 0.93
        )
        let source = CGEventSource(stateID: .hidSystemState)

        DispatchQueue.main.async {
            target.activate(options: [.activateAllWindows])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                guard let move = CGEvent(
                    mouseEventSource: source,
                    mouseType: .mouseMoved,
                    mouseCursorPosition: clickPoint,
                    mouseButton: .left
                ),
                let down = CGEvent(
                    mouseEventSource: source,
                    mouseType: .leftMouseDown,
                    mouseCursorPosition: clickPoint,
                    mouseButton: .left
                ),
                let up = CGEvent(
                    mouseEventSource: source,
                    mouseType: .leftMouseUp,
                    mouseCursorPosition: clickPoint,
                    mouseButton: .left
                ) else { return }

                move.post(tap: .cghidEventTap)
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    if let previousApp,
                       previousApp.processIdentifier != target.processIdentifier {
                        previousApp.activate(options: [])
                    }
                }
            }
        }
        return true
    }

    private static func findPlayerLikeButton(bundleIDSubstring: String, matching: [String]? = nil) -> AXUIElement? {
        guard let target = NSWorkspace.shared.runningApplications.first(where: {
            ($0.bundleIdentifier ?? "").lowercased().contains(bundleIDSubstring.lowercased())
        }) else { return nil }

        let appElement = AXUIElementCreateApplication(target.processIdentifier)
        // Enable accessibility tree in Electron/Chromium apps (Yandex Music, Spotify)
        AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)

        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement] else {
            return nil
        }

        let keywords = matching ?? [
            "нравится", "лайк", "убрать лайк", "добавить в коллекцию",
            "like", "unlike", "favorite", "save to your library", "remove from your library"
        ]

        var candidates: [(element: AXUIElement, position: CGPoint)] = []
        for window in windows {
            guard let frame = accessibilityFrame(of: window) else { continue }
            var windowCandidates: [(element: AXUIElement, position: CGPoint)] = []
            collectLikeButtons(in: window, keywords: keywords, depth: 0, results: &windowCandidates)
            candidates.append(contentsOf: windowCandidates.filter { candidate in
                frame.contains(candidate.position)
            })
        }

        // The active player bar is the lowest visible matching control.
        return candidates.max(by: { $0.position.y < $1.position.y })?.element
    }

    private static func accessibilityFrame(of element: AXUIElement) -> CGRect? {
        var positionRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let positionRef,
              let sizeRef,
              CFGetTypeID(positionRef) == AXValueGetTypeID(),
              CFGetTypeID(sizeRef) == AXValueGetTypeID() else {
            return nil
        }

        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionRef as! AXValue, .cgPoint, &position),
              AXValueGetValue(sizeRef as! AXValue, .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: position, size: size)
    }

    private static func collectLikeButtons(
        in element: AXUIElement,
        keywords: [String],
        depth: Int,
        results: inout [(element: AXUIElement, position: CGPoint)]
    ) {
        guard depth < 35 else { return }

        var roleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef)
        let role = (roleRef as? String) ?? ""

        if role == kAXButtonRole as String || role == kAXCheckBoxRole as String {
            let attrs: [String] = [
                kAXDescriptionAttribute as String,
                kAXTitleAttribute as String,
                kAXHelpAttribute as String
            ]
            for attr in attrs {
                var valRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(element, attr as CFString, &valRef) == .success,
                   let text = (valRef as? String)?.lowercased(), !text.isEmpty,
                   keywords.contains(where: { text.contains($0) }) {
                    var position = CGPoint.zero
                    var posRef: CFTypeRef?
                    if AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
                       let posVal = posRef,
                       CFGetTypeID(posVal) == AXValueGetTypeID() {
                        _ = AXValueGetValue(posVal as! AXValue, .cgPoint, &position)
                    }
                    results.append((element, position))
                    return
                }
            }
        }

        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return
        }

        for child in children {
            collectLikeButtons(in: child, keywords: keywords, depth: depth + 1, results: &results)
        }
    }

    func syncLikedStateFromPlayer(title: String, artist: String) {
        guard !title.isEmpty, AXIsProcessTrusted() else { return }
        let key = "\(title)—\(artist)"
        let bundleID = info.bundleIdentifier ?? ""

        DispatchQueue.global(qos: .utility).async { [weak self] in
            var isLiked: Bool?
            if bundleID == "com.apple.Music" {
                let scriptSource = """
                tell application "Music"
                    if player state is playing or player state is paused then
                        set currentTrack to current track
                        try
                            return favorited of currentTrack
                        on error
                            return loved of currentTrack
                        end try
                    end if
                end tell
                """
                var err: NSDictionary?
                if let script = NSAppleScript(source: scriptSource) {
                    let res = script.executeAndReturnError(&err)
                    if err == nil { isLiked = res.booleanValue }
                }
            } else {
                let sub = bundleID == "com.spotify.client" ? "com.spotify.client" : "yandex"
                if let btn = Self.findPlayerLikeButton(bundleIDSubstring: sub) {
                    var valRef: CFTypeRef?
                    if AXUIElementCopyAttributeValue(btn, kAXValueAttribute as CFString, &valRef) == .success,
                       let num = valRef as? NSNumber {
                        isLiked = num.boolValue
                    } else {
                        for attr in [kAXDescriptionAttribute as String, kAXTitleAttribute as String] {
                            var textRef: CFTypeRef?
                            if AXUIElementCopyAttributeValue(btn, attr as CFString, &textRef) == .success,
                               let text = (textRef as? String)?.lowercased() {
                                if text.contains("убрать") || text.contains("unlike") || text.contains("remove") {
                                    isLiked = true
                                    break
                                } else if text.contains("нравится") || text.contains("like") || text.contains("save") {
                                    isLiked = false
                                    break
                                }
                            }
                        }
                    }
                }
            }

            guard let isLiked else { return }
            DispatchQueue.main.async {
                guard let self, self.currentTrackKey == key else { return }
                if isLiked {
                    self.favoriteTracks.insert(key)
                } else {
                    self.favoriteTracks.remove(key)
                }
                UserDefaults.standard.set(Array(self.favoriteTracks), forKey: "favoriteTracks")
            }
        }
    }

    private static func sendKeyToApp(bundleIDSubstring: String, keyCode: CGKeyCode, flags: CGEventFlags) -> Bool {
        let prevApp = NSWorkspace.shared.frontmostApplication
        guard let target = NSWorkspace.shared.runningApplications.first(where: {
            ($0.bundleIdentifier ?? "").lowercased().contains(bundleIDSubstring.lowercased())
        }) else { return false }

        DispatchQueue.main.async {
            target.activate(options: [.activateAllWindows])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                let src = CGEventSource(stateID: .hidSystemState)
                if let down = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true),
                   let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) {
                    down.flags = flags
                    up.flags = flags
                    down.post(tap: .cghidEventTap)
                    up.post(tap: .cghidEventTap)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) {
                    if let prevApp, prevApp.processIdentifier != target.processIdentifier {
                        prevApp.activate(options: [])
                    }
                }
            }
        }
        return true
    }

    private var helperProcess: Process?
    private var stdinPipe: Pipe?
    private var stdoutPipe: Pipe?
    private var readBuffer = Data()
    private var lastPlayToggleAt: Date = .distantPast
    private var lastSeekAt: Date = .distantPast
    private var isScrubbing: Bool = false
    private var emptyTrackClearTask: Task<Void, Never>?

    init() {
        startMediaRemoteBridge()
    }

    deinit {
        stopMediaRemoteBridge()
    }

    private func stopMediaRemoteBridge() {
        stdinPipe?.fileHandleForWriting.closeFile()
        if let proc = helperProcess, proc.isRunning {
            proc.terminate()
        }
        helperProcess = nil
    }

    /// Runs a lightweight Apple-signed `/usr/bin/swift` bridge so macOS 15.4+/26
    /// `mediaremoted` allows reading Now Playing info & artwork from all apps (Yandex Music, Spotify, browsers, etc.).
    private func startMediaRemoteBridge() {
        let script = """
        import Foundation

        guard let handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW) else {
            exit(1)
        }

        typealias MRRegister = @convention(c) (DispatchQueue) -> Void
        typealias MRGetInfo = @convention(c) (DispatchQueue, @escaping ([String: Any]?) -> Void) -> Void
        typealias MRGetAppDisplayID = @convention(c) (DispatchQueue, @escaping (CFString?) -> Void) -> Void
        typealias MRGetAppPID = @convention(c) (DispatchQueue, @escaping (Int32) -> Void) -> Void
        typealias MRSendCmd = @convention(c) (UInt32, AnyObject?) -> Bool
        typealias MRSetElapsed = @convention(c) (Double) -> Void
        typealias MRSetRepeat = @convention(c) (Int32) -> Void

        let mrRegister = unsafeBitCast(dlsym(handle, "MRMediaRemoteRegisterForNowPlayingNotifications")!, to: MRRegister.self)
        let mrGetInfo = unsafeBitCast(dlsym(handle, "MRMediaRemoteGetNowPlayingInfo")!, to: MRGetInfo.self)
        let mrGetAppDisplayID = dlsym(handle, "MRMediaRemoteGetNowPlayingApplicationDisplayID")
            .map { unsafeBitCast($0, to: MRGetAppDisplayID.self) }
        let mrGetAppPID = dlsym(handle, "MRMediaRemoteGetNowPlayingApplicationPID")
            .map { unsafeBitCast($0, to: MRGetAppPID.self) }
        let mrSendCmd = unsafeBitCast(dlsym(handle, "MRMediaRemoteSendCommand")!, to: MRSendCmd.self)
        let mrSetElapsed = unsafeBitCast(dlsym(handle, "MRMediaRemoteSetElapsedTime")!, to: MRSetElapsed.self)
        let mrSetRepeat = dlsym(handle, "MRMediaRemoteSetRepeatMode")
            .map { unsafeBitCast($0, to: MRSetRepeat.self) }

        let ioQueue = DispatchQueue(label: "com.dynamicisland.mr")
        var lastArtworkKey: String = ""
        var pendingArtworkTitle: String = ""
        var artworkRetries: Int = 0

        func emitNowPlaying() {
            mrGetInfo(ioQueue) { dict in
                var payload: [String: Any] = [:]
                if let dict, !dict.isEmpty {
                    let title = dict["kMRMediaRemoteNowPlayingInfoTitle"] as? String ?? ""
                    payload["title"] = title
                    payload["artist"] = dict["kMRMediaRemoteNowPlayingInfoArtist"] as? String ?? ""
                    payload["album"] = dict["kMRMediaRemoteNowPlayingInfoAlbum"] as? String ?? ""
                    payload["duration"] = dict["kMRMediaRemoteNowPlayingInfoDuration"] as? Double ?? 0
                    payload["elapsed"] = dict["kMRMediaRemoteNowPlayingInfoElapsedTime"] as? Double ?? 0
                    payload["rate"] = dict["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? Double ?? 0
                    if let isExplicit = dict["kMRMediaRemoteNowPlayingInfoIsExplicit"] as? Bool
                        ?? dict["isExplicit"] as? Bool {
                        payload["isExplicit"] = isExplicit
                    }
                    if let mode = dict["kMRMediaRemoteNowPlayingInfoShuffleMode"] as? Int {
                        payload["shuffleMode"] = mode
                    }
                    if let mode = dict["kMRMediaRemoteNowPlayingInfoRepeatMode"] as? Int {
                        payload["repeatMode"] = mode
                    }
                    if let ts = dict["kMRMediaRemoteNowPlayingInfoTimestamp"] as? Date {
                        payload["timestamp"] = ts.timeIntervalSince1970
                    }
                    if let artData = dict["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data, !artData.isEmpty {
                        pendingArtworkTitle = ""
                        artworkRetries = 0
                        let artist = dict["kMRMediaRemoteNowPlayingInfoArtist"] as? String ?? ""
                        let album = dict["kMRMediaRemoteNowPlayingInfoAlbum"] as? String ?? ""
                        let key = "\\(title)-\\(artist)-\\(album)-\\(artData.count)"
                        if key != lastArtworkKey {
                            lastArtworkKey = key
                            payload["artwork"] = artData.base64EncodedString()
                        }
                    } else if !title.isEmpty {
                        if pendingArtworkTitle != title {
                            pendingArtworkTitle = title
                            artworkRetries = 0
                        }
                        if artworkRetries < 6 {
                            artworkRetries += 1
                            ioQueue.asyncAfter(deadline: .now() + 0.12) {
                                emitNowPlaying()
                            }
                        }
                    }
                }
                let emitPayload = {
                    if let data = try? JSONSerialization.data(withJSONObject: payload),
                       let line = String(data: data, encoding: .utf8) {
                        print(line)
                        fflush(stdout)
                    }
                }
                let emitWithDisplayID = {
                    if let mrGetAppDisplayID {
                        mrGetAppDisplayID(ioQueue) { displayID in
                            if let displayID {
                                let bundleID = displayID as String
                                if !bundleID.isEmpty {
                                    payload["bundleID"] = bundleID
                                }
                            }
                            emitPayload()
                        }
                    } else {
                        emitPayload()
                    }
                }
                if let mrGetAppPID {
                    mrGetAppPID(ioQueue) { pid in
                        if pid > 0 {
                            payload["sourcePID"] = pid
                        }
                        emitWithDisplayID()
                    }
                } else {
                    emitWithDisplayID()
                }
            }
        }

        mrRegister(ioQueue)
        let names = [
            "kMRMediaRemoteNowPlayingInfoDidChangeNotification",
            "kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
            "kMRMediaRemoteNowPlayingApplicationDidChangeNotification"
        ]
        for name in names {
            NotificationCenter.default.addObserver(forName: Notification.Name(name), object: nil, queue: nil) { _ in
                emitNowPlaying()
            }
        }

        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            emitNowPlaying()
        }
        emitNowPlaying()

        DispatchQueue.global(qos: .userInteractive).async {
            while let line = readLine() {
                let parts = line.split(separator: " ")
                guard let cmd = parts.first else { continue }
                ioQueue.async {
                    switch cmd {
                    case "toggle":
                        _ = mrSendCmd(2, nil)
                    case "next":
                        _ = mrSendCmd(4, nil)
                    case "prev":
                        _ = mrSendCmd(5, nil)
                    case "shuffle":
                        _ = mrSendCmd(6, nil)
                    case "repeat":
                        _ = mrSendCmd(7, nil)
                    case "setrepeat":
                        if parts.count > 1, let raw = Int32(parts[1]) {
                            if let mrSetRepeat {
                                mrSetRepeat(raw)
                            } else {
                                _ = mrSendCmd(7, nil)
                            }
                        }
                    case "seek":
                        if parts.count > 1, let sec = Double(parts[1]) {
                            mrSetElapsed(sec)
                        }
                    default:
                        break
                    }
                    ioQueue.asyncAfter(deadline: .now() + 0.05) {
                        emitNowPlaying()
                    }
                }
            }
        }

        RunLoop.main.run()
        """

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/swift")
        proc.arguments = ["-e", script]

        let inPipe = Pipe()
        let outPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice

        outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { return }
            DispatchQueue.main.async {
                self?.processStdoutChunk(chunk)
            }
        }

        do {
            try proc.run()
            self.helperProcess = proc
            self.stdinPipe = inPipe
            self.stdoutPipe = outPipe
        } catch {
            // Failed to launch bridge
        }
    }

    private func processStdoutChunk(_ chunk: Data) {
        readBuffer.append(chunk)
        let newline = Data([0x0A])
        while let range = readBuffer.range(of: newline) {
            let lineData = readBuffer.subdata(in: 0..<range.lowerBound)
            readBuffer.removeSubrange(0..<range.upperBound)
            parsePayload(lineData)
        }
    }

    private func parsePayload(_ data: Data) {
        guard let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        guard let title = dict["title"] as? String, !title.isEmpty else {
            if info.hasTrack, emptyTrackClearTask == nil {
                emptyTrackClearTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(1.5))
                    guard let self, !Task.isCancelled else { return }
                    self.info = NowPlayingInfo()
                    self.nowPlayingProcessIdentifier = nil
                    self.lastNonEmptyTitle = ""
                    self.lastNotifiedTrackKey = ""
                    self.onTrackChanged?("", "", 0)
                    self.emptyTrackClearTask = nil
                }
            }
            return
        }
        emptyTrackClearTask?.cancel()
        emptyTrackClearTask = nil

        let artist = dict["artist"] as? String ?? ""
        let album = dict["album"] as? String ?? ""
        let duration = dict["duration"] as? Double ?? 0
        let elapsed = dict["elapsed"] as? Double ?? 0
        let rate = dict["rate"] as? Double ?? 0
        let bundleID = dict["bundleID"] as? String
        let sourcePID = (dict["sourcePID"] as? NSNumber)?.int32Value
        if let mode = dict["shuffleMode"] as? Int {
            isShuffleEnabled = mode != 0
        }
        if let mode = dict["repeatMode"] as? Int, let parsedMode = PlaybackRepeatMode.fromMediaRemote(mode) {
            if let pending = pendingRepeatMode {
                // Ignore stale reports until the player confirms the requested mode.
                if parsedMode == pending {
                    pendingRepeatMode = nil
                    repeatMode = parsedMode
                }
            } else {
                repeatMode = parsedMode
            }
        }
        let updatedAt: Date
        if let ts = dict["timestamp"] as? Double, ts > 0 {
            updatedAt = Date(timeIntervalSince1970: ts)
        } else {
            updatedAt = Date()
        }

        let isPlayingFromBridge = rate > 0
        let effectivePlaying = Date().timeIntervalSince(lastPlayToggleAt) < 0.35
            ? info.isPlaying
            : isPlayingFromBridge

        let titleChanged = (!title.isEmpty && title != lastNonEmptyTitle)
        if titleChanged {
            lastNonEmptyTitle = title
            trackChangeCount += 1
            isLoadingArtwork = dict["artwork"] != nil
            isScrubbing = false
        }
        let trackKey = "\(title)—\(artist)"
        let trackChanged = trackKey != lastNotifiedTrackKey
        if let sourcePID, sourcePID > 0 {
            nowPlayingProcessIdentifier = pid_t(sourcePID)
        } else if trackChanged {
            nowPlayingProcessIdentifier = nil
        }
        let isExplicit = dict["isExplicit"] as? Bool ?? (trackChanged ? false : info.isExplicit)
        let durationBecameKnown = info.duration <= 0 && duration > 0
        if trackChanged {
            lastNotifiedTrackKey = trackKey
            loadHighResolutionArtwork(title: title, artist: artist, album: album)
        }
        // Reset artwork when switching tracks so a missing cover never shows the previous track's artwork
        let currentArtwork = titleChanged ? nil : info.artwork
        let currentAccent = titleChanged ? Color.accentColor : info.accentColor

        let bridgeElapsed = isPlayingFromBridge
            ? min(max(elapsed + max(0, Date().timeIntervalSince(updatedAt)) * (rate > 0 ? rate : 1.0), 0), duration > 0 ? duration : .greatestFiniteMagnitude)
            : elapsed
        let drift = abs(bridgeElapsed - info.currentElapsed)
        let holdLocalElapsed = !trackChanged && !durationBecameKnown && (
            isScrubbing ||
            Date().timeIntervalSince(lastSeekAt) < 0.85 ||
            (effectivePlaying && info.isPlaying && drift < 0.6)
        )
        let effectiveElapsed = holdLocalElapsed ? info.elapsedTime : elapsed
        let effectiveUpdatedAt = holdLocalElapsed ? info.lastUpdated : updatedAt

        let updated = NowPlayingInfo(
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            elapsedTime: effectiveElapsed,
            isPlaying: effectivePlaying,
            isExplicit: isExplicit,
            playbackRate: rate > 0 ? rate : 1.0,
            artwork: currentArtwork,
            accentColor: currentAccent,
            bundleIdentifier: (bundleID?.isEmpty == false) ? bundleID : info.bundleIdentifier,
            lastUpdated: effectiveUpdatedAt
        )
        if updated != info {
            info = updated
        }
        if trackChanged || durationBecameKnown {
            onTrackChanged?(title, artist, duration)
        }

        if let b64 = dict["artwork"] as? String {
            DispatchQueue.global(qos: .userInteractive).async { [weak self] in
                guard let artData = Data(base64Encoded: b64),
                      let img = NSImage(data: artData) else { return }
                let accent = img.dominantAccentColor()
                DispatchQueue.main.async {
                    guard let self, self.info.title == title else { return }
                    if let currentArtwork = self.info.artwork,
                       Self.pixelSize(of: currentArtwork) >= Self.pixelSize(of: img) {
                        self.isLoadingArtwork = false
                        return
                    }
                    self.info.artwork = img
                    self.info.accentColor = accent
                    self.artworkGeneration += 1
                    self.isLoadingArtwork = false
                }
            }
        }
    }

    private struct ITunesSearchResponse: Decodable {
        struct Result: Decodable {
            let trackName: String?
            let artistName: String?
            let collectionName: String?
            let artworkUrl100: URL?
        }

        let results: [Result]
    }

    private func loadHighResolutionArtwork(title: String, artist: String, album: String) {
        artworkLookupTask?.cancel()
        artworkLookupTask = Task { [weak self] in
            do {
                var components = URLComponents(string: "https://itunes.apple.com/search")
                components?.queryItems = [
                    URLQueryItem(name: "term", value: "\(artist) \(title)"),
                    URLQueryItem(name: "entity", value: "song"),
                    URLQueryItem(name: "limit", value: "20")
                ]
                guard let url = components?.url else { return }
                var request = URLRequest(url: url)
                request.timeoutInterval = 8
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let response = response as? HTTPURLResponse,
                      (200..<300).contains(response.statusCode) else {
                    NSLog("High-resolution artwork lookup failed: unexpected HTTP response")
                    return
                }
                try Task.checkCancellation()

                let search = try JSONDecoder().decode(ITunesSearchResponse.self, from: data)
                let normalizedTitle = Self.normalizedMetadata(title)
                let normalizedArtist = Self.normalizedMetadata(artist)
                let normalizedAlbum = Self.normalizedMetadata(album)
                let matchingResults = search.results.filter { result in
                    guard let resultTitle = result.trackName,
                          let resultArtist = result.artistName else { return false }
                    let candidateTitle = Self.normalizedMetadata(resultTitle)
                    let candidateArtist = Self.normalizedMetadata(resultArtist)
                    return candidateTitle == normalizedTitle &&
                        (candidateArtist == normalizedArtist ||
                         candidateArtist.contains(normalizedArtist) ||
                         normalizedArtist.contains(candidateArtist))
                }
                let matchingResult = matchingResults.first { result in
                    guard !normalizedAlbum.isEmpty, let resultAlbum = result.collectionName else { return false }
                    return Self.normalizedMetadata(resultAlbum) == normalizedAlbum
                } ?? matchingResults.first
                guard let artworkURL = matchingResult?.artworkUrl100,
                      let highResolutionURL = Self.highResolutionArtworkURL(from: artworkURL) else { return }

                let (imageData, imageResponse) = try await URLSession.shared.data(from: highResolutionURL)
                guard let imageResponse = imageResponse as? HTTPURLResponse,
                      (200..<300).contains(imageResponse.statusCode),
                      let image = NSImage(data: imageData) else {
                    NSLog("High-resolution artwork download failed: invalid image response")
                    return
                }
                try Task.checkCancellation()
                let accent = image.dominantAccentColor()

                guard let self,
                      self.info.title == title,
                      self.info.artist == artist else { return }
                if let currentArtwork = self.info.artwork,
                   Self.pixelSize(of: currentArtwork) >= Self.pixelSize(of: image) {
                    return
                }
                self.info.artwork = image
                self.info.accentColor = accent
                self.artworkGeneration += 1
                self.isLoadingArtwork = false
            } catch is CancellationError {
                return
            } catch {
                NSLog("High-resolution artwork lookup failed: %@", error.localizedDescription)
            }
        }
    }

    private static func normalizedMetadata(_ value: String) -> String {
        value
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
    }

    private static func highResolutionArtworkURL(from url: URL) -> URL? {
        let path = url.path.replacingOccurrences(of: "100x100bb", with: "1200x1200bb")
        guard path != url.path else { return nil }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.path = path
        return components?.url
    }

    private static func pixelSize(of image: NSImage) -> Int {
        guard let cgImage = image.cgImage(
            forProposedRect: nil,
            context: nil,
            hints: nil
        ) else { return 0 }
        return max(cgImage.width, cgImage.height)
    }

    private func sendBridgeCommand(_ command: String) {
        guard let data = (command + "\n").data(using: .utf8) else { return }
        try? stdinPipe?.fileHandleForWriting.write(contentsOf: data)
    }

    func togglePlayPause() {
        lastPlayToggleAt = Date()
        sendBridgeCommand("toggle")
        info.isPlaying.toggle()
        info.lastUpdated = Date()
    }

    func nextTrack() {
        lastTransitionForward = true
        isLoadingArtwork = true
        sendBridgeCommand("next")
    }

    func previousTrack() {
        lastTransitionForward = false
        isLoadingArtwork = true
        sendBridgeCommand("prev")
    }

    func advanceRepeatMode() {
        setRepeatMode(repeatMode.next)
    }

    /// Sets the loop mode explicitly (off / loop all / loop one).
    /// Apple Music: AppleScript `song repeat` (exact, no Accessibility needed).
    /// Other players: MediaRemote set-repeat, verified against the player's reported
    /// state; if the player ignores MediaRemote, the player's own repeat button is pressed.
    func setRepeatMode(_ mode: PlaybackRepeatMode) {
        repeatMode = mode
        pendingRepeatMode = mode
        let bundleID = resolvedPlayerBundleID()

        if bundleID == "com.apple.Music" {
            let value: String = switch mode {
            case .off: "off"
            case .one: "one"
            case .all: "all"
            }
            let source = "tell application \"Music\" to set song repeat to \(value)"
            DispatchQueue.global(qos: .userInitiated).async {
                var error: NSDictionary?
                NSAppleScript(source: source)?.executeAndReturnError(&error)
                if let error { print("Repeat AppleScript error: \(error)") }
            }
            pendingRepeatMode = nil
            return
        }

        sendBridgeCommand("setrepeat \(mode.mediaRemoteValue)")

        guard !bundleID.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            guard let self, self.info.hasTrack, self.pendingRepeatMode == mode else { return }
            // Player never confirmed the MediaRemote command: press its own repeat control.
            self.pendingRepeatMode = nil
            DispatchQueue.global(qos: .userInitiated).async {
                _ = Self.pressPlayerButtonViaAX(
                    bundleIDSubstring: bundleID,
                    matching: ["повтор", "repeat", "loop"]
                )
            }
        }
    }

    func advanceShuffleMode() {
        isShuffleEnabled.toggle()
        sendBridgeCommand("shuffle")
    }

    func previewSeek(to seconds: TimeInterval) {
        let clamped = min(max(seconds, 0), info.duration)
        isScrubbing = true
        info.elapsedTime = clamped
        info.lastUpdated = Date()
    }

    func seek(to seconds: TimeInterval) {
        let clamped = min(max(seconds, 0), info.duration)
        isScrubbing = false
        lastSeekAt = Date()
        sendBridgeCommand("seek \(clamped)")
        info.elapsedTime = clamped
        info.lastUpdated = Date()
    }

    func openSourceApp() {
        let running = NSWorkspace.shared.runningApplications
        if let bundleID = info.bundleIdentifier, !bundleID.isEmpty,
           let app = running.first(where: { $0.bundleIdentifier == bundleID }) {
            app.activate(options: [.activateAllWindows])
            return
        }

        // Auto-detect active music player (Yandex Music, Spotify, Apple Music, etc.)
        let preferredMatch: NSRunningApplication? =
            running.first(where: { ($0.bundleIdentifier ?? "").lowercased().contains("yandex") && ($0.bundleIdentifier ?? "").lowercased().contains("music") }) ??
            running.first(where: { ($0.localizedName ?? "").lowercased().contains("yandex") && ($0.localizedName ?? "").lowercased().contains("music") }) ??
            running.first(where: { $0.bundleIdentifier == "com.spotify.client" }) ??
            running.first(where: { $0.bundleIdentifier == "com.apple.Music" })

        if let app = preferredMatch {
            app.activate(options: [.activateAllWindows])
            return
        }

        if let bundleID = info.bundleIdentifier,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}
