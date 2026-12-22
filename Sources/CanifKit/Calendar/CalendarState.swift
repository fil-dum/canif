import Foundation
import Observation

/// Ce que l'île sait du calendrier, et les réglages des vues.
@MainActor
@Observable
public final class CalendarState {
    /// Avancée par le module seulement quand l'affichage doit changer.
    public var now: Date
    public var events: [DayEvent] = []
    /// Les événements du mois en cours, quand la vue du mois est choisie.
    public var monthEvents: [DayEvent] = []
    /// Le jour choisi dans le mois; nil pour aujourd'hui.
    public private(set) var selectedDay: Date?
    /// Les couleurs des calendriers occupés, par numéro de jour du mois en cours.
    public var busyDays: [Int: [ArtworkPalette.RGB]] = [:]
    public var weather: Weather?

    // Réglages.
    public var lead: Double = 15 * 60
    public var showsMonth = false
    public var hidesRunning = false
    public var showsWeather = false

    @ObservationIgnored public var calendar = Calendar.current
    @ObservationIgnored public let music: MusicState?

    public init(now: Date = Date(), music: MusicState? = nil) {
        self.now = now
        self.music = music
    }

    public var agenda: EventAgenda { EventAgenda(events: events, lead: lead) }

    /// Les événements d'aujourd'hui qui ne sont pas finis.
    public var today: [DayEvent] {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        return events.filter { $0.start < tomorrow && $0.end > now }
    }

    /// Les jours suivants qui ont un événement, dans l'ordre.
    public var upcoming: [(day: Date, events: [DayEvent])] {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let groups = Dictionary(grouping: events.filter { $0.start >= tomorrow }) { calendar.startOfDay(for: $0.start) }
        return groups.keys.sorted().map { ($0, groups[$0]!.sorted { $0.start < $1.start }) }
    }

    /// Vrai si un événement d'aujourd'hui est déjà passé.
    var hadEventsToday: Bool { events.contains { $0.end <= now && calendar.isDate($0.start, inSameDayAs: now) } }

    /// Choisit un jour du mois en cours. Aujourd'hui annule le choix.
    func select(_ day: Int) {
        guard let month = calendar.dateInterval(of: .month, for: now),
              let date = calendar.date(byAdding: .day, value: day - 1, to: month.start) else { return }
        selectedDay = calendar.isDate(date, inSameDayAs: now) ? nil : date
    }

    func clearSelection() { selectedDay = nil }

    /// Les événements à montrer sous un jour: ce qui reste aujourd'hui, tout pour un autre jour.
    func events(on day: Date?) -> [DayEvent] {
        guard let day, let next = calendar.date(byAdding: .day, value: 1, to: day) else { return today }
        return monthEvents.filter { $0.start < next && ($0.end > day || $0.start >= day) }
    }

    /// Les premières cartes qui tiennent dans une hauteur, à 4 points l'une de l'autre (relevé). S'il en
    /// reste, la place de la ligne « et 2 autres » est gardée.
    static func cards(_ events: [DayEvent], in height: Double) -> [DayEvent] {
        func fitting(_ height: Double) -> [DayEvent] {
            var used = -4.0
            return Array(events.prefix { used += $0.cardHeight + 4; return used <= height })
        }
        let all = fitting(height)
        return all.count == events.count ? all : fitting(height - 17)
    }

    /// Ce qui tient dans la colonne de droite: un en-tête prend 20 points, puis ses cartes.
    func fitting(_ height: Double = 142) -> [(day: Date, events: [DayEvent])] {
        var left = height, result: [(day: Date, events: [DayEvent])] = []
        for group in upcoming {
            var used = 20.0
            let events = Array(group.events.prefix { used += $0.cardHeight + 4; return used <= left })
            guard !events.isEmpty else { break }
            result.append((group.day, events))
            left -= 20 + events.reduce(0) { $0 + $1.cardHeight + 4 }
        }
        return result
    }
}
