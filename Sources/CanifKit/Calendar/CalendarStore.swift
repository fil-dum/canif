import AppKit
import EventKit

/// Lit les événements de Calendrier. Lecture seule.
@MainActor
public final class CalendarStore {
    public struct Source: Identifiable, Equatable {
        public let id: String, title: String, color: ArtworkPalette.RGB
    }

    private let store = EKEventStore()

    public init() {}

    public var isAllowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    public var sources: [Source] {
        guard isAllowed else { return [] }
        return store.calendars(for: .event)
            .map { Source(id: $0.calendarIdentifier, title: $0.title, color: Self.color($0)) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// Les événements d'aujourd'hui et des 30 jours suivants.
    public func events(from now: Date, hiding hidden: Set<String>, calendar: Calendar = .current) -> [DayEvent] {
        let start = calendar.startOfDay(for: now)
        return events(start, calendar.date(byAdding: .day, value: 30, to: start) ?? now, hidden)
    }

    /// Les événements du mois en cours, jours passés compris: la vue du mois les montre au clic.
    public func monthEvents(of now: Date, hiding hidden: Set<String>, calendar: Calendar = .current) -> [DayEvent] {
        guard let month = calendar.dateInterval(of: .month, for: now) else { return [] }
        return events(month.start, month.end, hidden)
    }

    private func events(_ start: Date, _ end: Date, _ hidden: Set<String>) -> [DayEvent] {
        read(start, end, hidden).map { event in
            let place = event.structuredLocation?.geoLocation?.coordinate
            return DayEvent(
                // Un événement répété garde le même identifiant: la date les distingue.
                id: "\(event.eventIdentifier ?? "")-\(event.startDate.timeIntervalSince1970)",
                title: event.title ?? "", start: event.startDate, end: event.endDate, isAllDay: event.isAllDay,
                color: Self.color(event.calendar), latitude: place?.latitude, longitude: place?.longitude, place: event.location,
                link: Self.link(event))
        }
    }

    /// Les couleurs de chaque jour occupé du mois.
    public func busyDays(of now: Date, hiding hidden: Set<String>, calendar: Calendar = .current) -> [Int: [ArtworkPalette.RGB]] {
        guard let month = calendar.dateInterval(of: .month, for: now) else { return [:] }
        var days: [Int: [ArtworkPalette.RGB]] = [:]
        for event in read(month.start, month.end, hidden) {
            let color = Self.color(event.calendar)
            var day = calendar.startOfDay(for: max(event.startDate, month.start))
            repeat {
                let number = calendar.component(.day, from: day)
                if days[number]?.contains(color) != true { days[number, default: []].append(color) }
                day = calendar.date(byAdding: .day, value: 1, to: day) ?? month.end
            } while day < min(event.endDate, month.end)
        }
        return days
    }

    /// Une occurrence d'un événement répété se désigne par sa date, en temps universel.
    private static func link(_ event: EKEvent) -> URL? {
        guard let id = event.calendarItemIdentifier.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        var date = ""
        if event.hasRecurrenceRules, let start = event.startDate {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = event.isAllDay ? .current : TimeZone(identifier: "UTC")
            formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            date = formatter.string(from: start) + "/"
        }
        return URL(string: "ical://ekevent/\(date)\(id)?method=show&options=more")
    }

    private func read(_ start: Date, _ end: Date, _ hidden: Set<String>) -> [EKEvent] {
        guard isAllowed else { return [] }
        let calendars = store.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: calendars))
            .filter { event in
                event.status != .canceled && event.attendees?.first(where: \.isCurrentUser)?.participantStatus != .declined
            }
            .sorted { $0.startDate < $1.startDate }
    }

    private static func color(_ calendar: EKCalendar?) -> ArtworkPalette.RGB {
        guard let color = calendar?.color.usingColorSpace(.sRGB) else { return .calendarRed }
        return ArtworkPalette.RGB(r: color.redComponent, g: color.greenComponent, b: color.blueComponent)
    }
}
