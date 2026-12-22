import AppKit
import IslandKit
import SwiftUI

/// Le cadenas de l'écran verrouillé, relevé sur deux vidéos (60 et 240 i/s, 2026-12-21).
/// Au verrouillage, l'île sort deux ailes égales et vides, puis un cadenas fermé arrive à gauche.
/// Au déverrouillage, il s'ouvre, reste une demi-seconde, puis les ailes rentrent. Rien d'autre
/// ne se montre pendant le verrouillage.
@MainActor
public final class LockScreenPresenter {
    public static let id = "lock"
    /// Le cadenas ouvert reste ce temps avant que les ailes rentrent.
    static let openHold = 0.5
    /// Le temps des ailes pour rentrer: l'île redescend sous les fenêtres ensuite.
    static let settle = 0.6

    private let island: IslandModel
    private let raise: @MainActor (Bool) -> Void
    private let schedule: IslandModel.Scheduler
    private var timers: [any IslandTimer] = []
    private var observers: [NSObjectProtocol] = []

    /// Éteint: plus rien sur l'écran verrouillé.
    public var isEnabled = true { didSet { if !isEnabled, oldValue { reset() } } }
    public private(set) var isLocked = false
    private var isRaised = false

    /// `raise`: l'île passe au-dessus de l'écran verrouillé (vrai) ou revient sous les fenêtres.
    public init(island: IslandModel, raise: @escaping @MainActor (Bool) -> Void, schedule: IslandModel.Scheduler? = nil) {
        self.island = island
        self.raise = raise
        self.schedule = schedule ?? { delay, action in LockTimer(delay, action) }
    }

    /// Écoute le verrouillage du Mac.
    public func start() {
        let center = DistributedNotificationCenter.default()
        for (name, locked) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            observers.append(center.addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { locked ? self?.locked() : self?.unlocked() }
            })
        }
    }

    public func locked() {
        guard isEnabled else { return }
        cancelTimers()
        isLocked = true
        setRaised(true)
        island.set(Self.activity(isOpen: false))
    }

    public func unlocked() {
        guard isLocked else { return }
        isLocked = false
        island.set(Self.activity(isOpen: true))
        timers = [
            schedule(Self.openHold) { [weak self] in self?.island.remove(Self.id) },
            schedule(Self.openHold + Self.settle) { [weak self] in self?.setRaised(false) },
        ]
    }

    private func reset() {
        cancelTimers()
        isLocked = false
        guard isRaised else { return }
        island.remove(Self.id)
        setRaised(false)
    }

    private func setRaised(_ raised: Bool) {
        guard raised != isRaised else { return }
        isRaised = raised
        raise(raised)
    }

    private func cancelTimers() {
        for timer in timers { timer.cancel() }
        timers = []
    }

    /// Les ailes ont la même largeur (relevé: environ 46 pt sur le notch), le cadenas à gauche;
    /// la droite reste vide.
    static func activity(isOpen: Bool) -> IslandActivity {
        var activity = IslandActivity(id: id, priority: 1000) {
            // Relevé: environ 11 pt de large, son centre à 18 pt du bord extérieur de l'aile.
            IslandSymbol(isOpen ? "lock.open.fill" : "lock.fill", size: 15)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 24, alignment: .leading)
        } trailing: {
            Color.clear.frame(width: 24, height: 1)
        }
        activity.arrival = IslandMotion.lock
        activity.departure = IslandMotion.lock
        return activity
    }
}

private final class LockTimer: IslandTimer {
    private var task: Task<Void, Never>?

    @MainActor init(_ delay: Double, _ action: @escaping @MainActor () -> Void) {
        task = Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            if !Task.isCancelled { action() }
        }
    }

    func cancel() { task?.cancel() }
}
