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

    var hasLyrics: Bool {
        !syncedLines.isEmpty || !plainLines.isEmpty
    }

    private var lastTrackKey: String = ""
    private var requestedDuration: TimeInterval = 0
    private var fetchTask: Task<Void, Never>?
    private var cache: [String: (synced: [LyricLine], plain: [String])] = [:]
    private var cacheOrder: [String] = []
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func toggle(title: String, artist: String, duration: TimeInterval) {
        isEnabled.toggle()
        if isEnabled {
            sync(title: title, artist: artist, duration: duration)
        } else {
            fetchTask?.cancel()
            fetchTask = nil
            isLoading = false
        }
    }

    func sync(title: String, artist: String, duration: TimeInterval) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else {
            clear()
            return
        }

        let key = "\(cleanTitle)—\(cleanArtist)"
        let sameTrack = key == lastTrackKey
        if sameTrack && (hasLyrics || (isLoading && !(requestedDuration <= 0 && duration > 0))) { return }

        lastTrackKey = key
        requestedDuration = duration
        fetchTask?.cancel()
        fetchTask = nil
        let cached = cache[key]
        syncedLines = cached?.synced ?? []
        plainLines = cached?.plain ?? []
        statusMessage = nil
        isLoading = isEnabled && cached == nil
        guard isLoading else { return }

        fetchTask = Task { @MainActor [weak self, session] in
            do {
                let result = try await Self.fetchLyrics(title: cleanTitle, artist: cleanArtist, duration: duration, session: session)
                guard let self, !Task.isCancelled else { return }
                self.isLoading = false
                self.fetchTask = nil
                self.syncedLines = result?.syncedLyrics.map(Self.parseLRC) ?? []
                self.plainLines = result?.plainLyrics?
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty } ?? []
                if self.hasLyrics {
                    if self.cacheOrder.count >= 32 {
                        self.cache.removeValue(forKey: self.cacheOrder.removeFirst())
                    }
                    self.cache[key] = (self.syncedLines, self.plainLines)
                    self.cacheOrder.append(key)
                } else {
                    self.statusMessage = "No lyrics found"
                }
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.isLoading = false
                self.fetchTask = nil
                self.statusMessage = "Could not load lyrics"
            }
        }
    }

    func clear() {
        fetchTask?.cancel()
        fetchTask = nil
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

    func sideLines(at elapsed: TimeInterval, duration: TimeInterval = 0) -> (prev: String?, current: String, next1: String?, next2: String?, progress: Double, index: Int)? {
        let allTexts: [String]
        let idx: Int
        let progress: Double

        if !syncedLines.isEmpty {
            allTexts = syncedLines.map(\.text)
            guard let found = syncedLines.lastIndex(where: { $0.time <= elapsed + 0.15 }) else {
                return (nil, "♪", allTexts.first, allTexts.dropFirst().first, 0, -1)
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
        return (prev, current, next1, next2, progress, idx)
    }

    private static func fetchLyrics(title: String, artist: String, duration: TimeInterval, session: URLSession) async throws -> LRCLibResponse? {
        var exactFallback: LRCLibResponse?
        var exactError: (any Error)?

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
            if let url = comps.url {
                do {
                    if let data = try await requestLyrics(at: url, session: session) {
                        let decoded = try JSONDecoder().decode(LRCLibResponse.self, from: data)
                        if let synced = decoded.syncedLyrics, !parseLRC(synced).isEmpty {
                            return decoded
                        }
                        if let plain = decoded.plainLyrics, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            exactFallback = decoded
                        }
                    }
                } catch {
                    try Task.checkCancellation()
                    exactError = error
                }
            }
        }

        // 2. Fallback search (prefers synced LRC even if exact match only had plain lyrics)
        if var comps = URLComponents(string: "https://lrclib.net/api/search") {
            let query = artist.isEmpty ? title : "\(artist) \(title)"
            comps.queryItems = [URLQueryItem(name: "q", value: query)]
            if let url = comps.url {
                do {
                    if let data = try await requestLyrics(at: url, session: session) {
                        let list = try JSONDecoder().decode([LRCLibResponse].self, from: data)
                        if let synced = list.first(where: { $0.syncedLyrics.map { !parseLRC($0).isEmpty } ?? false }) {
                            return synced
                        }
                        if let result = exactFallback ?? list.first(where: {
                            !($0.plainLyrics ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        }) {
                            return result
                        }
                    }
                } catch {
                    try Task.checkCancellation()
                    if let exactFallback { return exactFallback }
                    throw error
                }
            }
        }

        if exactFallback == nil, let exactError { throw exactError }
        return exactFallback
    }

    private static func requestLyrics(at url: URL, session: URLSession) async throws -> Data? {
        let (data, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 8))
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return data
        case 404: return nil
        default: throw URLError(.badServerResponse)
        }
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
