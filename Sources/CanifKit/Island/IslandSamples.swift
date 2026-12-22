import AppKit
import IslandKit
import SwiftUI

/// Un état de l'île avec des données d'exemple: pour les aperçus (`--snapshot`) et pour le test
/// qui vérifie que l'espace au repos reste vierge.
@MainActor
public struct IslandSample {
    public let name: String
    public var activity: IslandActivity?
    public var badge: Int = 0
    public var panel: IslandPanel?
    public var hovering = false

    public init(name: String, activity: IslandActivity? = nil, badge: Int = 0, panel: IslandPanel? = nil, hovering: Bool = false) {
        self.name = name
        self.activity = activity
        self.badge = badge
        self.panel = panel
        self.hovering = hovering
    }

    /// Tous les états sans panneau.
    public static var closed: [IslandSample] {
        [
            IslandSample(name: "repos"),
            IslandSample(name: "verrouille", activity: LockScreenPresenter.activity(isOpen: false)),
            IslandSample(name: "deverrouille", activity: LockScreenPresenter.activity(isOpen: true)),
            IslandSample(name: "pipette", activity: ToolActivities.swatch("#E8553D")),
            IslandSample(name: "message", activity: ToolActivities.message("Défilement activé", symbol: "computermouse")),
            IslandSample(name: "tablette-signe", badge: 5),
            IslandSample(name: "volume", activity: LevelDisplay(value: 0.9, symbol: "speaker.wave.3.fill").activity(id: "volume")),
            IslandSample(name: "volume-airpods", activity: LevelDisplay(value: 0.6, symbol: "airpods.pro").activity(id: "volume")),
            IslandSample(name: "muet", activity: LevelDisplay(value: 0, symbol: "speaker.slash.fill").activity(id: "volume")),
            IslandSample(name: "luminosite", activity: LevelDisplay(value: 0.75, symbol: "sun.max.fill").activity(id: "brightness")),
            IslandSample(name: "musique", activity: music().activity),
            IslandSample(name: "musique-pause", activity: music(isPlaying: false).activity),
            IslandSample(name: "musique-sans-pochette", activity: music { $0.setArtwork(nil, id: nil) }.activity),
            IslandSample(name: "evenement", activity: calendar(minutes: 6).activity),
            IslandSample(name: "evenement-long", activity: calendar(minutes: 30).activity),
            IslandSample(name: "evenement-secondes", activity: calendar(minutes: 1).activity),
            IslandSample(name: "evenement-musique", activity: calendar(minutes: 6, music: music()).activity),
            IslandSample(name: "evenement-cours", activity: calendar(minutes: -20).activity),
            IslandSample(name: "partir", activity: CalendarState.leaveActivity(minutes: 25, color: ArtworkPalette.RGB.calendarRed.color)),
            IslandSample(name: "charge", activity: AlertActivities.charging(100)),
            IslandSample(name: "economie", activity: AlertActivities.lowPower(100, isOn: true)),
            IslandSample(name: "economie-fin", activity: AlertActivities.lowPower(48, isOn: false)),
            IslandSample(name: "faible", activity: AlertActivities.low(10)),
            IslandSample(name: "airpods", activity: AlertActivities.accessory("airpods.pro", level: 85, isLow: false)),
            IslandSample(name: "airpods-faible", activity: AlertActivities.accessory("airpods.pro", level: 10, isLow: true)),
            IslandSample(name: "enceinte", activity: AlertActivities.accessory("hifispeaker.fill", level: nil, isLow: false)),
            IslandSample(name: "focus-on", activity: AlertActivities.focus(FocusMode(id: "x", symbol: "person.lanyardcard.fill", color: "systemTealColor"), isOn: true)),
            IslandSample(name: "focus-off", activity: AlertActivities.focus(FocusMode(id: "x", symbol: "moon.fill", color: "systemIndigoColor"), isOn: false)),        ] + claudeClosed
    }

    static func music(isPlaying: Bool = true, _ change: (MusicState) -> Void = { _ in }) -> MusicState {
        let state = MusicState(sendsCommands: false)
        state.update(Track(
            title: tr("Titre de la piste", "Song Title"), artist: tr("Artiste", "Artist"), isPlaying: isPlaying, duration: 234, elapsed: 75,
            isExplicit: true, isShuffled: true, repeatMode: .off, isLiked: true))
        state.setArtwork(NSImage(size: CGSize(width: 200, height: 200), flipped: false) { rect in
            NSGradient(starting: NSColor(red: 0.92, green: 0.37, blue: 0.16, alpha: 1), ending: NSColor(red: 0.47, green: 0.08, blue: 0.31, alpha: 1))?
                .draw(in: rect, angle: -90)
            return true
        }, id: "x")
        state.volume = 0.48
        change(state)
        return state
    }

    /// Un événement qui commence dans tant de minutes; nil: une journée vide.
    static func calendar(minutes: Double? = nil, music: MusicState? = nil, _ change: (CalendarState) -> Void = { _ in }) -> CalendarState {
        let calendar = Calendar.current
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 9))!
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        let state = CalendarState(now: now, music: music)
        state.lead = 30 * 60
        state.events = [
            DayEvent(id: "b", title: "Événement", start: at(15, 13, 30), end: at(15, 14)),
            DayEvent(id: "c", title: "Autre événement au titre long", start: at(21, 10), end: at(21, 11)),
        ]
        if let minutes {
            let start = now.addingTimeInterval(minutes * 60)
            state.events.insert(DayEvent(
                id: "a", title: "Rendez-vous", start: start, end: start.addingTimeInterval(3600),
                color: ArtworkPalette.RGB(r: 0.39, g: 0.76, b: 0.4)), at: 0)
        }
        state.busyDays = [15: [.calendarRed], 21: [.calendarRed], 24: [.calendarRed, ArtworkPalette.RGB(r: 0.7, g: 0.4, b: 0.85)]]
        change(state)
        return state
    }

    static let holiday = DayEvent(
        id: "f", title: "Jour férié", start: date(24), end: date(25), isAllDay: true, color: ArtworkPalette.RGB(r: 0.74, g: 0.41, b: 0.82))
    static let dinner = DayEvent(id: "s", title: "Souper", start: date(24, 18), end: date(24, 20), place: "Chez Alex")

    private static func date(_ day: Int, _ hour: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    /// La vue du mois, avec un jour choisi.
    static func chosen(_ state: CalendarState) {
        state.showsMonth = true
        state.monthEvents = [holiday, dinner]
        state.select(24)
    }

    /// Claude: sessions au travail, qui attendent, arrêtées ou finies, avec leurs minutes.
    static func claude(
        working: [Double] = [], waiting: [Double] = [], failed: [Double] = [], done: [Double] = [],
        _ change: (ClaudeState) -> Void = { _ in }
    ) -> ClaudeState {
        let now = calendar().now, state = ClaudeState(now: now)
        var names = ["canif", "murmure", tr("site web", "website"), "notes", "boutique", "outils"].makeIterator()
        func add(_ phase: ClaudeSession.Phase, _ minutes: [Double]) {
            for value in minutes {
                let date = now.addingTimeInterval(-value * 60), name = names.next() ?? "projet"
                var session = ClaudeSession(
                    id: name, name: name, phase: phase, started: date, since: phase == .done || phase == .failed ? now : date)
                // Des contextes variés, dont un jaune et un rouge.
                session.context = [0.39, 0.12, 0.8, 0.62, 0.92, 0.05][state.sessions.count % 6]
                state.sessions.append(session)
            }
        }
        add(.waiting, waiting)
        add(.failed, failed)
        add(.working, working)
        add(.done, done)
        change(state)
        return state
    }

    private static var claudeClosed: [IslandSample] {
        func notice(_ name: String, _ kind: ClaudeState.Notice, _ state: ClaudeState) -> IslandSample {
            IslandSample(name: name, activity: state.notice(kind, for: state.sessions[0]))
        }
        let long = claude(working: [4, 12], waiting: [0]) { $0.sessions[0].name = "un-projet-au-nom-vraiment-long" }
        return [
            IslandSample(name: "claude-travaille", activity: claude(working: [4]) { $0.sessions[0].context = 0.39 }.activity),
            IslandSample(name: "claude-travaille-jaune", activity: claude(working: [48]) { $0.sessions[0].context = 0.8 }.activity),
            IslandSample(name: "claude-travaille-rouge", activity: claude(working: [48]) { $0.sessions[0].context = 0.92 }.activity),
            IslandSample(name: "claude-travaille-3", activity: claude(working: [4, 12, 3]).activity),
            IslandSample(name: "claude-attend", activity: claude(waiting: [2]).activity),
            IslandSample(name: "claude-attend-long", activity: claude(waiting: [25]).activity),
            IslandSample(name: "claude-attend-1-2", activity: claude(working: [4, 12], waiting: [2]).activity),
            IslandSample(name: "claude-attend-2-1", activity: claude(working: [4], waiting: [2, 5]).activity),
            IslandSample(name: "claude-arret", activity: claude(failed: [4]).activity),
            IslandSample(name: "claude-musique", activity: claude(working: [4]) { $0.music = music() }.activity),
            IslandSample(name: "claude-musique-3", activity: claude(working: [4, 12, 3]) { $0.music = music() }.activity),
            notice("claude-question", .question, claude(waiting: [0])),
            notice("claude-permission", .permission, claude(waiting: [0])),
            notice("claude-question-2", .question, claude(working: [4, 12], waiting: [0])),
            notice("claude-question-nom", .question, long),
            notice("claude-fini", .finished, claude(done: [6]) { $0.sessions[0].context = 0.39 }),
            notice("claude-fini-2", .finished, claude(done: [6]) { state in
                state.sessions += claude(working: [4, 12]).sessions.map { session in
                    ClaudeSession(id: session.id + "2", name: session.name, started: session.started)
                }
            }),
            notice("claude-arrete", .failed, claude(failed: [4])),
        ]
    }

    private static var claudePanels: [IslandSample] {
        func usage(_ state: ClaudeState) {
            state.usage = ClaudeUsage(
                session: .init(percent: 42, resets: state.now.addingTimeInterval(5 * 3600 - 600)),
                week: .init(percent: 18, resets: state.now.addingTimeInterval(4 * 86400)))
        }
        return [
            IslandSample(name: "p-claude", panel: claude(working: [12, 3], waiting: [2], done: [6], usage).panel),
            IslandSample(name: "p-claude-sans-limites", panel: claude(working: [12, 3], waiting: [2]).panel),
            IslandSample(name: "p-claude-musique", panel: claude(working: [12, 3], waiting: [2]) { usage($0); $0.music = music() }.panel),
            IslandSample(name: "p-claude-jour", panel: claude(working: [12, 3], waiting: [2]) { usage($0); $0.calendar = calendar(minutes: 6) }.panel),
            IslandSample(name: "p-claude-6", panel: claude(working: [12, 3, 70], waiting: [2], failed: [8], done: [6]) { usage($0); $0.music = music() }.panel),
        ]
    }

    /// Les panneaux.
    public static func panels(files: [URL]) -> [IslandSample] {
        let suite = "canif.snapshot"
        UserDefaults.standard.removePersistentDomain(forName: suite)
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let shelf = ShelfPanelState(shelf: FileShelf(defaults: UserDefaults(suiteName: suite)!))
        let drop = ShelfPanelState(shelf: FileShelf(defaults: UserDefaults(suiteName: suite)!))
        shelf.shelf.add(files)
        if shelf.order.count > 1 {
            shelf.selection.click(shelf.order[1], command: false, shift: false, order: shelf.order)
        }
        let audio = ShelfPanelState(shelf: FileShelf(defaults: UserDefaults(suiteName: suite)!))
        drop.isDropping = true
        audio.isDropping = true
        audio.offersTranscription = true
        return [
            IslandSample(name: "p-tablette", panel: shelf.panel),
            IslandSample(name: "p-depot", panel: drop.panel),
            IslandSample(name: "p-depot-audio", panel: audio.panel),
            IslandSample(name: "p-musique", panel: music().panel),
            IslandSample(name: "p-musique-pause", panel: music(isPlaying: false).panel),
            IslandSample(name: "p-musique-volume", panel: music { $0.showsVolume = true; $0.progressStyle = .artwork }.panel),
            IslandSample(name: "p-musique-degrade", panel: music { $0.progressStyle = .gradient; $0.firstButton = .favorite }.panel),
            IslandSample(name: "p-calendrier", panel: calendar().panel),
            IslandSample(name: "p-calendrier-jour", panel: calendar(minutes: 6).panel),
            IslandSample(name: "p-mois", panel: calendar { $0.showsMonth = true }.panel),
            IslandSample(name: "p-mois-choix", panel: calendar { chosen($0) }.panel),
            IslandSample(name: "p-calendrier-lieu", panel: calendar { $0.events = [holiday, dinner] }.panel),
            IslandSample(name: "p-meteo", panel: calendar { $0.showsWeather = true; $0.weather = Weather(temperature: -2, code: 2) }.panel),
            IslandSample(name: "p-duo", panel: calendar(music: music(isPlaying: false)).duoPanel),
            IslandSample(name: "p-duo-jour", panel: calendar(minutes: 6, music: music()).duoPanel),
        ] + claudePanels
    }

    /// L'île dans cet état, figée, sur l'écran demandé.
    public func view(_ geometry: IslandGeometry) -> some View {
        let model = IslandModel()
        if let activity { model.set(activity) }
        if badge > 0 { model.setBadge(IslandBadge(count: badge, panel: IslandPanel(id: "x") { EmptyView() })) }
        let screen = IslandScreen(geometry: geometry, model: model)
        if let panel { screen.open(panel) }
        return IslandView(model: model, screen: screen).environment(\.islandIsStill, true)
    }
}
