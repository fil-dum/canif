import AppKit
import ApplicationServices
import AVFoundation
import CoreLocation
import EventKit
import IOKit.hid
import Observation

/// Permissions macOS que les modules peuvent demander. Un module qui en exige une autre l'ajoute
/// ici. Surveillance des entrées: pour les souris Logitech (HID++).
/// Les quatre dernières: pour l'île du notch et le micro de la dictée.
public enum PermissionKind: String, CaseIterable, Identifiable, Sendable {
    case accessibility
    case inputMonitoring
    case calendar
    case location
    case microphone
    case systemAudio

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .accessibility: tr("Accessibilité", "Accessibility")
        case .inputMonitoring: tr("Surveillance des entrées", "Input Monitoring")
        case .calendar: tr("Calendrier", "Calendar")
        case .location: tr("Position", "Location")
        case .microphone: tr("Microphone", "Microphone")
        case .systemAudio: tr("Son du Mac", "Mac Audio")
        }
    }

    public var reason: String {
        switch self {
        case .accessibility: tr("Pour détecter les raccourcis globaux.", "To detect global shortcuts.")
        case .inputMonitoring: tr("Pour lire les boutons des souris Logitech.", "To read Logitech mouse buttons.")
        case .calendar: tr("Pour montrer tes événements.", "To show your events.")
        case .location: tr("Pour la météo et le temps de trajet.", "For weather and travel time.")
        case .microphone: tr("Pour entendre ta dictée. L'audio reste sur ce Mac.", "To hear your dictation. Audio stays on this Mac.")
        case .systemAudio: tr("Pour l'onde qui suit la musique. Rien n'est enregistré.", "For the waveform that follows the music. Nothing is recorded.")
        }
    }

    public var symbol: String {
        switch self {
        case .accessibility: "accessibility"
        case .inputMonitoring: "keyboard"
        case .calendar: "calendar"
        case .location: "location"
        case .microphone: "mic"
        case .systemAudio: "waveform"
        }
    }

    var settingsURL: URL {
        let anchor = switch self {
        case .accessibility: "Privacy_Accessibility"
        case .inputMonitoring: "Privacy_ListenEvent"
        case .calendar: "Privacy_Calendars"
        case .location: "Privacy_LocationServices"
        case .microphone: "Privacy_Microphone"
        case .systemAudio: "Privacy_AudioCapture"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
    }
}

extension PermissionKind {
    /// Accès qui ne se donne que dans Réglages Système, sans demande à l'écran.
    var grantedInSystemSettings: Bool {
        self == .accessibility || self == .inputMonitoring
    }
}

public enum PermissionStatus: Sendable {
    case granted, denied, notDetermined
}

/// État des permissions macOS. La tape d'événements des raccourcis globaux passe par
/// Accessibilité.
@MainActor
@Observable
public final class Permissions {
    private var statuses: [PermissionKind: PermissionStatus] = [:]

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let eventStore = EKEventStore()
    @ObservationIgnored private lazy var locationManager = CLLocationManager()

    public init() {
        refresh()
    }

    public func status(_ kind: PermissionKind) -> PermissionStatus { statuses[kind] ?? .notDetermined }

    /// Relit l'état de chaque permission, sans jamais faire apparaître de demande.
    public func refresh() {
        for kind in PermissionKind.allCases {
            let now = Self.read(kind)
            if statuses[kind] != now { statuses[kind] = now }
        }
    }

    private static func read(_ kind: PermissionKind) -> PermissionStatus {
        switch kind {
        case .accessibility:
            return AXIsProcessTrusted() ? .granted : .denied
        case .inputMonitoring:
            return switch IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) {
            case kIOHIDAccessTypeGranted: .granted
            case kIOHIDAccessTypeDenied: .denied
            default: .notDetermined
            }
        case .calendar:
            return switch EKEventStore.authorizationStatus(for: .event) {
            case .fullAccess: .granted
            case .notDetermined: .notDetermined
            default: .denied
            }
        case .location:
            return switch CLLocationManager().authorizationStatus {
            case .authorizedAlways, .authorized: .granted
            case .notDetermined: .notDetermined
            default: .denied
            }
        case .microphone:
            return switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized: .granted
            case .notDetermined: .notDetermined
            default: .denied
            }
        case .systemAudio:
            return PrivacyService.status(PrivacyService.audioCapture)
        }
    }

    /// Demande la permission. Pour Accessibilité, macOS n'offre
    /// qu'un renvoi vers Réglages Système.
    public func request(_ kind: PermissionKind) {
        Task { await ask(kind) }
    }

    private func ask(_ kind: PermissionKind) async {
        switch kind {
        case .accessibility:
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        case .inputMonitoring:
            _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        case .calendar:
            _ = try? await eventStore.requestFullAccessToEvents()
        case .location:
            locationManager.requestWhenInUseAuthorization()
        case .microphone:
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        case .systemAudio:
            await PrivacyService.request(PrivacyService.audioCapture)
        }
        refresh()
    }

    /// Demande une à une toutes les permissions encore jamais demandées, en attendant la réponse
    /// à chacune, puis ouvre Réglages Système pour celles qui ne se donnent que là.
    public func requestAllMissing() async {
        refresh()
        for kind in PermissionKind.allCases where !kind.grantedInSystemSettings && status(kind) == .notDetermined {
            await ask(kind)
            while status(kind) == .notDetermined {
                try? await Task.sleep(for: .milliseconds(300))
                refresh()
            }
        }
        for kind in PermissionKind.allCases where kind.grantedInSystemSettings && status(kind) != .granted {
            await ask(kind)
            openSystemSettings(kind)
        }
    }

    public func openSystemSettings(_ kind: PermissionKind) {
        NSWorkspace.shared.open(kind.settingsURL)
    }

    /// Rafraîchit l'état tant qu'une fenêtre qui l'affiche est ouverte
    /// (macOS n'envoie aucune notification quand l'utilisateur coche la case).
    public func startPolling() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    public func stopPolling() {
        timer?.invalidate()
        timer = nil
    }
}
