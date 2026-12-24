import AppKit
import SwiftUI

enum IslandDisplayState: Equatable {
    case idle
    case compact
    case hud(HUDPayload)
    case expanded(ExpandedTab)
    case lockScreen
}

enum ExpandedTab: String, CaseIterable, Equatable {
    case dashboard
    case player
    case calendar
    case shelf
}

enum HUDKind: Equatable {
    case volume
    case brightness
    case battery
    case bluetooth
    case focus
}

struct HUDPayload: Equatable {
    let kind: HUDKind
    let title: String
    let subtitle: String?
    let value: Double? // 0.0...1.0 for progress bars
    let isMuted: Bool
    let iconName: String
    let accentColor: Color

    init(
        kind: HUDKind,
        title: String,
        subtitle: String? = nil,
        value: Double? = nil,
        isMuted: Bool = false,
        iconName: String,
        accentColor: Color = .white
    ) {
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.value = value
        self.isMuted = isMuted
        self.iconName = iconName
        self.accentColor = accentColor
    }
}

struct NowPlayingInfo: Equatable {
    var title: String = ""
    var artist: String = ""
    var album: String = ""
    var duration: TimeInterval = 0
    var elapsedTime: TimeInterval = 0
    var isPlaying: Bool = false
    var isExplicit: Bool = false
    var playbackRate: Double = 1.0
    var artwork: NSImage? = nil
    var accentColor: Color = Color(red: 0.58, green: 0.68, blue: 0.76)
    var bundleIdentifier: String? = nil
    var lastUpdated: Date = Date()

    var hasTrack: Bool {
        !title.isEmpty
    }

    var currentElapsed: TimeInterval {
        let delta = isPlaying ? max(0, Date().timeIntervalSince(lastUpdated)) * playbackRate : 0
        let elapsed = max(elapsedTime + delta, 0)
        return duration > 0 ? min(elapsed, duration) : elapsed
    }

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(currentElapsed / duration, 0), 1)
    }

    static func == (lhs: NowPlayingInfo, rhs: NowPlayingInfo) -> Bool {
        lhs.title == rhs.title &&
        lhs.artist == rhs.artist &&
        lhs.album == rhs.album &&
        lhs.duration == rhs.duration &&
        lhs.elapsedTime == rhs.elapsedTime &&
        lhs.isPlaying == rhs.isPlaying &&
        lhs.isExplicit == rhs.isExplicit &&
        lhs.playbackRate == rhs.playbackRate &&
        lhs.bundleIdentifier == rhs.bundleIdentifier &&
        lhs.artwork === rhs.artwork
    }
}

extension NSImage {
    /// Extracts a vibrant, readable accent color from the artwork for dark notch backgrounds.
    func dominantAccentColor() -> Color {
        guard let tiff = tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else {
            return Color(red: 0.58, green: 0.68, blue: 0.76)
        }
        let w = bitmap.pixelsWide
        let h = bitmap.pixelsHigh
        guard w > 0, h > 0 else {
            return Color(red: 0.58, green: 0.68, blue: 0.76)
        }

        let stepX = max(1, w / 10)
        let stepY = max(1, h / 10)
        var rSum: CGFloat = 0, gSum: CGFloat = 0, bSum: CGFloat = 0, weightSum: CGFloat = 0

        for x in stride(from: 0, to: w, by: stepX) {
            for y in stride(from: 0, to: h, by: stepY) {
                guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                var hVal: CGFloat = 0, sVal: CGFloat = 0, bVal: CGFloat = 0, aVal: CGFloat = 0
                c.getHue(&hVal, saturation: &sVal, brightness: &bVal, alpha: &aVal)
                // Prefer saturated, non-black pixels
                let weight = (0.2 + sVal * 2.0) * (0.2 + bVal)
                rSum += c.redComponent * weight
                gSum += c.greenComponent * weight
                bSum += c.blueComponent * weight
                weightSum += weight
            }
        }

        guard weightSum > 0 else {
            return Color(red: 0.58, green: 0.68, blue: 0.76)
        }
        let avg = NSColor(
            srgbRed: rSum / weightSum,
            green: gSum / weightSum,
            blue: bSum / weightSum,
            alpha: 1.0
        )
        var hue: CGFloat = 0, sat: CGFloat = 0, bri: CGFloat = 0, alp: CGFloat = 0
        avg.getHue(&hue, saturation: &sat, brightness: &bri, alpha: &alp)
        // Ensure the color pops nicely on pure black
        let boosted = NSColor(
            hue: hue,
            saturation: min(max(sat, 0.45), 0.92),
            brightness: max(bri, 0.82),
            alpha: 1.0
        )
        return Color(nsColor: boosted)
    }
}

struct CalendarEventItem: Identifiable, Equatable {
    let id: String
    let title: String
    let startDate: Date
    let endDate: Date
    let isAllDay: Bool
    let calendarColor: Color
    let meetingURL: URL?

    var isHappeningNow: Bool {
        let now = Date()
        return now >= startDate && now <= endDate
    }

    var timeRangeString: String {
        if isAllDay { return "All Day" }
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        return "\(formatter.string(from: startDate)) – \(formatter.string(from: endDate))"
    }

    var countdownString: String? {
        let now = Date()
        if isHappeningNow {
            let mins = max(1, Int(endDate.timeIntervalSince(now) / 60))
            return "\(mins)m left"
        }
        let diff = startDate.timeIntervalSince(now)
        guard diff > 0 else { return nil }
        let mins = Int(diff / 60)
        if mins < 60 {
            return "in \(max(1, mins))m"
        }
        let hours = mins / 60
        let remMins = mins % 60
        return remMins == 0 ? "in \(hours)h" : "in \(hours)h \(remMins)m"
    }
}

struct WeatherInfo: Equatable {
    let temperatureCelsius: Double
    let conditionSymbol: String
    let conditionText: String
    let isPrecipitating: Bool

    var formattedTemp: String {
        "\(Int(round(temperatureCelsius)))°"
    }
}

struct AudioOutputDevice: Identifiable, Equatable {
    let id: UInt32
    let name: String
    let isDefault: Bool
    let iconName: String
}
