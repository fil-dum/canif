import CoreLocation
import Foundation
import MapKit

/// La météo du moment, par Open-Meteo (sans compte ni clé; données CC BY 4.0).
public struct Weather: Equatable, Sendable {
    public var temperature: Double
    /// Code WMO.
    public var code: Int
    public var isDay: Bool
    private var read = Date()

    /// Lue il y a plus de 3 heures: mieux vaut ne rien montrer.
    public var isStale: Bool { Date().timeIntervalSince(read) > 3 * 3600 }

    public init(temperature: Double, code: Int, isDay: Bool = true) {
        self.temperature = temperature
        self.code = code
        self.isDay = isDay
    }

    /// L'adresse à lire. La position est arrondie au dixième de degré (environ 10 km).
    static func url(latitude: Double, longitude: Double, fahrenheit: Bool) -> URL {
        func rounded(_ value: Double) -> String { String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value) }
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        parts.queryItems = [
            URLQueryItem(name: "latitude", value: rounded(latitude)),
            URLQueryItem(name: "longitude", value: rounded(longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
        ] + (fahrenheit ? [URLQueryItem(name: "temperature_unit", value: "fahrenheit")] : [])
        return parts.url!
    }

    static func read(_ data: Data) throws -> Weather {
        struct Answer: Decodable {
            struct Current: Decodable { var temperature_2m: Double; var weather_code: Int; var is_day: Int }
            var current: Current
        }
        let current = try JSONDecoder().decode(Answer.self, from: data).current
        return Weather(temperature: current.temperature_2m, code: current.weather_code, isDay: current.is_day == 1)
    }

    public static func now(at location: CLLocation) async throws -> Weather {
        let fahrenheit = Locale.current.measurementSystem == .us
        let url = url(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude, fahrenheit: fahrenheit)
        return try read(try await URLSession.shared.data(from: url).0)
    }

    /// « −2° », avec le vrai signe moins.
    public var degrees: String {
        let value = Int(temperature.rounded())
        return (value < 0 ? "−" : "") + "\(abs(value))°"
    }

    public var symbol: String {
        switch code {
        case 0: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 61...67, 80...82: "cloud.rain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 95...: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }

    public var name: String {
        switch code {
        case 0: tr("Ciel dégagé", "Clear")
        case 1: tr("Plutôt dégagé", "Mostly clear")
        case 2: tr("Nuages épars", "Partly cloudy")
        case 45, 48: tr("Brouillard", "Fog")
        case 51...57: tr("Bruine", "Drizzle")
        case 66, 67: tr("Pluie verglaçante", "Freezing rain")
        case 61...65: tr("Pluie", "Rain")
        case 71...77: tr("Neige", "Snow")
        case 80...82: tr("Averses", "Showers")
        case 85, 86: tr("Averses de neige", "Snow showers")
        case 95...: tr("Orage", "Thunderstorm")
        default: tr("Couvert", "Overcast")
        }
    }
}

/// La position du Mac, demandée une fois à la fois. Ne fait jamais paraître la demande de macOS:
/// sans permission, elle ne répond pas.
@MainActor
public final class MacLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var last: CLLocation?
    private var waiting: [CheckedContinuation<CLLocation?, Never>] = []

    public override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    /// La position, relue si la dernière a plus de 10 minutes.
    public func current() async -> CLLocation? {
        if let last, Date().timeIntervalSince(last.timestamp) < 600 { return last }
        guard [.authorizedAlways, .authorized].contains(manager.authorizationStatus) else { return nil }
        return await withCheckedContinuation { continuation in
            waiting.append(continuation)
            if waiting.count == 1 { manager.requestLocation() }
        }
    }

    private func answer(_ location: CLLocation?) {
        if let location { last = location }
        let all = waiting
        waiting = []
        all.forEach { $0.resume(returning: location ?? last) }
    }

    public nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let location = locations.last
        MainActor.assumeIsolated { answer(location) }
    }

    public nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated { answer(nil) }
    }
}

/// Le temps de trajet jusqu'à un événement, par Apple Plans.
@MainActor
public enum Travel {
    /// Un lieu où l'on se rend: pas un lien de réunion.
    public nonisolated static func isPlace(_ place: String?) -> Bool {
        guard let place = place?.trimmingCharacters(in: .whitespacesAndNewlines), place.count > 3 else { return false }
        return !place.contains("://") && !["zoom", "teams", "google meet", "webex", "facetime"].contains { place.lowercased().contains($0) }
    }

    /// Secondes en voiture; nil sans lieu, ou si Plans ne trouve pas de route.
    public static func seconds(to event: DayEvent, from origin: CLLocation) async -> Double? {
        guard let target = await location(of: event) else { return nil }
        let request = MKDirections.Request()
        request.source = MKMapItem(location: origin, address: nil)
        request.destination = MKMapItem(location: target, address: nil)
        request.transportType = .automobile
        request.arrivalDate = event.start
        return try? await MKDirections(request: request).calculateETA().expectedTravelTime
    }

    private static func location(of event: DayEvent) async -> CLLocation? {
        if let latitude = event.latitude, let longitude = event.longitude { return CLLocation(latitude: latitude, longitude: longitude) }
        guard isPlace(event.place), let place = event.place, let request = MKGeocodingRequest(addressString: place) else { return nil }
        return try? await request.mapItems.first?.location
    }
}
