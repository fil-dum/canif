import Foundation
import IOKit.pwr_mgt
import Observation

/// Les durées de Garder éveillé (plan, module 3).
public enum AwakeDuration: Int, CaseIterable, Codable, Sendable, Identifiable {
    case unlimited = 0
    case minutes30 = 30
    case hour1 = 60
    case hours2 = 120

    public var id: Int { rawValue }

    /// Nul pour « sans limite ».
    public var seconds: TimeInterval? {
        self == .unlimited ? nil : TimeInterval(rawValue * 60)
    }

    public var label: String {
        switch self {
        case .unlimited: tr("Sans limite", "Indefinitely")
        case .minutes30: tr("30 min", "30 min")
        case .hour1: tr("1 h", "1 hr")
        case .hours2: tr("2 h", "2 hr")
        }
    }
}

/// Ce qui tient le Mac éveillé. Une assertion IOKit en vrai; une fausse dans les tests.
public protocol SleepBlocker: AnyObject {
    /// Vrai si la demande au système a réussi.
    func block() -> Bool
    func release()
}

/// L'assertion de macOS qui garde l'écran allumé, et donc le Mac éveillé.
/// Couvercle fermé sans écran externe, le Mac s'endort quand même.
public final class DisplaySleepAssertion: SleepBlocker {
    private var id: IOPMAssertionID = 0
    private var held = false

    public init() {}

    public func block() -> Bool {
        guard !held else { return true }
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "canif: Garder éveillé" as CFString,
            &id)
        held = result == kIOReturnSuccess
        return held
    }

    public func release() {
        guard held else { return }
        IOPMAssertionRelease(id)
        held = false
    }

    deinit { release() }
}

/// Garder éveillé: actif sans limite ou jusqu'à une heure de fin, puis la veille normale revient.
/// Inactif au lancement: l'état n'est pas gardé.
@MainActor
@Observable
public final class KeepAwake {
    public private(set) var isActive = false
    public private(set) var duration: AwakeDuration?
    /// Heure de fin; nulle sans limite ou inactif.
    public private(set) var endsAt: Date?
    /// Rafraîchi chaque minute pendant l'activité, pour que le menu montre le temps restant à jour.
    public private(set) var now: Date

    /// Appelé à chaque bascule (`true` à l'activation), y compris à la fin d'une durée.
    @ObservationIgnored public var onChange: ((Bool) -> Void)?

    @ObservationIgnored private let blocker: SleepBlocker
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private var timer: Timer?

    public init(blocker: SleepBlocker = DisplaySleepAssertion(), clock: @escaping () -> Date = Date.init) {
        self.blocker = blocker
        self.clock = clock
        self.now = clock()
    }

    /// Active pour une durée; une nouvelle durée remplace la précédente.
    @discardableResult
    public func activate(_ duration: AwakeDuration) -> Bool {
        guard blocker.block() else { return false }
        self.duration = duration
        now = clock()
        endsAt = duration.seconds.map { now.addingTimeInterval($0) }
        isActive = true
        startTimer()
        onChange?(true)
        return true
    }

    public func deactivate() {
        guard isActive else { return }
        blocker.release()
        stopTimer()
        isActive = false
        duration = nil
        endsAt = nil
        onChange?(false)
    }

    /// Le raccourci: arrête si actif, sinon active sans limite.
    public func toggle() {
        if isActive { deactivate() } else { activate(.unlimited) }
    }

    /// Minutes restantes, arrondies vers le haut; nul sans limite ou inactif.
    public var remainingMinutes: Int? {
        guard let endsAt else { return nil }
        return max(0, Int((endsAt.timeIntervalSince(now) / 60).rounded(.up)))
    }

    /// Ligne d'état du menu, ex. « Actif · reste 42 min ».
    public var statusText: String {
        guard isActive else { return tr("Inactif", "Off") }
        guard let minutes = remainingMinutes else { return tr("Actif · sans limite", "On · indefinitely") }
        return tr("Actif · reste \(Self.format(minutes))", "On · \(Self.format(minutes)) left")
    }

    /// 42 → « 42 min »; 90 → « 1 h 30 »; 120 → « 2 h ».
    public static func format(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest) min" }
        if rest == 0 { return tr("\(hours) h", "\(hours) hr") }
        return tr("\(hours) h \(String(format: "%02d", rest))", "\(hours) hr \(rest) min")
    }

    /// Vérifie l'heure de fin; le minuteur l'appelle, les tests aussi.
    public func tick() {
        now = clock()
        if let endsAt, now >= endsAt { deactivate() }
    }

    private func startTimer() {
        stopTimer()
        let timer = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        // Mode commun: le minuteur tourne aussi pendant qu'un menu est ouvert.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
}
