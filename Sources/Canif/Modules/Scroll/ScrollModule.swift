import AppKit
import CanifKit
import Observation
import SwiftUI

/// Défilement: lissage, inversion et touches de défilement, avec des réglages par app.
@MainActor
@Observable
final class ScrollModule: CanifModule {
    let id = "scroll"
    var name: String { tr("Défilement", "Scrolling") }
    let symbol = "arrow.up.and.down"
    let permissions: [PermissionKind] = [.accessibility]
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init() {
        // Un bouton Logitech choisi comme touche de défilement passe par le module Logitech.
        LogiHub.shared.scrollHotkey = { code, isDown in ScrollEngine.shared.externalButton(code, down: isDown) }
        // Le module Logitech détourne les boutons de souris choisis comme touches de défilement.
        LogiHub.shared.scrollCodes = {
            guard ScrollEngine.shared.isRunning else { return [] }
            let store = ScrollStore.shared
            let all = [store.global] + store.profiles.filter { !$0.inherit }.map(\.settings)
            return Set(all.flatMap { [$0.dash, $0.toggle, $0.block] }.compactMap { key in
                key.flatMap { $0.kind == .mouse ? $0.code : nil }
            })
        }
        ScrollStore.shared.didChange = { LogiHub.shared.refresh() }
    }

    func start() {
        if !ScrollEngine.shared.start() {
            // Accessibilité pas encore accordée: on réessaie quand l'app revient au premier plan.
            retryWhenActive()
        }
        LogiHub.shared.refresh()
        signal(tr("Défilement activé", "Scrolling on"))
    }

    func stop() {
        ScrollEngine.shared.stop()
        removeObservers()
        LogiHub.shared.refresh()
        signal(tr("Défilement désactivé", "Scrolling off"))
    }

    private func retryWhenActive() {
        guard observers.isEmpty else { return }
        let pairs: [(NotificationCenter, Notification.Name)] = [
            (.default, NSApplication.didBecomeActiveNotification),
            (NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification),
        ]
        for (center, name) in pairs {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard ScrollEngine.shared.start() else { return }
                    LogiHub.shared.refresh()
                    self?.removeObservers()
                }
            }
            observers.append((center, token))
        }
    }

    private func removeObservers() {
        for (center, token) in observers { center.removeObserver(token) }
        observers = []
    }

    /// Un bref signe dans l'île quand on bascule le module, pas au lancement de l'app.
    private func signal(_ text: String) {
        guard NSApp.isActive else { return }
        AppState.shared.island.notify(
                ToolActivities.message(text, symbol: "computermouse"), for: ToolActivities.duration, direct: true)
    }

    func settingsPage() -> AnyView {
        AnyView(ScrollPage())
    }
}
