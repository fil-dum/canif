import CoreLocation
import Foundation
import SwiftUI

/// Un événement du calendrier, tel que l'île le montre.
public struct DayEvent: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var color: ArtworkPalette.RGB
    /// Le lieu: des coordonnées si Calendrier les connaît, sinon une adresse.
    public var latitude: Double?
    public var longitude: Double?
    public var place: String?
    /// L'adresse qui ouvre l'événement dans Calendrier.
    public var link: URL?

    public init(
        id: String, title: String, start: Date, end: Date, isAllDay: Bool = false,
        color: ArtworkPalette.RGB = .calendarRed, latitude: Double? = nil, longitude: Double? = nil, place: String? = nil,
        link: URL? = nil
    ) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.color = color
        self.latitude = latitude
        self.longitude = longitude
        self.place = place
        self.link = link
    }
}

extension ArtworkPalette.RGB {
    /// Le rouge du calendrier de l'île (#E14F62).
    public static let calendarRed = ArtworkPalette.RGB(r: 0.882, g: 0.31, b: 0.384)
}

extension DayEvent {
    /// La première ligne du lieu, comme Calendrier la montre.
    var placeName: String? {
        let line = place?.split(whereSeparator: \.isNewline).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        return line.isEmpty ? nil : line
    }

    /// La hauteur de sa carte: une pastille pour la journée entière, une ligne de plus avec un lieu (relevé).
    var cardHeight: Double { isAllDay ? 16 : placeName == nil ? 28 : 40 }
}

/// Ce que l'île montre d'un événement: le temps qui reste avant, puis l'avancement pendant.
public enum EventPhase: Equatable {
    case countdown(seconds: Int)
    case running(progress: Double)

    /// « 6 m », puis « 45 s » pendant la dernière minute.
    public static func text(_ seconds: Int) -> String {
        let short = seconds <= 60
        let value = short ? max(0, seconds) : Int((Double(seconds) / 60).rounded(.up))
        return short ? tr("\(value)\u{a0}s", "\(value)s") : tr("\(value)\u{a0}m", "\(value)m")
    }
}

/// Choisit l'événement à montrer et le moment où l'affichage change. Sans horloge ni système:
/// tout se teste avec des dates.
public struct EventAgenda: Equatable {
    public var events: [DayEvent]
    /// Combien de temps avant un événement l'île l'annonce, en secondes.
    public var lead: Double

    public init(events: [DayEvent], lead: Double) {
        self.events = events
        self.lead = lead
    }

    private var timed: [DayEvent] { events.filter { !$0.isAllDay && $0.end > $0.start } }

    public func running(at now: Date) -> DayEvent? {
        timed.filter { $0.start <= now && now < $0.end }.max { $0.start < $1.start }
    }

    /// Le prochain événement annoncé passe avant celui qui court déjà.
    public func current(at now: Date) -> (event: DayEvent, phase: EventPhase)? {
        let next = timed.filter { $0.start > now && $0.start.timeIntervalSince(now) <= lead }.min { $0.start < $1.start }
        if let next { return (next, .countdown(seconds: Int(next.start.timeIntervalSince(now).rounded(.up)))) }
        guard let event = running(at: now) else { return nil }
        return (event, .running(progress: now.timeIntervalSince(event.start) / event.end.timeIntervalSince(event.start)))
    }

    /// Quand l'affichage doit être revu: au prochain changement de chiffre, d'anneau, d'événement
    /// ou de jour.
    public func nextChange(after now: Date, calendar: Calendar = .current) -> Date {
        var dates = [calendar.startOfDay(for: now).addingTimeInterval(86_400 + 3_600)]
        if let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) { dates = [midnight] }
        for event in timed {
            dates += [event.start.addingTimeInterval(-lead), event.start, event.end].filter { $0 > now }
        }
        switch current(at: now) {
        case (let event, .countdown)?:
            let left = event.start.timeIntervalSince(now)
            // À la seconde pendant la dernière minute, sinon au prochain passage de minute.
            let step = left <= 60 ? 1.0 : 60.0
            let part = left.truncatingRemainder(dividingBy: step)
            dates.append(now.addingTimeInterval(part < 0.02 ? step : part))
        case (let event, .running)?:
            dates.append(now.addingTimeInterval(min(60, max(1, event.end.timeIntervalSince(event.start) / 120))))
        case nil: break
        }
        return dates.min()!
    }
}

/// Les textes et les jours du calendrier, dans la langue de l'interface.
public enum CalendarText {
    static var locale: Locale {
        let current = Locale.current
        let wanted = UILanguage.isFrench ? "fr" : "en"
        return current.language.languageCode?.identifier == wanted ? current : Locale(identifier: UILanguage.isFrench ? "fr_CA" : "en_CA")
    }

    private static func format(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateFormat = pattern
        return formatter.string(from: date).uppercased(with: locale)
    }

    /// « LUN. » sur le notch, « LUNDI » sur la pilule.
    static func weekday(_ date: Date, short: Bool) -> String { format(date, short ? "EEE" : "EEEE") }
    static func month(_ date: Date) -> String { format(date, "MMM") }

    /// L'en-tête d'un jour à venir.
    static func header(_ day: Date, now: Date, short: Bool, calendar: Calendar) -> String {
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(day, inSameDayAs: tomorrow) {
            return short ? tr("DEM.", "TMRW") : tr("DEMAIN", "TOMORROW")
        }
        return short ? format(day, tr("EEE d", "EEE, d")) : format(day, tr("EEEE d MMM", "EEEE, d MMM"))
    }

    /// Le titre et le détail d'un jour vide.
    static func empty(isToday: Bool, hadEvents: Bool) -> (title: String, detail: String) {
        let title = !isToday ? tr("Rien ce jour-là", "Nothing that day")
            : hadEvents ? tr("Plus rien aujourd'hui", "Nothing left today") : tr("Rien aujourd'hui", "Nothing today")
        return (title, tr("Journée libre", "The day is free"))
    }

    /// « 13 h 30 – 14 h » en français; l'heure du système en anglais.
    static func hours(_ event: DayEvent, calendar: Calendar) -> String {
        guard !event.isAllDay else { return tr("Toute la journée", "All day") }
        return time(event.start, calendar) + " – " + time(event.end, calendar)
    }

    private static func time(_ date: Date, _ calendar: Calendar) -> String {
        guard UILanguage.isFrench else {
            var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
            style.timeZone = calendar.timeZone
            return date.formatted(style)
        }
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minute = parts.minute ?? 0
        return "\(parts.hour ?? 0)\u{a0}h" + (minute == 0 ? "" : String(format: "\u{a0}%02d", minute))
    }

    /// Les semaines du mois: chaque case est le numéro du jour, ou nil hors du mois.
    static func weeks(of date: Date, calendar: Calendar) -> [[Int?]] {
        guard let month = calendar.dateInterval(of: .month, for: date), let days = calendar.range(of: .day, in: .month, for: date) else { return [] }
        let first = (calendar.component(.weekday, from: month.start) - calendar.firstWeekday + 7) % 7
        var cells: [Int?] = Array(repeating: nil, count: first) + days.map { $0 }
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }
}
