import EventKit
import Foundation
import Observation
import SwiftUI

@Observable
final class CalendarService {
    var events: [CalendarEventItem] = []
    var authorizationStatus: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)

    private let store = EKEventStore()
    private var refreshTimer: Timer?

    var nextEvent: CalendarEventItem? {
        let now = Date()
        return events.first { $0.endDate > now }
    }

    var isAuthorized: Bool {
        authorizationStatus == .fullAccess
    }

    init() {
        if isAuthorized {
            refreshEvents()
            startTimer()
        }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(storeChanged),
            name: .EKEventStoreChanged,
            object: store
        )
    }

    deinit {
        refreshTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    func requestAccess() async -> Bool {
        do {
            let granted = try await store.requestFullAccessToEvents()
            await MainActor.run {
                self.authorizationStatus = EKEventStore.authorizationStatus(for: .event)
                if granted {
                    self.refreshEvents()
                    self.startTimer()
                }
            }
            return granted
        } catch {
            return false
        }
    }

    private func startTimer() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.refreshEvents()
        }
    }

    @objc private func storeChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.refreshEvents()
        }
    }

    func refreshEvents() {
        guard isAuthorized, AppSettings.shared.enableCalendar else {
            events = []
            return
        }

        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        guard let end = cal.date(byAdding: .day, value: 1, to: start) else { return }

        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let ekEvents = store.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }

        events = ekEvents.map { ev in
            let color = ev.calendar.cgColor.map { Color(cgColor: $0) } ?? .blue
            return CalendarEventItem(
                id: ev.eventIdentifier ?? UUID().uuidString,
                title: ev.title ?? "Untitled Event",
                startDate: ev.startDate,
                endDate: ev.endDate,
                isAllDay: ev.isAllDay,
                calendarColor: color,
                meetingURL: extractMeetingURL(from: ev)
            )
        }
    }

    private func extractMeetingURL(from event: EKEvent) -> URL? {
        if let url = event.url, isMeetingLink(url) {
            return url
        }
        let text = [event.location, event.notes].compactMap { $0 }.joined(separator: " ")
        guard !text.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        for match in detector.matches(in: text, options: [], range: range) {
            if let url = match.url, isMeetingLink(url) {
                return url
            }
        }
        return nil
    }

    private func isMeetingLink(_ url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        return host.contains("zoom.us") ||
               host.contains("meet.google.com") ||
               host.contains("teams.microsoft.com") ||
               host.contains("facetime.apple.com") ||
               host.contains("webex.com")
    }
}
