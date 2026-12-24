import AppKit
import ApplicationServices
import Foundation
import Observation
import SwiftUI

@Observable
final class NowPlayingService {
    var onTrackChanged: ((String, String, TimeInterval) -> Void)?
    var info = NowPlayingInfo()
    var lastTransitionForward: Bool = true
    var isLoadingArtwork: Bool = false
    var artworkGeneration: Int = 0
    var trackChangeCount: Int = 0
    private var lastNonEmptyTitle: String = ""
    private var lastNotifiedTrackKey: String = ""
    var favoriteTracks: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "favoriteTracks") ?? [])

    private var currentTrackKey: String {
        "\(info.title)—\(info.artist)"
    }

    var isCurrentTrackFavorite: Bool {
        info.hasTrack && favoriteTracks.contains(currentTrackKey)
    }

    func toggleFavoriteCurrentTrack() {
        guard info.hasTrack else { return }
        let key = currentTrackKey
        let nowLiked: Bool
        if favoriteTracks.contains(key) {
            favoriteTracks.remove(key)
            nowLiked = false
        } else {
            favoriteTracks.insert(key)
            nowLiked = true
        }
        UserDefaults.standard.set(Array(favoriteTracks), forKey: "favoriteTracks")
        sendLikeToActivePlayer(liked: nowLiked, bundleID: info.bundleIdentifier)
    }

    private func sendLikeToActivePlayer(liked: Bool, bundleID: String?) {
        let running = NSWorkspace.shared.runningApplications
        let resolvedBundleID: String = {
            if let bundleID, !bundleID.isEmpty { return bundleID }
            if running.contains(where: { ($0.bundleIdentifier ?? "").lowercased().contains("yandex") && ($0.bundleIdentifier ?? "").lowercased().contains("music") }) {
                return "yandex.music"
            }
            if running.contains(where: { $0.bundleIdentifier == "com.spotify.client" }) {
                return "com.spotify.client"
            }
            if running.contains(where: { $0.bundleIdentifier == "com.apple.Music" }) {
                return "com.apple.Music"
            }
            return ""
        }()

        let bid = resolvedBundleID
        DispatchQueue.global(qos: .userInitiated).async {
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
                }
            } else if bid.lowercased().contains("yandex") {
                if !Self.pressLikeButtonViaAX(bundleIDSubstring: "yandex") {
                    Self.clickYandexLikeButton()
                }
            } else if bid == "com.spotify.client" {
                if !Self.pressLikeButtonViaAX(bundleIDSubstring: "com.spotify.client") {
                    // Fallback: native CGEvent Option+Shift+B (keyCode 11)
                    Self.sendKeyToApp(bundleIDSubstring: "com.spotify.client", keyCode: 11, flags: [.maskAlternate, .maskShift])
                }
            }
        }
    }

    /// Searches the target app's Accessibility tree for the player-bar Like / Favorite button (bottom-most match) and presses it.
    private static func pressLikeButtonViaAX(bundleIDSubstring: String) -> Bool {
        guard let button = findPlayerLikeButton(bundleIDSubstring: bundleIDSubstring) else {
            return false
        }
        return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
    }

    private static func clickYandexLikeButton() {
        let previousApp = NSWorkspace.shared.frontmostApplication
        guard let target = NSWorkspace.shared.runningApplications.first(where: {
            ($0.bundleIdentifier ?? "").lowercased().contains("yandex")
                && ($0.bundleIdentifier ?? "").lowercased().contains("music")
        }) else { return }

        let appElement = AXUIElementCreateApplication(target.processIdentifier)
        AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement],
              let window = windows.first else {
            return
        }

        var positionRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let positionValue = positionRef,
              let sizeValue = sizeRef,
              CFGetTypeID(positionValue) == AXValueGetTypeID(),
              CFGetTypeID(sizeValue) == AXValueGetTypeID() else {
            return
        }

        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &origin),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size),
              size.width > 500,
              size.height > 300 else {
            return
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
    }

    private static func findPlayerLikeButton(bundleIDSubstring: String) -> AXUIElement? {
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

        let keywords = [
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

    private static func sendKeyToApp(bundleIDSubstring: String, keyCode: CGKeyCode, flags: CGEventFlags) {
        let prevApp = NSWorkspace.shared.frontmostApplication
        guard let target = NSWorkspace.shared.runningApplications.first(where: {
            ($0.bundleIdentifier ?? "").lowercased().contains(bundleIDSubstring.lowercased())
        }) else { return }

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
        typealias MRSendCmd = @convention(c) (UInt32, AnyObject?) -> Bool
        typealias MRSetElapsed = @convention(c) (Double) -> Void

        let mrRegister = unsafeBitCast(dlsym(handle, "MRMediaRemoteRegisterForNowPlayingNotifications")!, to: MRRegister.self)
        let mrGetInfo = unsafeBitCast(dlsym(handle, "MRMediaRemoteGetNowPlayingInfo")!, to: MRGetInfo.self)
        let mrSendCmd = unsafeBitCast(dlsym(handle, "MRMediaRemoteSendCommand")!, to: MRSendCmd.self)
        let mrSetElapsed = unsafeBitCast(dlsym(handle, "MRMediaRemoteSetElapsedTime")!, to: MRSetElapsed.self)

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
                    if let ts = dict["kMRMediaRemoteNowPlayingInfoTimestamp"] as? Date {
                        payload["timestamp"] = ts.timeIntervalSince1970
                    }
                    if let artData = dict["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data, !artData.isEmpty {
                        pendingArtworkTitle = ""
                        artworkRetries = 0
                        let key = "\\(title)-\\(artData.count)"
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
                if let data = try? JSONSerialization.data(withJSONObject: payload),
                   let line = String(data: data, encoding: .utf8) {
                    print(line)
                    fflush(stdout)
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
        let durationBecameKnown = info.duration <= 0 && duration > 0
        if trackChanged {
            lastNotifiedTrackKey = trackKey
            syncLikedStateFromPlayer(title: title, artist: artist)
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
                    self.info.artwork = img
                    self.info.accentColor = accent
                    self.artworkGeneration += 1
                    self.isLoadingArtwork = false
                }
            }
        }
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
