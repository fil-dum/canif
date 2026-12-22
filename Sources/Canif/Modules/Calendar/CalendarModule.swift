import AppKit
import CanifKit
import EventKit
import IslandKit
import Observation
import SwiftUI

/// Le calendrier dans l'île: panneau de la journée, annonce des événements, météo, départ.
@MainActor
@Observable
final class CalendarModule: CanifModule {
    let id = "calendar"
    var name: String { tr("Calendrier", "Calendar") }
    let symbol = "calendar"
    var permissions: [PermissionKind] { showsWeather || warnsToLeave ? [.calendar, .location] : [.calendar] }

    @ObservationIgnored let state: CalendarState
    private(set) var sources: [CalendarStore.Source] = []

    var leadMinutes = Stored.value("calendar.lead", 15.0) { didSet { save("lead", leadMinutes) } }
    var warnsToLeave = Stored.value("calendar.leave", false) { didSet { save("leave", warnsToLeave) } }
    var hidesRunning = Stored.value("calendar.hidesRunning", false) { didSet { save("hidesRunning", hidesRunning) } }
    var showsMonth = Stored.value("calendar.month", false) { didSet { save("month", showsMonth) } }
    var showsWeather = Stored.value("calendar.weather", false) { didSet { save("weather", showsWeather) } }
    var hidden = Set(Stored.value("calendar.hidden", [String]())) { didSet { save("hidden", Array(hidden)) } }

    @ObservationIgnored private let store = CalendarStore()
    @ObservationIgnored private let location = MacLocation()
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    @ObservationIgnored private var tick: DispatchWorkItem?
    @ObservationIgnored private var weatherDate = Date.distantPast
    @ObservationIgnored private var travel: Task<Void, Never>?
    /// Le trajet de chaque événement: secondes de route et heure du calcul.
    @ObservationIgnored private var trips: [String: (seconds: Double?, date: Date)] = [:]
    @ObservationIgnored private var warned: Set<String> = []

    init(music: MusicState) { state = CalendarState(music: music) }

    private func save(_ key: String, _ value: Any) {
        UserDefaults.standard.set(value, forKey: "calendar." + key)
        if isRunning { reload() }
    }

    func start() {
        isRunning = true
        observe(.default, .EKEventStoreChanged)
        observe(.default, .NSCalendarDayChanged)
        observe(.default, .NSSystemClockDidChange)
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification)
        reload()
        followMusic()
    }

    func stop() {
        isRunning = false
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        tick?.cancel()
        travel?.cancel()
        travel = nil
        AppState.shared.island.remove("event")
        AppState.shared.island.dismissNotice("leave")
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }))
    }

    /// Relit le calendrier et les réglages.
    func reload() {
        state.lead = leadMinutes * 60
        state.hidesRunning = hidesRunning
        state.showsMonth = showsMonth
        state.showsWeather = showsWeather
        sources = store.sources
        let now = Date()
        state.events = store.events(from: now, hiding: hidden)
        state.monthEvents = showsMonth ? store.monthEvents(of: now, hiding: hidden) : []
        state.busyDays = showsMonth ? store.busyDays(of: now, hiding: hidden) : [:]
        refresh()
    }

    /// Met l'île à l'heure, et prévoit le prochain passage.
    private func refresh() {
        guard isRunning else { return }
        let now = Date()
        state.now = now
        show()
        updateWeather()
        updateTravel()
        tick?.cancel()
        let next = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.refresh() } }
        tick = next
        var date = state.agenda.nextChange(after: now)
        // La permission, la météo et le trajet se revoient au moins aux 15 minutes.
        date = min(date, now.addingTimeInterval(warnsToLeave ? 60 : 900))
        // Horloge murale: le passage a lieu même après une mise en veille.
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + max(0.02, date.timeIntervalSince(now) + 0.01), execute: next)
        if state.events.isEmpty, sources.isEmpty, store.isAllowed { sources = store.sources }
    }

    private func show() {
        if let activity = state.activity { AppState.shared.island.set(activity) } else { AppState.shared.island.remove("event") }
    }

    /// La pochette remplace le pictogramme dès que la musique joue.
    private func followMusic() {
        withObservationTracking { _ = state.music?.track?.isPlaying } onChange: { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.isRunning else { return }
                    self.show()
                    self.followMusic()
                }
            }
        }
    }

    private func updateWeather() {
        guard showsWeather, Date().timeIntervalSince(weatherDate) > 1800 else { return }
        weatherDate = Date()
        Task {
            guard let here = await location.current(), let weather = try? await Weather.now(at: here) else {
                // Échec (pas de réseau): nouvel essai dans 5 minutes, sans effacer la dernière lecture.
                weatherDate = Date().addingTimeInterval(-1500)
                if let old = state.weather, old.isStale { state.weather = nil }
                return
            }
            state.weather = weather
        }
    }

    /// « Il faut partir »: pour les événements des trois prochaines heures qui ont un lieu.
    private func updateTravel() {
        guard warnsToLeave else { return }
        let now = Date()
        for event in state.events where !event.isAllDay && !warned.contains(event.id) {
            guard let trip = trips[event.id], let seconds = trip.seconds else { continue }
            let departure = event.start.addingTimeInterval(-seconds)
            if now >= departure, now < event.start {
                warned.insert(event.id)
                AppState.shared.island.notify(CalendarState.leaveActivity(
                    minutes: max(1, Int((seconds / 60).rounded())), color: event.color.color,
                    panel: state.panel), for: 10)
            }
        }
        guard travel == nil else { return }
        let due = state.events.filter { event in
            guard !event.isAllDay, event.start > now, event.start.timeIntervalSince(now) < 3 * 3600 else { return false }
            guard event.latitude != nil || Travel.isPlace(event.place) else { return false }
            return trips[event.id].map { now.timeIntervalSince($0.date) > 600 } ?? true
        }
        guard !due.isEmpty else { return }
        travel = Task {
            if let here = await location.current() {
                for event in due { trips[event.id] = (await Travel.seconds(to: event, from: here), Date()) }
            }
            if !Task.isCancelled { travel = nil }
        }
    }

    func settingsPage() -> AnyView { AnyView(CalendarPage(module: self)) }
}

private struct CalendarPage: View {
    @Bindable var module: CalendarModule

    var body: some View {
        Section(tr("Alerte d'événement", "Event alert")) {
            StepRow(title: tr("Avant l'événement", "Before the event"), value: $module.leadMinutes, range: 5...30, unit: " min")
            Toggle(isOn: $module.warnsToLeave) {
                Text(tr("Prévenir quand il faut partir", "Tell me when to leave"))
                Text(tr("Avec un lieu; Apple Plans calcule la route.", "With a location; Apple Maps computes the route."))
            }
            Toggle(tr("Rien pendant un événement", "Nothing during an event"), isOn: $module.hidesRunning)
        }
        Section(tr("Panneau", "Panel")) {
            Toggle(tr("Grille du mois", "Month grid"), isOn: $module.showsMonth)
            Toggle(isOn: $module.showsWeather) {
                Text(tr("Météo les jours vides", "Weather on empty days"))
                Text(tr("Open-Meteo reçoit ta position approximative.", "Open-Meteo receives your approximate location."))
            }
        }
        if !module.sources.isEmpty {
            Section(tr("Calendriers", "Calendars")) {
                ForEach(module.sources) { source in
                    Toggle(isOn: Binding(
                        get: { !module.hidden.contains(source.id) },
                        set: { if $0 { module.hidden.remove(source.id) } else { module.hidden.insert(source.id) } })
                    ) {
                        HStack(spacing: 7) {
                            Circle().fill(source.color.color).frame(width: 9, height: 9)
                            Text(source.title)
                        }
                    }
                }
            }
        }
    }
}
