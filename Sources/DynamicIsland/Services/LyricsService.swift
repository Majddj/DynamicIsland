import Foundation
import Observation

struct LyricLine: Identifiable, Equatable {
    let id = UUID()
    let time: TimeInterval
    let text: String
}

private struct LRCLibResponse: Decodable {
    let syncedLyrics: String?
    let plainLyrics: String?
}

@Observable
final class LyricsService {
    var isEnabled: Bool = false
    var isLoading: Bool = false
    var syncedLines: [LyricLine] = []
    var plainLines: [String] = []
    var statusMessage: String?

    private var lastTrackKey: String = ""
    private var fetchTask: Task<Void, Never>?

    func toggle(title: String, artist: String, duration: TimeInterval) {
        isEnabled.toggle()
        if isEnabled {
            sync(title: title, artist: artist, duration: duration)
        }
    }

    func sync(title: String, artist: String, duration: TimeInterval) {
        guard isEnabled else { return }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else {
            clear()
            return
        }

        let key = "\(cleanTitle)—\(cleanArtist)"
        guard key != lastTrackKey else { return }
        lastTrackKey = key

        fetchTask?.cancel()
        syncedLines = []
        plainLines = []
        statusMessage = nil
        isLoading = true

        fetchTask = Task { [weak self] in
            guard let self else { return }
            let result = await Self.fetchLyrics(title: cleanTitle, artist: cleanArtist, duration: duration)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self.isLoading = false
                if let synced = result?.syncedLyrics, !synced.isEmpty {
                    self.syncedLines = Self.parseLRC(synced)
                    self.plainLines = []
                    self.statusMessage = self.syncedLines.isEmpty ? "No lyrics found" : nil
                } else if let plain = result?.plainLyrics, !plain.isEmpty {
                    self.syncedLines = []
                    self.plainLines = plain
                        .components(separatedBy: .newlines)
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                    self.statusMessage = self.plainLines.isEmpty ? "No lyrics found" : nil
                } else {
                    self.syncedLines = []
                    self.plainLines = []
                    self.statusMessage = "No lyrics found"
                }
            }
        }
    }

    func clear() {
        fetchTask?.cancel()
        lastTrackKey = ""
        syncedLines = []
        plainLines = []
        statusMessage = nil
        isLoading = false
    }

    func activeLines(at elapsed: TimeInterval, duration: TimeInterval = 0) -> (current: String, next: String?, progress: Double)? {
        if !syncedLines.isEmpty {
            var currentIdx: Int?
            for (idx, line) in syncedLines.enumerated() {
                if line.time <= elapsed + 0.15 {
                    currentIdx = idx
                } else {
                    break
                }
            }
            if let idx = currentIdx {
                let start = syncedLines[idx].time
                let rawEnd: TimeInterval
                if idx + 1 < syncedLines.count {
                    rawEnd = syncedLines[idx + 1].time
                } else if duration > start + 0.5 {
                    rawEnd = duration
                } else {
                    rawEnd = start + 4.0
                }
                let vocalEstimate = max(1.2, Double(syncedLines[idx].text.count) * 0.085)
                let span = max(min(rawEnd - start, vocalEstimate), 0.5)
                let progress = min(max((elapsed - start) / span, 0), 1)
                let nextText = (idx + 1 < syncedLines.count) ? syncedLines[idx + 1].text : nil
                return (syncedLines[idx].text, nextText, progress)
            } else if let first = syncedLines.first {
                return ("♪", first.text, 0)
            }
        } else if !plainLines.isEmpty {
            let idx: Int
            let progress: Double
            if duration > 0 {
                let exact = min(max(elapsed / duration, 0), 0.999) * Double(plainLines.count)
                idx = min(Int(exact), plainLines.count - 1)
                progress = exact - Double(idx)
            } else {
                idx = 0
                progress = 0
            }
            let nextText = (idx + 1 < plainLines.count) ? plainLines[idx + 1] : nil
            return (plainLines[idx], nextText, progress)
        }
        return nil
    }

    func sideLines(at elapsed: TimeInterval, duration: TimeInterval = 0) -> (prev: String?, current: String, next1: String?, next2: String?, progress: Double)? {
        let allTexts: [String]
        let idx: Int
        let progress: Double

        if !syncedLines.isEmpty {
            allTexts = syncedLines.map(\.text)
            var found = 0
            for (i, line) in syncedLines.enumerated() {
                if line.time <= elapsed + 0.15 {
                    found = i
                } else {
                    break
                }
            }
            idx = found
            let start = syncedLines[idx].time
            let rawEnd: TimeInterval
            if idx + 1 < syncedLines.count {
                rawEnd = syncedLines[idx + 1].time
            } else if duration > start + 0.5 {
                rawEnd = duration
            } else {
                rawEnd = start + 4.0
            }
            let vocalEstimate = max(1.2, Double(syncedLines[idx].text.count) * 0.085)
            let span = max(min(rawEnd - start, vocalEstimate), 0.5)
            progress = min(max((elapsed - start) / span, 0), 1)
        } else if !plainLines.isEmpty {
            allTexts = plainLines
            if duration > 0 {
                let exact = min(max(elapsed / duration, 0), 0.999) * Double(plainLines.count)
                idx = min(Int(exact), plainLines.count - 1)
                progress = exact - Double(idx)
            } else {
                idx = 0
                progress = 0
            }
        } else {
            return nil
        }

        let prev = idx > 0 ? allTexts[idx - 1] : nil
        let current = allTexts[idx]
        let next1 = (idx + 1 < allTexts.count) ? allTexts[idx + 1] : nil
        let next2 = (idx + 2 < allTexts.count) ? allTexts[idx + 2] : nil
        return (prev, current, next1, next2, progress)
    }

    private static func fetchLyrics(title: String, artist: String, duration: TimeInterval) async -> LRCLibResponse? {
        var exactFallback: LRCLibResponse?

        // 1. Exact match lookup
        if var comps = URLComponents(string: "https://lrclib.net/api/get") {
            var items = [
                URLQueryItem(name: "track_name", value: title),
                URLQueryItem(name: "artist_name", value: artist)
            ]
            if duration > 0 {
                items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded()))))
            }
            comps.queryItems = items
            if let url = comps.url,
               let (data, resp) = try? await URLSession.shared.data(from: url),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               let decoded = try? JSONDecoder().decode(LRCLibResponse.self, from: data) {
                if !(decoded.syncedLyrics ?? "").isEmpty {
                    return decoded
                }
                exactFallback = decoded
            }
        }

        // 2. Fallback search (prefers synced LRC even if exact match only had plain lyrics)
        if var comps = URLComponents(string: "https://lrclib.net/api/search") {
            let query = artist.isEmpty ? title : "\(artist) \(title)"
            comps.queryItems = [URLQueryItem(name: "q", value: query)]
            if let url = comps.url,
               let (data, resp) = try? await URLSession.shared.data(from: url),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               let list = try? JSONDecoder().decode([LRCLibResponse].self, from: data) {
                if let synced = list.first(where: { !($0.syncedLyrics ?? "").isEmpty }) {
                    return synced
                }
                return exactFallback ?? list.first
            }
        }

        return exactFallback
    }

    private static func parseLRC(_ lrc: String) -> [LyricLine] {
        var result: [LyricLine] = []
        let pattern = #"\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]\s*(.*)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        for rawLine in lrc.components(separatedBy: .newlines) {
            let nsLine = rawLine as NSString
            let range = NSRange(location: 0, length: nsLine.length)
            guard let match = regex.firstMatch(in: rawLine, range: range),
                  let minRange = Range(match.range(at: 1), in: rawLine),
                  let secRange = Range(match.range(at: 2), in: rawLine),
                  let textRange = Range(match.range(at: 4), in: rawLine) else { continue }

            let minutes = Double(rawLine[minRange]) ?? 0
            let seconds = Double(rawLine[secRange]) ?? 0
            var frac: Double = 0
            if let fracRange = Range(match.range(at: 3), in: rawLine) {
                let fracStr = String(rawLine[fracRange])
                let denom = pow(10.0, Double(fracStr.count))
                frac = (Double(fracStr) ?? 0) / denom
            }
            let text = String(rawLine[textRange]).trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            result.append(LyricLine(time: minutes * 60 + seconds + frac, text: text))
        }
        return result.sorted { $0.time < $1.time }
    }
}
