import Foundation
import Testing
@testable import CanifKit

@MainActor
@Suite struct CalendarTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 1
        return calendar
    }
    private func event(_ id: String, _ start: Double, _ end: Double, allDay: Bool = false) -> DayEvent {
        DayEvent(id: id, title: id, start: t0 + start, end: t0 + end, isAllDay: allDay)
    }

    @Test func anEventIsAnnouncedThenRuns() {
        let agenda = EventAgenda(events: [event("a", 900, 1200)], lead: 900)
        #expect(agenda.current(at: t0 - 1) == nil)
        #expect(agenda.current(at: t0)?.phase == .countdown(seconds: 900))
        #expect(agenda.current(at: t0 + 1050)?.phase == .running(progress: 0.5))
        #expect(agenda.current(at: t0 + 1200) == nil)
    }

    @Test func theNextEventWinsOverTheRunningOne() {
        let agenda = EventAgenda(events: [event("a", -600, 3600), event("b", 300, 900), event("jour", -9000, 9000, allDay: true)], lead: 600)
        #expect(agenda.current(at: t0)?.event.id == "b")
        #expect(agenda.current(at: t0 - 400)?.event.id == "a")
        #expect(agenda.running(at: t0 + 500)?.id == "b")
    }

    @Test func theClockTicksOnlyWhenNeeded() {
        let agenda = EventAgenda(events: [event("a", 900, 1200)], lead: 600)
        #expect(agenda.nextChange(after: t0, calendar: utc) == t0 + 300)
        #expect(abs(agenda.nextChange(after: t0 + 310, calendar: utc).timeIntervalSince(t0 + 360)) < 0.01)
        #expect(abs(agenda.nextChange(after: t0 + 870.4, calendar: utc).timeIntervalSince(t0 + 871)) < 0.01)
        #expect(abs(agenda.nextChange(after: t0 + 1000, calendar: utc).timeIntervalSince(t0 + 1002.5)) < 0.01)
        let empty = EventAgenda(events: [], lead: 600).nextChange(after: t0, calendar: utc)
        #expect(utc.component(.hour, from: empty) == 0 && empty > t0)
    }

    @Test func countdownsReadInMinutesThenSeconds() {
        #expect(EventPhase.text(330).filter(\.isNumber) == "6")
        #expect(EventPhase.text(61).filter(\.isNumber) == "2")
        #expect(EventPhase.text(60).filter { !$0.isWhitespace } == "60s")
    }

    @Test func theMonthStartsOnTheRightDay() {
        let december = utc.date(from: DateComponents(year: 2026, month: 12, day: 14))!
        let weeks = CalendarText.weeks(of: december, calendar: utc)
        #expect(weeks.count == 5)
        #expect(weeks[0] == [nil, nil, 1, 2, 3, 4, 5])
        #expect(weeks[4] == [27, 28, 29, 30, 31, nil, nil])
    }

    @Test func cardsKeepTheMeasuredHeights() {
        let day = 86_400.0
        var place = event("lieu", day, day + 60), full = event("jour", day, day + 60)
        place.place = "Chez Alex\nMontréal"
        full.isAllDay = true
        #expect(place.placeName == "Chez Alex")
        #expect([event("a", 0, 60), place, full].map(\.cardHeight) == [28, 40, 16])
        // Trois cartes de 28 tiennent dans 103 points; à la quatrième, il faut la place de « et 2 autres ».
        let four = (0..<4).map { event("\($0)", 0, 60) }
        #expect(CalendarState.cards(Array(four.prefix(3)), in: 103).count == 3)
        #expect(CalendarState.cards(four, in: 103).count == 2)
    }

    @Test func choosingADayOfTheMonth() {
        let state = CalendarState(now: t0)
        state.calendar = utc
        let today = utc.component(.day, from: t0), other = today == 10 ? 11 : 10
        let month = utc.dateInterval(of: .month, for: t0)!.start
        let start = utc.date(byAdding: .day, value: other - 1, to: month)!
        state.events = [event("reste", 60, 120)]
        state.monthEvents = [DayEvent(id: "x", title: "x", start: start, end: start.addingTimeInterval(60)),
                             DayEvent(id: "y", title: "y", start: start.addingTimeInterval(86_400), end: start.addingTimeInterval(86_460))]
        #expect(state.events(on: state.selectedDay).map(\.id) == ["reste"])
        state.select(other)
        #expect(state.selectedDay == start)
        #expect(state.events(on: state.selectedDay).map(\.id) == ["x"])
        state.select(today)
        #expect(state.selectedDay == nil)
    }

    @Test func daysAreGroupedAndLimited() {
        let state = CalendarState(now: t0)
        state.calendar = utc
        let day = 86_400.0
        state.events = [event("a", 60, 120), event("fini", -120, -60)] + (1...6).map { event("\($0)", Double($0) * day, Double($0) * day + 60) }
        #expect(state.today.map(\.id) == ["a"])
        #expect(state.upcoming.count == 6)
        #expect(state.fitting().count == 2)
        state.events = (0..<6).map { event("\($0)", day + Double($0), day + 60) }
        #expect(state.fitting().first?.events.count == 3)
    }

    @Test func weatherKeepsTheLocationVague() throws {
        let url = Weather.url(latitude: 45.40421, longitude: -71.89312, fahrenheit: false).absoluteString
        #expect(url.contains("latitude=45.4&") && url.contains("longitude=-71.9&") && !url.contains("45.40421"))
        let weather = try Weather.read(Data(#"{"current":{"time":"x","temperature_2m":-2.4,"weather_code":2,"is_day":1}}"#.utf8))
        #expect(weather.degrees == "−2°")
        #expect(weather.symbol == "cloud.sun.fill")
    }

    @Test func meetingLinksAreNotPlaces() {
        #expect(Travel.isPlace("2500 boulevard de l'Université, Sherbrooke"))
        #expect(!Travel.isPlace("https://teams.microsoft.com/x"))
        #expect(!Travel.isPlace("Réunion Zoom"))
        #expect(!Travel.isPlace(nil))
    }
}
