import IslandKit
import SwiftUI

extension CalendarState {
    /// L'annonce d'un événement: pictogramme ou pochette à gauche, compte à rebours ou anneau à
    /// droite. Nil quand rien n'approche et que rien ne court.
    public var activity: IslandActivity? {
        guard let current = agenda.current(at: now) else { return nil }
        if hidesRunning, case .running = current.phase { return nil }
        var activity = IslandActivity(id: "event", priority: 50, panel: eventPanel) {
            EventSymbol(state: self)
        } trailing: {
            EventTime(state: self)
        }
        // Dix minutes et plus: deux chiffres demandent un peu plus de place sur la pilule.
        if case .countdown(let seconds) = current.phase, seconds > 60, seconds > 9 * 60 {
            activity.wings = .tight(40, 40)
        }
        return activity
    }

    public var panel: IslandPanel { IslandPanel(id: "calendar") { CalendarPanel(state: self) } }

    /// La musique et la journée côte à côte.
    public var duoPanel: IslandPanel {
        guard let music, music.track != nil, !music.isHidden else { return panel }
        return IslandPanel(id: "duo") { DuoPanel(state: self, music: music) }
    }

    /// Pendant une annonce: la journée, avec la musique si elle joue (observé).
    private var eventPanel: IslandPanel { music?.isShowing == true ? duoPanel : panel }

    func eventColor(_ event: DayEvent) -> Color { event.color.readable.color }

    /// L'avis « il faut partir », avec le temps de route.
    public static func leaveActivity(minutes: Int, color: Color, panel: IslandPanel? = nil) -> IslandActivity {
        let label = tr("Il faut partir", "Time to leave"), time = "\(minutes)\u{a0}min"
        func width(_ text: String) -> CGFloat {
            ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]).width)
        }
        return IslandActivity(id: "leave", wings: .tight(width(label) + 18, width(time) + 36), panel: panel) {
            Text(label).foregroundStyle(color)
        } trailing: {
            HStack(spacing: 5) {
                IslandSymbol("car.fill", size: 12, color: color)
                Text(time).monospacedDigit().foregroundStyle(color)
            }
        }
        .showing(label, "\(time) \(color)")
    }
}

extension ArtworkPalette.RGB {
    /// Assez claire pour se lire sur le noir.
    var readable: Self { lifted(to: 0.7) }
}

private struct EventSymbol: View {
    let state: CalendarState
    @Environment(\.islandGeometry) private var geometry

    var body: some View {
        if let current = state.agenda.current(at: state.now) {
            let color = state.eventColor(current.event)
            let isRunning = if case .running = current.phase { true } else { false }
            let playing = state.music?.isShowing == true ? state.music : nil
            // La pochette, le pictogramme ou une autre pochette: toujours par un fondu.
            IslandSwap(playing.map { ArtworkID($0.artwork) }) { shown in
                if shown != nil, let playing {
                    let size: CGFloat = geometry.isPill ? 15.5 : 20
                    ArtworkTile(image: playing.artwork, size: size, radius: geometry.isPill ? 4 : 5, isDimmed: false)
                        .overlay(alignment: .bottomTrailing) {
                            ClockBadge(color: color).offset(x: 3.5, y: 2.5)
                        }
                } else {
                    IslandSymbol("calendar.badge.clock", size: 13, color: color)
                }
            }
            // Au début de l'événement, le pictogramme grossit un instant (observé).
            .symbolEffect(.bounce, value: isRunning)
        }
    }
}

/// La petite horloge posée sur la pochette.
private struct ClockBadge: View {
    let color: Color

    var body: some View {
        ZStack {
            Circle().fill(.black).frame(width: 10.5, height: 10.5)
            Circle().fill(color).frame(width: 8, height: 8)
            Path { path in
                path.move(to: CGPoint(x: 5.25, y: 3))
                path.addLine(to: CGPoint(x: 5.25, y: 5.4))
                path.addLine(to: CGPoint(x: 3.5, y: 5.4))
            }
            .stroke(.black, style: StrokeStyle(lineWidth: 0.9, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 10.5, height: 10.5)
    }
}

private struct EventTime: View {
    let state: CalendarState

    var body: some View {
        if let current = state.agenda.current(at: state.now) {
            let color = state.eventColor(current.event)
            let text: String? = if case .countdown(let seconds) = current.phase { EventPhase.text(seconds) } else { nil }
            // Une minute de moins, ou le compte à rebours qui devient un anneau: le même fondu.
            IslandSwap(text) { text in
                if let text {
                    Text(text).monospacedDigit().foregroundStyle(color)
                } else if case .running(let progress) = current.phase {
                    IslandRing(progress, color: color).animation(.linear(duration: 0.4), value: progress)
                }
            }
        }
    }
}

// MARK: Panneaux

private let small = Font.system(size: 10.5, weight: .semibold)

struct CalendarPanel: View {
    let state: CalendarState
    @Environment(\.islandGeometry) private var geometry

    var body: some View {
        let width = geometry.panelWidth, isPill = geometry.isPill
        // Relevé: sur la pilule, tout est 3 points plus bas et plus à l'intérieur.
        let edge: CGFloat = isPill ? 21 : 18, top: CGFloat = isPill ? 21 : 18
        ZStack(alignment: .topLeading) {
            Color.clear
            DayColumn(state: state, day: state.showsMonth ? state.selectedDay : nil, alignment: .leading, width: isPill ? 131 : 147, short: !isPill)
                .islandAt(edge, top)
            if state.showsMonth {
                MonthGrid(state: state).islandAt(right: width - edge, top)
            } else {
                upcoming(isPill).islandAt(right: width - edge, top + 1)
            }
        }
        .frame(width: width, height: 175, alignment: .topLeading)
        .onDisappear { state.clearSelection() }
    }

    private func upcoming(_ isPill: Bool) -> some View {
        let groups = state.fitting()
        return VStack(alignment: isPill ? .leading : .trailing, spacing: 4) {
            ForEach(Array(groups.enumerated()), id: \.element.day) { index, group in
                Text(CalendarText.header(group.day, now: state.now, short: !isPill, calendar: state.calendar))
                    .font(small)
                    .foregroundStyle(IslandColor.secondary)
                    .padding(.top, index == 0 ? 0 : 3)
                    .padding(.bottom, 2)
                ForEach(group.events) { EventCard(event: $0, width: isPill ? 131 : 147, calendar: state.calendar) }
            }
        }
        .frame(width: isPill ? 131 : 147, alignment: isPill ? .leading : .trailing)
    }
}

/// Le jour, la date, puis les événements du jour, la météo ou « rien aujourd'hui ».
struct DayColumn: View {
    let state: CalendarState
    /// Un autre jour du mois; nil pour aujourd'hui.
    var day: Date?
    let alignment: HorizontalAlignment
    let width: CGFloat
    let short: Bool

    var body: some View {
        let edge: Alignment = alignment == .leading ? .topLeading : .topTrailing
        let shown = day ?? state.now
        ZStack(alignment: .topLeading) {
            Button { CalendarApp.open() } label: {
                VStack(alignment: alignment, spacing: -2) {
                    ZStack {
                        Text(CalendarText.weekday(shown, short: short)).font(small).foregroundStyle(ArtworkPalette.RGB.calendarRed.color)
                            .id(state.calendar.startOfDay(for: shown))
                            .transition(.islandRise(0, blur: 3))
                    }
                    // Seuls les chiffres qui changent roulent.
                    Text("\(state.calendar.component(.day, from: shown))")
                        .font(.system(size: 34, weight: .light)).foregroundStyle(.white)
                        .contentTransition(.numericText())
                }
                .fixedSize()
                .contentShape(Rectangle())
            }
            .buttonStyle(DateStyle())
            .frame(width: width, alignment: edge)
            ZStack(alignment: .topLeading) {
                content
                    .id(day)
                    .transition(.islandRise())
            }
        }
        .frame(width: width, height: 157, alignment: .topLeading)
    }

    @ViewBuilder private var content: some View {
        let events = state.events(on: day)
        if !events.isEmpty {
            let cards = CalendarState.cards(events, in: 103)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(cards) { EventCard(event: $0, width: width, calendar: state.calendar) }
                if events.count > cards.count {
                    let more = events.count - cards.count
                    Text(more == 1 ? tr("et un autre", "and 1 more") : tr("et \(more) autres", "and \(more) more"))
                        .font(small).foregroundStyle(IslandColor.secondary)
                }
            }
            .padding(.top, 54)
        } else if day == nil, state.showsWeather, let weather = state.weather {
            Button {
                guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.weather") else { return }
                NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: weather.symbol).symbolRenderingMode(.multicolor).font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(weather.degrees).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        Text(weather.name).font(.system(size: 10.5)).foregroundStyle(IslandColor.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 74)
        } else {
            let text = CalendarText.empty(isToday: day == nil, hadEvents: state.hadEventsToday)
            VStack(alignment: .leading, spacing: 2) {
                Text(text.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(IslandColor.secondary)
                Text(text.detail).font(.system(size: 11, weight: .medium)).foregroundStyle(IslandColor.tertiary)
            }
            .padding(.top, 74.5)
        }
    }
}

/// Ouvre Calendrier, sur un événement si on en donne un.
@MainActor
enum CalendarApp {
    static func open(_ event: DayEvent? = nil) {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") else { return }
        if let link = event?.link {
            NSWorkspace.shared.open([link], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}

/// La date s'éteint d'un coup sous le bouton, puis revient en 0,2 s (relevé).
private struct DateStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.2 : 1)
            .animation(configuration.isPressed ? nil : .easeOut(duration: 0.2), value: configuration.isPressed)
    }
}

/// Un jour du mois: rien ne bouge sous le bouton (relevé).
private struct StillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

private struct EventCard: View {
    let event: DayEvent
    let width: CGFloat
    let calendar: Calendar

    var body: some View {
        Button { CalendarApp.open(event) } label: { EmptyView() }
            .buttonStyle(EventCardStyle(event: event, width: width, hours: CalendarText.hours(event, calendar: calendar)))
            .accessibilityLabel(event.title)
    }
}

/// La carte prend la couleur pleine du calendrier sous le bouton, texte en blanc et sans trait, puis
/// revient d'un coup (relevé).
struct EventCardStyle: ButtonStyle {
    let event: DayEvent
    let width: CGFloat
    let hours: String

    func makeBody(configuration: Configuration) -> some View { card(isPressed: configuration.isPressed) }

    func card(isPressed: Bool) -> some View {
        let color = event.color.readable.color
        let shape = RoundedRectangle(cornerRadius: event.isAllDay ? 8 : 5, style: event.isAllDay ? .circular : .continuous)
        return Group { if event.isAllDay { allDay } else { timed(color, isPressed) } }
            .lineLimit(1)
            .foregroundStyle(isPressed ? .white : color)
            .frame(width: width, height: event.cardHeight, alignment: .leading)
            .background(color.opacity(isPressed ? 1 : 0.125), in: shape)
            .contentShape(shape)
            // Seulement le bouton: la carte suit encore les mouvements du panneau.
            .animation(nil, value: isPressed)
    }

    private var allDay: some View {
        HStack(spacing: 3) {
            Image(systemName: "star.circle.fill").font(.system(size: 13))
            Text(event.title).font(small)
        }
        .padding(.leading, 1.5)
        .padding(.trailing, 6)
    }

    private func timed(_ color: Color, _ isPressed: Bool) -> some View {
        HStack(spacing: 3) {
            Capsule().fill(color).frame(width: 2.4, height: event.cardHeight - 8).opacity(isPressed ? 0 : 1)
            VStack(alignment: .leading, spacing: 0) {
                Text(event.title).font(small).frame(height: 12)
                if let place = event.placeName {
                    HStack(spacing: 3) {
                        PlacePin().fill(style: FillStyle(eoFill: true)).frame(width: 7.5, height: 8.8)
                        Text(place).font(.system(size: 10))
                    }
                    .frame(height: 12)
                    .opacity(isPressed ? 1 : 0.8)
                }
                Text(hours).font(.system(size: 10)).frame(height: 12).opacity(isPressed ? 1 : 0.85)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
    }
}

/// Le repère d'un lieu: une goutte percée.
private struct PlacePin: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = rect.width / 2, center = CGPoint(x: rect.midX, y: rect.minY + radius)
        var path = Path()
        path.addArc(center: center, radius: radius, startAngle: .degrees(48), endAngle: .degrees(132), clockwise: true)
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        path.addEllipse(in: CGRect(x: center.x - radius * 0.39, y: center.y - radius * 0.39, width: radius * 0.78, height: radius * 0.78))
        return path
    }
}

private struct MonthGrid: View {
    let state: CalendarState

    var body: some View {
        let calendar = state.calendar
        let weeks = CalendarText.weeks(of: state.now, calendar: calendar)
        let today = calendar.component(.day, from: state.now)
        let selected = state.selectedDay.map { calendar.component(.day, from: $0) } ?? today
        let height: CGFloat = weeks.count > 5 ? 17.5 : 20
        VStack(alignment: .trailing, spacing: 4) {
            Text(CalendarText.month(state.now)).foregroundStyle(ArtworkPalette.RGB.calendarRed.color)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in
                        let weekday = (calendar.firstWeekday - 1 + column) % 7
                        Text(initial(weekday)).foregroundStyle(isWeekend(column) ? IslandColor.button : .white).frame(width: 21, height: 18)
                    }
                }
                ForEach(weeks.indices, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { column in
                            ZStack {
                                if let day = weeks[row][column] {
                                    if day == selected {
                                        // Rouge pour aujourd'hui, blanc pour un autre jour: le disque se fond, il ne glisse pas.
                                        Circle().fill(day == today ? ArtworkPalette.RGB.calendarRed.color : .white)
                                            .frame(width: min(18, height))
                                            .transition(.opacity)
                                    }
                                    Button {
                                        guard day != selected else { return }
                                        withAnimation(IslandMotion.swap) { state.select(day) }
                                    } label: {
                                        Text("\(day)").foregroundStyle(color(day, column, today: today, selected: selected))
                                            .frame(width: 21, height: height)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(StillStyle())
                                    if let colors = state.busyDays[day] {
                                        HStack(spacing: 1.2) {
                                            ForEach(Array(colors.prefix(3).enumerated()), id: \.offset) {
                                                Capsule().fill($0.element.readable.color).frame(width: 3.5, height: 1.3)
                                            }
                                        }
                                        .offset(y: height / 2 - 1.5)
                                    }
                                }
                            }
                            .frame(width: 21, height: height)
                        }
                    }
                }
            }
        }
        .font(small)
    }

    private func color(_ day: Int, _ column: Int, today: Int, selected: Int) -> Color {
        if day == selected { return day == today ? .white : .black }
        if day == today { return ArtworkPalette.RGB.calendarRed.color }
        return isWeekend(column) ? IslandColor.button : .white
    }

    private func isWeekend(_ column: Int) -> Bool { [0, 6].contains((state.calendar.firstWeekday - 1 + column) % 7) }

    private func initial(_ weekday: Int) -> String {
        var calendar = state.calendar
        calendar.locale = CalendarText.locale
        return calendar.veryShortStandaloneWeekdaySymbols[weekday].uppercased()
    }
}

/// À gauche la piste et trois boutons, à droite la journée.
struct DuoPanel: View {
    let state: CalendarState
    let music: MusicState
    @Environment(\.islandGeometry) private var geometry

    var body: some View {
        let width = geometry.panelWidth, isPill = geometry.isPill
        let line: CGFloat = isPill ? 160 : 172
        ZStack(alignment: .topLeading) {
            Color.clear
            MusicColumn(music: music, width: line)
            PanelSeparator().islandAt(line, isPill ? 18 : 50)
            DayColumn(state: state, alignment: isPill ? .leading : .trailing, width: isPill ? 126 : 138, short: !isPill)
                .islandAt(isPill ? 177 : 189, 18)
        }
        .frame(width: width, height: 175, alignment: .topLeading)
    }
}

/// Le trait entre les deux moitiés d'un panneau; sur le notch, il commence sous l'encoche.
struct PanelSeparator: View {
    @Environment(\.islandGeometry) private var geometry

    var body: some View {
        Rectangle().fill(IslandColor.separator).frame(width: 1, height: geometry.isPill ? 139 : 107)
    }
}

/// La moitié gauche d'un panneau double: la piste et trois boutons.
struct MusicColumn: View {
    let music: MusicState
    let width: CGFloat
    @Environment(\.islandGeometry) private var geometry

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            OpenAppButton(state: music, shrinks: true) { FlippingArtwork(state: music, size: 55) }.islandAt(18, 18)
            OpenAppButton(state: music) { VStack(alignment: .leading, spacing: 1) {
                MarqueeText(music.title, font: .systemFont(ofSize: 14, weight: .medium), color: .white, width: width - 21 - 12)
                MarqueeText(music.track?.artist ?? "", font: .systemFont(ofSize: 13), color: IslandColor.secondary, width: width - 21 - 12)
            } }
            .islandAt(21, 82)
            HStack(spacing: 0) {
                button("backward.fill", 17) { music.previous() }
                button(music.track?.isPlaying == true ? "pause.fill" : "play.fill", 24) { music.togglePlayPause() }
                button("forward.fill", 17) { music.next() }
            }
            .islandAt(geometry.isPill ? 19 : 20, 120)
        }
        .frame(width: width, height: 175, alignment: .topLeading)
    }

    private func button(_ symbol: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        PanelButton(width: 42, height: 42, action: action) {
            IslandSymbol(symbol, size: size).contentTransition(.symbolEffect(.replace))
        }
        .frame(width: geometry.isPill ? 41.5 : 45.5)
    }
}
